//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static SRAM heap allocator for NimBLE GATT/ATT tables (ra8_ble_host).

pub extern fn ble_npl_hw_enter_critical() callconv(.c) u32;
pub extern fn ble_npl_hw_exit_critical(ctx: u32) callconv(.c) void;

pub const pool_bytes: u32 = 8192;
pub const align_bytes: u32 = 8;
pub const max_blocks: u32 = 24;

pub const Block = struct {
    offset: u32 = 0,
    size: u32 = 0,
    used: bool = false,
};

pub const Heap = struct {
    pool: [pool_bytes]u8 align(align_bytes) = @splat(0),
    blocks: [max_blocks]Block = @splat(.{}),
    block_count: u32 = 0,
    inited: bool = false,

    pub fn initIfNeeded(self: *Heap) void {
        if (!self.inited) {
            self.blocks[0] = .{ .offset = 0, .size = pool_bytes, .used = false };
            self.block_count = 1;
            self.inited = true;
        }
    }

    pub fn alignSize(size: usize) u32 {
        if (size == 0) return align_bytes;
        if (size > pool_bytes) return 0;
        const s: u32 = @intCast(size);
        const m: u32 = align_bytes - 1;
        if (s > pool_bytes - m) return pool_bytes;
        return (s + m) & ~m;
    }

    fn findBlock(self: *const Heap, ptr: ?*const anyopaque) ?u32 {
        const p = ptr orelse return null;
        var i: u32 = 0;
        while (i < self.block_count) : (i += 1) {
            if (self.blocks[i].used and @as(*const anyopaque, @ptrCast(&self.pool[self.blocks[i].offset])) == p) {
                return i;
            }
        }
        return null;
    }

    fn splitBlock(self: *Heap, idx: u32, need: u32) void {
        const rem = self.blocks[idx].size - need;
        if (rem < align_bytes or self.block_count >= max_blocks) return;
        var j: u32 = self.block_count;
        while (j > idx + 1) : (j -= 1) {
            self.blocks[j] = self.blocks[j - 1];
        }
        self.blocks[idx].size = need;
        self.blocks[idx + 1] = .{
            .offset = self.blocks[idx].offset + need,
            .size = rem,
            .used = false,
        };
        self.block_count += 1;
    }

    fn removeBlock(self: *Heap, idx: u32) void {
        var j: u32 = idx;
        while (j + 1 < self.block_count) : (j += 1) {
            self.blocks[j] = self.blocks[j + 1];
        }
        if (self.block_count > 0) self.block_count -= 1;
    }

    fn coalesce(self: *Heap, idx: u32) void {
        if (idx + 1 < self.block_count and !self.blocks[idx + 1].used) {
            self.blocks[idx].size += self.blocks[idx + 1].size;
            self.removeBlock(idx + 1);
        }
        if (idx > 0 and !self.blocks[idx - 1].used) {
            self.blocks[idx - 1].size += self.blocks[idx].size;
            self.removeBlock(idx);
        }
    }

    pub fn mallocLocked(self: *Heap, need: u32) ?*anyopaque {
        self.initIfNeeded();
        if (need == 0) return null;
        var i: u32 = 0;
        while (i < self.block_count) : (i += 1) {
            if (!self.blocks[i].used and self.blocks[i].size >= need) {
                self.splitBlock(i, need);
                self.blocks[i].used = true;
                return @ptrCast(&self.pool[self.blocks[i].offset]);
            }
        }
        return null;
    }

    pub fn freeLocked(self: *Heap, ptr: ?*const anyopaque) void {
        const idx = self.findBlock(ptr) orelse return;
        self.blocks[idx].used = false;
        self.coalesce(idx);
    }

    pub fn reallocLocked(self: *Heap, ptr: ?*anyopaque, size: usize) ?*anyopaque {
        const p = ptr orelse return self.mallocLocked(alignSize(size));
        if (size == 0) {
            self.freeLocked(p);
            return null;
        }
        const need = alignSize(size);
        if (need == 0) return null;
        const idx = self.findBlock(p) orelse return null;
        if (self.blocks[idx].size >= need) {
            self.splitBlock(idx, need);
            return p;
        }
        if (idx + 1 < self.block_count and !self.blocks[idx + 1].used and
            self.blocks[idx].size + self.blocks[idx + 1].size >= need)
        {
            self.blocks[idx].size += self.blocks[idx + 1].size;
            self.removeBlock(idx + 1);
            self.splitBlock(idx, need);
            return p;
        }
        const old_off = self.blocks[idx].offset;
        const old_size = self.blocks[idx].size;
        const next = self.mallocLocked(need) orelse return null;
        const next_idx = self.findBlock(next) orelse return null;
        const next_off = self.blocks[next_idx].offset;
        const copy_bytes: usize = @min(old_size, need);
        @memcpy(self.pool[next_off..][0..copy_bytes], self.pool[old_off..][0..copy_bytes]);
        self.freeLocked(p);
        return next;
    }
};

var s_heap: Heap = .{};

pub export fn nimble_port_malloc(size: usize) ?*anyopaque {
    const need = Heap.alignSize(size);
    const crit = ble_npl_hw_enter_critical();
    defer ble_npl_hw_exit_critical(crit);
    return s_heap.mallocLocked(need);
}

pub export fn nimble_port_free(ptr: ?*anyopaque) void {
    if (ptr == null) return;
    const crit = ble_npl_hw_enter_critical();
    defer ble_npl_hw_exit_critical(crit);
    s_heap.freeLocked(ptr);
}

pub export fn nimble_port_realloc(ptr: ?*anyopaque, size: usize) ?*anyopaque {
    if (ptr == null) return nimble_port_malloc(size);
    if (size == 0) {
        nimble_port_free(ptr);
        return null;
    }
    const need = Heap.alignSize(size);
    if (need == 0) return null;
    const crit = ble_npl_hw_enter_critical();
    defer ble_npl_hw_exit_critical(crit);
    return s_heap.reallocLocked(ptr, size);
}

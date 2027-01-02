//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig `fw_rtos` coalescing byte pool and fixed-block pool (`rtos_runtime`).

const std = @import("std");
const root = @import("runtime.zig");
const cfg_mod = root.cfg_mod;
const RuntimeError = root.sync.RuntimeError;

const byte_pool_magic: u32 = 0x4259_5450;
const block_pool_magic: u32 = 0x424C_4B50;
const chunk_magic: usize = 0x5A42_5954;
const block_hdr_magic: usize = 0x5A42_4C4B;

const ChunkHdr = extern struct {
    magic: usize,
    size: usize,
    pool: ?*BytePool,
    used: usize,
};

const min_chunk_split: usize = @sizeOf(ChunkHdr) + 16;

fn alignUp(val: usize, alignment: usize) usize {
    return (val + alignment - 1) & ~(alignment - 1);
}

pub const BytePoolInfo = struct {
    available: usize = 0,
    fragments: u32 = 0,
};

/// Coalescing static byte-pool allocator with zero heap dependency.
pub const BytePool = struct {
    magic: u32 = 0,
    start: ?[*]u8 = null,
    size: usize = 0,
    available: usize = 0,
    fragments: u32 = 0,

    pub fn isActive(self: *const BytePool) bool {
        return self.magic == byte_pool_magic and self.start != null;
    }

    pub fn init(self: *BytePool, storage: []u8) RuntimeError!void {
        root.ensureInit();
        const aligned_start = alignUp(@intFromPtr(storage.ptr), @alignOf(ChunkHdr));
        const end = @intFromPtr(storage.ptr) + storage.len;
        if (end <= aligned_start + @sizeOf(ChunkHdr) + 16) return error.InvalidBuffer;
        const usable = (end - aligned_start) & ~@as(usize, 7);
        const hdr: *ChunkHdr = @ptrFromInt(aligned_start);
        hdr.* = .{
            .magic = chunk_magic,
            .size = usable,
            .pool = self,
            .used = 0,
        };
        self.* = .{
            .magic = byte_pool_magic,
            .start = @ptrFromInt(aligned_start),
            .size = usable,
            .available = usable - @sizeOf(ChunkHdr),
            .fragments = 1,
        };
    }

    pub fn deinit(self: *BytePool) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        self.* = .{};
    }

    pub fn allocate(self: *BytePool, bytes: usize) RuntimeError!*anyopaque {
        if (!self.isActive()) return error.InvalidObject;
        if (bytes == 0) return error.InvalidArg;
        const req = alignUp(bytes, @alignOf(ChunkHdr));
        const need = req + @sizeOf(ChunkHdr);

        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);

        const base = @intFromPtr(self.start.?);
        const end = base + self.size;
        var cur = base;
        while (cur + @sizeOf(ChunkHdr) <= end) {
            const hdr: *ChunkHdr = @ptrFromInt(cur);
            if (hdr.magic != chunk_magic or hdr.size < @sizeOf(ChunkHdr) or cur + hdr.size > end) break;
            if (hdr.used == 0 and hdr.size >= need) {
                const rem = hdr.size - need;
                if (rem >= min_chunk_split) {
                    const split: *ChunkHdr = @ptrFromInt(cur + need);
                    split.* = .{
                        .magic = chunk_magic,
                        .size = rem,
                        .pool = self,
                        .used = 0,
                    };
                    hdr.size = need;
                    self.fragments += 1;
                }
                hdr.used = 1;
                if (self.available >= hdr.size - @sizeOf(ChunkHdr)) {
                    self.available -= (hdr.size - @sizeOf(ChunkHdr));
                } else {
                    self.available = 0;
                }
                return @ptrFromInt(cur + @sizeOf(ChunkHdr));
            }
            cur += hdr.size;
        }
        return error.OutOfMemory;
    }

    pub fn release(ptr: *anyopaque) RuntimeError!void {
        const addr = @intFromPtr(ptr);
        if (addr < @sizeOf(ChunkHdr) or (addr % @alignOf(ChunkHdr)) != 0) return error.InvalidPointer;
        const hdr_addr = addr - @sizeOf(ChunkHdr);
        const hdr: *ChunkHdr = @ptrFromInt(hdr_addr);
        if (hdr.magic != chunk_magic or hdr.used == 0) return error.InvalidPointer;
        const self = hdr.pool orelse return error.InvalidPointer;
        if (!self.isActive()) return error.InvalidObject;

        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);

        const base = @intFromPtr(self.start.?);
        const end = base + self.size;
        if (hdr_addr < base or hdr_addr + hdr.size > end) return error.InvalidPointer;

        hdr.used = 0;

        // Coalesce adjacent free chunks across the pool.
        var cur = base;
        var avail: usize = 0;
        var frags: u32 = 0;
        while (cur + @sizeOf(ChunkHdr) <= end) {
            const h: *ChunkHdr = @ptrFromInt(cur);
            if (h.magic != chunk_magic or h.size < @sizeOf(ChunkHdr) or cur + h.size > end) break;
            if (h.used == 0) {
                while (cur + h.size + @sizeOf(ChunkHdr) <= end) {
                    const nxt: *ChunkHdr = @ptrFromInt(cur + h.size);
                    if (nxt.magic != chunk_magic or nxt.used != 0 or cur + h.size + nxt.size > end) break;
                    h.size += nxt.size;
                    nxt.magic = 0;
                }
                avail += h.size - @sizeOf(ChunkHdr);
            }
            frags += 1;
            cur += h.size;
        }
        self.available = avail;
        self.fragments = frags;
    }

    pub fn info(self: *const BytePool) RuntimeError!BytePoolInfo {
        if (!self.isActive()) return error.InvalidObject;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        return .{
            .available = self.available,
            .fragments = self.fragments,
        };
    }
};

const BlockHdr = extern struct {
    magic: usize,
    pool: ?*BlockPool,
    next: ?*BlockHdr,
};

pub const BlockPoolInfo = struct {
    available: u32 = 0,
    total: u32 = 0,
};

/// O(1) static fixed-block pool allocator with zero heap dependency.
pub const BlockPool = struct {
    magic: u32 = 0,
    start: ?[*]u8 = null,
    size: usize = 0,
    block_size: usize = 0,
    total: u32 = 0,
    available: u32 = 0,
    free_head: ?*BlockHdr = null,

    pub fn isActive(self: *const BlockPool) bool {
        return self.magic == block_pool_magic and self.start != null;
    }

    pub fn init(self: *BlockPool, block_size: usize, storage: []u8) RuntimeError!void {
        root.ensureInit();
        if (block_size == 0) return error.InvalidArg;
        const aligned_block = alignUp(block_size, @alignOf(BlockHdr));
        const stride = @sizeOf(BlockHdr) + aligned_block;
        const aligned_start = alignUp(@intFromPtr(storage.ptr), @alignOf(BlockHdr));
        const end = @intFromPtr(storage.ptr) + storage.len;
        if (end <= aligned_start or (end - aligned_start) < stride) return error.InvalidBuffer;
        const count = (end - aligned_start) / stride;
        if (count == 0) return error.InvalidBuffer;

        var head: ?*BlockHdr = null;
        var i: usize = count;
        while (i > 0) {
            i -= 1;
            const b: *BlockHdr = @ptrFromInt(aligned_start + i * stride);
            b.* = .{
                .magic = block_hdr_magic,
                .pool = self,
                .next = head,
            };
            head = b;
        }
        self.* = .{
            .magic = block_pool_magic,
            .start = @ptrFromInt(aligned_start),
            .size = count * stride,
            .block_size = aligned_block,
            .total = @intCast(count),
            .available = @intCast(count),
            .free_head = head,
        };
    }

    pub fn deinit(self: *BlockPool) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        self.* = .{};
    }

    pub fn allocate(self: *BlockPool) RuntimeError!*anyopaque {
        if (!self.isActive()) return error.InvalidObject;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        const node = self.free_head orelse return error.OutOfMemory;
        self.free_head = node.next;
        node.next = null;
        self.available -= 1;
        return @ptrFromInt(@intFromPtr(node) + @sizeOf(BlockHdr));
    }

    pub fn release(ptr: *anyopaque) RuntimeError!void {
        const addr = @intFromPtr(ptr);
        if (addr < @sizeOf(BlockHdr) or (addr % @alignOf(BlockHdr)) != 0) return error.InvalidPointer;
        const node: *BlockHdr = @ptrFromInt(addr - @sizeOf(BlockHdr));
        if (node.magic != block_hdr_magic) return error.InvalidPointer;
        const self = node.pool orelse return error.InvalidPointer;
        if (!self.isActive()) return error.InvalidObject;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        node.next = self.free_head;
        self.free_head = node;
        self.available += 1;
    }

    pub fn info(self: *const BlockPool) RuntimeError!BlockPoolInfo {
        if (!self.isActive()) return error.InvalidObject;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        return .{
            .available = self.available,
            .total = self.total,
        };
    }
};

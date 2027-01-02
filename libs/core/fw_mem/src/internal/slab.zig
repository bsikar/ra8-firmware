//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The fixed-cell slab allocator (layer 0 of the memory hierarchy). A
//! caller-owned buffer is divided into equal cells handed out and taken back
//! in O(1). Equal cells mean no external fragmentation, and a caller-supplied
//! buffer means nothing is allocated after init.
//!
//! The freelist is threaded through the free cells themselves: the first four
//! bytes of a free cell hold the index of the next one, so the slab needs no
//! side table. That is why a cell is at least four bytes and a multiple of
//! four, and why the buffer must be four-byte aligned.

const std = @import("std");

const vocab = @import("vocab.zig");

const Err = vocab.Err;
const Limits = vocab.SlabLimits;
/// `ra8_slab`, field for field.
pub const Slab = struct {
    base: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    free_head: u32 = 0,
    free_count: u32 = 0,

    fn cell(self: *const Slab, idx: u32) [*]u8 {
        const off = @as(usize, idx) * @as(usize, self.cell_bytes);
        return self.base.? + off;
    }

    /// Read the freelist link out of a free cell.
    ///
    /// The C copies the four bytes rather than casting, because the cell is
    /// only guaranteed four-byte aligned and the payload type is unknown. The
    /// port copies too, so the in-memory representation stays identical and a
    /// slab threaded by one implementation reads correctly in the other.
    fn next(self: *const Slab, idx: u32) u32 {
        var out: u32 = undefined;
        @memcpy(std.mem.asBytes(&out), self.cell(idx)[0..@sizeOf(u32)]);
        return out;
    }

    fn setNext(self: *Slab, idx: u32, link: u32) void {
        @memcpy(self.cell(idx)[0..@sizeOf(u32)], std.mem.asBytes(&link));
    }

    pub fn init(self: *Slab, buffer: [*]u8, buffer_bytes: u32, cell_bytes: u32) Err {
        return @import("slab.zig").init(self, buffer, buffer_bytes, cell_bytes);
    }

    pub fn alloc(self: *Slab, out_cell: *?*anyopaque) Err {
        return @import("slab.zig").alloc(self, out_cell);
    }

    pub fn free(self: *Slab, cell_ptr: *anyopaque) Err {
        return @import("slab.zig").free(self, cell_ptr);
    }

    pub fn stats(self: *const Slab, out_free: ?*u32, out_total: ?*u32) Err {
        return @import("slab.zig").stats(self, out_free, out_total);
    }
};

pub fn init(slab: *Slab, buffer: [*]u8, buffer_bytes: u32, cell_bytes: u32) Err {
    if (cell_bytes < Limits.min_cell_bytes) return .invalid_size;
    if (cell_bytes % Limits.align_bytes != 0) return .invalid_size;

    const count = buffer_bytes / cell_bytes;
    if (count == 0) return .invalid_size;

    slab.base = buffer;
    slab.cell_bytes = cell_bytes;
    slab.cell_count = count;

    var i: u32 = 0;
    while (i < count) : (i += 1) {
        slab.setNext(i, if (i + 1 < count) i + 1 else Limits.nil);
    }

    slab.free_head = 0;
    slab.free_count = count;
    return .ok;
}

pub fn alloc(slab: *Slab, out_cell: *?*anyopaque) Err {
    if (slab.base == null or slab.cell_bytes < Limits.min_cell_bytes or slab.cell_count == 0) {
        return .invalid_state;
    }
    if (slab.free_head == Limits.nil or slab.free_count == 0) return .no_mem;
    if (slab.free_head >= slab.cell_count) return .invalid_state;

    const idx = slab.free_head;
    slab.free_head = slab.next(idx);
    slab.free_count -= 1;
    out_cell.* = @ptrCast(slab.cell(idx));
    return .ok;
}

/// Return a cell to the freelist.
///
/// A pointer that is outside the slab or off a cell boundary is rejected. A
/// double free of an in-bounds cell is not detectable without a side table and
/// corrupts the freelist, exactly as the C documents.
pub fn free(slab: *Slab, cell_ptr: *anyopaque) Err {
    const base = slab.base orelse return .invalid_state;
    if (slab.cell_bytes < Limits.min_cell_bytes or slab.cell_count == 0) return .invalid_state;
    const cell_addr = @intFromPtr(cell_ptr);
    const base_addr = @intFromPtr(base);
    if (cell_addr < base_addr) return .invalid_arg;

    const off = cell_addr - base_addr;
    const span = std.math.mul(usize, slab.cell_count, slab.cell_bytes) catch return .invalid_state;
    if (off >= span) return .invalid_arg;
    if (off % slab.cell_bytes != 0) return .invalid_arg;
    if (slab.free_count >= slab.cell_count) return .invalid_state;

    const idx: u32 = @intCast(off / slab.cell_bytes);
    slab.setNext(idx, slab.free_head);
    slab.free_head = idx;
    slab.free_count += 1;
    return .ok;
}

/// Report the free and total cell counts. Either output may be omitted.
pub fn stats(slab: *const Slab, out_free: ?*u32, out_total: ?*u32) Err {
    if (slab.base == null) return .invalid_state;
    if (out_free) |dst| dst.* = slab.free_count;
    if (out_total) |dst| dst.* = slab.cell_count;
    return .ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const slab = @import("slab.zig");

    var pool: [256]u8 align(8) = undefined;

    test "init divides the buffer and frees every cell" {
        var self: slab.Slab = .{};
        try std.testing.expectEqual(Err.ok, slab.init(&self, &pool, 256, 32));
        try std.testing.expectEqual(@as(u32, 8), self.cell_count);
        try std.testing.expectEqual(@as(u32, 8), self.free_count);
        try std.testing.expectEqual(@as(u32, 0), self.free_head);

        // A buffer that does not divide evenly loses the tail, it does not fail.
        try std.testing.expectEqual(Err.ok, slab.init(&self, &pool, 100, 32));
        try std.testing.expectEqual(@as(u32, 3), self.cell_count);
    }

    test "init rejects a cell that cannot hold a freelist index" {
        var self: slab.Slab = .{};
        try std.testing.expectEqual(Err.invalid_size, slab.init(&self, &pool, 256, 3));
        try std.testing.expectEqual(Err.invalid_size, slab.init(&self, &pool, 256, 0));
        // 6 is big enough but not 4-aligned, so a cell's link would straddle.
        try std.testing.expectEqual(Err.invalid_size, slab.init(&self, &pool, 256, 6));
        // A cell larger than the buffer yields zero cells.
        try std.testing.expectEqual(Err.invalid_size, slab.init(&self, &pool, 16, 32));
    }

    test "alloc walks the freelist and exhausts cleanly" {
        var self: slab.Slab = .{};
        _ = slab.init(&self, &pool, 256, 64);

        var cells: [4]?*anyopaque = .{ null, null, null, null };
        for (&cells) |*cell| {
            try std.testing.expectEqual(Err.ok, slab.alloc(&self, cell));
        }
        try std.testing.expectEqual(@as(u32, 0), self.free_count);

        var overflow: ?*anyopaque = null;
        try std.testing.expectEqual(Err.no_mem, slab.alloc(&self, &overflow));
        try std.testing.expectEqual(@as(?*anyopaque, null), overflow);

        // Every cell handed out is distinct and on a cell boundary.
        for (cells, 0..) |cell, i| {
            const off = @intFromPtr(cell.?) - @intFromPtr(&pool);
            try std.testing.expectEqual(@as(usize, 0), off % 64);
            for (cells[i + 1 ..]) |other| {
                try std.testing.expect(cell.? != other.?);
            }
        }
    }

    test "free returns a cell and the next alloc reuses it" {
        var self: slab.Slab = .{};
        _ = slab.init(&self, &pool, 256, 64);

        var first: ?*anyopaque = null;
        var second: ?*anyopaque = null;
        _ = slab.alloc(&self, &first);
        _ = slab.alloc(&self, &second);

        try std.testing.expectEqual(Err.ok, slab.free(&self, first.?));
        try std.testing.expectEqual(@as(u32, 3), self.free_count);

        // The freelist is LIFO, so the cell just returned comes back first.
        var again: ?*anyopaque = null;
        _ = slab.alloc(&self, &again);
        try std.testing.expectEqual(first.?, again.?);
    }

    test "free rejects a pointer that is not one of this slab's cells" {
        var self: slab.Slab = .{};
        _ = slab.init(&self, &pool, 256, 64);

        var outside: [8]u8 align(8) = undefined;
        try std.testing.expectEqual(Err.invalid_arg, slab.free(&self, &outside));

        // Past the last cell, and inside a cell but off its boundary.
        try std.testing.expectEqual(Err.invalid_arg, slab.free(&self, &pool[256 - 1]));
        try std.testing.expectEqual(Err.invalid_arg, slab.free(&self, &pool[8]));

        try std.testing.expectEqual(@as(u32, 4), self.free_count);
    }

    test "stats reports both counters and tolerates either being omitted" {
        var self: slab.Slab = .{};
        var free_cells: u32 = 0;
        var total: u32 = 0;

        // An unbound slab is a state error, not a zeroed report.
        try std.testing.expectEqual(Err.invalid_state, slab.stats(&self, &free_cells, &total));

        _ = slab.init(&self, &pool, 256, 64);
        var one: ?*anyopaque = null;
        _ = slab.alloc(&self, &one);

        try std.testing.expectEqual(Err.ok, slab.stats(&self, &free_cells, &total));
        try std.testing.expectEqual(@as(u32, 3), free_cells);
        try std.testing.expectEqual(@as(u32, 4), total);

        try std.testing.expectEqual(Err.ok, slab.stats(&self, null, null));
    }

    test "a cell survives being written, freed and handed out again" {
        var self: slab.Slab = .{};
        _ = slab.init(&self, &pool, 256, 64);

        var cell: ?*anyopaque = null;
        _ = slab.alloc(&self, &cell);
        const bytes: [*]u8 = @ptrCast(cell.?);
        @memset(bytes[0..64], 0xA5);

        // Freeing overwrites the first four bytes with the link; the rest of the
        // payload is untouched, which is what makes the freelist free of cost.
        _ = slab.free(&self, cell.?);
        try std.testing.expectEqual(@as(u8, 0xA5), bytes[4]);
        try std.testing.expectEqual(@as(u8, 0xA5), bytes[63]);
    }

    test "alloc and free guard unbound, full-free, and corrupted freelist states" {
        var unbound: slab.Slab = .{};
        var out: ?*anyopaque = null;
        try std.testing.expectEqual(Err.invalid_state, slab.alloc(&unbound, &out));
        try std.testing.expectEqual(Err.invalid_state, slab.free(&unbound, &pool[0]));

        var self: slab.Slab = .{};
        _ = slab.init(&self, &pool, 256, 64);
        // Freeing when every cell is already free is rejected instead of overflowing free_count.
        try std.testing.expectEqual(Err.invalid_state, slab.free(&self, &pool[0]));

        // Corrupted free_head past cell_count returns invalid_state instead of OOB read.
        self.free_head = self.cell_count;
        try std.testing.expectEqual(Err.invalid_state, slab.alloc(&self, &out));
    }
};

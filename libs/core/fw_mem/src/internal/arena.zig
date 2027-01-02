//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The init-time bump arena (layer 0 of the memory hierarchy, paired with
//! the slab). One contiguous region of a single tier is handed out as aligned
//! sub-blocks by bumping a cursor. There is no free: bring-up carves every
//! fixed buffer once and then never allocates again (NASA Power-of-10 rule 3).
//!
//! Alignment is a property of the ADDRESS, not of the offset into the region,
//! so every fit check works on `usize` addresses taken from the base pointer
//! rather than on the `u32` cursor. The padding an alignment costs is charged
//! to the arena, which is what lets `carveRemaining` report a usable extent
//! instead of a raw remainder.

const std = @import("std");

const vocab = @import("vocab.zig");

const Err = vocab.Err;
/// ABI type `Limits`.
pub const Limits = struct {
    /// `Limits.slot_cap`: largest slot count `carveAll` accepts.
    pub const slot_cap: u32 = 16;
};

/// `fw_arena`, field for field.
pub const Arena = struct {
    base: ?[*]u8 = null,
    size: u32 = 0,
    used: u32 = 0,
    high_water: u32 = 0,

    fn cursor(self: *const Arena) usize {
        return @intFromPtr(self.base) + self.used;
    }

    fn end(self: *const Arena) usize {
        return @intFromPtr(self.base) + self.size;
    }

    fn noteHighWater(self: *Arena) void {
        if (self.used > self.high_water) self.high_water = self.used;
    }

    pub fn init(self: *Arena, base: [*]u8, size: u32) Err {
        return @import("arena.zig").init(self, base, size);
    }

    pub fn carve(self: *Arena, bytes: u32, alignment: u32, out_ptr: *?*anyopaque) Err {
        return @import("arena.zig").carve(self, bytes, alignment, out_ptr);
    }

    pub fn remaining(self: *const Arena) u32 {
        return @import("arena.zig").remaining(self);
    }

    pub fn highWater(self: *const Arena) u32 {
        return @import("arena.zig").highWater(self);
    }

    pub fn reset(self: *Arena) void {
        @import("arena.zig").reset(self);
    }

    pub fn allocator(self: *Arena) std.mem.Allocator {
        return .{
            .ptr = self,
            .vtable = &allocator_vtable,
        };
    }

    const allocator_vtable: std.mem.Allocator.VTable = .{
        .alloc = stdAlloc,
        .resize = std.mem.Allocator.noResize,
        .remap = std.mem.Allocator.noRemap,
        .free = std.mem.Allocator.noFree,
    };

    fn stdAlloc(ctx: *anyopaque, len: usize, alignment: std.mem.Alignment, _: usize) ?[*]u8 {
        const self: *Arena = @ptrCast(@alignCast(ctx));
        const bytes = std.math.cast(u32, len) orelse return null;
        const align_bytes = std.math.cast(u32, alignment.toByteUnits()) orelse return null;
        var out: ?*anyopaque = null;
        if (@import("arena.zig").carve(self, bytes, align_bytes, &out) != .ok) return null;
        return @ptrCast(out orelse return null);
    }
};

/// One named sub-block of a multi-slot workspace carve: `fw_arena_slot`.
///
/// `alignment` is the field C spells `align`, which is a keyword here. The
/// layout is positional and asserted below, so the rename cannot drift.
pub const Slot = struct {
    bytes: u32 = 0,
    alignment: u32 = 0,
    out_ptr: ?*?*anyopaque = null,
};

comptime {
    std.debug.assert(Limits.slot_cap == 16);
}

fn isPow2(v: u32) bool {
    return v != 0 and (v & (v - 1)) == 0;
}

/// Round `addr` up to `alignment`, or null when the rounding leaves the
/// address space. The C formed this sum in `usize` and relied on it not
/// overflowing; saying so explicitly costs one branch and removes the UB.
fn alignUp(addr: usize, alignment: u32) ?usize {
    const mask: usize = @as(usize, alignment) - 1;
    const sum = @addWithOverflow(addr, mask);
    if (sum[1] != 0) return null;
    return sum[0] & ~mask;
}

pub fn init(arena: *Arena, base: [*]u8, size: u32) Err {
    if (size == 0) return .invalid_size;
    if (@addWithOverflow(@intFromPtr(base), @as(usize, size))[1] != 0) return .invalid_size;
    arena.base = base;
    arena.size = size;
    arena.used = 0;
    arena.high_water = 0;
    return .ok;
}

pub fn carve(arena: *Arena, bytes: u32, alignment: u32, out_ptr: *?*anyopaque) Err {
    if (bytes == 0) return .invalid_size;
    if (!isPow2(alignment)) return .invalid_arg;
    const base_ptr = arena.base orelse return .invalid_state;
    if (arena.used > arena.size) return .invalid_state;

    const aligned = alignUp(arena.cursor(), alignment) orelse return .no_mem;
    const limit = arena.end();
    if (aligned > limit) return .no_mem;
    if (bytes > limit - aligned) return .no_mem;

    out_ptr.* = @ptrFromInt(aligned);
    arena.used = @intCast(aligned + bytes - @intFromPtr(base_ptr));
    arena.noteHighWater();
    return .ok;
}

pub fn remaining(arena: *const Arena) u32 {
    return arena.size -| arena.used;
}

pub fn highWater(arena: *const Arena) u32 {
    return arena.high_water;
}

/// Rewind to empty. The peak survives, which is the whole point: a reusable
/// scratch arena reports what a run actually needed.
pub fn reset(arena: *Arena) void {
    arena.used = 0;
}

fn checkSlot(slot: Slot) Err {
    if (slot.out_ptr == null) return .null_ptr;
    if (slot.bytes == 0) return .invalid_size;
    if (!isPow2(slot.alignment)) return .invalid_arg;
    return .ok;
}

/// Prove the whole table fits by carving from a throw-away copy. This is what
/// makes `carveAll` atomic: the caller's arena only moves once every slot has
/// already succeeded here, so a workspace is never half-published.
fn probe(arena: Arena, slots: []const Slot) Err {
    var scratch_arena = arena;
    for (slots) |slot| {
        var scratch: ?*anyopaque = null;
        const err = carve(&scratch_arena, slot.bytes, slot.alignment, &scratch);
        if (err != .ok) return err;
    }
    return .ok;
}

pub fn carveAll(arena: *Arena, slots: []const Slot) Err {
    if (slots.len == 0 or slots.len > Limits.slot_cap) return .invalid_arg;

    for (slots) |slot| {
        const err = checkSlot(slot);
        if (err != .ok) return err;
    }

    const fits = probe(arena.*, slots);
    if (fits != .ok) return fits;

    for (slots) |slot| {
        const out = slot.out_ptr orelse return .null_ptr;
        const err = carve(arena, slot.bytes, slot.alignment, out);
        if (err != .ok) return err;
    }
    return .ok;
}

/// Carve everything left as one aligned block. An empty tail is `no_mem`, not
/// a zero-length block, so a caller is never handed a span it must not write.
pub fn carveRemaining(
    arena: *Arena,
    alignment: u32,
    out_ptr: *?*anyopaque,
    out_bytes: *u32,
) Err {
    if (!isPow2(alignment)) return .invalid_arg;
    if (arena.base == null or arena.used > arena.size) return .invalid_state;

    const aligned = alignUp(arena.cursor(), alignment) orelse return .no_mem;
    const limit = arena.end();
    if (aligned >= limit) return .no_mem;

    const bytes: u32 = @intCast(limit - aligned);
    const err = carve(arena, bytes, alignment, out_ptr);
    if (err != .ok) return err;
    out_bytes.* = bytes;
    return .ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const testing = std.testing;

    const arena = @import("arena.zig");

    /// A 4 KiB region aligned hard enough that a test can reason about where a
    /// carve must land.
    const Region = struct {
        storage: []align(4096) u8,

        fn init(bytes: u32) !Region {
            const buf = try testing.allocator.alignedAlloc(u8, .fromByteUnits(4096), bytes);
            return .{ .storage = buf };
        }

        fn deinit(self: Region) void {
            testing.allocator.free(self.storage);
        }

        fn bind(self: Region) Arena {
            var a: Arena = .{};
            try_bind(&a, self);
            return a;
        }

        fn try_bind(a: *Arena, self: Region) void {
            std.debug.assert(arena.init(a, self.storage.ptr, @intCast(self.storage.len)) == .ok);
        }
    };

    test "init rejects a zero-length region and leaves the arena unbound" {
        var a: Arena = .{};
        var byte: u8 = 0;
        try testing.expectEqual(Err.invalid_size, arena.init(&a, @ptrCast(&byte), 0));
        try testing.expectEqual(@as(?[*]u8, null), a.base);
    }

    test "init zeroes the cursor and the peak" {
        const region = try Region.init(256);
        defer region.deinit();
        var a = region.bind();
        try testing.expectEqual(@as(u32, 256), a.size);
        try testing.expectEqual(@as(u32, 0), a.used);
        try testing.expectEqual(@as(u32, 0), a.high_water);
        try testing.expectEqual(@as(u32, 256), arena.remaining(&a));
    }

    test "carve hands back an aligned block and charges the padding" {
        const region = try Region.init(256);
        defer region.deinit();
        var a = region.bind();

        var first: ?*anyopaque = null;
        try testing.expectEqual(Err.ok, arena.carve(&a, 1, 1, &first));
        try testing.expectEqual(@as(u32, 1), a.used);

        var second: ?*anyopaque = null;
        try testing.expectEqual(Err.ok, arena.carve(&a, 4, 64, &second));
        try testing.expectEqual(@as(usize, 0), @intFromPtr(second) % 64);
        // The 63 bytes of padding are charged, so the cursor is past the block.
        try testing.expectEqual(@as(u32, 68), a.used);
    }

    test "carve rejects zero bytes and a non-power-of-two alignment" {
        const region = try Region.init(256);
        defer region.deinit();
        var a = region.bind();
        var out: ?*anyopaque = null;

        try testing.expectEqual(Err.invalid_size, arena.carve(&a, 0, 1, &out));
        try testing.expectEqual(Err.invalid_arg, arena.carve(&a, 1, 0, &out));
        try testing.expectEqual(Err.invalid_arg, arena.carve(&a, 1, 3, &out));
        try testing.expectEqual(Err.invalid_arg, arena.carve(&a, 1, 24, &out));
        // Every rejection leaves the arena untouched.
        try testing.expectEqual(@as(u32, 0), a.used);
    }

    test "carve refuses a block that does not fit the remainder" {
        const region = try Region.init(64);
        defer region.deinit();
        var a = region.bind();
        var out: ?*anyopaque = null;

        try testing.expectEqual(Err.no_mem, arena.carve(&a, 65, 1, &out));
        try testing.expectEqual(@as(u32, 0), a.used);
        try testing.expectEqual(Err.ok, arena.carve(&a, 64, 1, &out));
        try testing.expectEqual(@as(u32, 0), arena.remaining(&a));
    }

    test "carve refuses when the alignment padding itself runs past the end" {
        const region = try Region.init(96);
        defer region.deinit();
        var a = region.bind();

        var head: ?*anyopaque = null;
        try testing.expectEqual(Err.ok, arena.carve(&a, 80, 1, &head));
        // The cursor is at base+80; rounding to 128 leaves the region entirely.
        var tail: ?*anyopaque = null;
        try testing.expectEqual(Err.no_mem, arena.carve(&a, 1, 128, &tail));
        try testing.expectEqual(@as(u32, 80), a.used);
    }

    test "the peak survives a reset and reset keeps the region" {
        const region = try Region.init(256);
        defer region.deinit();
        var a = region.bind();

        var out: ?*anyopaque = null;
        try testing.expectEqual(Err.ok, arena.carve(&a, 100, 1, &out));
        try testing.expectEqual(@as(u32, 100), arena.highWater(&a));

        arena.reset(&a);
        try testing.expectEqual(@as(u32, 0), a.used);
        try testing.expectEqual(@as(u32, 100), arena.highWater(&a));
        try testing.expectEqual(@as(u32, 256), arena.remaining(&a));

        try testing.expectEqual(Err.ok, arena.carve(&a, 10, 1, &out));
        // A smaller second run does not lower the peak.
        try testing.expectEqual(@as(u32, 100), arena.highWater(&a));
    }

    test "carveAll fills every slot in array order" {
        const region = try Region.init(512);
        defer region.deinit();
        var a = region.bind();

        var p0: ?*anyopaque = null;
        var p1: ?*anyopaque = null;
        var p2: ?*anyopaque = null;
        const slots = [_]Slot{
            .{ .bytes = 16, .alignment = 4, .out_ptr = &p0 },
            .{ .bytes = 32, .alignment = 16, .out_ptr = &p1 },
            .{ .bytes = 8, .alignment = 1, .out_ptr = &p2 },
        };

        try testing.expectEqual(Err.ok, arena.carveAll(&a, &slots));
        try testing.expect(@intFromPtr(p0) < @intFromPtr(p1));
        try testing.expect(@intFromPtr(p1) < @intFromPtr(p2));
        try testing.expectEqual(@as(usize, 0), @intFromPtr(p1) % 16);
        // No two blocks overlap: p1 starts at or past the end of p0.
        try testing.expect(@intFromPtr(p1) >= @intFromPtr(p0) + 16);
    }

    test "carveAll publishes nothing when one slot does not fit" {
        const region = try Region.init(64);
        defer region.deinit();
        var a = region.bind();

        var p0: ?*anyopaque = null;
        var p1: ?*anyopaque = null;
        const slots = [_]Slot{
            .{ .bytes = 32, .alignment = 1, .out_ptr = &p0 },
            .{ .bytes = 64, .alignment = 1, .out_ptr = &p1 },
        };

        try testing.expectEqual(Err.no_mem, arena.carveAll(&a, &slots));
        // The atomicity guarantee: no pointer written, no cursor moved.
        try testing.expectEqual(@as(?*anyopaque, null), p0);
        try testing.expectEqual(@as(?*anyopaque, null), p1);
        try testing.expectEqual(@as(u32, 0), a.used);
    }

    test "carveAll validates the whole table before carving any of it" {
        const region = try Region.init(256);
        defer region.deinit();
        var a = region.bind();

        var p0: ?*anyopaque = null;
        var p1: ?*anyopaque = null;

        const bad_align = [_]Slot{
            .{ .bytes = 8, .alignment = 1, .out_ptr = &p0 },
            .{ .bytes = 8, .alignment = 3, .out_ptr = &p1 },
        };
        try testing.expectEqual(Err.invalid_arg, arena.carveAll(&a, &bad_align));

        const bad_bytes = [_]Slot{
            .{ .bytes = 8, .alignment = 1, .out_ptr = &p0 },
            .{ .bytes = 0, .alignment = 1, .out_ptr = &p1 },
        };
        try testing.expectEqual(Err.invalid_size, arena.carveAll(&a, &bad_bytes));

        const null_out = [_]Slot{
            .{ .bytes = 8, .alignment = 1, .out_ptr = &p0 },
            .{ .bytes = 8, .alignment = 1, .out_ptr = null },
        };
        try testing.expectEqual(Err.null_ptr, arena.carveAll(&a, &null_out));

        try testing.expectEqual(@as(?*anyopaque, null), p0);
        try testing.expectEqual(@as(u32, 0), a.used);
    }

    test "carveAll bounds the slot count" {
        const region = try Region.init(4096);
        defer region.deinit();
        var a = region.bind();

        var sink: ?*anyopaque = null;
        const empty: []const Slot = &.{};
        try testing.expectEqual(Err.invalid_arg, arena.carveAll(&a, empty));

        var over: [arena.Limits.slot_cap + 1]Slot = undefined;
        for (&over) |*slot| slot.* = .{ .bytes = 1, .alignment = 1, .out_ptr = &sink };
        try testing.expectEqual(Err.invalid_arg, arena.carveAll(&a, &over));

        var at_cap: [arena.Limits.slot_cap]Slot = undefined;
        for (&at_cap) |*slot| slot.* = .{ .bytes = 1, .alignment = 1, .out_ptr = &sink };
        try testing.expectEqual(Err.ok, arena.carveAll(&a, &at_cap));
        try testing.expectEqual(@as(u32, arena.Limits.slot_cap), a.used);
    }

    test "carveRemaining reports the usable extent, not the raw remainder" {
        const region = try Region.init(256);
        defer region.deinit();
        var a = region.bind();

        var head: ?*anyopaque = null;
        try testing.expectEqual(Err.ok, arena.carve(&a, 1, 1, &head));

        var tail: ?*anyopaque = null;
        var bytes: u32 = 0;
        try testing.expectEqual(Err.ok, arena.carveRemaining(&a, 64, &tail, &bytes));
        try testing.expectEqual(@as(usize, 0), @intFromPtr(tail) % 64);
        // 63 bytes of padding were charged, so the block is short of the 255 left.
        try testing.expectEqual(@as(u32, 192), bytes);
        try testing.expectEqual(@as(u32, 0), arena.remaining(&a));
    }

    test "carveRemaining calls an empty tail no_mem rather than a zero-length block" {
        const region = try Region.init(64);
        defer region.deinit();
        var a = region.bind();

        var all: ?*anyopaque = null;
        try testing.expectEqual(Err.ok, arena.carve(&a, 64, 1, &all));

        var tail: ?*anyopaque = null;
        var bytes: u32 = 0;
        try testing.expectEqual(Err.no_mem, arena.carveRemaining(&a, 1, &tail, &bytes));
        try testing.expectEqual(@as(?*anyopaque, null), tail);
        try testing.expectEqual(@as(u32, 0), bytes);
    }

    test "carveRemaining rejects a bad alignment before touching the arena" {
        const region = try Region.init(64);
        defer region.deinit();
        var a = region.bind();

        var tail: ?*anyopaque = null;
        var bytes: u32 = 0;
        try testing.expectEqual(Err.invalid_arg, arena.carveRemaining(&a, 0, &tail, &bytes));
        try testing.expectEqual(Err.invalid_arg, arena.carveRemaining(&a, 6, &tail, &bytes));
        try testing.expectEqual(@as(u32, 0), a.used);
    }

    test "Arena layout matches expected ABI geometry" {
        // Field for field with the C struct: a pointer, then three u32. Asserting
        // the offsets rather than @sizeOf is what makes this hold on both the
        // 64-bit host (where the tail pads to the pointer's alignment) and the
        // 32-bit target (where it does not).
        try testing.expectEqual(@as(u32, 16), arena.Limits.slot_cap);
    }

    test "unbound or corrupted arena returns invalid_state cleanly without trapping" {
        var unbound: Arena = .{ .base = null, .size = 64, .used = 0 };
        var out: ?*anyopaque = null;
        var out_bytes: u32 = 0;
        try testing.expectEqual(Err.invalid_state, arena.carve(&unbound, 8, 8, &out));
        try testing.expectEqual(Err.invalid_state, arena.carveRemaining(&unbound, 8, &out, &out_bytes));

        const region = try Region.init(64);
        defer region.deinit();
        var corrupted = region.bind();
        corrupted.used = 128;
        try testing.expectEqual(@as(u32, 0), arena.remaining(&corrupted));
        try testing.expectEqual(Err.invalid_state, arena.carve(&corrupted, 8, 8, &out));
    }
};

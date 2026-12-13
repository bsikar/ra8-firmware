//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const imgdec = @import("ra8_zig_imgdec");
const ScratchArena = imgdec.ScratchArena;

test "ScratchArena basic alloc, alignment, mark/rewind, and high_water" {
    var backing: [256]u8 align(16) = undefined;
    var arena = ScratchArena.init(&backing);

    try std.testing.expectEqual(@as(usize, 256), arena.remaining());
    try std.testing.expectEqual(@as(usize, 0), arena.highWater());

    const b1 = try arena.allocBytes(7, 1);
    try std.testing.expectEqual(@as(usize, 7), b1.len);

    const m = arena.mark();
    const u32s = try arena.alloc(u32, 4);
    try std.testing.expectEqual(@as(usize, 4), u32s.len);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(u32s.ptr) % @alignOf(u32));

    const zeroed = try arena.allocZeroed(u16, 10);
    for (zeroed) |v| try std.testing.expectEqual(@as(u16, 0), v);

    const peak = arena.highWater();
    try std.testing.expect(peak >= 7 + 16 + 20);

    arena.rewind(m);
    try std.testing.expectEqual(@as(usize, 7), arena.offset);
    // High water survives rewind and reset.
    try std.testing.expectEqual(peak, arena.highWater());

    arena.reset();
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
    try std.testing.expectEqual(peak, arena.highWater());
}

test "ScratchArena rejects OOM, bad alignment, and multiplication overflow" {
    var backing: [32]u8 align(16) = undefined;
    var arena = ScratchArena.init(&backing);

    try std.testing.expectError(error.InvalidArgument, arena.allocBytes(4, 0));
    try std.testing.expectError(error.InvalidArgument, arena.allocBytes(4, 3));
    try std.testing.expectError(error.OutOfScratch, arena.allocBytes(33, 1));
    try std.testing.expectError(error.OutOfScratch, arena.alloc(u64, std.math.maxInt(usize) / 2));

    // Exact capacity succeeds, next 1 byte fails without mutating offset.
    _ = try arena.allocBytes(32, 16);
    try std.testing.expectEqual(@as(usize, 0), arena.remaining());
    try std.testing.expectError(error.OutOfScratch, arena.allocBytes(1, 1));

    // Zero-length alloc succeeds even when full.
    const empty = try arena.allocBytes(0, 1);
    try std.testing.expectEqual(@as(usize, 0), empty.len);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Facade smoke tests for `fw_mem` typed `Arena`, `Slab`, and `std.mem.Allocator`.

const std = @import("std");
const fw_mem = @import("fw_mem.zig");

test "fw_mem typed Arena, Slab, and std.mem.Allocator lifecycle" {
    const testing = std.testing;
    const Err = fw_mem.Err;
    var backing: [256]u8 align(16) = @splat(0);

    var a: fw_mem.Arena = .{};
    try testing.expectEqual(Err.ok, a.init(&backing, backing.len));
    try testing.expectEqual(@as(u32, 256), a.remaining());

    var ptr: ?*anyopaque = null;
    try testing.expectEqual(Err.ok, a.carve(32, 8, &ptr));
    try testing.expect(ptr != null);
    try testing.expect(a.highWater() >= 32);

    const alloc = a.allocator();
    const slice = try alloc.alloc(u32, 4);
    @memset(slice, 0xA5A5_5A5A);
    try testing.expectEqual(@as(u32, 0xA5A5_5A5A), slice[3]);
    alloc.free(slice);

    a.reset();
    try testing.expectEqual(@as(u32, 256), a.remaining());

    var s: fw_mem.Slab = .{};
    try testing.expectEqual(Err.ok, s.init(&backing, backing.len, 32));
    var cell: ?*anyopaque = null;
    try testing.expectEqual(Err.ok, s.alloc(&cell));
    try testing.expect(cell != null);
    var free_cnt: u32 = 0;
    var total_cnt: u32 = 0;
    try testing.expectEqual(Err.ok, s.stats(&free_cnt, &total_cnt));
    try testing.expectEqual(total_cnt - 1, free_cnt);
    try testing.expectEqual(Err.ok, s.free(cell.?));
}

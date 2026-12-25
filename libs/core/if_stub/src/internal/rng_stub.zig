//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host-only deterministic stub RNG profile (never cryptographic entropy).

var fill_count: usize = 0;

/// Fills `out` with `(i + fill_count) mod 256`; empty fills leave state unchanged.
pub fn fill(out: []u8) void {
    if (out.len == 0) return;

    for (out, 0..) |*byte, i| {
        byte.* = @truncate(i +% fill_count);
    }

    fill_count +%= 1;
}

pub fn ready() bool {
    return true;
}

pub fn fills() usize {
    return fill_count;
}

pub fn reset() void {
    fill_count = 0;
}

test "rng_stub produces deterministic sequence and ignores empty fills" {
    const std = @import("std");
    reset();
    defer reset();
    try std.testing.expect(ready());
    try std.testing.expectEqual(@as(usize, 0), fills());

    var empty: [0]u8 = .{};
    fill(&empty);
    try std.testing.expectEqual(@as(usize, 0), fills());

    var buf1: [4]u8 = undefined;
    var buf2: [4]u8 = undefined;
    fill(&buf1);
    fill(&buf2);
    try std.testing.expectEqual(@as(usize, 2), fills());
    try std.testing.expectEqualSlices(u8, &.{ 0, 1, 2, 3 }, &buf1);
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4 }, &buf2);
}

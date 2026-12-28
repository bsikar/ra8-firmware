// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC tests for `fw_imgdec.scratch.free`.

const std = @import("std");
const fw_imgdec = @import("fw_imgdec");
const scratch = fw_imgdec.scratch;

const arena_bytes: usize = 64;
const block_bytes: usize = 16;

test "fw_imgdec.scratch.free MC/DC" {
    var buf: [arena_bytes]u8 = @splat(0);
    var arena = fw_imgdec.Scratch{ .base = &buf, .cap = buf.len };

    // V1: real block released while live=1 -> live drops to 0 and cursor rewinds.
    const block = scratch.alloc(&arena, block_bytes);
    try std.testing.expect(block != null);
    try std.testing.expectEqual(@as(usize, 1), arena.live);
    scratch.free(&arena, block);
    try std.testing.expectEqual(@as(usize, 0), arena.live);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);

    // V2: free(null) -> no state change.
    scratch.free(&arena, null);
    try std.testing.expectEqual(@as(usize, 0), arena.live);

    // V3: stale pointer released when live == 0 -> early return, no underflow.
    scratch.free(&arena, block);
    try std.testing.expectEqual(@as(usize, 0), arena.live);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
}

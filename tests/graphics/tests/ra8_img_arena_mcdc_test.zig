// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_img_arena_mcdc.c`.

const std = @import("std");
const c = @import("graphics_test_compat");

const k_arena_bytes: usize = 64;
const k_block_bytes: usize = 16;

// MC/DC:
// Decision: `if ((scratch == nullptr) || (ptr == nullptr) || (scratch->live == 0U))`
// (3 conditions, OR; libs/fw_imgdec/src/fw_imgdec_scratch.c@fw_imgdec_scratch_free).
//  - V1: scratch bound, ptr real, live=1 -> F,F,F -> false (releases; live -> 0).
//  - V2: scratch bound, ptr NULL,  live=0 -> F,T   -> true  (early return).
//  - V3: scratch NULL,  ptr real          -> T     -> true  (early return).
//  - V4: scratch bound, ptr real, live=0  -> F,F,T -> true  (early return).
test "fw_imgdec_scratch_free MC/DC via the stb_image arena hooks" {
    var buf: [k_arena_bytes]u8 = @splat(0);
    var arena = c.ra8_img_arena_t{
        .base = &buf,
        .cap = buf.len,
        .offset = 0,
        .live = 0,
    };

    c.ra8_img_arena_bind(&arena);
    defer c.ra8_img_arena_unbind();

    // V1: every condition false -- a real block released while an arena is bound.
    const block = c.ra8_img_arena_malloc(k_block_bytes);
    try std.testing.expect(block != null);
    try std.testing.expectEqual(@as(u32, 1), arena.live);
    c.ra8_img_arena_free(block);
    try std.testing.expectEqual(@as(u32, 0), arena.live);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);

    // V2: C2 true -- free(nullptr) with the arena still bound. No state change.
    c.ra8_img_arena_free(null);
    try std.testing.expectEqual(@as(u32, 0), arena.live);

    // V4: C3 true -- a stale pointer released against an already-drained arena.
    c.ra8_img_arena_free(block);
    try std.testing.expectEqual(@as(u32, 0), arena.live);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);

    // V3: C1 true -- non-null pointer released after unbind, so the context is null.
    const live_block = c.ra8_img_arena_malloc(k_block_bytes);
    try std.testing.expect(live_block != null);
    c.ra8_img_arena_unbind();
    c.ra8_img_arena_free(live_block);
    try std.testing.expectEqual(@as(u32, 1), arena.live);
}

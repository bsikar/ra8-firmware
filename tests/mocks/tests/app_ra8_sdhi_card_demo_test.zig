// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: ra8_sdhi_card_demo raw-block round-trip logic (pure).
//! Mirrors examples/ek_ra8d2/hw_pending/ra8_sdhi_card_demo/src/main.c.

const std = @import("std");
const c = @import("mocks_part2_compat");

const k_sdhi_flip_mask: u8 = 0xFF;
const k_sdhi_corrupt_offset: usize = 100;

const k_t_sdhi_block_bytes: u32 = 512;
const k_t_sdhi_prng_seed: u32 = 0xC0FF_EE11;
const k_t_sdhi_prng_mul: u32 = 1_664_525;
const k_t_sdhi_prng_add: u32 = 1_013_904_223;
const k_t_sdhi_prng_byte_shift: u5 = 16;
const k_t_sdhi_byte_mask: u32 = 0xFF;

fn tFill(buf: []u8) void {
    var state: u32 = k_t_sdhi_prng_seed;
    for (buf) |*b| {
        state = (state *% k_t_sdhi_prng_mul) +% k_t_sdhi_prng_add;
        b.* = @truncate((state >> k_t_sdhi_prng_byte_shift) & k_t_sdhi_byte_mask);
    }
}

fn tCompare(payload: []const u8, readback: []const u8) u8 {
    return if (std.mem.eql(u8, payload, readback)) 1 else 0;
}

test "ra8_sdhi_card_demo: LCG payload pattern" {
    _ = c;
    var buf: [k_t_sdhi_block_bytes]u8 = @splat(0);
    tFill(&buf);

    const s0: u32 = (k_t_sdhi_prng_seed *% k_t_sdhi_prng_mul) +% k_t_sdhi_prng_add;
    const b0: u8 = @truncate((s0 >> k_t_sdhi_prng_byte_shift) & k_t_sdhi_byte_mask);
    try std.testing.expectEqual(b0, buf[0]);

    var buf2: [k_t_sdhi_block_bytes]u8 = @splat(0);
    tFill(&buf2);
    try std.testing.expectEqual(@as(u8, 1), tCompare(&buf, &buf2));
}

// MC/DC: Verdict is `memcmp == 0` (single condition, 2 vectors).
test "ra8_sdhi_card_demo: round-trip verdict MC/DC" {
    var payload: [k_t_sdhi_block_bytes]u8 = @splat(0);
    var readback: [k_t_sdhi_block_bytes]u8 = @splat(0);
    tFill(&payload);

    @memcpy(&readback, &payload);
    try std.testing.expectEqual(@as(u8, 1), tCompare(&payload, &readback));

    readback[k_sdhi_corrupt_offset] ^= k_sdhi_flip_mask;
    try std.testing.expectEqual(@as(u8, 0), tCompare(&payload, &readback));
}

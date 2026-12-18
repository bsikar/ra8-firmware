// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_bit_constants.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");

test "bit positions are monotonic" {
    try std.testing.expectEqual(0, c.k_ra8_bit_0);
    try std.testing.expectEqual(7, c.k_ra8_bit_7);
    try std.testing.expectEqual(15, c.k_ra8_bit_15);
    try std.testing.expectEqual(31, c.k_ra8_bit_31);
}

test "byte masks hold" {
    try std.testing.expectEqual(0x0F, c.k_ra8_mask_nibble);
    try std.testing.expectEqual(0xFF, c.k_ra8_mask_byte);
    try std.testing.expectEqual(0xFFFF, c.k_ra8_mask_word);
    try std.testing.expectEqual(0x03, c.k_ra8_mask_lsn2);
    try std.testing.expectEqual(0x1F, c.k_ra8_mask_lsn5);
}

test "bits per integer type" {
    try std.testing.expectEqual(8, c.k_ra8_bits_per_byte);
    try std.testing.expectEqual(16, c.k_ra8_bits_per_u16);
    try std.testing.expectEqual(32, c.k_ra8_bits_per_u32);
    try std.testing.expectEqual(64, c.k_ra8_bits_per_u64);
}

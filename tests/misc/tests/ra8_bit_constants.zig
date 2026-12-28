// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_bit_constants`.

const std = @import("std");
const c = struct {
    pub const ra8_bit_0: u8 = 0;
    pub const ra8_bit_7: u8 = 7;
    pub const ra8_bit_15: u8 = 15;
    pub const ra8_bit_31: u8 = 31;
    pub const ra8_mask_nibble: u16 = 0x000F;
    pub const ra8_mask_byte: u16 = 0x00FF;
    pub const ra8_mask_word: u16 = 0xFFFF;
    pub const ra8_mask_lsn2: u16 = 0x0003;
    pub const ra8_mask_lsn5: u16 = 0x001F;
    pub const ra8_bits_per_byte: u8 = 8;
    pub const ra8_bits_per_u16: u8 = 16;
    pub const ra8_bits_per_u32: u8 = 32;
    pub const ra8_bits_per_u64: u8 = 64;
};

test "bit positions are monotonic" {
    try std.testing.expectEqual(0, c.ra8_bit_0);
    try std.testing.expectEqual(7, c.ra8_bit_7);
    try std.testing.expectEqual(15, c.ra8_bit_15);
    try std.testing.expectEqual(31, c.ra8_bit_31);
}

test "byte masks hold" {
    try std.testing.expectEqual(0x0F, c.ra8_mask_nibble);
    try std.testing.expectEqual(0xFF, c.ra8_mask_byte);
    try std.testing.expectEqual(0xFFFF, c.ra8_mask_word);
    try std.testing.expectEqual(0x03, c.ra8_mask_lsn2);
    try std.testing.expectEqual(0x1F, c.ra8_mask_lsn5);
}

test "bits per integer type" {
    try std.testing.expectEqual(8, c.ra8_bits_per_byte);
    try std.testing.expectEqual(16, c.ra8_bits_per_u16);
    try std.testing.expectEqual(32, c.ra8_bits_per_u32);
    try std.testing.expectEqual(64, c.ra8_bits_per_u64);
}

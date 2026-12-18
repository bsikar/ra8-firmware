//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Packed MSTP id decoders (RA8FW-704). An `ra8_mstp_t` id carries the
//! MSTPCRA..E register index in its high byte and the bit in its low byte.

/// Register index 0..4 (MSTPCRA..E) from a packed id.
pub fn reg(id: u16) u8 {
    return @truncate(id >> 8);
}

/// Bit position from a packed id.
pub fn bit(id: u16) u8 {
    return @truncate(id);
}

// --- tests ---

const std = @import("std");
const ids = @This();

test "register index is the high byte" {
    try std.testing.expectEqual(@as(u8, 0), ids.reg(0x0000));
    try std.testing.expectEqual(@as(u8, 2), ids.reg(0x021F));
    try std.testing.expectEqual(@as(u8, 4), ids.reg(0x0405));
}

test "bit is the low byte" {
    try std.testing.expectEqual(@as(u8, 0x1F), ids.bit(0x021F));
    try std.testing.expectEqual(@as(u8, 5), ids.bit(0x0405));
}

test "full 16-bit range splits cleanly" {
    try std.testing.expectEqual(@as(u8, 0xFF), ids.reg(0xFFFF));
    try std.testing.expectEqual(@as(u8, 0xFF), ids.bit(0xFFFF));
}

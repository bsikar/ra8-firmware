//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Guard shared by the I3C I2C-compatibility delegators (RA8FW-824, was part
//! of ra8_i3c.c). The exports live in src/i3c_compat_abi.zig.

pub const mode_i2c: u8 = 1;
pub const invalid_arg: u16 = 0x103;
pub const invalid_state: u16 = 0x104;

/// `ra8_i3c_chan_state_t`.
pub const Chan = extern struct { initialized: bool, mode: u8 };

/// Channel range then I2C mode, the C order; null when the call may forward.
/// `initialized` is not checked, as in the C.
pub fn guard(chans: []const Chan, channel: u8) ?u16 {
    if (channel >= chans.len) return invalid_arg;
    if (chans[channel].mode != mode_i2c) return invalid_state;
    return null;
}

// --- tests ---

const std = @import("std");
const compat = @This();

test "channel range is checked before the mode" {
    const chans = [_]compat.Chan{.{ .initialized = false, .mode = 0 }};
    try std.testing.expectEqual(@as(?u16, 0x103), compat.guard(&chans, 1));
    try std.testing.expectEqual(@as(?u16, 0x103), compat.guard(&chans, 0xFF));
}

test "native mode is refused with invalid_state" {
    const chans = [_]compat.Chan{.{ .initialized = true, .mode = 0 }};
    try std.testing.expectEqual(@as(?u16, 0x104), compat.guard(&chans, 0));
}

test "I2C mode forwards even before init, as in the C" {
    const chans = [_]compat.Chan{.{ .initialized = false, .mode = compat.mode_i2c }};
    try std.testing.expectEqual(@as(?u16, null), compat.guard(&chans, 0));
}

test "Chan matches the C struct" {
    try std.testing.expectEqual(@as(usize, 2), @sizeOf(compat.Chan));
    try std.testing.expectEqual(@as(usize, 1), @offsetOf(compat.Chan, "mode"));
}

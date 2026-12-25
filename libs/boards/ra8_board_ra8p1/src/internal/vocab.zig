//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared vocabulary for the RA8P1 board-support layer: the `ra8_err_t` values
//! this layer can return, the GPIO level / pull encodings it hands the HAL, and
//! the `ra8_port_pin_t` packing. One place so no module re-spells a magic
//! number.

/// `ra8_err_t` is `enum : uint16_t`.
pub const ErrCode = u16;

/// `ra8_err_t` values this layer returns (libs/core/fw_core/inc/ra8_err.h).
pub const Err = struct {
    pub const ok: ErrCode = 0;
    pub const invalid_arg: ErrCode = 0x103;
    pub const invalid_state: ErrCode = 0x104;
    pub const not_initialized: ErrCode = 0x10F;
};

/// `ra8_level_t` (libs/core/fw_core/inc/ra8_port_constants.h).
pub const Level = struct {
    pub const low: u8 = 0;
    pub const high: u8 = 1;
};

/// `ra8_pin_pull_t`.
pub const Pull = struct {
    pub const none: u8 = 0;
    pub const up: u8 = 1;
};

/// `ra8_port_pin_t`: port in the high byte, pin in the low byte.
pub const Pin = struct {
    pub const none: u16 = 0xFFFF;

    /// `RA8_PIN(port, pin)`.
    pub fn pack(port_id: u8, pin_index: u8) u16 {
        return (@as(u16, port_id) << 8) | @as(u16, pin_index);
    }

    pub fn port(packed_pin: u16) u8 {
        return @truncate(packed_pin >> 8);
    }

    pub fn index(packed_pin: u16) u8 {
        return @truncate(packed_pin);
    }
};

test "Pin.pack, port, and index round-trip corner coordinates" {
    const std = @import("std");
    const p600 = Pin.pack(6, 0);
    try std.testing.expectEqual(@as(u8, 6), Pin.port(p600));
    try std.testing.expectEqual(@as(u8, 0), Pin.index(p600));

    const pa07 = Pin.pack(10, 7);
    try std.testing.expectEqual(@as(u8, 10), Pin.port(pa07));
    try std.testing.expectEqual(@as(u8, 7), Pin.index(pa07));

    try std.testing.expectEqual(@as(u16, 0xFFFF), Pin.pack(0xFF, 0xFF));
    try std.testing.expectEqual(Pin.none, Pin.pack(0xFF, 0xFF));
}

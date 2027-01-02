//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared vocabulary for the RA8P1 board-support layer: `ra8_err_t` codes,
//! GPIO level/pull/mode encodings, clock IDs, USB constants, timing windows,
//! and `ra8_port_pin_t` packing.

/// `ra8_err_t` is `enum : uint16_t`.
pub const ErrCode = u16;

/// `ra8_err_t` values this layer returns or forwards (matching `fw_core`).
pub const Err = struct {
    pub const ok: ErrCode = 0;
    pub const invalid_arg: ErrCode = 0x103;
    pub const invalid_state: ErrCode = 0x104;
    pub const not_supported: ErrCode = 0x107;
    pub const not_initialized: ErrCode = 0x10F;
    pub const hw_init_failed: ErrCode = 0x201;
    pub const null_ptr: ErrCode = 0x504;
};

/// `ra8_level_t` (matching RA8 port level constants).
pub const Level = struct {
    pub const low: u8 = 0;
    pub const high: u8 = 1;
};

/// `ra8_pin_pull_t`.
pub const Pull = struct {
    pub const none: u8 = 0;
    pub const up: u8 = 1;
};

/// `ra8_clock_id_t` members read by board bring-up and console layers.
pub const ClockId = struct {
    pub const cpuclk0: u8 = 0;
    pub const pclka: u8 = 3;
    pub const pclkb: u8 = 4;
    pub const pclkd: u8 = 6;
};

/// USB port/role/speed and MSTP constants (HUM R01UH1064EJ Ch 36/37).
pub const Usb = struct {
    pub const mstp_usbhs: u32 = (1 << 8) | 12;
    pub const speed_fs: u8 = 0;
    pub const speed_hs: u8 = 1;
};

/// Panel reset timing.
pub const Panel = struct {
    pub const reset_pulse_ms: u32 = 10;
};

/// Octo-SPI flash reset timing (tRLRH / tPUW).
pub const Xspi = struct {
    pub const reset_low_ms: u32 = 1;
    pub const reset_high_ms: u32 = 15;
};

/// Arduino header GPIO mode encodings (matching EK-RA8D2).
pub const Arduino = struct {
    pub const mode_input: u8 = 0;
    pub const mode_input_pullup: u8 = 1;
    pub const mode_output: u8 = 2;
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

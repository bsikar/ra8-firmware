//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared vocabulary constants for `ra8_board_fpb_ra4t1`.

const std = @import("std");

pub const ErrCode = u16;

pub const Err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const not_supported: u16 = 0x107;
    pub const hw_timeout: u16 = 0x203;
    pub const gpio_conflict: u16 = 0x205;
    pub const null_ptr: u16 = 0x504;
};

pub const Pin = struct {
    pub inline fn pack(port: u8, bit: u8) u16 {
        return (@as(u16, port) << 8) | @as(u16, bit);
    }

    pub inline fn portOf(pin: u16) u8 {
        return @truncate(pin >> 8);
    }

    pub inline fn bitOf(pin: u16) u8 {
        return @truncate(pin);
    }

    pub inline fn isValid(pin: u16) bool {
        const p = portOf(pin);
        const b = bitOf(pin);
        return (p <= 5 or p == 8) and b <= 15;
    }
};

pub const Io = struct {
    pub const level_low: u8 = 0;
    pub const level_high: u8 = 1;
    pub const pull_none: u8 = 0;
    pub const pull_up: u8 = 1;
};

pub const Arduino = struct {
    pub const mode_input: u8 = 0;
    pub const mode_input_pullup: u8 = 1;
    pub const mode_output: u8 = 2;
};

pub const Psel = struct {
    pub const gpt_a: u8 = 0x03;
    pub const sci_even: u8 = 0x04;
    pub const sci_odd: u8 = 0x05;
    pub const spi: u8 = 0x06;
    pub const i3c: u8 = 0x07;
    pub const canfd: u8 = 0x10;
};

pub const ClockId = struct {
    pub const cpuclk0: u32 = 0;
    pub const iclk: u32 = 0;
    pub const pclka: u32 = 1;
    pub const pclkb: u32 = 2;
    pub const pclkc: u32 = 3;
    pub const pclkd: u32 = 4;
};

test "FPB-RA4T1 vocab pin packing and port validation" {
    const p207 = Pin.pack(2, 7);
    try std.testing.expectEqual(@as(u16, 0x0207), p207);
    try std.testing.expectEqual(@as(u8, 2), Pin.portOf(p207));
    try std.testing.expectEqual(@as(u8, 7), Pin.bitOf(p207));
    try std.testing.expect(Pin.isValid(p207));
    try std.testing.expect(Pin.isValid(Pin.pack(8, 0)));
    try std.testing.expect(!Pin.isValid(Pin.pack(6, 0)));
    try std.testing.expect(!Pin.isValid(Pin.pack(2, 16)));
}

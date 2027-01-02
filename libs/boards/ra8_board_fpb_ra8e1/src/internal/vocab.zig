//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared vocabulary constants for `ra8_board_fpb_ra8e1`.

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
    pub const iic: u8 = 0x07;
    pub const canfd: u8 = 0x10;
};

pub const ClockId = struct {
    pub const cpuclk0: u32 = 0;
    pub const iclk: u32 = 0;
    pub const pclka: u32 = 1;
    pub const pclkb: u32 = 2;
    pub const pclkc: u32 = 3;
    pub const pclkd: u32 = 4;
    pub const pclke: u32 = 5;
};

test "vocab pin packing round-trips port and bit" {
    const p404 = Pin.pack(4, 4);
    try std.testing.expectEqual(@as(u16, 0x0404), p404);
    try std.testing.expectEqual(@as(u8, 4), Pin.portOf(p404));
    try std.testing.expectEqual(@as(u8, 4), Pin.bitOf(p404));
}

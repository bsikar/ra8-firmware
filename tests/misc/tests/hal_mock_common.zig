// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared pure-Zig port/pin and I2C bus-ops declarations for `tests/misc/tests/*_helpers.zig`.

const err = @import("fw_core").err;

pub const Ra8Err = err.Err;

pub const Ra8Port = u8;
pub const ra8_port_0: Ra8Port = 0;
pub const ra8_port_1: Ra8Port = 1;
pub const ra8_port_2: Ra8Port = 2;
pub const ra8_port_3: Ra8Port = 3;
pub const ra8_port_4: Ra8Port = 4;
pub const ra8_port_5: Ra8Port = 5;
pub const ra8_port_6: Ra8Port = 6;
pub const ra8_port_7: Ra8Port = 7;
pub const ra8_port_8: Ra8Port = 8;
pub const ra8_port_9: Ra8Port = 9;
pub const ra8_port_10: Ra8Port = 10;
pub const ra8_port_11: Ra8Port = 11;
pub const ra8_port_12: Ra8Port = 12;
pub const ra8_port_13: Ra8Port = 13;
pub const ra8_port_14: Ra8Port = 14;
pub const ra8_port_count: Ra8Port = 15;
pub const ra8_port_max: Ra8Port = 14;

pub const Ra8Pin = u8;
pub const ra8_pin_0: Ra8Pin = 0;
pub const ra8_pin_1: Ra8Pin = 1;
pub const ra8_pin_2: Ra8Pin = 2;
pub const ra8_pin_3: Ra8Pin = 3;
pub const ra8_pin_4: Ra8Pin = 4;
pub const ra8_pin_5: Ra8Pin = 5;
pub const ra8_pin_6: Ra8Pin = 6;
pub const ra8_pin_7: Ra8Pin = 7;
pub const ra8_pin_8: Ra8Pin = 8;
pub const ra8_pin_9: Ra8Pin = 9;
pub const ra8_pin_10: Ra8Pin = 10;
pub const ra8_pin_11: Ra8Pin = 11;
pub const ra8_pin_12: Ra8Pin = 12;
pub const ra8_pin_13: Ra8Pin = 13;
pub const ra8_pin_14: Ra8Pin = 14;
pub const ra8_pin_15: Ra8Pin = 15;
pub const ra8_pin_count: Ra8Pin = 16;
pub const ra8_pin_max: Ra8Pin = 15;

pub const Ra8PortPin = u16;
pub const ra8_pin_none: Ra8PortPin = 0xFFFF;
pub const ra8_pin_led1: Ra8PortPin = 0x0600;
pub const ra8_pin_led2: Ra8PortPin = 0x0303;
pub const ra8_pin_led3: Ra8PortPin = 0x0A07;
pub const ra8_pin_lcd_reset_l: Ra8PortPin = 0x0606;
pub const ra8_pin_lcd_blen: Ra8PortPin = 0x050E;

pub inline fn RA8_PIN(port: anytype, pin: anytype) Ra8PortPin {
    return (@as(u16, @intCast(port)) << 8) | @as(u16, @intCast(pin));
}

pub inline fn RA8_PIN_PORT(p: anytype) Ra8Port {
    return @truncate((@as(u16, @intCast(p)) >> 8) & 0xFF);
}

pub inline fn RA8_PIN_PIN(p: anytype) Ra8Pin {
    return @truncate(@as(u16, @intCast(p)) & 0xFF);
}

pub const ra8_i2c_speed_standard: u32 = 100_000;

pub const Ra8I2cBusOps = extern struct {
    write: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, bool) Ra8Err = null,
    read: ?*const fn (?*anyopaque, u8, ?[*]u8, u32) Ra8Err = null,
    transfer: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, ?[*]u8, u32) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

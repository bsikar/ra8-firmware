//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The three user LEDs. UM Table 24 p 31.

const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;
const vocab = @import("vocab.zig");

const Err = vocab.Err;
const Level = vocab.Level;
const Pin = vocab.Pin;

/// LED1 blue (P600, jumper E27), LED2 green (P303, E26), LED3 red (PA07, E28).
pub const pins = [_]u16{
    Pin.pack(6, 0),
    Pin.pack(3, 3),
    Pin.pack(10, 7),
};

pub fn pinOf(led: u8) ?u16 {
    if (led >= pins.len) return null;
    return pins[led];
}

pub fn readPin(led: u8, out_pin: *u16) u16 {
    const pin = pinOf(led) orelse return Err.invalid_arg;
    out_pin.* = pin;
    return Err.ok;
}

pub fn init(led: u8) u16 {
    const pin = pinOf(led) orelse return Err.invalid_arg;
    return hal.ra8_gpio_output_init(pin, Level.low);
}

pub fn on(led: u8) u16 {
    const pin = pinOf(led) orelse return Err.invalid_arg;
    return hal.ra8_gpio_write(pin, Level.high);
}

pub fn off(led: u8) u16 {
    const pin = pinOf(led) orelse return Err.invalid_arg;
    return hal.ra8_gpio_write(pin, Level.low);
}

pub fn toggle(led: u8) u16 {
    const pin = pinOf(led) orelse return Err.invalid_arg;
    return hal.ra8_gpio_toggle(pin);
}

test "three LEDs, on the pins the UM lists" {
    try std.testing.expectEqual(@as(usize, 3), leds.pins.len);
    // LED1 blue P600, LED2 green P303, LED3 red PA07 (port 10, pin 7).
    try std.testing.expectEqual(@as(u16, 0x0600), leds.pins[0]);
    try std.testing.expectEqual(@as(u16, 0x0303), leds.pins[1]);
    try std.testing.expectEqual(@as(u16, 0x0A07), leds.pins[2]);
}

const std = @import("std");
const leds = @This();

var last_pin: u16 = 0xFFFF;
var last_level: u32 = 0xFFFF_FFFF;
var toggles: u32 = 0;
var init_calls: u32 = 0;
var err_to_return: u16 = 0;

fn mockGpioOutputInit(pin: u16, init_level: u8) u16 {
    init_calls += 1;
    last_pin = pin;
    last_level = init_level;
    return err_to_return;
}

fn mockGpioWrite(pin: u16, level: u8) u16 {
    last_pin = pin;
    last_level = level;
    return err_to_return;
}

fn mockGpioToggle(pin: u16) u16 {
    toggles += 1;
    last_pin = pin;
    return err_to_return;
}

fn reset() void {
    leds.setHooks(.{
        .gpio_output_init = &mockGpioOutputInit,
        .gpio_write = &mockGpioWrite,
        .gpio_toggle = &mockGpioToggle,
    });
    last_pin = 0xFFFF;
    last_level = 0xFFFF_FFFF;
    toggles = 0;
    init_calls = 0;
    err_to_return = 0;
}

test "pinOf refuses an id past the end" {
    try std.testing.expect(leds.pinOf(0) != null);
    try std.testing.expect(leds.pinOf(2) != null);
    try std.testing.expect(leds.pinOf(3) == null);
    try std.testing.expect(leds.pinOf(255) == null);
}

test "readPin writes the pin and leaves it alone on a bad id" {
    var pin: u16 = 0xDEAD;
    try std.testing.expectEqual(@as(u32, 0), leds.readPin(1, &pin));
    try std.testing.expectEqual(@as(u16, 0x0303), pin);

    pin = 0xDEAD;
    try std.testing.expect(leds.readPin(9, &pin) != 0);
    try std.testing.expectEqual(@as(u16, 0xDEAD), pin);
}

test "init drives the pin low so a fresh LED is dark" {
    reset();
    try std.testing.expectEqual(@as(u32, 0), leds.init(2));
    try std.testing.expectEqual(@as(u32, 1), init_calls);
    try std.testing.expectEqual(@as(u16, 0x0A07), last_pin);
    try std.testing.expectEqual(@as(u32, 0), last_level);
}

test "on and off drive high and low" {
    reset();
    _ = leds.on(0);
    try std.testing.expectEqual(@as(u16, 0x0600), last_pin);
    try std.testing.expectEqual(@as(u32, 1), last_level);

    _ = leds.off(0);
    try std.testing.expectEqual(@as(u32, 0), last_level);
}

test "toggle goes to the toggle primitive, not a read-modify-write" {
    reset();
    try std.testing.expectEqual(@as(u32, 0), leds.toggle(1));
    try std.testing.expectEqual(@as(u32, 1), toggles);
    try std.testing.expectEqual(@as(u16, 0x0303), last_pin);
}

test "a bad id never reaches the GPIO layer" {
    reset();
    try std.testing.expect(leds.init(3) != 0);
    try std.testing.expect(leds.on(3) != 0);
    try std.testing.expect(leds.off(3) != 0);
    try std.testing.expect(leds.toggle(3) != 0);
    try std.testing.expectEqual(@as(u32, 0), init_calls);
    try std.testing.expectEqual(@as(u32, 0), toggles);
    try std.testing.expectEqual(@as(u16, 0xFFFF), last_pin);
}

test "a GPIO failure is passed back, not swallowed" {
    reset();
    err_to_return = 0x301;
    try std.testing.expectEqual(@as(u32, 0x301), leds.on(0));
    try std.testing.expectEqual(@as(u32, 0x301), leds.init(0));
    try std.testing.expectEqual(@as(u32, 0x301), leds.toggle(0));
}

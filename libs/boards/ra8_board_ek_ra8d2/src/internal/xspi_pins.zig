//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The Octo-SPI flash bus: the IS25LX512M reset strap and the twelve OCTA
//! pins. UM Table 29 p 35.

const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;
const vocab = @import("vocab.zig");

const Err = vocab.Err;
const Level = vocab.Level;
const Pin = vocab.Pin;
const Psel = vocab.Psel;
const Xspi = vocab.Xspi;

/// CS, CK, DQS, DQ0..DQ7. RESET_L is deliberately not here: it is an
/// active-low GPIO strap, not a peripheral function.
pub const bus = [_]u16{
    Pin.pack(1, 4),
    Pin.pack(8, 8),
    Pin.pack(8, 1),
    Pin.pack(1, 0),
    Pin.pack(8, 3),
    Pin.pack(1, 3),
    Pin.pack(1, 1),
    Pin.pack(1, 2),
    Pin.pack(8, 0),
    Pin.pack(8, 2),
    Pin.pack(8, 4),
};

pub const reset_pin: u16 = Pin.pack(1, 6);

/// Reset strap first, while the pin is still GPIO, then the bus.
///
/// The post-release wait is tPUW from the datasheet's power-up window, not
/// the much shorter reset recovery: from a cold boot the controller could
/// otherwise clock RDID before the internal regulator was stable, the part
/// would silently NAK, and CMDCMP would never assert.
pub fn init() u16 {
    var err = hal.ra8_gpio_output_init(reset_pin, Level.low);
    if (err != Err.ok) return err;
    hal.ra8_delay_ms(Xspi.reset_low_ms);

    err = hal.ra8_gpio_write(reset_pin, Level.high);
    if (err != Err.ok) return err;
    hal.ra8_delay_ms(Xspi.reset_high_ms);

    for (bus) |pin| {
        err = hal.ra8_pfs_route_peripheral(pin, Psel.qspi, "ra8_board.xspi");
        if (err != Err.ok) return err;
    }
    return Err.ok;
}

test "eleven bus pins, and RESET_L is not one of them" {
    try std.testing.expectEqual(@as(usize, 11), xspi_pins.bus.len);
    for (xspi_pins.bus) |pin| try std.testing.expect(pin != xspi_pins.reset_pin);
    // RESET_L is P106, a plain GPIO strap.
    try std.testing.expectEqual(@as(u16, 0x0106), xspi_pins.reset_pin);
}

const std = @import("std");
const xspi_pins = @This();

var routed: [16]u16 = undefined;
var routed_psel: [16]u32 = undefined;
var routed_count: usize = 0;
var gpio_steps: usize = 0;
var last_gpio_pin: u16 = 0xFFFF;
var last_gpio_level: u32 = 0xFFFF_FFFF;
var delays: [4]u32 = .{ 0, 0, 0, 0 };
var delay_count: usize = 0;
var route_fail_at: usize = 0xFF;
var gpio_err: u16 = 0;

fn mockPfsRoute(pin: u16, psel: u8, owner: [*:0]const u8) u16 {
    _ = owner;
    if (routed_count < routed.len) {
        routed[routed_count] = pin;
        routed_psel[routed_count] = psel;
    }
    routed_count += 1;
    return if (routed_count - 1 == route_fail_at) 0x305 else 0;
}

fn mockGpioOutputInit(pin: u16, init_level: u8) u16 {
    gpio_steps += 1;
    last_gpio_pin = pin;
    last_gpio_level = init_level;
    return gpio_err;
}

fn mockGpioWrite(pin: u16, level: u8) u16 {
    gpio_steps += 1;
    last_gpio_pin = pin;
    last_gpio_level = level;
    return gpio_err;
}

fn mockDelayMs(milliseconds: u32) void {
    if (delay_count < delays.len) delays[delay_count] = milliseconds;
    delay_count += 1;
}

fn reset() void {
    xspi_pins.setHooks(.{
        .pfs_route_peripheral = &mockPfsRoute,
        .gpio_output_init = &mockGpioOutputInit,
        .gpio_write = &mockGpioWrite,
        .delay_ms = &mockDelayMs,
    });
    routed_count = 0;
    gpio_steps = 0;
    delay_count = 0;
    route_fail_at = 0xFF;
    gpio_err = 0;
}

test "the bus pins are the OCTA set from the UM table" {
    // CS P104, CK P808, DQS P801, then DQ0..DQ7.
    try std.testing.expectEqual(@as(u16, 0x0104), xspi_pins.bus[0]);
    try std.testing.expectEqual(@as(u16, 0x0808), xspi_pins.bus[1]);
    try std.testing.expectEqual(@as(u16, 0x0801), xspi_pins.bus[2]);
    try std.testing.expectEqual(@as(u16, 0x0100), xspi_pins.bus[3]);
    try std.testing.expectEqual(@as(u16, 0x0804), xspi_pins.bus[10]);
}

test "no bus pin is listed twice" {
    for (xspi_pins.bus, 0..) |a, i| {
        for (xspi_pins.bus[i + 1 ..]) |b| try std.testing.expect(a != b);
    }
}

test "init straps reset before routing anything" {
    reset();
    try std.testing.expectEqual(@as(u32, 0), xspi_pins.init());
    try std.testing.expectEqual(@as(usize, 2), gpio_steps);
    try std.testing.expectEqual(@as(usize, 11), routed_count);
    // Both GPIO steps are the strap, so the last one is still RESET_L.
    try std.testing.expectEqual(xspi_pins.reset_pin, last_gpio_pin);
    try std.testing.expectEqual(@as(u32, 1), last_gpio_level);
}

test "every bus pin is routed to the xSPI function" {
    reset();
    _ = xspi_pins.init();
    try std.testing.expectEqual(@as(usize, 11), routed_count);
    for (0..routed_count) |i| {
        try std.testing.expectEqual(@as(u32, 0x1C), routed_psel[i]);
        try std.testing.expectEqual(xspi_pins.bus[i], routed[i]);
    }
}

test "the release wait is the power-up window, not the reset recovery" {
    reset();
    _ = xspi_pins.init();
    try std.testing.expectEqual(@as(usize, 2), delay_count);
    try std.testing.expectEqual(@as(u32, 1), delays[0]);
    try std.testing.expectEqual(@as(u32, 15), delays[1]);
}

test "a GPIO failure on the strap stops before the bus is routed" {
    reset();
    gpio_err = 0x306;
    try std.testing.expectEqual(@as(u32, 0x306), xspi_pins.init());
    try std.testing.expectEqual(@as(usize, 0), routed_count);
}

test "a routing failure stops the loop at the failing pin" {
    reset();
    route_fail_at = 3;
    try std.testing.expectEqual(@as(u32, 0x305), xspi_pins.init());
    try std.testing.expectEqual(@as(usize, 4), routed_count);
}

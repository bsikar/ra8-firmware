//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Getting the system I2C bus into a state where U15 can answer: clock a
//! wedged peripheral off SDA, enable the board's pull-ups, then hand
//! P512/P511 to the IIC1 mux in open-drain mode.
//!
//! U15 sits on RIIC channel 1, P512 (SCL1) and P511 (SDA1), not on the I3C
//! pair P400/P401. An earlier wiring talked to the wrong peripheral, which
//! is why every U15 access timed out.

const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;
const vocab = @import("vocab.zig");

const Err = vocab.Err;
const Io = vocab.Io;
const IoExpander = vocab.IoExpander;
const Pin = vocab.Pin;

pub const scl: u16 = Pin.pack(5, 12);
pub const sda: u16 = Pin.pack(5, 11);

/// UM Table 23: the SCL1/SDA1 pull-ups are routed through P109 and P311. In
/// I2C mode both must be driven high or the open-drain bus never reaches a
/// valid high level and nothing can ACK.
pub const pullup_a: u16 = Pin.pack(1, 9);
pub const pullup_b: u16 = Pin.pack(3, 11);

/// Roughly one SCL half-period. The recovery clocks do not need precise
/// timing, and this avoids depending on `ra8_time` being up this early.
fn settle() void {
    var i: u32 = 0;
    while (i < IoExpander.recover_spins) : (i += 1) {
        asm volatile ("nop");
    }
}

/// Bit-bang up to nine SCL clocks to free a wedged bus, then frame a STOP
/// and release both pins for the IIC mux. An aborted transfer can leave a
/// peripheral holding SDA low mid-byte, and every START fails until it is
/// clocked out.
pub fn recover() u16 {
    const scl_err = hal.ra8_gpio_output_init(scl, Io.level_high);
    if (scl_err != Err.ok) return scl_err;

    const sda_err = hal.ra8_gpio_input_init(sda, Io.pull_up);
    if (sda_err != Err.ok) {
        _ = hal.ra8_gpio_release(scl);
        return sda_err;
    }

    var pulse: u32 = 0;
    while (pulse < IoExpander.recover_pulses) : (pulse += 1) {
        var level: u32 = Io.level_low;
        if (hal.ra8_gpio_read(sda, &level) == Err.ok and level == Io.level_high) break;
        _ = hal.ra8_gpio_write(scl, Io.level_low);
        settle();
        _ = hal.ra8_gpio_write(scl, Io.level_high);
        settle();
    }

    // STOP is SDA rising while SCL is high: it ends any partial frame.
    _ = hal.ra8_gpio_release(sda);
    _ = hal.ra8_gpio_output_init(sda, Io.level_low);
    settle();
    _ = hal.ra8_gpio_write(scl, Io.level_high);
    _ = hal.ra8_gpio_write(sda, Io.level_high);
    settle();
    _ = hal.ra8_gpio_release(sda);
    _ = hal.ra8_gpio_release(scl);
    return Err.ok;
}

/// Drive both pull-up enables high. Runs before the route, so the bus is
/// pulled up the instant the IIC mux takes the pins.
pub fn enablePullups() u16 {
    const err = hal.ra8_gpio_output_init(pullup_a, Io.level_high);
    if (err != Err.ok) return err;
    return hal.ra8_gpio_output_init(pullup_b, Io.level_high);
}

/// Route both pins to IIC1 with N-channel open drain. The PFS route leaves
/// NCODR clear, so each pin takes a route and an open-drain write.
pub fn routePins() u16 {
    var err = hal.ra8_pfs_route_peripheral(scl, vocab.Psel.iic, "ra8_board.io_exp.scl1");
    if (err != Err.ok) return err;
    err = hal.ra8_mpc_set_open_drain(5, 12, true);
    if (err != Err.ok) return err;
    err = hal.ra8_pfs_route_peripheral(sda, vocab.Psel.iic, "ra8_board.io_exp.sda1");
    if (err != Err.ok) return err;
    return hal.ra8_mpc_set_open_drain(5, 11, true);
}

test "the bus is P512 and P511, not the I3C pair" {
    try std.testing.expectEqual(@as(u16, (5 << 8) | 12), io_exp_bus.scl);
    try std.testing.expectEqual(@as(u16, (5 << 8) | 11), io_exp_bus.sda);
}

const std = @import("std");
const io_exp_bus = @This();

const ok: u32 = 0;
const gpio_conflict: u32 = 0x205;

const level_low: u32 = 0;
const level_high: u32 = 1;

var out_init_calls: usize = 0;
var in_init_calls: usize = 0;
var release_calls: usize = 0;
var scl_pulses: usize = 0;
var routes: usize = 0;
var open_drains: usize = 0;
var last_route_pin: u16 = 0;
var last_od_port: u32 = 0xFF;
var last_od_pin: u32 = 0xFF;
var sda_level: u32 = level_low;
var sda_high_after: usize = 0xFF;
var out_init_fail_at: usize = 0xFF;
var in_init_fails: bool = false;
var route_fail_at: usize = 0xFF;
var od_fail_at: usize = 0xFF;

fn reset() void {
    io_exp_bus.setHooks(.{
        .gpio_output_init = &mockGpioOutputInit,
        .gpio_input_init = &mockGpioInputInit,
        .gpio_read = &mockGpioRead,
        .gpio_write = &mockGpioWrite,
        .gpio_release = &mockGpioRelease,
        .pfs_route_peripheral = &mockPfsRoute,
        .mpc_set_open_drain = &mockMpcOpenDrain,
    });
    out_init_calls = 0;
    in_init_calls = 0;
    release_calls = 0;
    scl_pulses = 0;
    routes = 0;
    open_drains = 0;
    sda_level = level_low;
    sda_high_after = 0xFF;
    out_init_fail_at = 0xFF;
    in_init_fails = false;
    route_fail_at = 0xFF;
    od_fail_at = 0xFF;
}

fn mockGpioOutputInit(pin: u16, init_level: u8) u16 {
    _ = pin;
    _ = init_level;
    defer out_init_calls += 1;
    if (out_init_calls == out_init_fail_at) return gpio_conflict;
    return ok;
}

fn mockGpioInputInit(pin: u16, pull: u8) u16 {
    _ = pin;
    _ = pull;
    in_init_calls += 1;
    return if (in_init_fails) gpio_conflict else ok;
}

fn mockGpioRead(pin: u16, out_level: *u8) u16 {
    _ = pin;
    out_level.* = @intCast(if (scl_pulses >= sda_high_after) level_high else sda_level);
    return ok;
}

fn mockGpioWrite(pin: u16, level: u8) u16 {
    if (pin == io_exp_bus.scl and level == level_low) scl_pulses += 1;
    return ok;
}

fn mockGpioRelease(pin: u16) u16 {
    _ = pin;
    release_calls += 1;
    return ok;
}

fn mockPfsRoute(pin: u16, psel: u8, owner: [*:0]const u8) u16 {
    _ = psel;
    _ = owner;
    defer routes += 1;
    last_route_pin = pin;
    if (routes == route_fail_at) return gpio_conflict;
    return ok;
}

fn mockMpcOpenDrain(port: u8, pin_index: u8, enable: bool) u16 {
    _ = enable;
    defer open_drains += 1;
    last_od_port = port;
    last_od_pin = pin_index;
    if (open_drains == od_fail_at) return gpio_conflict;
    return ok;
}

test "the pull-up enables are P109 and P311" {
    try std.testing.expectEqual(@as(u16, (1 << 8) | 9), io_exp_bus.pullup_a);
    try std.testing.expectEqual(@as(u16, (3 << 8) | 11), io_exp_bus.pullup_b);
}

test "recovery on a free bus reports ok" {
    reset();
    sda_high_after = 0;
    try std.testing.expectEqual(ok, io_exp_bus.recover());
}

test "a bus already free is not clocked at all" {
    reset();
    sda_high_after = 0;
    _ = io_exp_bus.recover();
    try std.testing.expectEqual(@as(usize, 0), scl_pulses);
}

test "a wedged bus is clocked up to nine times" {
    reset();
    _ = io_exp_bus.recover();
    try std.testing.expectEqual(@as(usize, 9), scl_pulses);
}

test "clocking stops as soon as the peripheral lets go of SDA" {
    reset();
    sda_high_after = 3;
    _ = io_exp_bus.recover();
    try std.testing.expectEqual(@as(usize, 3), scl_pulses);
}

test "both pins are released when recovery ends" {
    reset();
    sda_high_after = 0;
    _ = io_exp_bus.recover();
    try std.testing.expect(release_calls >= 2);
}

test "a refused SCL claim aborts recovery" {
    reset();
    out_init_fail_at = 0;
    try std.testing.expectEqual(gpio_conflict, io_exp_bus.recover());
}

test "a refused SDA claim releases the SCL pin again" {
    reset();
    in_init_fails = true;
    try std.testing.expectEqual(gpio_conflict, io_exp_bus.recover());
    try std.testing.expectEqual(@as(usize, 1), release_calls);
}

test "both pull-up enables are driven" {
    reset();
    try std.testing.expectEqual(ok, io_exp_bus.enablePullups());
    try std.testing.expectEqual(@as(usize, 2), out_init_calls);
}

test "a refused first pull-up skips the second" {
    reset();
    out_init_fail_at = 0;
    try std.testing.expectEqual(gpio_conflict, io_exp_bus.enablePullups());
    try std.testing.expectEqual(@as(usize, 1), out_init_calls);
}

test "a refused second pull-up is reported" {
    reset();
    out_init_fail_at = 1;
    try std.testing.expectEqual(gpio_conflict, io_exp_bus.enablePullups());
}

test "routing claims both pins and sets open drain on both" {
    reset();
    try std.testing.expectEqual(ok, io_exp_bus.routePins());
    try std.testing.expectEqual(@as(usize, 2), routes);
    try std.testing.expectEqual(@as(usize, 2), open_drains);
}

test "the data pin is routed after the clock pin" {
    reset();
    _ = io_exp_bus.routePins();
    try std.testing.expectEqual(io_exp_bus.sda, last_route_pin);
}

test "open drain lands on port 5 pins 12 and 11" {
    reset();
    _ = io_exp_bus.routePins();
    try std.testing.expectEqual(@as(u32, 5), last_od_port);
    try std.testing.expectEqual(@as(u32, 11), last_od_pin);
}

test "a refused clock route stops before any open drain" {
    reset();
    route_fail_at = 0;
    try std.testing.expectEqual(gpio_conflict, io_exp_bus.routePins());
    try std.testing.expectEqual(@as(usize, 0), open_drains);
}

test "a refused clock open-drain stops before the data route" {
    reset();
    od_fail_at = 0;
    try std.testing.expectEqual(gpio_conflict, io_exp_bus.routePins());
    try std.testing.expectEqual(@as(usize, 1), routes);
}

test "a refused data open-drain is reported" {
    reset();
    od_fail_at = 1;
    try std.testing.expectEqual(gpio_conflict, io_exp_bus.routePins());
}

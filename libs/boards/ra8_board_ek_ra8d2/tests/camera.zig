//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The J35 adapter: the U15 latch, the CEU route table, the reset pulse, and
//! the SCCB bus binding.
//!
//! The two `ra8_io` entry points are weak at link time. A test binary either
//! defines them or it does not, and it cannot be both, so these fakes stand
//! in for the linked case; the unlinked case is a link-time property and is
//! exercised by an app that omits `ra8_io`, not here.

const std = @import("std");
const camera = @import("camera");

const Err = struct {
    const ok: u32 = 0;
    const not_found: u32 = 0x106;
};

var routed_pins: [16]u16 = undefined;
var routed: usize = 0;
var routed_psel: u32 = 0xFFFF;
var routed_owner: []const u8 = "";
var route_fail_at: usize = 0xFF;

var gpio_init_pin: u16 = 0;
var gpio_init_level: u32 = 0xFF;
var gpio_init_err: u16 = Err.ok;
var gpio_write_pin: u16 = 0;
var gpio_write_level: u32 = 0xFF;
var gpio_write_err: u16 = Err.ok;

var delays: [8]u32 = undefined;
var delay_count: usize = 0;

var latch_output: u8 = 0;
var latch_mask: u8 = 0;
var latch_err: u16 = Err.ok;

var bind_channel: u8 = 0xFF;
var bind_bus: ?*const anyopaque = null;
var bind_err: u16 = Err.ok;
var as_ops_bus: ?*const anyopaque = null;
var as_ops_err: u16 = Err.ok;
var as_ops_called: bool = false;

fn reset() void {
    camera.setHooks(.{
        .i2c_bus_bind_riic = &fakeI2cBindRiic,
        .i2c_bus_as_ops = &fakeI2cAsOps,
        .pfs_route_peripheral = &mockPfsRoute,
        .gpio_output_init = &mockGpioOutputInit,
        .gpio_write = &mockGpioWrite,
        .delay_ms = &mockDelayMs,
        .i2c_write = &mockI2cWrite,
        .i2c_init = &mockI2cInit,
        .gpio_input_init = &mockGpioInputInit,
        .gpio_read = &mockGpioRead,
        .gpio_release = &mockGpioRelease,
        .mpc_set_open_drain = &mockMpcOpenDrain,
    });
    routed = 0;
    route_fail_at = 0xFF;
    gpio_init_err = Err.ok;
    gpio_write_err = Err.ok;
    gpio_init_level = 0xFF;
    gpio_write_level = 0xFF;
    delay_count = 0;
    latch_err = Err.ok;
    bind_err = Err.ok;
    as_ops_err = Err.ok;
    as_ops_called = false;
    bind_channel = 0xFF;
}

fn mockPfsRoute(pin: u16, psel: u8, owner: [*:0]const u8) u16 {
    if (routed == route_fail_at) return Err.not_found;
    routed_pins[routed] = pin;
    routed += 1;
    routed_psel = psel;
    routed_owner = std.mem.span(owner);
    return Err.ok;
}

fn mockGpioOutputInit(pin: u16, init_level: u8) u16 {
    gpio_init_pin = pin;
    gpio_init_level = init_level;
    return gpio_init_err;
}

fn mockGpioWrite(pin: u16, level: u8) u16 {
    gpio_write_pin = pin;
    gpio_write_level = level;
    return gpio_write_err;
}

fn mockDelayMs(milliseconds: u32) void {
    delays[delay_count] = milliseconds;
    delay_count += 1;
}

// The U15 expander now lives in this archive, so the latch is observed where
// it actually reaches the part: the output-latch and direction register
// writes of the 0x43 device. Register numbers are the PI4IOE5V6408's.
const u15_addr_7b: u8 = 0x43;
const u15_reg_iodir: u8 = 0x03;
const u15_reg_output: u8 = 0x05;

fn mockI2cWrite(channel: u8, addr_7b: u8, data: [*]const u8, len: usize, send_stop: bool) u16 {
    _ = channel;
    _ = send_stop;
    if (latch_err != Err.ok) return latch_err;
    if (addr_7b != u15_addr_7b or len != 2) return Err.ok;
    switch (data[0]) {
        u15_reg_output => latch_output = data[1],
        u15_reg_iodir => latch_mask = data[1],
        else => {},
    }
    return Err.ok;
}

fn mockI2cInit(channel: u8, cfg: *const camera.hooks.I2cCfg) u16 {
    _ = channel;
    _ = cfg;
    return Err.ok;
}

fn mockGpioInputInit(pin: u16, pull: u8) u16 {
    _ = pin;
    _ = pull;
    return Err.ok;
}

fn mockGpioRead(pin: u16, out_level: *u8) u16 {
    _ = pin;
    out_level.* = 1;
    return Err.ok;
}

fn mockGpioRelease(pin: u16) u16 {
    _ = pin;
    return Err.ok;
}

fn mockMpcOpenDrain(port: u8, pin_index: u8, enable: bool) u16 {
    _ = port;
    _ = pin_index;
    _ = enable;
    return Err.ok;
}

fn fakeI2cBindRiic(bus: *camera.hooks.IoI2cBus, channel: u8) u16 {
    bind_bus = bus;
    bind_channel = channel;
    return bind_err;
}

fn fakeI2cAsOps(bus: *const camera.hooks.IoI2cBus, out: *camera.hooks.I2cBusOps) u16 {
    _ = out;
    as_ops_bus = bus;
    as_ops_called = true;
    return as_ops_err;
}

test "the latch is thrown with the SW4-6 override bit only" {
    reset();
    try std.testing.expectEqual(Err.ok, camera.selectParallel());
    try std.testing.expectEqual(0xDF, latch_output);
    try std.testing.expectEqual(0x20, latch_mask);
}

test "a refused latch is returned as-is" {
    reset();
    latch_err = Err.not_found;
    try std.testing.expectEqual(Err.not_found, camera.selectParallel());
}

test "every CEU pin is routed, in map order, to the CEU function" {
    reset();
    try std.testing.expectEqual(Err.ok, camera.routeParallelPins());
    try std.testing.expectEqual(11, routed);

    const want = [_]u16{
        0x0400, 0x0902, 0x0405, 0x0406, 0x0700, 0x0701,
        0x0702, 0x0703, 0x0B02, 0x0B03, 0x0B04,
    };
    try std.testing.expectEqualSlices(u16, &want, routed_pins[0..routed]);
    try std.testing.expectEqual(0x0F, routed_psel);
    try std.testing.expectEqualStrings("board.camera.ceu", routed_owner);
}

test "routing stops at the pin that actually clashed" {
    reset();
    route_fail_at = 4;
    try std.testing.expectEqual(Err.not_found, camera.routeParallelPins());
    try std.testing.expectEqual(4, routed);
}

test "neither XCLK nor reset is in the CEU route table" {
    reset();
    _ = camera.routeParallelPins();
    for (routed_pins[0..routed]) |pin| {
        try std.testing.expect(pin != 0x0501);
        try std.testing.expect(pin != 0x0709);
    }
}

test "reset drives P709 low, holds, releases, holds again" {
    reset();
    try std.testing.expectEqual(Err.ok, camera.reset());
    try std.testing.expectEqual(0x0709, gpio_init_pin);
    try std.testing.expectEqual(0, gpio_init_level);
    try std.testing.expectEqual(0x0709, gpio_write_pin);
    try std.testing.expectEqual(1, gpio_write_level);
    try std.testing.expectEqual(2, delay_count);
    try std.testing.expectEqual(20, delays[0]);
    try std.testing.expectEqual(20, delays[1]);
}

test "a failed reset drive leaves the line unheld" {
    reset();
    gpio_init_err = Err.not_found;
    try std.testing.expectEqual(Err.not_found, camera.reset());
    try std.testing.expectEqual(0, delay_count);

    reset();
    gpio_write_err = Err.not_found;
    try std.testing.expectEqual(Err.not_found, camera.reset());
    try std.testing.expectEqual(1, delay_count);
}

test "the delay hook ignores its context and forwards the interval" {
    reset();
    camera.delayMs(null, 7);
    try std.testing.expectEqual(1, delay_count);
    try std.testing.expectEqual(7, delays[0]);
}

test "the SCCB bus binds RIIC1 and is published through the same storage" {
    reset();
    var ops: camera.I2cBusOps = undefined;
    try std.testing.expectEqual(Err.ok, camera.i2cOps(&ops));
    try std.testing.expectEqual(1, bind_channel);
    try std.testing.expect(as_ops_called);
    try std.testing.expectEqual(@intFromPtr(camera.boundBus()), @intFromPtr(bind_bus.?));
    try std.testing.expectEqual(@intFromPtr(bind_bus.?), @intFromPtr(as_ops_bus.?));
}

test "a failed bind is returned without publishing anything" {
    reset();
    var ops: camera.I2cBusOps = undefined;
    bind_err = Err.not_found;
    try std.testing.expectEqual(Err.not_found, camera.i2cOps(&ops));
    try std.testing.expect(!as_ops_called);
}

test "the publish result is the call's result" {
    reset();
    var ops: camera.I2cBusOps = undefined;
    as_ops_err = Err.not_found;
    try std.testing.expectEqual(Err.not_found, camera.i2cOps(&ops));
    try std.testing.expect(as_ops_called);
}

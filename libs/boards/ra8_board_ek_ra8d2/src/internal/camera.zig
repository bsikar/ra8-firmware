//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The J35 camera adapter: throw the U15 latch to the parallel DVP, route the
//! CEU pins, pulse the sensor's reset, and publish RIIC1 as the SCCB bus the
//! sensor driver talks over.

const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");
const io_expander = @import("io_expander.zig");
const pins = @import("camera_pins.zig");
const vocab = @import("vocab.zig");

const Err = vocab.Err;

pub const I2cBusOps = hal.I2cBusOps;
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;

pub const Sccb = struct {
    /// RIIC1 serves J35 SCCB.
    pub const i2c_channel: u8 = 1;
};

/// U15 latch, SW4-6 ON, which is what selects the parallel camera path over
/// the MIPI one.
pub const Latch = struct {
    pub const sw46_output: u8 = 0xDF;
    pub const sw46_mask: u8 = 0x20;
};

/// Reset is level-driven, so both halves of the pulse are held.
pub const Reset = struct {
    pub const low_ms: u32 = 20;
    pub const high_ms: u32 = 20;
};

/// Backing store for the bound bus. One camera on this board, so one bus.
var camera_bus: hal.IoI2cBus = .{ .iface = null, .ctx = null };

/// Throw the U15 latch so the parallel DVP reaches the CEU.
pub fn selectParallel() u16 {
    return io_expander.applyMask(Latch.sw46_output, Latch.sw46_mask);
}

/// Route every CEU pin. Stops at the first refusal so a conflicting route is
/// reported against the pin that actually clashed.
pub fn routeParallelPins() u16 {
    for (pins.parallel) |pin| {
        const err = hal.ra8_pfs_route_peripheral(pin, vocab.Psel.ceu, pins.parallel_owner);
        if (err != Err.ok) return err;
    }
    return Err.ok;
}

/// Pulse the sensor's reset line low then high, holding each level long
/// enough for the OV5640 to see it.
pub fn reset() u16 {
    const init_err = hal.ra8_gpio_output_init(pins.rst, vocab.Level.low);
    if (init_err != Err.ok) return init_err;

    hal.ra8_delay_ms(Reset.low_ms);

    const write_err = hal.ra8_gpio_write(pins.rst, vocab.Level.high);
    if (write_err != Err.ok) return write_err;

    hal.ra8_delay_ms(Reset.high_ms);
    return Err.ok;
}

/// The sensor driver's delay hook. The context is unused; it exists because
/// the driver's callback shape carries one.
pub fn delayMs(ctx: ?*anyopaque, milliseconds: u32) void {
    _ = ctx;
    hal.ra8_delay_ms(milliseconds);
}

/// Bind RIIC1 and publish it as a generic bus the sensor driver can drive.
///
/// Both halves live in `ra8_io`, which an app is free not to link. They are
/// declared weak for exactly that reason, so an app without `ra8_io` gets a
/// refusal here rather than a link failure over a facility it never asked
/// for. Same shape `console_stream.zig` uses for its UART sink.
pub fn i2cOps(out: *I2cBusOps) u16 {
    const bind = hal.resolveI2cBindRiic() orelse return Err.not_supported;
    const as_ops = hal.resolveI2cAsOps() orelse return Err.not_supported;

    const bind_err = bind(&camera_bus, Sccb.i2c_channel);
    if (bind_err != Err.ok) return bind_err;

    return as_ops(&camera_bus, out);
}

/// Test seam: the bus this module binds into.
pub fn boundBus() *const hal.IoI2cBus {
    return &camera_bus;
}

test "the latch is thrown with the SW4-6 override bit only" {
    resetTest();
    try std.testing.expectEqual(TestErr.ok, camera.selectParallel());
    try std.testing.expectEqual(0xDF, latch_output);
    try std.testing.expectEqual(0x20, latch_mask);
}

const std = @import("std");
const camera = @This();

const TestErr = struct {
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
var gpio_init_err: u16 = TestErr.ok;
var gpio_write_pin: u16 = 0;
var gpio_write_level: u32 = 0xFF;
var gpio_write_err: u16 = TestErr.ok;

var delays: [8]u32 = undefined;
var delay_count: usize = 0;

var latch_output: u8 = 0;
var latch_mask: u8 = 0;
var latch_err: u16 = TestErr.ok;

var bind_channel: u8 = 0xFF;
var bind_bus: ?*const anyopaque = null;
var test_bind_err: u16 = TestErr.ok;
var as_ops_bus: ?*const anyopaque = null;
var as_ops_err: u16 = TestErr.ok;
var as_ops_called: bool = false;

fn resetTest() void {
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
    gpio_init_err = TestErr.ok;
    gpio_write_err = TestErr.ok;
    gpio_init_level = 0xFF;
    gpio_write_level = 0xFF;
    delay_count = 0;
    latch_err = TestErr.ok;
    test_bind_err = TestErr.ok;
    as_ops_err = TestErr.ok;
    as_ops_called = false;
    bind_channel = 0xFF;
}

fn mockPfsRoute(pin: u16, psel: u8, owner: [*:0]const u8) u16 {
    if (routed == route_fail_at) return TestErr.not_found;
    routed_pins[routed] = pin;
    routed += 1;
    routed_psel = psel;
    routed_owner = std.mem.span(owner);
    return TestErr.ok;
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
    if (latch_err != TestErr.ok) return latch_err;
    if (addr_7b != u15_addr_7b or len != 2) return TestErr.ok;
    switch (data[0]) {
        u15_reg_output => latch_output = data[1],
        u15_reg_iodir => latch_mask = data[1],
        else => {},
    }
    return TestErr.ok;
}

fn mockI2cInit(channel: u8, cfg: *const camera.hooks.I2cCfg) u16 {
    _ = channel;
    _ = cfg;
    return TestErr.ok;
}

fn mockGpioInputInit(pin: u16, pull: u8) u16 {
    _ = pin;
    _ = pull;
    return TestErr.ok;
}

fn mockGpioRead(pin: u16, out_level: *u8) u16 {
    _ = pin;
    out_level.* = 1;
    return TestErr.ok;
}

fn mockGpioRelease(pin: u16) u16 {
    _ = pin;
    return TestErr.ok;
}

fn mockMpcOpenDrain(port: u8, pin_index: u8, enable: bool) u16 {
    _ = port;
    _ = pin_index;
    _ = enable;
    return TestErr.ok;
}

fn fakeI2cBindRiic(bus: *camera.hooks.IoI2cBus, channel: u8) u16 {
    bind_bus = bus;
    bind_channel = channel;
    return test_bind_err;
}

fn fakeI2cAsOps(bus: *const camera.hooks.IoI2cBus, out: *camera.hooks.I2cBusOps) u16 {
    _ = out;
    as_ops_bus = bus;
    as_ops_called = true;
    return as_ops_err;
}

test "a refused latch is returned as-is" {
    resetTest();
    latch_err = TestErr.not_found;
    try std.testing.expectEqual(TestErr.not_found, camera.selectParallel());
}

test "every CEU pin is routed, in map order, to the CEU function" {
    resetTest();
    try std.testing.expectEqual(TestErr.ok, camera.routeParallelPins());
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
    resetTest();
    route_fail_at = 4;
    try std.testing.expectEqual(TestErr.not_found, camera.routeParallelPins());
    try std.testing.expectEqual(4, routed);
}

test "neither XCLK nor resetTest is in the CEU route table" {
    resetTest();
    _ = camera.routeParallelPins();
    for (routed_pins[0..routed]) |pin| {
        try std.testing.expect(pin != 0x0501);
        try std.testing.expect(pin != 0x0709);
    }
}

test "resetTest drives P709 low, holds, releases, holds again" {
    resetTest();
    try std.testing.expectEqual(TestErr.ok, camera.reset());
    try std.testing.expectEqual(0x0709, gpio_init_pin);
    try std.testing.expectEqual(0, gpio_init_level);
    try std.testing.expectEqual(0x0709, gpio_write_pin);
    try std.testing.expectEqual(1, gpio_write_level);
    try std.testing.expectEqual(2, delay_count);
    try std.testing.expectEqual(20, delays[0]);
    try std.testing.expectEqual(20, delays[1]);
}

test "a failed resetTest drive leaves the line unheld" {
    resetTest();
    gpio_init_err = TestErr.not_found;
    try std.testing.expectEqual(TestErr.not_found, camera.reset());
    try std.testing.expectEqual(0, delay_count);

    resetTest();
    gpio_write_err = TestErr.not_found;
    try std.testing.expectEqual(TestErr.not_found, camera.reset());
    try std.testing.expectEqual(1, delay_count);
}

test "the delay hook ignores its context and forwards the interval" {
    resetTest();
    camera.delayMs(null, 7);
    try std.testing.expectEqual(1, delay_count);
    try std.testing.expectEqual(7, delays[0]);
}

test "the SCCB bus binds RIIC1 and is published through the same storage" {
    resetTest();
    var ops: camera.I2cBusOps = undefined;
    try std.testing.expectEqual(TestErr.ok, camera.i2cOps(&ops));
    try std.testing.expectEqual(1, bind_channel);
    try std.testing.expect(as_ops_called);
    try std.testing.expectEqual(@intFromPtr(camera.boundBus()), @intFromPtr(bind_bus.?));
    try std.testing.expectEqual(@intFromPtr(bind_bus.?), @intFromPtr(as_ops_bus.?));
}

test "a failed bind is returned without publishing anything" {
    resetTest();
    var ops: camera.I2cBusOps = undefined;
    test_bind_err = TestErr.not_found;
    try std.testing.expectEqual(TestErr.not_found, camera.i2cOps(&ops));
    try std.testing.expect(!as_ops_called);
}

test "the publish result is the call's result" {
    resetTest();
    var ops: camera.I2cBusOps = undefined;
    as_ops_err = TestErr.not_found;
    try std.testing.expectEqual(TestErr.not_found, camera.i2cOps(&ops));
    try std.testing.expect(as_ops_called);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB-HS bring-up: the PHY clock and MSTP gate both modes share, the PD07
//! role strap, and the two public entry points.

const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;
const io_expander = @import("io_expander.zig");
const vocab = @import("vocab.zig");

const Err = vocab.Err;
const Io = vocab.Io;
const Pin = vocab.Pin;
const Usb = vocab.Usb;

/// Bring-up progress, readable by symbol from a debugger. These were added
/// to bisect a HardFault during USBHS bring-up and are kept because they are
/// the only on-target signal of which sub-call was in flight.
pub const Step = struct {
    pub const pre_pll_enable: u32 = 1;
    pub const pre_mstp_init: u32 = 2;
    pub const pre_mstp_enable: u32 = 3;
    pub const pre_usb_dev_init: u32 = 4;
    pub const post_usb_dev_init: u32 = 5;
};

pub const RoleStep = struct {
    pub const pre_init: u32 = 1;
    pub const post_init: u32 = 2;
    pub const success: u32 = 3;
};

/// Exported under their C names by the ABI layer, because a bench session
/// resolves them by symbol.
pub var probe: u32 = 0;
pub var role_probe: u32 = 0;
pub var role_err: u32 = 0;

/// PD07, port 13 pin 7.
pub const role_pin: u16 = Pin.pack(Usb.role_pin_port, Usb.role_pin_index);

/// Arm the PHY's 12 MHz reference, then ungate MSTPCRB.MSTPB12 so the
/// controller's SYSCFG block is reachable.
///
/// `ra8_mstp_init` deliberately is NOT called here. It gates every module,
/// including ones already running, and the chip faults reaching them. It
/// runs exactly once per boot, from the boot path, before any peripheral
/// comes up; `ra8_mstp_enable` below uses that ref-counted state.
pub fn clockAndMstp() u16 {
    probe = Step.pre_pll_enable;
    const err = hal.ra8_cgc_usbhs_pll_enable();
    if (err != Err.ok) return err;
    probe = Step.pre_mstp_enable;
    return hal.ra8_mstp_enable(Usb.mstp_usbhs);
}

/// Drive the J7 host-power switch on PD07.
///
/// HIGH turns U18 on so the board supplies 5 V VBUS downstream (host role,
/// UM 6.2). LOW holds U18 off so it cannot back-feed somebody else's bus,
/// which is what a device, and a board hosting on FS, wants here.
pub fn pwrSet(on: bool) u16 {
    const level = if (on) Io.level_high else Io.level_low;
    return hal.ra8_gpio_output_init(role_pin, level);
}

/// Drive PD07 low to strap J7 to Device. UM 6.2 p 34: low is Device, high is
/// Host. This is a plain MCU GPIO; U15 only matters when firmware needs to
/// override the SW4-8 strap from somewhere else.
pub fn roleSelectDevice() u16 {
    role_probe = RoleStep.pre_init;
    const err = hal.ra8_gpio_output_init(role_pin, Io.level_low);
    role_err = err;
    role_probe = RoleStep.post_init;
    if (err == Err.ok) role_probe = RoleStep.success;
    return err;
}

/// PD07 strap, then a best-effort U15 override, then clock, gate and the
/// generic device-mode entry.
///
/// The U15 write is deliberately non-fatal: it can NACK when SW4-5 is OFF
/// and the shared bus is routed elsewhere, and PD07 has already strapped the
/// role by then.
pub fn deviceInit() u16 {
    const pd07_err = roleSelectDevice();
    if (pd07_err != Err.ok) return pd07_err;

    _ = io_expander.setUsbhsDeviceMode();

    const err = clockAndMstp();
    if (err != Err.ok) return err;

    probe = Step.pre_usb_dev_init;
    const rc = hal.ra8_usb_device_init(Usb.speed_hs);
    probe = Step.post_usb_dev_init;
    return rc;
}

/// Symmetric to `deviceInit`, minus the strap. UM Table 28 lists
/// USBHS_VBUSEN / USBHS_OVRCUR as PHY-controller pins that are not routed to
/// RA8D2 port pins, so VBUS sourcing is the on-board USB-PD controller's job.
pub fn hostInit() u16 {
    const err = clockAndMstp();
    if (err != Err.ok) return err;
    return hal.ra8_usb_host_init(Usb.speed_hs);
}

test "the role pin is PD07" {
    try std.testing.expectEqual(@as(u16, (13 << 8) | 7), usbhs.role_pin);
}

const std = @import("std");
const usbhs = @This();

const ok: u32 = 0;
const gpio_conflict: u32 = 0x205;
const hw_init_failed: u16 = 0x201;
const nack: u32 = 0x407;

const TestStep = enum { pll, mstp, dev, host, role_pin };

var trace: [16]TestStep = undefined;
var traced: usize = 0;
var role_pin_level: u32 = 0xFF;
var role_pin_seen: u16 = 0;
var mstp_id: u16 = 0;
var dev_speed: u32 = 0xFF;
var host_speed: u32 = 0xFF;
var pll_fails: bool = false;
var mstp_fails: bool = false;
var role_fails: bool = false;
var dev_err: u16 = ok;
var i2c_nacks: bool = false;

fn note(step: TestStep) void {
    trace[traced] = step;
    traced += 1;
}

fn reset() void {
    usbhs.setHooks(.{
        .cgc_usbhs_pll_enable = &mockUsbhsPllEnable,
        .mstp_enable = &mockMstpEnable,
        .usb_device_init = &mockUsbDeviceInit,
        .usb_host_init = &mockUsbHostInit,
        .gpio_output_init = &mockGpioOutputInit,
        .gpio_input_init = &mockGpioInputInit,
        .gpio_read = &mockGpioRead,
        .gpio_write = &mockGpioWrite,
        .gpio_release = &mockGpioRelease,
        .pfs_route_peripheral = &mockPfsRoute,
        .mpc_set_open_drain = &mockMpcOpenDrain,
        .i2c_init = &mockI2cInit,
        .i2c_write = &mockI2cWrite,
    });
    traced = 0;
    role_pin_level = 0xFF;
    role_pin_seen = 0;
    mstp_id = 0;
    dev_speed = 0xFF;
    host_speed = 0xFF;
    pll_fails = false;
    mstp_fails = false;
    role_fails = false;
    dev_err = ok;
    i2c_nacks = false;
    usbhs.probe = 0;
    usbhs.role_probe = 0;
    usbhs.role_err = 0;
}

fn mockUsbhsPllEnable() u16 {
    note(.pll);
    return if (pll_fails) hw_init_failed else ok;
}

fn mockMstpEnable(id: u16) u16 {
    note(.mstp);
    mstp_id = id;
    return if (mstp_fails) hw_init_failed else ok;
}

fn mockUsbDeviceInit(speed: u8) u16 {
    note(.dev);
    dev_speed = speed;
    return dev_err;
}

fn mockUsbHostInit(speed: u8) u16 {
    note(.host);
    host_speed = speed;
    return ok;
}

fn mockGpioOutputInit(pin: u16, init_level: u8) u16 {
    if (pin == usbhs.role_pin) {
        note(.role_pin);
        role_pin_seen = pin;
        role_pin_level = init_level;
        return if (role_fails) gpio_conflict else ok;
    }
    return ok;
}

// The U15 path underneath, which device mode calls best-effort.
fn mockGpioInputInit(pin: u16, pull: u8) u16 {
    _ = pin;
    _ = pull;
    return ok;
}
fn mockGpioRead(pin: u16, out_level: *u8) u16 {
    _ = pin;
    out_level.* = 1;
    return ok;
}
fn mockGpioWrite(pin: u16, level: u8) u16 {
    _ = pin;
    _ = level;
    return ok;
}
fn mockGpioRelease(pin: u16) u16 {
    _ = pin;
    return ok;
}
fn mockPfsRoute(pin: u16, psel: u8, owner: [*:0]const u8) u16 {
    _ = pin;
    _ = psel;
    _ = owner;
    return ok;
}
fn mockMpcOpenDrain(port: u8, pin_index: u8, enable: bool) u16 {
    _ = port;
    _ = pin_index;
    _ = enable;
    return ok;
}
fn mockI2cInit(channel: u8, cfg: *const usbhs.hooks.I2cCfg) u16 {
    _ = channel;
    _ = cfg;
    return ok;
}
fn mockI2cWrite(channel: u8, addr_7b: u8, data: [*]const u8, len: usize, send_stop: bool) u16 {
    _ = channel;
    _ = addr_7b;
    _ = data;
    _ = len;
    _ = send_stop;
    return if (i2c_nacks) nack else ok;
}

test "the role strap drives PD07 low for device mode" {
    reset();
    try std.testing.expectEqual(ok, usbhs.roleSelectDevice());
    try std.testing.expectEqual(@as(u32, 0), role_pin_level);
}

test "a successful strap ends at the success step" {
    reset();
    _ = usbhs.roleSelectDevice();
    try std.testing.expectEqual(usbhs.RoleStep.success, usbhs.role_probe);
}

test "a refused strap records the error and stops at post-init" {
    reset();
    role_fails = true;
    try std.testing.expectEqual(gpio_conflict, usbhs.roleSelectDevice());
    try std.testing.expectEqual(gpio_conflict, usbhs.role_err);
    try std.testing.expectEqual(usbhs.RoleStep.post_init, usbhs.role_probe);
}

test "the clock comes up before the gate is opened" {
    reset();
    try std.testing.expectEqual(ok, usbhs.clockAndMstp());
    try std.testing.expectEqualSlices(TestStep, &.{ .pll, .mstp }, trace[0..traced]);
}

test "the gate opened is MSTPB12" {
    reset();
    _ = usbhs.clockAndMstp();
    try std.testing.expectEqual(@as(u16, (1 << 8) | 12), mstp_id);
}

test "a failed PHY clock stops before the gate" {
    reset();
    pll_fails = true;
    try std.testing.expectEqual(hw_init_failed, usbhs.clockAndMstp());
    try std.testing.expectEqualSlices(TestStep, &.{.pll}, trace[0..traced]);
}

test "a failed PHY clock leaves the probe at the clock step" {
    reset();
    pll_fails = true;
    _ = usbhs.clockAndMstp();
    try std.testing.expectEqual(usbhs.Step.pre_pll_enable, usbhs.probe);
}

test "device bring-up straps the role, then clocks, gates and starts the controller" {
    reset();
    try std.testing.expectEqual(ok, usbhs.deviceInit());
    try std.testing.expectEqualSlices(TestStep, &.{ .role_pin, .pll, .mstp, .dev }, trace[0..traced]);
}

test "device bring-up asks for high speed" {
    reset();
    _ = usbhs.deviceInit();
    try std.testing.expectEqual(@as(u32, 1), dev_speed);
}

test "device bring-up ends past the controller start" {
    reset();
    _ = usbhs.deviceInit();
    try std.testing.expectEqual(usbhs.Step.post_usb_dev_init, usbhs.probe);
}

test "a refused strap aborts device bring-up before the clock" {
    reset();
    role_fails = true;
    try std.testing.expectEqual(gpio_conflict, usbhs.deviceInit());
    try std.testing.expectEqualSlices(TestStep, &.{.role_pin}, trace[0..traced]);
}

test "a U15 NACK is survivable, because PD07 already strapped the role" {
    reset();
    i2c_nacks = true;
    try std.testing.expectEqual(ok, usbhs.deviceInit());
}

test "a failed gate aborts before the controller starts" {
    reset();
    mstp_fails = true;
    try std.testing.expectEqual(hw_init_failed, usbhs.deviceInit());
    try std.testing.expectEqualSlices(TestStep, &.{ .role_pin, .pll, .mstp }, trace[0..traced]);
}

test "the controller's own error is passed through" {
    reset();
    dev_err = 0x321;
    try std.testing.expectEqual(@as(u32, 0x321), usbhs.deviceInit());
}

test "host bring-up clocks and gates, then starts the host controller" {
    reset();
    try std.testing.expectEqual(ok, usbhs.hostInit());
    try std.testing.expectEqualSlices(TestStep, &.{ .pll, .mstp, .host }, trace[0..traced]);
}

test "host bring-up never touches the role strap" {
    reset();
    _ = usbhs.hostInit();
    try std.testing.expectEqual(@as(u16, 0), role_pin_seen);
}

test "host bring-up asks for high speed too" {
    reset();
    _ = usbhs.hostInit();
    try std.testing.expectEqual(@as(u32, 1), host_speed);
}

test "a failed clock aborts host bring-up" {
    reset();
    pll_fails = true;
    try std.testing.expectEqual(hw_init_failed, usbhs.hostInit());
    try std.testing.expectEqualSlices(TestStep, &.{.pll}, trace[0..traced]);
}

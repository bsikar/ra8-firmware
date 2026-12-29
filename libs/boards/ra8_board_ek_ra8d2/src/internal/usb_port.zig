//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pin routing for the two USB connectors. The one board fact worth keeping in
//! a single place: VBUSEN must stay a GPIO. Routing it to the USBFS peripheral
//! function makes the controller drive it as host VBUSEN and device
//! enumeration never completes, so the role is strapped by driving P5_00.

const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;
const usbhs = @import("usbhs.zig");
const vocab = @import("vocab.zig");

pub const Err = vocab.Err;

/// `ra8_board_usb_port_t`.
pub const Port = struct {
    pub const fs: u32 = 0;
    pub const hs: u32 = 1;
};

/// `ra8_board_usb_role_t`.
pub const Role = struct {
    pub const device: u32 = 0;
    pub const host: u32 = 1;
};

/// The four full-speed pins on J11, packed port/pin.
pub const FsPin = struct {
    pub const dp: u16 = vocab.Pin.pack(8, 14);
    pub const dm: u16 = vocab.Pin.pack(8, 15);
    pub const vbus: u16 = vocab.Pin.pack(4, 7);
    pub const vbusen: u16 = vocab.Pin.pack(5, 0);
};

/// Route D+, D- and VBUS sense to the USBFS peripheral function.
///
/// VBUSEN is deliberately absent: see `strapRole`.
fn routeFsPins() u16 {
    const pins = [_]struct { pin: u16, owner: [:0]const u8 }{
        .{ .pin = FsPin.vbus, .owner = "board.usbfs.vbus" },
        .{ .pin = FsPin.dp, .owner = "board.usbfs.dp" },
        .{ .pin = FsPin.dm, .owner = "board.usbfs.dm" },
    };
    for (pins) |entry| {
        const err = hal.ra8_pfs_route_peripheral(entry.pin, vocab.Psel.usb_fs, entry.owner);
        if (err != Err.ok) return err;
    }
    return Err.ok;
}

/// Drive P5_00 as a GPIO: low for device, high to supply 5 V as host.
fn strapRole(role: u32) u16 {
    const level = if (role == Role.host) vocab.Level.high else vocab.Level.low;
    return hal.ra8_gpio_output_init(FsPin.vbusen, level);
}

/// Bring one USB connector up in the named role.
pub fn init(port: u32, role: u32) u16 {
    if ((role != Role.device) and (role != Role.host)) return Err.invalid_arg;

    if (port == Port.fs) {
        const err = routeFsPins();
        if (err != Err.ok) return err;
        return strapRole(role);
    }
    if (port == Port.hs) {
        return if (role == Role.host)
            usbhs.hostInit()
        else
            usbhs.deviceInit();
    }
    return Err.invalid_arg;
}

test "an unknown role is refused before anything is touched" {
    reset();
    try std.testing.expectEqual(usb_port.Err.invalid_arg, usb_port.init(usb_port.Port.fs, 7));
    try std.testing.expectEqual(@as(usize, 0), routed_len);
    try std.testing.expectEqual(@as(usize, 0), gpio_calls);
}

const std = @import("std");
const usb_port = @This();

const Routed = struct { pin: u16, psel: u32 };

var routed: [8]Routed = undefined;
var routed_len: usize = 0;
var route_err: u16 = 0;
var gpio_pin: u16 = 0;
var gpio_level: u32 = 0xFFFF;
var gpio_calls: usize = 0;
var hs_device_calls: usize = 0;
var hs_host_calls: usize = 0;

fn reset() void {
    usb_port.setHooks(.{
        .pfs_route_peripheral = &mockPfsRoute,
        .gpio_output_init = &mockGpioOutputInit,
        .cgc_usbhs_pll_enable = &mockUsbhsPllEnable,
        .mstp_enable = &mockMstpEnable,
        .usb_device_init = &mockUsbDeviceInit,
        .usb_host_init = &mockUsbHostInit,
        .gpio_input_init = &mockGpioInputInit,
        .gpio_read = &mockGpioRead,
        .gpio_write = &mockGpioWrite,
        .gpio_release = &mockGpioRelease,
        .mpc_set_open_drain = &mockMpcOpenDrain,
        .i2c_init = &mockI2cInit,
        .i2c_write = &mockI2cWrite,
    });
    routed_len = 0;
    route_err = 0;
    gpio_pin = 0;
    gpio_level = 0xFFFF;
    gpio_calls = 0;
    hs_device_calls = 0;
    hs_host_calls = 0;
}

fn mockPfsRoute(pin: u16, psel: u8, owner: [*:0]const u8) u16 {
    _ = owner;
    if (route_err != 0) return route_err;
    routed[routed_len] = .{ .pin = pin, .psel = psel };
    routed_len += 1;
    return 0;
}

/// PD07, the USB-HS role strap. It belongs to the high-speed controller, not
/// to this connector, so it is deliberately kept out of the pin bookkeeping
/// these tests assert on.
const hs_role_pin: u16 = (13 << 8) | 7;

fn mockGpioOutputInit(pin: u16, init_level: u8) u16 {
    if (pin == hs_role_pin) return 0;
    gpio_pin = pin;
    gpio_level = init_level;
    gpio_calls += 1;
    return 0;
}

// The high-speed controller underneath, which this connector only dispatches
// to. Its own ordering is covered by the usbhs suite.
fn mockUsbhsPllEnable() u16 {
    return 0;
}

fn mockMstpEnable(id: u16) u16 {
    _ = id;
    return 0;
}

fn mockUsbDeviceInit(speed: u8) u16 {
    _ = speed;
    hs_device_calls += 1;
    return 0;
}

fn mockUsbHostInit(speed: u8) u16 {
    _ = speed;
    hs_host_calls += 1;
    return 0;
}

// The U15 expander the high-speed path pokes best-effort on its way through.
fn mockGpioInputInit(pin: u16, pull: u8) u16 {
    _ = pin;
    _ = pull;
    return 0;
}

fn mockGpioRead(pin: u16, out_level: *u8) u16 {
    _ = pin;
    out_level.* = 1;
    return 0;
}

fn mockGpioWrite(pin: u16, level: u8) u16 {
    _ = pin;
    _ = level;
    return 0;
}

fn mockGpioRelease(pin: u16) u16 {
    _ = pin;
    return 0;
}

fn mockMpcOpenDrain(port: u8, pin_index: u8, enable: bool) u16 {
    _ = port;
    _ = pin_index;
    _ = enable;
    return 0;
}

fn mockI2cInit(channel: u8, cfg: *const usb_port.hooks.I2cCfg) u16 {
    _ = channel;
    _ = cfg;
    return 0;
}

fn mockI2cWrite(channel: u8, addr_7b: u8, data: [*]const u8, len: usize, send_stop: bool) u16 {
    _ = channel;
    _ = addr_7b;
    _ = data;
    _ = len;
    _ = send_stop;
    return 0;
}

test "an unknown port is refused" {
    reset();
    try std.testing.expectEqual(usb_port.Err.invalid_arg, usb_port.init(9, usb_port.Role.device));
}

test "full speed routes exactly the three peripheral pins" {
    reset();
    try std.testing.expectEqual(usb_port.Err.ok, usb_port.init(usb_port.Port.fs, usb_port.Role.device));
    try std.testing.expectEqual(@as(usize, 3), routed_len);
    try std.testing.expectEqual(usb_port.FsPin.vbus, routed[0].pin);
    try std.testing.expectEqual(usb_port.FsPin.dp, routed[1].pin);
    try std.testing.expectEqual(usb_port.FsPin.dm, routed[2].pin);
}

test "VBUSEN is never routed to the peripheral function" {
    reset();
    _ = usb_port.init(usb_port.Port.fs, usb_port.Role.host);
    for (routed[0..routed_len]) |entry| {
        try std.testing.expect(entry.pin != usb_port.FsPin.vbusen);
    }
    try std.testing.expectEqual(usb_port.FsPin.vbusen, gpio_pin);
}

test "device straps VBUSEN low, host drives it high" {
    reset();
    _ = usb_port.init(usb_port.Port.fs, usb_port.Role.device);
    try std.testing.expectEqual(@as(u32, 0), gpio_level);
    reset();
    _ = usb_port.init(usb_port.Port.fs, usb_port.Role.host);
    try std.testing.expectEqual(@as(u32, 1), gpio_level);
}

test "a routing failure stops before the role is strapped" {
    reset();
    route_err = 0x205;
    try std.testing.expectEqual(@as(u32, 0x205), usb_port.init(usb_port.Port.fs, usb_port.Role.device));
    try std.testing.expectEqual(@as(usize, 0), gpio_calls);
}

test "high speed defers to the controller helpers" {
    reset();
    try std.testing.expectEqual(usb_port.Err.ok, usb_port.init(usb_port.Port.hs, usb_port.Role.device));
    try std.testing.expectEqual(@as(usize, 1), hs_device_calls);
    reset();
    try std.testing.expectEqual(usb_port.Err.ok, usb_port.init(usb_port.Port.hs, usb_port.Role.host));
    try std.testing.expectEqual(@as(usize, 1), hs_host_calls);
}

test "high speed touches no pin itself" {
    reset();
    _ = usb_port.init(usb_port.Port.hs, usb_port.Role.host);
    try std.testing.expectEqual(@as(usize, 0), routed_len);
    try std.testing.expectEqual(@as(usize, 0), gpio_calls);
}

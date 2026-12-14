//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI membrane for `fw_if_gpio_ra8.h`: binds the neutral `fw_if_gpio`
//! vtable to `ra8_hal` IOPORT GPIO functions.

const std = @import("std");
const adapter = @import("gpio_adapter");
const fw_gpio = @import("fw_if_api").gpio;
const hal = @import("ra8_hal").abi;

pub const PinCfg = adapter.PinCfg;

pub const Iface = fw_gpio.Iface;

pub const Gpio = fw_gpio.Gpio;

comptime {
    std.debug.assert(@sizeOf(PinCfg) == 2);
    std.debug.assert(@sizeOf(bool) == 1);
}


const Hal = struct {
    pub fn outputInit(_: Hal, pin: u16, init_level: u8) u16 {
        return hal.ra8_gpio_output_init(pin, init_level);
    }
    pub fn inputInit(_: Hal, pin: u16, pull: u8) u16 {
        return hal.ra8_gpio_input_init(pin, pull);
    }
    pub fn write(_: Hal, pin: u16, level: u8) u16 {
        return hal.ra8_gpio_write(pin, level);
    }
    pub fn read(_: Hal, pin: u16, out_level: *u8) u16 {
        return hal.ra8_gpio_read(pin, out_level);
    }
    pub fn release(_: Hal, pin: u16) u16 {
        return hal.ra8_gpio_release(pin);
    }
};

var g_state: adapter.State = .{};

fn opConfigure(_: ?*anyopaque, pin: u16, cfg: fw_gpio.PinCfg) callconv(.c) u16 {
    return g_state.configure(Hal{}, pin, .{ .direction = cfg.direction, .pull = cfg.pull });
}

fn opWrite(_: ?*anyopaque, pin: u16, value: bool) callconv(.c) u16 {
    return g_state.write(Hal{}, pin, value);
}

fn opRead(_: ?*anyopaque, pin: u16, out_value: ?*bool) callconv(.c) u16 {
    return g_state.read(Hal{}, pin, out_value);
}

const iface: Iface = .{
    .configure = &opConfigure,
    .write = &opWrite,
    .read = &opRead,
};

pub export fn fw_gpio_ra8_iface() callconv(.c) *const Iface {
    return &iface;
}

pub export fn fw_gpio_ra8_bind(gpio: ?*Gpio) callconv(.c) u16 {
    return fw_gpio.bind(gpio, &iface, null);
}

pub export fn fw_gpio_ra8_release(pin: u16) callconv(.c) u16 {
    return g_state.release(Hal{}, pin);
}

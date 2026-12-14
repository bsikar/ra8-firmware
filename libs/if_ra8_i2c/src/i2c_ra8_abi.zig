//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI membrane for `fw_if_i2c_ra8.h`: binds the neutral `fw_if_i2c`
//! vtable to `ra8_hal` RIIC controller functions.

const adapter = @import("i2c_adapter");
const fw_i2c = @import("fw_if_api").i2c;
const hal = @import("ra8_hal").abi;

pub const Config = adapter.Config;
pub const HalConfig = adapter.HalConfig;

pub const Iface = fw_i2c.Iface;

pub const I2c = fw_i2c.I2c;


const Hal = struct {
    pub fn getClockHz(_: Hal, id: u8, out_hz: *u32) u16 {
        return hal.ra8_cgc_get_clock_hz(id, out_hz);
    }
    pub fn init(_: Hal, channel: u8, cfg: *const HalConfig) u16 {
        return hal.ra8_i2c_init(channel, @ptrCast(cfg));
    }
    pub fn deinit(_: Hal, channel: u8) u16 {
        return hal.ra8_i2c_deinit(channel);
    }
    pub fn write(_: Hal, channel: u8, target: u8, data: [*]const u8, len: u32, send_stop: bool) u16 {
        return hal.ra8_i2c_write(channel, target, data, len, send_stop);
    }
    pub fn read(_: Hal, channel: u8, target: u8, data: [*]u8, len: u32) u16 {
        return hal.ra8_i2c_read(channel, target, data, len);
    }
};

var g_state: adapter.State = .{};

fn opConfigure(_: ?*anyopaque, bus: u8, cfg: fw_i2c.Config) callconv(.c) u16 {
    return g_state.configure(Hal{}, bus, .{ .speed = cfg.speed });
}

fn opWrite(
    _: ?*anyopaque,
    bus: u8,
    target: u8,
    bytes: ?[*]const u8,
    len: usize,
) callconv(.c) u16 {
    return g_state.write(Hal{}, bus, target, bytes, len);
}

fn opRead(
    _: ?*anyopaque,
    bus: u8,
    target: u8,
    out: ?[*]u8,
    len: usize,
) callconv(.c) u16 {
    return g_state.read(Hal{}, bus, target, out, len);
}

const iface: Iface = .{
    .configure = &opConfigure,
    .write = &opWrite,
    .read = &opRead,
};

pub export fn fw_i2c_ra8_iface() callconv(.c) *const Iface {
    return &iface;
}

pub export fn fw_i2c_ra8_bind(bus: ?*I2c) callconv(.c) u16 {
    return fw_i2c.bind(bus, &iface, null);
}

pub export fn fw_i2c_ra8_close(channel: u8) callconv(.c) u16 {
    return g_state.close(Hal{}, channel);
}

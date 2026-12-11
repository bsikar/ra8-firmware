//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI membrane for `fw_if_spi_ra8.h`: binds the neutral `fw_if_spi`
//! vtable to `ra8_hal` SPI_B controller functions.

const adapter = @import("spi_adapter");

pub const Config = adapter.Config;
pub const HalConfig = adapter.HalConfig;

pub const Iface = extern struct {
    configure: *const fn (ctx: ?*anyopaque, dev: u8, cfg: Config) callconv(.c) u16,
    write: *const fn (ctx: ?*anyopaque, dev: u8, bytes: ?[*]const u8, len: usize) callconv(.c) u16,
    exchange: *const fn (ctx: ?*anyopaque, dev: u8, tx: ?[*]const u8, rx: ?[*]u8, len: usize) callconv(.c) u16,
};

pub const Spi = opaque {};

extern fn ra8_cgc_get_clock_hz(id: u8, out_hz: ?*u32) callconv(.c) u16;
extern fn ra8_spi_init(channel: u8, cfg: *const HalConfig) callconv(.c) u16;
extern fn ra8_spi_deinit(channel: u8) callconv(.c) u16;
extern fn ra8_spi_write(channel: u8, tx: ?*const anyopaque, len: u32, bit_width: u8) callconv(.c) u16;
extern fn ra8_spi_write_read(channel: u8, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, bit_width: u8) callconv(.c) u16;
extern fn fw_spi_bind(dev: ?*Spi, iface: ?*const Iface, ctx: ?*anyopaque) callconv(.c) u16;

const Hal = struct {
    pub fn getClockHz(_: Hal, id: u8, out_hz: *u32) u16 {
        return ra8_cgc_get_clock_hz(id, out_hz);
    }
    pub fn init(_: Hal, channel: u8, cfg: *const HalConfig) u16 {
        return ra8_spi_init(channel, cfg);
    }
    pub fn deinit(_: Hal, channel: u8) u16 {
        return ra8_spi_deinit(channel);
    }
    pub fn write(_: Hal, channel: u8, tx: [*]const u8, len: u32, width: u8) u16 {
        return ra8_spi_write(channel, tx, len, width);
    }
    pub fn writeRead(_: Hal, channel: u8, tx: [*]const u8, rx: [*]u8, len: u32, width: u8) u16 {
        return ra8_spi_write_read(channel, tx, rx, len, width);
    }
};

var g_state: adapter.State = .{};

fn opConfigure(_: ?*anyopaque, dev: u8, cfg: Config) callconv(.c) u16 {
    return g_state.configure(Hal{}, dev, cfg);
}

fn opWrite(_: ?*anyopaque, dev: u8, bytes: ?[*]const u8, len: usize) callconv(.c) u16 {
    return g_state.write(Hal{}, dev, bytes, len);
}

fn opExchange(
    _: ?*anyopaque,
    dev: u8,
    tx: ?[*]const u8,
    rx: ?[*]u8,
    len: usize,
) callconv(.c) u16 {
    return g_state.exchange(Hal{}, dev, tx, rx, len);
}

const iface: Iface = .{
    .configure = &opConfigure,
    .write = &opWrite,
    .exchange = &opExchange,
};

pub export fn fw_spi_ra8_iface() callconv(.c) *const Iface {
    return &iface;
}

pub export fn fw_spi_ra8_bind(dev: ?*Spi) callconv(.c) u16 {
    return fw_spi_bind(dev, &iface, null);
}

pub export fn fw_spi_ra8_close(channel: u8) callconv(.c) u16 {
    return g_state.close(Hal{}, channel);
}

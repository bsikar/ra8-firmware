//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI membrane for `fw_if_uart_ra8.h`: binds the neutral `fw_if_uart`
//! vtable to `ra8_hal` SCI_B UART functions.

const adapter = @import("uart_adapter");

pub const Config = adapter.Config;
pub const HalConfig = adapter.HalConfig;

pub const Iface = extern struct {
    configure: *const fn (ctx: ?*anyopaque, uart: u8, cfg: Config) callconv(.c) u16,
    write: *const fn (ctx: ?*anyopaque, uart: u8, bytes: ?[*]const u8, len: usize) callconv(.c) u16,
    read: *const fn (ctx: ?*anyopaque, uart: u8, out: ?[*]u8, len: usize, out_count: ?*usize) callconv(.c) u16,
};

pub const Uart = opaque {};

extern fn ra8_cgc_get_clock_hz(id: u8, out_hz: ?*u32) callconv(.c) u16;
extern fn ra8_sci_init(channel: u8, cfg: *const HalConfig) callconv(.c) u16;
extern fn ra8_sci_deinit(channel: u8) callconv(.c) u16;
extern fn ra8_sci_write_polling(channel: u8, data: ?[*]const u8, len: u32) callconv(.c) u16;
extern fn ra8_sci_getc_polling(channel: u8, out_byte: ?*u8) callconv(.c) u16;
extern fn fw_uart_bind(uart: ?*Uart, iface: ?*const Iface, ctx: ?*anyopaque) callconv(.c) u16;

const Hal = struct {
    pub fn getClockHz(_: Hal, id: u8, out_hz: *u32) u16 {
        return ra8_cgc_get_clock_hz(id, out_hz);
    }
    pub fn init(_: Hal, channel: u8, cfg: *const HalConfig) u16 {
        return ra8_sci_init(channel, cfg);
    }
    pub fn deinit(_: Hal, channel: u8) u16 {
        return ra8_sci_deinit(channel);
    }
    pub fn writePolling(_: Hal, channel: u8, data: [*]const u8, len: u32) u16 {
        return ra8_sci_write_polling(channel, data, len);
    }
    pub fn getcPolling(_: Hal, channel: u8, out_byte: *u8) u16 {
        return ra8_sci_getc_polling(channel, out_byte);
    }
};

var g_state: adapter.State = .{};

fn opConfigure(_: ?*anyopaque, uart: u8, cfg: Config) callconv(.c) u16 {
    return g_state.configure(Hal{}, uart, cfg);
}

fn opWrite(_: ?*anyopaque, uart: u8, bytes: ?[*]const u8, len: usize) callconv(.c) u16 {
    return g_state.write(Hal{}, uart, bytes, len);
}

fn opRead(
    _: ?*anyopaque,
    uart: u8,
    out: ?[*]u8,
    len: usize,
    out_count: ?*usize,
) callconv(.c) u16 {
    return g_state.read(Hal{}, uart, out, len, out_count);
}

const iface: Iface = .{
    .configure = &opConfigure,
    .write = &opWrite,
    .read = &opRead,
};

pub export fn fw_uart_ra8_iface() callconv(.c) *const Iface {
    return &iface;
}

pub export fn fw_uart_ra8_bind(uart: ?*Uart) callconv(.c) u16 {
    return fw_uart_bind(uart, &iface, null);
}

pub export fn fw_uart_ra8_close(channel: u8) callconv(.c) u16 {
    return g_state.close(Hal{}, channel);
}

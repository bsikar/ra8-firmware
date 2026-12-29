//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Dependency-injection hooks seam (`BoardHooks`) for `ra8_board_ek_ra8d2`.
//!
//! Replaces link-time weak `@extern` interposition (`ra8_io_stream_uart_init`,
//! `ra8_io_i2c_bus_bind_riic`, `ra8_io_i2c_bus_bind_i3c`,
//! `ra8_io_i2c_bus_as_ops`) and internal link-time board fakes
//! (`uart_console.isUp`, `ra8_board_clocks_init`,
//! `ra8_board_uart_console_init`, `ra8_board_led_init`) with an explicit
//! `BoardHooks` table testable on host.
//!
//! When an optional `ra8_io` hook field is `null`, the resolvers fall back to
//! the corresponding thin weak C-ABI compat symbol so apps that link `ra8_io`
//! keep working until final integration removes the legacy weak seams.

const builtin = @import("builtin");
const std = @import("std");
const stream = @import("stream.zig");
const has_ra8_io = blk: {
    const bc = @import("build_config");
    break :blk @hasDecl(bc, "has_ra8_io") and bc.has_ra8_io;
};

fn defaultUartStreamInit(s: *stream.IoStream, state: *stream.UartState, channel: u8) callconv(.c) ErrCode {
    return @import("ra8_io").abi.ra8_io_stream_uart_init(@ptrCast(s), @ptrCast(state), channel);
}
fn defaultI2cBindRiic(bus: *IoI2cBus, channel: u8) callconv(.c) ErrCode {
    return @import("ra8_io").abi.ra8_io_i2c_bus_bind_riic(@ptrCast(bus), channel);
}
fn defaultI2cBindI3c(bus: *IoI2cBus, channel: u8) callconv(.c) ErrCode {
    return @import("ra8_io").abi.ra8_io_i2c_bus_bind_i3c(@ptrCast(bus), channel);
}
fn defaultI2cAsOps(bus: *const IoI2cBus, out: *I2cBusOps) callconv(.c) ErrCode {
    return @import("ra8_io").abi.ra8_io_i2c_bus_as_ops(@ptrCast(bus), @ptrCast(out));
}

/// 16-bit board/HAL status code (`ra8_err_t`).
pub const ErrCode = u16;

/// Board clock rates populated by `clocks.init` / `bringup.run`.
pub const ClockRates = extern struct {
    cpuclk0_hz: u32,
    pclka_hz: u32,
};

/// Generic Ring-3 I2C bus operations vtable handed to sensor drivers.
pub const I2cBusOps = extern struct {
    write: ?*const fn (
        ctx: ?*anyopaque,
        addr: u8,
        data: [*]const u8,
        len: u32,
        send_stop: bool,
    ) callconv(.c) ErrCode,
    read: ?*const fn (ctx: ?*anyopaque, addr: u8, data: [*]u8, len: u32) callconv(.c) ErrCode,
    transfer: ?*const fn (
        ctx: ?*anyopaque,
        addr: u8,
        wr: [*]const u8,
        wr_len: u32,
        rd: [*]u8,
        rd_len: u32,
    ) callconv(.c) ErrCode,
    ctx: ?*anyopaque,
};

/// Opaque `ra8_io` I2C bus handle owned by the board adapter.
pub const IoI2cBus = extern struct {
    iface: ?*const anyopaque,
    ctx: ?*anyopaque,
};

pub const UartStreamInit = fn (
    s: *stream.IoStream,
    state: *stream.UartState,
    channel: u8,
) callconv(.c) ErrCode;
pub const IoI2cBindRiic = fn (bus: *IoI2cBus, channel: u8) callconv(.c) ErrCode;
pub const IoI2cBindI3cCompat = fn (bus: *IoI2cBus, channel: u8) callconv(.c) ErrCode;
pub const IoI2cAsOps = fn (bus: *const IoI2cBus, out: *I2cBusOps) callconv(.c) ErrCode;

/// Injectable board hooks for optional `ra8_io` sinks, console status, and
/// bringup prologue steps.
pub const BoardHooks = struct {
    uart_stream_init: ?*const UartStreamInit = null,
    i2c_bus_bind_riic: ?*const IoI2cBindRiic = null,
    i2c_bus_bind_i3c: ?*const IoI2cBindI3cCompat = null,
    i2c_bus_as_ops: ?*const IoI2cAsOps = null,
    uart_console_is_up: ?*const fn () bool = null,
    bringup_clocks_init: ?*const fn (*ClockRates) ErrCode = null,
    bringup_uart_console_init: ?*const fn (u32) ErrCode = null,
    bringup_led_init: ?*const fn (u8) ErrCode = null,
    bringup_mstp_init: ?*const fn () ErrCode = null,
    bringup_get_clock_hz: ?*const fn (u32, *u32) ErrCode = null,
    bringup_time_init: ?*const fn (u32) ErrCode = null,
    bringup_isr_globals_enable: ?*const fn () void = null,
};

var active_hooks: BoardHooks = .{};

/// Install a complete `BoardHooks` table.
pub fn set(next: BoardHooks) void {
    active_hooks = next;
}

/// Return a snapshot of the currently installed `BoardHooks`.
pub fn get() BoardHooks {
    return active_hooks;
}

/// Reset all board hooks back to default (`null`) resolution.
pub fn reset() void {
    active_hooks = .{};
}

/// Resolve the UART stream sink (injected hook first, weak `ra8_io` compat fallback).
pub fn resolveUartStreamInit() ?*const UartStreamInit {
    if (active_hooks.uart_stream_init) |cb| return cb;
    if (comptime has_ra8_io) return &defaultUartStreamInit;
    return null;
}

/// Resolve the RIIC I2C bus binder (injected hook first, weak `ra8_io` compat fallback).
pub fn resolveI2cBindRiic() ?*const IoI2cBindRiic {
    if (active_hooks.i2c_bus_bind_riic) |cb| return cb;
    if (comptime has_ra8_io) return &defaultI2cBindRiic;
    return null;
}

/// Resolve the I3C I2C-compat bus binder (injected hook first, weak `ra8_io` compat fallback).
pub fn resolveI2cBindI3c() ?*const IoI2cBindI3cCompat {
    if (active_hooks.i2c_bus_bind_i3c) |cb| return cb;
    if (comptime has_ra8_io) return &defaultI2cBindI3c;
    return null;
}

/// Resolve the I2C bus-to-ops adapter (injected hook first, weak `ra8_io` compat fallback).
pub fn resolveI2cAsOps() ?*const IoI2cAsOps {
    if (active_hooks.i2c_bus_as_ops) |cb| return cb;
    if (comptime has_ra8_io) return &defaultI2cAsOps;
    return null;
}

test "BoardHooks stores, resolves, and resets cleanly" {
    const Fake = struct {
        fn uartInit(_: *stream.IoStream, _: *stream.UartState, _: u8) callconv(.c) ErrCode {
            return 0;
        }
        fn consoleUp() bool {
            return true;
        }
    };

    reset();
    defer reset();

    try std.testing.expectEqual(@as(?*const fn () bool, null), get().uart_console_is_up);
    set(.{
        .uart_stream_init = &Fake.uartInit,
        .uart_console_is_up = &Fake.consoleUp,
    });
    try std.testing.expectEqual(@as(?*const UartStreamInit, &Fake.uartInit), resolveUartStreamInit());
    try std.testing.expect(get().uart_console_is_up.?());

    reset();
    try std.testing.expectEqual(@as(?*const fn () bool, null), get().uart_console_is_up);
}

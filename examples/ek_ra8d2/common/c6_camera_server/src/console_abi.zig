//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI console helpers (`c6_cam_puts`, `c6_cam_put_u32`, `c6_cam_put_ip`).

const c = @import("c6_abi.zig");
const console = @import("console");

pub fn puts(text: ?[*:0]const u8) void {
    const ptr = text orelse return;
    const len = console.boundedLen(ptr);
    _ = c.ra8_board_uart_console_write(@ptrCast(ptr), len);
}

pub fn putsSlice(text: []const u8) void {
    _ = c.ra8_board_uart_console_write(text.ptr, text.len);
}

pub fn putU32(value: u32) void {
    var out: [console.decimal_digits_max]u8 = undefined;
    const slice = console.formatU32(value, &out);
    _ = c.ra8_board_uart_console_write(slice.ptr, slice.len);
}

pub fn putIp(ip: u32) void {
    var out: [16]u8 = undefined;
    const slice = console.formatIp(ip, &out);
    _ = c.ra8_board_uart_console_write(slice.ptr, slice.len);
}

pub export fn c6_cam_puts(text: ?[*:0]const u8) callconv(.c) void {
    puts(text);
}

pub export fn c6_cam_put_u32(value: u32) callconv(.c) void {
    putU32(value);
}

pub export fn c6_cam_put_ip(ip: u32) callconv(.c) void {
    putIp(ip);
}

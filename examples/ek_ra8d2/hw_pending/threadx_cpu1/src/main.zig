//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! threadx_cpu1, M85 half (RA8FW-404). Brings up the clock and the SCI8 VCOM
//! console, clears the shared block, releases CPU1, then waits for CPU1's
//! ThreadX thread to report `shared.pass_ticks` kernel ticks and prints the
//! HIL line. The board's C layer is reached through extern; this file is the
//! whole M85 application.

const std = @import("std");
const shared = @import("shared.zig");

pub const baud: u32 = 115_200;
/// Polls of the shared block before giving up: about two seconds at 1 GHz.
pub const spin_limit: u32 = 400_000_000;
pub const pass_line = std.fmt.comptimePrint("threadx_cpu1: {d} ticks PASS\r\n", .{shared.pass_ticks});
pub const fail_line = "threadx_cpu1: FAIL\r\n";

const ok: c_int = 0;
inline fn ra8_cgc_init() c_int {
    const Abi = struct {
        extern fn ra8_cgc_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_cgc_init());
}
inline fn ra8_board_uart_console_init(baud_rate: u32) c_int {
    const Abi = struct {
        extern fn ra8_board_uart_console_init(baud_rate: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_init(baud_rate));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) c_int {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_uart_console_flush() c_int {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
inline fn ra8_cpu1_release(mram: *const anyopaque, stack: *const anyopaque) c_int {
    const Abi = struct {
        extern fn ra8_cpu1_release(mram: *const anyopaque, stack: *const anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_cpu1_release(mram, stack));
}
extern const g_ra8_ls_cpu1_mram_start: u8;
extern const g_ra8_ls_cpu1_stack_top: u8;

fn say(line: []const u8) void {
    _ = ra8_board_uart_console_write(line.ptr, line.len);
    _ = ra8_board_uart_console_flush();
}

fn waitTicks(block: *volatile shared.Block) bool {
    var polls: u32 = 0;
    while (polls < spin_limit) : (polls += 1) {
        if (block.signature == shared.signature and block.ticks >= shared.pass_ticks) return true;
    }
    return false;
}

fn park() noreturn {
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const block = shared.block();
    block.signature = 0;
    block.ticks = 0;
    asm volatile ("dsb" ::: .{ .memory = true });
    if (ra8_cgc_init() != ok) park();
    const console = ra8_board_uart_console_init(baud) == ok;
    if (ra8_cpu1_release(&g_ra8_ls_cpu1_mram_start, &g_ra8_ls_cpu1_stack_top) != ok) {
        if (console) say(fail_line);
        park();
    }
    if (console) say(if (waitTicks(block)) pass_line else fail_line);
    park();
}

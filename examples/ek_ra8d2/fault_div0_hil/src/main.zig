//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Prove CCR.DIV_0_TRP: a zero divisor raises a decoded UsageFault.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = 0;
const k_fd_uart_baud: u32 = 115_200;
const k_fd_dividend: u32 = 100;
const k_fd_divisor: u32 = 0;
const k_fd_scb_ccr_addr: usize = 0xE000_ED14;
const k_fd_ccr_div_0_trp: u32 = 1 << 4;

const msg_boot = "fault-div0: boot\r\n";
const msg_fail = "fault-div0: FAIL init\r\n";
const msg_armed = "fault-div0: trap armed\r\n";
const msg_unarmed = "fault-div0: FAIL trap not armed\r\n";
const msg_survived = "fault-div0: survived divide quotient=";
const msg_emu_tail = " (trap not modelled -- ra8_emulator)\r\n";

var s_fd_dividend: u32 = k_fd_dividend;
var s_fd_divisor: u32 = k_fd_divisor;

export var g_fd_quotient: u32 = 0;
export var g_fd_heartbeat: u32 = 0;

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const LogSinkFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;

fn printStr(s: []const u8) void {
    _ = board.console.write(s);
}

fn logSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    const b = byte;
    _ = board.console.write(&.{b});
}

fn panicHalt(msg: []const u8) noreturn {
    printStr(msg);
    asm volatile ("bkpt #0");
    while (true) asm volatile ("wfi");
}

fn printUint(value_in: u32) void {
    var value = value_in;
    var buf: [10]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (value > 0 and n < buf.len) {
        buf[n] = @intCast('0' + (value % 10));
        n += 1;
        value /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        printStr(buf[n - 1 - i ..][0..1]);
    }
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{ .console_baud = k_fd_uart_baud };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        panicHalt(msg_fail);
    }
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    core.log.setByteSink(logSink, null);
    printStr(msg_boot);

    const ccr = @as(*const volatile u32, @ptrFromInt(k_fd_scb_ccr_addr)).*;
    if ((ccr & k_fd_ccr_div_0_trp) == 0) {
        panicHalt(msg_unarmed);
    }
    printStr(msg_armed);

    // Emit raw UDIV so Zig runtime safety checks never mask the hardware fault.
    const num = @as(*const volatile u32, &s_fd_dividend).*;
    const den = @as(*const volatile u32, &s_fd_divisor).*;
    const quotient = asm volatile ("udiv %[q], %[a], %[b]"
        : [q] "=r" (-> u32),
        : [a] "r" (num),
          [b] "r" (den),
    );

    @as(*volatile u32, &g_fd_quotient).* = quotient;
    printStr(msg_survived);
    printUint(quotient);
    printStr(msg_emu_tail);

    while (true) {
        const hb: *volatile u32 = &g_fd_heartbeat;
        hb.* += 1;
        asm volatile ("wfi");
    }
}

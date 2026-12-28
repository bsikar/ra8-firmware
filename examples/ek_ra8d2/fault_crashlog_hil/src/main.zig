//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Cross-reset crash-log + reset-loop guard HIL demo (EK-RA8D2).

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = 0;
const k_ra8_exc_magic_valid: u32 = 4195868333;
const fc_uart_baud: u32 = 115_200;
const fc_synth_exc: u32 = 6;
const fc_synth_pc: u32 = 0x0200_1234;
const fc_synth_lr: u32 = 0x0200_1200;
const fc_synth_cfsr: u32 = 0x0200_0000;

const msg_boot = "crashlog: boot\r\n";
const msg_fail = "crashlog: FAIL init\r\n";
const msg_none = "crashlog: no prior record (cold/first boot)\r\n";
const msg_prior = "crashlog: prior record exc=";
const msg_pc = " pc=";
const msg_loops = " boot_loops=";
const msg_safemode = "crashlog: SAFE-MODE requested -- reset loop, idling\r\n";
const msg_recorded = "crashlog: recorded+readback exc=";
const msg_crlf = "\r\n";
const hex_digits = "0123456789ABCDEF";
const hex_prefix = "0x";

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const ExcFrame = core.crashlog.ExceptionFrame;

const ExcDiag = core.crashlog.ExceptionDiagnostics;

const ExcLast = core.crashlog.ExceptionLast;

const CrashlogRecord = core.crashlog.Record;

const LogSinkFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;

fn printStr(s: []const u8) void {
    _ = board.console.write(s);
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

fn printHex32(value: u32) void {
    printStr(hex_prefix);
    var i: u32 = 0;
    while (i < 8) : (i += 1) {
        const shift: u5 = @intCast((7 - i) * 4);
        const nib: usize = @intCast((value >> shift) & 0xF);
        printStr(hex_digits[nib .. nib + 1]);
    }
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

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{ .console_baud = fc_uart_baud };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        panicHalt(msg_fail);
    }
}

fn printRecord(rec: *const CrashlogRecord) void {
    printStr(msg_prior);
    printUint(rec.fault.exc_number);
    printStr(msg_pc);
    printHex32(rec.fault.frame.pc);
    printStr(msg_loops);
    printUint(rec.boot_loops);
    printStr(msg_crlf);
}

fn makeSynth(out: *ExcLast) void {
    out.* = .{
        .magic = 0,
        .exc_number = 0,
        .frame = .{ .r0 = 0, .r1 = 0, .r2 = 0, .r3 = 0, .r12 = 0, .lr = 0, .pc = 0, .xpsr = 0 },
        .diag = .{ .cfsr = 0, .hfsr = 0, .dfsr = 0, .bfar = 0, .mmfar = 0, .afsr = 0, .sfsr = 0, .sfar = 0 },
        .frame_ptr = 0,
        .nmisr = 0,
    };
    out.magic = k_ra8_exc_magic_valid;
    out.exc_number = fc_synth_exc;
    out.frame.pc = fc_synth_pc;
    out.frame.lr = fc_synth_lr;
    out.diag.cfsr = fc_synth_cfsr;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    core.log.setByteSink(logSink, null);
    printStr(msg_boot);

    core.crashlog.install();

    var rec: CrashlogRecord = .{ .magic = 0, .crc = 0, .boot_loops = 0, .fault = .{
        .magic = 0,
        .exc_number = 0,
        .frame = .{ .r0 = 0, .r1 = 0, .r2 = 0, .r3 = 0, .r12 = 0, .lr = 0, .pc = 0, .xpsr = 0 },
        .diag = .{ .cfsr = 0, .hfsr = 0, .dfsr = 0, .bfar = 0, .mmfar = 0, .afsr = 0, .sfsr = 0, .sfar = 0 },
        .frame_ptr = 0,
        .nmisr = 0,
    } };
    if (core.crashlog.peek(&rec)) {
        printRecord(&rec);
        if (core.crashlog.safeModeRequested()) {
            printStr(msg_safemode);
            core.crashlog.claim();
            while (true) asm volatile ("wfi");
        }
    } else {
        printStr(msg_none);
    }

    var synth: ExcLast = .{
        .magic = 0,
        .exc_number = 0,
        .frame = .{ .r0 = 0, .r1 = 0, .r2 = 0, .r3 = 0, .r12 = 0, .lr = 0, .pc = 0, .xpsr = 0 },
        .diag = .{ .cfsr = 0, .hfsr = 0, .dfsr = 0, .bfar = 0, .mmfar = 0, .afsr = 0, .sfsr = 0, .sfar = 0 },
        .frame_ptr = 0,
        .nmisr = 0,
    };
    makeSynth(&synth);
    core.crashlog.recordFault(&synth);

    if (core.crashlog.peek(&rec)) {
        printStr(msg_recorded);
        printUint(rec.fault.exc_number);
        printStr(msg_pc);
        printHex32(rec.fault.frame.pc);
        printStr(msg_loops);
        printUint(rec.boot_loops);
        printStr(msg_crlf);
    } else {
        panicHalt(msg_fail);
    }

    while (true) asm volatile ("wfi");
}

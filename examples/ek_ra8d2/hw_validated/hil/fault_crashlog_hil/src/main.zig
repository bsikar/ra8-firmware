//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Cross-reset crash-log + reset-loop guard HIL demo (EK-RA8D2).

const k_ra8_ok: u16 = 0;
const k_ra8_exc_magic_valid: u32 = 4195868333;
const k_fc_uart_baud: u32 = 115_200;
const k_fc_synth_exc: u32 = 6;
const k_fc_synth_pc: u32 = 0x0200_1234;
const k_fc_synth_lr: u32 = 0x0200_1200;
const k_fc_synth_cfsr: u32 = 0x0200_0000;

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

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const ExcFrame = extern struct {
    r0: u32 = 0,
    r1: u32 = 0,
    r2: u32 = 0,
    r3: u32 = 0,
    r12: u32 = 0,
    lr: u32 = 0,
    pc: u32 = 0,
    xpsr: u32 = 0,
};

const ExcDiag = extern struct {
    cfsr: u32 = 0,
    hfsr: u32 = 0,
    dfsr: u32 = 0,
    bfar: u32 = 0,
    mmfar: u32 = 0,
    afsr: u32 = 0,
    sfsr: u32 = 0,
    sfar: u32 = 0,
};

const ExcLast = extern struct {
    magic: u32 = 0,
    exc_number: u32 = 0,
    frame: ExcFrame = .{},
    diag: ExcDiag = .{},
    frame_ptr: usize = 0,
    nmisr: u32 = 0,
};

const CrashlogRecord = extern struct {
    magic: u32 = 0,
    crc: u32 = 0,
    boot_loops: u32 = 0,
    fault: ExcLast = .{},
};

const LogSinkFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
extern fn ra8_log_set_byte_sink(sink_fn: LogSinkFn, ctx: ?*anyopaque) void;
extern fn ra8_crashlog_install() void;
extern fn ra8_crashlog_peek(out: *CrashlogRecord) bool;
extern fn ra8_crashlog_safe_mode_requested() bool;
extern fn ra8_crashlog_claim() void;
extern fn ra8_crashlog_record_fault(decoded: *const volatile ExcLast) void;
extern fn ra8_isr_globals_enable() void;

fn printStr(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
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
    var b = byte;
    _ = ra8_board_uart_console_write(@ptrCast(&b), 1);
}

fn panicHalt(msg: []const u8) noreturn {
    printStr(msg);
    asm volatile ("bkpt #0");
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{ .console_baud = k_fc_uart_baud };
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) {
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
    out.* = .{};
    out.magic = k_ra8_exc_magic_valid;
    out.exc_number = k_fc_synth_exc;
    out.frame.pc = k_fc_synth_pc;
    out.frame.lr = k_fc_synth_lr;
    out.diag.cfsr = k_fc_synth_cfsr;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    ra8_log_set_byte_sink(logSink, null);
    printStr(msg_boot);

    ra8_crashlog_install();

    var rec = CrashlogRecord{};
    if (ra8_crashlog_peek(&rec)) {
        printRecord(&rec);
        if (ra8_crashlog_safe_mode_requested()) {
            printStr(msg_safemode);
            ra8_crashlog_claim();
            while (true) asm volatile ("wfi");
        }
    } else {
        printStr(msg_none);
    }

    var synth = ExcLast{};
    makeSynth(&synth);
    ra8_crashlog_record_fault(&synth);

    if (ra8_crashlog_peek(&rec)) {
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

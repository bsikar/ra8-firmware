//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8D2 VBATT backup-register persistence and retention demo.
//! [Ring 1 / app] {World: NS}

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_reset_rstsr1_swrf_msk: u32 = 0x00000004;

const k_bkup_demo_baud: u32 = 115200;
const k_bkup_demo_period_ms: u32 = 1000;
const k_bkup_demo_reset_settle_ms: u32 = 100;
const k_bkup_demo_dec_base: u32 = 10;
const k_bkup_demo_sentinel: u32 = 0x600DCAFE;
const k_bkup_demo_pat_mult: u32 = 0x01010101;
const k_bkup_demo_pat_xor: u32 = 0xA5A5A5A5;
const k_bkup_demo_rstsr_all_mask: u32 = 0x7FFFFFFF;

const k_bkup_demo_data_words: u8 = 30;
const k_bkup_demo_idx_sentinel: u8 = 30;
const k_bkup_demo_idx_boot: u8 = 31;

const s_bkup_demo_ok_msg = "bkup: rw=ok ";
const s_bkup_demo_bad_msg = "bkup: rw=BAD ";
const s_bkup_demo_surv_y = "survived=Y ";
const s_bkup_demo_surv_n = "survived=N ";
const s_bkup_demo_boot_msg = "boot=";
const s_bkup_demo_crlf = "\r\n";

comptime {
    if (s_bkup_demo_surv_y.len != s_bkup_demo_surv_n.len) {
        @compileError("survived=Y / survived=N suffixes must be equal length");
    }
}

const Ra8ResetRaw = extern struct {
    rstsr0: u32 = 0,
    rstsr1: u32 = 0,
    rstsr2: u32 = 0,
};

comptime {
    if (@sizeOf(Ra8ResetRaw) != 12 or @offsetOf(Ra8ResetRaw, "rstsr1") != 4) @compileError("Ra8ResetRaw");
}

pub export var g_bkup_rw_ok: u32 = 0;
pub export var g_bkup_survived: u32 = 0;
pub export var g_bkup_boot_count: u32 = 0;
pub export var g_bkup_heartbeat: u32 = 0;

extern fn ra8_reset_get_raw(out_raw: ?*Ra8ResetRaw) callconv(.c) u16;
extern fn ra8_reset_clear_cause(mask: u32) callconv(.c) u16;
extern fn ra8_reset_software_reset() callconv(.c) void;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn pattern(i: u8) u32 {
    return (@as(u32, i) *% k_bkup_demo_pat_mult) ^ k_bkup_demo_pat_xor;
}

fn writeConsole(bytes: []const u8) void {
    _ = board.console.write(bytes);
}

fn setupOrHalt() void {
    const bringup_cfg: board.bringup.Cfg = .{
        .console_baud = k_bkup_demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var bringup_out: board.bringup.Rates = .{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != core.err.ok) panicHalt();

    const bkup_cfg: hal.bkup.Config = .{
        .vdet_level = hal.bkup.vdet_2p80v,
        .enable_switch = false,
        .enable_backup = true,
    };
    if (hal.bkup.ra8_bkup_init(&bkup_cfg) != core.err.ok) panicHalt();
}

fn rwCheck(out_ok: *u8) u16 {
    var i: u8 = 0;
    while (i < k_bkup_demo_data_words) : (i += 1) {
        const werr = hal.bkup.ra8_bkup_write_word(i, pattern(i));
        if (werr != core.err.ok) return werr;
    }
    var ok: u8 = 1;
    i = 0;
    while (i < k_bkup_demo_data_words) : (i += 1) {
        var got: u32 = 0;
        const rerr = hal.bkup.ra8_bkup_read_word(i, &got);
        if (rerr != core.err.ok) return rerr;
        if (got != pattern(i)) ok = 0;
    }
    out_ok.* = ok;
    return core.err.ok;
}

fn survivalCheck() u16 {
    var sentinel: u32 = 0;
    const serr = hal.bkup.ra8_bkup_read_word(k_bkup_demo_idx_sentinel, &sentinel);
    if (serr != core.err.ok) return serr;

    var boot: u32 = 0;
    if (sentinel == k_bkup_demo_sentinel) {
        @as(*volatile u32, @ptrCast(&g_bkup_survived)).* = 1;
        const rerr = hal.bkup.ra8_bkup_read_word(k_bkup_demo_idx_boot, &boot);
        if (rerr != core.err.ok) return rerr;
        boot +%= 1;
    } else {
        @as(*volatile u32, @ptrCast(&g_bkup_survived)).* = 0;
        boot = 1;
        const merr = hal.bkup.ra8_bkup_write_word(k_bkup_demo_idx_sentinel, k_bkup_demo_sentinel);
        if (merr != core.err.ok) return merr;
    }
    const cerr = hal.bkup.ra8_bkup_write_word(k_bkup_demo_idx_boot, boot);
    if (cerr != core.err.ok) return cerr;
    @as(*volatile u32, @ptrCast(&g_bkup_boot_count)).* = boot;
    return core.err.ok;
}

fn putU32(value: u32) void {
    var digits: [10]u8 = @splat(0);
    var count: usize = 0;
    var rem = value;
    while (true) {
        digits[count] = @intCast('0' + (rem % k_bkup_demo_dec_base));
        rem /= k_bkup_demo_dec_base;
        count += 1;
        if (rem == 0 or count >= digits.len) break;
    }
    while (count > 0) {
        count -= 1;
        _ = board.console.write(digits[count .. count + 1]);
    }
}

fn emitStatus(good: bool) void {
    writeConsole(if (good) s_bkup_demo_ok_msg else s_bkup_demo_bad_msg);
    const survived = @as(*const volatile u32, @ptrCast(&g_bkup_survived)).* != 0;
    writeConsole(if (survived) s_bkup_demo_surv_y else s_bkup_demo_surv_n);
    writeConsole(s_bkup_demo_boot_msg);
    putU32(@as(*const volatile u32, @ptrCast(&g_bkup_boot_count)).*);
    writeConsole(s_bkup_demo_crlf);
}

fn isBoot2(rstsr1: u32, sentinel: u32, prev_boot: u32) bool {
    if ((rstsr1 & k_ra8_reset_rstsr1_swrf_msk) == 0) return false;
    return sentinel == k_bkup_demo_sentinel and prev_boot == 1;
}

fn coldBootResetOrHalt() noreturn {
    var rw: u8 = 0;
    const err = rwCheck(&rw);
    const good = err == core.err.ok and rw != 0;
    @as(*volatile u32, @ptrCast(&g_bkup_rw_ok)).* = if (good) 1 else 0;

    emitStatus(good);
    _ = board.console.flush();
    if (!good) {
        _ = hal.bkup.ra8_bkup_write_word(k_bkup_demo_idx_sentinel, 0);
        panicHalt();
    }
    core.time.delayMs(k_bkup_demo_reset_settle_ms);
    ra8_reset_software_reset();
    panicHalt();
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    if (hal.abi.ra8_reset_init() != core.err.ok) panicHalt();
    var raw = Ra8ResetRaw{};
    if (ra8_reset_get_raw(&raw) != core.err.ok) panicHalt();
    if (ra8_reset_clear_cause(k_bkup_demo_rstsr_all_mask) != core.err.ok) panicHalt();

    var sentinel: u32 = 0;
    var prev_boot: u32 = 0;
    if (hal.bkup.ra8_bkup_read_word(k_bkup_demo_idx_sentinel, &sentinel) != core.err.ok or
        hal.bkup.ra8_bkup_read_word(k_bkup_demo_idx_boot, &prev_boot) != core.err.ok)
    {
        panicHalt();
    }
    const boot2 = isBoot2(raw.rstsr1, sentinel, prev_boot);
    if (!boot2) {
        if (hal.bkup.ra8_bkup_write_word(k_bkup_demo_idx_sentinel, 0) != core.err.ok) panicHalt();
    }
    if (survivalCheck() != core.err.ok) panicHalt();
    if (!boot2) coldBootResetOrHalt();

    while (true) {
        var rw: u8 = 0;
        const err = rwCheck(&rw);
        const good = err == core.err.ok and rw != 0;
        @as(*volatile u32, @ptrCast(&g_bkup_rw_ok)).* = if (good) 1 else 0;

        emitStatus(good);
        _ = board.leds.toggle(if (good) board.leds.led1 else board.leds.led2);
        const hb: *volatile u32 = @ptrCast(&g_bkup_heartbeat);
        hb.* +%= 1;
        core.time.delayMs(k_bkup_demo_period_ms);
    }
}

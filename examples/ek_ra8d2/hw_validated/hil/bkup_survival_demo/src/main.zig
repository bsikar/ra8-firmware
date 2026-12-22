//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8D2 VBATT backup-register persistence and retention demo.
//! [Ring 1 / app] {World: NS}

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_ra8_bkup_vdet_2p80v: u8 = 0;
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

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8BkupConfig = extern struct {
    vdet_level: u8,
    enable_switch: bool,
    enable_backup: bool,
};

const Ra8ResetRaw = extern struct {
    rstsr0: u32 = 0,
    rstsr1: u32 = 0,
    rstsr2: u32 = 0,
};

comptime {
    if (@sizeOf(Ra8BkupConfig) != 3 or @alignOf(Ra8BkupConfig) != 1) @compileError("Ra8BkupConfig");
    if (@sizeOf(Ra8ResetRaw) != 12 or @offsetOf(Ra8ResetRaw, "rstsr1") != 4) @compileError("Ra8ResetRaw");
}

pub export var g_bkup_rw_ok: u32 = 0;
pub export var g_bkup_survived: u32 = 0;
pub export var g_bkup_boot_count: u32 = 0;
pub export var g_bkup_heartbeat: u32 = 0;

inline fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_uart_console_flush() u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
inline fn ra8_board_led_toggle(id: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(id: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(id));
}
extern fn ra8_bkup_init(cfg: ?*const Ra8BkupConfig) callconv(.c) u16;
extern fn ra8_bkup_write_word(index: u8, value: u32) callconv(.c) u16;
extern fn ra8_bkup_read_word(index: u8, out_value: ?*u32) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_reset_init() callconv(.c) u16;
extern fn ra8_reset_get_raw(out_raw: ?*Ra8ResetRaw) callconv(.c) u16;
extern fn ra8_reset_clear_cause(mask: u32) callconv(.c) u16;
extern fn ra8_reset_software_reset() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn pattern(i: u8) u32 {
    return (@as(u32, i) *% k_bkup_demo_pat_mult) ^ k_bkup_demo_pat_xor;
}

fn writeConsole(bytes: []const u8) void {
    _ = ra8_board_uart_console_write(bytes.ptr, bytes.len);
}

fn setupOrHalt() void {
    const bringup_cfg = Ra8BoardBringupCfg{
        .console_baud = k_bkup_demo_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();

    const bkup_cfg = Ra8BkupConfig{
        .vdet_level = k_ra8_bkup_vdet_2p80v,
        .enable_switch = false,
        .enable_backup = true,
    };
    if (ra8_bkup_init(&bkup_cfg) != k_ra8_ok) panicHalt();
}

fn rwCheck(out_ok: *u8) u16 {
    var i: u8 = 0;
    while (i < k_bkup_demo_data_words) : (i += 1) {
        const werr = ra8_bkup_write_word(i, pattern(i));
        if (werr != k_ra8_ok) return werr;
    }
    var ok: u8 = 1;
    i = 0;
    while (i < k_bkup_demo_data_words) : (i += 1) {
        var got: u32 = 0;
        const rerr = ra8_bkup_read_word(i, &got);
        if (rerr != k_ra8_ok) return rerr;
        if (got != pattern(i)) ok = 0;
    }
    out_ok.* = ok;
    return k_ra8_ok;
}

fn survivalCheck() u16 {
    var sentinel: u32 = 0;
    const serr = ra8_bkup_read_word(k_bkup_demo_idx_sentinel, &sentinel);
    if (serr != k_ra8_ok) return serr;

    var boot: u32 = 0;
    if (sentinel == k_bkup_demo_sentinel) {
        @as(*volatile u32, @ptrCast(&g_bkup_survived)).* = 1;
        const rerr = ra8_bkup_read_word(k_bkup_demo_idx_boot, &boot);
        if (rerr != k_ra8_ok) return rerr;
        boot +%= 1;
    } else {
        @as(*volatile u32, @ptrCast(&g_bkup_survived)).* = 0;
        boot = 1;
        const merr = ra8_bkup_write_word(k_bkup_demo_idx_sentinel, k_bkup_demo_sentinel);
        if (merr != k_ra8_ok) return merr;
    }
    const cerr = ra8_bkup_write_word(k_bkup_demo_idx_boot, boot);
    if (cerr != k_ra8_ok) return cerr;
    @as(*volatile u32, @ptrCast(&g_bkup_boot_count)).* = boot;
    return k_ra8_ok;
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
        _ = ra8_board_uart_console_write(@ptrCast(&digits[count]), 1);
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
    const good = err == k_ra8_ok and rw != 0;
    @as(*volatile u32, @ptrCast(&g_bkup_rw_ok)).* = if (good) 1 else 0;

    emitStatus(good);
    _ = ra8_board_uart_console_flush();
    if (!good) {
        _ = ra8_bkup_write_word(k_bkup_demo_idx_sentinel, 0);
        panicHalt();
    }
    ra8_delay_ms(k_bkup_demo_reset_settle_ms);
    ra8_reset_software_reset();
    panicHalt();
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    if (ra8_reset_init() != k_ra8_ok) panicHalt();
    var raw = Ra8ResetRaw{};
    if (ra8_reset_get_raw(&raw) != k_ra8_ok) panicHalt();
    if (ra8_reset_clear_cause(k_bkup_demo_rstsr_all_mask) != k_ra8_ok) panicHalt();

    var sentinel: u32 = 0;
    var prev_boot: u32 = 0;
    if (ra8_bkup_read_word(k_bkup_demo_idx_sentinel, &sentinel) != k_ra8_ok or
        ra8_bkup_read_word(k_bkup_demo_idx_boot, &prev_boot) != k_ra8_ok)
    {
        panicHalt();
    }
    const boot2 = isBoot2(raw.rstsr1, sentinel, prev_boot);
    if (!boot2) {
        if (ra8_bkup_write_word(k_bkup_demo_idx_sentinel, 0) != k_ra8_ok) panicHalt();
    }
    if (survivalCheck() != k_ra8_ok) panicHalt();
    if (!boot2) coldBootResetOrHalt();

    while (true) {
        var rw: u8 = 0;
        const err = rwCheck(&rw);
        const good = err == k_ra8_ok and rw != 0;
        @as(*volatile u32, @ptrCast(&g_bkup_rw_ok)).* = if (good) 1 else 0;

        emitStatus(good);
        _ = ra8_board_led_toggle(if (good) k_ra8_board_led1 else k_ra8_board_led2);
        const hb: *volatile u32 = @ptrCast(&g_bkup_heartbeat);
        hb.* +%= 1;
        ra8_delay_ms(k_bkup_demo_period_ms);
    }
}

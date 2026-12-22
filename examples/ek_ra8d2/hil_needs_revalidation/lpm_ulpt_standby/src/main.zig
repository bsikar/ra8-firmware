//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ULPT0-underflow wake from Software Standby (LPSCR.LPMD = 0x5).

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_isr_prio_default: u8 = 8;
const k_ra8_lpm_dcssmode_128us: u8 = 1;
const k_ra8_lpm_ss2lp_default: u8 = 0;

const k_lus_baud: u32 = 115200;
const k_lus_period_ticks: u32 = 0x4000;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const ra8_lpm_config_t = extern struct {
    io_port_keep: bool,
    opa_bus_keep: bool,
    sscr_fast_return: bool,
    dcdc_softstart: u8,
    sscr_low_power: u8,
};
const IsrFn = *const fn (?*anyopaque) callconv(.c) void;

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(msg: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(msg: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(msg, len));
}
inline fn ra8_board_uart_console_flush() ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
extern fn ra8_isr_init() callconv(.c) ra8_err_t;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_lpm_prcr_unlock() callconv(.c) ra8_err_t;
extern fn ra8_lpm_prcr_relock() callconv(.c) ra8_err_t;
extern fn ra8_lpm_init(cfg: *const ra8_lpm_config_t) callconv(.c) ra8_err_t;
extern fn ra8_lpm_ulpt_wake_prepare(isr: IsrFn, ctx: ?*anyopaque, priority: u8) callconv(.c) ra8_err_t;
extern fn ra8_lpm_ulpt_standby_ticks(ticks: u32) callconv(.c) ra8_err_t;

const s_lus_boot_msg = "lpm_ulpt: boot\r\n";
const s_lus_wake_msg = "lpm_ulpt: wake\r\n";

pub export var g_lpm_ulpt_wake_count: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn ulptIsr(_: ?*anyopaque) callconv(.c) void {
    const p: *volatile u32 = @ptrCast(&g_lpm_ulpt_wake_count);
    p.* += 1;
}

fn setupOrHalt() void {
    const cfg: ra8_board_bringup_cfg_t = .{ .console_baud = k_lus_baud };
    var out: ra8_board_bringup_out_t = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();

    const lpm_cfg: ra8_lpm_config_t = .{
        .io_port_keep = false,
        .opa_bus_keep = true,
        .sscr_fast_return = false,
        .dcdc_softstart = k_ra8_lpm_dcssmode_128us,
        .sscr_low_power = k_ra8_lpm_ss2lp_default,
    };
    if (ra8_lpm_prcr_unlock() != k_ra8_ok) panicHalt();
    const lpm_err = ra8_lpm_init(&lpm_cfg);
    if (ra8_lpm_prcr_relock() != k_ra8_ok) panicHalt();
    if (lpm_err != k_ra8_ok) panicHalt();
}

fn armWake() ra8_err_t {
    const err = ra8_isr_init();
    if (err != k_ra8_ok) return err;
    return ra8_lpm_ulpt_wake_prepare(ulptIsr, null, k_ra8_isr_prio_default);
}

pub fn main() void {
    setupOrHalt();
    if (armWake() != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();

    _ = ra8_board_uart_console_write(s_lus_boot_msg.ptr, s_lus_boot_msg.len);
    _ = ra8_board_uart_console_flush();

    while (true) {
        if (ra8_lpm_ulpt_standby_ticks(k_lus_period_ticks) != k_ra8_ok) break;
        if (ra8_board_uart_console_write(s_lus_wake_msg.ptr, s_lus_wake_msg.len) != k_ra8_ok) break;
        _ = ra8_board_uart_console_flush();
    }
    panicHalt();
}

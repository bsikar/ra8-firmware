//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Periodic-app deep-idle loop: wake-do-work-standby on ULPT0 self-wake.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_isr_prio_default: u8 = 8;
const k_ra8_lpm_dcssmode_128us: u8 = 1;
const k_ra8_lpm_ss2lp_default: u8 = 0;

const k_lpi_baud: u32 = 115200;
const k_lpi_period_ticks: u32 = 0x4000;
const k_lpi_period_count: u32 = 8;

const ra8_board_bringup_cfg_t = board.bringup.Cfg;
const ra8_board_bringup_out_t = board.bringup.Rates;
const ra8_lpm_config_t = extern struct {
    io_port_keep: bool,
    opa_bus_keep: bool,
    sscr_fast_return: bool,
    dcdc_softstart: u8,
    sscr_low_power: u8,
};
const IsrFn = *const fn (?*anyopaque) callconv(.c) void;

const k_lpi_boot_msg = "lpm_periodic_idle: boot\r\n";
const k_lpi_work_msg = "lpm_periodic_idle: work\r\n";
const k_lpi_pass_msg = "lpm_periodic_idle PASS\r\n";

pub export var g_lpm_periodic_wake_count: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn ulptIsr(_: ?*anyopaque) callconv(.c) void {
    const p: *volatile u32 = @ptrCast(&g_lpm_periodic_wake_count);
    p.* += 1;
}

fn setupOrHalt() void {
    const cfg: ra8_board_bringup_cfg_t = .{ .console_baud = k_lpi_baud };
    var out: ra8_board_bringup_out_t = .{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) panicHalt();

    const lpm_cfg: ra8_lpm_config_t = .{
        .io_port_keep = false,
        .opa_bus_keep = true,
        .sscr_fast_return = false,
        .dcdc_softstart = k_ra8_lpm_dcssmode_128us,
        .sscr_low_power = k_ra8_lpm_ss2lp_default,
    };
    if (hal.abi.ra8_lpm_prcr_unlock() != k_ra8_ok) panicHalt();
    const lpm_err = hal.abi.ra8_lpm_init(&lpm_cfg);
    if (hal.abi.ra8_lpm_prcr_relock() != k_ra8_ok) panicHalt();
    if (lpm_err != k_ra8_ok) panicHalt();
}

fn armWake() ra8_err_t {
    const err = hal.isr.init();
    if (err != k_ra8_ok) return err;
    return hal.abi.ra8_lpm_ulpt_wake_prepare(ulptIsr, null, k_ra8_isr_prio_default);
}

fn doWork() ra8_err_t {
    var err = board.leds.toggle(k_ra8_board_led1);
    if (err != k_ra8_ok) return err;
    err = board.console.write(k_lpi_work_msg);
    if (err != k_ra8_ok) return err;
    return board.console.flush();
}

pub fn main() void {
    setupOrHalt();
    if (armWake() != k_ra8_ok) panicHalt();
    hal.isr.enableGlobals();

    if (board.console.write(k_lpi_boot_msg) != k_ra8_ok) panicHalt();
    _ = board.console.flush();

    var period: u32 = 0;
    while (period < k_lpi_period_count) : (period += 1) {
        if (doWork() != k_ra8_ok) panicHalt();
        if (hal.abi.ra8_lpm_ulpt_standby_ticks(k_lpi_period_ticks) != k_ra8_ok) panicHalt();
    }

    _ = hal.abi.ra8_lpm_ulpt_wake_disarm();
    if (board.console.write(k_lpi_pass_msg) != k_ra8_ok) panicHalt();
    _ = board.console.flush();
    panicHalt();
}

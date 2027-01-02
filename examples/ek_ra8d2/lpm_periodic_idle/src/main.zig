//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Periodic-app deep-idle loop: wake-do-work-standby on ULPT0 self-wake.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const Ra8Err = u16;
const ok: Ra8Err = 0;
const ra8_board_led1: u8 = 0;
const ra8_isr_prio_default: u8 = 8;
const ra8_lpm_dcssmode_128us: u8 = 1;
const ra8_lpm_ss2lp_default: u8 = 0;

const lpi_baud: u32 = 115200;
const lpi_period_ticks: u32 = 0x4000;
const lpi_period_count: u32 = 8;

const Ra8BoardBringupCfg = board.bringup.Cfg;
const Ra8BoardBringupOut = board.bringup.Rates;
const Ra8LpmConfig = hal.lpm.Config;
const IsrFn = *const fn (?*anyopaque) void;

const lpi_boot_msg = "lpm_periodic_idle: boot\r\n";
const lpi_work_msg = "lpm_periodic_idle: work\r\n";
const lpi_pass_msg = "lpm_periodic_idle PASS\r\n";

pub export var g_lpm_periodic_wake_count: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn ulptIsr(_: ?*anyopaque) void {
    const p: *volatile u32 = @ptrCast(&g_lpm_periodic_wake_count);
    p.* += 1;
}

fn setupOrHalt() void {
    const cfg: Ra8BoardBringupCfg = .{ .console_baud = lpi_baud };
    var out: Ra8BoardBringupOut = .{};
    if (board.bringup.run(&cfg, &out) != ok) panicHalt();

    const lpm_cfg: Ra8LpmConfig = .{
        .io_port_keep = false,
        .opa_bus_keep = true,
        .sscr_fast_return = false,
        .dcdc_softstart = ra8_lpm_dcssmode_128us,
        .sscr_low_power = ra8_lpm_ss2lp_default,
    };
    if (hal.lpm.prcrUnlock() != ok) panicHalt();
    const lpm_err = hal.lpm.initRaw(&lpm_cfg);
    if (hal.lpm.prcrRelock() != ok) panicHalt();
    if (lpm_err != ok) panicHalt();
}

fn armWake() Ra8Err {
    const err = hal.isr.init();
    if (err != ok) return err;
    return hal.lpm.ulptWakePrepare(ulptIsr, null, ra8_isr_prio_default);
}

fn doWork() Ra8Err {
    var err = board.leds.toggle(ra8_board_led1);
    if (err != ok) return err;
    err = board.console.write(lpi_work_msg);
    if (err != ok) return err;
    return board.console.flush();
}

pub fn main() void {
    setupOrHalt();
    if (armWake() != ok) panicHalt();
    hal.isr.enableGlobals();

    if (board.console.write(lpi_boot_msg) != ok) panicHalt();
    _ = board.console.flush();

    var period: u32 = 0;
    while (period < lpi_period_count) : (period += 1) {
        if (doWork() != ok) panicHalt();
        if (hal.lpm.ulptStandbyTicks(lpi_period_ticks) != ok) panicHalt();
    }

    _ = hal.lpm.ulptWakeDisarm();
    if (board.console.write(lpi_pass_msg) != ok) panicHalt();
    _ = board.console.flush();
    panicHalt();
}

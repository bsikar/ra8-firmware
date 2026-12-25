//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Software Standby (LPSCR.LPMD = 0x5) entry + RTC-alarm wake demo.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ra8_err_t = core.ra8_err_t;
const k_ra8_ok: ra8_err_t = core.err.ok;
const k_ra8_lpm_dcssmode_128us: u8 = 1;
const k_ra8_lpm_ss2lp_default: u8 = 0;
const k_ra8_lpm_wupen0_rtcalm: u32 = 16777216;
const k_ra8_rtc_irq_alarm: u8 = 0x01;
const k_ra8_sleep_mode_software_std: u8 = 5;

const k_lpm_swstd_baud: u32 = 115200;
const k_lpm_swstd_alarm_offset_s: u16 = 5;
const k_lpm_swstd_seed_year: u16 = 2026;
const k_lpm_swstd_seed_month: u8 = 1;
const k_lpm_swstd_seed_day: u8 = 1;
const k_secs_per_min: u16 = 60;
const k_mins_per_hour: u16 = 60;
const k_hours_per_day: u16 = 24;

const ra8_rtc_datetime_t = extern struct {
    year: u16 = 0,
    month: u8 = 0,
    day: u8 = 0,
    weekday: u8 = 0,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
};

extern fn ra8_rtc_clear_status(mask: u8) callconv(.c) ra8_err_t;

const s_lpm_swstd_boot_msg = "lpm_swstd: boot\r\n";

pub export var g_lpm_swstd_wake_count: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg: board.bringup.Cfg = .{ .console_baud = k_lpm_swstd_baud };
    var out: board.bringup.Rates = .{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_rtc_init() != k_ra8_ok) panicHalt();
    const seed: ra8_rtc_datetime_t = .{
        .year = k_lpm_swstd_seed_year,
        .month = k_lpm_swstd_seed_month,
        .day = k_lpm_swstd_seed_day,
    };
    if (hal.abi.ra8_rtc_set(&seed) != k_ra8_ok) panicHalt();
    const lpm_cfg: hal.lpm.Config = .{
        .io_port_keep = false,
        .opa_bus_keep = true,
        .sscr_fast_return = false,
        .dcdc_softstart = k_ra8_lpm_dcssmode_128us,
        .sscr_low_power = k_ra8_lpm_ss2lp_default,
    };
    if (hal.lpm.prcrUnlock() != k_ra8_ok) panicHalt();
    const lpm_err = hal.lpm.init(&lpm_cfg);
    if (hal.lpm.prcrRelock() != k_ra8_ok) panicHalt();
    if (lpm_err != k_ra8_ok) panicHalt();
}

fn addOffset(now: *const ra8_rtc_datetime_t) ra8_rtc_datetime_t {
    var out = now.*;
    const s: u16 = @as(u16, now.second) + k_lpm_swstd_alarm_offset_s;
    out.second = @intCast(s % k_secs_per_min);
    const carm: u16 = s / k_secs_per_min;
    const m: u16 = @as(u16, now.minute) + carm;
    out.minute = @intCast(m % k_mins_per_hour);
    const carh: u16 = m / k_mins_per_hour;
    const h: u16 = @as(u16, now.hour) + carh;
    out.hour = @intCast(h % k_hours_per_day);
    return out;
}

fn armWake(now: *const ra8_rtc_datetime_t) ra8_err_t {
    const a = addOffset(now);
    var err = hal.abi.ra8_rtc_set_alarm(&a);
    if (err != k_ra8_ok) return err;
    err = hal.abi.ra8_rtc_set_irq_enable(k_ra8_rtc_irq_alarm);
    if (err != k_ra8_ok) return err;
    return hal.lpm.armWupen0Bits(k_ra8_lpm_wupen0_rtcalm);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    _ = board.console.write(s_lpm_swstd_boot_msg);

    while (true) {
        var now: ra8_rtc_datetime_t = .{};
        if (hal.abi.ra8_rtc_get(&now) != k_ra8_ok) break;
        if (armWake(&now) != k_ra8_ok) break;
        if (hal.lpm.prcrUnlock() != k_ra8_ok) break;
        const sleep_err = hal.lpm.enterSleep(k_ra8_sleep_mode_software_std);
        if (hal.lpm.prcrRelock() != k_ra8_ok) break;
        if (sleep_err != k_ra8_ok) break;
        const p: *volatile u32 = @ptrCast(&g_lpm_swstd_wake_count);
        p.* += 1;
        _ = ra8_rtc_clear_status(k_ra8_rtc_irq_alarm);
    }
    panicHalt();
}

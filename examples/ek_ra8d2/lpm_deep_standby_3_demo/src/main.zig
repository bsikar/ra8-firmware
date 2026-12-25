//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deep Software Standby 3 (LPSCR.LPMD = 0x10) entry demo.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ra8_err_t = core.ra8_err_t;
const k_ra8_ok: ra8_err_t = core.err.ok;
const k_ra8_lpm_dcssmode_128us: u8 = 1;
const k_ra8_lpm_ss2lp_default: u8 = 0;
const k_ra8_lpm_dpsier_idx_2: u8 = 2;
const k_ra8_lpm_dpsier2_drtcaie_mask: u8 = 8;
const k_ra8_lpm_wupen0_rtcalm: u32 = 16777216;
const k_ra8_rtc_irq_alarm: u8 = 0x01;
const k_ra8_sleep_mode_deep_standby: u8 = 10;

const k_baud: u32 = 115200;
const k_alarm_offset_s: u16 = 5;
const k_seed_year: u16 = 2026;
const k_seed_month: u8 = 1;
const k_seed_day: u8 = 1;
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

const s_boot_msg = "lpm_dpsby3: boot\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bcfg: board.bringup.Cfg = .{ .console_baud = k_baud };
    var bout: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &bout) != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_rtc_init() != k_ra8_ok) panicHalt();
    const seed: ra8_rtc_datetime_t = .{
        .year = k_seed_year,
        .month = k_seed_month,
        .day = k_seed_day,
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
    const s: u16 = @as(u16, now.second) + k_alarm_offset_s;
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
    err = hal.lpm.armDpsier(k_ra8_lpm_dpsier_idx_2, k_ra8_lpm_dpsier2_drtcaie_mask);
    if (err != k_ra8_ok) return err;
    return hal.lpm.armWupen0Bits(k_ra8_lpm_wupen0_rtcalm);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    _ = board.console.write(s_boot_msg);

    while (true) {
        var now: ra8_rtc_datetime_t = .{};
        if (hal.abi.ra8_rtc_get(&now) != k_ra8_ok) break;
        if (armWake(&now) != k_ra8_ok) break;
        if (hal.lpm.prcrUnlock() != k_ra8_ok) break;
        const sleep_err = hal.lpm.enterSleep(k_ra8_sleep_mode_deep_standby);
        if (hal.lpm.prcrRelock() != k_ra8_ok) break;
        if (sleep_err != k_ra8_ok) break;
    }
    panicHalt();
}

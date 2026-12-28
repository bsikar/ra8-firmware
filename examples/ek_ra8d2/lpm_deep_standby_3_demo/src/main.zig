//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deep Software Standby 3 (LPSCR.LPMD = 0x10) entry demo.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const Ra8Err = core.err.Err;
const ra8_lpm_dcssmode_128us: u8 = 1;
const ra8_lpm_ss2lp_default: u8 = 0;
const ra8_lpm_dpsier_idx_2: u8 = 2;
const ra8_lpm_dpsier2_drtcaie_mask: u8 = 8;
const ra8_lpm_wupen0_rtcalm: u32 = 16777216;
const ra8_rtc_irq_alarm: u8 = 0x01;
const ra8_sleep_mode_deep_standby: u8 = 10;

const baud: u32 = 115200;
const alarm_offset_s: u16 = 5;
const seed_year: u16 = 2026;
const seed_month: u8 = 1;
const seed_day: u8 = 1;
const secs_per_min: u16 = 60;
const mins_per_hour: u16 = 60;
const hours_per_day: u16 = 24;

const Ra8RtcDatetime = extern struct {
    year: u16 = 0,
    month: u8 = 0,
    day: u8 = 0,
    weekday: u8 = 0,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
};

const boot_msg = "lpm_dpsby3: boot\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bcfg: board.bringup.Cfg = .{ .console_baud = baud };
    var bout: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &bout) != core.err.ok) panicHalt();
    if (hal.abi.ra8_rtc_init() != core.err.ok) panicHalt();
    const seed: Ra8RtcDatetime = .{
        .year = seed_year,
        .month = seed_month,
        .day = seed_day,
    };
    if (hal.abi.ra8_rtc_set(&seed) != core.err.ok) panicHalt();
    const lpm_cfg: hal.lpm.Config = .{
        .io_port_keep = false,
        .opa_bus_keep = true,
        .sscr_fast_return = false,
        .dcdc_softstart = ra8_lpm_dcssmode_128us,
        .sscr_low_power = ra8_lpm_ss2lp_default,
    };
    if (hal.lpm.prcrUnlock() != core.err.ok) panicHalt();
    const lpm_err = hal.lpm.init(&lpm_cfg);
    if (hal.lpm.prcrRelock() != core.err.ok) panicHalt();
    if (lpm_err != core.err.ok) panicHalt();
}

fn addOffset(now: *const Ra8RtcDatetime) Ra8RtcDatetime {
    var out = now.*;
    const s: u16 = @as(u16, now.second) + alarm_offset_s;
    out.second = @intCast(s % secs_per_min);
    const carm: u16 = s / secs_per_min;
    const m: u16 = @as(u16, now.minute) + carm;
    out.minute = @intCast(m % mins_per_hour);
    const carh: u16 = m / mins_per_hour;
    const h: u16 = @as(u16, now.hour) + carh;
    out.hour = @intCast(h % hours_per_day);
    return out;
}

fn armWake(now: *const Ra8RtcDatetime) Ra8Err {
    const a = addOffset(now);
    var err = hal.abi.ra8_rtc_set_alarm(&a);
    if (err != core.err.ok) return err;
    err = hal.abi.ra8_rtc_set_irq_enable(ra8_rtc_irq_alarm);
    if (err != core.err.ok) return err;
    err = hal.lpm.armDpsier(ra8_lpm_dpsier_idx_2, ra8_lpm_dpsier2_drtcaie_mask);
    if (err != core.err.ok) return err;
    return hal.lpm.armWupen0Bits(ra8_lpm_wupen0_rtcalm);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    _ = board.console.write(boot_msg);

    while (true) {
        var now: Ra8RtcDatetime = .{};
        if (hal.abi.ra8_rtc_get(&now) != core.err.ok) break;
        if (armWake(&now) != core.err.ok) break;
        if (hal.lpm.prcrUnlock() != core.err.ok) break;
        const sleep_err = hal.lpm.enterSleep(ra8_sleep_mode_deep_standby);
        if (hal.lpm.prcrRelock() != core.err.ok) break;
        if (sleep_err != core.err.ok) break;
    }
    panicHalt();
}

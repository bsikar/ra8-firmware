//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 RTC calendar set/get and alarm/periodic status test via `ra8_hal`.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = core.err.ok;
const console_baud: u32 = 115_200;
const rtc_clk_loco: u8 = 1;
const rtc_irq_alarm: u8 = 1;
const rtc_irq_periodic: u8 = 4;
const poll_limit: u32 = 200;

const RtcDatetime = extern struct {
    year: u16 = 0,
    month: u8 = 0,
    day: u8 = 0,
    weekday: u8 = 0,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
};

export var g_rtc_pass: u32 = 0;
export var g_rtc_fail: u32 = 0;

fn failHalt(msg: []const u8) noreturn {
    const fp: *volatile u32 = &g_rtc_fail;
    fp.* +%= 1;
    _ = board.console.write(msg);
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.led1,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &rates) != ok) failHalt("rtc_alarm_fpb_ra8e1: FAIL bringup\r\n");
    hal.isr.enableGlobals();

    if (hal.direct.ra8_rtc_clock_init(rtc_clk_loco) != ok) failHalt("rtc_alarm_fpb_ra8e1: FAIL clk\r\n");
    if (hal.abi.ra8_rtc_init() != ok) failHalt("rtc_alarm_fpb_ra8e1: FAIL init\r\n");

    const seed: RtcDatetime = .{
        .year = 2026,
        .month = 1,
        .day = 2,
        .weekday = 5,
        .hour = 12,
        .minute = 0,
        .second = 0,
    };
    if (hal.abi.ra8_rtc_set(&seed) != ok) failHalt("rtc_alarm_fpb_ra8e1: FAIL set\r\n");

    var now: RtcDatetime = .{};
    if (hal.abi.ra8_rtc_get(&now) != ok) failHalt("rtc_alarm_fpb_ra8e1: FAIL get\r\n");
    if (now.year != 2026 or now.month != 1 or now.day != 2) {
        failHalt("rtc_alarm_fpb_ra8e1: FAIL date_mismatch\r\n");
    }

    var alarm = now;
    alarm.second = (alarm.second + 2) % 60;
    if (hal.abi.ra8_rtc_set_alarm(&alarm) != ok) failHalt("rtc_alarm_fpb_ra8e1: FAIL set_alarm\r\n");
    const mask: u8 = rtc_irq_alarm | rtc_irq_periodic;
    if (hal.abi.ra8_rtc_set_irq_enable(mask) != ok) failHalt("rtc_alarm_fpb_ra8e1: FAIL irq_en\r\n");

    var fired = false;
    var i: u32 = 0;
    while (i < poll_limit) : (i += 1) {
        var status: u8 = 0;
        if (hal.abi.ra8_rtc_get_status(&status) != ok) failHalt("rtc_alarm_fpb_ra8e1: FAIL status\r\n");
        if ((status & mask) != 0) {
            fired = true;
            break;
        }
        core.time.delayMs(50);
    }
    if (!fired) failHalt("rtc_alarm_fpb_ra8e1: FAIL alarm_timeout\r\n");
    if (hal.abi.ra8_rtc_clear_status(mask) != ok) failHalt("rtc_alarm_fpb_ra8e1: FAIL clear\r\n");

    const pp: *volatile u32 = &g_rtc_pass;
    pp.* +%= 1;
    _ = board.leds.toggle(board.leds.led1);
    _ = board.console.write("rtc_alarm_fpb_ra8e1: PASS\r\n");

    while (true) {
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(250);
    }
}

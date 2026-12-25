//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RTC alarm / periodic demo for EK-RA8D2 (rtc_periodic_demo).
//! [Ring 6 / APP] {World: S}

const board = @import("ra8_board");
const hal = @import("ra8_hal");
const core = @import("fw_core");

const k_ra8_ok: u16 = 0;
const k_ra8_rtc_clk_loco: u8 = 1;
const k_rtc_demo_baud: u32 = 115200;
const k_rtc_demo_poll_ms: u32 = 100;
const k_rtc_demo_advance_secs: u32 = 10;
const k_rtc_demo_ms_per_sec: u32 = 1000;
const k_rtc_demo_alarm_offset_s: u16 = 5;
const k_rtc_demo_secs_per_min: u16 = 60;
const k_rtc_demo_mins_per_hour: u16 = 60;
const k_rtc_demo_hours_per_day: u16 = 24;
const k_ra8_rtc_irq_alarm: u8 = 1;
const k_ra8_rtc_irq_periodic: u8 = 4;

const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const Ra8RtcDatetime = extern struct { year: u16 = 0, month: u8 = 0, day: u8 = 0, weekday: u8 = 0, hour: u8 = 0, minute: u8 = 0, second: u8 = 0 };

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u32 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) u32 {
    return board.abi.ra8_board_uart_console_write(buf, len);
}
const ra8_isr_globals_enable = hal.isr.enableGlobals;
const ra8_delay_ms = core.time.delayMs;
extern fn ra8_rtc_clock_init(src: u8) callconv(.c) u16;
const ra8_rtc_init = hal.abi.ra8_rtc_init;
const ra8_rtc_set = hal.abi.ra8_rtc_set;
const ra8_rtc_get = hal.abi.ra8_rtc_get;
const ra8_rtc_set_alarm = hal.abi.ra8_rtc_set_alarm;
const ra8_rtc_set_irq_enable = hal.abi.ra8_rtc_set_irq_enable;
extern fn ra8_rtc_get_status(out_mask: *u8) callconv(.c) u16;
extern fn ra8_rtc_clear_status(mask: u8) callconv(.c) u16;

const s_rtc_demo_boot_msg = "rtc_per: boot\r\n";
const s_rtc_demo_log_msg = "rtc_per: tick\r\n";

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const cfg: Ra8BoardBringupCfg = .{ .console_baud = k_rtc_demo_baud };
    var out: Ra8BoardBringupOut = .{};
    if (ra8_board_bringup(&cfg, &out) != 0) panicHalt();
    if (ra8_rtc_clock_init(k_ra8_rtc_clk_loco) != k_ra8_ok) panicHalt();
    if (ra8_rtc_init() != k_ra8_ok) panicHalt();
    const seed: Ra8RtcDatetime = .{ .year = 2026, .month = 1, .day = 1, .weekday = 0, .hour = 0, .minute = 0, .second = 0 };
    if (ra8_rtc_set(&seed) != k_ra8_ok) panicHalt();
}

fn armAlarm(now: *const Ra8RtcDatetime) u16 {
    var a = now.*;
    const s = @as(u16, a.second) + k_rtc_demo_alarm_offset_s;
    a.second = @intCast(s % k_rtc_demo_secs_per_min);
    const add_min = s / k_rtc_demo_secs_per_min;
    const m = @as(u16, a.minute) + add_min;
    a.minute = @intCast(m % k_rtc_demo_mins_per_hour);
    const add_hr = m / k_rtc_demo_mins_per_hour;
    const h = @as(u16, a.hour) + add_hr;
    a.hour = @intCast(h % k_rtc_demo_hours_per_day);
    const err = ra8_rtc_set_alarm(&a);
    if (err != k_ra8_ok) return err;
    return ra8_rtc_set_irq_enable(k_ra8_rtc_irq_alarm | k_ra8_rtc_irq_periodic);
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    _ = ra8_board_uart_console_write(s_rtc_demo_boot_msg, s_rtc_demo_boot_msg.len);

    const any_mask: u8 = k_ra8_rtc_irq_alarm | k_ra8_rtc_irq_periodic;
    while (true) {
        var now: Ra8RtcDatetime = .{};
        if (ra8_rtc_get(&now) != k_ra8_ok) break;
        if (armAlarm(&now) != k_ra8_ok) break;
        var status: u8 = 0;
        while (true) {
            ra8_delay_ms(k_rtc_demo_poll_ms);
            if (ra8_rtc_get_status(&status) != k_ra8_ok) panicHalt();
            if ((status & any_mask) != 0) break;
        }
        _ = ra8_board_uart_console_write(s_rtc_demo_log_msg, s_rtc_demo_log_msg.len);
        if (ra8_rtc_clear_status(any_mask) != k_ra8_ok) break;
        ra8_delay_ms(k_rtc_demo_advance_secs * k_rtc_demo_ms_per_sec);
    }
    panicHalt();
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 WDT0 windowed refresh verification via `ra8_hal`.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = core.err.ok;
const console_baud: u32 = 115_200;
const wdt0: u8 = 0;
const wdt_timeout_1024: u8 = 0;
const wdt_clkdiv_4: u8 = 1;
const wdt_window_start_75: u8 = 2;
const wdt_window_end_25: u8 = 2;
const wdt_on_expiry_nmi: u8 = 0;
const wdt_sleep_stop: u8 = 1;
const window_low: u16 = 256;
const window_high: u16 = 768;
const poll_limit_ms: u32 = 10_000;

const WdtCfg = extern struct {
    timeout: u8 = 0,
    clock_div: u8 = 0,
    window_start: u8 = 0,
    window_end: u8 = 0,
    on_expiry: u8 = 0,
    stop_in_sleep: u8 = 0,
};

export var g_wdt_refreshes: u32 = 0;
export var g_wdt_fail: u32 = 0;

fn failHalt(msg: []const u8) noreturn {
    const fp: *volatile u32 = &g_wdt_fail;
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
    if (board.bringup.run(&bcfg, &rates) != ok) failHalt("wdt_window_fpb_ra8e1: FAIL bringup\r\n");
    hal.isr.enableGlobals();

    const cfg: WdtCfg = .{
        .timeout = wdt_timeout_1024,
        .clock_div = wdt_clkdiv_4,
        .window_start = wdt_window_start_75,
        .window_end = wdt_window_end_25,
        .on_expiry = wdt_on_expiry_nmi,
        .stop_in_sleep = wdt_sleep_stop,
    };
    if (hal.abi.ra8_wdt_init(&cfg) != ok) failHalt("wdt_window_fpb_ra8e1: FAIL init\r\n");

    var ms: u32 = 0;
    var in_win = false;
    var before_refresh: u16 = 0;
    while (ms < poll_limit_ms) : (ms += 1) {
        var counter: u16 = 0;
        if (hal.direct.ra8_wdt_get_counter(&counter) != ok) {
            failHalt("wdt_window_fpb_ra8e1: FAIL counter\r\n");
        }
        if (counter >= window_low and counter <= window_high) {
            before_refresh = counter;
            in_win = true;
            break;
        }
        core.time.delayMs(1);
    }
    if (!in_win) failHalt("wdt_window_fpb_ra8e1: FAIL window_timeout\r\n");
    if (hal.abi.ra8_wdt_refresh_for(wdt0) != ok) failHalt("wdt_window_fpb_ra8e1: FAIL refresh\r\n");
    if (hal.direct.ra8_wdt_clear_status() != ok) failHalt("wdt_window_fpb_ra8e1: FAIL clear\r\n");

    var after_refresh: u16 = 0;
    if (hal.direct.ra8_wdt_get_counter(&after_refresh) != ok or after_refresh <= before_refresh) {
        failHalt("wdt_window_fpb_ra8e1: FAIL reload\r\n");
    }

    const rp: *volatile u32 = &g_wdt_refreshes;
    rp.* +%= 1;
    _ = board.leds.toggle(board.leds.led1);
    _ = board.console.write("wdt_window_fpb_ra8e1: PASS\r\n");

    while (true) {
        var counter: u16 = 0;
        if (hal.direct.ra8_wdt_get_counter(&counter) == ok and counter >= window_low and counter <= window_high) {
            _ = hal.abi.ra8_wdt_refresh_for(wdt0);
            _ = hal.direct.ra8_wdt_clear_status();
        }
        core.time.delayMs(5);
    }
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GPT one-shot (saw-wave one-shot) HIL demo for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const fw_if_api = @import("fw_if_api");
const hal = @import("ra8_hal");

const ok: u16 = 0;
const ra8_board_led1: u8 = 0;
const ra8_board_bringup_led1: u32 = 1;
const fw_timer_mode_one_shot: u8 = 2;

const gpt_os_demo_period: u32 = 0x0000_FFFF;
const gpt_os_demo_rearm_delay_ms: u32 = 50;
const poll_budget: u32 = 200_000;

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const TimerCh = board.gpt_profile.TimerCh;

const FwTimer = board.gpt_profile.FwTimer;

fn fw_timer_open(tmr: ?*const FwTimer, ch: TimerCh, mode: u8, period: u32) u16 {
    return fw_if_api.timer.open(@ptrCast(@alignCast(tmr)), .{ .index = ch.index }, mode, period);
}
fn fw_timer_start(tmr: ?*const FwTimer, ch: TimerCh) u16 {
    return fw_if_api.timer.start(@ptrCast(@alignCast(tmr)), .{ .index = ch.index });
}
fn fw_timer_take_wrap(tmr: ?*const FwTimer, ch: TimerCh, out_wrapped: *bool) u16 {
    return fw_if_api.timer.takeWrap(@ptrCast(@alignCast(tmr)), .{ .index = ch.index }, out_wrapped);
}

const gpt_os_demo_timer = TimerCh{ .index = 0 };

export var g_gpt_one_shot_match: u32 = 0;
export var g_gpt_one_shot_mismatch: u32 = 0;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{ .leds_mask = ra8_board_bringup_led1 };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ok) panicHalt();
}

fn arm() u16 {
    return fw_timer_open(
        board.gpt_profile.timer(),
        gpt_os_demo_timer,
        fw_timer_mode_one_shot,
        gpt_os_demo_period,
    );
}

fn waitOvf() bool {
    const tmr = board.gpt_profile.timer();
    var i: u32 = 0;
    while (i < poll_budget) : (i += 1) {
        var wrapped = false;
        if (fw_timer_take_wrap(tmr, gpt_os_demo_timer, &wrapped) != ok) return false;
        if (wrapped) return true;
    }
    return false;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    if (arm() != ok) panicHalt();

    while (true) {
        if (fw_timer_start(board.gpt_profile.timer(), gpt_os_demo_timer) != ok) {
            const mp: *volatile u32 = &g_gpt_one_shot_mismatch;
            mp.* += 1;
            core.time.delayMs(gpt_os_demo_rearm_delay_ms);
            continue;
        }
        if (waitOvf()) {
            const p: *volatile u32 = &g_gpt_one_shot_match;
            p.* += 1;
            _ = board.leds.toggle(ra8_board_led1);
        } else {
            const mp: *volatile u32 = &g_gpt_one_shot_mismatch;
            mp.* += 1;
        }
        core.time.delayMs(gpt_os_demo_rearm_delay_ms);
    }
}

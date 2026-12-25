// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! GPT hardware input-capture + external event/pulse counting demo.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_gpt_ecc_period: u32 = 0xFFFFFFFF;
const k_gpt_ecc_min_valid_ticks: u32 = 0x00000064;
const k_gpt_ecc_max_valid_ticks: u32 = 0x7FFFFFFF;
const k_gpt_ecc_poll_period_ms: u32 = 5;
const k_gpt_ecc_capture_channel: u8 = 0;
const k_gpt_ecc_count_channel: u8 = 1;

const k_gpt_ecc_pin_capture: u16 = (@as(u16, 4) << 8) | 8;
const k_gpt_ecc_pin_count: u16 = (@as(u16, 4) << 8) | 9;

const k_ra8_ok: u16 = core.err.ok;
const k_ra8_board_led1: u8 = board.leds.led1;
const k_ra8_board_bringup_led1: u32 = board.bringup.Leds.led1;
const k_ra8_psel_gpt0: u8 = 3;

const k_ra8_gpt_mode_saw_pwm: u8 = 0;
const k_ra8_gpt_ps_div_1: u8 = 0;
const k_ra8_gpt_ccr_a: u8 = 0;
const k_ra8_gpt_status_ccra: u32 = 0x00000001;
const k_ra8_gpt_cap_src_ioca_rising: u32 = 0x00000300;
const k_ra8_gpt_cnt_src_none: u32 = 0x00000000;
const k_ra8_gpt_cnt_src_ioca_rising: u32 = 0x00000300;

const BringupCfg = board.bringup.Cfg;
const BringupOut = board.bringup.Rates;
const GptCfg = hal.gpt.Cfg;

extern fn ra8_gpt_event_count_configure(channel: u8, up_source: u32, down_source: u32) callconv(.c) u16;

pub export var g_gpt_ecc_last_period: u32 = 0;
pub export var g_gpt_ecc_capture_events: u32 = 0;
pub export var g_gpt_ecc_pulse_count: u32 = 0;
pub export var g_gpt_ecc_tick: u32 = 0;

fn writeVol(ptr: *u32, val: u32) void {
    const vp: *volatile u32 = ptr;
    vp.* = val;
}

fn readVol(ptr: *const u32) u32 {
    const vp: *const volatile u32 = ptr;
    return vp.*;
}

fn gptEccPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn gptEccPeriodValid(delta_ticks: u32) bool {
    return (delta_ticks >= k_gpt_ecc_min_valid_ticks) and
        (delta_ticks <= k_gpt_ecc_max_valid_ticks);
}

fn gptEccClocksOrHalt() void {
    const bringup_cfg = BringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        gptEccPanicHalt();
    }
}

fn gptEccRoutePinsOrHalt() void {
    if (hal.abi.ra8_pfs_route_peripheral(k_gpt_ecc_pin_capture, k_ra8_psel_gpt0, "gpt_ecc.gtioc0a") != k_ra8_ok) {
        gptEccPanicHalt();
    }
    if (hal.abi.ra8_pfs_route_peripheral(k_gpt_ecc_pin_count, k_ra8_psel_gpt0, "gpt_ecc.gtioc1a") != k_ra8_ok) {
        gptEccPanicHalt();
    }
}

fn gptEccTimersOrHalt() void {
    const cfg = GptCfg{
        .mode = k_ra8_gpt_mode_saw_pwm,
        .prescaler = k_ra8_gpt_ps_div_1,
        .period = k_gpt_ecc_period,
        .duty_a = 0,
        .duty_b = 0,
        .auto_start = true,
    };
    if (hal.abi.ra8_gpt_init(k_gpt_ecc_capture_channel, &cfg) != k_ra8_ok) gptEccPanicHalt();
    if (hal.abi.ra8_gpt_capture_configure(k_gpt_ecc_capture_channel, k_ra8_gpt_ccr_a, k_ra8_gpt_cap_src_ioca_rising) != k_ra8_ok) {
        gptEccPanicHalt();
    }
    if (hal.abi.ra8_gpt_init(k_gpt_ecc_count_channel, &cfg) != k_ra8_ok) gptEccPanicHalt();
    if (ra8_gpt_event_count_configure(k_gpt_ecc_count_channel, k_ra8_gpt_cnt_src_ioca_rising, k_ra8_gpt_cnt_src_none) != k_ra8_ok) {
        gptEccPanicHalt();
    }
}

fn gptEccServiceCapture(prev_latch: *u32) bool {
    var status: u32 = 0;
    if (hal.abi.ra8_gpt_get_status(k_gpt_ecc_capture_channel, &status) != k_ra8_ok) return false;
    if ((status & k_ra8_gpt_status_ccra) == 0) return false;

    var latch: u32 = 0;
    if (hal.abi.ra8_gpt_capture_read(k_gpt_ecc_capture_channel, k_ra8_gpt_ccr_a, &latch) == k_ra8_ok) {
        const delta = latch -% prev_latch.*;
        prev_latch.* = latch;
        if (gptEccPeriodValid(delta)) {
            writeVol(&g_gpt_ecc_last_period, delta);
            writeVol(&g_gpt_ecc_capture_events, readVol(&g_gpt_ecc_capture_events) +% 1);
            _ = board.leds.toggle(k_ra8_board_led1);
        }
    }
    _ = hal.abi.ra8_gpt_clear_status(k_gpt_ecc_capture_channel, k_ra8_gpt_status_ccra);
    return true;
}

pub fn main() void {
    gptEccClocksOrHalt();
    gptEccRoutePinsOrHalt();
    gptEccTimersOrHalt();
    hal.isr.enableGlobals();

    var prev_latch: u32 = 0;
    var prev_free: u32 = 0;
    var have_prev = false;

    while (true) {
        _ = gptEccServiceCapture(&prev_latch);

        var pulses: u32 = 0;
        if (hal.abi.ra8_gpt_read(k_gpt_ecc_count_channel, &pulses) == k_ra8_ok) {
            writeVol(&g_gpt_ecc_pulse_count, pulses);
        }

        var now_free: u32 = 0;
        if (hal.abi.ra8_gpt_read(k_gpt_ecc_capture_channel, &now_free) == k_ra8_ok) {
            if (have_prev and now_free != prev_free) {
                writeVol(&g_gpt_ecc_tick, readVol(&g_gpt_ecc_tick) +% 1);
            }
            prev_free = now_free;
            have_prev = true;
        }
        core.time.delayMs(k_gpt_ecc_poll_period_ms);
    }
}

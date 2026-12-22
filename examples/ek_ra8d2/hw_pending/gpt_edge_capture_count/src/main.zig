// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! GPT hardware input-capture + external event/pulse counting demo.

const k_gpt_ecc_period: u32 = 0xFFFFFFFF;
const k_gpt_ecc_min_valid_ticks: u32 = 0x00000064;
const k_gpt_ecc_max_valid_ticks: u32 = 0x7FFFFFFF;
const k_gpt_ecc_poll_period_ms: u32 = 5;
const k_gpt_ecc_capture_channel: u8 = 0;
const k_gpt_ecc_count_channel: u8 = 1;

const k_gpt_ecc_pin_capture: u16 = (@as(u16, 4) << 8) | 8;
const k_gpt_ecc_pin_count: u16 = (@as(u16, 4) << 8) | 9;

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_psel_gpt0: u8 = 3;

const k_ra8_gpt_mode_saw_pwm: u8 = 0;
const k_ra8_gpt_ps_div_1: u8 = 0;
const k_ra8_gpt_ccr_a: u8 = 0;
const k_ra8_gpt_status_ccra: u32 = 0x00000001;
const k_ra8_gpt_cap_src_ioca_rising: u32 = 0x00000300;
const k_ra8_gpt_cnt_src_none: u32 = 0x00000000;
const k_ra8_gpt_cnt_src_ioca_rising: u32 = 0x00000300;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const GptCfg = extern struct {
    mode: u8 = 0,
    prescaler: u8 = 0,
    period: u32 = 0,
    duty_a: u32 = 0,
    duty_b: u32 = 0,
    auto_start: bool = false,
};

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) callconv(.c) u16;
extern fn ra8_gpt_init(channel: u8, cfg: *const GptCfg) callconv(.c) u16;
extern fn ra8_gpt_read(channel: u8, out: *u32) callconv(.c) u16;
extern fn ra8_gpt_get_status(channel: u8, out_mask: *u32) callconv(.c) u16;
extern fn ra8_gpt_clear_status(channel: u8, mask: u32) callconv(.c) u16;
extern fn ra8_gpt_capture_configure(channel: u8, which: u8, source_mask: u32) callconv(.c) u16;
extern fn ra8_gpt_capture_read(channel: u8, which: u8, out_value: *u32) callconv(.c) u16;
extern fn ra8_gpt_event_count_configure(channel: u8, up_source: u32, down_source: u32) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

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
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        gptEccPanicHalt();
    }
}

fn gptEccRoutePinsOrHalt() void {
    if (ra8_pfs_route_peripheral(k_gpt_ecc_pin_capture, k_ra8_psel_gpt0, "gpt_ecc.gtioc0a") != k_ra8_ok) {
        gptEccPanicHalt();
    }
    if (ra8_pfs_route_peripheral(k_gpt_ecc_pin_count, k_ra8_psel_gpt0, "gpt_ecc.gtioc1a") != k_ra8_ok) {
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
    if (ra8_gpt_init(k_gpt_ecc_capture_channel, &cfg) != k_ra8_ok) gptEccPanicHalt();
    if (ra8_gpt_capture_configure(k_gpt_ecc_capture_channel, k_ra8_gpt_ccr_a, k_ra8_gpt_cap_src_ioca_rising) != k_ra8_ok) {
        gptEccPanicHalt();
    }
    if (ra8_gpt_init(k_gpt_ecc_count_channel, &cfg) != k_ra8_ok) gptEccPanicHalt();
    if (ra8_gpt_event_count_configure(k_gpt_ecc_count_channel, k_ra8_gpt_cnt_src_ioca_rising, k_ra8_gpt_cnt_src_none) != k_ra8_ok) {
        gptEccPanicHalt();
    }
}

fn gptEccServiceCapture(prev_latch: *u32) bool {
    var status: u32 = 0;
    if (ra8_gpt_get_status(k_gpt_ecc_capture_channel, &status) != k_ra8_ok) return false;
    if ((status & k_ra8_gpt_status_ccra) == 0) return false;

    var latch: u32 = 0;
    if (ra8_gpt_capture_read(k_gpt_ecc_capture_channel, k_ra8_gpt_ccr_a, &latch) == k_ra8_ok) {
        const delta = latch -% prev_latch.*;
        prev_latch.* = latch;
        if (gptEccPeriodValid(delta)) {
            writeVol(&g_gpt_ecc_last_period, delta);
            writeVol(&g_gpt_ecc_capture_events, readVol(&g_gpt_ecc_capture_events) +% 1);
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        }
    }
    _ = ra8_gpt_clear_status(k_gpt_ecc_capture_channel, k_ra8_gpt_status_ccra);
    return true;
}

pub fn main() void {
    gptEccClocksOrHalt();
    gptEccRoutePinsOrHalt();
    gptEccTimersOrHalt();
    ra8_isr_globals_enable();

    var prev_latch: u32 = 0;
    var prev_free: u32 = 0;
    var have_prev = false;

    while (true) {
        _ = gptEccServiceCapture(&prev_latch);

        var pulses: u32 = 0;
        if (ra8_gpt_read(k_gpt_ecc_count_channel, &pulses) == k_ra8_ok) {
            writeVol(&g_gpt_ecc_pulse_count, pulses);
        }

        var now_free: u32 = 0;
        if (ra8_gpt_read(k_gpt_ecc_capture_channel, &now_free) == k_ra8_ok) {
            if (have_prev and now_free != prev_free) {
                writeVol(&g_gpt_ecc_tick, readVol(&g_gpt_ecc_tick) +% 1);
            }
            prev_free = now_free;
            have_prev = true;
        }
        ra8_delay_ms(k_gpt_ecc_poll_period_ms);
    }
}

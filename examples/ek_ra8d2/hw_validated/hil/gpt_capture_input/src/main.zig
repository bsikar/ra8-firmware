//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GPT input-capture-style demo: measure SW1 press period on EK-RA8D2.

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_sw1: u8 = 0;
const k_ra8_board_sw_released: u8 = 0;
const k_ra8_board_sw_pressed: u8 = 1;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_gpt_mode_saw_pwm: u8 = 0;
const k_ra8_gpt_ps_div_64: u8 = 3;

const k_gpt_capture_period: u32 = 0xFFFF_FFFF;
const k_gpt_capture_poll_period_ms: u32 = 10;
const k_gpt_capture_channel: u8 = 0;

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
inline fn ra8_board_sw_init(sw: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_sw_init(sw: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_sw_init(sw));
}
inline fn ra8_board_sw_read(sw: u8, out_pressed: *u8) u16 {
    const Abi = struct {
        extern fn ra8_board_sw_read(sw: u8, out_pressed: *u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_sw_read(sw, out_pressed));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_gpt_init(channel: u8, cfg: *const GptCfg) u16;
extern fn ra8_gpt_read(channel: u8, out: *u32) u16;
extern fn ra8_isr_globals_enable() void;
extern fn ra8_delay_ms(ms: u32) void;

/// HIL liveness counter -- incremented when GTCNT advances between samples.
export var g_gpt_capture_tick: u32 = 0;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    if (ra8_board_sw_init(k_ra8_board_sw1) != k_ra8_ok) panicHalt();
    const cfg = GptCfg{
        .mode = k_ra8_gpt_mode_saw_pwm,
        .prescaler = k_ra8_gpt_ps_div_64,
        .period = k_gpt_capture_period,
        .duty_a = 0,
        .duty_b = 0,
        .auto_start = true,
    };
    if (ra8_gpt_init(k_gpt_capture_channel, &cfg) != k_ra8_ok) panicHalt();
}

fn readCounter() u32 {
    var val: u32 = 0;
    if (ra8_gpt_read(k_gpt_capture_channel, &val) != k_ra8_ok) {
        return 0xFFFF_FFFF;
    }
    return val;
}

fn detectEdge(prev: *u8) bool {
    var now: u8 = k_ra8_board_sw_released;
    if (ra8_board_sw_read(k_ra8_board_sw1, &now) != k_ra8_ok) return false;
    const fell = (prev.* == k_ra8_board_sw_released) and (now == k_ra8_board_sw_pressed);
    prev.* = now;
    return fell;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    var last_state: u8 = k_ra8_board_sw_released;
    var last_tick: u32 = 0;
    var prev_count: u32 = 0;
    var have_prev = false;

    while (true) {
        if (detectEdge(&last_state)) {
            const now = readCounter();
            _ = now -% last_tick;
            last_tick = now;
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        }
        const now_count = readCounter();
        if (now_count != 0xFFFF_FFFF) {
            if (have_prev and (now_count != prev_count)) {
                const tick_ptr: *volatile u32 = &g_gpt_capture_tick;
                tick_ptr.* += 1;
            }
            prev_count = now_count;
            have_prev = true;
        }
        ra8_delay_ms(k_gpt_capture_poll_period_ms);
    }
}

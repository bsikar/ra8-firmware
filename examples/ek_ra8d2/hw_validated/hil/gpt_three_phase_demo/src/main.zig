//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GPT three-phase complementary PWM HIL demo for EK-RA8D2.

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_gpt_mode_saw_pwm: u8 = 0;
const k_ra8_gpt_ps_div_4: u8 = 1;

const k_gpt_duty_advance: u32 = 0x200;
const k_gpt_3p_demo_period: u32 = 0x0000_FFFF;
const k_gpt_3p_demo_step_ms: u32 = 20;
const k_gpt_3p_demo_duty_u: u32 = 0x0000_2000;
const k_gpt_3p_demo_duty_v: u32 = 0x0000_6000;
const k_gpt_3p_demo_duty_w: u32 = 0x0000_A000;
const k_gpt_3p_demo_ch_u: u8 = 0;
const k_gpt_3p_demo_ch_v: u8 = 1;
const k_gpt_3p_demo_ch_w: u8 = 2;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const ThreePhaseCfg = extern struct {
    channels: [3]u8 = .{ 0, 0, 0 },
    mode: u8 = 0,
    prescaler: u8 = 0,
    period_counts: u32 = 0,
    initial_duty_u: u32 = 0,
    initial_duty_v: u32 = 0,
    initial_duty_w: u32 = 0,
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
extern fn ra8_gpt_three_phase_open(cfg: *const ThreePhaseCfg) u16;
extern fn ra8_gpt_three_phase_set_duty(u_duty: u32, v_duty: u32, w_duty: u32) u16;
extern fn ra8_isr_globals_enable() void;
extern fn ra8_delay_ms(ms: u32) void;

export var g_gpt_three_phase_match: u32 = 0;
export var g_gpt_three_phase_mismatch: u32 = 0;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
}

fn arm() u16 {
    const cfg = ThreePhaseCfg{
        .channels = .{ k_gpt_3p_demo_ch_u, k_gpt_3p_demo_ch_v, k_gpt_3p_demo_ch_w },
        .mode = k_ra8_gpt_mode_saw_pwm,
        .prescaler = k_ra8_gpt_ps_div_4,
        .period_counts = k_gpt_3p_demo_period,
        .initial_duty_u = k_gpt_3p_demo_duty_u,
        .initial_duty_v = k_gpt_3p_demo_duty_v,
        .initial_duty_w = k_gpt_3p_demo_duty_w,
    };
    return ra8_gpt_three_phase_open(&cfg);
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    if (arm() != k_ra8_ok) panicHalt();

    var duty_offset: u32 = 0;
    while (true) {
        const period = k_gpt_3p_demo_period;
        const u_duty = (k_gpt_3p_demo_duty_u + duty_offset) & period;
        const v_duty = (k_gpt_3p_demo_duty_v + duty_offset) & period;
        const w_duty = (k_gpt_3p_demo_duty_w + duty_offset) & period;
        if (ra8_gpt_three_phase_set_duty(u_duty, v_duty, w_duty) == k_ra8_ok) {
            const p: *volatile u32 = &g_gpt_three_phase_match;
            p.* += 1;
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        } else {
            const mp: *volatile u32 = &g_gpt_three_phase_mismatch;
            mp.* += 1;
        }
        duty_offset = (duty_offset + k_gpt_duty_advance) & period;
        ra8_delay_ms(k_gpt_3p_demo_step_ms);
    }
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GPT one-shot (saw-wave one-shot) HIL demo for EK-RA8D2.

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1;
const k_fw_timer_mode_one_shot: u8 = 2;

const k_gpt_os_demo_period: u32 = 0x0000_FFFF;
const k_gpt_os_demo_rearm_delay_ms: u32 = 50;
const k_poll_budget: u32 = 200_000;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const TimerCh = extern struct {
    index: u8 = 0,
};

const FwTimer = opaque {};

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
extern fn ra8_board_timer() ?*const FwTimer;
extern fn fw_timer_open(tmr: ?*const FwTimer, ch: TimerCh, mode: u8, period: u32) u16;
extern fn fw_timer_start(tmr: ?*const FwTimer, ch: TimerCh) u16;
extern fn fw_timer_take_wrap(tmr: ?*const FwTimer, ch: TimerCh, out_wrapped: *bool) u16;
extern fn ra8_isr_globals_enable() void;
extern fn ra8_delay_ms(ms: u32) void;

const k_gpt_os_demo_timer = TimerCh{ .index = 0 };

export var g_gpt_one_shot_match: u32 = 0;
export var g_gpt_one_shot_mismatch: u32 = 0;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
}

fn arm() u16 {
    return fw_timer_open(
        ra8_board_timer(),
        k_gpt_os_demo_timer,
        k_fw_timer_mode_one_shot,
        k_gpt_os_demo_period,
    );
}

fn waitOvf() bool {
    const tmr = ra8_board_timer();
    var i: u32 = 0;
    while (i < k_poll_budget) : (i += 1) {
        var wrapped = false;
        if (fw_timer_take_wrap(tmr, k_gpt_os_demo_timer, &wrapped) != k_ra8_ok) return false;
        if (wrapped) return true;
    }
    return false;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    if (arm() != k_ra8_ok) panicHalt();

    while (true) {
        if (fw_timer_start(ra8_board_timer(), k_gpt_os_demo_timer) != k_ra8_ok) {
            const mp: *volatile u32 = &g_gpt_one_shot_mismatch;
            mp.* += 1;
            ra8_delay_ms(k_gpt_os_demo_rearm_delay_ms);
            continue;
        }
        if (waitOvf()) {
            const p: *volatile u32 = &g_gpt_one_shot_match;
            p.* += 1;
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        } else {
            const mp: *volatile u32 = &g_gpt_one_shot_mismatch;
            mp.* += 1;
        }
        ra8_delay_ms(k_gpt_os_demo_rearm_delay_ms);
    }
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 build-foundation blink for R7KA8P1KFLCAC.

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_blink_cpu_hz_at_reset: u32 = 8_400_000;
const k_blink_half_period_ms: u32 = 500;

extern fn ra8_time_init(cpu_hz: u32) callconv(.c) u16;
inline fn ra8_board_led_init(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_init(led));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

pub export var g_blink_ra8p1_tick: u32 = 0;

fn blinkPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    if (ra8_time_init(k_blink_cpu_hz_at_reset) != k_ra8_ok) blinkPanicHalt();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) blinkPanicHalt();
    ra8_isr_globals_enable();
    while (true) {
        if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
        @as(*volatile u32, &g_blink_ra8p1_tick).* +%= 1;
        ra8_delay_ms(k_blink_half_period_ms);
    }
    blinkPanicHalt();
}

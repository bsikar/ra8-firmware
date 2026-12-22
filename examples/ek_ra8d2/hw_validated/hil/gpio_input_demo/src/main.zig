//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SW1 -> LED1 mirror demo for the EK-RA8D2 (hw_validated HIL).

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_sw1: u8 = 0;
const k_ra8_board_sw_released: u8 = 0;
const k_ra8_board_sw_pressed: u8 = 1;
const k_ra8_board_bringup_led1: u32 = 1;
const k_gpio_demo_poll_ms: u32 = 100;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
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
inline fn ra8_board_led_on(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
inline fn ra8_board_led_off(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_off(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_off(led));
}
extern fn ra8_isr_globals_enable() void;
extern fn ra8_delay_ms(ms: u32) void;

/// HIL liveness counter -- read externally by scripts/hil/jlink_memprobe.sh.
export var g_gpio_input_tick: u32 = 0;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const cfg = BringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    if (ra8_board_sw_init(k_ra8_board_sw1) != k_ra8_ok) panicHalt();
}

fn oneIter(out_state: *u8) u16 {
    const err = ra8_board_sw_read(k_ra8_board_sw1, out_state);
    if (err != k_ra8_ok) return err;
    if (out_state.* == k_ra8_board_sw_pressed) {
        return ra8_board_led_on(k_ra8_board_led1);
    }
    return ra8_board_led_off(k_ra8_board_led1);
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    while (true) {
        var s: u8 = k_ra8_board_sw_released;
        if (oneIter(&s) != k_ra8_ok) break;
        const tick_ptr: *volatile u32 = &g_gpio_input_tick;
        tick_ptr.* += 1;
        ra8_delay_ms(k_gpio_demo_poll_ms);
    }
    panicHalt();
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GLCDC parallel-RGB BG-plane color cycle on the EK-RA8D2 panel.

const k_ra8_ok: u16 = 0;

const k_lcd_cycle_ms: u32 = 500;
const k_lcd_powerup_ms: u32 = 500;
const k_lcd_sdram_settle_ms: u32 = 100;
const k_lcd_pin_settle_ms: u32 = 200;

const k_bgc_red: u32 = 0xFF0000;
const k_bgc_green: u32 = 0x00FF00;
const k_bgc_blue: u32 = 0x0000FF;
const k_bgc_white: u32 = 0xFFFFFF;
const k_bgc_cycle_count: usize = 4;

const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_bringup_led3: u32 = 4;
const k_ra8_board_led_blue: u8 = 0;
const k_ra8_board_led_red: u8 = 2;
const k_ra8_board_glcdc_fmt_rgb888: u8 = 0;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_led_on(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_sdramc_init() callconv(.c) u16;
inline fn ra8_board_lcd_panel_power_on() u16 {
    const Abi = struct {
        extern fn ra8_board_lcd_panel_power_on() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_lcd_panel_power_on());
}
inline fn ra8_board_glcdc_init(fmt: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_glcdc_init(fmt: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_glcdc_init(fmt));
}
inline fn ra8_board_panel_backdrop_begin(rgb888: u32) u16 {
    const Abi = struct {
        extern fn ra8_board_panel_backdrop_begin(rgb888: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_panel_backdrop_begin(rgb888));
}
inline fn ra8_board_panel_backdrop_set(rgb888: u32) u16 {
    const Abi = struct {
        extern fn ra8_board_panel_backdrop_set(rgb888: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_panel_backdrop_set(rgb888));
}

const s_lcd_bgc_cycle = [k_bgc_cycle_count]u32{
    k_bgc_red,
    k_bgc_green,
    k_bgc_blue,
    k_bgc_white,
};

fn panicHalt() noreturn {
    _ = ra8_board_led_on(k_ra8_board_led_red);
    while (true) {
        asm volatile ("wfi");
    }
}

fn bringupClocks() void {
    const bringup_cfg = Ra8BoardBringupCfg{
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led3,
        .enable_interrupts = true,
    };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
}

fn bringupPanel() void {
    ra8_delay_ms(k_lcd_powerup_ms);
    if (ra8_sdramc_init() != k_ra8_ok) panicHalt();
    ra8_delay_ms(k_lcd_sdram_settle_ms);
    if (ra8_board_lcd_panel_power_on() != k_ra8_ok) panicHalt();
    if (ra8_board_glcdc_init(k_ra8_board_glcdc_fmt_rgb888) != k_ra8_ok) panicHalt();
    ra8_delay_ms(k_lcd_pin_settle_ms);
    if (ra8_board_panel_backdrop_begin(k_bgc_red) != k_ra8_ok) panicHalt();
}

pub fn main() void {
    bringupClocks();
    bringupPanel();
    var i: usize = 0;
    while (true) {
        _ = ra8_board_panel_backdrop_set(s_lcd_bgc_cycle[i % k_bgc_cycle_count]);
        _ = ra8_board_led_toggle(k_ra8_board_led_blue);
        ra8_delay_ms(k_lcd_cycle_ms);
        i +%= 1;
    }
}

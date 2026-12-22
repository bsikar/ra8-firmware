//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GLCDC parallel-RGB BG-plane color cycle on the EK-RA8D2 panel.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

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

const s_lcd_bgc_cycle = [k_bgc_cycle_count]u32{
    k_bgc_red,
    k_bgc_green,
    k_bgc_blue,
    k_bgc_white,
};

fn panicHalt() noreturn {
    _ = board.leds.on(k_ra8_board_led_red);
    while (true) {
        asm volatile ("wfi");
    }
}

fn bringupClocks() void {
    const bringup_cfg = board.bringup.Cfg{
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led3,
        .enable_interrupts = true,
    };
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
}

fn bringupPanel() void {
    core.time.delayMs(k_lcd_powerup_ms);
    if (hal.abi.ra8_sdramc_init() != k_ra8_ok) panicHalt();
    core.time.delayMs(k_lcd_sdram_settle_ms);
    if (board.panel.powerOn() != k_ra8_ok) panicHalt();
    if (board.panel.glcdcInit(k_ra8_board_glcdc_fmt_rgb888) != k_ra8_ok) panicHalt();
    core.time.delayMs(k_lcd_pin_settle_ms);
    if (board.backdrop.begin(k_bgc_red) != k_ra8_ok) panicHalt();
}

pub fn main() void {
    bringupClocks();
    bringupPanel();
    var i: usize = 0;
    while (true) {
        _ = board.backdrop.set(s_lcd_bgc_cycle[i % k_bgc_cycle_count]);
        _ = board.leds.toggle(k_ra8_board_led_blue);
        core.time.delayMs(k_lcd_cycle_ms);
        i +%= 1;
    }
}

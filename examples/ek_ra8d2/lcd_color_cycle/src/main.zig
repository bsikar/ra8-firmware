//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GLCDC parallel-RGB BG-plane color cycle on the EK-RA8D2 panel.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;

const lcd_cycle_ms: u32 = 500;
const lcd_powerup_ms: u32 = 500;
const lcd_sdram_settle_ms: u32 = 100;
const lcd_pin_settle_ms: u32 = 200;

const bgc_red: u32 = 0xFF0000;
const bgc_green: u32 = 0x00FF00;
const bgc_blue: u32 = 0x0000FF;
const bgc_white: u32 = 0xFFFFFF;
const bgc_cycle_count: usize = 4;

const ra8_board_bringup_led1: u32 = 1;
const ra8_board_bringup_led3: u32 = 4;
const ra8_board_led_blue: u8 = 0;
const ra8_board_led_red: u8 = 2;
const ra8_board_glcdc_fmt_rgb888: u8 = 0;

const lcd_bgc_cycle = [bgc_cycle_count]u32{
    bgc_red,
    bgc_green,
    bgc_blue,
    bgc_white,
};

pub export var g_lcd_color_cycle_frame: u32 = 0;
pub export var g_lcd_color_cycle_err: u32 = 0;

fn recordErr() void {
    const err_ptr: *volatile u32 = &g_lcd_color_cycle_err;
    err_ptr.* +%= 1;
}

fn panicHalt() noreturn {
    recordErr();
    _ = board.leds.on(ra8_board_led_red);
    while (true) {
        asm volatile ("wfi");
    }
}

fn bringupClocks() void {
    const bringup_cfg = board.bringup.Cfg{
        .leds_mask = ra8_board_bringup_led1 | ra8_board_bringup_led3,
        .enable_interrupts = true,
    };
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ok) panicHalt();
}

fn bringupPanel() void {
    core.time.delayMs(lcd_powerup_ms);
    if (hal.abi.ra8_sdramc_init() != ok) panicHalt();
    core.time.delayMs(lcd_sdram_settle_ms);
    if (board.panel.powerOn() != ok) panicHalt();
    if (board.panel.glcdcInit(ra8_board_glcdc_fmt_rgb888) != ok) panicHalt();
    core.time.delayMs(lcd_pin_settle_ms);
    if (board.backdrop.begin(bgc_red) != ok) panicHalt();
}

pub fn main() void {
    bringupClocks();
    bringupPanel();
    const frame_ptr: *volatile u32 = &g_lcd_color_cycle_frame;
    var i: usize = 0;
    while (true) {
        if (board.backdrop.set(lcd_bgc_cycle[i % bgc_cycle_count]) != ok) {
            recordErr();
            break;
        }
        if (board.leds.toggle(ra8_board_led_blue) != ok) {
            recordErr();
            break;
        }
        frame_ptr.* +%= 1;
        core.time.delayMs(lcd_cycle_ms);
        i +%= 1;
    }
    panicHalt();
}

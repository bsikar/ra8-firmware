//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 GLCDC panel bring-up + DRW 2D hardware fill verification.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const console_baud: u32 = 115_200;
const fb_dim: u16 = 32;
const rect_xy: i16 = 8;
const rect_wh: u16 = 16;
const fill_argb: u32 = 0xFF00_FF00;
const drw_fmt_argb8888: u8 = 2;
const idle_budget: u32 = 200_000;

const DrwConfig = extern struct {
    framebuffer_addr: usize,
    pitch_px: u16,
    format: u8,
    enable_caches: bool,
    enable_buffered_writes: bool,
};

const DrwRect = extern struct {
    x: i16,
    y: i16,
    width_px: u16,
    height_px: u16,
    color_argb8888: u32,
};

var drw_fb: [@as(usize, fb_dim) * @as(usize, fb_dim)]u32 align(4) = @splat(0);

pub export var g_glcdc_drw_ra8p1_pass: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const bcfg = board.bringup.Cfg{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
        .enable_interrupts = false,
    };
    var rates = board.bringup.Rates{};
    if (board.bringup.run(&bcfg, &rates) != core.err.ok) panicHalt();
    if (core.time.init(rates.cpuclk0_hz) != core.err.ok) panicHalt();
    hal.isr.enableGlobals();

    const panel_ok = (board.panel.powerOn() == core.err.ok) and
        (board.panel.backlightInit(true) == core.err.ok) and
        (board.panel.glcdcInit(0) == core.err.ok);

    var glcdc_st: u32 = 0;
    const glcdc_stat_ok = hal.direct.ra8_glcdc_get_status(&glcdc_st) == core.err.ok;

    @memset(&drw_fb, 0);
    const drw_cfg = DrwConfig{
        .framebuffer_addr = @intFromPtr(&drw_fb[0]),
        .pitch_px = fb_dim,
        .format = drw_fmt_argb8888,
        .enable_caches = false,
        .enable_buffered_writes = false,
    };
    const rect = DrwRect{
        .x = rect_xy,
        .y = rect_xy,
        .width_px = rect_wh,
        .height_px = rect_wh,
        .color_argb8888 = fill_argb,
    };
    var drw_ok = false;
    if (hal.abi.ra8_drw_init(&drw_cfg) == core.err.ok) {
        if (hal.abi.ra8_drw_fill_rect(&rect) == core.err.ok and
            hal.abi.ra8_drw_wait_idle(idle_budget) == core.err.ok)
        {
            const inside_idx: usize = 16 * @as(usize, fb_dim) + 16;
            const outside_idx: usize = 0;
            drw_ok = (drw_fb[inside_idx] == fill_argb) and (drw_fb[outside_idx] == 0);
        }
    }

    if (panel_ok and glcdc_stat_ok and drw_ok) {
        @as(*volatile u32, &g_glcdc_drw_ra8p1_pass).* = 1;
        _ = board.leds.on(board.leds.led1);
        _ = board.console.write("glcdc_drw_ra8p1: glcdc=OK drw_fill=PASS\r\n");
    } else {
        _ = board.leds.on(board.leds.led2);
        _ = board.console.write("glcdc_drw_ra8p1: FAIL\r\n");
    }
    _ = board.console.flush();
    panicHalt();
}

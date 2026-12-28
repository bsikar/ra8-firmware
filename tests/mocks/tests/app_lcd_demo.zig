// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: GLCDC two-layer bring-up + bouncing-sprite loop.
//! Mirrors examples/ek_ra8d2/lcd_color_cycle/src/main.

const std = @import("std");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");

const sys_oscsf_all_ready: u8 = 0xFF;

const test_lcd_fb_l1_addr: u32 = defs.ra8_board_sdram_base;
const test_lcd_fb_l2_addr: u32 = defs.ra8_board_sdram_base + 0x40000;
const test_lcd_redraw_n: u8 = 4;

const test_lcd_l1_w: u16 = 128;
const test_lcd_l1_h: u16 = 128;
const test_lcd_l2_w: u16 = 320;
const test_lcd_l2_h: u16 = 240;
const test_lcd_l2_x: u16 = 0;
const test_lcd_l2_y: u16 = 0;
const test_lcd_l2_st: u32 = 640;

const test_lcd_alpha: u8 = 0xFF;
const test_lcd_rgb565: u8 = 0x2;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    soc.system.ra8_sys_oscsf().* = sys_oscsf_all_ready;
}

// Pre-GLCDC bring-up: CGC + SysTick + LED1 init.
test "lcd_demo: CGC + SysTick + LED1 init" {
    _ = test_lcd_rgb565;
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_init());
    var hz: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_get_clock_hz(defs.ra8_clock_id_cpuclk0, &hz));
    try std.testing.expectEqual(err.ok, fw_core.time.init(hz));
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_init(defs.ra8_board_led1));
}

// Layer-1 + Layer-2 + blend + start sequence on the GLCDC.
test "lcd_demo: GLCDC two-layer bring-up + start" {
    resetWorld();
    var cfg: defs.Ra8GlcdcConfig = .{};
    cfg.framebuffer_addr = test_lcd_fb_l1_addr;
    cfg.width_px = test_lcd_l1_w;
    cfg.height_px = test_lcd_l1_h;
    cfg.format = soc.glcdc.ra8_glcdc_fmt_rgb565;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_glcdc_init(&cfg));

    var l2: defs.Ra8GlcdcLayer2Cfg = .{};
    l2.framebuffer_addr = test_lcd_fb_l2_addr;
    l2.line_stride_bytes = test_lcd_l2_st;
    l2.width_px = test_lcd_l2_w;
    l2.height_px = test_lcd_l2_h;
    l2.pos_x = test_lcd_l2_x;
    l2.pos_y = test_lcd_l2_y;
    l2.format = soc.glcdc.ra8_glcdc_fmt_rgb565;
    l2.alpha = test_lcd_alpha;
    try std.testing.expectEqual(err.ok, hal.direct.ra8_glcdc_set_layer2(&l2));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_glcdc_set_blend(defs.ra8_blend_alpha, test_lcd_alpha));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_glcdc_set_background_color(0));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_glcdc_start(true));
}

// Per-frame redraw loop: LED1 toggles N times without error.
test "lcd_demo: per-frame LED1 toggle loop" {
    resetWorld();
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_init(defs.ra8_board_led1));
    var i: u8 = 0;
    while (i < test_lcd_redraw_n) : (i += 1) {
        try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_toggle(defs.ra8_board_led1));
    }
}

// NULL config rejected by ra8_glcdc_init (panic-halt path).
test "lcd_demo: ra8_glcdc_init(NULL) rejected" {
    resetWorld();
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_glcdc_init(null));
}

// NULL layer-2 cfg rejected by ra8_glcdc_set_layer2.
test "lcd_demo: set_layer2(NULL) rejected" {
    resetWorld();
    try std.testing.expectEqual(err.null_ptr, hal.direct.ra8_glcdc_set_layer2(null));
}

// Out-of-range blend mode rejected.
test "lcd_demo: set_blend rejects out-of-range mode" {
    resetWorld();
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.direct.ra8_glcdc_set_blend(@as(defs.Ra8GlcdcBlendMode, 0xFF), test_lcd_alpha),
    );
}

// Toggle on out-of-range LED rejected (mid-loop fault path).
test "lcd_demo: led_toggle rejects invalid id" {
    resetWorld();
    try std.testing.expectEqual(
        err.invalid_arg,
        board.abi.ra8_board_led_toggle(@as(defs.Ra8BoardLedId, defs.ra8_board_led_count)),
    );
}

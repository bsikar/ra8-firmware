// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: GLCDC two-layer bring-up + bouncing-sprite loop.
//! Mirrors examples/ek_ra8d2/hw_validated/manual/lcd_color_cycle/src/main.c.

const std = @import("std");
const c = @import("mocks_part1_compat");
const fw_core = @import("fw_core");

const k_sys_oscsf_all_ready: u8 = 0xFF;

const k_test_lcd_fb_l1_addr: u32 = c.k_ra8_board_sdram_base;
const k_test_lcd_fb_l2_addr: u32 = c.k_ra8_board_sdram_base + 0x40000;
const k_test_lcd_redraw_n: u8 = 4;

const k_test_lcd_l1_w: u16 = 128;
const k_test_lcd_l1_h: u16 = 128;
const k_test_lcd_l2_w: u16 = 320;
const k_test_lcd_l2_h: u16 = 240;
const k_test_lcd_l2_x: u16 = 0;
const k_test_lcd_l2_y: u16 = 0;
const k_test_lcd_l2_st: u32 = 640;

const k_test_lcd_alpha: u8 = 0xFF;
const k_test_lcd_rgb565: u8 = 0x2;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    c.ra8_sys_oscsf().* = k_sys_oscsf_all_ready;
}

// Pre-GLCDC bring-up: CGC + SysTick + LED1 init.
test "lcd_demo: CGC + SysTick + LED1 init" {
    _ = k_test_lcd_rgb565;
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_init());
    var hz: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_get_clock_hz(c.k_ra8_clock_id_cpuclk0, &hz));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_time_init(hz));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_init(c.k_ra8_board_led1));
}

// Layer-1 + Layer-2 + blend + start sequence on the GLCDC.
test "lcd_demo: GLCDC two-layer bring-up + start" {
    resetWorld();
    var cfg = std.mem.zeroes(c.ra8_glcdc_config_t);
    cfg.framebuffer_addr = k_test_lcd_fb_l1_addr;
    cfg.width_px = k_test_lcd_l1_w;
    cfg.height_px = k_test_lcd_l1_h;
    cfg.format = c.k_ra8_glcdc_fmt_rgb565;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_init(&cfg));

    var l2 = std.mem.zeroes(c.ra8_glcdc_layer2_cfg_t);
    l2.framebuffer_addr = k_test_lcd_fb_l2_addr;
    l2.line_stride_bytes = k_test_lcd_l2_st;
    l2.width_px = k_test_lcd_l2_w;
    l2.height_px = k_test_lcd_l2_h;
    l2.pos_x = k_test_lcd_l2_x;
    l2.pos_y = k_test_lcd_l2_y;
    l2.format = c.k_ra8_glcdc_fmt_rgb565;
    l2.alpha = k_test_lcd_alpha;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_layer2(&l2));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_blend(c.k_ra8_blend_alpha, k_test_lcd_alpha));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_background_color(0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_start(true));
}

// Per-frame redraw loop: LED1 toggles N times without error.
test "lcd_demo: per-frame LED1 toggle loop" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_init(c.k_ra8_board_led1));
    var i: u8 = 0;
    while (i < k_test_lcd_redraw_n) : (i += 1) {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_toggle(c.k_ra8_board_led1));
    }
}

// NULL config rejected by ra8_glcdc_init (panic-halt path).
test "lcd_demo: ra8_glcdc_init(NULL) rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_glcdc_init(null));
}

// NULL layer-2 cfg rejected by ra8_glcdc_set_layer2.
test "lcd_demo: set_layer2(NULL) rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_glcdc_set_layer2(null));
}

// Out-of-range blend mode rejected.
test "lcd_demo: set_blend rejects out-of-range mode" {
    resetWorld();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_glcdc_set_blend(@as(c.ra8_glcdc_blend_mode_t, 0xFF), k_test_lcd_alpha),
    );
}

// Toggle on out-of-range LED rejected (mid-loop fault path).
test "lcd_demo: led_toggle rejects invalid id" {
    resetWorld();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_board_led_toggle(@as(c.ra8_board_led_id_t, c.k_ra8_board_led_count)),
    );
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the GLCDC driver (ra8_glcdc.c).

const std = @import("std");
const c = @import("hal_part1_compat");

const k_glcdc_probe_cfg: u32 = 0xAA;
const k_glcdc_probe_stat_a: u32 = 0xCAFE;
const k_glcdc_probe_stat_wide: u32 = 0xDEADBEEF;

const k_test_glcdc_fb_addr: u32 = @intCast(c.k_ra8_board_sdram_base);
const k_test_glcdc_fb2_addr: u32 = @intCast(c.k_ra8_board_sdram_base + 0x800000);

const k_test_glcdc_width: u16 = 1024;
const k_test_glcdc_height: u16 = 600;
const k_test_layer2_w: u16 = 320;
const k_test_layer2_h: u16 = 240;
const k_test_layer2_x: u16 = 64;
const k_test_layer2_y: u16 = 32;
const k_test_layer2_strd: u32 = 640;

const k_test_glcdc_h_front: u16 = 160;
const k_test_glcdc_h_back: u16 = 160;
const k_test_glcdc_h_sync: u16 = 4;
const k_test_glcdc_v_front: u16 = 12;
const k_test_glcdc_v_back: u16 = 23;
const k_test_glcdc_v_sync: u16 = 3;

const k_test_glcdc_timing: c.ra8_glcdc_timing_t = .{
    .h_active = k_test_glcdc_width,
    .h_front = k_test_glcdc_h_front,
    .h_back = k_test_glcdc_h_back,
    .h_sync = k_test_glcdc_h_sync,
    .v_active = k_test_glcdc_height,
    .v_front = k_test_glcdc_v_front,
    .v_back = k_test_glcdc_v_back,
    .v_sync = k_test_glcdc_v_sync,
};

const k_test_alpha_half: u8 = 0x80;
const k_test_layer1: u8 = 0;
const k_test_layer2: u8 = 1;
const k_test_clut_small: usize = 4;

const k_test_glcdc_addr_prcr: usize = 0x4001E3FA;
const k_test_glcdc_addr_pdctrgd: usize = 0x4001E110;
const k_test_glcdc_addr_lcdckdivcr: usize = 0x4001E05E;
const k_test_glcdc_addr_lcdckcr: usize = 0x4001E05F;
const k_test_glcdc_addr_hococr: usize = 0x4001E036;

const k_test_glcdc_lcdck_sel_pll1r: u8 = 0x08;
const k_test_glcdc_lcdckdiv4: u8 = 0x02;
const k_test_glcdc_hococr_run: u8 = 0x00;
const k_test_glcdc_pdctrgd_on: u8 = 0x00;
const k_test_glcdc_pdctrgd_gated: u8 = 0x80;
const k_test_glcdc_prcr_relock: u16 = 0xA500;

const k_test_bgc_color: u32 = 0xFF112233;
const k_test_clut_e0: u32 = 0xAA000001;
const k_test_clut_e1: u32 = 0xAA000002;
const k_test_clut_e2: u32 = 0xAA000003;
const k_test_clut_e3: u32 = 0xAA000004;
const k_test_clut_dist: u32 = 0xDEADBEEF;

const k_test_pgeb1_h_back_plus_1: u32 = 161;
const k_test_pgeb1_v_back_plus_1: u32 = 24;
const k_test_glcdc_axi_burst_bytes: u32 = 64;
const k_test_glcdc_bpp_rgb565: u32 = 2;
const k_test_exp_bg_hsize: u32 = (k_test_pgeb1_h_back_plus_1 << 16) | k_test_glcdc_width;
const k_test_exp_bg_vsize: u32 = (k_test_pgeb1_v_back_plus_1 << 16) | k_test_glcdc_height;
const k_test_exp_gr1_fmt: u32 = @as(u32, c.k_ra8_glcdc_fmt_rgb565) << 28;
const k_test_exp_gr1_line_bytes: u32 = @as(u32, k_test_glcdc_width) * k_test_glcdc_bpp_rgb565;
const k_test_exp_gr1_line: u32 = ((@as(u32, k_test_glcdc_height) - 1) << 16) |
    ((k_test_exp_gr1_line_bytes / k_test_glcdc_axi_burst_bytes) - 1);

const k_test_l2s_fmt: u32 = 2 << 28;
const k_test_l2s_flm3: u32 = 640 << 16;
const k_test_l2s_line: u32 = (239 << 16) | 9;
const k_test_l2s_size: u32 = (64 << 16) | 320;
const k_test_l2s_ab2: u32 = (32 << 16) | 240;
const k_test_l2s_ab7: u32 = 0xFF << 16;
const k_test_l2s_ab1: u32 = 3;

const k_test_ckey_rgb: u32 = 0x00FF0000;
const k_test_ckey_ab8: u32 = 0xFFFF0000;
const k_test_ckey_ab7: u32 = 0x01FF0001;
const k_test_ckey_ab1_arcon: u32 = 0x00001000;

const k_test_glcdc_mcdc_clut_zero: u32 = 0;
const k_test_glcdc_mcdc_clut_in_range: u32 = 4;
const k_test_glcdc_mcdc_clut_too_large: u32 = 257;

var s_glcdc_cb_count: u32 = 0;
var s_glcdc_cb_last_mask: u32 = 0;

fn reg8(addr: usize) *volatile u8 {
    return @ptrFromInt(addr);
}

fn reg16(addr: usize) *volatile u16 {
    return @ptrFromInt(addr);
}

fn reg32Slice(addr: usize) [*]volatile u32 {
    return @ptrFromInt(addr);
}

fn stubGlcdcCb(ctx: ?*anyopaque, mask: u32) callconv(.c) void {
    _ = ctx;
    s_glcdc_cb_count += 1;
    s_glcdc_cb_last_mask = mask;
}

fn resetFake() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
}

fn prepW61() void {
    resetFake();
    _ = c.ra8_mstp_init();
    s_glcdc_cb_count = 0;
    s_glcdc_cb_last_mask = 0;
}

fn defaultCfg() c.ra8_glcdc_config_t {
    return .{
        .framebuffer_addr = k_test_glcdc_fb_addr,
        .width_px = k_test_glcdc_width,
        .height_px = k_test_glcdc_height,
        .format = c.k_ra8_glcdc_fmt_rgb565,
        .timing = k_test_glcdc_timing,
    };
}

test "ra8_glcdc_init happy path" {
    resetFake();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_init(&cfg));

    try std.testing.expectEqual(k_test_exp_bg_hsize, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_bg_hsize).*);
    try std.testing.expectEqual(k_test_exp_bg_vsize, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_bg_vsize).*);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_bg_bgc).*);
    try std.testing.expectEqual(k_test_exp_gr1_fmt, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr1_fmt).*);
    try std.testing.expectEqual(k_test_glcdc_fb_addr, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr1_saddr).*);
    try std.testing.expectEqual(k_test_exp_gr1_line, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr1_line).*);

    try std.testing.expectEqual(k_test_glcdc_hococr_run, reg8(k_test_glcdc_addr_hococr).*);
    try std.testing.expectEqual(k_test_glcdc_pdctrgd_on, reg8(k_test_glcdc_addr_pdctrgd).*);
    try std.testing.expectEqual(k_test_glcdc_lcdck_sel_pll1r, reg8(k_test_glcdc_addr_lcdckcr).*);
    try std.testing.expectEqual(k_test_glcdc_lcdckdiv4, reg8(k_test_glcdc_addr_lcdckdivcr).*);
    try std.testing.expectEqual(k_test_glcdc_prcr_relock, reg16(k_test_glcdc_addr_prcr).*);
}

test "ra8_glcdc_init power-on wait retry/exhaustion legs" {
    const cfg = defaultCfg();

    resetFake();
    reg8(k_test_glcdc_addr_pdctrgd).* = k_test_glcdc_pdctrgd_gated;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(reg8(k_test_glcdc_addr_pdctrgd)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_init(&cfg));
    try std.testing.expectEqual(k_test_glcdc_pdctrgd_on, reg8(k_test_glcdc_addr_pdctrgd).*);
    try std.testing.expectEqual(k_test_glcdc_prcr_relock, reg16(k_test_glcdc_addr_prcr).*);

    resetFake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(reg8(k_test_glcdc_addr_lcdckcr), 2));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_init(&cfg));
    try std.testing.expectEqual(k_test_glcdc_lcdck_sel_pll1r, reg8(k_test_glcdc_addr_lcdckcr).*);

    resetFake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(reg8(k_test_glcdc_addr_lcdckcr)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_init(&cfg));
    try std.testing.expectEqual(k_test_glcdc_prcr_relock, reg16(k_test_glcdc_addr_prcr).*);
}

test "ra8_glcdc_init rejects NULL cfg" {
    resetFake();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_glcdc_init(null));
}

test "ra8_glcdc_start enables engine" {
    resetFake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_start(true));
    try std.testing.expectEqual(@as(u32, 1), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_sys_cfg).*);
    try std.testing.expectEqual(@as(u32, 0x101), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_bg_en).*);
    try std.testing.expectEqual(@as(u32, 1), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr1_en).*);
}

test "ra8_glcdc_start disables engine" {
    resetFake();
    c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_sys_cfg).* = k_glcdc_probe_cfg;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_start(false));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_sys_cfg).*);
    try std.testing.expectEqual(@as(u32, 0x10000), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_bg_en).*);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr1_en).*);
}

test "glcdc deinit" {
    prepW61();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_deinit());
}

test "glcdc status read + clear" {
    prepW61();
    c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_sys_stat).* = k_glcdc_probe_stat_wide;

    var mask: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_get_status(&mask));
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), mask);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_clear_status(0xF0F0F0F0));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_glcdc_get_status(null));
}

test "glcdc attach + dispatch" {
    prepW61();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_attach_handler(stubGlcdcCb, @ptrFromInt(0x77)));
    c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_sys_stat).* = k_glcdc_probe_stat_a;
    c.ra8_glcdc_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_glcdc_cb_count);
    try std.testing.expectEqual(@as(u32, 0xCAFE), s_glcdc_cb_last_mask);
}

test "glcdc power transition" {
    prepW61();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_enter_stop());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_exit_stop());
}

test "glcdc set_layer2 happy path" {
    resetFake();
    const cfg: c.ra8_glcdc_layer2_cfg_t = .{
        .framebuffer_addr = k_test_glcdc_fb2_addr,
        .line_stride_bytes = k_test_layer2_strd,
        .width_px = k_test_layer2_w,
        .height_px = k_test_layer2_h,
        .pos_x = k_test_layer2_x,
        .pos_y = k_test_layer2_y,
        .format = c.k_ra8_glcdc_fmt_rgb565,
        .alpha = k_test_alpha_half,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_layer2(&cfg));

    try std.testing.expectEqual(@as(u32, c.k_ra8_glcdc_fmt_rgb565), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_fmt).*);
    try std.testing.expectEqual(k_test_glcdc_fb2_addr, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_saddr).*);
    try std.testing.expectEqual(k_test_layer2_strd << 16, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_flm3).*);
    try std.testing.expectEqual((@as(u32, k_test_layer2_h) << 16) | k_test_layer2_w, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_line).*);
    try std.testing.expectEqual((@as(u32, k_test_layer2_x) << 16) | k_test_layer2_w, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_size).*);
    try std.testing.expectEqual((@as(u32, k_test_layer2_y) << 16) | k_test_layer2_h, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_ab2).*);
    try std.testing.expectEqual((@as(u32, k_test_layer2_x) << 16) | k_test_layer2_w, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_ab5).*);
    try std.testing.expectEqual((@as(u32, k_test_layer2_y) << 16) | k_test_layer2_h, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_ab4).*);
    try std.testing.expectEqual(@as(u32, k_test_alpha_half) << 16, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_ab7).*);
    try std.testing.expectEqual(@as(u32, 1), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_ab1).*);
    try std.testing.expectEqual(@as(u32, 1), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_flmrd).*);
    try std.testing.expectEqual(@as(u32, 1), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_en).*);
}

test "glcdc set_layer2 rejects NULL" {
    resetFake();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_glcdc_set_layer2(null));
}

test "glcdc layer2_show writes correct register images" {
    resetFake();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_glcdc_layer2_show(k_test_glcdc_fb2_addr, k_test_layer2_x, k_test_layer2_y, k_test_layer2_w, k_test_layer2_h),
    );
    try std.testing.expectEqual(k_test_l2s_fmt, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_fmt).*);
    try std.testing.expectEqual(k_test_glcdc_fb2_addr, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_saddr).*);
    try std.testing.expectEqual(k_test_l2s_flm3, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_flm3).*);
    try std.testing.expectEqual(k_test_l2s_line, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_line).*);
    try std.testing.expectEqual(k_test_l2s_size, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_size).*);
    try std.testing.expectEqual(k_test_l2s_ab2, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_ab2).*);
    try std.testing.expectEqual(k_test_l2s_ab2, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_ab4).*);
    try std.testing.expectEqual(k_test_l2s_size, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_ab5).*);
    try std.testing.expectEqual(k_test_l2s_ab7, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_ab7).*);
    try std.testing.expectEqual(k_test_l2s_ab1, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_ab1).*);
    try std.testing.expectEqual(@as(u32, 1), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_flmrd).*);
    try std.testing.expectEqual(@as(u32, 1), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_en).*);
}

test "glcdc layer2_chroma_key_enable: fresh AB1 gets ARCON only" {
    resetFake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_layer2_chroma_key_enable(k_test_ckey_rgb));
    try std.testing.expectEqual(k_test_ckey_ab8, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_ab8).*);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_ab9).*);
    try std.testing.expectEqual(k_test_ckey_ab7, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_ab7).*);
    try std.testing.expectEqual(k_test_ckey_ab1_arcon, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_ab1).*);
    try std.testing.expectEqual(@as(u32, 1), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_en).*);
}

test "glcdc layer2_chroma_key_enable: AB1 OR-in preserves DISPSEL" {
    resetFake();
    c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_ab1).* = k_test_l2s_ab1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_layer2_chroma_key_enable(k_test_ckey_rgb));
    try std.testing.expectEqual(k_test_l2s_ab1 | k_test_ckey_ab1_arcon, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr2_ab1).*);
}

test "glcdc set_blend k_ra8_blend_alpha" {
    resetFake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_blend(c.k_ra8_blend_alpha, k_test_alpha_half));
    try std.testing.expectEqual(@as(u32, 0x1002), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr1_ab1).*);
    try std.testing.expectEqual(@as(u32, k_test_alpha_half) << 16, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr1_ab7).*);
}

test "glcdc set_blend k_ra8_blend_normal" {
    resetFake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_blend(c.k_ra8_blend_normal, 0xFF));
    try std.testing.expectEqual(@as(u32, 2), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr1_ab1).*);
}

test "glcdc set_blend k_ra8_blend_overwrite" {
    resetFake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_blend(c.k_ra8_blend_overwrite, 0));
    try std.testing.expectEqual(@as(u32, 1), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr1_ab1).*);
}

test "glcdc set_blend rejects invalid mode" {
    resetFake();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_glcdc_set_blend(@as(c.ra8_glcdc_blend_mode_t, 0xFF), 0));
}

test "glcdc set_background_color" {
    resetFake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_background_color(k_test_bgc_color));
    try std.testing.expectEqual(k_test_bgc_color, c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_bg_bgc).*);
}

test "glcdc clut double_buffered swap_now=false" {
    resetFake();
    const active0 = reg32Slice(c.k_ra8_glcdc_base_addr + c.k_ra8_glcdc_off_gr1_clut0);
    for (0..k_test_clut_small) |i| {
        active0[i] = k_test_clut_dist;
    }

    const src = [_]u32{ k_test_clut_e0, k_test_clut_e1, k_test_clut_e2, k_test_clut_e3 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_clut_double_buffered(k_test_layer1, &src, k_test_clut_small, false));

    try std.testing.expectEqual(k_test_clut_dist, active0[0]);
    try std.testing.expectEqual(k_test_clut_dist, active0[3]);

    const inactive1 = reg32Slice(c.k_ra8_glcdc_base_addr + c.k_ra8_glcdc_off_gr1_clut1);
    try std.testing.expectEqual(k_test_clut_e0, inactive1[0]);
    try std.testing.expectEqual(k_test_clut_e3, inactive1[3]);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr1_clutint).*);
}

test "glcdc clut double_buffered swap_now=true" {
    resetFake();
    const src = [_]u32{ k_test_clut_e0, k_test_clut_e1, k_test_clut_e2, k_test_clut_e3 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_clut_double_buffered(k_test_layer1, &src, k_test_clut_small, true));
    try std.testing.expectEqual(@as(u32, 0x10000), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr1_clutint).*);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_clut_double_buffered(k_test_layer1, &src, k_test_clut_small, true));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_gr1_clutint).*);
}

test "glcdc clut double_buffered layer 2" {
    resetFake();
    const src = [_]u32{ k_test_clut_e0, k_test_clut_e1, k_test_clut_e2, k_test_clut_e3 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_clut_double_buffered(k_test_layer2, &src, k_test_clut_small, false));

    const inactive1 = reg32Slice(c.k_ra8_glcdc_base_addr + c.k_ra8_glcdc_off_gr2_clut1);
    try std.testing.expectEqual(k_test_clut_e0, inactive1[0]);
    try std.testing.expectEqual(k_test_clut_e3, inactive1[3]);
}

test "glcdc clut rejects NULL src" {
    resetFake();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_glcdc_set_clut_double_buffered(k_test_layer1, null, k_test_clut_small, false));
}

test "glcdc clut rejects bad layer / size" {
    resetFake();
    const src = [_]u32{ 0, 0, 0, 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_glcdc_set_clut_double_buffered(2, &src, k_test_clut_small, false));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_glcdc_set_clut_double_buffered(k_test_layer1, &src, 0, false));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_glcdc_set_clut_double_buffered(k_test_layer1, &src, 257, false));
}

test "glcdc set_dithering modes" {
    resetFake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_dithering(c.k_ra8_dither_off));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_panel_dtha).*);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_dithering(c.k_ra8_dither_truncate));
    try std.testing.expectEqual(@as(u32, 2 << 8), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_panel_dtha).*);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_dithering(c.k_ra8_dither_2x2));
    try std.testing.expectEqual(@as(u32, 3 << 8), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_panel_dtha).*);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_glcdc_set_dithering(@as(c.ra8_glcdc_dither_mode_t, 0xFF)));
}

test "glcdc set_brightness" {
    resetFake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_brightness(0x11, 0x22, 0x33));
    try std.testing.expectEqual(@as(u32, 0x22), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_out_bright1).*);
    try std.testing.expectEqual(@as(u32, (0x33 << 16) | 0x11), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_out_bright2).*);
}

test "glcdc set_contrast" {
    resetFake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_set_contrast(0x40, 0x80, 0xC0));
    try std.testing.expectEqual(@as(u32, (0x80 << 16) | (0xC0 << 8) | 0x40), c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_out_contrast).*);
}

test "glcdc MC/DC set_clut_double_buffered entries range" {
    resetFake();
    const clut = [_]u32{ k_test_clut_e0, k_test_clut_e1, k_test_clut_e2, k_test_clut_e3 };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_glcdc_set_clut_double_buffered(k_test_layer1, &clut, k_test_glcdc_mcdc_clut_in_range, false),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_glcdc_set_clut_double_buffered(k_test_layer1, &clut, k_test_glcdc_mcdc_clut_zero, false),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_glcdc_set_clut_double_buffered(k_test_layer1, &clut, k_test_glcdc_mcdc_clut_too_large, false),
    );
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the GLCDC driver (ra8_glcdc).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const glcdc_probe_cfg: u32 = 0xAA;
const glcdc_probe_stat_a: u32 = 0xCAFE;
const glcdc_probe_stat_wide: u32 = 0xDEADBEEF;

const test_glcdc_fb_addr: u32 = @intCast(ht.ra8_board_sdram_base);
const test_glcdc_fb2_addr: u32 = @intCast(ht.ra8_board_sdram_base + 0x800000);

const test_glcdc_width: u16 = 1024;
const test_glcdc_height: u16 = 600;
const test_layer2_w: u16 = 320;
const test_layer2_h: u16 = 240;
const test_layer2_x: u16 = 64;
const test_layer2_y: u16 = 32;
const test_layer2_strd: u32 = 640;

const test_glcdc_h_front: u16 = 160;
const test_glcdc_h_back: u16 = 160;
const test_glcdc_h_sync: u16 = 4;
const test_glcdc_v_front: u16 = 12;
const test_glcdc_v_back: u16 = 23;
const test_glcdc_v_sync: u16 = 3;

const test_glcdc_timing: ht.Ra8GlcdcTiming = .{
    .h_active = test_glcdc_width,
    .h_front = test_glcdc_h_front,
    .h_back = test_glcdc_h_back,
    .h_sync = test_glcdc_h_sync,
    .v_active = test_glcdc_height,
    .v_front = test_glcdc_v_front,
    .v_back = test_glcdc_v_back,
    .v_sync = test_glcdc_v_sync,
};

const test_alpha_half: u8 = 0x80;
const test_layer1: u8 = 0;
const test_layer2: u8 = 1;
const test_clut_small: usize = 4;

const test_glcdc_addr_prcr: usize = 0x4001E3FA;
const test_glcdc_addr_pdctrgd: usize = 0x4001E110;
const test_glcdc_addr_lcdckdivcr: usize = 0x4001E05E;
const test_glcdc_addr_lcdckcr: usize = 0x4001E05F;
const test_glcdc_addr_hococr: usize = 0x4001E036;

const test_glcdc_lcdck_sel_pll1r: u8 = 0x08;
const test_glcdc_lcdckdiv4: u8 = 0x02;
const test_glcdc_hococr_run: u8 = 0x00;
const test_glcdc_pdctrgd_on: u8 = 0x00;
const test_glcdc_pdctrgd_gated: u8 = 0x80;
const test_glcdc_prcr_relock: u16 = 0xA500;

const test_bgc_color: u32 = 0xFF112233;
const test_clut_e0: u32 = 0xAA000001;
const test_clut_e1: u32 = 0xAA000002;
const test_clut_e2: u32 = 0xAA000003;
const test_clut_e3: u32 = 0xAA000004;
const test_clut_dist: u32 = 0xDEADBEEF;

const test_pgeb1_h_back_plus_1: u32 = 161;
const test_pgeb1_v_back_plus_1: u32 = 24;
const test_glcdc_axi_burst_bytes: u32 = 64;
const test_glcdc_bpp_rgb565: u32 = 2;
const test_exp_bg_hsize: u32 = (test_pgeb1_h_back_plus_1 << 16) | test_glcdc_width;
const test_exp_bg_vsize: u32 = (test_pgeb1_v_back_plus_1 << 16) | test_glcdc_height;
const test_exp_gr1_fmt: u32 = @as(u32, soc.glcdc.ra8_glcdc_fmt_rgb565) << 28;
const test_exp_gr1_line_bytes: u32 = @as(u32, test_glcdc_width) * test_glcdc_bpp_rgb565;
const test_exp_gr1_line: u32 = ((@as(u32, test_glcdc_height) - 1) << 16) |
    ((test_exp_gr1_line_bytes / test_glcdc_axi_burst_bytes) - 1);

const test_l2s_fmt: u32 = 2 << 28;
const test_l2s_flm3: u32 = 640 << 16;
const test_l2s_line: u32 = (239 << 16) | 9;
const test_l2s_size: u32 = (64 << 16) | 320;
const test_l2s_ab2: u32 = (32 << 16) | 240;
const test_l2s_ab7: u32 = 0xFF << 16;
const test_l2s_ab1: u32 = 3;

const test_ckey_rgb: u32 = 0x00FF0000;
const test_ckey_ab8: u32 = 0xFFFF0000;
const test_ckey_ab7: u32 = 0x01FF0001;
const test_ckey_ab1_arcon: u32 = 0x00001000;

const test_glcdc_mcdc_clut_zero: u32 = 0;
const test_glcdc_mcdc_clut_in_range: u32 = 4;
const test_glcdc_mcdc_clut_too_large: u32 = 257;

var glcdc_cb_count: u32 = 0;
var glcdc_cb_last_mask: u32 = 0;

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
    glcdc_cb_count += 1;
    glcdc_cb_last_mask = mask;
}

fn resetFake() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
}

fn prepW61() void {
    resetFake();
    _ = hal.abi.ra8_mstp_init();
    glcdc_cb_count = 0;
    glcdc_cb_last_mask = 0;
}

fn defaultCfg() ht.Ra8GlcdcConfig {
    return .{
        .framebuffer_addr = test_glcdc_fb_addr,
        .width_px = test_glcdc_width,
        .height_px = test_glcdc_height,
        .format = soc.glcdc.ra8_glcdc_fmt_rgb565,
        .timing = test_glcdc_timing,
    };
}

test "ra8_glcdc_init happy path" {
    resetFake();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_init(&cfg));

    try std.testing.expectEqual(test_exp_bg_hsize, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_bg_hsize).*);
    try std.testing.expectEqual(test_exp_bg_vsize, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_bg_vsize).*);
    try std.testing.expectEqual(@as(u32, 0), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_bg_bgc).*);
    try std.testing.expectEqual(test_exp_gr1_fmt, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr1_fmt).*);
    try std.testing.expectEqual(test_glcdc_fb_addr, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr1_saddr).*);
    try std.testing.expectEqual(test_exp_gr1_line, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr1_line).*);

    try std.testing.expectEqual(test_glcdc_hococr_run, reg8(test_glcdc_addr_hococr).*);
    try std.testing.expectEqual(test_glcdc_pdctrgd_on, reg8(test_glcdc_addr_pdctrgd).*);
    try std.testing.expectEqual(test_glcdc_lcdck_sel_pll1r, reg8(test_glcdc_addr_lcdckcr).*);
    try std.testing.expectEqual(test_glcdc_lcdckdiv4, reg8(test_glcdc_addr_lcdckdivcr).*);
    try std.testing.expectEqual(test_glcdc_prcr_relock, reg16(test_glcdc_addr_prcr).*);
}

test "ra8_glcdc_init power-on wait retry/exhaustion legs" {
    const cfg = defaultCfg();

    resetFake();
    reg8(test_glcdc_addr_pdctrgd).* = test_glcdc_pdctrgd_gated;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(reg8(test_glcdc_addr_pdctrgd)));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_init(&cfg));
    try std.testing.expectEqual(test_glcdc_pdctrgd_on, reg8(test_glcdc_addr_pdctrgd).*);
    try std.testing.expectEqual(test_glcdc_prcr_relock, reg16(test_glcdc_addr_prcr).*);

    resetFake();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(reg8(test_glcdc_addr_lcdckcr), 2));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_init(&cfg));
    try std.testing.expectEqual(test_glcdc_lcdck_sel_pll1r, reg8(test_glcdc_addr_lcdckcr).*);

    resetFake();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(reg8(test_glcdc_addr_lcdckcr)));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_init(&cfg));
    try std.testing.expectEqual(test_glcdc_prcr_relock, reg16(test_glcdc_addr_prcr).*);
}

test "ra8_glcdc_init rejects NULL cfg" {
    resetFake();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_glcdc_init(null));
}

test "ra8_glcdc_start enables engine" {
    resetFake();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_start(true));
    try std.testing.expectEqual(@as(u32, 1), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_sys_cfg).*);
    try std.testing.expectEqual(@as(u32, 0x101), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_bg_en).*);
    try std.testing.expectEqual(@as(u32, 1), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr1_en).*);
}

test "ra8_glcdc_start disables engine" {
    resetFake();
    soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_sys_cfg).* = glcdc_probe_cfg;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_start(false));
    try std.testing.expectEqual(@as(u32, 0), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_sys_cfg).*);
    try std.testing.expectEqual(@as(u32, 0x10000), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_bg_en).*);
    try std.testing.expectEqual(@as(u32, 0), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr1_en).*);
}

test "glcdc deinit" {
    prepW61();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_deinit());
}

test "glcdc status read + clear" {
    prepW61();
    soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_sys_stat).* = glcdc_probe_stat_wide;

    var mask: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_get_status(&mask));
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), mask);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_clear_status(0xF0F0F0F0));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_glcdc_get_status(null));
}

test "glcdc attach + dispatch" {
    prepW61();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_attach_handler(stubGlcdcCb, @ptrFromInt(0x77)));
    soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_sys_stat).* = glcdc_probe_stat_a;
    hal.direct.ra8_glcdc_dispatch();
    try std.testing.expectEqual(@as(u32, 1), glcdc_cb_count);
    try std.testing.expectEqual(@as(u32, 0xCAFE), glcdc_cb_last_mask);
}

test "glcdc power transition" {
    prepW61();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_enter_stop());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_exit_stop());
}

test "glcdc set_layer2 happy path" {
    resetFake();
    const cfg: ht.Ra8GlcdcLayer2Cfg = .{
        .framebuffer_addr = test_glcdc_fb2_addr,
        .line_stride_bytes = test_layer2_strd,
        .width_px = test_layer2_w,
        .height_px = test_layer2_h,
        .pos_x = test_layer2_x,
        .pos_y = test_layer2_y,
        .format = soc.glcdc.ra8_glcdc_fmt_rgb565,
        .alpha = test_alpha_half,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_set_layer2(&cfg));

    try std.testing.expectEqual(@as(u32, soc.glcdc.ra8_glcdc_fmt_rgb565), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_fmt).*);
    try std.testing.expectEqual(test_glcdc_fb2_addr, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_saddr).*);
    try std.testing.expectEqual(test_layer2_strd << 16, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_flm3).*);
    try std.testing.expectEqual((@as(u32, test_layer2_h) << 16) | test_layer2_w, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_line).*);
    try std.testing.expectEqual((@as(u32, test_layer2_x) << 16) | test_layer2_w, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_size).*);
    try std.testing.expectEqual((@as(u32, test_layer2_y) << 16) | test_layer2_h, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_ab2).*);
    try std.testing.expectEqual((@as(u32, test_layer2_x) << 16) | test_layer2_w, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_ab5).*);
    try std.testing.expectEqual((@as(u32, test_layer2_y) << 16) | test_layer2_h, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_ab4).*);
    try std.testing.expectEqual(@as(u32, test_alpha_half) << 16, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_ab7).*);
    try std.testing.expectEqual(@as(u32, 1), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_ab1).*);
    try std.testing.expectEqual(@as(u32, 1), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_flmrd).*);
    try std.testing.expectEqual(@as(u32, 1), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_en).*);
}

test "glcdc set_layer2 rejects NULL" {
    resetFake();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_glcdc_set_layer2(null));
}

test "glcdc layer2_show writes correct register images" {
    resetFake();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_glcdc_layer2_show(test_glcdc_fb2_addr, test_layer2_x, test_layer2_y, test_layer2_w, test_layer2_h),
    );
    try std.testing.expectEqual(test_l2s_fmt, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_fmt).*);
    try std.testing.expectEqual(test_glcdc_fb2_addr, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_saddr).*);
    try std.testing.expectEqual(test_l2s_flm3, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_flm3).*);
    try std.testing.expectEqual(test_l2s_line, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_line).*);
    try std.testing.expectEqual(test_l2s_size, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_size).*);
    try std.testing.expectEqual(test_l2s_ab2, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_ab2).*);
    try std.testing.expectEqual(test_l2s_ab2, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_ab4).*);
    try std.testing.expectEqual(test_l2s_size, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_ab5).*);
    try std.testing.expectEqual(test_l2s_ab7, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_ab7).*);
    try std.testing.expectEqual(test_l2s_ab1, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_ab1).*);
    try std.testing.expectEqual(@as(u32, 1), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_flmrd).*);
    try std.testing.expectEqual(@as(u32, 1), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_en).*);
}

test "glcdc layer2_chroma_key_enable: fresh AB1 gets ARCON only" {
    resetFake();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_layer2_chroma_key_enable(test_ckey_rgb));
    try std.testing.expectEqual(test_ckey_ab8, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_ab8).*);
    try std.testing.expectEqual(@as(u32, 0), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_ab9).*);
    try std.testing.expectEqual(test_ckey_ab7, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_ab7).*);
    try std.testing.expectEqual(test_ckey_ab1_arcon, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_ab1).*);
    try std.testing.expectEqual(@as(u32, 1), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_en).*);
}

test "glcdc layer2_chroma_key_enable: AB1 OR-in preserves DISPSEL" {
    resetFake();
    soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_ab1).* = test_l2s_ab1;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_layer2_chroma_key_enable(test_ckey_rgb));
    try std.testing.expectEqual(test_l2s_ab1 | test_ckey_ab1_arcon, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr2_ab1).*);
}

test "glcdc set_blend k_ra8_blend_alpha" {
    resetFake();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_set_blend(ht.ra8_blend_alpha, test_alpha_half));
    try std.testing.expectEqual(@as(u32, 0x1002), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr1_ab1).*);
    try std.testing.expectEqual(@as(u32, test_alpha_half) << 16, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr1_ab7).*);
}

test "glcdc set_blend k_ra8_blend_normal" {
    resetFake();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_set_blend(ht.ra8_blend_normal, 0xFF));
    try std.testing.expectEqual(@as(u32, 2), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr1_ab1).*);
}

test "glcdc set_blend k_ra8_blend_overwrite" {
    resetFake();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_set_blend(ht.ra8_blend_overwrite, 0));
    try std.testing.expectEqual(@as(u32, 1), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr1_ab1).*);
}

test "glcdc set_blend rejects invalid mode" {
    resetFake();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_glcdc_set_blend(@as(ht.Ra8GlcdcBlendMode, 0xFF), 0));
}

test "glcdc set_background_color" {
    resetFake();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_set_background_color(test_bgc_color));
    try std.testing.expectEqual(test_bgc_color, soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_bg_bgc).*);
}

test "glcdc clut double_buffered swap_now=false" {
    resetFake();
    const active0 = reg32Slice(soc.glcdc.ra8_glcdc_base_addr + soc.glcdc.ra8_glcdc_off_gr1_clut0);
    for (0..test_clut_small) |i| {
        active0[i] = test_clut_dist;
    }

    const src = [_]u32{ test_clut_e0, test_clut_e1, test_clut_e2, test_clut_e3 };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_set_clut_double_buffered(test_layer1, &src, test_clut_small, false));

    try std.testing.expectEqual(test_clut_dist, active0[0]);
    try std.testing.expectEqual(test_clut_dist, active0[3]);

    const inactive1 = reg32Slice(soc.glcdc.ra8_glcdc_base_addr + soc.glcdc.ra8_glcdc_off_gr1_clut1);
    try std.testing.expectEqual(test_clut_e0, inactive1[0]);
    try std.testing.expectEqual(test_clut_e3, inactive1[3]);
    try std.testing.expectEqual(@as(u32, 0), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr1_clutint).*);
}

test "glcdc clut double_buffered swap_now=true" {
    resetFake();
    const src = [_]u32{ test_clut_e0, test_clut_e1, test_clut_e2, test_clut_e3 };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_set_clut_double_buffered(test_layer1, &src, test_clut_small, true));
    try std.testing.expectEqual(@as(u32, 0x10000), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr1_clutint).*);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_set_clut_double_buffered(test_layer1, &src, test_clut_small, true));
    try std.testing.expectEqual(@as(u32, 0), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_gr1_clutint).*);
}

test "glcdc clut double_buffered layer 2" {
    resetFake();
    const src = [_]u32{ test_clut_e0, test_clut_e1, test_clut_e2, test_clut_e3 };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_set_clut_double_buffered(test_layer2, &src, test_clut_small, false));

    const inactive1 = reg32Slice(soc.glcdc.ra8_glcdc_base_addr + soc.glcdc.ra8_glcdc_off_gr2_clut1);
    try std.testing.expectEqual(test_clut_e0, inactive1[0]);
    try std.testing.expectEqual(test_clut_e3, inactive1[3]);
}

test "glcdc clut rejects NULL src" {
    resetFake();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_glcdc_set_clut_double_buffered(test_layer1, null, test_clut_small, false));
}

test "glcdc clut rejects bad layer / size" {
    resetFake();
    const src = [_]u32{ 0, 0, 0, 0 };
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_glcdc_set_clut_double_buffered(2, &src, test_clut_small, false));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_glcdc_set_clut_double_buffered(test_layer1, &src, 0, false));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_glcdc_set_clut_double_buffered(test_layer1, &src, 257, false));
}

test "glcdc set_dithering modes" {
    resetFake();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_set_dithering(ht.ra8_dither_off));
    try std.testing.expectEqual(@as(u32, 0), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_panel_dtha).*);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_set_dithering(ht.ra8_dither_truncate));
    try std.testing.expectEqual(@as(u32, 2 << 8), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_panel_dtha).*);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_set_dithering(ht.ra8_dither_2x2));
    try std.testing.expectEqual(@as(u32, 3 << 8), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_panel_dtha).*);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_glcdc_set_dithering(@as(ht.Ra8GlcdcDitherMode, 0xFF)));
}

test "glcdc set_brightness" {
    resetFake();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_set_brightness(0x11, 0x22, 0x33));
    try std.testing.expectEqual(@as(u32, 0x22), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_out_bright1).*);
    try std.testing.expectEqual(@as(u32, (0x33 << 16) | 0x11), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_out_bright2).*);
}

test "glcdc set_contrast" {
    resetFake();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_set_contrast(0x40, 0x80, 0xC0));
    try std.testing.expectEqual(@as(u32, (0x80 << 16) | (0xC0 << 8) | 0x40), soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_out_contrast).*);
}

test "glcdc MC/DC set_clut_double_buffered entries range" {
    resetFake();
    const clut = [_]u32{ test_clut_e0, test_clut_e1, test_clut_e2, test_clut_e3 };
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_glcdc_set_clut_double_buffered(test_layer1, &clut, test_glcdc_mcdc_clut_in_range, false),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_glcdc_set_clut_double_buffered(test_layer1, &clut, test_glcdc_mcdc_clut_zero, false),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_glcdc_set_clut_double_buffered(test_layer1, &clut, test_glcdc_mcdc_clut_too_large, false),
    );
}

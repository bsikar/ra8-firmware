// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_vin_config.c`.

const std = @import("std");
const c = @import("graphics_test_compat");
const hal_vin = @import("ra8_hal_ext").vin(c);
const vin_util = @import("vin_test_util.zig").forC(c);

const k_t_plane_len: usize = 256;
const k_t_cb_mask: u8 = 0x55;
const k_t_cr_mask: u8 = 0xAA;

const k_t_conv_mode_bad: u8 = 7;
const k_t_field_num_bad: u8 = 5;
const k_t_vchannel_bad: u8 = 99;
const k_t_line_count_reg: u32 = 0x123;

const k_ra8_vin_test_field_even_one: u8 = 1;

var s_vin_cb_count: u32 = 0;
var s_vin_cb_last_mask: u32 = 0;
var s_vin_cb_last_ctx: ?*anyopaque = null;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    s_vin_cb_count = 0;
    s_vin_cb_last_mask = 0;
    s_vin_cb_last_ctx = null;
}

fn stubVinCb(ctx: ?*anyopaque, mask: u32) callconv(.c) void {
    s_vin_cb_count += 1;
    s_vin_cb_last_mask = mask;
    s_vin_cb_last_ctx = ctx;
}

test "vin set_preclip" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    const w: hal_vin.ra8_vin_preclip_t = .{
        .line_start = 4,
        .line_end = 595,
        .pixel_start = 0,
        .pixel_end = 1023,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_preclip(&w));
    try std.testing.expectEqual(@as(u32, 4), c.ra8_vin_reg32(c.k_ra8_vin_off_slprc).*);
    try std.testing.expectEqual(@as(u32, 595), c.ra8_vin_reg32(c.k_ra8_vin_off_elprc).*);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_vin_reg32(c.k_ra8_vin_off_spprc).*);
    try std.testing.expectEqual(@as(u32, 1023), c.ra8_vin_reg32(c.k_ra8_vin_off_epprc).*);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_vin.ra8_vin_set_preclip(null));

    const bad: hal_vin.ra8_vin_preclip_t = .{
        .line_start = 100,
        .line_end = 50,
        .pixel_start = 0,
        .pixel_end = 1023,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_preclip(&bad));

    const huge: hal_vin.ra8_vin_preclip_t = .{
        .line_start = 0,
        .line_end = 5000,
        .pixel_start = 0,
        .pixel_end = 100,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_preclip(&huge));
}

test "vin set_uds_scale" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    const s: hal_vin.ra8_vin_uds_scale_t = .{
        .v_mantissa = 1,
        .v_fraction = 0x800,
        .h_mantissa = 2,
        .h_fraction = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_uds_scale(&s));
    const v = c.ra8_vin_reg32(c.k_ra8_vin_off_uds_scale).*;
    try std.testing.expectEqual(@as(u32, 0x800), v & c.k_ra8_vin_uds_scale_vfrac);
    try std.testing.expectEqual(@as(u32, 1) << 12, v & c.k_ra8_vin_uds_scale_vmant);
    try std.testing.expectEqual(@as(u32, 0), v & c.k_ra8_vin_uds_scale_hfrac);
    try std.testing.expectEqual(@as(u32, 2) << 28, v & c.k_ra8_vin_uds_scale_hmant);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_vin.ra8_vin_set_uds_scale(null));

    const bad: hal_vin.ra8_vin_uds_scale_t = .{
        .v_mantissa = 99,
        .v_fraction = 0,
        .h_mantissa = 0,
        .h_fraction = 0,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_uds_scale(&bad));
}

test "vin set_uds_passband" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_uds_passband(0x10, 0x20));
    const v = c.ra8_vin_reg32(c.k_ra8_vin_off_uds_pass_bwidth).*;
    try std.testing.expectEqual(@as(u32, 0x10), v & c.k_ra8_vin_uds_bwidth_v);
    try std.testing.expectEqual(@as(u32, 0x20) << 16, v & c.k_ra8_vin_uds_bwidth_h);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_uds_passband(0xFF, 0x10));
}

test "vin set_uds_clip" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_uds_clip(600, 800));
    const v = c.ra8_vin_reg32(c.k_ra8_vin_off_uds_clip_size).*;
    try std.testing.expectEqual(@as(u32, 600), v & c.k_ra8_vin_uds_clip_v);
    try std.testing.expectEqual(@as(u32, 800) << 16, v & c.k_ra8_vin_uds_clip_h);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_uds_clip(5000, 100));
}

test "vin set_uds_ctrl" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    const ctrl: hal_vin.ra8_vin_uds_ctrl_t = .{
        .b_cb_nearest = true,
        .g_y_nearest = false,
        .r_cr_nearest = true,
        .multitap = true,
        .advanced_bl = false,
        .advanced_amd = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_uds_ctrl(&ctrl));
    const v = c.ra8_vin_reg32(c.k_ra8_vin_off_uds_ctrl).*;
    try std.testing.expect((v & c.k_ra8_vin_uds_ctrl_ne_bcb) != 0);
    try std.testing.expectEqual(@as(u32, 0), v & c.k_ra8_vin_uds_ctrl_ne_gy);
    try std.testing.expect((v & c.k_ra8_vin_uds_ctrl_ne_rcr) != 0);
    try std.testing.expect((v & c.k_ra8_vin_uds_ctrl_bc) != 0);
    try std.testing.expectEqual(@as(u32, 0), v & c.k_ra8_vin_uds_ctrl_bladv);
    try std.testing.expect((v & c.k_ra8_vin_uds_ctrl_amd) != 0);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_vin.ra8_vin_set_uds_ctrl(null));
}

test "vin enable_scaling" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_enable_scaling(true));
    try std.testing.expect((c.ra8_vin_reg32(c.k_ra8_vin_off_mc).* & c.k_ra8_vin_mc_scle) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_enable_scaling(false));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_vin_reg32(c.k_ra8_vin_off_mc).* & c.k_ra8_vin_mc_scle);
}

test "vin lut_program" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    var y: [k_t_plane_len]u8 = undefined;
    var cb: [k_t_plane_len]u8 = undefined;
    var cr: [k_t_plane_len]u8 = undefined;
    for (0..k_t_plane_len) |i| {
        const b: u8 = @intCast(i);
        y[i] = b;
        cb[i] = b ^ k_t_cb_mask;
        cr[i] = b ^ k_t_cr_mask;
    }
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_lut_program(&y, &cb, &cr, true));

    const lutp = c.ra8_vin_reg32(c.k_ra8_vin_off_lutp).*;
    try std.testing.expectEqual(@as(u32, 255) << 20, lutp & c.k_ra8_vin_lutp_ltypr);
    const lutd = c.ra8_vin_reg32(c.k_ra8_vin_off_lutd).*;
    try std.testing.expectEqual(@as(u32, y[255]) << 16, lutd & c.k_ra8_vin_lutd_ltydt);

    try std.testing.expect((c.ra8_vin_reg32(c.k_ra8_vin_off_mc).* & c.k_ra8_vin_mc_lute) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_lut_program(&y, null, null, false));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_vin_reg32(c.k_ra8_vin_off_mc).* & c.k_ra8_vin_mc_lute);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_vin.ra8_vin_lut_program(null, null, null, false));
}

test "vin set_yc_to_rgb" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    const ycbcr: hal_vin.ra8_vin_yc_to_rgb_t = .{
        .y_multiplier = 0x129F,
        .enable_round = true,
        .y_sub = 0x100,
        .cbcr_sub = 0x800,
        .cr_mul_lo = 0x1234,
        .cr_mul_hi = 0x05A6,
        .cb_mul_lo = 0x0789,
        .cb_mul_hi = 0x0ABC,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_yc_to_rgb(&ycbcr));

    const csce1 = c.ra8_vin_reg32(c.k_ra8_vin_off_csce1).*;
    try std.testing.expectEqual(@as(u32, 0x129F), csce1 & c.k_ra8_vin_csce1_ymul2);
    try std.testing.expect((csce1 & c.k_ra8_vin_csce1_round) != 0);

    const csce2 = c.ra8_vin_reg32(c.k_ra8_vin_off_csce2).*;
    try std.testing.expectEqual(@as(u32, 0x800), csce2 & c.k_ra8_vin_csce2_csub2);
    try std.testing.expectEqual(@as(u32, 0x100) << 16, csce2 & c.k_ra8_vin_csce2_ysub2);

    const csce3 = c.ra8_vin_reg32(c.k_ra8_vin_off_csce3).*;
    try std.testing.expectEqual(@as(u32, 0x1234), csce3 & c.k_ra8_vin_csce_mul_lo);
    try std.testing.expectEqual(@as(u32, 0x05A6) << 16, csce3 & c.k_ra8_vin_csce_mul_hi);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_vin.ra8_vin_set_yc_to_rgb(null));
}

test "vin set_rgb_to_yc" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    const y_row: hal_vin.ra8_vin_rgb_to_yc_chan_t = .{
        .r_coeff = 0x4D,
        .g_coeff = 0x96,
        .b_coeff = 0x1D,
        .add_offset = 0x010,
        .enable_hen = true,
        .shift_down = 8,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_rgb_to_yc(0, &y_row));

    try std.testing.expectEqual(@as(u32, 0x4D), c.ra8_vin_reg32(c.k_ra8_vin_off_yccr1).* & c.k_ra8_vin_yc1_rp);
    const yccr2 = c.ra8_vin_reg32(c.k_ra8_vin_off_yccr2).*;
    try std.testing.expectEqual(@as(u32, 0x96), yccr2 & c.k_ra8_vin_yc2_gp);
    try std.testing.expectEqual(@as(u32, 0x1D) << 16, yccr2 & c.k_ra8_vin_yc2_bp);
    const yccr3 = c.ra8_vin_reg32(c.k_ra8_vin_off_yccr3).*;
    try std.testing.expectEqual(@as(u32, 0x010), yccr3 & c.k_ra8_vin_yc3_ap);
    try std.testing.expect((yccr3 & c.k_ra8_vin_yc3_hen) != 0);
    try std.testing.expectEqual(@as(u32, 8) << 24, yccr3 & c.k_ra8_vin_yc3_sft);

    const cb_row: hal_vin.ra8_vin_rgb_to_yc_chan_t = .{
        .r_coeff = 0x12,
        .g_coeff = 0x34,
        .b_coeff = 0x56,
        .add_offset = 0x020,
        .enable_hen = false,
        .shift_down = 4,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_rgb_to_yc(1, &cb_row));
    try std.testing.expectEqual(@as(u32, 0x12), c.ra8_vin_reg32(c.k_ra8_vin_off_cbccr1).* & c.k_ra8_vin_yc1_rp);

    const cr_row: hal_vin.ra8_vin_rgb_to_yc_chan_t = .{
        .r_coeff = 0x78,
        .g_coeff = 0x9A,
        .b_coeff = 0xBC,
        .add_offset = 0x000,
        .enable_hen = true,
        .shift_down = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_rgb_to_yc(2, &cr_row));
    try std.testing.expectEqual(@as(u32, 0x78), c.ra8_vin_reg32(c.k_ra8_vin_off_crccr1).* & c.k_ra8_vin_yc1_rp);
}

test "vin set_rgb_to_yc rejects" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    const y_row: hal_vin.ra8_vin_rgb_to_yc_chan_t = .{
        .r_coeff = 0x4D,
        .g_coeff = 0x96,
        .b_coeff = 0x1D,
        .add_offset = 0x010,
        .enable_hen = true,
        .shift_down = 8,
    };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_vin.ra8_vin_set_rgb_to_yc(0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_rgb_to_yc(7, &y_row));

    const bad_shift: hal_vin.ra8_vin_rgb_to_yc_chan_t = .{
        .r_coeff = 0,
        .g_coeff = 0,
        .b_coeff = 0,
        .add_offset = 0,
        .enable_hen = false,
        .shift_down = 99,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_rgb_to_yc(0, &bad_shift));
}

test "vin set_dithering" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_dithering(c.k_ra8_vin_dc_ordered_2, true));
    const mc = c.ra8_vin_reg32(c.k_ra8_vin_off_mc).*;
    try std.testing.expectEqual(@as(u32, c.k_ra8_vin_dc_ordered_2) << 14, mc & c.k_ra8_vin_mc_dc);
    try std.testing.expect((mc & c.k_ra8_vin_mc_dc2) != 0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_dithering(7, false));
}

test "vin set_yuv444_mode" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_yuv444_mode(c.k_ra8_vin_yuv444_interpolate));
    try std.testing.expect((c.ra8_vin_reg32(c.k_ra8_vin_off_mc).* & c.k_ra8_vin_mc_yuv444) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_yuv444_mode(c.k_ra8_vin_yuv444_data_extend));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_vin_reg32(c.k_ra8_vin_off_mc).* & c.k_ra8_vin_mc_yuv444);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_yuv444_mode(2));
}

test "vin set_interlace_mode" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_interlace_mode(c.k_ra8_vin_im_even_only));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_vin_im_even_only) << 3,
        c.ra8_vin_reg32(c.k_ra8_vin_off_mc).* & c.k_ra8_vin_mc_im,
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_interlace_mode(5));
}

test "vin set_data_mode" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    const m: hal_vin.ra8_vin_data_mode_t = .{
        .conv_mode = c.k_ra8_vin_dtmd_yc_separated,
        .alpha_bit = true,
        .byte_swap = true,
        .extend_rgb = true,
        .yc_through = false,
        .y_mode = c.k_ra8_vin_ymode_y10_cbcr,
        .alpha_byte = 0xC3,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_data_mode(&m));
    const v = c.ra8_vin_reg32(c.k_ra8_vin_off_dmr).*;
    try std.testing.expectEqual(@as(u32, c.k_ra8_vin_dtmd_yc_separated), v & c.k_ra8_vin_dmr_dtmd);
    try std.testing.expect((v & c.k_ra8_vin_dmr_abit) != 0);
    try std.testing.expect((v & c.k_ra8_vin_dmr_bpsm) != 0);
    try std.testing.expect((v & c.k_ra8_vin_dmr_exrgb) != 0);
    try std.testing.expectEqual(@as(u32, 0), v & c.k_ra8_vin_dmr_yc_thr);
    try std.testing.expectEqual(@as(u32, c.k_ra8_vin_ymode_y10_cbcr) << 12, v & c.k_ra8_vin_dmr_ymode);
    try std.testing.expectEqual(@as(u32, 0xC3) << 24, v & c.k_ra8_vin_dmr_a8bit);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_vin.ra8_vin_set_data_mode(null));

    var bad = m;
    bad.conv_mode = k_t_conv_mode_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_data_mode(&bad));
}

test "vin set_csi_input" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    const in: hal_vin.ra8_vin_csi_input_t = .{
        .virtual_channel = 2,
        .data_type = c.k_ra8_vin_csi_dt_rgb888,
        .zero_extend = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_csi_input(&in));
    const v = c.ra8_vin_reg32(c.k_ra8_vin_off_csi_ifmd).*;
    try std.testing.expectEqual(@as(u32, 2), v & c.k_ra8_vin_csi_ifmd_vc_sel);
    try std.testing.expectEqual(@as(u32, c.k_ra8_vin_csi_dt_rgb888) << 8, v & c.k_ra8_vin_csi_ifmd_dt);
    try std.testing.expect((v & c.k_ra8_vin_csi_ifmd_des0) != 0);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_vin.ra8_vin_set_csi_input(null));

    var bad = in;
    bad.virtual_channel = k_t_vchannel_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_csi_input(&bad));
}

test "vin set_field_detect" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    const d: hal_vin.ra8_vin_field_detect_t = .{
        .enable = true,
        .even_field_sel = true,
        .even_field_num = k_ra8_vin_test_field_even_one,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_field_detect(&d));
    const v = c.ra8_vin_reg32(c.k_ra8_vin_off_csifld).*;
    try std.testing.expect((v & c.k_ra8_vin_csifld_fld_en) != 0);
    try std.testing.expect((v & c.k_ra8_vin_csifld_fld_sel) != 0);
    try std.testing.expect((v & c.k_ra8_vin_csifld_fld_num) != 0);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_vin.ra8_vin_set_field_detect(null));

    var bad = d;
    bad.even_field_num = k_t_field_num_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_field_detect(&bad));
}

test "vin set_framebuffers" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_framebuffers(vin_util.k_ra8_vin_test_fb_alt, 0, 0));
    try std.testing.expectEqual(vin_util.k_ra8_vin_test_fb_alt, c.ra8_vin_reg32(c.k_ra8_vin_off_mb1).*);
    try std.testing.expectEqual(vin_util.k_ra8_vin_test_fb2, c.ra8_vin_reg32(c.k_ra8_vin_off_mb2).*);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_framebuffers(0, 0, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_framebuffers(0x68000001, 0, 0));
}

test "vin set_uv_offset" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_uv_offset(vin_util.k_ra8_vin_test_uv_off));
    try std.testing.expectEqual(vin_util.k_ra8_vin_test_uv_off, c.ra8_vin_reg32(c.k_ra8_vin_off_uvaof).*);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_uv_offset(vin_util.k_ra8_vin_test_uv_bad));
}

test "vin status get + clear" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    c.ra8_vin_reg32(c.k_ra8_vin_off_ints).* = c.k_ra8_vin_int_fos | c.k_ra8_vin_int_eof;
    var value: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_get_status(&value));
    try std.testing.expect((value & c.k_ra8_vin_int_fos) != 0);
    try std.testing.expect((value & c.k_ra8_vin_int_eof) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_clear_status(c.k_ra8_vin_int_fos));
    const after = c.ra8_vin_reg32(c.k_ra8_vin_off_ints).*;
    try std.testing.expectEqual(c.k_ra8_vin_int_fos, after);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_vin.ra8_vin_get_status(null));
}

test "vin module status" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    const synthetic: u32 = c.k_ra8_vin_ms_ca | (@as(u32, 2) << 3) | (@as(u32, 1) << 19) | c.k_ra8_vin_ms_av;
    c.ra8_vin_reg32(c.k_ra8_vin_off_ms).* = synthetic;

    var s: hal_vin.ra8_vin_module_status_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_get_module_status(&s));
    try std.testing.expect(s.capture_active);
    try std.testing.expect(s.active_video);
    try std.testing.expectEqual(@as(u8, 2), s.frame_buffer_id);
    try std.testing.expectEqual(@as(u8, 1), s.latest_frame_buffer);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_vin.ra8_vin_get_module_status(null));

    var fbs: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_get_active_buffer(&fbs));
    try std.testing.expectEqual(@as(u8, 2), fbs);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_vin.ra8_vin_get_active_buffer(null));
}

test "vin line count" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    c.ra8_vin_reg32(c.k_ra8_vin_off_lc).* = k_t_line_count_reg;
    var lc: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_get_line_count(&lc));
    try std.testing.expectEqual(@as(u16, 0x123), lc);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_vin.ra8_vin_get_line_count(null));
}

test "vin set_interrupt_enable" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_interrupt_enable(c.k_ra8_vin_int_axi_err));
    try std.testing.expectEqual(c.k_ra8_vin_int_axi_err, c.ra8_vin_reg32(c.k_ra8_vin_off_ie).*);
}

test "vin set_scanline_compare" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_scanline_compare(720));
    try std.testing.expectEqual(@as(u32, 720), c.ra8_vin_reg32(c.k_ra8_vin_off_si).*);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_scanline_compare(5000));
}

test "vin attach + dispatch" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    const ctx_ptr: ?*anyopaque = @ptrFromInt(vin_util.k_ra8_vin_test_ctx);
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_attach_handler(stubVinCb, ctx_ptr));

    c.ra8_vin_reg32(c.k_ra8_vin_off_ints).* = vin_util.k_ra8_vin_test_status;
    hal_vin.ra8_vin_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_vin_cb_count);
    try std.testing.expectEqual(@as(u32, vin_util.k_ra8_vin_test_status), s_vin_cb_last_mask);
    try std.testing.expectEqual(@as(usize, vin_util.k_ra8_vin_test_ctx), @intFromPtr(s_vin_cb_last_ctx));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_attach_handler(null, null));
    c.ra8_vin_reg32(c.k_ra8_vin_off_ints).* = c.k_ra8_vin_int_fos;
    hal_vin.ra8_vin_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_vin_cb_count);
}

test "vin power transition" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_arm(hal_vin.k_ra8_vin_capture_continuous));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_enter_stop());

    const mc = c.ra8_vin_reg32(c.k_ra8_vin_off_mc).*;
    const fc = c.ra8_vin_reg32(c.k_ra8_vin_off_fc).*;
    try std.testing.expectEqual(@as(u32, 0), mc & c.k_ra8_vin_mc_me);
    try std.testing.expectEqual(@as(u32, 0), fc & c.k_ra8_vin_fc_cc);

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_exit_stop());
}

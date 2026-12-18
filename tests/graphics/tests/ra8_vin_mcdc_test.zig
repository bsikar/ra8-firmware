// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_vin_mcdc.c`.

const std = @import("std");
const c = @import("graphics_test_compat");
const hal_vin = @import("ra8_hal_ext").vin(c);
const vin_util = @import("vin_test_util.zig").forC(c);

const k_t_capture_cap: usize = 1024;
const k_t_capture_align: usize = 128;
const k_t_field_bad: u8 = 99;

var s_mcdc_capture_buf: [k_t_capture_cap]u8 align(k_t_capture_align) = @splat(0);

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

test "vin set_uds_clip MC/DC: v>max || h>max" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_uds_clip(0xFFFF, 0));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_uds_clip(0, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_uds_clip(0, 0xFFFF));
}

test "vin set_window MC/DC: w==0 || h==0" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_window(0, 0, 0, 10));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_window(0, 0, 10, 10));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_window(0, 0, 10, 0));
}

test "vin set_framebuffers MC/DC: mb1==0 && mb2==0 && mb3==0" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_framebuffers(0, 0, 0));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_framebuffers(vin_util.k_ra8_vin_test_fb1, 0, 0));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_framebuffers(0, vin_util.k_ra8_vin_test_fb2, 0));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_framebuffers(0, 0, vin_util.k_ra8_vin_test_fb3));
}

test "vin capture_arm MC/DC: mode != {single, cont, cont_field_skip}" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_arm(hal_vin.k_ra8_vin_capture_single));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_disarm());

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_arm(hal_vin.k_ra8_vin_capture_continuous));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_disarm());

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal_vin.ra8_vin_capture_arm(hal_vin.k_ra8_vin_capture_continuous_field_skip),
    );
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_disarm());

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_capture_arm(0xFE));
}

test "vin capture_arm MC/DC: mode == cont || mode == cont_field_skip" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    const fc_reg = c.ra8_vin_reg32(c.k_ra8_vin_off_fc);

    fc_reg.* = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_arm(hal_vin.k_ra8_vin_capture_single));
    try std.testing.expectEqual(@as(u32, 0), fc_reg.* & c.k_ra8_vin_fc_cc);
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_disarm());

    fc_reg.* = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_arm(hal_vin.k_ra8_vin_capture_continuous));
    try std.testing.expect((fc_reg.* & c.k_ra8_vin_fc_cc) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_disarm());

    fc_reg.* = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal_vin.ra8_vin_capture_arm(hal_vin.k_ra8_vin_capture_continuous_field_skip),
    );
    try std.testing.expect((fc_reg.* & c.k_ra8_vin_fc_cc) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_disarm());
}

test "vin set_preclip MC/DC: line_end<start || pixel_end<start" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    const v1: hal_vin.ra8_vin_preclip_t = .{ .line_start = 0, .line_end = 10, .pixel_start = 0, .pixel_end = 10 };
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_preclip(&v1));

    const v2: hal_vin.ra8_vin_preclip_t = .{ .line_start = 10, .line_end = 0, .pixel_start = 0, .pixel_end = 10 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_preclip(&v2));

    const v3: hal_vin.ra8_vin_preclip_t = .{ .line_start = 0, .line_end = 10, .pixel_start = 10, .pixel_end = 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_preclip(&v3));
}

test "vin set_uds_scale MC/DC: 4-cond OR field range" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    const v1: hal_vin.ra8_vin_uds_scale_t = .{ .v_mantissa = 1, .h_mantissa = 1, .v_fraction = 0, .h_fraction = 0 };
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_uds_scale(&v1));

    const v2: hal_vin.ra8_vin_uds_scale_t = .{ .v_mantissa = 0x10, .h_mantissa = 1, .v_fraction = 0, .h_fraction = 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_uds_scale(&v2));

    const v3: hal_vin.ra8_vin_uds_scale_t = .{ .v_mantissa = 1, .h_mantissa = 0x10, .v_fraction = 0, .h_fraction = 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_uds_scale(&v3));

    const v4: hal_vin.ra8_vin_uds_scale_t = .{ .v_mantissa = 1, .h_mantissa = 1, .v_fraction = 0x1000, .h_fraction = 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_uds_scale(&v4));

    const v5: hal_vin.ra8_vin_uds_scale_t = .{ .v_mantissa = 1, .h_mantissa = 1, .v_fraction = 0, .h_fraction = 0x1000 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_uds_scale(&v5));
}

test "vin set_framebuffers MC/DC: 3-cond OR misalignment" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_framebuffers(0x100, 0, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_framebuffers(0x101, 0, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_framebuffers(0x100, 0x101, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_framebuffers(0x100, 0x200, 0x101));
}

test "vin capture_start MC/DC: 4-cond OR geometry" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_start(&s_mcdc_capture_buf, 640, 480, hal_vin.k_ra8_vin_input_ycbcr422_8));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_capture_start(&s_mcdc_capture_buf, 0, 480, hal_vin.k_ra8_vin_input_ycbcr422_8));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_capture_start(&s_mcdc_capture_buf, 640, 0, hal_vin.k_ra8_vin_input_ycbcr422_8));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_capture_start(&s_mcdc_capture_buf, 4097, 480, hal_vin.k_ra8_vin_input_ycbcr422_8));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_capture_start(&s_mcdc_capture_buf, 640, 4097, hal_vin.k_ra8_vin_input_ycbcr422_8));
}

test "vin set_uds_passband MC/DC: v||h > max_bw" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_uds_passband(0, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_uds_passband(0xFF, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_uds_passband(0, 0xFF));
}

test "vin set_data_mode MC/DC: conv||y > max" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    var m: hal_vin.ra8_vin_data_mode_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_data_mode(&m));

    m.conv_mode = k_t_field_bad;
    m.y_mode = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_data_mode(&m));

    m.conv_mode = 0;
    m.y_mode = k_t_field_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_data_mode(&m));
}

test "vin set_csi_input MC/DC: vc||dt > max" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    var in: hal_vin.ra8_vin_csi_input_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_csi_input(&in));

    in.virtual_channel = k_t_field_bad;
    in.data_type = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_csi_input(&in));

    in.virtual_channel = 0;
    in.data_type = k_t_field_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_csi_input(&in));
}

test "vin set_window MC/DC: pixel_end||line_end > mask" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_set_window(0, 0, 8, 8));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_window(1, 0, 4096, 8));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_window(0, 1, 8, 4096));
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_vin_mcdc`.

const std = @import("std");
const fw_core = @import("fw_core");
const hal = @import("ra8_hal");
const vin_regs = @import("ra8_regs").vin;
const mocks = @import("ra8_test_mocks");
const vin_util = @import("vin_test_util.zig");
const fw_err = fw_core.err;

const t_capture_cap: usize = 1024;
const t_capture_align: usize = 128;
const t_field_bad: u8 = 99;

var mcdc_capture_buf: [t_capture_cap]u8 align(t_capture_align) = @splat(0);

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.mstp.init();
}

test "vin set_uds_clip MC/DC: v>max || h>max" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.vin.init(&cfg));

    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setUdsClip(0xFFFF, 0));
    try std.testing.expectEqual(fw_err.ok, hal.vin.setUdsClip(0, 0));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setUdsClip(0, 0xFFFF));
}

test "vin set_window MC/DC: w==0 || h==0" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.vin.init(&cfg));

    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setWindow(0, 0, 0, 10));
    try std.testing.expectEqual(fw_err.ok, hal.vin.setWindow(0, 0, 10, 10));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setWindow(0, 0, 10, 0));
}

test "vin set_framebuffers MC/DC: mb1==0 && mb2==0 && mb3==0" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.vin.init(&cfg));

    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setFramebuffers(0, 0, 0));
    try std.testing.expectEqual(fw_err.ok, hal.vin.setFramebuffers(vin_util.ra8_vin_test_fb1, 0, 0));
    try std.testing.expectEqual(fw_err.ok, hal.vin.setFramebuffers(0, vin_util.ra8_vin_test_fb2, 0));
    try std.testing.expectEqual(fw_err.ok, hal.vin.setFramebuffers(0, 0, vin_util.ra8_vin_test_fb3));
}

test "vin capture_arm MC/DC: mode != {single, cont, cont_field_skip}" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.vin.init(&cfg));

    try std.testing.expectEqual(fw_err.ok, hal.vin.captureArm(vin_util.ra8_vin_capture_single));
    try std.testing.expectEqual(fw_err.ok, hal.vin.captureDisarm());

    try std.testing.expectEqual(fw_err.ok, hal.vin.captureArm(vin_util.ra8_vin_capture_continuous));
    try std.testing.expectEqual(fw_err.ok, hal.vin.captureDisarm());

    try std.testing.expectEqual(
        fw_err.ok,
        hal.vin.captureArm(vin_util.ra8_vin_capture_continuous_field_skip),
    );
    try std.testing.expectEqual(fw_err.ok, hal.vin.captureDisarm());

    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.captureArm(0xFE));
}

test "vin capture_arm MC/DC: mode == cont || mode == cont_field_skip" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.vin.init(&cfg));
    const fc_reg = vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_fc);

    fc_reg.* = 0;
    try std.testing.expectEqual(fw_err.ok, hal.vin.captureArm(vin_util.ra8_vin_capture_single));
    try std.testing.expectEqual(@as(u32, 0), fc_reg.* & vin_regs.ra8_vin_fc_cc);
    try std.testing.expectEqual(fw_err.ok, hal.vin.captureDisarm());

    fc_reg.* = 0;
    try std.testing.expectEqual(fw_err.ok, hal.vin.captureArm(vin_util.ra8_vin_capture_continuous));
    try std.testing.expect((fc_reg.* & vin_regs.ra8_vin_fc_cc) != 0);
    try std.testing.expectEqual(fw_err.ok, hal.vin.captureDisarm());

    fc_reg.* = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        hal.vin.captureArm(vin_util.ra8_vin_capture_continuous_field_skip),
    );
    try std.testing.expect((fc_reg.* & vin_regs.ra8_vin_fc_cc) != 0);
    try std.testing.expectEqual(fw_err.ok, hal.vin.captureDisarm());
}

test "vin set_preclip MC/DC: line_end<start || pixel_end<start" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.vin.init(&cfg));

    const v1: vin_util.Ra8VinPreclip = .{ .line_start = 0, .line_end = 10, .pixel_start = 0, .pixel_end = 10 };
    try std.testing.expectEqual(fw_err.ok, hal.vin.setPreclip(&v1));

    const v2: vin_util.Ra8VinPreclip = .{ .line_start = 10, .line_end = 0, .pixel_start = 0, .pixel_end = 10 };
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setPreclip(&v2));

    const v3: vin_util.Ra8VinPreclip = .{ .line_start = 0, .line_end = 10, .pixel_start = 10, .pixel_end = 0 };
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setPreclip(&v3));
}

test "vin set_uds_scale MC/DC: 4-cond OR field range" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.vin.init(&cfg));

    const v1: vin_util.Ra8VinUdsScale = .{ .v_mantissa = 1, .h_mantissa = 1, .v_fraction = 0, .h_fraction = 0 };
    try std.testing.expectEqual(fw_err.ok, hal.vin.setUdsScale(&v1));

    const v2: vin_util.Ra8VinUdsScale = .{ .v_mantissa = 0x10, .h_mantissa = 1, .v_fraction = 0, .h_fraction = 0 };
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setUdsScale(&v2));

    const v3: vin_util.Ra8VinUdsScale = .{ .v_mantissa = 1, .h_mantissa = 0x10, .v_fraction = 0, .h_fraction = 0 };
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setUdsScale(&v3));

    const v4: vin_util.Ra8VinUdsScale = .{ .v_mantissa = 1, .h_mantissa = 1, .v_fraction = 0x1000, .h_fraction = 0 };
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setUdsScale(&v4));

    const v5: vin_util.Ra8VinUdsScale = .{ .v_mantissa = 1, .h_mantissa = 1, .v_fraction = 0, .h_fraction = 0x1000 };
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setUdsScale(&v5));
}

test "vin set_framebuffers MC/DC: 3-cond OR misalignment" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.vin.init(&cfg));

    try std.testing.expectEqual(fw_err.ok, hal.vin.setFramebuffers(0x100, 0, 0));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setFramebuffers(0x101, 0, 0));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setFramebuffers(0x100, 0x101, 0));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setFramebuffers(0x100, 0x200, 0x101));
}

test "vin capture_start MC/DC: 4-cond OR geometry" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.vin.init(&cfg));

    try std.testing.expectEqual(fw_err.ok, hal.vin.captureStart(&mcdc_capture_buf, 640, 480, vin_util.ra8_vin_input_ycbcr422_8));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.captureStart(&mcdc_capture_buf, 0, 480, vin_util.ra8_vin_input_ycbcr422_8));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.captureStart(&mcdc_capture_buf, 640, 0, vin_util.ra8_vin_input_ycbcr422_8));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.captureStart(&mcdc_capture_buf, 4097, 480, vin_util.ra8_vin_input_ycbcr422_8));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.captureStart(&mcdc_capture_buf, 640, 4097, vin_util.ra8_vin_input_ycbcr422_8));
}

test "vin set_uds_passband MC/DC: v||h > max_bw" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.vin.init(&cfg));

    try std.testing.expectEqual(fw_err.ok, hal.vin.setUdsPassband(0, 0));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setUdsPassband(0xFF, 0));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setUdsPassband(0, 0xFF));
}

test "vin set_data_mode MC/DC: conv||y > max" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.vin.init(&cfg));

    var m: vin_util.Ra8VinDataMode = .{};
    try std.testing.expectEqual(fw_err.ok, hal.vin.setDataMode(&m));

    m.conv_mode = t_field_bad;
    m.y_mode = 0;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setDataMode(&m));

    m.conv_mode = 0;
    m.y_mode = t_field_bad;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setDataMode(&m));
}

test "vin set_csi_input MC/DC: vc||dt > max" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.vin.init(&cfg));

    var in: vin_util.Ra8VinCsiInput = .{};
    try std.testing.expectEqual(fw_err.ok, hal.vin.setCsiInput(&in));

    in.virtual_channel = t_field_bad;
    in.data_type = 0;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setCsiInput(&in));

    in.virtual_channel = 0;
    in.data_type = t_field_bad;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setCsiInput(&in));
}

test "vin set_window MC/DC: pixel_end||line_end > mask" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.vin.init(&cfg));

    try std.testing.expectEqual(fw_err.ok, hal.vin.setWindow(0, 0, 8, 8));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setWindow(1, 0, 4096, 8));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.vin.setWindow(0, 1, 8, 4096));
}

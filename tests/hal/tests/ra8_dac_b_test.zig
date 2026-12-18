//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_dac_b.c (12-bit DAC_B driver).

const std = @import("std");
const c = @import("hal_part1_compat");

const k_dac_probe_ch0: u16 = 0xAAAA;
const k_dac_probe_ch1: u16 = 0xBBBB;
const k_dac_dacr0_all_ones: u32 = 0xFFFFFFFF;

const k_ra8_dac_b_test_ch_0: u8 = 0;
const k_ra8_dac_b_test_ch_1: u8 = 1;
const k_ra8_dac_b_test_ch_bad: u8 = 2;
const k_ra8_dac_b_test_ch_way: u8 = 200;

const k_ra8_dac_b_test_mid: u16 = 0x0800;
const k_ra8_dac_b_test_over: u16 = 0xFFFF;
const k_ra8_dac_b_test_max: u16 = 0x0FFF;

var s_dac_cb_count: u32 = 0;
var s_dac_cb_last_ch: u8 = 0;

fn stubDacCb(ctx: ?*anyopaque, ch: u8) callconv(.c) void {
    _ = ctx;
    s_dac_cb_count += 1;
    s_dac_cb_last_ch = ch;
}

fn prepW42() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    s_dac_cb_count = 0;
    s_dac_cb_last_ch = 0;
}

test "dac_b init clears both instances" {
    c.ra8_fake_mmap_reset();

    const reg0 = c.ra8_dac_b(k_ra8_dac_b_test_ch_0);
    const reg1 = c.ra8_dac_b(k_ra8_dac_b_test_ch_1);
    reg0.?.*.DACR0 = k_dac_dacr0_all_ones;
    reg0.?.*.DADR = k_dac_probe_ch0;
    reg1.?.*.DACR0 = k_dac_dacr0_all_ones;
    reg1.?.*.DADR = k_dac_probe_ch1;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_init());
    try std.testing.expectEqual(@as(u32, 0), reg0.?.*.DACR0);
    try std.testing.expectEqual(@as(u16, 0), reg0.?.*.DADR);
    try std.testing.expectEqual(@as(u32, 0), reg1.?.*.DACR0);
    try std.testing.expectEqual(@as(u16, 0), reg1.?.*.DADR);
}

test "dac_b write channel 0" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_set_output_enable(0, true));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_write(k_ra8_dac_b_test_ch_0, k_ra8_dac_b_test_mid));

    const reg = c.ra8_dac_b(k_ra8_dac_b_test_ch_0);
    try std.testing.expectEqual(k_ra8_dac_b_test_mid, reg.?.*.DADR);
    try std.testing.expect((reg.?.*.DACR0 & c.k_ra8_dacr0_mask_dacen) != 0);
    try std.testing.expect((reg.?.*.DACR0 & c.k_ra8_dacr0_mask_dae) == 0);
}

test "dac_b write channel 1" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_set_output_enable(1, true));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_write(k_ra8_dac_b_test_ch_1, k_ra8_dac_b_test_mid));

    const reg = c.ra8_dac_b(k_ra8_dac_b_test_ch_1);
    try std.testing.expectEqual(k_ra8_dac_b_test_mid, reg.?.*.DADR);
    try std.testing.expect((reg.?.*.DACR0 & c.k_ra8_dacr0_mask_dacen) != 0);
}

test "dac_b write clamps over-range" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_write(k_ra8_dac_b_test_ch_0, k_ra8_dac_b_test_over));

    const reg = c.ra8_dac_b(k_ra8_dac_b_test_ch_0);
    try std.testing.expectEqual(k_ra8_dac_b_test_max, reg.?.*.DADR);
}

test "dac_b write bad channel" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_dac_b_write(k_ra8_dac_b_test_ch_bad, k_ra8_dac_b_test_mid));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_dac_b_write(k_ra8_dac_b_test_ch_way, k_ra8_dac_b_test_mid));
}

test "dac_b init configured: both channels, vref low (OFSSEL=1)" {
    prepW42();

    const cfg: c.ra8_dac_b_cfg_t = .{
        .vref = c.k_ra8_dac_b_vref_low,
        .data_format = c.k_ra8_dac_b_format_left,
        .internal_output_enabled = true,
        .enable_channel0 = true,
        .enable_channel1 = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_init_configured(&cfg));

    const reg0 = c.ra8_dac_b(k_ra8_dac_b_test_ch_0);
    const reg1 = c.ra8_dac_b(k_ra8_dac_b_test_ch_1);

    try std.testing.expectEqual(c.k_ra8_dacr2_mask_ofssel, reg0.?.*.DACR2 & c.k_ra8_dacr2_mask_ofssel);
    try std.testing.expectEqual(c.k_ra8_dacr2_mask_ofssel, reg1.?.*.DACR2 & c.k_ra8_dacr2_mask_ofssel);
    try std.testing.expectEqual(c.k_ra8_dacr1_mask_dpsel, reg0.?.*.DACR1 & c.k_ra8_dacr1_mask_dpsel);
    try std.testing.expectEqual(c.k_ra8_dacr1_mask_dpsel, reg1.?.*.DACR1 & c.k_ra8_dacr1_mask_dpsel);
    try std.testing.expect((reg0.?.*.DACR0 & c.k_ra8_dacr0_mask_daoutdis) == 0);
    try std.testing.expect((reg1.?.*.DACR0 & c.k_ra8_dacr0_mask_daoutdis) == 0);
    try std.testing.expect((reg0.?.*.DACR0 & c.k_ra8_dacr0_mask_dacen) != 0);
    try std.testing.expect((reg1.?.*.DACR0 & c.k_ra8_dacr0_mask_dacen) != 0);
}

test "dac_b init both channels disabled, external output" {
    prepW42();

    const cfg: c.ra8_dac_b_cfg_t = .{
        .vref = c.k_ra8_dac_b_vref_normal,
        .data_format = c.k_ra8_dac_b_format_right,
        .internal_output_enabled = false,
        .enable_channel0 = false,
        .enable_channel1 = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_init_configured(&cfg));

    const reg0 = c.ra8_dac_b(k_ra8_dac_b_test_ch_0);
    const reg1 = c.ra8_dac_b(k_ra8_dac_b_test_ch_1);
    try std.testing.expect((reg0.?.*.DACR0 & c.k_ra8_dacr0_mask_daoutdis) != 0);
    try std.testing.expect((reg1.?.*.DACR0 & c.k_ra8_dacr0_mask_daoutdis) != 0);
    try std.testing.expect((reg0.?.*.DACR0 & c.k_ra8_dacr0_mask_dacen) == 0);
    try std.testing.expect((reg1.?.*.DACR0 & c.k_ra8_dacr0_mask_dacen) == 0);
}

test "dac_b init null" {
    prepW42();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dac_b_init_configured(null));
}

test "dac_b deinit" {
    prepW42();

    const cfg: c.ra8_dac_b_cfg_t = .{
        .vref = c.k_ra8_dac_b_vref_normal,
        .data_format = c.k_ra8_dac_b_format_right,
        .internal_output_enabled = true,
        .enable_channel0 = true,
        .enable_channel1 = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_init_configured(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_deinit());

    const reg0 = c.ra8_dac_b(k_ra8_dac_b_test_ch_0);
    const reg1 = c.ra8_dac_b(k_ra8_dac_b_test_ch_1);
    try std.testing.expectEqual(c.k_ra8_dacr0_mask_daoutdis, reg0.?.*.DACR0);
    try std.testing.expectEqual(c.k_ra8_dacr0_mask_daoutdis, reg1.?.*.DACR0);
}

test "dac_b set_vref" {
    prepW42();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_set_vref(c.k_ra8_dac_b_vref_low));
    try std.testing.expect((c.ra8_dac_b(k_ra8_dac_b_test_ch_0).?.*.DACR2 & c.k_ra8_dacr2_mask_ofssel) != 0);
    try std.testing.expect((c.ra8_dac_b(k_ra8_dac_b_test_ch_1).?.*.DACR2 & c.k_ra8_dacr2_mask_ofssel) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_set_vref(c.k_ra8_dac_b_vref_normal));
    try std.testing.expect((c.ra8_dac_b(k_ra8_dac_b_test_ch_0).?.*.DACR2 & c.k_ra8_dacr2_mask_ofssel) == 0);
    try std.testing.expect((c.ra8_dac_b(k_ra8_dac_b_test_ch_1).?.*.DACR2 & c.k_ra8_dacr2_mask_ofssel) == 0);
}

test "dac_b output_enable toggle" {
    prepW42();

    const reg0 = c.ra8_dac_b(k_ra8_dac_b_test_ch_0);
    const reg1 = c.ra8_dac_b(k_ra8_dac_b_test_ch_1);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_set_output_enable(0, true));
    try std.testing.expect((reg0.?.*.DACR0 & c.k_ra8_dacr0_mask_dacen) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_set_output_enable(0, false));
    try std.testing.expect((reg0.?.*.DACR0 & c.k_ra8_dacr0_mask_dacen) == 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_set_output_enable(1, true));
    try std.testing.expect((reg1.?.*.DACR0 & c.k_ra8_dacr0_mask_dacen) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_set_output_enable(1, false));
    try std.testing.expect((reg1.?.*.DACR0 & c.k_ra8_dacr0_mask_dacen) == 0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_dac_b_set_output_enable(9, true));
}

test "dac_b status read + clear" {
    prepW42();

    const reg0 = c.ra8_dac_b(k_ra8_dac_b_test_ch_0);
    reg0.?.*.DACR0 = c.k_ra8_dacr0_mask_dacen;

    var mask: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_get_status(&mask));
    try std.testing.expectEqual(@as(u8, 0x01), mask);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_clear_status());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_get_status(&mask));
    try std.testing.expectEqual(@as(u8, 0), mask);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dac_b_get_status(null));
}

test "dac_b attach + dispatch" {
    prepW42();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_attach_handler(stubDacCb, @ptrFromInt(0xFEED)));
    c.ra8_dac_b_dispatch_update(k_ra8_dac_b_test_ch_1);
    try std.testing.expectEqual(@as(u32, 1), s_dac_cb_count);
    try std.testing.expectEqual(k_ra8_dac_b_test_ch_1, s_dac_cb_last_ch);

    c.ra8_dac_b_dispatch_update(k_ra8_dac_b_test_ch_bad);
    try std.testing.expectEqual(@as(u32, 1), s_dac_cb_count);
}

test "dac_b power transition" {
    prepW42();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_enter_stop());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_exit_stop());
}

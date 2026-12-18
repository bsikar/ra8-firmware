// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_acmphs.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const soc = @import("soc_ra8");

const k_acmphs_probe_cmpctl: u8 = 0xFF;
const k_ra8_acmphs_test_ch_first: u8 = 0;
const k_ra8_acmphs_test_ch_mid: u8 = 3;
const k_ra8_acmphs_test_ch_last: u8 = 5;
const k_ra8_acmphs_test_ch_bad: u8 = 6;
const k_ra8_acmphs_test_ch_way: u8 = 200;

var s_acmphs_cb_count: u32 = 0;
var s_acmphs_cb_last_ch: u8 = 0;

fn stubAcmphsCb(ctx: ?*anyopaque, ch: u8) callconv(.c) void {
    _ = ctx;
    s_acmphs_cb_count += 1;
    s_acmphs_cb_last_ch = ch;
}

fn prepW42() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    s_acmphs_cb_count = 0;
    s_acmphs_cb_last_ch = 0;
}

fn makeCfg() c.ra8_acmphs_cfg_t {
    return .{
        .ivpsel = 0x01,
        .ivrefsel = 0x02,
        .edge = c.k_ra8_acmphs_edge_rise,
        .filter_en = true,
        .invert_out = false,
    };
}

test "acmphs init happy" {
    c.ra8_fake_mmap_reset();
    const reg: *volatile soc.acmphs.r_acmphs_regs_t = @ptrCast(soc.acmphs.ra8_acmphs(k_ra8_acmphs_test_ch_first).?);
    reg.CMPCTL = k_acmphs_probe_cmpctl;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_init());
    try std.testing.expectEqual(@as(u8, 0), reg.CMPCTL);
}

test "acmphs enable first channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_channel_enable(k_ra8_acmphs_test_ch_first));
    const reg: *volatile soc.acmphs.r_acmphs_regs_t = @ptrCast(soc.acmphs.ra8_acmphs(k_ra8_acmphs_test_ch_first).?);
    try std.testing.expectEqual(
        @as(u8, soc.acmphs.k_ra8_acmphs_mask_hcen),
        reg.CMPCTL & @as(u8, @intCast(soc.acmphs.k_ra8_acmphs_mask_hcen)),
    );
}

test "acmphs enable mid channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_channel_enable(k_ra8_acmphs_test_ch_mid));
}

test "acmphs enable last channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_channel_enable(k_ra8_acmphs_test_ch_last));
}

test "acmphs enable bad channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_acmphs_channel_enable(k_ra8_acmphs_test_ch_bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_acmphs_channel_enable(k_ra8_acmphs_test_ch_way));
}

test "acmphs read output high" {
    c.ra8_fake_mmap_reset();
    const reg: *volatile soc.acmphs.r_acmphs_regs_t = @ptrCast(soc.acmphs.ra8_acmphs(k_ra8_acmphs_test_ch_first).?);
    reg.CMPMON = @intCast(soc.acmphs.k_ra8_acmphs_mask_hcmon);

    var level: c.ra8_level_t = c.k_ra8_level_low;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_read_output(k_ra8_acmphs_test_ch_first, &level));
    try std.testing.expectEqual(c.k_ra8_level_high, level);
}

test "acmphs read output low" {
    c.ra8_fake_mmap_reset();
    var level: c.ra8_level_t = c.k_ra8_level_high;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_read_output(k_ra8_acmphs_test_ch_first, &level));
    try std.testing.expectEqual(c.k_ra8_level_low, level);
}

test "acmphs read output null" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_acmphs_read_output(k_ra8_acmphs_test_ch_first, null));
}

test "acmphs read output bad channel" {
    c.ra8_fake_mmap_reset();
    var level: c.ra8_level_t = c.k_ra8_level_low;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_acmphs_read_output(k_ra8_acmphs_test_ch_bad, &level));
}

test "acmphs channel_init configured" {
    prepW42();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_channel_init(k_ra8_acmphs_test_ch_first, &cfg));

    const reg: *volatile soc.acmphs.r_acmphs_regs_t = @ptrCast(soc.acmphs.ra8_acmphs(k_ra8_acmphs_test_ch_first).?);
    try std.testing.expect((reg.CMPCTL & @as(u8, @intCast(soc.acmphs.k_ra8_acmphs_mask_hcen))) != 0);
    try std.testing.expectEqual(@as(u8, 0x01), reg.CMPSEL0);
    try std.testing.expectEqual(@as(u8, 0x02), reg.CMPSEL1);
    try std.testing.expect((reg.CMPCTL & @as(u8, @intCast(soc.acmphs.k_ra8_acmphs_mask_cdfs))) != 0);
}

test "acmphs channel_init null cfg" {
    prepW42();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_acmphs_channel_init(k_ra8_acmphs_test_ch_first, null));
}

test "acmphs channel_init bad channel" {
    prepW42();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_acmphs_channel_init(k_ra8_acmphs_test_ch_bad, &cfg));
}

test "acmphs channel_init no filter + invert" {
    prepW42();
    var cfg = makeCfg();
    cfg.filter_en = false;
    cfg.invert_out = true;
    cfg.edge = c.k_ra8_acmphs_edge_fall;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_channel_init(k_ra8_acmphs_test_ch_first, &cfg));

    const reg: *volatile soc.acmphs.r_acmphs_regs_t = @ptrCast(soc.acmphs.ra8_acmphs(k_ra8_acmphs_test_ch_first).?);
    try std.testing.expect((reg.CMPCTL & @as(u8, @intCast(soc.acmphs.k_ra8_acmphs_mask_cdfs))) == 0);
    try std.testing.expect((reg.CMPCTL & @as(u8, @intCast(soc.acmphs.k_ra8_acmphs_mask_cinv))) != 0);
}

test "acmphs channel_init last channel (no MSTP)" {
    prepW42();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_channel_init(k_ra8_acmphs_test_ch_last, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_channel_deinit(k_ra8_acmphs_test_ch_last));
}

test "acmphs channel_deinit" {
    prepW42();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_channel_init(k_ra8_acmphs_test_ch_first, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_channel_deinit(k_ra8_acmphs_test_ch_first));
    const reg: *volatile soc.acmphs.r_acmphs_regs_t = @ptrCast(soc.acmphs.ra8_acmphs(k_ra8_acmphs_test_ch_first).?);
    try std.testing.expectEqual(@as(u8, 0), reg.CMPCTL);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_acmphs_channel_deinit(k_ra8_acmphs_test_ch_bad));
}

test "acmphs clear_status bad channel" {
    prepW42();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_acmphs_clear_status(k_ra8_acmphs_test_ch_bad));
}

test "acmphs set_inputs" {
    prepW42();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_set_inputs(k_ra8_acmphs_test_ch_mid, 0xAA, 0x55));

    const reg: *volatile soc.acmphs.r_acmphs_regs_t = @ptrCast(soc.acmphs.ra8_acmphs(k_ra8_acmphs_test_ch_mid).?);
    try std.testing.expectEqual(@as(u8, 0xAA), reg.CMPSEL0);
    try std.testing.expectEqual(@as(u8, 0x55), reg.CMPSEL1);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_acmphs_set_inputs(k_ra8_acmphs_test_ch_bad, 0, 0));
}

test "acmphs status read + clear" {
    prepW42();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_channel_init(k_ra8_acmphs_test_ch_first, &cfg));

    var mask: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_get_status(k_ra8_acmphs_test_ch_first, &mask));
    try std.testing.expect((mask & @as(u8, @intCast(soc.acmphs.k_ra8_acmphs_mask_hcen))) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_clear_status(k_ra8_acmphs_test_ch_first));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_get_status(k_ra8_acmphs_test_ch_first, &mask));
    try std.testing.expectEqual(@as(u8, 0), mask);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_acmphs_get_status(k_ra8_acmphs_test_ch_first, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_acmphs_get_status(k_ra8_acmphs_test_ch_bad, &mask));
}

test "acmphs attach + dispatch" {
    prepW42();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_acmphs_attach_handler(stubAcmphsCb, @ptrFromInt(0xAABB)),
    );

    c.ra8_acmphs_dispatch(k_ra8_acmphs_test_ch_mid);
    try std.testing.expectEqual(@as(u32, 1), s_acmphs_cb_count);
    try std.testing.expectEqual(k_ra8_acmphs_test_ch_mid, s_acmphs_cb_last_ch);

    c.ra8_acmphs_dispatch(k_ra8_acmphs_test_ch_bad);
    try std.testing.expectEqual(@as(u32, 1), s_acmphs_cb_count);
}

test "acmphs power transition" {
    prepW42();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_channel_init(k_ra8_acmphs_test_ch_first, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_enter_stop(k_ra8_acmphs_test_ch_first));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_exit_stop(k_ra8_acmphs_test_ch_first));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_enter_stop(k_ra8_acmphs_test_ch_last));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_exit_stop(k_ra8_acmphs_test_ch_last));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_acmphs_enter_stop(k_ra8_acmphs_test_ch_bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_acmphs_exit_stop(k_ra8_acmphs_test_ch_bad));
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_lvd_ctrl.c`.

const std = @import("std");
const c = @import("misc_part2_periph_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_ra8_lvd_test_bogus_ch: u8 = 99;
const k_ra8_lvd_test_ctx_val: usize = 0xC0FFEE;
const k_ra8_lvd_test_ctx_chan: usize = 0xBADBEEF;
const k_ra8_lvd_test_loco_8khz: u32 = 8000;
const k_ra8_lvd_test_pvdsar_bad: u32 = 0x4;

var s_cb_count: u32 = 0;
var s_chan_cb_count: u32 = 0;
var s_cb_last_ch: c.ra8_lvd_channel_t = c.k_ra8_lvd_ch1;
var s_cb_last_ctx: ?*anyopaque = null;

fn internalPrep() void {
    c.ra8_fake_mmap_reset();
    s_cb_count = 0;
    s_chan_cb_count = 0;
    s_cb_last_ch = c.k_ra8_lvd_ch1;
    s_cb_last_ctx = null;
    _ = c.ra8_lvd_attach_handler(null, null);
    _ = c.ra8_lvd_attach_channel_handler(c.k_ra8_lvd_ch1, null, null);
    _ = c.ra8_lvd_attach_channel_handler(c.k_ra8_lvd_ch2, null, null);
}

fn internalMakeCfg() c.ra8_lvd_cfg_t {
    return .{
        .threshold = c.k_ra8_lvd_pvdlvl_2_85v,
        .edge = c.k_ra8_lvd_edge_fall,
        .irq_type = c.k_ra8_lvd_irq_maskable,
        .response = c.k_ra8_lvd_response_interrupt,
        .negate = c.k_ra8_lvd_negate_after_voltage,
        .hysteresis = c.k_ra8_lvd_hysteresis_lvd,
        .filter_div = c.k_ra8_lvd_loco_div_2,
        .filter_en = true,
        .irq_enable = true,
        .clear_status = true,
    };
}

fn internalStubCb(ctx: ?*anyopaque, ch: c.ra8_lvd_channel_t) callconv(.c) void {
    s_cb_count += 1;
    s_cb_last_ch = ch;
    s_cb_last_ctx = ctx;
}

fn internalStubChanCb(ctx: ?*anyopaque, ch: c.ra8_lvd_channel_t) callconv(.c) void {
    s_chan_cb_count += 1;
    s_cb_last_ch = ch;
    s_cb_last_ctx = ctx;
}

test "lvd set_filter exercises every FSAMP value" {
    internalPrep();

    var cfg = internalMakeCfg();
    cfg.filter_en = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));

    const divs = [_]c.ra8_lvd_loco_div_t{
        c.k_ra8_lvd_loco_div_2,
        c.k_ra8_lvd_loco_div_4,
        c.k_ra8_lvd_loco_div_8,
        c.k_ra8_lvd_loco_div_16,
    };
    for (divs) |div| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_set_filter(c.k_ra8_lvd_ch1, div, true));
        const cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
        const got_div: u8 = (cr0 & soc.lvd.k_ra8_lvd_cr0_mask_fsamp) >> @intCast(soc.lvd.k_ra8_lvd_cr0_shift_fsamp);
        try std.testing.expectEqual(div, got_div);
        try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_dfdis) == 0);
    }

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_set_filter(c.k_ra8_lvd_ch1, c.k_ra8_lvd_loco_div_2, false));
    const cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_dfdis) != 0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_set_filter(c.k_ra8_lvd_ch1, 0x4, true));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_lvd_set_filter(k_ra8_lvd_test_bogus_ch, c.k_ra8_lvd_loco_div_2, true),
    );
}

test "lvd set_hysteresis_mode LVD then HVD" {
    internalPrep();

    var cfg = internalMakeCfg();
    cfg.response = c.k_ra8_lvd_response_reset;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_set_hysteresis_mode(c.k_ra8_lvd_ch1, c.k_ra8_lvd_hysteresis_hvd));
    try std.testing.expectEqual(
        @as(u8, soc.lvd.k_ra8_lvd_fcr_mask_rhsel),
        soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_fcr_off).* & soc.lvd.k_ra8_lvd_fcr_mask_rhsel,
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_set_hysteresis_mode(c.k_ra8_lvd_ch1, c.k_ra8_lvd_hysteresis_lvd));
    try std.testing.expectEqual(
        @as(u8, 0),
        soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_fcr_off).* & soc.lvd.k_ra8_lvd_fcr_mask_rhsel,
    );

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_set_hysteresis_mode(c.k_ra8_lvd_ch1, 0x2));
}

test "lvd set_hysteresis_mode HVD blocked when RI=0 (m chan)" {
    internalPrep();

    var cfg = internalMakeCfg();
    cfg.response = c.k_ra8_lvd_response_interrupt;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.ra8_lvd_set_hysteresis_mode(c.k_ra8_lvd_ch1, c.k_ra8_lvd_hysteresis_hvd),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_unlock_n_channels());
    var ncfg = internalMakeCfg();
    ncfg.response = c.k_ra8_lvd_response_reset;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch4, &ncfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_set_hysteresis_mode(c.k_ra8_lvd_ch4, c.k_ra8_lvd_hysteresis_hvd));
}

test "lvd set_negate_mode happy + RHSEL conflict" {
    internalPrep();

    const cfg = internalMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_set_negate_mode(c.k_ra8_lvd_ch1, c.k_ra8_lvd_negate_after_assert));
    var cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_rn) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_set_negate_mode(c.k_ra8_lvd_ch1, c.k_ra8_lvd_negate_after_voltage));
    cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_rn) == 0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_set_negate_mode(c.k_ra8_lvd_ch1, 0x2));
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_lvd_set_negate_mode(c.k_ra8_lvd_ch4, c.k_ra8_lvd_negate_after_voltage),
    );

    var cfg2 = internalMakeCfg();
    cfg2.response = c.k_ra8_lvd_response_reset;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch2, &cfg2));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_set_hysteresis_mode(c.k_ra8_lvd_ch2, c.k_ra8_lvd_hysteresis_hvd));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.ra8_lvd_set_negate_mode(c.k_ra8_lvd_ch2, c.k_ra8_lvd_negate_after_assert),
    );
}

test "lvd status read + clear" {
    internalPrep();

    soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_sr_off).* = soc.lvd.k_ra8_lvd_sr_mask_det | soc.lvd.k_ra8_lvd_sr_mask_mon;

    var st: c.ra8_lvd_status_t = .{ .crossed = false, .above = false };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_get_status(c.k_ra8_lvd_ch1, &st));
    try std.testing.expect(st.crossed);
    try std.testing.expect(st.above);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_clear_status(c.k_ra8_lvd_ch1));

    const sr = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_sr_off).*;
    try std.testing.expectEqual(@as(u8, 0), sr & soc.lvd.k_ra8_lvd_sr_mask_det);
    try std.testing.expectEqual(@as(u8, soc.lvd.k_ra8_lvd_sr_mask_mon), sr & soc.lvd.k_ra8_lvd_sr_mask_mon);

    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_lvd_get_status(c.k_ra8_lvd_ch4, &st));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_lvd_clear_status(c.k_ra8_lvd_ch5));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_lvd_get_status(c.k_ra8_lvd_ch1, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_get_status(k_ra8_lvd_test_bogus_ch, &st));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_clear_status(k_ra8_lvd_test_bogus_ch));
}

test "lvd set_security PVDSAR write" {
    internalPrep();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_set_security(soc.lvd.k_ra8_lvd_pvdsar_mask_nonsec0));
    try std.testing.expectEqual(@as(u32, soc.lvd.k_ra8_lvd_pvdsar_mask_nonsec0), soc.lvd.ra8_lvd_reg32(soc.lvd.k_ra8_lvd_pvdsar_off).*);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_set_security(soc.lvd.k_ra8_lvd_pvdsar_mask_all));
    try std.testing.expectEqual(@as(u32, soc.lvd.k_ra8_lvd_pvdsar_mask_all), soc.lvd.ra8_lvd_reg32(soc.lvd.k_ra8_lvd_pvdsar_off).*);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_set_security(0));
    try std.testing.expectEqual(@as(u32, 0), soc.lvd.ra8_lvd_reg32(soc.lvd.k_ra8_lvd_pvdsar_off).*);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_set_security(k_ra8_lvd_test_pvdsar_bad));
}

test "lvd unlock/relock n-channels (PVDLR)" {
    internalPrep();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_unlock_n_channels());
    try std.testing.expectEqual(@as(u8, 0), soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvdlr_off).*);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_relock_n_channels());
    try std.testing.expectEqual(@as(u8, soc.lvd.k_ra8_lvd_pvdlr_mask_lock), soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvdlr_off).*);
}

test "lvd enable/disable ELC event" {
    internalPrep();

    const cfg = internalMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_disable_cmpe(c.k_ra8_lvd_ch1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_enable_elc_event(c.k_ra8_lvd_ch1));
    var cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_cmpe) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_disable_elc_event(c.k_ra8_lvd_ch1));
    cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_cmpe) == 0);

    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_lvd_enable_elc_event(c.k_ra8_lvd_ch4));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_lvd_disable_elc_event(c.k_ra8_lvd_ch4));
}

test "lvd configure_for_standby (m channel sets DFDIS, clears RI/RN)" {
    internalPrep();

    var cfg = internalMakeCfg();
    cfg.response = c.k_ra8_lvd_response_reset;
    cfg.negate = c.k_ra8_lvd_negate_after_assert;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_configure_for_standby(c.k_ra8_lvd_ch1));
    const cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_dfdis) != 0);
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_ri) == 0);
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_rn) == 0);
}

test "lvd configure_for_standby (n channel only sets DFDIS)" {
    internalPrep();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_unlock_n_channels());
    var cfg = internalMakeCfg();
    cfg.response = c.k_ra8_lvd_response_reset;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch4, &cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_configure_for_standby(c.k_ra8_lvd_ch4));
    const cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd4_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_dfdis) != 0);
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_n_bit6) != 0);
}

test "lvd cancel_deep_standby_path clears RI on PVD1 + PVD2" {
    internalPrep();

    var cfg = internalMakeCfg();
    cfg.response = c.k_ra8_lvd_response_reset;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch2, &cfg));

    try std.testing.expect((soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).* & soc.lvd.k_ra8_lvd_cr0_mask_ri) != 0);
    try std.testing.expect((soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd2_cr0_off).* & soc.lvd.k_ra8_lvd_cr0_mask_ri) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_cancel_deep_standby_path());
    try std.testing.expect((soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).* & soc.lvd.k_ra8_lvd_cr0_mask_ri) == 0);
    try std.testing.expect((soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd2_cr0_off).* & soc.lvd.k_ra8_lvd_cr0_mask_ri) == 0);
}

test "lvd filter_delay_us spans every divider" {
    internalPrep();

    const d0 = c.ra8_lvd_filter_delay_us(c.k_ra8_lvd_loco_div_2, 0);
    try std.testing.expectEqual(@as(u32, 214), d0);

    const d3 = c.ra8_lvd_filter_delay_us(c.k_ra8_lvd_loco_div_16, 0);
    try std.testing.expectEqual(@as(u32, 1069), d3);

    const dx = c.ra8_lvd_filter_delay_us(0x7, 0);
    try std.testing.expectEqual(d3, dx);

    const d_custom = c.ra8_lvd_filter_delay_us(c.k_ra8_lvd_loco_div_2, k_ra8_lvd_test_loco_8khz);
    try std.testing.expectEqual(@as(u32, 876), d_custom);
}

test "lvd attach + dispatch (shared callback)" {
    internalPrep();

    const ctx_val: ?*anyopaque = @ptrFromInt(k_ra8_lvd_test_ctx_val);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_attach_handler(internalStubCb, ctx_val));

    soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd2_sr_off).* = soc.lvd.k_ra8_lvd_sr_mask_det;
    c.ra8_lvd_dispatch(c.k_ra8_lvd_ch2);
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);
    try std.testing.expectEqual(c.k_ra8_lvd_ch2, s_cb_last_ch);
    try std.testing.expectEqual(k_ra8_lvd_test_ctx_val, @intFromPtr(s_cb_last_ctx));
    try std.testing.expectEqual(@as(u8, 0), soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd2_sr_off).* & soc.lvd.k_ra8_lvd_sr_mask_det);

    c.ra8_lvd_dispatch(c.k_ra8_lvd_ch2);
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);

    c.ra8_lvd_dispatch(k_ra8_lvd_test_bogus_ch);
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);

    c.ra8_lvd_dispatch(c.k_ra8_lvd_ch4);
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_attach_handler(null, null));
    soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_sr_off).* = soc.lvd.k_ra8_lvd_sr_mask_det;
    c.ra8_lvd_dispatch(c.k_ra8_lvd_ch1);
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);
}

test "lvd attach_channel_handler overrides shared cb" {
    internalPrep();

    const ctx_val: ?*anyopaque = @ptrFromInt(k_ra8_lvd_test_ctx_val);
    const ctx_chan: ?*anyopaque = @ptrFromInt(k_ra8_lvd_test_ctx_chan);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_attach_handler(internalStubCb, ctx_val));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_lvd_attach_channel_handler(c.k_ra8_lvd_ch1, internalStubChanCb, ctx_chan),
    );

    soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_sr_off).* = soc.lvd.k_ra8_lvd_sr_mask_det;
    c.ra8_lvd_dispatch(c.k_ra8_lvd_ch1);
    try std.testing.expectEqual(@as(u32, 1), s_chan_cb_count);
    try std.testing.expectEqual(@as(u32, 0), s_cb_count);
    try std.testing.expectEqual(k_ra8_lvd_test_ctx_chan, @intFromPtr(s_cb_last_ctx));

    soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd2_sr_off).* = soc.lvd.k_ra8_lvd_sr_mask_det;
    c.ra8_lvd_dispatch(c.k_ra8_lvd_ch2);
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);
    try std.testing.expectEqual(k_ra8_lvd_test_ctx_val, @intFromPtr(s_cb_last_ctx));

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_lvd_attach_channel_handler(k_ra8_lvd_test_bogus_ch, internalStubChanCb, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_lvd_attach_channel_handler(c.k_ra8_lvd_ch4, internalStubChanCb, null),
    );
}

test "lvd every PVDLVL value accepted" {
    internalPrep();

    var cfg = internalMakeCfg();
    var v: u8 = c.k_ra8_lvd_pvdlvl_min;
    while (v <= c.k_ra8_lvd_pvdlvl_max) : (v += 1) {
        cfg.threshold = v;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));
        const cmpcr = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cmpcr_off).*;
        try std.testing.expectEqual(v, cmpcr & soc.lvd.k_ra8_lvd_cmpcr_mask_pvdlvl);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_deinit(c.k_ra8_lvd_ch1));
    }
}

test "lvd MC/DC: set_hysteresis_mode RI gate (2-cond)" {
    internalPrep();

    var cfg_v1 = internalMakeCfg();
    cfg_v1.response = c.k_ra8_lvd_response_interrupt;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg_v1));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.ra8_lvd_set_hysteresis_mode(c.k_ra8_lvd_ch1, c.k_ra8_lvd_hysteresis_hvd),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_set_hysteresis_mode(c.k_ra8_lvd_ch1, c.k_ra8_lvd_hysteresis_lvd));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_unlock_n_channels());
    var cfg_v3 = internalMakeCfg();
    cfg_v3.response = c.k_ra8_lvd_response_reset;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch4, &cfg_v3));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_set_hysteresis_mode(c.k_ra8_lvd_ch4, c.k_ra8_lvd_hysteresis_hvd));
}

test "lvd MC/DC: reject_hvd_after AND" {
    try std.testing.expect(!hal.lvd.priv_ra8_lvd_internal_reject_hvd_after(
        c.k_ra8_lvd_hysteresis_hvd,
        c.k_ra8_lvd_negate_after_assert,
        c.k_ra8_lvd_hysteresis_lvd,
        c.k_ra8_lvd_negate_after_assert,
    ));
    try std.testing.expect(hal.lvd.priv_ra8_lvd_internal_reject_hvd_after(
        c.k_ra8_lvd_hysteresis_hvd,
        c.k_ra8_lvd_negate_after_assert,
        c.k_ra8_lvd_hysteresis_hvd,
        c.k_ra8_lvd_negate_after_assert,
    ));
    try std.testing.expect(!hal.lvd.priv_ra8_lvd_internal_reject_hvd_after(
        c.k_ra8_lvd_hysteresis_hvd,
        c.k_ra8_lvd_negate_after_assert,
        c.k_ra8_lvd_hysteresis_hvd,
        c.k_ra8_lvd_negate_after_voltage,
    ));
}

test "lvd MC/DC: set_ri_bit OR" {
    try std.testing.expect(!hal.lvd.priv_ra8_lvd_internal_set_ri_bit(
        c.k_ra8_lvd_response_reset,
        c.k_ra8_lvd_response_reset_on_rise,
        c.k_ra8_lvd_response_interrupt,
    ));
    try std.testing.expect(hal.lvd.priv_ra8_lvd_internal_set_ri_bit(
        c.k_ra8_lvd_response_reset,
        c.k_ra8_lvd_response_reset_on_rise,
        c.k_ra8_lvd_response_reset,
    ));
    try std.testing.expect(hal.lvd.priv_ra8_lvd_internal_set_ri_bit(
        c.k_ra8_lvd_response_reset,
        c.k_ra8_lvd_response_reset_on_rise,
        c.k_ra8_lvd_response_reset_on_rise,
    ));
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_lvd_ctrl`.

const std = @import("std");
const err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");
const p = @import("periph_test_helpers.zig");
const soc = @import("ra8_regs");
const hal = @import("ra8_hal");

const ra8_lvd_test_bogus_ch: u8 = 99;
const ra8_lvd_test_ctx_val: usize = 0xC0FFEE;
const ra8_lvd_test_ctx_chan: usize = 0xBADBEEF;
const ra8_lvd_test_loco_8khz: u32 = 8000;
const ra8_lvd_test_pvdsar_bad: u32 = 0x4;

var cb_count: u32 = 0;
var chan_cb_count: u32 = 0;
var cb_last_ch: p.Ra8LvdChannel = p.ra8_lvd_ch1;
var cb_last_ctx: ?*anyopaque = null;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    cb_count = 0;
    chan_cb_count = 0;
    cb_last_ch = p.ra8_lvd_ch1;
    cb_last_ctx = null;
    _ = hal.abi.ra8_lvd_attach_handler(null, null);
    _ = hal.abi.ra8_lvd_attach_channel_handler(p.ra8_lvd_ch1, null, null);
    _ = hal.abi.ra8_lvd_attach_channel_handler(p.ra8_lvd_ch2, null, null);
}

fn makeCfg() p.Ra8LvdCfg {
    return .{
        .threshold = p.ra8_lvd_pvdlvl_2_85v,
        .edge = p.ra8_lvd_edge_fall,
        .irq_type = p.ra8_lvd_irq_maskable,
        .response = p.ra8_lvd_response_interrupt,
        .negate = p.ra8_lvd_negate_after_voltage,
        .hysteresis = p.ra8_lvd_hysteresis_lvd,
        .filter_div = p.ra8_lvd_loco_div_2,
        .filter_en = true,
        .irq_enable = true,
        .clear_status = true,
    };
}

fn stubCb(ctx: ?*anyopaque, ch: p.Ra8LvdChannel) callconv(.c) void {
    cb_count += 1;
    cb_last_ch = ch;
    cb_last_ctx = ctx;
}

fn stubChanCb(ctx: ?*anyopaque, ch: p.Ra8LvdChannel) callconv(.c) void {
    chan_cb_count += 1;
    cb_last_ch = ch;
    cb_last_ctx = ctx;
}

test "lvd set_filter exercises every FSAMP value" {
    prep();

    var cfg = makeCfg();
    cfg.filter_en = false;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_channel_init(p.ra8_lvd_ch1, &cfg));

    const divs = [_]p.Ra8LvdLocoDiv{
        p.ra8_lvd_loco_div_2,
        p.ra8_lvd_loco_div_4,
        p.ra8_lvd_loco_div_8,
        p.ra8_lvd_loco_div_16,
    };
    for (divs) |div| {
        try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_set_filter(p.ra8_lvd_ch1, div, true));
        const cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd1_cr0_off).*;
        const got_div: u8 = (cr0 & soc.lvd.ra8_lvd_cr0_mask_fsamp) >> @intCast(soc.lvd.ra8_lvd_cr0_shift_fsamp);
        try std.testing.expectEqual(div, got_div);
        try std.testing.expect((cr0 & soc.lvd.ra8_lvd_cr0_mask_dfdis) == 0);
    }

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_set_filter(p.ra8_lvd_ch1, p.ra8_lvd_loco_div_2, false));
    const cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.ra8_lvd_cr0_mask_dfdis) != 0);

    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_lvd_set_filter(p.ra8_lvd_ch1, 0x4, true));
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.abi.ra8_lvd_set_filter(ra8_lvd_test_bogus_ch, p.ra8_lvd_loco_div_2, true),
    );
}

test "lvd set_hysteresis_mode LVD then HVD" {
    prep();

    var cfg = makeCfg();
    cfg.response = p.ra8_lvd_response_reset;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_channel_init(p.ra8_lvd_ch1, &cfg));

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_set_hysteresis_mode(p.ra8_lvd_ch1, p.ra8_lvd_hysteresis_hvd));
    try std.testing.expectEqual(
        @as(u8, soc.lvd.ra8_lvd_fcr_mask_rhsel),
        soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd1_fcr_off).* & soc.lvd.ra8_lvd_fcr_mask_rhsel,
    );

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_set_hysteresis_mode(p.ra8_lvd_ch1, p.ra8_lvd_hysteresis_lvd));
    try std.testing.expectEqual(
        @as(u8, 0),
        soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd1_fcr_off).* & soc.lvd.ra8_lvd_fcr_mask_rhsel,
    );

    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_lvd_set_hysteresis_mode(p.ra8_lvd_ch1, 0x2));
}

test "lvd set_hysteresis_mode HVD blocked when RI=0 (m chan)" {
    prep();

    var cfg = makeCfg();
    cfg.response = p.ra8_lvd_response_interrupt;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_channel_init(p.ra8_lvd_ch1, &cfg));

    try std.testing.expectEqual(
        err.invalid_state,
        hal.abi.ra8_lvd_set_hysteresis_mode(p.ra8_lvd_ch1, p.ra8_lvd_hysteresis_hvd),
    );

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_unlock_n_channels());
    var ncfg = makeCfg();
    ncfg.response = p.ra8_lvd_response_reset;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_channel_init(p.ra8_lvd_ch4, &ncfg));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_set_hysteresis_mode(p.ra8_lvd_ch4, p.ra8_lvd_hysteresis_hvd));
}

test "lvd set_negate_mode happy + RHSEL conflict" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_channel_init(p.ra8_lvd_ch1, &cfg));

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_set_negate_mode(p.ra8_lvd_ch1, p.ra8_lvd_negate_after_assert));
    var cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.ra8_lvd_cr0_mask_rn) != 0);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_set_negate_mode(p.ra8_lvd_ch1, p.ra8_lvd_negate_after_voltage));
    cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.ra8_lvd_cr0_mask_rn) == 0);

    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_lvd_set_negate_mode(p.ra8_lvd_ch1, 0x2));
    try std.testing.expectEqual(
        err.not_supported,
        hal.abi.ra8_lvd_set_negate_mode(p.ra8_lvd_ch4, p.ra8_lvd_negate_after_voltage),
    );

    var cfg2 = makeCfg();
    cfg2.response = p.ra8_lvd_response_reset;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_channel_init(p.ra8_lvd_ch2, &cfg2));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_set_hysteresis_mode(p.ra8_lvd_ch2, p.ra8_lvd_hysteresis_hvd));
    try std.testing.expectEqual(
        err.invalid_state,
        hal.abi.ra8_lvd_set_negate_mode(p.ra8_lvd_ch2, p.ra8_lvd_negate_after_assert),
    );
}

test "lvd status read + clear" {
    prep();

    soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd1_sr_off).* = soc.lvd.ra8_lvd_sr_mask_det | soc.lvd.ra8_lvd_sr_mask_mon;

    var st: p.Ra8LvdStatus = .{ .crossed = false, .above = false };
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_get_status(p.ra8_lvd_ch1, &st));
    try std.testing.expect(st.crossed);
    try std.testing.expect(st.above);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_clear_status(p.ra8_lvd_ch1));

    const sr = soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd1_sr_off).*;
    try std.testing.expectEqual(@as(u8, 0), sr & soc.lvd.ra8_lvd_sr_mask_det);
    try std.testing.expectEqual(@as(u8, soc.lvd.ra8_lvd_sr_mask_mon), sr & soc.lvd.ra8_lvd_sr_mask_mon);

    try std.testing.expectEqual(err.not_supported, hal.abi.ra8_lvd_get_status(p.ra8_lvd_ch4, &st));
    try std.testing.expectEqual(err.not_supported, hal.abi.ra8_lvd_clear_status(p.ra8_lvd_ch5));
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_lvd_get_status(p.ra8_lvd_ch1, null));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_lvd_get_status(ra8_lvd_test_bogus_ch, &st));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_lvd_clear_status(ra8_lvd_test_bogus_ch));
}

test "lvd set_security PVDSAR write" {
    prep();

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_set_security(soc.lvd.ra8_lvd_pvdsar_mask_nonsec0));
    try std.testing.expectEqual(@as(u32, soc.lvd.ra8_lvd_pvdsar_mask_nonsec0), soc.lvd.ra8_lvd_reg32(soc.lvd.ra8_lvd_pvdsar_off).*);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_set_security(soc.lvd.ra8_lvd_pvdsar_mask_all));
    try std.testing.expectEqual(@as(u32, soc.lvd.ra8_lvd_pvdsar_mask_all), soc.lvd.ra8_lvd_reg32(soc.lvd.ra8_lvd_pvdsar_off).*);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_set_security(0));
    try std.testing.expectEqual(@as(u32, 0), soc.lvd.ra8_lvd_reg32(soc.lvd.ra8_lvd_pvdsar_off).*);

    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_lvd_set_security(ra8_lvd_test_pvdsar_bad));
}

test "lvd unlock/relock n-channels (PVDLR)" {
    prep();

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_unlock_n_channels());
    try std.testing.expectEqual(@as(u8, 0), soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvdlr_off).*);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_relock_n_channels());
    try std.testing.expectEqual(@as(u8, soc.lvd.ra8_lvd_pvdlr_mask_lock), soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvdlr_off).*);
}

test "lvd enable/disable ELC event" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_channel_init(p.ra8_lvd_ch1, &cfg));

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_disable_cmpe(p.ra8_lvd_ch1));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_enable_elc_event(p.ra8_lvd_ch1));
    var cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.ra8_lvd_cr0_mask_cmpe) != 0);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_disable_elc_event(p.ra8_lvd_ch1));
    cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.ra8_lvd_cr0_mask_cmpe) == 0);

    try std.testing.expectEqual(err.not_supported, hal.abi.ra8_lvd_enable_elc_event(p.ra8_lvd_ch4));
    try std.testing.expectEqual(err.not_supported, hal.abi.ra8_lvd_disable_elc_event(p.ra8_lvd_ch4));
}

test "lvd configure_for_standby (m channel sets DFDIS, clears RI/RN)" {
    prep();

    var cfg = makeCfg();
    cfg.response = p.ra8_lvd_response_reset;
    cfg.negate = p.ra8_lvd_negate_after_assert;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_channel_init(p.ra8_lvd_ch1, &cfg));

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_configure_for_standby(p.ra8_lvd_ch1));
    const cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.ra8_lvd_cr0_mask_dfdis) != 0);
    try std.testing.expect((cr0 & soc.lvd.ra8_lvd_cr0_mask_ri) == 0);
    try std.testing.expect((cr0 & soc.lvd.ra8_lvd_cr0_mask_rn) == 0);
}

test "lvd configure_for_standby (n channel only sets DFDIS)" {
    prep();

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_unlock_n_channels());
    var cfg = makeCfg();
    cfg.response = p.ra8_lvd_response_reset;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_channel_init(p.ra8_lvd_ch4, &cfg));

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_configure_for_standby(p.ra8_lvd_ch4));
    const cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd4_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.ra8_lvd_cr0_mask_dfdis) != 0);
    try std.testing.expect((cr0 & soc.lvd.ra8_lvd_cr0_mask_n_bit6) != 0);
}

test "lvd cancel_deep_standby_path clears RI on PVD1 + PVD2" {
    prep();

    var cfg = makeCfg();
    cfg.response = p.ra8_lvd_response_reset;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_channel_init(p.ra8_lvd_ch1, &cfg));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_channel_init(p.ra8_lvd_ch2, &cfg));

    try std.testing.expect((soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd1_cr0_off).* & soc.lvd.ra8_lvd_cr0_mask_ri) != 0);
    try std.testing.expect((soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd2_cr0_off).* & soc.lvd.ra8_lvd_cr0_mask_ri) != 0);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_cancel_deep_standby_path());
    try std.testing.expect((soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd1_cr0_off).* & soc.lvd.ra8_lvd_cr0_mask_ri) == 0);
    try std.testing.expect((soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd2_cr0_off).* & soc.lvd.ra8_lvd_cr0_mask_ri) == 0);
}

test "lvd filter_delay_us spans every divider" {
    prep();

    const d0 = hal.abi.ra8_lvd_filter_delay_us(p.ra8_lvd_loco_div_2, 0);
    try std.testing.expectEqual(@as(u32, 214), d0);

    const d3 = hal.abi.ra8_lvd_filter_delay_us(p.ra8_lvd_loco_div_16, 0);
    try std.testing.expectEqual(@as(u32, 1069), d3);

    const dx = hal.abi.ra8_lvd_filter_delay_us(0x7, 0);
    try std.testing.expectEqual(d3, dx);

    const d_custom = hal.abi.ra8_lvd_filter_delay_us(p.ra8_lvd_loco_div_2, ra8_lvd_test_loco_8khz);
    try std.testing.expectEqual(@as(u32, 876), d_custom);
}

test "lvd attach + dispatch (shared callback)" {
    prep();

    const ctx_val: ?*anyopaque = @ptrFromInt(ra8_lvd_test_ctx_val);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_attach_handler(stubCb, ctx_val));

    soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd2_sr_off).* = soc.lvd.ra8_lvd_sr_mask_det;
    hal.abi.ra8_lvd_dispatch(p.ra8_lvd_ch2);
    try std.testing.expectEqual(@as(u32, 1), cb_count);
    try std.testing.expectEqual(p.ra8_lvd_ch2, cb_last_ch);
    try std.testing.expectEqual(ra8_lvd_test_ctx_val, @intFromPtr(cb_last_ctx));
    try std.testing.expectEqual(@as(u8, 0), soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd2_sr_off).* & soc.lvd.ra8_lvd_sr_mask_det);

    hal.abi.ra8_lvd_dispatch(p.ra8_lvd_ch2);
    try std.testing.expectEqual(@as(u32, 1), cb_count);

    hal.abi.ra8_lvd_dispatch(ra8_lvd_test_bogus_ch);
    try std.testing.expectEqual(@as(u32, 1), cb_count);

    hal.abi.ra8_lvd_dispatch(p.ra8_lvd_ch4);
    try std.testing.expectEqual(@as(u32, 1), cb_count);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_attach_handler(null, null));
    soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd1_sr_off).* = soc.lvd.ra8_lvd_sr_mask_det;
    hal.abi.ra8_lvd_dispatch(p.ra8_lvd_ch1);
    try std.testing.expectEqual(@as(u32, 1), cb_count);
}

test "lvd attach_channel_handler overrides shared cb" {
    prep();

    const ctx_val: ?*anyopaque = @ptrFromInt(ra8_lvd_test_ctx_val);
    const ctx_chan: ?*anyopaque = @ptrFromInt(ra8_lvd_test_ctx_chan);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_attach_handler(stubCb, ctx_val));
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_lvd_attach_channel_handler(p.ra8_lvd_ch1, stubChanCb, ctx_chan),
    );

    soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd1_sr_off).* = soc.lvd.ra8_lvd_sr_mask_det;
    hal.abi.ra8_lvd_dispatch(p.ra8_lvd_ch1);
    try std.testing.expectEqual(@as(u32, 1), chan_cb_count);
    try std.testing.expectEqual(@as(u32, 0), cb_count);
    try std.testing.expectEqual(ra8_lvd_test_ctx_chan, @intFromPtr(cb_last_ctx));

    soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd2_sr_off).* = soc.lvd.ra8_lvd_sr_mask_det;
    hal.abi.ra8_lvd_dispatch(p.ra8_lvd_ch2);
    try std.testing.expectEqual(@as(u32, 1), cb_count);
    try std.testing.expectEqual(ra8_lvd_test_ctx_val, @intFromPtr(cb_last_ctx));

    try std.testing.expectEqual(
        err.invalid_arg,
        hal.abi.ra8_lvd_attach_channel_handler(ra8_lvd_test_bogus_ch, stubChanCb, null),
    );
    try std.testing.expectEqual(
        err.not_supported,
        hal.abi.ra8_lvd_attach_channel_handler(p.ra8_lvd_ch4, stubChanCb, null),
    );
}

test "lvd every PVDLVL value accepted" {
    prep();

    var cfg = makeCfg();
    var v: u8 = p.ra8_lvd_pvdlvl_min;
    while (v <= p.ra8_lvd_pvdlvl_max) : (v += 1) {
        cfg.threshold = v;
        try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_channel_init(p.ra8_lvd_ch1, &cfg));
        const cmpcr = soc.lvd.ra8_lvd_reg8(soc.lvd.ra8_lvd_pvd1_cmpcr_off).*;
        try std.testing.expectEqual(v, cmpcr & soc.lvd.ra8_lvd_cmpcr_mask_pvdlvl);
        try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_channel_deinit(p.ra8_lvd_ch1));
    }
}

test "lvd MC/DC: set_hysteresis_mode RI gate (2-cond)" {
    prep();

    var cfg_v1 = makeCfg();
    cfg_v1.response = p.ra8_lvd_response_interrupt;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_channel_init(p.ra8_lvd_ch1, &cfg_v1));
    try std.testing.expectEqual(
        err.invalid_state,
        hal.abi.ra8_lvd_set_hysteresis_mode(p.ra8_lvd_ch1, p.ra8_lvd_hysteresis_hvd),
    );

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_set_hysteresis_mode(p.ra8_lvd_ch1, p.ra8_lvd_hysteresis_lvd));

    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_unlock_n_channels());
    var cfg_v3 = makeCfg();
    cfg_v3.response = p.ra8_lvd_response_reset;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_channel_init(p.ra8_lvd_ch4, &cfg_v3));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lvd_set_hysteresis_mode(p.ra8_lvd_ch4, p.ra8_lvd_hysteresis_hvd));
}

test "lvd MC/DC: reject_hvd_after AND" {
    try std.testing.expect(!hal.lvd.priv_ra8_lvd_internal_reject_hvd_after(
        p.ra8_lvd_hysteresis_hvd,
        p.ra8_lvd_negate_after_assert,
        p.ra8_lvd_hysteresis_lvd,
        p.ra8_lvd_negate_after_assert,
    ));
    try std.testing.expect(hal.lvd.priv_ra8_lvd_internal_reject_hvd_after(
        p.ra8_lvd_hysteresis_hvd,
        p.ra8_lvd_negate_after_assert,
        p.ra8_lvd_hysteresis_hvd,
        p.ra8_lvd_negate_after_assert,
    ));
    try std.testing.expect(!hal.lvd.priv_ra8_lvd_internal_reject_hvd_after(
        p.ra8_lvd_hysteresis_hvd,
        p.ra8_lvd_negate_after_assert,
        p.ra8_lvd_hysteresis_hvd,
        p.ra8_lvd_negate_after_voltage,
    ));
}

test "lvd MC/DC: set_ri_bit OR" {
    try std.testing.expect(!hal.lvd.priv_ra8_lvd_internal_set_ri_bit(
        p.ra8_lvd_response_reset,
        p.ra8_lvd_response_reset_on_rise,
        p.ra8_lvd_response_interrupt,
    ));
    try std.testing.expect(hal.lvd.priv_ra8_lvd_internal_set_ri_bit(
        p.ra8_lvd_response_reset,
        p.ra8_lvd_response_reset_on_rise,
        p.ra8_lvd_response_reset,
    ));
    try std.testing.expect(hal.lvd.priv_ra8_lvd_internal_set_ri_bit(
        p.ra8_lvd_response_reset,
        p.ra8_lvd_response_reset_on_rise,
        p.ra8_lvd_response_reset_on_rise,
    ));
}

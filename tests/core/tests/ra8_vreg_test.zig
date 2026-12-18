//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for vreg_abi.zig (Internal Voltage Regulator driver).
//! Ported from `tests/core/src/test_ra8_vreg.c`.

const std = @import("std");
const c = @import("core_if_test_compat");
const hal_vreg = @import("ra8_hal_ext").vreg(c);

const k_t_vccsel_over: u8 = 0x07;
const k_t_ocp_over: u8 = 0x55;
const k_t_mode_over: u8 = 0xAA;

fn makeCfgDcdc() hal_vreg.ra8_vreg_cfg_t {
    return .{
        .mode = hal_vreg.k_ra8_vreg_mode_dcdc,
        .vccsel = c.k_ra8_vreg_vccsel_3v0_to_3v6,
        .ocp = hal_vreg.k_ra8_vreg_ocp_normal,
        .fast_startup = false,
        .ldo_boost = false,
        .lv_profile = hal_vreg.k_ra8_vreg_lv_off,
    };
}

fn makeCfgDcdcFast() hal_vreg.ra8_vreg_cfg_t {
    var cfg = makeCfgDcdc();
    cfg.fast_startup = true;
    return cfg;
}

fn makeCfgLdo() hal_vreg.ra8_vreg_cfg_t {
    return .{
        .mode = hal_vreg.k_ra8_vreg_mode_ldo,
        .vccsel = c.k_ra8_vreg_vccsel_2v7_to_3v0,
        .ocp = hal_vreg.k_ra8_vreg_ocp_off,
        .fast_startup = false,
        .ldo_boost = false,
        .lv_profile = hal_vreg.k_ra8_vreg_lv_p0,
    };
}

var s_vreg_cb_count: u32 = 0;
var s_vreg_cb_last_word: u8 = 0;

fn stubVregCb(ctx: ?*anyopaque, word: u8) callconv(.c) void {
    _ = ctx;
    s_vreg_cb_count += 1;
    s_vreg_cb_last_word = word;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    s_vreg_cb_count = 0;
    s_vreg_cb_last_word = 0;
    _ = hal_vreg.ra8_vreg_attach_handler(null, null);
    _ = hal_vreg.ra8_vreg_deinit();
}

test "vreg init dcdc happy" {
    prep();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_init(&cfg));
    const expected: u8 = c.k_ra8_vreg_mask_dcdcon | c.k_ra8_vreg_mask_ocpen | c.k_ra8_vreg_mask_stopza;
    try std.testing.expectEqual(expected, c.ra8_vreg_dcdcctl().*);
    try std.testing.expectEqual(c.k_ra8_vreg_vccsel_3v0_to_3v6, c.ra8_vreg_vccsel().*);
}

test "vreg init dcdc fast-startup" {
    prep();
    const cfg = makeCfgDcdcFast();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_vreg_dcdc_step_fast_on, c.ra8_vreg_dcdcctl().*);
}

test "vreg init ldo happy" {
    prep();
    const cfg = makeCfgLdo();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_dcdcctl().* & c.k_ra8_vreg_mask_dcdcon);
    try std.testing.expectEqual(c.k_ra8_vreg_mask_lvo0e, c.ra8_vreg_lvocr().* & c.k_ra8_vreg_mask_lvo0e);
}

test "vreg init ldo with LCBOOST" {
    prep();
    var cfg = makeCfgLdo();
    cfg.ldo_boost = true;
    cfg.lv_profile = hal_vreg.k_ra8_vreg_lv_off;
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_vreg_mask_lcboost, c.ra8_vreg_dcdcctl().* & c.k_ra8_vreg_mask_lcboost);
}

test "vreg init null cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_vreg.ra8_vreg_init(null));
}

test "vreg init bad vccsel" {
    prep();
    var cfg = makeCfgDcdc();
    cfg.vccsel = k_t_vccsel_over;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vreg.ra8_vreg_init(&cfg));
}

test "vreg init bad mode" {
    prep();
    var cfg = makeCfgDcdc();
    cfg.mode = k_t_mode_over;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vreg.ra8_vreg_init(&cfg));
}

test "vreg init bad ocp" {
    prep();
    var cfg = makeCfgDcdc();
    cfg.ocp = k_t_ocp_over;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vreg.ra8_vreg_init(&cfg));
}

test "vreg init bad lv profile" {
    prep();
    var cfg = makeCfgLdo();
    cfg.lv_profile = k_t_ocp_over;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vreg.ra8_vreg_init(&cfg));
}

test "vreg set_mode round trip" {
    prep();
    const cfg = makeCfgLdo();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_dcdcctl().* & c.k_ra8_vreg_mask_dcdcon);

    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_mode(hal_vreg.k_ra8_vreg_mode_dcdc));
    const expected_on: u8 = c.k_ra8_vreg_mask_stopza | c.k_ra8_vreg_mask_dcdcon | c.k_ra8_vreg_mask_ocpen;
    try std.testing.expectEqual(expected_on, c.ra8_vreg_dcdcctl().*);

    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_mode(hal_vreg.k_ra8_vreg_mode_ldo));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_dcdcctl().*);
}

test "vreg set_mode preserves LCBOOST during DCDC->LDO" {
    prep();
    var cfg = makeCfgLdo();
    cfg.ldo_boost = true;
    cfg.lv_profile = hal_vreg.k_ra8_vreg_lv_off;
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_mode(hal_vreg.k_ra8_vreg_mode_dcdc));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_mode(hal_vreg.k_ra8_vreg_mode_ldo));
    try std.testing.expectEqual(c.k_ra8_vreg_mask_lcboost, c.ra8_vreg_dcdcctl().* & c.k_ra8_vreg_mask_lcboost);
}

test "vreg set_mode bad arg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vreg.ra8_vreg_set_mode(0xAA));
}

test "vreg set_vccsel" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_vccsel(c.k_ra8_vreg_vccsel_2v4_to_2v7));
    try std.testing.expectEqual(c.k_ra8_vreg_vccsel_2v4_to_2v7, c.ra8_vreg_vccsel().*);

    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_vccsel(c.k_ra8_vreg_vccsel_2v7_to_3v0));
    try std.testing.expectEqual(c.k_ra8_vreg_vccsel_2v7_to_3v0, c.ra8_vreg_vccsel().*);

    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_vccsel(c.k_ra8_vreg_vccsel_3v0_to_3v6));
    try std.testing.expectEqual(c.k_ra8_vreg_vccsel_3v0_to_3v6, c.ra8_vreg_vccsel().*);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vreg.ra8_vreg_set_vccsel(0x10));
}

test "vreg set_ocp every level" {
    prep();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_ocp(hal_vreg.k_ra8_vreg_ocp_off));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_dcdcctl().* & c.k_ra8_vreg_mask_ocpen);

    var lvl: u8 = hal_vreg.k_ra8_vreg_ocp_normal;
    while (lvl <= hal_vreg.k_ra8_vreg_ocp_high) : (lvl += 1) {
        try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_ocp(lvl));
        try std.testing.expectEqual(c.k_ra8_vreg_mask_ocpen, c.ra8_vreg_dcdcctl().* & c.k_ra8_vreg_mask_ocpen);
    }

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vreg.ra8_vreg_set_ocp(0xAA));
}

test "vreg set_fast_startup" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_fast_startup(true));
    try std.testing.expectEqual(c.k_ra8_vreg_mask_fst, c.ra8_vreg_dcdcctl().* & c.k_ra8_vreg_mask_fst);

    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_fast_startup(false));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_dcdcctl().* & c.k_ra8_vreg_mask_fst);
}

test "vreg set_ldo_boost" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_ldo_boost(true));
    try std.testing.expectEqual(c.k_ra8_vreg_mask_lcboost, c.ra8_vreg_dcdcctl().* & c.k_ra8_vreg_mask_lcboost);

    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_ldo_boost(false));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_dcdcctl().* & c.k_ra8_vreg_mask_lcboost);
}

test "vreg set_lv_profile mutual exclusion" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_lv_profile(hal_vreg.k_ra8_vreg_lv_off));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_lvocr().*);

    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_lv_profile(hal_vreg.k_ra8_vreg_lv_p0));
    try std.testing.expectEqual(c.k_ra8_vreg_mask_lvo0e, c.ra8_vreg_lvocr().*);

    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_lv_profile(hal_vreg.k_ra8_vreg_lv_p1));
    try std.testing.expectEqual(c.k_ra8_vreg_mask_lvo1e, c.ra8_vreg_lvocr().*);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vreg.ra8_vreg_set_lv_profile(0x55));
}

test "vreg get_status decoded" {
    prep();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_init(&cfg));

    var st = std.mem.zeroes(hal_vreg.ra8_vreg_status_t);
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_get_status(&st));
    try std.testing.expectEqual(hal_vreg.k_ra8_vreg_mode_dcdc, st.mode);
    try std.testing.expectEqual(c.k_ra8_vreg_vccsel_3v0_to_3v6, st.vccsel_dec);
    try std.testing.expectEqual(hal_vreg.k_ra8_vreg_lv_off, st.lv_profile);
    try std.testing.expectEqual(hal_vreg.k_ra8_vreg_ocp_normal, st.ocp);
    try std.testing.expect(st.dcdc_ready);
    try std.testing.expect(st.io_buf_on);
    try std.testing.expect(!st.fast_startup);
    try std.testing.expect(!st.ldo_boost);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_vreg.ra8_vreg_get_status(null));
}

test "vreg get_status decoded (LDO + LV)" {
    prep();
    const cfg = makeCfgLdo();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_init(&cfg));

    var st = std.mem.zeroes(hal_vreg.ra8_vreg_status_t);
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_get_status(&st));
    try std.testing.expectEqual(hal_vreg.k_ra8_vreg_mode_ldo, st.mode);
    try std.testing.expectEqual(hal_vreg.k_ra8_vreg_lv_p0, st.lv_profile);
    try std.testing.expectEqual(hal_vreg.k_ra8_vreg_ocp_off, st.ocp);
    try std.testing.expect(!st.dcdc_ready);
}

test "vreg clear_status" {
    prep();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_clear_status(c.k_ra8_vreg_mask_ocpen));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_dcdcctl().* & c.k_ra8_vreg_mask_ocpen);
    try std.testing.expectEqual(c.k_ra8_vreg_mask_dcdcon, c.ra8_vreg_dcdcctl().* & c.k_ra8_vreg_mask_dcdcon);
}

test "vreg clear_status rejects reserved bits" {
    prep();
    const before = c.ra8_vreg_dcdcctl().*;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vreg.ra8_vreg_clear_status(0x0C));
    try std.testing.expectEqual(before, c.ra8_vreg_dcdcctl().*);
}

test "vreg enter/exit stop (legacy aliases)" {
    prep();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_init(&cfg));
    const before = c.ra8_vreg_dcdcctl().*;
    try std.testing.expect(before != 0);

    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_enter_stop());
    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_dcdcctl().*);

    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_exit_stop());
    try std.testing.expectEqual(before, c.ra8_vreg_dcdcctl().*);
}

test "vreg enter_standby every variant" {
    prep();
    var v: u8 = hal_vreg.k_ra8_vreg_standby_software;
    while (v <= hal_vreg.k_ra8_vreg_standby_battery_backup) : (v += 1) {
        const cfg = makeCfgDcdc();
        try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_init(&cfg));
        try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_enter_standby(v));
        try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_dcdcctl().* & c.k_ra8_vreg_mask_dcdcon);
        try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_dcdcctl().* & c.k_ra8_vreg_mask_ocpen);
    }
}

test "vreg enter_standby bad variant" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vreg.ra8_vreg_enter_standby(0x55));
}

test "vreg exit stop uninitialized" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_deinit());
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_exit_stop());
    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_dcdcctl().*);
}

test "vreg reset clears cached state" {
    prep();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_reset());

    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_dcdcctl().*);
    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_vccsel().*);
    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_lvocr().*);
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_exit_stop());
    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_dcdcctl().*);
}

test "vreg attach + dispatch" {
    prep();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_init(&cfg));
    const live = c.ra8_vreg_dcdcctl().*;

    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_attach_handler(stubVregCb, @ptrFromInt(0xCAFE)));
    hal_vreg.ra8_vreg_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_vreg_cb_count);
    try std.testing.expectEqual(live, s_vreg_cb_last_word);

    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_attach_handler(null, null));
    hal_vreg.ra8_vreg_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_vreg_cb_count);
}

test "vreg deinit clears regs" {
    prep();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_deinit());

    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_dcdcctl().*);
    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_vccsel().*);
    try std.testing.expectEqual(@as(u8, 0), c.ra8_vreg_lvocr().*);
}

// MC/DC:
// Decision A: ``ra8_vreg_set_mode`` line 365,
// ``if ((mode != k_ra8_vreg_mode_ldo) && (mode != k_ra8_vreg_mode_dcdc))``
// - V1: mode=ldo  -> C1=F (short) -> dec F (accept)
// - V2: mode=dcdc -> C1=T,C2=F     -> dec F (accept)
// - V3: mode=99   -> C1=T,C2=T     -> dec T (reject)
// Decision B: ``ra8_vreg_get_status`` line 492,
// ``if (dcdcon_set && pd_clear)``
// - V1: dcdcon=F         -> dec F (false)
// - V2: dcdcon=T, pd=set -> dec F (false)
// - V3: dcdcon=T, pd=clr -> dec T (true)
test "vreg MC/DC: set_mode + get_status 2-cond decisions" {
    c.ra8_fake_mmap_reset();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_mode(hal_vreg.k_ra8_vreg_mode_ldo));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_set_mode(hal_vreg.k_ra8_vreg_mode_dcdc));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vreg.ra8_vreg_set_mode(99));

    var out = std.mem.zeroes(hal_vreg.ra8_vreg_status_t);
    c.ra8_vreg_dcdcctl().* = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_get_status(&out));
    try std.testing.expect(!out.dcdc_ready);

    c.ra8_vreg_dcdcctl().* = c.k_ra8_vreg_mask_dcdcon | c.k_ra8_vreg_mask_pd;
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_get_status(&out));
    try std.testing.expect(!out.dcdc_ready);

    c.ra8_vreg_dcdcctl().* = c.k_ra8_vreg_mask_dcdcon;
    try std.testing.expectEqual(c.k_ra8_ok, hal_vreg.ra8_vreg_get_status(&out));
    try std.testing.expect(out.dcdc_ready);
}

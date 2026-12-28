//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for vreg_abi.zig (Internal Voltage Regulator driver).

const std = @import("std");
const fw_core = @import("fw_core");
const err_mod = fw_core.err;
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");

const Ra8VregMode = u8;
const ra8_vreg_mode_ldo: Ra8VregMode = 0;
const ra8_vreg_mode_dcdc: Ra8VregMode = 1;

const Ra8VregLvProfile = u8;
const ra8_vreg_lv_off: Ra8VregLvProfile = 0;
const ra8_vreg_lv_p0: Ra8VregLvProfile = 1;
const ra8_vreg_lv_p1: Ra8VregLvProfile = 2;

const Ra8VregStandby = u8;
const ra8_vreg_standby_software: Ra8VregStandby = 0;
const ra8_vreg_standby_deep_software1: Ra8VregStandby = 1;
const ra8_vreg_standby_deep_software2: Ra8VregStandby = 2;
const ra8_vreg_standby_deep_software3: Ra8VregStandby = 3;
const ra8_vreg_standby_battery_backup: Ra8VregStandby = 4;

const Ra8VregOcp = u8;
const ra8_vreg_ocp_off: Ra8VregOcp = 0;
const ra8_vreg_ocp_normal: Ra8VregOcp = 1;
const ra8_vreg_ocp_low: Ra8VregOcp = 2;
const ra8_vreg_ocp_high: Ra8VregOcp = 3;

const Ra8VregCfg = extern struct {
    mode: Ra8VregMode = 0,
    vccsel: soc.vreg.Ra8VregVccsel = 0,
    ocp: Ra8VregOcp = 0,
    fast_startup: bool = false,
    ldo_boost: bool = false,
    lv_profile: Ra8VregLvProfile = 0,
};

const Ra8VregStatus = extern struct {
    dcdcctl: u8 = 0,
    vccsel: u8 = 0,
    lvocr: u8 = 0,
    mode: Ra8VregMode = 0,
    vccsel_dec: soc.vreg.Ra8VregVccsel = 0,
    lv_profile: Ra8VregLvProfile = 0,
    ocp: Ra8VregOcp = 0,
    dcdc_ready: bool = false,
    fast_startup: bool = false,
    ldo_boost: bool = false,
    io_buf_on: bool = false,
};

const t_vccsel_over: u8 = 0x07;
const t_ocp_over: u8 = 0x55;
const t_mode_over: u8 = 0xAA;

fn makeCfgDcdc() Ra8VregCfg {
    return .{
        .mode = ra8_vreg_mode_dcdc,
        .vccsel = soc.vreg.ra8_vreg_vccsel_3v0_to_3v6,
        .ocp = ra8_vreg_ocp_normal,
        .fast_startup = false,
        .ldo_boost = false,
        .lv_profile = ra8_vreg_lv_off,
    };
}

fn makeCfgDcdcFast() Ra8VregCfg {
    var cfg = makeCfgDcdc();
    cfg.fast_startup = true;
    return cfg;
}

fn makeCfgLdo() Ra8VregCfg {
    return .{
        .mode = ra8_vreg_mode_ldo,
        .vccsel = soc.vreg.ra8_vreg_vccsel_2v7_to_3v0,
        .ocp = ra8_vreg_ocp_off,
        .fast_startup = false,
        .ldo_boost = false,
        .lv_profile = ra8_vreg_lv_p0,
    };
}

var vreg_cb_count: u32 = 0;
var vreg_cb_last_word: u8 = 0;

fn stubVregCb(ctx: ?*anyopaque, word: u8) callconv(.c) void {
    _ = ctx;
    vreg_cb_count += 1;
    vreg_cb_last_word = word;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    vreg_cb_count = 0;
    vreg_cb_last_word = 0;
    _ = hal.abi.ra8_vreg_attach_handler(null, null);
    _ = hal.abi.ra8_vreg_deinit();
}

test "vreg init dcdc happy" {
    prep();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));
    const expected: u8 = soc.vreg.ra8_vreg_mask_dcdcon | soc.vreg.ra8_vreg_mask_ocpen | soc.vreg.ra8_vreg_mask_stopza;
    try std.testing.expectEqual(expected, soc.vreg.ra8_vreg_dcdcctl().*);
    try std.testing.expectEqual(soc.vreg.ra8_vreg_vccsel_3v0_to_3v6, soc.vreg.ra8_vreg_vccsel().*);
}

test "vreg init dcdc fast-startup" {
    prep();
    const cfg = makeCfgDcdcFast();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(soc.vreg.ra8_vreg_dcdc_step_fast_on, soc.vreg.ra8_vreg_dcdcctl().*);
}

test "vreg init ldo happy" {
    prep();
    const cfg = makeCfgLdo();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_dcdcctl().* & soc.vreg.ra8_vreg_mask_dcdcon);
    try std.testing.expectEqual(soc.vreg.ra8_vreg_mask_lvo0e, soc.vreg.ra8_vreg_lvocr().* & soc.vreg.ra8_vreg_mask_lvo0e);
}

test "vreg init ldo with LCBOOST" {
    prep();
    var cfg = makeCfgLdo();
    cfg.ldo_boost = true;
    cfg.lv_profile = ra8_vreg_lv_off;
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(soc.vreg.ra8_vreg_mask_lcboost, soc.vreg.ra8_vreg_dcdcctl().* & soc.vreg.ra8_vreg_mask_lcboost);
}

test "vreg init null cfg" {
    prep();
    try std.testing.expectEqual(err_mod.null_ptr, hal.abi.ra8_vreg_init(null));
}

test "vreg init bad vccsel" {
    prep();
    var cfg = makeCfgDcdc();
    cfg.vccsel = t_vccsel_over;
    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_init(&cfg));
}

test "vreg init bad mode" {
    prep();
    var cfg = makeCfgDcdc();
    cfg.mode = t_mode_over;
    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_init(&cfg));
}

test "vreg init bad ocp" {
    prep();
    var cfg = makeCfgDcdc();
    cfg.ocp = t_ocp_over;
    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_init(&cfg));
}

test "vreg init bad lv profile" {
    prep();
    var cfg = makeCfgLdo();
    cfg.lv_profile = t_ocp_over;
    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_init(&cfg));
}

test "vreg set_mode round trip" {
    prep();
    const cfg = makeCfgLdo();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_dcdcctl().* & soc.vreg.ra8_vreg_mask_dcdcon);

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_mode(ra8_vreg_mode_dcdc));
    const expected_on: u8 = soc.vreg.ra8_vreg_mask_stopza | soc.vreg.ra8_vreg_mask_dcdcon | soc.vreg.ra8_vreg_mask_ocpen;
    try std.testing.expectEqual(expected_on, soc.vreg.ra8_vreg_dcdcctl().*);

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_mode(ra8_vreg_mode_ldo));
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_dcdcctl().*);
}

test "vreg set_mode preserves LCBOOST during DCDC->LDO" {
    prep();
    var cfg = makeCfgLdo();
    cfg.ldo_boost = true;
    cfg.lv_profile = ra8_vreg_lv_off;
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_mode(ra8_vreg_mode_dcdc));
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_mode(ra8_vreg_mode_ldo));
    try std.testing.expectEqual(soc.vreg.ra8_vreg_mask_lcboost, soc.vreg.ra8_vreg_dcdcctl().* & soc.vreg.ra8_vreg_mask_lcboost);
}

test "vreg set_mode bad arg" {
    prep();
    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_set_mode(0xAA));
}

test "vreg set_vccsel" {
    prep();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_vccsel(soc.vreg.ra8_vreg_vccsel_2v4_to_2v7));
    try std.testing.expectEqual(soc.vreg.ra8_vreg_vccsel_2v4_to_2v7, soc.vreg.ra8_vreg_vccsel().*);

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_vccsel(soc.vreg.ra8_vreg_vccsel_2v7_to_3v0));
    try std.testing.expectEqual(soc.vreg.ra8_vreg_vccsel_2v7_to_3v0, soc.vreg.ra8_vreg_vccsel().*);

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_vccsel(soc.vreg.ra8_vreg_vccsel_3v0_to_3v6));
    try std.testing.expectEqual(soc.vreg.ra8_vreg_vccsel_3v0_to_3v6, soc.vreg.ra8_vreg_vccsel().*);

    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_set_vccsel(0x10));
}

test "vreg set_ocp every level" {
    prep();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_ocp(ra8_vreg_ocp_off));
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_dcdcctl().* & soc.vreg.ra8_vreg_mask_ocpen);

    var lvl: u8 = ra8_vreg_ocp_normal;
    while (lvl <= ra8_vreg_ocp_high) : (lvl += 1) {
        try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_ocp(lvl));
        try std.testing.expectEqual(soc.vreg.ra8_vreg_mask_ocpen, soc.vreg.ra8_vreg_dcdcctl().* & soc.vreg.ra8_vreg_mask_ocpen);
    }

    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_set_ocp(0xAA));
}

test "vreg set_fast_startup" {
    prep();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_fast_startup(true));
    try std.testing.expectEqual(soc.vreg.ra8_vreg_mask_fst, soc.vreg.ra8_vreg_dcdcctl().* & soc.vreg.ra8_vreg_mask_fst);

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_fast_startup(false));
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_dcdcctl().* & soc.vreg.ra8_vreg_mask_fst);
}

test "vreg set_ldo_boost" {
    prep();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_ldo_boost(true));
    try std.testing.expectEqual(soc.vreg.ra8_vreg_mask_lcboost, soc.vreg.ra8_vreg_dcdcctl().* & soc.vreg.ra8_vreg_mask_lcboost);

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_ldo_boost(false));
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_dcdcctl().* & soc.vreg.ra8_vreg_mask_lcboost);
}

test "vreg set_lv_profile mutual exclusion" {
    prep();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_lv_profile(ra8_vreg_lv_off));
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_lvocr().*);

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_lv_profile(ra8_vreg_lv_p0));
    try std.testing.expectEqual(soc.vreg.ra8_vreg_mask_lvo0e, soc.vreg.ra8_vreg_lvocr().*);

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_lv_profile(ra8_vreg_lv_p1));
    try std.testing.expectEqual(soc.vreg.ra8_vreg_mask_lvo1e, soc.vreg.ra8_vreg_lvocr().*);

    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_set_lv_profile(0x55));
}

test "vreg get_status decoded" {
    prep();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));

    var st: Ra8VregStatus = .{};
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_get_status(&st));
    try std.testing.expectEqual(ra8_vreg_mode_dcdc, st.mode);
    try std.testing.expectEqual(soc.vreg.ra8_vreg_vccsel_3v0_to_3v6, st.vccsel_dec);
    try std.testing.expectEqual(ra8_vreg_lv_off, st.lv_profile);
    try std.testing.expectEqual(ra8_vreg_ocp_normal, st.ocp);
    try std.testing.expect(st.dcdc_ready);
    try std.testing.expect(st.io_buf_on);
    try std.testing.expect(!st.fast_startup);
    try std.testing.expect(!st.ldo_boost);

    try std.testing.expectEqual(err_mod.null_ptr, hal.abi.ra8_vreg_get_status(null));
}

test "vreg get_status decoded (LDO + LV)" {
    prep();
    const cfg = makeCfgLdo();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));

    var st: Ra8VregStatus = .{};
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_get_status(&st));
    try std.testing.expectEqual(ra8_vreg_mode_ldo, st.mode);
    try std.testing.expectEqual(ra8_vreg_lv_p0, st.lv_profile);
    try std.testing.expectEqual(ra8_vreg_ocp_off, st.ocp);
    try std.testing.expect(!st.dcdc_ready);
}

test "vreg clear_status" {
    prep();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_clear_status(soc.vreg.ra8_vreg_mask_ocpen));
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_dcdcctl().* & soc.vreg.ra8_vreg_mask_ocpen);
    try std.testing.expectEqual(soc.vreg.ra8_vreg_mask_dcdcon, soc.vreg.ra8_vreg_dcdcctl().* & soc.vreg.ra8_vreg_mask_dcdcon);
}

test "vreg clear_status rejects reserved bits" {
    prep();
    const before = soc.vreg.ra8_vreg_dcdcctl().*;
    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_clear_status(0x0C));
    try std.testing.expectEqual(before, soc.vreg.ra8_vreg_dcdcctl().*);
}

test "vreg enter/exit stop (legacy aliases)" {
    prep();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));
    const before = soc.vreg.ra8_vreg_dcdcctl().*;
    try std.testing.expect(before != 0);

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_enter_stop());
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_dcdcctl().*);

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_exit_stop());
    try std.testing.expectEqual(before, soc.vreg.ra8_vreg_dcdcctl().*);
}

test "vreg enter_standby every variant" {
    prep();
    var v: u8 = ra8_vreg_standby_software;
    while (v <= ra8_vreg_standby_battery_backup) : (v += 1) {
        const cfg = makeCfgDcdc();
        try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));
        try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_enter_standby(v));
        try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_dcdcctl().* & soc.vreg.ra8_vreg_mask_dcdcon);
        try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_dcdcctl().* & soc.vreg.ra8_vreg_mask_ocpen);
    }
}

test "vreg enter_standby bad variant" {
    prep();
    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_enter_standby(0x55));
}

test "vreg exit stop uninitialized" {
    prep();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_deinit());
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_exit_stop());
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_dcdcctl().*);
}

test "vreg reset clears cached state" {
    prep();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_reset());

    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_dcdcctl().*);
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_vccsel().*);
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_lvocr().*);
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_exit_stop());
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_dcdcctl().*);
}

test "vreg attach + dispatch" {
    prep();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));
    const live = soc.vreg.ra8_vreg_dcdcctl().*;

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_attach_handler(stubVregCb, @ptrFromInt(0xCAFE)));
    hal.abi.ra8_vreg_dispatch();
    try std.testing.expectEqual(@as(u32, 1), vreg_cb_count);
    try std.testing.expectEqual(live, vreg_cb_last_word);

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_attach_handler(null, null));
    hal.abi.ra8_vreg_dispatch();
    try std.testing.expectEqual(@as(u32, 1), vreg_cb_count);
}

test "vreg deinit clears regs" {
    prep();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_deinit());

    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_dcdcctl().*);
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_vccsel().*);
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_lvocr().*);
}

// MC/DC:
// Decision A: ``ra8_vreg_set_mode`` line 365,
// ``if ((mode != k_ra8_vreg_mode_ldo) && (mode != k_ra8_vreg_mode_dcdc))``
// - V1: mode=ldo -> C1=F (short) -> dec F (accept)
// - V2: mode=dcdc -> C1=T,C2=F -> dec F (accept)
// - V3: mode=99 -> C1=T,C2=T -> dec T (reject)
// Decision B: ``ra8_vreg_get_status`` line 492,
// ``if (dcdcon_set && pd_clear)``
// - V1: dcdcon=F -> dec F (false)
// - V2: dcdcon=T, pd=set -> dec F (false)
// - V3: dcdcon=T, pd=clr -> dec T (true)
test "vreg MC/DC: set_mode + get_status 2-cond decisions" {
    mocks.ra8_fake_mmap_reset();
    const cfg = makeCfgDcdc();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_mode(ra8_vreg_mode_ldo));
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_set_mode(ra8_vreg_mode_dcdc));
    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_set_mode(99));

    var out: Ra8VregStatus = .{};
    soc.vreg.ra8_vreg_dcdcctl().* = 0;
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_get_status(&out));
    try std.testing.expect(!out.dcdc_ready);

    soc.vreg.ra8_vreg_dcdcctl().* = soc.vreg.ra8_vreg_mask_dcdcon | soc.vreg.ra8_vreg_mask_pd;
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_get_status(&out));
    try std.testing.expect(!out.dcdc_ready);

    soc.vreg.ra8_vreg_dcdcctl().* = soc.vreg.ra8_vreg_mask_dcdcon;
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_get_status(&out));
    try std.testing.expect(out.dcdc_ready);
}

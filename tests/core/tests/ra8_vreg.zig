//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for vreg.zig (Internal Voltage Regulator driver).
//! Enforces the unified RA8D2/RA8P1 silicon contract (SYSC.LVOCR @ 0x4001_EAB0
//! only; legacy DCDCCTL/VCCSEL operations return err_not_supported identically
//! on host and freestanding targets).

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
const ra8_vreg_standby_battery_backup: Ra8VregStandby = 4;

const Ra8VregOcp = u8;
const ra8_vreg_ocp_off: Ra8VregOcp = 0;
const ra8_vreg_ocp_normal: Ra8VregOcp = 1;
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

fn stubVregCb(ctx: ?*anyopaque, word: u8) void {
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

test "vreg init programs LVOCR only and leaves non-existent DCDCCTL/VCCSEL untouched" {
    prep();
    soc.vreg.ra8_vreg_dcdcctl().* = 0xA5;
    soc.vreg.ra8_vreg_vccsel().* = 0x5A;

    const cfg = makeCfgLdo();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(soc.vreg.ra8_vreg_mask_lvo0e, soc.vreg.ra8_vreg_lvocr().*);
    try std.testing.expectEqual(@as(u8, 0xA5), soc.vreg.ra8_vreg_dcdcctl().*);
    try std.testing.expectEqual(@as(u8, 0x5A), soc.vreg.ra8_vreg_vccsel().*);
}

test "vreg init rejects null cfg and out-of-range fields" {
    prep();
    try std.testing.expectEqual(err_mod.null_ptr, hal.abi.ra8_vreg_init(null));

    var cfg = makeCfgDcdc();
    cfg.vccsel = t_vccsel_over;
    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_init(&cfg));

    cfg = makeCfgDcdc();
    cfg.mode = t_mode_over;
    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_init(&cfg));

    cfg = makeCfgDcdc();
    cfg.ocp = t_ocp_over;
    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_init(&cfg));

    cfg = makeCfgLdo();
    cfg.lv_profile = t_ocp_over;
    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_init(&cfg));
}

test "vreg legacy DCDCCTL/VCCSEL mutators validate args then return not_supported" {
    prep();
    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_set_mode(0xAA));
    try std.testing.expectEqual(err_mod.not_supported, hal.abi.ra8_vreg_set_mode(ra8_vreg_mode_dcdc));
    try std.testing.expectEqual(err_mod.not_supported, hal.abi.ra8_vreg_set_mode(ra8_vreg_mode_ldo));

    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_set_vccsel(0x10));
    try std.testing.expectEqual(err_mod.not_supported, hal.abi.ra8_vreg_set_vccsel(soc.vreg.ra8_vreg_vccsel_3v0_to_3v6));

    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_set_ocp(0xAA));
    try std.testing.expectEqual(err_mod.not_supported, hal.abi.ra8_vreg_set_ocp(ra8_vreg_ocp_high));

    try std.testing.expectEqual(err_mod.not_supported, hal.abi.ra8_vreg_set_fast_startup(true));
    try std.testing.expectEqual(err_mod.not_supported, hal.abi.ra8_vreg_set_ldo_boost(true));

    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_clear_status(0x0C));
    try std.testing.expectEqual(err_mod.not_supported, hal.abi.ra8_vreg_clear_status(soc.vreg.ra8_vreg_mask_ocpen));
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

test "vreg get_status decodes LVOCR without reading legacy DCDC registers" {
    prep();
    const cfg = makeCfgLdo();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));
    // Non-zero garbage in legacy offsets must never bleed into status.
    soc.vreg.ra8_vreg_dcdcctl().* = 0x53;
    soc.vreg.ra8_vreg_vccsel().* = 0x02;

    var st: Ra8VregStatus = .{};
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_get_status(&st));
    try std.testing.expectEqual(@as(u8, 0), st.dcdcctl);
    try std.testing.expectEqual(@as(u8, 0), st.vccsel);
    try std.testing.expectEqual(soc.vreg.ra8_vreg_mask_lvo0e, st.lvocr);
    try std.testing.expectEqual(ra8_vreg_mode_ldo, st.mode);
    try std.testing.expectEqual(ra8_vreg_lv_p0, st.lv_profile);
    try std.testing.expectEqual(ra8_vreg_ocp_off, st.ocp);
    try std.testing.expect(!st.dcdc_ready);

    try std.testing.expectEqual(err_mod.null_ptr, hal.abi.ra8_vreg_get_status(null));
}

test "vreg enter/exit standby restores LVOCR cleanly and validates variant" {
    prep();
    const cfg = makeCfgLdo();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(err_mod.invalid_arg, hal.abi.ra8_vreg_enter_standby(0x55));

    var v: u8 = ra8_vreg_standby_software;
    while (v <= ra8_vreg_standby_battery_backup) : (v += 1) {
        try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_enter_standby(v));
    }
    soc.vreg.ra8_vreg_lvocr().* = 0;
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_exit_stop());
    try std.testing.expectEqual(soc.vreg.ra8_vreg_mask_lvo0e, soc.vreg.ra8_vreg_lvocr().*);
}

test "vreg reset and deinit clear LVOCR and cached state" {
    prep();
    const cfg = makeCfgLdo();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_reset());
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_lvocr().*);
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_exit_stop());
    try std.testing.expectEqual(@as(u8, 0), soc.vreg.ra8_vreg_lvocr().*);
}

test "vreg attach + dispatch reports LVOCR" {
    prep();
    const cfg = makeCfgLdo();
    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_init(&cfg));

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_attach_handler(stubVregCb, @ptrFromInt(0xCAFE)));
    hal.abi.ra8_vreg_dispatch();
    try std.testing.expectEqual(@as(u32, 1), vreg_cb_count);
    try std.testing.expectEqual(soc.vreg.ra8_vreg_mask_lvo0e, vreg_cb_last_word);

    try std.testing.expectEqual(err_mod.ok, hal.abi.ra8_vreg_attach_handler(null, null));
    hal.abi.ra8_vreg_dispatch();
    try std.testing.expectEqual(@as(u32, 1), vreg_cb_count);
}

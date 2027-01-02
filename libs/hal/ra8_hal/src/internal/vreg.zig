//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Internal voltage regulator (RA8FW-788):
//! cfg validation, LDO/DCDC switch sequences, LVOCR profile and status
//! decode. Register access goes through a duck-typed `hw` with
//! read(off) u8 and write(off, u8). The HAL export is in vreg.zig.

const std = @import("std");

pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_not_supported: u16 = 0x107;
pub const err_null_ptr: u16 = 0x504;

/// RA8D2/RA8P1 silicon does not expose runtime SYSC.DCDCCTL/VCCSEL registers;
/// DCDC vs Ext VDD is configured via OFS2.DCDCEN and runtime control is
/// limited to SYSC.LVOCR (`0x4001_EAB0`).
pub const has_runtime_dcdc_regs: bool = false;
/// OFS2.DCDCEN (bit 0): 0 = internal DCDC enabled, 1 = external VDD / LDO.
pub const ofs2_dcdcen_mask: u32 = 1 << 0;

pub fn ofs2DcdcEnabled(ofs2_word: u32) bool {
    return (ofs2_word & ofs2_dcdcen_mask) == 0;
}

pub const off_dcdcctl: u16 = 0x440;
pub const off_vccsel: u16 = 0x441;
pub const off_lvocr: u16 = 0xAB0;

pub const dcdcon: u8 = 0x01;
pub const ocpen: u8 = 0x02;
pub const stopza: u8 = 0x10;
pub const lcboost: u8 = 0x20;
pub const fst: u8 = 0x40;
pub const pd: u8 = 0x80;
pub const dcdcctl_all: u8 = 0xF3;

pub const step_lp_vref: u8 = 0x10;
pub const step_dcdc_on: u8 = 0x11;
const step_with_ocp: u8 = 0x13;
const step_fast_on: u8 = 0x53;

pub const vccsel_mask: u8 = 3;
pub const vccsel_max: u8 = 2;
pub const lvo0e: u8 = 0x01;
pub const lvo1e: u8 = 0x02;
pub const lvo_all: u8 = 0x03;

pub const mode_ldo: u8 = 0;
pub const mode_dcdc: u8 = 1;
const lv_off: u8 = 0;
const lv_p0: u8 = 1;
pub const lv_p1: u8 = 2;
pub const ocp_off: u8 = 0;
const ocp_normal: u8 = 1;
pub const ocp_high: u8 = 3;
pub const standby_software: u8 = 0;
pub const standby_max: u8 = 4;

/// Mirror of ra8_vreg_cfg_t.
pub const Cfg = extern struct {
    mode: u8 = 0,
    vccsel: u8 = 0,
    ocp: u8 = 0,
    fast_startup: bool = false,
    ldo_boost: bool = false,
    lv_profile: u8 = 0,
};

/// Mirror of ra8_vreg_status_t.
pub const Status = extern struct {
    dcdcctl: u8 = 0,
    vccsel: u8 = 0,
    lvocr: u8 = 0,
    mode: u8 = 0,
    vccsel_dec: u8 = 0,
    lv_profile: u8 = 0,
    ocp: u8 = 0,
    dcdc_ready: bool = false,
    fast_startup: bool = false,
    ldo_boost: bool = false,
    io_buf_on: bool = false,
};

comptime {
    std.debug.assert(@sizeOf(Cfg) == 6);
    std.debug.assert(@offsetOf(Cfg, "lv_profile") == 5);
    std.debug.assert(@sizeOf(Status) == 11);
    std.debug.assert(@offsetOf(Status, "io_buf_on") == 10);
}

/// The C s_state.
pub const State = struct {
    dcdcctl: u8 = 0,
    vccsel: u8 = 0,
    lvocr: u8 = 0,
    ocp: u8 = ocp_off,
    lv_profile: u8 = lv_off,
    last_standby: u8 = standby_software,
    initialized: bool = false,
    fast_startup: bool = false,
    ldo_boost: bool = false,
};

pub fn validate(cfg: *const Cfg) ?u16 {
    if (cfg.mode > mode_dcdc or cfg.vccsel > vccsel_max) return err_invalid_arg;
    if (cfg.ocp > ocp_high or cfg.lv_profile > lv_p1) return err_invalid_arg;
    return null;
}

pub fn lvocrOf(profile: u8) u8 {
    if (profile == lv_p0) return lvo0e;
    if (profile == lv_p1) return lvo1e;
    return 0;
}

fn profileOf(lvocr: u8) u8 {
    const bits = lvocr & lvo_all;
    if (bits == lvo0e) return lv_p0;
    if (bits == lvo1e) return lv_p1;
    return lv_off;
}

/// Hardware only reports OCPEN; the level comes from the cache.
fn ocpOf(dcdcctl: u8, cached: u8) u8 {
    if (dcdcctl & ocpen == 0) return ocp_off;
    return if (cached == ocp_off) ocp_normal else cached;
}

pub fn packLdo(cfg: *const Cfg) u8 {
    var v: u8 = 0;
    if (cfg.ocp != ocp_off) v |= ocpen;
    if (cfg.fast_startup) v |= fst;
    if (cfg.ldo_boost) v |= lcboost;
    return v;
}

pub fn setBit(cur: u8, mask: u8, on: bool) u8 {
    return if (on) cur | mask else cur & ~mask;
}

pub fn decode(dcdcctl: u8, vccsel: u8, lvocr: u8, cached_ocp: u8) Status {
    return .{
        .dcdcctl = dcdcctl,
        .vccsel = vccsel,
        .lvocr = lvocr,
        .mode = if (dcdcctl & dcdcon != 0) mode_dcdc else mode_ldo,
        .vccsel_dec = vccsel & vccsel_mask,
        .lv_profile = profileOf(lvocr),
        .ocp = ocpOf(dcdcctl, cached_ocp),
        .dcdc_ready = dcdcctl & dcdcon != 0 and dcdcctl & pd == 0,
        .fast_startup = dcdcctl & fst != 0,
        .ldo_boost = dcdcctl & lcboost != 0,
        .io_buf_on = dcdcctl & stopza != 0,
    };
}

/// LDO -> DCDC: STOPZA, PD clear, then fast or staged steps.
/// Returns the value to cache as DCDCCTL.
pub fn enableDcdc(hw: anytype, fast: bool) u8 {
    var cur = hw.read(off_dcdcctl);
    cur |= stopza;
    hw.write(off_dcdcctl, cur);
    cur &= ~pd;
    hw.write(off_dcdcctl, cur);
    if (fast) {
        hw.write(off_dcdcctl, step_fast_on);
        return step_fast_on;
    }
    hw.write(off_dcdcctl, step_lp_vref);
    hw.write(off_dcdcctl, step_dcdc_on);
    hw.write(off_dcdcctl, step_with_ocp);
    return step_with_ocp;
}

/// DCDC -> LDO with everything off, optionally keeping LCBOOST.
pub fn disableDcdc(hw: anytype, keep_lcboost: bool) void {
    hw.write(off_dcdcctl, if (keep_lcboost) lcboost else 0);
}

const test_sut = @This();

/// Fake register block that records every DCDCCTL write.
const Fake = struct {
    dcdcctl: u8 = 0,
    log: [8]u8 = undefined,
    n: usize = 0,

    pub fn read(f: *Fake, off: u16) u8 {
        std.debug.assert(off == test_sut.off_dcdcctl);
        return f.dcdcctl;
    }
    pub fn write(f: *Fake, off: u16, value: u8) void {
        std.debug.assert(off == test_sut.off_dcdcctl);
        f.dcdcctl = value;
        f.log[f.n] = value;
        f.n += 1;
    }
    fn writes(f: *const Fake) []const u8 {
        return f.log[0..f.n];
    }
};

test "staged DCDC enable writes STOPZA, PD clear, then 0x10 0x11 0x13" {
    var f = Fake{ .dcdcctl = 0x80 };
    try std.testing.expectEqual(test_sut.step_with_ocp, test_sut.enableDcdc(&f, false));
    try std.testing.expectEqualSlices(u8, &.{ 0x90, 0x10, 0x10, 0x11, 0x13 }, f.writes());
}

test "fast DCDC enable ends at 0x53" {
    var f = Fake{ .dcdcctl = 0x20 };
    try std.testing.expectEqual(test_sut.step_fast_on, test_sut.enableDcdc(&f, true));
    try std.testing.expectEqualSlices(u8, &.{ 0x30, 0x30, 0x53 }, f.writes());
}

test "disable writes 0 or LCBOOST" {
    var f = Fake{ .dcdcctl = 0x13 };
    test_sut.disableDcdc(&f, true);
    test_sut.disableDcdc(&f, false);
    try std.testing.expectEqualSlices(u8, &.{ 0x20, 0x00 }, f.writes());
}

test "validate rejects each out-of-range field" {
    const good = test_sut.Cfg{ .mode = 1, .vccsel = 2, .ocp = 3, .fast_startup = false, .ldo_boost = false, .lv_profile = 2 };
    try std.testing.expectEqual(@as(?u16, null), test_sut.validate(&good));
    var c = good;
    c.mode = 2;
    try std.testing.expectEqual(@as(?u16, test_sut.err_invalid_arg), test_sut.validate(&c));
    c = good;
    c.vccsel = 3;
    try std.testing.expectEqual(@as(?u16, test_sut.err_invalid_arg), test_sut.validate(&c));
    c = good;
    c.ocp = 4;
    try std.testing.expectEqual(@as(?u16, test_sut.err_invalid_arg), test_sut.validate(&c));
    c = good;
    c.lv_profile = 3;
    try std.testing.expectEqual(@as(?u16, test_sut.err_invalid_arg), test_sut.validate(&c));
}

test "LVOCR profile encode and decode" {
    try std.testing.expectEqual(@as(u8, 0x01), test_sut.lvocrOf(test_sut.lv_p0));
    try std.testing.expectEqual(@as(u8, 0x02), test_sut.lvocrOf(test_sut.lv_p1));
    try std.testing.expectEqual(@as(u8, 0), test_sut.lvocrOf(test_sut.lv_off));
    try std.testing.expectEqual(test_sut.lv_p1, test_sut.profileOf(0xFE));
    try std.testing.expectEqual(test_sut.lv_off, test_sut.profileOf(0x03));
}

test "packLdo and OCP decode with the cached level" {
    const c = test_sut.Cfg{ .mode = 0, .vccsel = 0, .ocp = 2, .fast_startup = true, .ldo_boost = true, .lv_profile = 0 };
    try std.testing.expectEqual(@as(u8, 0x62), test_sut.packLdo(&c));
    try std.testing.expectEqual(test_sut.ocp_off, test_sut.ocpOf(0x11, 2));
    try std.testing.expectEqual(@as(u8, 2), test_sut.ocpOf(0x13, 2));
    try std.testing.expectEqual(test_sut.ocp_normal, test_sut.ocpOf(0x13, test_sut.ocp_off));
}

test "decode reads mode, ready and flag bits" {
    const s = test_sut.decode(0x53, 0x06, 0x01, test_sut.ocp_off);
    try std.testing.expectEqual(test_sut.mode_dcdc, s.mode);
    try std.testing.expectEqual(@as(u8, 2), s.vccsel_dec);
    try std.testing.expectEqual(test_sut.lv_p0, s.lv_profile);
    try std.testing.expect(s.dcdc_ready and s.fast_startup and s.io_buf_on and !s.ldo_boost);
    const off = test_sut.decode(0x81, 0, 0, test_sut.ocp_off);
    try std.testing.expect(!off.dcdc_ready);
}

test "RA8D2/P1 VREG contract has no runtime DCDC regs and decodes OFS2.DCDCEN" {
    try std.testing.expect(!test_sut.has_runtime_dcdc_regs);
    try std.testing.expect(test_sut.ofs2DcdcEnabled(0xFFFF_FFFE));
    try std.testing.expect(!test_sut.ofs2DcdcEnabled(0xFFFF_FFFF));
    const st = test_sut.decode(0, 0, test_sut.lvo0e, test_sut.ocp_off);
    try std.testing.expectEqual(test_sut.mode_ldo, st.mode);
    try std.testing.expectEqual(test_sut.lv_p0, st.lv_profile);
    try std.testing.expect(!st.dcdc_ready);
}

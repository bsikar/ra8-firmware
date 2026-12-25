//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MIPI D-PHY controller logic (HUM Ch 64). Pure state/register orchestration
//! parameterized over `hw`; HAL export exports live in `mipi_phy.zig`.

const common = struct {
    pub const k_ra8_ok: u16 = 0;
    pub const k_ra8_err_invalid_arg: u16 = 0x103;
    pub const k_ra8_err_invalid_state: u16 = 0x104;
    pub const k_ra8_err_invalid_size: u16 = 0x105;
    pub const k_ra8_err_not_supported: u16 = 0x107;
    pub const k_ra8_err_hw_timeout: u16 = 0x203;
    pub const k_ra8_err_validation_failed: u16 = 0x501;
    pub const k_ra8_err_null_ptr: u16 = 0x504;
};
pub const timing = @import("mipi_phy_timing.zig");

pub const base_addr: usize = 0x4034_6C00;
pub const mstp_base: usize = 0x4020_3000;
pub const off_mstpcrc: usize = 0x08;

const off_refcr: usize = 0x000;
pub const off_plfcr: usize = 0x004;
pub const off_plocr: usize = 0x008;
pub const off_esccr: usize = 0x00C;
pub const off_pwrcr: usize = 0x010;
pub const off_sfr: usize = 0x01C;
pub const off_ocr: usize = 0x020;
pub const off_tim1: usize = 0x024;
pub const off_tim2: usize = 0x028;
pub const off_tim3: usize = 0x02C;
pub const off_tim4: usize = 0x030;
pub const off_tim5: usize = 0x034;
pub const off_tim6: usize = 0x038;
pub const off_mdc: usize = 0x048;

pub const mode_csi_device: u8 = 0;
pub const mode_dsi_host: u8 = 1;

pub const lane_count_1: u8 = 1;
pub const lane_count_2: u8 = 2;
pub const lane_count_3: u8 = 3;
pub const lane_count_4: u8 = 4;

pub const lane_clk: u8 = 0;
pub const lane_d0: u8 = 1;
const lane_d1: u8 = 2;
const lane_d2: u8 = 3;
pub const lane_d3: u8 = 4;

pub const clk_noncontinuous: u8 = 0;
pub const clk_continuous: u8 = 1;
pub const eotp_disabled: u8 = 0;
pub const eotp_enabled: u8 = 1;

pub const event_ldo_ready: u8 = 0;
pub const event_ldo_lost: u8 = 1;
pub const event_pll_locked: u8 = 2;
pub const event_pll_lost: u8 = 3;
pub const event_status_chg: u8 = 4;

pub const pwrcr_pwrsen: u32 = 0x1;
pub const plocr_pllstp: u32 = 0x1;
pub const ocr_dphyen: u32 = 0x1;
pub const sfr_pwrsf: u32 = 0x001;
pub const sfr_pllsf: u32 = 0x100;
pub const sfr_ready_mask: u32 = 0x101;
pub const mdc_hosten: u32 = 0x1;
pub const refcr_rfreq_mask: u32 = 0xFF;
pub const refcr_rfreq_bias: u32 = 1;
pub const esccr_escdiv_mask: u32 = 0x1F;

pub const pclka_min_mhz: u8 = 40;
pub const pclka_max_mhz: u8 = 125;
pub const escdiv_max: u8 = 31;
pub const nmul_min: u16 = 40;
pub const nmul_max: u16 = 375;
pub const spin_budget: u32 = 4096;
pub const mosc_min_mhz: u8 = 8;
pub const mosc_max_mhz: u8 = 48;

pub const mstpc_bit_dsi: u5 = 10;
pub const mstpc_bit_csi: u5 = 17;
pub const lane_mask_default: u8 = (1 << 0) | (1 << 1) | (1 << 2);

pub const EventFn = *const fn (ctx: ?*anyopaque, event: u8, sfr: u32) callconv(.c) void;

pub const Config = extern struct {
    mode: u8,
    pclka_mhz: u8,
    line_rate_mbps: u16,
    lane_count: u8,
    clk_mode: u8,
    eotp: u8,
    pll: timing.Pll,
    escdiv: u8,
    p_timing: ?*const timing.Timing,
};

pub const State = struct {
    fn_cb: ?EventFn = null,
    ctx: ?*anyopaque = null,
    last_sfr: u32 = 0,
    lane_count: u8 = lane_count_2,
    lane_enable_mask: u8 = lane_mask_default,
    clk_mode: u8 = clk_noncontinuous,
    eotp: u8 = eotp_disabled,
};

pub fn writeTiming(hw: anytype, t: *const timing.Timing) void {
    hw.write32(off_tim1, t.tinit & 0x0007_FFFF);
    hw.write32(off_tim2, (@as(u32, t.tclkmiss) << 16) | (@as(u32, t.tclksett) << 8) | t.tclkprep);
    hw.write32(off_tim3, (@as(u32, t.thssett) << 8) | t.thsprep);
    hw.write32(off_tim4, (@as(u32, t.tclktrl) << 24) | (@as(u32, t.tclkpost) << 16) | (@as(u32, t.tclkpre) << 8) | t.tclkzero);
    hw.write32(off_tim5, (@as(u32, t.thsexit) << 16) | (@as(u32, t.thstrl) << 8) | t.thszero);
    hw.write32(off_tim6, t.tlpx);
}

fn packPlfcr(pll: *const timing.Pll) u32 {
    return ((@as(u32, pll.idiv) & 0x003) << 0) |
        ((@as(u32, pll.nfmul) & 0x003) << 8) |
        ((@as(u32, pll.pmul) & 0x003) << 12) |
        ((@as(u32, pll.nmul_int) & 0x1FF) << 16);
}

fn validatePll(pll: *const timing.Pll) u16 {
    if (pll.nmul_int < nmul_min or pll.nmul_int > nmul_max) return common.k_ra8_err_invalid_arg;
    return common.k_ra8_ok;
}

fn validateInitCfg(cfg_opt: ?*const Config) u16 {
    const cfg = cfg_opt orelse return common.k_ra8_err_null_ptr;
    if (cfg.p_timing == null) return common.k_ra8_err_null_ptr;
    if (cfg.pclka_mhz < pclka_min_mhz or cfg.pclka_mhz > pclka_max_mhz) return common.k_ra8_err_invalid_arg;
    if (cfg.line_rate_mbps < timing.line_rate_min_mbps or cfg.line_rate_mbps > timing.line_rate_max_mbps) {
        return common.k_ra8_err_invalid_arg;
    }
    if (cfg.escdiv > escdiv_max) return common.k_ra8_err_invalid_arg;
    if (cfg.lane_count != lane_count_1 and cfg.lane_count != lane_count_2) {
        return if (cfg.lane_count == lane_count_3 or cfg.lane_count == lane_count_4)
            common.k_ra8_err_not_supported
        else
            common.k_ra8_err_invalid_arg;
    }
    if (cfg.mode == mode_dsi_host) return validatePll(&cfg.pll);
    return common.k_ra8_ok;
}

fn waitSet(hw: anytype, mask: u32) u16 {
    var i: u32 = 0;
    while (i < spin_budget) : (i += 1) {
        if ((hw.read32(off_sfr) & mask) == mask) return common.k_ra8_ok;
    }
    return common.k_ra8_err_hw_timeout;
}

pub fn init(hw: anytype, s: *State, cfg_opt: ?*const Config) u16 {
    const v_err = validateInitCfg(cfg_opt);
    if (v_err != common.k_ra8_ok) {
        hw.logErr("init: bad cfg", v_err);
        return v_err;
    }
    const cfg = cfg_opt orelse return common.k_ra8_err_null_ptr;
    const timing_cfg = cfg.p_timing orelse return common.k_ra8_err_null_ptr;
    hw.unstopMstp(cfg.mode);
    hw.write32(off_mdc, if (cfg.mode == mode_dsi_host) mdc_hosten else 0);
    hw.write32(off_refcr, (@as(u32, cfg.pclka_mhz) - refcr_rfreq_bias) & refcr_rfreq_mask);
    hw.write32(off_pwrcr, pwrcr_pwrsen);
    const pwr_err = waitSet(hw, sfr_pwrsf);
    if (pwr_err != common.k_ra8_ok) {
        hw.logErr("init: LDO did not stabilise", pwr_err);
        return pwr_err;
    }
    if (cfg.mode == mode_dsi_host) {
        hw.write32(off_plfcr, packPlfcr(&cfg.pll));
        hw.write32(off_esccr, @as(u32, cfg.escdiv) & esccr_escdiv_mask);
        hw.write32(off_plocr, 0);
        const m_err = waitSet(hw, sfr_pllsf);
        if (m_err != common.k_ra8_ok) {
            hw.logErr("init: PLL did not lock", m_err);
            return m_err;
        }
    } else {
        hw.write32(off_plfcr, 0);
        hw.write32(off_esccr, 0);
        hw.write32(off_plocr, 0);
    }
    writeTiming(hw, timing_cfg);
    hw.write32(off_ocr, ocr_dphyen);
    s.lane_count = cfg.lane_count;
    s.lane_enable_mask = lane_mask_default;
    s.clk_mode = cfg.clk_mode;
    s.eotp = cfg.eotp;
    s.last_sfr = hw.read32(off_sfr);
    hw.logInfo("mipi_phy_init done");
    return common.k_ra8_ok;
}

pub fn deinit(hw: anytype) u16 {
    hw.write32(off_ocr, 0);
    hw.write32(off_plocr, plocr_pllstp);
    hw.write32(off_pwrcr, 0);
    hw.logInfo("mipi_phy_deinit done");
    return common.k_ra8_ok;
}

pub fn reset(hw: anytype, s: *State) u16 {
    hw.write32(off_ocr, 0);
    hw.write32(off_plocr, plocr_pllstp);
    hw.write32(off_pwrcr, 0);
    hw.write32(off_plfcr, 0);
    hw.write32(off_esccr, 0);
    hw.write32(off_refcr, 0);
    hw.write32(off_mdc, 0);
    hw.write32(off_tim1, 0);
    hw.write32(off_tim2, 0);
    hw.write32(off_tim3, 0);
    hw.write32(off_tim4, 0);
    hw.write32(off_tim5, 0);
    hw.write32(off_tim6, 0);
    s.last_sfr = 0;
    return common.k_ra8_ok;
}

pub fn dispatch(hw: anytype, s: *State) void {
    const sfr = hw.read32(off_sfr);
    const prev = s.last_sfr;
    s.last_sfr = sfr;
    const fn_cb = s.fn_cb orelse return;
    const pwr_now = sfr & sfr_pwrsf;
    const pwr_prev = prev & sfr_pwrsf;
    const pll_now = sfr & sfr_pllsf;
    const pll_prev = prev & sfr_pllsf;
    if (pwr_now != 0 and pwr_prev == 0) {
        fn_cb(s.ctx, event_ldo_ready, sfr);
    } else if (pwr_now == 0 and pwr_prev != 0) {
        fn_cb(s.ctx, event_ldo_lost, sfr);
    } else if (pll_now != 0 and pll_prev == 0) {
        fn_cb(s.ctx, event_pll_locked, sfr);
    } else if (pll_now == 0 and pll_prev != 0) {
        fn_cb(s.ctx, event_pll_lost, sfr);
    } else {
        fn_cb(s.ctx, event_status_chg, sfr);
    }
}

pub fn setLaneSpeed(hw: anytype, pll_opt: ?*const timing.Pll) u16 {
    const pll = pll_opt orelse {
        hw.logNull("pll must not be nullptr");
        return common.k_ra8_err_null_ptr;
    };
    const v_err = validatePll(pll);
    if (v_err != common.k_ra8_ok) {
        hw.logErr("set_lane_speed: pll out of range", v_err);
        return v_err;
    }
    hw.write32(off_plocr, plocr_pllstp);
    hw.write32(off_plfcr, packPlfcr(pll));
    hw.write32(off_plocr, 0);
    return waitSet(hw, sfr_pllsf);
}

pub fn setLaneCount(s: *State, count: u8) u16 {
    if (count == lane_count_3 or count == lane_count_4) return common.k_ra8_err_not_supported;
    if (count != lane_count_1 and count != lane_count_2) return common.k_ra8_err_invalid_arg;
    s.lane_count = count;
    if (count == lane_count_1) {
        s.lane_enable_mask &= ~@as(u8, 1 << 2);
    } else {
        s.lane_enable_mask |= @as(u8, 1 << 2);
    }
    return common.k_ra8_ok;
}

pub fn setLaneEnable(s: *State, lane: u8, enable: bool) u16 {
    if (lane == lane_d2 or lane == lane_d3) return common.k_ra8_err_not_supported;
    const bit: u3 = switch (lane) {
        lane_clk => 0,
        lane_d0 => 1,
        lane_d1 => blk: {
            if (enable and s.lane_count == lane_count_1) return common.k_ra8_err_invalid_arg;
            break :blk 2;
        },
        else => return common.k_ra8_err_invalid_arg,
    };
    if (enable) s.lane_enable_mask |= @as(u8, 1) << bit else s.lane_enable_mask &= ~(@as(u8, 1) << bit);
    return common.k_ra8_ok;
}

pub fn isLaneEnabled(s: *const State, lane: u8) bool {
    const bit: u3 = switch (lane) {
        lane_clk => 0,
        lane_d0 => 1,
        lane_d1 => 2,
        else => return false,
    };
    return (s.lane_enable_mask & (@as(u8, 1) << bit)) != 0;
}

pub fn validatePllBand(hw: anytype, pll_opt: ?*const timing.Pll, mosc_mhz: u8) u16 {
    const pll = pll_opt orelse {
        hw.logNull("validate_pll_band: pll must not be nullptr");
        return common.k_ra8_err_null_ptr;
    };
    if (mosc_mhz < mosc_min_mhz or mosc_mhz > mosc_max_mhz) return common.k_ra8_err_invalid_arg;
    const n_err = validatePll(pll);
    if (n_err != common.k_ra8_ok) {
        hw.logErr("validate_pll_band: NMUL out of range", n_err);
        return n_err;
    }
    const f_mhz = timing.computeFreq(pll, mosc_mhz);
    const bounds: struct { lo: u16, hi: u16 } = switch (pll.pmul) {
        0 => .{ .lo = 960, .hi = 1440 },
        1 => .{ .lo = 480, .hi = 1440 },
        2 => .{ .lo = 240, .hi = 750 },
        3 => .{ .lo = 120, .hi = 375 },
        else => return common.k_ra8_err_invalid_arg,
    };
    return if (f_mhz < bounds.lo or f_mhz > bounds.hi) common.k_ra8_err_invalid_arg else common.k_ra8_ok;
}

pub fn setPclkaFreq(hw: anytype, mhz: u8) u16 {
    if (mhz < pclka_min_mhz or mhz > pclka_max_mhz) return common.k_ra8_err_invalid_arg;
    hw.write32(off_refcr, (@as(u32, mhz) - refcr_rfreq_bias) & refcr_rfreq_mask);
    return common.k_ra8_ok;
}

pub fn setEscapeDivisor(hw: anytype, escdiv: u8) u16 {
    if (escdiv > escdiv_max) return common.k_ra8_err_invalid_arg;
    hw.write32(off_plocr, plocr_pllstp);
    hw.write32(off_esccr, @as(u32, escdiv) & esccr_escdiv_mask);
    hw.write32(off_plocr, 0);
    return waitSet(hw, sfr_pllsf);
}

pub fn waitReady(hw: anytype) u16 {
    return waitSet(hw, sfr_ready_mask);
}

pub fn ldoEnable(hw: anytype) u16 {
    hw.write32(off_pwrcr, pwrcr_pwrsen);
    return waitSet(hw, sfr_pwrsf);
}

pub fn pllStart(hw: anytype) u16 {
    hw.write32(off_plocr, 0);
    return waitSet(hw, sfr_pllsf);
}

const std = @import("std");
const phy = @This();

const MockHw = struct {
    regs: [32]u32 = @splat(0),
    unstopped_mode: ?u8 = null,

    pub fn read32(self: *MockHw, off: usize) u32 {
        if (off == phy.off_sfr) return phy.sfr_ready_mask;
        return self.regs[off >> 2];
    }
    pub fn write32(self: *MockHw, off: usize, val: u32) void {
        self.regs[off >> 2] = val;
    }
    pub fn unstopMstp(self: *MockHw, mode: u8) void {
        self.unstopped_mode = mode;
    }
    pub fn logInfo(_: *MockHw, _: [*:0]const u8) void {}
    pub fn logNull(_: *MockHw, _: [*:0]const u8) void {}
    pub fn logErr(_: *MockHw, _: [*:0]const u8, _: u16) void {}
};

test "init programs DSI host registers and rejects bad lanes" {
    var hw = MockHw{};
    var s = phy.State{};
    const t: timing.Timing = .{
        .tinit = 0x1234,
        .tclkprep = 1,
        .tclksett = 2,
        .tclkmiss = 3,
        .thsprep = 4,
        .thssett = 5,
        .tclkzero = 6,
        .tclkpre = 7,
        .tclkpost = 8,
        .tclktrl = 9,
        .thszero = 10,
        .thstrl = 11,
        .thsexit = 12,
        .tlpx = 13,
    };
    const cfg: phy.Config = .{
        .mode = phy.mode_dsi_host,
        .pclka_mhz = 100,
        .line_rate_mbps = 400,
        .lane_count = 2,
        .clk_mode = phy.clk_continuous,
        .eotp = phy.eotp_enabled,
        .pll = .{ .idiv = 0, .pmul = 1, .nfmul = 0, .nmul_int = 80 },
        .escdiv = 5,
        .p_timing = &t,
    };
    try std.testing.expectEqual(@as(u16, 0), phy.init(&hw, &s, &cfg));
    try std.testing.expectEqual(@as(?u8, phy.mode_dsi_host), hw.unstopped_mode);
    try std.testing.expectEqual(phy.ocr_dphyen, hw.regs[phy.off_ocr >> 2]);
    try std.testing.expectEqual(@as(u32, 99), hw.regs[phy.off_refcr >> 2]);

    var bad = cfg;
    bad.lane_count = 4;
    try std.testing.expectEqual(@as(u16, 0x107), phy.init(&hw, &s, &bad));
}

test "lane count and enable state track constraints" {
    var s = phy.State{};
    try std.testing.expectEqual(@as(u16, 0), phy.setLaneCount(&s, 1));
    try std.testing.expect(!phy.isLaneEnabled(&s, phy.lane_d1));
    try std.testing.expectEqual(@as(u16, 0x103), phy.setLaneEnable(&s, phy.lane_d1, true));
    try std.testing.expectEqual(@as(u16, 0x107), phy.setLaneEnable(&s, phy.lane_d2, true));
}

test "init rejects null cfg and null timing pointer cleanly" {
    var hw = MockHw{};
    var s = phy.State{};
    try std.testing.expectEqual(common.k_ra8_err_null_ptr, phy.init(&hw, &s, null));
    const bad_cfg: phy.Config = .{
        .mode = phy.mode_dsi_host,
        .pclka_mhz = 100,
        .line_rate_mbps = 400,
        .lane_count = 2,
        .clk_mode = phy.clk_continuous,
        .eotp = phy.eotp_enabled,
        .pll = .{ .idiv = 0, .pmul = 1, .nfmul = 0, .nmul_int = 80 },
        .escdiv = 5,
        .p_timing = null,
    };
    try std.testing.expectEqual(common.k_ra8_err_null_ptr, phy.init(&hw, &s, &bad_cfg));
}

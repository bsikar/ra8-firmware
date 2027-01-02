//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the MIPI D-PHY bring-up, status and dispatch surface.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const t_nmul_valid: u16 = 100;
const t_nmul_over: u16 = 300;
const t_event_none: u8 = 0xFF;

const test_mipi_phy_pclka_mhz: u8 = 100;
const test_mipi_phy_escdiv: u8 = 4;
const test_mipi_phy_pclka_lo: u8 = 39;
const test_mipi_phy_pclka_hi: u8 = 126;
const test_mipi_phy_escdiv_bad: u8 = 32;

const test_mipi_phy_nmul_int: u16 = 100;
const test_mipi_phy_nmul_bad_lo: u16 = 39;
const test_mipi_phy_nmul_bad_hi: u16 = 376;
const test_mipi_phy_rate_mbps: u16 = 250;
const test_mipi_phy_rate_lo: u16 = 79;
const test_mipi_phy_rate_hi: u16 = 721;

var phy_cb_count: u32 = 0;
var phy_cb_last_sfr: u32 = 0;
var phy_cb_last_ctx: ?*anyopaque = null;
var phy_cb_last_event: u8 = t_event_none;

fn stubPhyCb(ctx: ?*anyopaque, event: ht.Ra8MipiPhyEvent, sfr: u32) void {
    phy_cb_count += 1;
    phy_cb_last_sfr = sfr;
    phy_cb_last_ctx = ctx;
    phy_cb_last_event = @intCast(event);
}

fn prepFixture() void {
    mocks.ra8_fake_mmap_reset();
    phy_cb_count = 0;
    phy_cb_last_sfr = 0;
    phy_cb_last_ctx = null;
    phy_cb_last_event = t_event_none;
    soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_sfr).* =
        @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pwrsf) | @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pllsf);
    _ = hal.mipi_phy.attachHandler(null, null);
    _ = hal.mipi_phy.reset();
    soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_sfr).* =
        @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pwrsf) | @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pllsf);
}

fn makeTiming() ht.Ra8MipiPhyTiming {
    return .{
        .tinit = 0x000124F9,
        .tclkprep = 0x08,
        .tclksett = 0x00,
        .tclkmiss = 0x00,
        .thsprep = 0x0A,
        .thssett = 0x00,
        .tclkzero = 0x21,
        .tclkpre = 0x04,
        .tclkpost = 0x3A,
        .tclktrl = 0x08,
        .thszero = 0x0F,
        .thstrl = 0x09,
        .thsexit = 0x0E,
        .tlpx = 0x08,
    };
}

fn makePll() ht.Ra8MipiPhyPll {
    return .{
        .idiv = ht.ra8_mipi_phy_idiv_2,
        .pmul = ht.ra8_mipi_phy_pmul_1,
        .nfmul = ht.ra8_mipi_phy_nfmul_0_50,
        .nmul_int = test_mipi_phy_nmul_int,
    };
}

fn makeDsiCfg(tim: ?*const ht.Ra8MipiPhyTiming) ht.Ra8MipiPhyConfig {
    return .{
        .mode = ht.ra8_mipi_phy_mode_dsi_host,
        .pclka_mhz = test_mipi_phy_pclka_mhz,
        .line_rate_mbps = test_mipi_phy_rate_mbps,
        .lane_count = ht.ra8_mipi_phy_lane_count_2,
        .clk_mode = ht.ra8_mipi_phy_clk_noncontinuous,
        .eotp = ht.ra8_mipi_phy_eotp_disabled,
        .pll = makePll(),
        .escdiv = test_mipi_phy_escdiv,
        .p_timing = tim,
    };
}

fn makeCsiCfg(tim: ?*const ht.Ra8MipiPhyTiming) ht.Ra8MipiPhyConfig {
    return .{
        .mode = ht.ra8_mipi_phy_mode_csi_device,
        .pclka_mhz = test_mipi_phy_pclka_mhz,
        .line_rate_mbps = test_mipi_phy_rate_mbps,
        .lane_count = ht.ra8_mipi_phy_lane_count_2,
        .clk_mode = ht.ra8_mipi_phy_clk_noncontinuous,
        .eotp = ht.ra8_mipi_phy_eotp_disabled,
        .pll = makePll(),
        .escdiv = test_mipi_phy_escdiv,
        .p_timing = tim,
    };
}

test "mipi_phy init dsi host happy path" {
    prepFixture();

    const tim = makeTiming();
    const cfg = makeDsiCfg(&tim);

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.exitStop(&cfg));

    try std.testing.expectEqual(@as(u32, soc.mipi_phy.ra8_mipi_phy_mdc_hosten), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_mdc).*);
    try std.testing.expectEqual(
        @as(u32, test_mipi_phy_pclka_mhz) - @as(u32, soc.mipi_phy.ra8_mipi_phy_refcr_rfreq_bias),
        soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_refcr).*,
    );
    try std.testing.expectEqual(@as(u32, soc.mipi_phy.ra8_mipi_phy_pwrcr_pwrsen), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_pwrcr).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_plocr).*);
    try std.testing.expectEqual(@as(u32, test_mipi_phy_escdiv), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_esccr).*);
    try std.testing.expectEqual(@as(u32, soc.mipi_phy.ra8_mipi_phy_ocr_dphyen), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_ocr).*);
    try std.testing.expectEqual(tim.tinit, soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_tim1).*);
    try std.testing.expectEqual(@as(u32, tim.tlpx), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_tim6).*);
}

test "mipi_phy init csi device skips pll" {
    prepFixture();

    soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_sfr).* = soc.mipi_phy.ra8_mipi_phy_sfr_pwrsf;

    const tim = makeTiming();
    const cfg = makeCsiCfg(&tim);

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.exitStop(&cfg));
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_mdc).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_plfcr).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_esccr).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_plocr).*);
    try std.testing.expectEqual(@as(u32, soc.mipi_phy.ra8_mipi_phy_ocr_dphyen), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_ocr).*);
}

test "mipi_phy init rejects null cfg" {
    prepFixture();

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.mipi_phy.exitStop(null));
}

test "mipi_phy init rejects null timing" {
    prepFixture();

    const cfg = makeDsiCfg(null);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.mipi_phy.exitStop(&cfg));
}

test "mipi_phy init rejects pclka out of range" {
    prepFixture();

    const tim = makeTiming();
    var cfg = makeDsiCfg(&tim);

    cfg.pclka_mhz = test_mipi_phy_pclka_lo;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_phy.exitStop(&cfg));

    cfg.pclka_mhz = test_mipi_phy_pclka_hi;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_phy.exitStop(&cfg));
}

// MC/DC: `(line_rate_mbps < 80) || (line_rate_mbps > 720)`.
test "mipi_phy init rejects line rate out of range" {
    prepFixture();

    const tim = makeTiming();
    var cfg = makeDsiCfg(&tim);

    cfg.line_rate_mbps = test_mipi_phy_rate_lo;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_phy.exitStop(&cfg));

    cfg.line_rate_mbps = test_mipi_phy_rate_hi;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_phy.exitStop(&cfg));

    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_ocr).*);

    cfg.line_rate_mbps = test_mipi_phy_rate_mbps;
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.exitStop(&cfg));
}

test "mipi_phy init rejects bad escdiv" {
    prepFixture();

    const tim = makeTiming();
    var cfg = makeDsiCfg(&tim);
    cfg.escdiv = test_mipi_phy_escdiv_bad;

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_phy.exitStop(&cfg));
}

test "mipi_phy init rejects bad nmul" {
    prepFixture();

    const tim = makeTiming();
    var cfg = makeDsiCfg(&tim);

    cfg.pll.nmul_int = test_mipi_phy_nmul_bad_lo;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_phy.exitStop(&cfg));

    cfg.pll.nmul_int = test_mipi_phy_nmul_bad_hi;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_phy.exitStop(&cfg));
}

test "mipi_phy init rejects 3 / 4 lanes" {
    prepFixture();

    const tim = makeTiming();
    var cfg = makeDsiCfg(&tim);

    cfg.lane_count = ht.ra8_mipi_phy_lane_count_3;
    try std.testing.expectEqual(fw_core.err.not_supported, hal.mipi_phy.exitStop(&cfg));

    cfg.lane_count = ht.ra8_mipi_phy_lane_count_4;
    try std.testing.expectEqual(fw_core.err.not_supported, hal.mipi_phy.exitStop(&cfg));
}

test "mipi_phy init accepts 1 lane" {
    prepFixture();

    const tim = makeTiming();
    var cfg = makeDsiCfg(&tim);
    cfg.lane_count = ht.ra8_mipi_phy_lane_count_1;

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.exitStop(&cfg));
    try std.testing.expectEqual(ht.ra8_mipi_phy_lane_count_1, hal.mipi_phy.getLaneCount());
}

test "mipi_phy init reports LDO timeout" {
    mocks.ra8_fake_mmap_reset();

    const tim = makeTiming();
    const cfg = makeDsiCfg(&tim);

    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.mipi_phy.exitStop(&cfg));
}

test "mipi_phy init reports PLL timeout" {
    mocks.ra8_fake_mmap_reset();
    soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_sfr).* = soc.mipi_phy.ra8_mipi_phy_sfr_pwrsf;

    const tim = makeTiming();
    const cfg = makeDsiCfg(&tim);

    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.mipi_phy.exitStop(&cfg));
}

test "mipi_phy deinit clears enables" {
    prepFixture();

    const tim = makeTiming();
    const cfg = makeDsiCfg(&tim);
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.exitStop(&cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.deinit());

    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_ocr).*);
    try std.testing.expectEqual(@as(u32, soc.mipi_phy.ra8_mipi_phy_plocr_pllstp), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_plocr).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_pwrcr).*);
}

test "mipi_phy reset clears every register" {
    prepFixture();

    const tim = makeTiming();
    const cfg = makeDsiCfg(&tim);
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.exitStop(&cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.reset());

    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_ocr).*);
    try std.testing.expectEqual(@as(u32, soc.mipi_phy.ra8_mipi_phy_plocr_pllstp), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_plocr).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_pwrcr).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_plfcr).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_refcr).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_mdc).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_tim1).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_tim6).*);
}

test "mipi_phy recover_from_error re-runs init" {
    prepFixture();

    const tim = makeTiming();
    const cfg = makeDsiCfg(&tim);

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.exitStop(&cfg));
    soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_sfr).* =
        @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pwrsf) | @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pllsf);
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.recoverFromError(&cfg));
    try std.testing.expectEqual(@as(u32, soc.mipi_phy.ra8_mipi_phy_ocr_dphyen), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_ocr).*);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.mipi_phy.recoverFromError(null));
}

test "mipi_phy status get" {
    prepFixture();

    var mask: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.getStatus(&mask));
    try std.testing.expect((mask & @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pwrsf)) != 0);
    try std.testing.expect((mask & @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pllsf)) != 0);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.mipi_phy.getStatus(null));
}

test "mipi_phy is_pll_locked / is_ldo_stable / wait_ready" {
    prepFixture();

    try std.testing.expect(hal.mipi_phy.isLdoStable());
    try std.testing.expect(hal.mipi_phy.isPllLocked());
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.waitReady());

    soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_sfr).* = 0;
    try std.testing.expect(!hal.mipi_phy.isLdoStable());
    try std.testing.expect(!hal.mipi_phy.isPllLocked());
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.mipi_phy.waitReady());
}

test "mipi_phy attach + dispatch (status_chg)" {
    prepFixture();

    const ctx_ptr: ?*anyopaque = @ptrFromInt(0xCAFE);
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.attachHandler(stubPhyCb, ctx_ptr));

    hal.mipi_phy.dispatch();
    try std.testing.expectEqual(@as(u32, 1), phy_cb_count);

    hal.mipi_phy.dispatch();
    try std.testing.expectEqual(@as(u32, 2), phy_cb_count);
    try std.testing.expectEqual(@as(u8, ht.ra8_mipi_phy_event_status_chg), phy_cb_last_event);
    try std.testing.expectEqual(
        @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pwrsf) | @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pllsf),
        phy_cb_last_sfr,
    );
    try std.testing.expectEqual(ctx_ptr, phy_cb_last_ctx);

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.attachHandler(null, null));
    hal.mipi_phy.dispatch();
    try std.testing.expectEqual(@as(u32, 2), phy_cb_count);
}

test "mipi_phy dispatch decodes ldo / pll edges" {
    prepFixture();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.attachHandler(stubPhyCb, null));

    soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_sfr).* = 0;
    hal.mipi_phy.dispatch();

    soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_sfr).* = soc.mipi_phy.ra8_mipi_phy_sfr_pwrsf;
    hal.mipi_phy.dispatch();
    try std.testing.expectEqual(@as(u8, ht.ra8_mipi_phy_event_ldo_ready), phy_cb_last_event);

    soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_sfr).* =
        @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pwrsf) | @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pllsf);
    hal.mipi_phy.dispatch();
    try std.testing.expectEqual(@as(u8, ht.ra8_mipi_phy_event_pll_locked), phy_cb_last_event);

    soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_sfr).* = soc.mipi_phy.ra8_mipi_phy_sfr_pwrsf;
    hal.mipi_phy.dispatch();
    try std.testing.expectEqual(@as(u8, ht.ra8_mipi_phy_event_pll_lost), phy_cb_last_event);

    soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_sfr).* = 0;
    hal.mipi_phy.dispatch();
    try std.testing.expectEqual(@as(u8, ht.ra8_mipi_phy_event_ldo_lost), phy_cb_last_event);
}

test "mipi_phy power transition" {
    prepFixture();

    const tim = makeTiming();
    const cfg = makeDsiCfg(&tim);

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.exitStop(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.enterStop());
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_pwrcr).*);

    soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_sfr).* =
        @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pwrsf) | @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pllsf);

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.exitStop(&cfg));
    try std.testing.expectEqual(@as(u32, soc.mipi_phy.ra8_mipi_phy_ocr_dphyen), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_ocr).*);
}

test "mipi_phy validate_pll_band" {
    prepFixture();

    var pll: ht.Ra8MipiPhyPll = .{
        .idiv = ht.ra8_mipi_phy_idiv_2,
        .pmul = ht.ra8_mipi_phy_pmul_1,
        .nfmul = ht.ra8_mipi_phy_nfmul_0_50,
        .nmul_int = t_nmul_valid,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.validatePllBand(&pll, 24));

    pll.pmul = ht.ra8_mipi_phy_pmul_8;
    pll.nmul_int = t_nmul_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_phy.validatePllBand(&pll, 24));

    pll.pmul = ht.ra8_mipi_phy_pmul_1;
    pll.nmul_int = t_nmul_valid;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_phy.validatePllBand(&pll, 7));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_phy.validatePllBand(&pll, 49));

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.mipi_phy.validatePllBand(null, 24));
}

test "mipi_phy init writes every DPHYTIMx register" {
    prepFixture();

    const tim = makeTiming();
    const cfg = makeDsiCfg(&tim);
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_phy.exitStop(&cfg));

    try std.testing.expectEqual(@as(u32, tim.tclkprep), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_tim2).* & 0xFF);
    const tim3: u32 = soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_tim3).*;
    try std.testing.expectEqual(@as(u32, tim.thsprep), tim3 & 0xFF);
    try std.testing.expectEqual(@as(u32, tim.thssett), (tim3 >> 8) & 0xFF);
    const tim4: u32 = soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_tim4).*;
    try std.testing.expectEqual(@as(u32, tim.tclkzero), tim4 & 0xFF);
    try std.testing.expectEqual(@as(u32, tim.tclktrl), (tim4 >> 24) & 0xFF);
    const tim5: u32 = soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_tim5).*;
    try std.testing.expectEqual(@as(u32, tim.thszero), tim5 & 0xFF);
    try std.testing.expectEqual(@as(u32, tim.thsexit), (tim5 >> 16) & 0xFF);
}

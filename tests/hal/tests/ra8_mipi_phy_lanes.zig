//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the MIPI D-PHY lane / clock / PLL setters + MC/DC vectors.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const t_nmul_below_min: u16 = 40;
const t_nmul_low: u16 = 100;
const t_nmul_nominal: u16 = 200;
const t_nmul_above_max: u16 = 375;
const t_event_none: u8 = 0xFF;

const test_mipi_phy_pclka_mhz: u8 = 100;
const test_mipi_phy_escdiv: u8 = 4;

const test_mipi_phy_nmul_int: u16 = 100;
const test_mipi_phy_nmul_bad_hi: u16 = 376;
const test_mipi_phy_rate_mbps: u16 = 250;

const mcdc_phy_pclka_in: u8 = 100;
const mcdc_phy_pclka_below: u8 = 39;
const mcdc_phy_pclka_above: u8 = 126;
const mcdc_phy_mosc_lo: u8 = 7;
const mcdc_phy_mosc_hi: u8 = 49;
const mcdc_phy_mosc_in: u8 = 24;
const mcdc_phy_lane_bad_5: u8 = 5;
const mcdc_phy_mode_bad: u8 = 0xFF;
const mcdc_phy_clk_bad: u8 = 0xFE;
const mcdc_phy_eotp_bad: u8 = 0xFD;

const mcdc_phy_nmul_below: u16 = 39;
const mcdc_phy_nmul_above: u16 = 376;
const mcdc_phy_rate_below: u16 = 79;
const mcdc_phy_rate_above: u16 = 1501;
const mcdc_phy_rate_in: u16 = 250;

var phy_cb_count: u32 = 0;
var phy_cb_last_sfr: u32 = 0;
var phy_cb_last_ctx: ?*anyopaque = null;
var phy_cb_last_event: u8 = t_event_none;

fn stubPhyCb(ctx: ?*anyopaque, event: ht.Ra8MipiPhyEvent, sfr: u32) callconv(.c) void {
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
    _ = hal.direct.ra8_mipi_phy_attach_handler(null, null);
    _ = hal.direct.ra8_mipi_phy_reset();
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

test "mipi_phy set_lane_speed happy" {
    prepFixture();

    const tim = makeTiming();
    const cfg = makeDsiCfg(&tim);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_init(&cfg));

    var pll = makePll();
    pll.nmul_int = t_nmul_nominal;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_lane_speed(&pll));

    const plfcr: u32 = soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_plfcr).*;
    const nmul_rb: u32 = (plfcr >> @intCast(soc.mipi_phy.ra8_mipi_phy_plfcr_shift_nmul)) &
        @as(u32, soc.mipi_phy.ra8_mipi_phy_plfcr_mask_nmul);
    try std.testing.expectEqual(@as(u32, 200), nmul_rb);

    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_plocr).*);
}

test "mipi_phy set_lane_speed rejects bad input" {
    prepFixture();

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_phy_set_lane_speed(null));

    var pll = makePll();
    pll.nmul_int = test_mipi_phy_nmul_bad_hi;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_set_lane_speed(&pll));
}

test "mipi_phy switch_mode toggles MASTEREN + clears DPHYEN" {
    prepFixture();

    const tim = makeTiming();
    const cfg = makeDsiCfg(&tim);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_init(&cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_switch_mode(ht.ra8_mipi_phy_mode_csi_device));
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_mdc).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_ocr).*);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_switch_mode(ht.ra8_mipi_phy_mode_dsi_host));
    try std.testing.expectEqual(@as(u32, soc.mipi_phy.ra8_mipi_phy_mdc_hosten), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_mdc).*);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_switch_mode(@as(ht.Ra8MipiPhyMode, 9)));
}

test "mipi_phy lane count get/set" {
    prepFixture();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_lane_count(ht.ra8_mipi_phy_lane_count_1));
    try std.testing.expectEqual(ht.ra8_mipi_phy_lane_count_1, hal.direct.ra8_mipi_phy_get_lane_count());
    try std.testing.expect(!hal.direct.ra8_mipi_phy_is_lane_enabled(ht.ra8_mipi_phy_lane_d1));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_lane_count(ht.ra8_mipi_phy_lane_count_2));
    try std.testing.expect(hal.direct.ra8_mipi_phy_is_lane_enabled(ht.ra8_mipi_phy_lane_d1));

    try std.testing.expectEqual(fw_core.err.not_supported, hal.direct.ra8_mipi_phy_set_lane_count(ht.ra8_mipi_phy_lane_count_3));
    try std.testing.expectEqual(fw_core.err.not_supported, hal.direct.ra8_mipi_phy_set_lane_count(ht.ra8_mipi_phy_lane_count_4));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_phy_set_lane_count(@as(ht.Ra8MipiPhyLaneCount, 0)),
    );
}

test "mipi_phy per-lane enable / disable" {
    prepFixture();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_lane_count(ht.ra8_mipi_phy_lane_count_2));

    try std.testing.expect(hal.direct.ra8_mipi_phy_is_lane_enabled(ht.ra8_mipi_phy_lane_clk));
    try std.testing.expect(hal.direct.ra8_mipi_phy_is_lane_enabled(ht.ra8_mipi_phy_lane_d0));
    try std.testing.expect(hal.direct.ra8_mipi_phy_is_lane_enabled(ht.ra8_mipi_phy_lane_d1));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_lane_enable(ht.ra8_mipi_phy_lane_d1, false));
    try std.testing.expect(!hal.direct.ra8_mipi_phy_is_lane_enabled(ht.ra8_mipi_phy_lane_d1));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_lane_enable(ht.ra8_mipi_phy_lane_d1, true));
    try std.testing.expect(hal.direct.ra8_mipi_phy_is_lane_enabled(ht.ra8_mipi_phy_lane_d1));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_lane_count(ht.ra8_mipi_phy_lane_count_1));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_set_lane_enable(ht.ra8_mipi_phy_lane_d1, true));

    try std.testing.expectEqual(fw_core.err.not_supported, hal.direct.ra8_mipi_phy_set_lane_enable(ht.ra8_mipi_phy_lane_d2, true));
    try std.testing.expectEqual(fw_core.err.not_supported, hal.direct.ra8_mipi_phy_set_lane_enable(ht.ra8_mipi_phy_lane_d3, false));
}

test "mipi_phy clock_mode setter / getter" {
    prepFixture();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_clock_mode(ht.ra8_mipi_phy_clk_continuous));
    try std.testing.expectEqual(ht.ra8_mipi_phy_clk_continuous, hal.direct.ra8_mipi_phy_get_clock_mode());

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_clock_mode(ht.ra8_mipi_phy_clk_noncontinuous));
    try std.testing.expectEqual(ht.ra8_mipi_phy_clk_noncontinuous, hal.direct.ra8_mipi_phy_get_clock_mode());

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_phy_set_clock_mode(@as(ht.Ra8MipiPhyClkMode, 9)),
    );
}

test "mipi_phy eotp setter / getter" {
    prepFixture();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_eotp(ht.ra8_mipi_phy_eotp_enabled));
    try std.testing.expectEqual(ht.ra8_mipi_phy_eotp_enabled, hal.direct.ra8_mipi_phy_get_eotp());

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_eotp(ht.ra8_mipi_phy_eotp_disabled));
    try std.testing.expectEqual(ht.ra8_mipi_phy_eotp_disabled, hal.direct.ra8_mipi_phy_get_eotp());

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_set_eotp(@as(ht.Ra8MipiPhyEotp, 9)));
}

test "mipi_phy set_pclka_freq" {
    prepFixture();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_pclka_freq(80));
    try std.testing.expectEqual(
        @as(u32, 80) - @as(u32, soc.mipi_phy.ra8_mipi_phy_refcr_rfreq_bias),
        soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_refcr).*,
    );

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_set_pclka_freq(39));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_set_pclka_freq(126));
}

test "mipi_phy set_escape_divisor" {
    prepFixture();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_escape_divisor(7));
    try std.testing.expectEqual(@as(u32, 7), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_esccr).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_plocr).*);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_set_escape_divisor(32));
}

test "mipi_phy pll start / stop / ldo enable / disable" {
    prepFixture();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_ldo_enable());
    try std.testing.expectEqual(@as(u32, soc.mipi_phy.ra8_mipi_phy_pwrcr_pwrsen), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_pwrcr).*);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_pll_start());
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_plocr).*);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_pll_stop());
    try std.testing.expectEqual(@as(u32, soc.mipi_phy.ra8_mipi_phy_plocr_pllstp), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_plocr).*);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_ldo_disable());
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_pwrcr).*);

    soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_sfr).* = 0;
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_mipi_phy_ldo_enable());
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_mipi_phy_pll_start());
}

test "mipi_phy select_timing DSI 125 MHz 250 Mbps" {
    prepFixture();

    var out: ht.Ra8MipiPhyTiming = .{};
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_phy_select_timing(ht.ra8_mipi_phy_mode_dsi_host, 125, 250, &out),
    );
    try std.testing.expectEqual(@as(u32, 0x000124F9), out.tinit);
    try std.testing.expectEqual(@as(u8, 0x21), out.tclkzero);
    try std.testing.expectEqual(@as(u8, 0x08), out.tlpx);
}

test "mipi_phy select_timing CSI 100 MHz 300 Mbps" {
    prepFixture();

    var out: ht.Ra8MipiPhyTiming = .{};
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_phy_select_timing(ht.ra8_mipi_phy_mode_csi_device, 100, 300, &out),
    );
    try std.testing.expectEqual(@as(u32, 0x0000EA61), out.tinit);
    try std.testing.expectEqual(@as(u8, 0x0D), out.tclkprep);
}

test "mipi_phy select_timing rejects bad input" {
    prepFixture();

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_phy_select_timing(ht.ra8_mipi_phy_mode_dsi_host, 125, 79, null),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_phy_select_timing(ht.ra8_mipi_phy_mode_dsi_host, 125, 721, null),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_phy_select_timing(@as(ht.Ra8MipiPhyMode, 9), 125, 250, null),
    );
    try std.testing.expectEqual(
        fw_core.err.not_supported,
        hal.direct.ra8_mipi_phy_select_timing(ht.ra8_mipi_phy_mode_dsi_host, 99, 250, null),
    );
}

// MC/DC: `(pll->nmul_int < nmul_min) || (pll->nmul_int > nmul_max)`.
test "mipi_phy MC/DC validate_pll: nmul<min || nmul>max" {
    prepFixture();
    var pll = makePll();
    pll.nmul_int = test_mipi_phy_nmul_int;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_validate_pll_band(&pll, mcdc_phy_mosc_in));
    pll.nmul_int = mcdc_phy_nmul_below;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_validate_pll_band(&pll, mcdc_phy_mosc_in));
    pll.nmul_int = mcdc_phy_nmul_above;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_validate_pll_band(&pll, mcdc_phy_mosc_in));
}

// MC/DC: `cfg == nullptr || cfg->p_timing == nullptr`.
test "mipi_phy MC/DC init: cfg==NULL || p_timing==NULL" {
    prepFixture();
    const tim = makeTiming();
    const ok_cfg = makeDsiCfg(&tim);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_init(&ok_cfg));
    prepFixture();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_phy_init(null));
    prepFixture();
    var bad_cfg = makeDsiCfg(&tim);
    bad_cfg.p_timing = null;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_phy_init(&bad_cfg));
}

// MC/DC: `(pclka_mhz < min) || (pclka_mhz > max)`.
test "mipi_phy MC/DC init: pclka<min || pclka>max" {
    prepFixture();
    const tim = makeTiming();
    var cfg = makeDsiCfg(&tim);
    cfg.pclka_mhz = mcdc_phy_pclka_in;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_init(&cfg));
    prepFixture();
    cfg = makeDsiCfg(&tim);
    cfg.pclka_mhz = mcdc_phy_pclka_below;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_init(&cfg));
    prepFixture();
    cfg = makeDsiCfg(&tim);
    cfg.pclka_mhz = mcdc_phy_pclka_above;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_init(&cfg));
}

// MC/DC: `(lc != 1) && (lc != 2)` and `(lc == 3) || (lc == 4)`.
test "mipi_phy MC/DC init: lane_count gating + 3/4 disambiguation" {
    const tim = makeTiming();
    prepFixture();
    var cfg = makeDsiCfg(&tim);
    cfg.lane_count = ht.ra8_mipi_phy_lane_count_2;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_init(&cfg));
    prepFixture();
    cfg = makeDsiCfg(&tim);
    cfg.lane_count = ht.ra8_mipi_phy_lane_count_1;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_init(&cfg));
    prepFixture();
    cfg = makeDsiCfg(&tim);
    cfg.lane_count = ht.ra8_mipi_phy_lane_count_3;
    try std.testing.expectEqual(fw_core.err.not_supported, hal.direct.ra8_mipi_phy_init(&cfg));
    prepFixture();
    cfg = makeDsiCfg(&tim);
    cfg.lane_count = @as(ht.Ra8MipiPhyLaneCount, mcdc_phy_lane_bad_5);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_init(&cfg));
    prepFixture();
    cfg = makeDsiCfg(&tim);
    cfg.lane_count = ht.ra8_mipi_phy_lane_count_4;
    try std.testing.expectEqual(fw_core.err.not_supported, hal.direct.ra8_mipi_phy_init(&cfg));
}

// MC/DC: pwr/pll rising & falling edge decisions in dispatch.
test "mipi_phy MC/DC dispatch: pwr/pll edge decisions" {
    prepFixture();
    const tim = makeTiming();
    const cfg = makeDsiCfg(&tim);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_init(&cfg));
    const ctx_ptr: ?*anyopaque = @ptrFromInt(0xC0FFEE);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_attach_handler(stubPhyCb, ctx_ptr));
    const sfr = soc.mipi_phy.ra8_mipi_phy_reg32(soc.mipi_phy.ra8_mipi_phy_off_sfr);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_reset());
    sfr.* = soc.mipi_phy.ra8_mipi_phy_sfr_pwrsf;
    phy_cb_count = 0;
    hal.direct.ra8_mipi_phy_dispatch();
    try std.testing.expectEqual(@as(u8, ht.ra8_mipi_phy_event_ldo_ready), phy_cb_last_event);
    sfr.* = 0;
    phy_cb_count = 0;
    hal.direct.ra8_mipi_phy_dispatch();
    try std.testing.expectEqual(@as(u8, ht.ra8_mipi_phy_event_ldo_lost), phy_cb_last_event);
    sfr.* = @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pwrsf) | @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pllsf);
    phy_cb_count = 0;
    hal.direct.ra8_mipi_phy_dispatch();
    try std.testing.expectEqual(@as(u8, ht.ra8_mipi_phy_event_ldo_ready), phy_cb_last_event);
    sfr.* = @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pwrsf) | @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pllsf);
    phy_cb_count = 0;
    hal.direct.ra8_mipi_phy_dispatch();
    try std.testing.expectEqual(@as(u8, ht.ra8_mipi_phy_event_status_chg), phy_cb_last_event);
    sfr.* = soc.mipi_phy.ra8_mipi_phy_sfr_pwrsf;
    phy_cb_count = 0;
    hal.direct.ra8_mipi_phy_dispatch();
    try std.testing.expectEqual(@as(u8, ht.ra8_mipi_phy_event_pll_lost), phy_cb_last_event);
    sfr.* = @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pwrsf) | @as(u32, soc.mipi_phy.ra8_mipi_phy_sfr_pllsf);
    phy_cb_count = 0;
    hal.direct.ra8_mipi_phy_dispatch();
    try std.testing.expectEqual(@as(u8, ht.ra8_mipi_phy_event_pll_locked), phy_cb_last_event);
}

// MC/DC: `(mode != dsi_host) && (mode != csi_device)`.
test "mipi_phy MC/DC switch_mode: mode != dsi && mode != csi" {
    prepFixture();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_switch_mode(ht.ra8_mipi_phy_mode_dsi_host));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_switch_mode(ht.ra8_mipi_phy_mode_csi_device));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_phy_switch_mode(@as(ht.Ra8MipiPhyMode, mcdc_phy_mode_bad)),
    );
}

// MC/DC: `(c == 3) || (c == 4)` and `(c != 1) && (c != 2)`.
test "mipi_phy MC/DC set_lane_count: 3/4 reject + 1/2 accept" {
    prepFixture();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_lane_count(ht.ra8_mipi_phy_lane_count_1));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_lane_count(ht.ra8_mipi_phy_lane_count_2));
    try std.testing.expectEqual(fw_core.err.not_supported, hal.direct.ra8_mipi_phy_set_lane_count(ht.ra8_mipi_phy_lane_count_3));
    try std.testing.expectEqual(fw_core.err.not_supported, hal.direct.ra8_mipi_phy_set_lane_count(ht.ra8_mipi_phy_lane_count_4));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_phy_set_lane_count(@as(ht.Ra8MipiPhyLaneCount, mcdc_phy_lane_bad_5)),
    );
}

// MC/DC: `(lane == d2) || (lane == d3)` and `enable && (lane_count == lane_count_1)`.
test "mipi_phy MC/DC set_lane_enable: D2/D3 reject + D1 lane_count=1" {
    prepFixture();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_lane_count(ht.ra8_mipi_phy_lane_count_2));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_lane_enable(ht.ra8_mipi_phy_lane_clk, true));
    try std.testing.expectEqual(fw_core.err.not_supported, hal.direct.ra8_mipi_phy_set_lane_enable(ht.ra8_mipi_phy_lane_d2, true));
    try std.testing.expectEqual(fw_core.err.not_supported, hal.direct.ra8_mipi_phy_set_lane_enable(ht.ra8_mipi_phy_lane_d3, true));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_lane_enable(ht.ra8_mipi_phy_lane_d1, true));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_lane_count(ht.ra8_mipi_phy_lane_count_1));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_lane_enable(ht.ra8_mipi_phy_lane_d1, false));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_set_lane_enable(ht.ra8_mipi_phy_lane_d1, true));
}

// MC/DC: set_clock_mode and set_eotp guards.
test "mipi_phy MC/DC set_clock_mode + set_eotp guards" {
    prepFixture();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_clock_mode(ht.ra8_mipi_phy_clk_continuous));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_clock_mode(ht.ra8_mipi_phy_clk_noncontinuous));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_phy_set_clock_mode(@as(ht.Ra8MipiPhyClkMode, mcdc_phy_clk_bad)),
    );
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_eotp(ht.ra8_mipi_phy_eotp_enabled));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_eotp(ht.ra8_mipi_phy_eotp_disabled));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_phy_set_eotp(@as(ht.Ra8MipiPhyEotp, mcdc_phy_eotp_bad)),
    );
}

// MC/DC: `(mhz < min) || (mhz > max)`.
test "mipi_phy MC/DC set_pclka_freq: mhz<min || mhz>max" {
    prepFixture();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_set_pclka_freq(mcdc_phy_pclka_in));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_set_pclka_freq(mcdc_phy_pclka_below));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_set_pclka_freq(mcdc_phy_pclka_above));
}

// MC/DC: `(mode != dsi_host) && (mode != csi_device)` and `(rate < min) || (rate > max)`.
test "mipi_phy MC/DC select_timing: mode + rate guards" {
    prepFixture();
    var out: ht.Ra8MipiPhyTiming = .{};
    const e1 = hal.direct.ra8_mipi_phy_select_timing(
        ht.ra8_mipi_phy_mode_dsi_host,
        mcdc_phy_pclka_in,
        mcdc_phy_rate_in,
        &out,
    );
    try std.testing.expect(e1 == fw_core.err.ok or e1 == fw_core.err.not_supported);
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_phy_select_timing(ht.ra8_mipi_phy_mode_dsi_host, mcdc_phy_pclka_in, mcdc_phy_rate_below, &out),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_phy_select_timing(ht.ra8_mipi_phy_mode_dsi_host, mcdc_phy_pclka_in, mcdc_phy_rate_above, &out),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_phy_select_timing(
            @as(ht.Ra8MipiPhyMode, mcdc_phy_mode_bad),
            mcdc_phy_pclka_in,
            mcdc_phy_rate_in,
            &out,
        ),
    );
    const e5 = hal.direct.ra8_mipi_phy_select_timing(
        ht.ra8_mipi_phy_mode_csi_device,
        mcdc_phy_pclka_in,
        mcdc_phy_rate_in,
        &out,
    );
    try std.testing.expect(e5 == fw_core.err.ok or e5 == fw_core.err.not_supported);
}

// MC/DC: `(mosc < min) || (mosc > max)` and `(f_mhz < lo) || (f_mhz > hi)`.
test "mipi_phy MC/DC validate_pll_band: mosc range + freq band" {
    prepFixture();
    var pll = makePll();
    pll.idiv = ht.ra8_mipi_phy_idiv_2;
    pll.pmul = ht.ra8_mipi_phy_pmul_1;
    pll.nfmul = ht.ra8_mipi_phy_nfmul_0_00;
    pll.nmul_int = t_nmul_low;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_phy_validate_pll_band(&pll, mcdc_phy_mosc_in));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_validate_pll_band(&pll, mcdc_phy_mosc_lo));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_validate_pll_band(&pll, mcdc_phy_mosc_hi));
    pll.nmul_int = t_nmul_below_min;
    pll.idiv = ht.ra8_mipi_phy_idiv_4;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_validate_pll_band(&pll, mcdc_phy_mosc_in));
    pll.nmul_int = t_nmul_above_max;
    pll.idiv = ht.ra8_mipi_phy_idiv_1;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_phy_validate_pll_band(&pll, mcdc_phy_mosc_in));
}

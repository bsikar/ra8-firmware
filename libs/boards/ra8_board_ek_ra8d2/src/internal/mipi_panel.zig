//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The J32 MIPI panel: the D-PHY and DSI link configs for the 2-lane
//! 480x854 panel, and the bring-up order HUM Ch 64.3.1 asks for: PHY
//! first, then the DSI link layer (HUM Ch 65), then the HS clock.
//!
//! The panel-datasheet timings are placeholders pending physical bench panel
//! attachment (zero DSI guard timings and timeouts, `tinit = 1` on the PHY),
//! exactly as in the C this replaces.

const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");

const ErrCode = hal.ErrCode;
const ok: ErrCode = 0;

pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;

/// Panel geometry and link rate (J32, 2 lanes).
pub const h_active: u16 = 480;
pub const v_active: u16 = 854;
pub const line_rate_mbps: u16 = 480;

/// PCLKA the PHY PLL assumes (the CGC reset default) and the PLL's integer
/// multiplier; `panel_pclka_mhz` / `panel_pll_nmul` in the board surface.
pub const pclka_mhz: u8 = 60;
pub const pll_nmul: u16 = 48;

pub const PhyPll = hooks.MipiPhyPll;
pub const PhyTiming = hooks.MipiPhyTiming;
pub const PhyConfig = hooks.MipiPhyConfig;
pub const DsiTiming = hooks.MipiDsiTiming;
pub const DsiTimeouts = hooks.MipiDsiTimeouts;
pub const DsiConfig = hooks.MipiDsiConfig;

comptime {
    if (@sizeOf(PhyPll) != 6) @compileError("PhyPll must match ra8_mipi_phy_pll_t");
    if (@sizeOf(PhyTiming) != 20) @compileError("PhyTiming must match ra8_mipi_phy_timing_t");
    if (@offsetOf(PhyConfig, "pll") != 8) @compileError("PhyConfig.pll offset");
    if (@offsetOf(PhyConfig, "escdiv") != 14) @compileError("PhyConfig.escdiv offset");
    if (@offsetOf(PhyConfig, "p_timing") != 16) @compileError("PhyConfig.p_timing offset");
    if (@sizeOf(DsiConfig) != 40) @compileError("DsiConfig must match ra8_mipi_dsi_config_t (40 B)");
    if (@offsetOf(DsiConfig, "timing") != 10) @compileError("DsiConfig.timing offset");
    if (@offsetOf(DsiConfig, "timeouts") != 16) @compileError("DsiConfig.timeouts offset");
}

/// `ra8_mipi_phy_mode_t` / `_lane_count_t` / `_clk_mode_t` / `_eotp_t` and
/// the PLL divider codes this panel uses.
const phy_mode_dsi_host: u8 = 1;
const phy_lane_count_2: u8 = 2;
const phy_clk_noncontinuous: u8 = 0;
const phy_eotp_enabled: u8 = 1;
const phy_idiv_1: u8 = 0;
const phy_pmul_4: u8 = 2;
const phy_nfmul_0_00: u8 = 0;

/// `ra8_mipi_dsi_lane_count_t` / `_clock_mode_t`.
const dsi_lanes_2: u8 = 2;
const dsi_clock_non_continuous: u8 = 0;

/// Pending bench panel bringup: target panel is Focus LCDs E45RA-MW276-C
/// (part of Renesas RTKAPPLCDMS01001BE MIPI Graphics Expansion Board 1, EK-RA8D2 UM
/// Section 8.2 p 45 / Table 34). The physical panel expansion board is not attached
/// to the bench rig (bench uses parallel 1024x600 TFT and HDMI capture). Exact DSI guard
/// timings (CLSTPTSETR / LPTRNSTSETR), timeouts, and per-panel DCS init sequence
/// (sleep-out 0x11, display-on 0x29) remain pending physical bench panel bringup.
pub const phy_timing = PhyTiming{ .tinit = 1 };

pub const phy_config = PhyConfig{
    .mode = phy_mode_dsi_host,
    .pclka_mhz = pclka_mhz,
    .line_rate_mbps = line_rate_mbps,
    .lane_count = phy_lane_count_2,
    .clk_mode = phy_clk_noncontinuous,
    .eotp = phy_eotp_enabled,
    .pll = .{ .idiv = phy_idiv_1, .pmul = phy_pmul_4, .nfmul = phy_nfmul_0_00, .nmul_int = pll_nmul },
    .escdiv = 0,
    .p_timing = &phy_timing,
};

pub const dsi_config = DsiConfig{
    .lane_count = dsi_lanes_2,
    .clock_mode = dsi_clock_non_continuous,
    .max_return_packet_size = 16,
    .ulps_wakeup_period = 0,
    .ecc_check_enable = true,
    .eotp_enable = true,
    .scramble_enable = false,
    .tearing_detect_enable = true,
    .crc_check_vc_mask = 0x01, // VC0 only: the only virtual channel J32 wires up.
    .timing = .{},
    .timeouts = .{},
};

const hal_abi = @import("ra8_hal");
fn ra8_mipi_phy_init(cfg: *const PhyConfig) ErrCode {
    if (hooks.get().mipi_phy_init) |cb| return cb(cfg);
    return hal_abi.mipi_phy.exitStop(@ptrCast(cfg));
}
fn ra8_mipi_dsi_init(cfg: *const DsiConfig) ErrCode {
    if (hooks.get().mipi_dsi_init) |cb| return cb(cfg);
    return hal_abi.mipi_dsi.init(@ptrCast(cfg));
}
fn ra8_mipi_dsi_hs_clock_start() ErrCode {
    if (hooks.get().mipi_dsi_hs_clock_start) |cb| return cb();
    return hal_abi.mipi_dsi.hsClockStart();
}

/// PHY, then the DSI link layer, then the HS clock; the first failure is
/// returned and nothing after it runs.
pub fn init() u16 {
    var err = ra8_mipi_phy_init(&phy_config);
    if (err != ok) return err;
    err = ra8_mipi_dsi_init(&dsi_config);
    if (err != ok) return err;
    return ra8_mipi_dsi_hs_clock_start();
}

test "bring-up runs PHY, then DSI, then the HS clock" {
    reset();
    try std.testing.expectEqual(@as(u32, 0), mipi_panel.init());
    try std.testing.expectEqual(@as(usize, 3), count);
    try std.testing.expectEqualSlices(u8, &.{ call_phy, call_dsi, call_clock }, calls[0..3]);
    try std.testing.expectEqual(&mipi_panel.phy_config, seen_phy.?);
    try std.testing.expectEqual(&mipi_panel.dsi_config, seen_dsi.?);
}

const std = @import("std");
const mipi_panel = @This();

const call_phy: u8 = 1;
const call_dsi: u8 = 2;
const call_clock: u8 = 3;

var calls: [4]u8 = .{ 0, 0, 0, 0 };
var count: usize = 0;
var fail_at: usize = 0xFF;
var seen_phy: ?*const mipi_panel.PhyConfig = null;
var seen_dsi: ?*const mipi_panel.DsiConfig = null;

const err_timeout: u16 = 0x10B;

fn record(call: u8) u16 {
    if (count < calls.len) calls[count] = call;
    count += 1;
    return if (count - 1 == fail_at) err_timeout else 0;
}

fn mockMipiPhyInit(cfg: *const mipi_panel.PhyConfig) u16 {
    seen_phy = cfg;
    return record(call_phy);
}

fn mockMipiDsiInit(cfg: *const mipi_panel.DsiConfig) u16 {
    seen_dsi = cfg;
    return record(call_dsi);
}

fn mockMipiDsiHsClockStart() u16 {
    return record(call_clock);
}

fn reset() void {
    mipi_panel.setHooks(.{
        .mipi_phy_init = &mockMipiPhyInit,
        .mipi_dsi_init = &mockMipiDsiInit,
        .mipi_dsi_hs_clock_start = &mockMipiDsiHsClockStart,
    });
    count = 0;
    fail_at = 0xFF;
    seen_phy = null;
    seen_dsi = null;
    calls = .{ 0, 0, 0, 0 };
}

test "a PHY failure stops before the DSI link layer" {
    reset();
    fail_at = 0;
    try std.testing.expectEqual(@as(u32, err_timeout), mipi_panel.init());
    try std.testing.expectEqual(@as(usize, 1), count);
    try std.testing.expect(seen_dsi == null);
}

test "a DSI failure stops before the HS clock" {
    reset();
    fail_at = 1;
    try std.testing.expectEqual(@as(u32, err_timeout), mipi_panel.init());
    try std.testing.expectEqual(@as(usize, 2), count);
}

test "an HS clock failure is returned" {
    reset();
    fail_at = 2;
    try std.testing.expectEqual(@as(u32, err_timeout), mipi_panel.init());
    try std.testing.expectEqual(@as(usize, 3), count);
}

test "PHY config is the 2-lane DSI host at 480 Mbps from a 60 MHz PCLKA" {
    const c = mipi_panel.phy_config;
    try std.testing.expectEqual(@as(u8, 1), c.mode);
    try std.testing.expectEqual(@as(u8, 60), c.pclka_mhz);
    try std.testing.expectEqual(@as(u16, 480), c.line_rate_mbps);
    try std.testing.expectEqual(@as(u8, 2), c.lane_count);
    try std.testing.expectEqual(@as(u8, 0), c.clk_mode);
    try std.testing.expectEqual(@as(u8, 1), c.eotp);
    try std.testing.expectEqual(@as(u8, 0), c.pll.idiv);
    try std.testing.expectEqual(@as(u8, 2), c.pll.pmul);
    try std.testing.expectEqual(@as(u8, 0), c.pll.nfmul);
    try std.testing.expectEqual(@as(u16, 48), c.pll.nmul_int);
    try std.testing.expectEqual(@as(u8, 0), c.escdiv);
    try std.testing.expectEqual(@as(u32, 1), c.p_timing.tinit);
    try std.testing.expectEqual(@as(u8, 0), c.p_timing.tlpx);
}

test "DSI config is 2 lanes, ECC, EOTP and TE on, CRC on VC0 only" {
    const c = mipi_panel.dsi_config;
    try std.testing.expectEqual(@as(u8, 2), c.lane_count);
    try std.testing.expectEqual(@as(u8, 0), c.clock_mode);
    try std.testing.expectEqual(@as(u16, 16), c.max_return_packet_size);
    try std.testing.expectEqual(@as(u8, 0), c.ulps_wakeup_period);
    try std.testing.expect(c.ecc_check_enable);
    try std.testing.expect(c.eotp_enable);
    try std.testing.expect(!c.scramble_enable);
    try std.testing.expect(c.tearing_detect_enable);
    try std.testing.expectEqual(@as(u8, 0x01), c.crc_check_vc_mask);
    try std.testing.expectEqual(@as(u16, 0), c.timing.clock_stop_time);
    try std.testing.expectEqual(@as(u32, 0), c.timeouts.hs_rw_timeout);
}

test "panel geometry" {
    try std.testing.expectEqual(@as(u16, 480), mipi_panel.h_active);
    try std.testing.expectEqual(@as(u16, 854), mipi_panel.v_active);
}

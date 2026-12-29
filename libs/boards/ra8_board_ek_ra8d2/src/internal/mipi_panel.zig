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

const hal_abi = @import("ra8_hal").abi;
fn ra8_mipi_phy_init(cfg: *const PhyConfig) ErrCode {
    if (hooks.get().mipi_phy_init) |cb| return cb(cfg);
    return hal_abi.ra8_mipi_phy_init(cfg);
}
fn ra8_mipi_dsi_init(cfg: *const DsiConfig) ErrCode {
    if (hooks.get().mipi_dsi_init) |cb| return cb(cfg);
    return hal_abi.ra8_mipi_dsi_init(cfg);
}
fn ra8_mipi_dsi_hs_clock_start() ErrCode {
    if (hooks.get().mipi_dsi_hs_clock_start) |cb| return cb();
    return hal_abi.ra8_mipi_dsi_hs_clock_start();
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

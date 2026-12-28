//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the MIPI D-PHY observers, pure helpers and dual mode.

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part2_api");

const test_ops_mstpc_bit: u5 = 10;
const test_ops_mosc_mhz: u8 = 24;
const test_ops_mosc_lo: u8 = 7;
const test_ops_mosc_hi: u8 = 49;
const test_ops_nmul: u16 = 100;
const test_ops_pclka_dsi: u8 = 125;
const test_ops_pclka_csi: u8 = 100;
const test_ops_pclka_absent: u8 = 61;
const test_ops_rate_mbps: u16 = 250;
const test_ops_rate_lo: u16 = 79;
const test_ops_rate_hi: u16 = 721;
const test_ops_mode_bad: u8 = 9;
const test_ops_dual_bad: u8 = 9;
const test_ops_hz_100mhz: u32 = 100000000;
const test_ops_hz_100p9mhz: u32 = 100900000;
const test_ops_hz_sub_mhz: u32 = 999999;
const test_ops_hz_300mhz: u32 = 300000000;

fn ungate() void {
    const mstpc = &c.ra8_mstp().*.MSTPCRC;
    mstpc.* = mstpc.* & ~(@as(u32, 1) << test_ops_mstpc_bit);
}

fn gate() void {
    const mstpc = &c.ra8_mstp().*.MSTPCRC;
    mstpc.* = mstpc.* | (@as(u32, 1) << test_ops_mstpc_bit);
}

fn pllHelper() c.Ra8MipiPhyPll {
    return .{
        .idiv = c.k_ra8_mipi_phy_idiv_1,
        .pmul = c.k_ra8_mipi_phy_pmul_1,
        .nfmul = c.k_ra8_mipi_phy_nfmul_0_00,
        .nmul_int = test_ops_nmul,
    };
}

test "mipi_phy get_state walks the startup flags" {
    c.ra8_fake_mmap_reset();
    gate();
    try std.testing.expectEqual(c.k_ra8_mipi_phy_state_off, hal.direct.ra8_mipi_phy_get_state());

    ungate();
    try std.testing.expectEqual(c.k_ra8_mipi_phy_state_idle, hal.direct.ra8_mipi_phy_get_state());

    c.ra8_mipi_phy_reg32(c.k_ra8_mipi_phy_off_sfr).* = c.k_ra8_mipi_phy_sfr_pwrsf;
    try std.testing.expectEqual(c.k_ra8_mipi_phy_state_ldo_up, hal.direct.ra8_mipi_phy_get_state());

    c.ra8_mipi_phy_reg32(c.k_ra8_mipi_phy_off_sfr).* = c.k_ra8_mipi_phy_sfr_ready_mask;
    try std.testing.expectEqual(c.k_ra8_mipi_phy_state_pll_run, hal.direct.ra8_mipi_phy_get_state());

    c.ra8_mipi_phy_reg32(c.k_ra8_mipi_phy_off_ocr).* = c.k_ra8_mipi_phy_ocr_dphyen;
    try std.testing.expectEqual(c.k_ra8_mipi_phy_state_run, hal.direct.ra8_mipi_phy_get_state());
}

test "mipi_phy get_active_mode reads DPHYMDC" {
    c.ra8_fake_mmap_reset();
    ungate();
    try std.testing.expectEqual(c.k_ra8_mipi_phy_mode_csi_device, hal.direct.ra8_mipi_phy_get_active_mode());

    c.ra8_mipi_phy_reg32(c.k_ra8_mipi_phy_off_mdc).* = c.k_ra8_mipi_phy_mdc_hosten;
    try std.testing.expectEqual(c.k_ra8_mipi_phy_mode_dsi_host, hal.direct.ra8_mipi_phy_get_active_mode());

    gate();
    try std.testing.expectEqual(c.k_ra8_mipi_phy_mode_csi_device, hal.direct.ra8_mipi_phy_get_active_mode());
}

test "mipi_phy get_status_decoded" {
    c.ra8_fake_mmap_reset();
    ungate();
    var snap: c.Ra8MipiPhyStatusDecoded = .{};

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_mipi_phy_get_status_decoded(null));

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_mipi_phy_get_status_decoded(&snap));
    try std.testing.expectEqual(@as(u32, 0), snap.raw);
    try std.testing.expectEqual(false, snap.ldo_ready);
    try std.testing.expectEqual(false, snap.pll_locked);
    try std.testing.expectEqual(false, snap.phy_ready);

    c.ra8_mipi_phy_reg32(c.k_ra8_mipi_phy_off_sfr).* = c.k_ra8_mipi_phy_sfr_pwrsf;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_mipi_phy_get_status_decoded(&snap));
    try std.testing.expectEqual(true, snap.ldo_ready);
    try std.testing.expectEqual(false, snap.pll_locked);
    try std.testing.expectEqual(false, snap.phy_ready);

    c.ra8_mipi_phy_reg32(c.k_ra8_mipi_phy_off_sfr).* = c.k_ra8_mipi_phy_sfr_ready_mask;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_mipi_phy_get_status_decoded(&snap));
    try std.testing.expectEqual(@as(u32, c.k_ra8_mipi_phy_sfr_ready_mask), snap.raw);
    try std.testing.expectEqual(true, snap.ldo_ready);
    try std.testing.expectEqual(true, snap.pll_locked);
    try std.testing.expectEqual(true, snap.phy_ready);
}

test "mipi_phy compute_pll_freq and compute_lane_rate_mbps" {
    const pll = pllHelper();
    var mhz: u32 = 0;
    var mbps: u32 = 0;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_mipi_phy_compute_pll_freq(null, test_ops_mosc_mhz, &mhz));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_mipi_phy_compute_pll_freq(&pll, test_ops_mosc_mhz, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_mipi_phy_compute_pll_freq(&pll, test_ops_mosc_lo, &mhz));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_mipi_phy_compute_pll_freq(&pll, test_ops_mosc_hi, &mhz));

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_mipi_phy_compute_pll_freq(&pll, test_ops_mosc_mhz, &mhz));
    try std.testing.expectEqual(@as(u32, test_ops_mosc_mhz) * @as(u32, test_ops_nmul), mhz);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_mipi_phy_compute_lane_rate_mbps(&pll, test_ops_mosc_hi, &mbps),
    );
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_mipi_phy_compute_lane_rate_mbps(&pll, test_ops_mosc_mhz, &mbps));
    try std.testing.expectEqual(mhz / 2, mbps);
}

test "mipi_phy lookup_timing touches no register" {
    c.ra8_fake_mmap_reset();
    ungate();
    var tim: c.Ra8MipiPhyTiming = .{};

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.direct.ra8_mipi_phy_lookup_timing(c.k_ra8_mipi_phy_mode_dsi_host, test_ops_pclka_dsi, test_ops_rate_mbps, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_mipi_phy_lookup_timing(@as(c.Ra8MipiPhyMode, test_ops_mode_bad), test_ops_pclka_dsi, test_ops_rate_mbps, &tim),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_mipi_phy_lookup_timing(c.k_ra8_mipi_phy_mode_dsi_host, test_ops_pclka_dsi, test_ops_rate_lo, &tim),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_mipi_phy_lookup_timing(c.k_ra8_mipi_phy_mode_dsi_host, test_ops_pclka_dsi, test_ops_rate_hi, &tim),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        hal.direct.ra8_mipi_phy_lookup_timing(c.k_ra8_mipi_phy_mode_dsi_host, test_ops_pclka_absent, test_ops_rate_mbps, &tim),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_mipi_phy_lookup_timing(c.k_ra8_mipi_phy_mode_dsi_host, test_ops_pclka_dsi, test_ops_rate_mbps, &tim),
    );
    try std.testing.expect(tim.tinit != 0);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_mipi_phy_reg32(c.k_ra8_mipi_phy_off_tim1).*);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_mipi_phy_reg32(c.k_ra8_mipi_phy_off_tim6).*);

    var csi: c.Ra8MipiPhyTiming = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_mipi_phy_lookup_timing(c.k_ra8_mipi_phy_mode_csi_device, test_ops_pclka_csi, test_ops_rate_mbps, &csi),
    );
    try std.testing.expect(csi.tinit != 0);
}

test "mipi_phy select_timing still programs the row" {
    c.ra8_fake_mmap_reset();
    ungate();
    var looked: c.Ra8MipiPhyTiming = .{};
    var chosen: c.Ra8MipiPhyTiming = .{};

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_mipi_phy_lookup_timing(c.k_ra8_mipi_phy_mode_dsi_host, test_ops_pclka_dsi, test_ops_rate_mbps, &looked),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_mipi_phy_select_timing(c.k_ra8_mipi_phy_mode_dsi_host, test_ops_pclka_dsi, test_ops_rate_mbps, &chosen),
    );
    try std.testing.expectEqual(looked.tinit, chosen.tinit);
    try std.testing.expectEqual(looked.tlpx, chosen.tlpx);
    try std.testing.expectEqual(chosen.tinit, c.ra8_mipi_phy_reg32(c.k_ra8_mipi_phy_off_tim1).*);
    try std.testing.expectEqual(@as(u32, chosen.tlpx), c.ra8_mipi_phy_reg32(c.k_ra8_mipi_phy_off_tim6).*);
}

test "mipi_phy dual_mode policy" {
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_mipi_phy_set_dual_mode(@as(c.Ra8MipiPhyDualMode, test_ops_dual_bad)),
    );

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_mipi_phy_set_dual_mode(c.k_ra8_mipi_phy_dual_off));
    try std.testing.expectEqual(c.k_ra8_mipi_phy_dual_off, hal.direct.ra8_mipi_phy_get_dual_mode());
    try std.testing.expectEqual(true, hal.direct.ra8_mipi_phy_dual_mode_can_acquire(c.k_ra8_mipi_phy_mode_dsi_host));
    try std.testing.expectEqual(true, hal.direct.ra8_mipi_phy_dual_mode_can_acquire(c.k_ra8_mipi_phy_mode_csi_device));

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_mipi_phy_set_dual_mode(c.k_ra8_mipi_phy_dual_alternate));
    try std.testing.expectEqual(c.k_ra8_mipi_phy_dual_alternate, hal.direct.ra8_mipi_phy_get_dual_mode());
    try std.testing.expectEqual(true, hal.direct.ra8_mipi_phy_dual_mode_can_acquire(c.k_ra8_mipi_phy_mode_dsi_host));
    try std.testing.expectEqual(true, hal.direct.ra8_mipi_phy_dual_mode_can_acquire(c.k_ra8_mipi_phy_mode_csi_device));

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_mipi_phy_set_dual_mode(c.k_ra8_mipi_phy_dual_dsi_priority));
    try std.testing.expectEqual(c.k_ra8_mipi_phy_dual_dsi_priority, hal.direct.ra8_mipi_phy_get_dual_mode());
    try std.testing.expectEqual(true, hal.direct.ra8_mipi_phy_dual_mode_can_acquire(c.k_ra8_mipi_phy_mode_dsi_host));
    try std.testing.expectEqual(false, hal.direct.ra8_mipi_phy_dual_mode_can_acquire(c.k_ra8_mipi_phy_mode_csi_device));

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_mipi_phy_set_dual_mode(c.k_ra8_mipi_phy_dual_csi_priority));
    try std.testing.expectEqual(c.k_ra8_mipi_phy_dual_csi_priority, hal.direct.ra8_mipi_phy_get_dual_mode());
    try std.testing.expectEqual(false, hal.direct.ra8_mipi_phy_dual_mode_can_acquire(c.k_ra8_mipi_phy_mode_dsi_host));
    try std.testing.expectEqual(true, hal.direct.ra8_mipi_phy_dual_mode_can_acquire(c.k_ra8_mipi_phy_mode_csi_device));

    try std.testing.expectEqual(false, hal.direct.ra8_mipi_phy_dual_mode_can_acquire(@as(c.Ra8MipiPhyMode, test_ops_mode_bad)));

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_mipi_phy_set_dual_mode(c.k_ra8_mipi_phy_dual_off));
}

test "mipi_phy set_pclka_freq_hz" {
    c.ra8_fake_mmap_reset();
    ungate();

    const expected_rfreq: u32 = @as(u32, test_ops_pclka_csi) - @as(u32, c.k_ra8_mipi_phy_refcr_rfreq_bias);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_mipi_phy_set_pclka_freq_hz(test_ops_hz_100mhz));
    try std.testing.expectEqual(expected_rfreq, c.ra8_mipi_phy_reg32(c.k_ra8_mipi_phy_off_refcr).*);

    c.ra8_mipi_phy_reg32(c.k_ra8_mipi_phy_off_refcr).* = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_mipi_phy_set_pclka_freq_hz(test_ops_hz_100p9mhz));
    try std.testing.expectEqual(expected_rfreq, c.ra8_mipi_phy_reg32(c.k_ra8_mipi_phy_off_refcr).*);

    c.ra8_mipi_phy_reg32(c.k_ra8_mipi_phy_off_refcr).* = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_mipi_phy_set_pclka_freq_hz(test_ops_hz_sub_mhz));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_mipi_phy_reg32(c.k_ra8_mipi_phy_off_refcr).*);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_mipi_phy_set_pclka_freq_hz(test_ops_hz_300mhz));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_mipi_phy_reg32(c.k_ra8_mipi_phy_off_refcr).*);
}

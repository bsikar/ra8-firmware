// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_etha_stats_cov.c`.

const std = @import("std");
const c = @import("misc_part2_eth_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

fn internalPrep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
}

fn internalOpenFixture() !void {
    internalPrep();
    const ecfg: hal.etha.Config = .{
        .initial_mode = soc.etha.k_ra8_etha_opc_config,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &ecfg));
    const rcfg: c.ra8_rmac_config_t = .{
        .rx_filter = soc.rmac.k_ra8_rmac_mrafc_unicast_match,
        .err_irq_enable = 0,
        .mon0_irq_enable = 0,
        .mon1_irq_enable = 0,
        .mon2_irq_enable = 0,
        .phy_interface = soc.rmac.k_ra8_rmac_pis_mii,
        .link_speed = soc.rmac.k_ra8_rmac_lsc_100mbit,
        .duplex = soc.rmac.k_ra8_rmac_duplex_full,
        .eswclk_hz = 0,
        .mdc_hz = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(soc.rmac.k_ra8_rmac_port_0, &rcfg));
    soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0).*.EAMS = @intCast(soc.etha.k_ra8_etha_opc_operation);
}

test "etha_open: EAMS pre-seeded -> PHY seq covered, auto_neg times out" {
    try internalOpenFixture();

    var lk = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    const phy: hal.etha.PhyOpen = .{
        .phy_addr = 1,
        .advertise = @intCast(c.k_ra8_rmac_phy_advert_100_fd),
        .timeout_ms = 1,
    };

    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.etha.ra8_etha_open(soc.etha.k_ra8_etha_port_0, &phy, &lk));
    try std.testing.expectEqual(
        @as(u32, @intCast(soc.etha.k_ra8_etha_opc_operation)),
        soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0).*.EAMC & @as(u32, @intCast(soc.etha.k_ra8_etha_mask_opc)),
    );
    try std.testing.expect(!lk.up);
}

test "etha_open: each PHY step MDIO error leg is surfaced" {
    var lk = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    const phy: hal.etha.PhyOpen = .{
        .phy_addr = 1,
        .advertise = @intCast(c.k_ra8_rmac_phy_advert_100_fd),
        .timeout_ms = 1,
    };

    try internalOpenFixture();
    const mpsm: *const volatile anyopaque = @ptrCast(&soc.rmac.ra8_rmac(soc.rmac.k_ra8_rmac_port_0).*.MPSM);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(mpsm, 0));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.etha.ra8_etha_open(soc.etha.k_ra8_etha_port_0, &phy, &lk));
    try std.testing.expect(!lk.up);

    try internalOpenFixture();
    const mpsm2: *const volatile anyopaque = @ptrCast(&soc.rmac.ra8_rmac(soc.rmac.k_ra8_rmac_port_0).*.MPSM);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(mpsm2, 4));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.etha.ra8_etha_open(soc.etha.k_ra8_etha_port_0, &phy, &lk));

    try internalOpenFixture();
    const mpsm3: *const volatile anyopaque = @ptrCast(&soc.rmac.ra8_rmac(soc.rmac.k_ra8_rmac_port_0).*.MPSM);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(mpsm3, 6));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.etha.ra8_etha_open(soc.etha.k_ra8_etha_port_0, &phy, &lk));
}

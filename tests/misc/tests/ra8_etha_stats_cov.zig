// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_etha_stats_cov`.

const std = @import("std");
const err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");

const RmacPhyLink = extern struct {
    up: bool = false,
    speed: u8 = 0,
};
const soc = @import("ra8_regs");
const hal = @import("ra8_hal");

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn openFixture() !void {
    prep();
    const ecfg: hal.etha.Config = .{
        .initial_mode = soc.etha.ra8_etha_opc_config,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_init(soc.etha.ra8_etha_port_0, &ecfg));
    const rcfg: hal.eth.RmacConfig = .{
        .rx_filter = soc.rmac.ra8_rmac_mrafc_unicast_match,
        .err_irq_enable = 0,
        .mon0_irq_enable = 0,
        .mon1_irq_enable = 0,
        .mon2_irq_enable = 0,
        .phy_interface = soc.rmac.ra8_rmac_pis_mii,
        .link_speed = soc.rmac.ra8_rmac_lsc_100mbit,
        .duplex = soc.rmac.ra8_rmac_duplex_full,
        .eswclk_hz = 0,
        .mdc_hz = 0,
    };
    try std.testing.expectEqual(err.ok, hal.abi.ra8_rmac_init(soc.rmac.ra8_rmac_port_0, &rcfg));
    soc.etha.ra8_etha(soc.etha.ra8_etha_port_0).*.EAMS = @intCast(soc.etha.ra8_etha_opc_operation);
}

test "etha_open: EAMS pre-seeded -> PHY seq covered, auto_neg times out" {
    try openFixture();

    var lk: RmacPhyLink = .{};
    const phy: hal.etha.PhyOpen = .{
        .phy_addr = 1,
        .advertise = @intCast(@as(u16, 0x0100)),
        .timeout_ms = 1,
    };

    try std.testing.expectEqual(err.hw_timeout, hal.etha.ra8_etha_open(soc.etha.ra8_etha_port_0, &phy, &lk));
    try std.testing.expectEqual(
        @as(u32, @intCast(soc.etha.ra8_etha_opc_operation)),
        soc.etha.ra8_etha(soc.etha.ra8_etha_port_0).*.EAMC & @as(u32, @intCast(soc.etha.ra8_etha_mask_opc)),
    );
    try std.testing.expect(!lk.up);
}

test "etha_open: each PHY step MDIO error leg is surfaced" {
    var lk: RmacPhyLink = .{};
    const phy: hal.etha.PhyOpen = .{
        .phy_addr = 1,
        .advertise = @intCast(@as(u16, 0x0100)),
        .timeout_ms = 1,
    };

    try openFixture();
    const mpsm: *const volatile anyopaque = @ptrCast(&soc.rmac.ra8_rmac(soc.rmac.ra8_rmac_port_0).*.MPSM);
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_nth_wait(mpsm, 0));
    try std.testing.expectEqual(err.hw_timeout, hal.etha.ra8_etha_open(soc.etha.ra8_etha_port_0, &phy, &lk));
    try std.testing.expect(!lk.up);

    try openFixture();
    const mpsm2: *const volatile anyopaque = @ptrCast(&soc.rmac.ra8_rmac(soc.rmac.ra8_rmac_port_0).*.MPSM);
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_nth_wait(mpsm2, 4));
    try std.testing.expectEqual(err.hw_timeout, hal.etha.ra8_etha_open(soc.etha.ra8_etha_port_0, &phy, &lk));

    try openFixture();
    const mpsm3: *const volatile anyopaque = @ptrCast(&soc.rmac.ra8_rmac(soc.rmac.ra8_rmac_port_0).*.MPSM);
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_nth_wait(mpsm3, 6));
    try std.testing.expectEqual(err.hw_timeout, hal.etha.ra8_etha_open(soc.etha.ra8_etha_port_0, &phy, &lk));
}

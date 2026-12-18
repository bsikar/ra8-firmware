// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_etha_rmac_edge_cases.c`.

const std = @import("std");
const c = @import("misc_part2_eth_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

fn internalPrep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

fn internalDefaultEthaCfg(mode: soc.etha.ra8_etha_opc_t) hal.etha.Config {
    return .{
        .initial_mode = mode,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
}

fn internalDefaultRmacCfg() c.ra8_rmac_config_t {
    return .{
        .rx_filter = soc.rmac.k_ra8_rmac_mrafc_unicast_match,
        .err_irq_enable = 0,
        .mon0_irq_enable = 0,
        .mon1_irq_enable = 0,
        .mon2_irq_enable = 0,
        .phy_interface = soc.rmac.k_ra8_rmac_pis_gmii,
        .link_speed = soc.rmac.k_ra8_rmac_lsc_1000mbit,
        .duplex = soc.rmac.k_ra8_rmac_duplex_full,
    };
}

test "etha tx ring depth clamped to EATDQDC 11-bit ceiling" {
    internalPrep();
    const cfg = internalDefaultEthaCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_0, 4096, 256, 1518));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_0, 4097, 256, 1518),
    );
    for (0..@as(usize, soc.etha.k_ra8_etha_tc_count)) |tc| {
        try std.testing.expectEqual(@as(u32, 2047), soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0).*.EATDQDC[tc]);
    }
}

test "etha rx_drop counter saturates rather than wraps" {
    internalPrep();
    const cfg = internalDefaultEthaCfg(soc.etha.k_ra8_etha_opc_operation);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    const u32_max = std.math.maxInt(u32);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_account_traffic(soc.etha.k_ra8_etha_port_0, 0, 0, 0, 0, u32_max - 5),
    );
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_account_traffic(soc.etha.k_ra8_etha_port_0, 0, 0, 0, 0, 100));
    var st = std.mem.zeroes(hal.etha.PortStats);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_get_stats(soc.etha.k_ra8_etha_port_0, &st));
    try std.testing.expectEqual(u32_max, st.rx_drop);
}

test "rmac auto_neg_wait timeout leaves status registers consistent" {
    internalPrep();
    const cfg = internalDefaultRmacCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(soc.rmac.k_ra8_rmac_port_0, &cfg));
    var lk: c.ra8_rmac_phy_link_t = .{
        .up = true,
        .speed = c.k_ra8_rmac_phy_speed_100_fd,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_rmac_phy_auto_neg_wait(soc.rmac.k_ra8_rmac_port_0, 1, 1, &lk),
    );
    try std.testing.expect(!lk.up);
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_unknown, lk.speed);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_rmac_phy_auto_neg_wait(soc.rmac.k_ra8_rmac_port_0, 1, 1, &lk),
    );
}

test "rmac pause-frame packing across 802.3x and PFC modes" {
    internalPrep();
    const cfg = internalDefaultRmacCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(soc.rmac.k_ra8_rmac_port_0, &cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_rmac_set_pause_frame(soc.rmac.k_ra8_rmac_port_0, soc.rmac.k_ra8_rmac_pause_mode_802_3x, 0xFFFF, 0xFF, 0x1F),
    );
    const want_mtpfc: u32 = (@as(u32, 0xFFFF) << 0) | (@as(u32, 0xFF) << 16) | (@as(u32, 0x1F) << 27);
    try std.testing.expectEqual(want_mtpfc, soc.rmac.ra8_rmac(soc.rmac.k_ra8_rmac_port_0).*.MTPFC);
    try std.testing.expectEqual(@as(u32, 0), soc.rmac.ra8_rmac(soc.rmac.k_ra8_rmac_port_0).*.MTPFC2);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_rmac_set_pause_frame(soc.rmac.k_ra8_rmac_port_0, soc.rmac.k_ra8_rmac_pause_mode_pfc, 0x0001, 0x01, 0x00),
    );
    try std.testing.expectEqual(@as(u32, 1) << 26, soc.rmac.ra8_rmac(soc.rmac.k_ra8_rmac_port_0).*.MTPFC2);
}

test "etha jumbo-frame size programming + ceiling rejection" {
    internalPrep();
    const cfg = internalDefaultEthaCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_max_frame_size(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_0, 1518));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_max_frame_size(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_4, 9018));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_max_frame_size(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_7, 16383));
    try std.testing.expectEqual(@as(u32, 1518), soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0).*.EATMFSC[0]);
    try std.testing.expectEqual(@as(u32, 9018), soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0).*.EATMFSC[4]);
    try std.testing.expectEqual(@as(u32, 16383), soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0).*.EATMFSC[7]);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_set_max_frame_size(soc.etha.k_ra8_etha_port_0, @intCast(soc.etha.k_ra8_etha_tc_count), 1500),
    );
}

test "etha enable/disable IRQ across all three blocks is non-destructive" {
    internalPrep();
    const cfg = internalDefaultEthaCfg(soc.etha.k_ra8_etha_opc_operation);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_enable_irq(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_0, 0xAAAAAAAA),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_enable_irq(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_1, 0x55555555),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_enable_irq(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_2, 0xF0F0F0F0),
    );
    try std.testing.expectEqual(@as(u32, 0xAAAAAAAA), soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0).*.EAEIE0);
    try std.testing.expectEqual(@as(u32, 0x55555555), soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0).*.EAEIE1);
    try std.testing.expectEqual(@as(u32, 0xF0F0F0F0), soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0).*.EAEIE2);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_disable_irq(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_1, 0x00000001),
    );
    try std.testing.expectEqual(@as(u32, 0xAAAAAAAA), soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0).*.EAEIE0);
    try std.testing.expectEqual(@as(u32, 0x55555554), soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0).*.EAEIE1);
    try std.testing.expectEqual(@as(u32, 0xF0F0F0F0), soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0).*.EAEIE2);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_rmac (per-port Ethernet MAC driver).
//! MAC-core public-API contract tests (init, filters, link modes, pause/PFC,
//! stats, dispatch, lifecycle).

const std = @import("std");
const c = @import("net_test_compat");

const k_rmac_cfg_err_irq_enable: u32 = 0xCAFEBABE;
const k_rmac_cfg_mon0_irq_enable: u32 = 0x00001FFF;
const k_rmac_cfg_mon1_irq_enable: u32 = 0x0000000F;
const k_rmac_cfg_mon2_irq_enable: u32 = 0x00000007;
const k_rmac_stamp_meis: u32 = 0xC0FFEE00;
const k_rmac_stamp_mmis0: u32 = 0x00001234;
const k_rmac_stamp_mmis1: u32 = 0x0000000F;
const k_rmac_stamp_mmis2: u32 = 0x00000005;
const k_rmac_stamp_mapftct: u32 = 0x11;
const k_rmac_stamp_mpfrct: u32 = 0x12;
const k_rmac_stamp_mfcict: u32 = 0x13;
const k_rmac_stamp_meeect: u32 = 0x14;
const k_rmac_stamp_mmpcftct: u32 = 0x21;
const k_rmac_stamp_mapcftct: u32 = 0x30;
const k_rmac_stamp_mapcftct2: u32 = 0x31;
const k_rmac_lit_x40: u32 = 0x40;
const k_rmac_stamp_mrovfc: u32 = 0x50;
const k_rmac_stamp_mrhcrcec: u32 = 0x51;
const k_rmac_stamp_mrgfce: u32 = 0x52;
const k_rmac_stamp_mrgfcp: u32 = 0x53;
const k_rmac_stamp_mrbfc: u32 = 0x54;
const k_rmac_stamp_mrmfc: u32 = 0x55;
const k_rmac_stamp_mrufc: u32 = 0x56;
const k_rmac_stamp_mrpefc: u32 = 0x57;
const k_rmac_stamp_mrnefc: u32 = 0x58;
const k_rmac_stamp_mrfmefc: u32 = 0x59;
const k_rmac_stamp_mrffmefc: u32 = 0x5A;
const k_rmac_stamp_mrcfcefc: u32 = 0x5B;
const k_rmac_stamp_mrfcefc: u32 = 0x5C;
const k_rmac_stamp_mrrcfefc: u32 = 0x5D;
const k_rmac_stamp_mrfc: u32 = 0x5E;
const k_rmac_stamp_mrguefc: u32 = 0x5F;
const k_rmac_stamp_mrbuefc: u32 = 0x60;
const k_rmac_stamp_mrgoefc: u32 = 0x61;
const k_rmac_stamp_mrboefc: u32 = 0x62;
const k_rmac_stamp_mrxbceu: u32 = 0x63;
const k_rmac_stamp_mrxbcel: u32 = 0x64;
const k_rmac_stamp_mrxbcpu: u32 = 0x65;
const k_rmac_stamp_mrxbcpl: u32 = 0x66;
const k_rmac_stamp_mtgfce: u32 = 0x70;
const k_rmac_stamp_mtgfcp: u32 = 0x71;
const k_rmac_stamp_mtbfc: u32 = 0x72;
const k_rmac_stamp_mtmfc: u32 = 0x73;
const k_rmac_stamp_mtufc: u32 = 0x74;
const k_rmac_stamp_mtefc: u32 = 0x75;
const k_rmac_stamp_mtxbceu: u32 = 0x76;
const k_rmac_stamp_mtxbcel: u32 = 0x77;
const k_rmac_stamp_mtxbcpu: u32 = 0x78;
const k_rmac_stamp_mtxbcpl: u32 = 0x79;
const k_rmac_stamp_meis2: u32 = 0x12345678;
const k_rmac_stamp_mmis02: u32 = 0x00000F00;
const k_rmac_stamp_mmis12: u32 = 0x0000000A;
const k_rmac_stamp_meis3: u32 = 0x11111111;

var s_cb_count: u32 = 0;
var s_cb_last_err: u32 = 0;
var s_cb_last_m0: u32 = 0;
var s_cb_last_m1: u32 = 0;
var s_cb_last_m2: u32 = 0;
var s_cb_last_port: c.ra8_rmac_port_t = c.k_ra8_rmac_port_0;

fn stubCb(ctx: ?*anyopaque, port: c.ra8_rmac_port_t, err: u32, m0: u32, m1: u32, m2: u32) callconv(.c) void {
    _ = ctx;
    s_cb_count += 1;
    s_cb_last_err = err;
    s_cb_last_m0 = m0;
    s_cb_last_m1 = m1;
    s_cb_last_m2 = m2;
    s_cb_last_port = port;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
    s_cb_count = 0;
    s_cb_last_err = 0;
    s_cb_last_m0 = 0;
    s_cb_last_m1 = 0;
    s_cb_last_m2 = 0;
    s_cb_last_port = c.k_ra8_rmac_port_0;
}

fn defaultCfg() c.ra8_rmac_config_t {
    var cfg = std.mem.zeroes(c.ra8_rmac_config_t);
    cfg.rx_filter = c.k_ra8_rmac_mrafc_unicast_match;
    cfg.err_irq_enable = k_rmac_cfg_err_irq_enable;
    cfg.mon0_irq_enable = k_rmac_cfg_mon0_irq_enable;
    cfg.mon1_irq_enable = k_rmac_cfg_mon1_irq_enable;
    cfg.mon2_irq_enable = k_rmac_cfg_mon2_irq_enable;
    cfg.phy_interface = c.k_ra8_rmac_pis_gmii;
    cfg.link_speed = c.k_ra8_rmac_lsc_1000mbit;
    cfg.duplex = c.k_ra8_rmac_duplex_full;
    return cfg;
}

fn stampRxCounters(reg: *volatile c.r_rmac_regs_t) void {
    reg.MMPFTCT = 0x10;
    reg.MAPFTCT = k_rmac_stamp_mapftct;
    reg.MPFRCT = k_rmac_stamp_mpfrct;
    reg.MFCICT = k_rmac_stamp_mfcict;
    reg.MEEECT = k_rmac_stamp_meeect;
    reg.MMPCFTCT[0] = 0x20;
    reg.MMPCFTCT[1] = k_rmac_stamp_mmpcftct;
    reg.MAPCFTCT[0] = k_rmac_stamp_mapcftct;
    reg.MAPCFTCT[1] = k_rmac_stamp_mapcftct2;
    var i: usize = 0;
    while (i < c.k_ra8_rmac_pfc_rx_count) : (i += 1) {
        reg.MPCFRCT[i] = k_rmac_lit_x40 + @as(u32, @intCast(i));
    }
    reg.MROVFC = k_rmac_stamp_mrovfc;
    reg.MRHCRCEC = k_rmac_stamp_mrhcrcec;
    reg.MRGFCE = k_rmac_stamp_mrgfce;
    reg.MRGFCP = k_rmac_stamp_mrgfcp;
    reg.MRBFC = k_rmac_stamp_mrbfc;
    reg.MRMFC = k_rmac_stamp_mrmfc;
    reg.MRUFC = k_rmac_stamp_mrufc;
    reg.MRPEFC = k_rmac_stamp_mrpefc;
    reg.MRNEFC = k_rmac_stamp_mrnefc;
    reg.MRFMEFC = k_rmac_stamp_mrfmefc;
    reg.MRFFMEFC = k_rmac_stamp_mrffmefc;
    reg.MRCFCEFC = k_rmac_stamp_mrcfcefc;
    reg.MRFCEFC = k_rmac_stamp_mrfcefc;
    reg.MRRCFEFC = k_rmac_stamp_mrrcfefc;
    reg.MRFC = k_rmac_stamp_mrfc;
    reg.MRGUEFC = k_rmac_stamp_mrguefc;
    reg.MRBUEFC = k_rmac_stamp_mrbuefc;
    reg.MRGOEFC = k_rmac_stamp_mrgoefc;
    reg.MRBOEFC = k_rmac_stamp_mrboefc;
    reg.MRXBCEU = k_rmac_stamp_mrxbceu;
    reg.MRXBCEL = k_rmac_stamp_mrxbcel;
    reg.MRXBCPU = k_rmac_stamp_mrxbcpu;
    reg.MRXBCPL = k_rmac_stamp_mrxbcpl;
}

fn stampTxCounters(reg: *volatile c.r_rmac_regs_t) void {
    reg.MTGFCE = k_rmac_stamp_mtgfce;
    reg.MTGFCP = k_rmac_stamp_mtgfcp;
    reg.MTBFC = k_rmac_stamp_mtbfc;
    reg.MTMFC = k_rmac_stamp_mtmfc;
    reg.MTUFC = k_rmac_stamp_mtufc;
    reg.MTEFC = k_rmac_stamp_mtefc;
    reg.MTXBCEU = k_rmac_stamp_mtxbceu;
    reg.MTXBCEL = k_rmac_stamp_mtxbcel;
    reg.MTXBCPU = k_rmac_stamp_mtxbcpu;
    reg.MTXBCPL = k_rmac_stamp_mtxbcpl;
}

fn stampStatsCounters(reg: *volatile c.r_rmac_regs_t) void {
    stampRxCounters(reg);
    stampTxCounters(reg);
}

test "rmac init happy" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));
    try std.testing.expectEqual(@as(u32, c.k_ra8_rmac_mrafc_unicast_match), rmac0.MRAFC);
    try std.testing.expectEqual(@as(u32, 0xCAFEBABE), rmac0.MEIE);
    try std.testing.expectEqual(@as(u32, 0x00001FFF), rmac0.MMIE0);
    try std.testing.expectEqual(@as(u32, 0x0000000F), rmac0.MMIE1);
    try std.testing.expectEqual(@as(u32, 0x00000007), rmac0.MMIE2);
}

test "rmac init null cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_rmac_init(c.k_ra8_rmac_port_0, null));
}

test "rmac init bad port" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_init(c.k_ra8_rmac_port_count, &cfg));
}

test "rmac init bad iface" {
    prep();
    var cfg = defaultCfg();
    cfg.phy_interface = 1; // 1 is Reserved
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
}

test "rmac init bad speed" {
    prep();
    var cfg = defaultCfg();
    cfg.link_speed = c.k_ra8_rmac_lsc_count;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
}

test "rmac set mac address" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_1, &cfg));
    const mac: [c.k_ra8_rmac_mac_byte_count]u8 = .{ 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_set_mac_address(c.k_ra8_rmac_port_1, &mac));

    const expected_mrmac0: u32 = (@as(u32, 0x12) << 8) | 0x34;
    const expected_mrmac1: u32 = (@as(u32, 0x56) << 24) | (@as(u32, 0x78) << 16) | (@as(u32, 0x9A) << 8) | 0xBC;
    const rmac1: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_1));
    try std.testing.expectEqual(expected_mrmac0, rmac1.MRMAC0);
    try std.testing.expectEqual(expected_mrmac1, rmac1.MRMAC1);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_rmac_set_mac_address(c.k_ra8_rmac_port_1, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_set_mac_address(c.k_ra8_rmac_port_count, &mac));
}

test "rmac set rx filter" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_rmac_set_rx_filter(
            c.k_ra8_rmac_port_0,
            c.k_ra8_rmac_mrafc_promiscuous | c.k_ra8_rmac_mrafc_perfect_unicast,
        ),
    );
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_rmac_mrafc_promiscuous | c.k_ra8_rmac_mrafc_perfect_unicast),
        rmac0.MRAFC,
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_rmac_set_rx_filter(c.k_ra8_rmac_port_count, c.k_ra8_rmac_mrafc_broadcast),
    );
}

test "rmac status read + clear" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));
    rmac0.MEIS = k_rmac_stamp_meis;
    rmac0.MMIS0 = k_rmac_stamp_mmis0;
    rmac0.MMIS1 = k_rmac_stamp_mmis1;
    rmac0.MMIS2 = k_rmac_stamp_mmis2;
    rmac0.MPIM = c.k_ra8_rmac_mpim_pls;

    var snap = std.mem.zeroes(c.ra8_rmac_status_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_get_status(c.k_ra8_rmac_port_0, &snap));
    try std.testing.expectEqual(@as(u32, 0xC0FFEE00), snap.err_status);
    try std.testing.expectEqual(@as(u32, 0x00001234), snap.mon_status[0]);
    try std.testing.expectEqual(@as(u32, 0x0000000F), snap.mon_status[1]);
    try std.testing.expectEqual(@as(u32, 0x00000005), snap.mon_status[2]);
    try std.testing.expectEqual(@as(u32, c.k_ra8_rmac_mpim_pls), snap.phy_monitor);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_rmac_clear_status(c.k_ra8_rmac_port_0, 0x00FF00FF, 0x00000FFF, 0x0000000F, 0x00000007),
    );
    try std.testing.expectEqual(@as(u32, 0xC000EE00), rmac0.MEIS);
    try std.testing.expectEqual(@as(u32, 0x00001000), rmac0.MMIS0);
    try std.testing.expectEqual(@as(u32, 0x00000000), rmac0.MMIS1);
    try std.testing.expectEqual(@as(u32, 0x00000000), rmac0.MMIS2);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_rmac_get_status(c.k_ra8_rmac_port_0, null));
}

test "rmac set link modes" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));

    const ifaces = [_]c.ra8_rmac_pis_t{ c.k_ra8_rmac_pis_mii, c.k_ra8_rmac_pis_gmii };
    const speeds = [_]c.ra8_rmac_lsc_t{
        c.k_ra8_rmac_lsc_10mbit,
        c.k_ra8_rmac_lsc_100mbit,
        c.k_ra8_rmac_lsc_1000mbit,
    };
    const duplexes = [_]c.ra8_rmac_duplex_t{ c.k_ra8_rmac_duplex_half, c.k_ra8_rmac_duplex_full };

    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));
    for (ifaces) |iface| {
        for (speeds) |speed| {
            for (duplexes) |duplex| {
                try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_set_link(c.k_ra8_rmac_port_0, iface, speed, duplex));
                const mpic = rmac0.MPIC;
                try std.testing.expectEqual(@as(u32, iface) & 0x7, mpic & 0x7);
                try std.testing.expectEqual(@as(u32, speed) & 0x7, (mpic >> 3) & 0x7);
                const pipp_expected: u32 = if (duplex == c.k_ra8_rmac_duplex_full) 1 else 0;
                try std.testing.expectEqual(pipp_expected, (mpic >> 9) & 0x1);
            }
        }
    }

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_rmac_set_link(c.k_ra8_rmac_port_0, 1, c.k_ra8_rmac_lsc_10mbit, c.k_ra8_rmac_duplex_full),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_rmac_set_link(c.k_ra8_rmac_port_0, c.k_ra8_rmac_pis_mii, c.k_ra8_rmac_lsc_count, c.k_ra8_rmac_duplex_full),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_rmac_set_link(c.k_ra8_rmac_port_count, c.k_ra8_rmac_pis_mii, c.k_ra8_rmac_lsc_10mbit, c.k_ra8_rmac_duplex_full),
    );
}

test "rmac frame size + vlan" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_set_frame_size(c.k_ra8_rmac_port_0, false, 64, 9018));
    const expected_e: u32 = (@as(u32, 9018) << 0) | (@as(u32, 64) << 16);
    try std.testing.expectEqual(expected_e, rmac0.MRFSCE);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_set_frame_size(c.k_ra8_rmac_port_0, true, 60, 1518));
    const expected_p: u32 = (@as(u32, 1518) << 0) | (@as(u32, 60) << 16);
    try std.testing.expectEqual(expected_p, rmac0.MRFSCP);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_set_frame_size(c.k_ra8_rmac_port_0, false, 9018, 64));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_set_frame_size(c.k_ra8_rmac_port_count, false, 64, 1518));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_set_vlan_framing(c.k_ra8_rmac_port_0, true, true));
    try std.testing.expectEqual(@as(u32, c.k_ra8_rmac_mtffc_dpad | c.k_ra8_rmac_mtffc_fcm), rmac0.MTFFC);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_set_vlan_framing(c.k_ra8_rmac_port_0, false, false));
    try std.testing.expectEqual(@as(u32, 0), rmac0.MTFFC);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_set_vlan_framing(c.k_ra8_rmac_port_count, true, true));
}

test "rmac pause + pfc" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_rmac_set_pause_frame(c.k_ra8_rmac_port_0, c.k_ra8_rmac_pause_mode_802_3x, 0xFFFF, 0x42, 0x1F),
    );
    const expected_mtpfc: u32 = (@as(u32, 0xFFFF) << 0) | (@as(u32, 0x42) << 16) | (@as(u32, 0x1F) << 27);
    try std.testing.expectEqual(expected_mtpfc, rmac0.MTPFC);
    try std.testing.expectEqual(@as(u32, 0), rmac0.MTPFC2);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_rmac_set_pause_frame(c.k_ra8_rmac_port_0, c.k_ra8_rmac_pause_mode_pfc, 0x1234, 0x10, 0x05),
    );
    try std.testing.expectEqual(@as(u32, 1 << 26), rmac0.MTPFC2);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_set_pfc_group(c.k_ra8_rmac_port_0, c.k_ra8_rmac_pfc_group_0, 0xAA));
    try std.testing.expectEqual(@as(u32, 0xAA), rmac0.MTPFC3[0]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_set_pfc_group(c.k_ra8_rmac_port_0, c.k_ra8_rmac_pfc_group_1, 0x55));
    try std.testing.expectEqual(@as(u32, 0x55), rmac0.MTPFC3[1]);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_set_pfc_group(c.k_ra8_rmac_port_0, c.k_ra8_rmac_pfc_group_count, 0xFF));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_set_pause_frame(c.k_ra8_rmac_port_count, c.k_ra8_rmac_pause_mode_pfc, 0, 0, 0));
}

test "rmac lpi + magic packet" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_set_lpi(c.k_ra8_rmac_port_0, true));
    try std.testing.expectEqual(@as(u32, c.k_ra8_rmac_meeec_lpitr), rmac0.MEEEC);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_set_lpi(c.k_ra8_rmac_port_0, false));
    try std.testing.expectEqual(@as(u32, 0), rmac0.MEEEC);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_set_magic_packet(c.k_ra8_rmac_port_0, true));
    try std.testing.expectEqual(@as(u32, c.k_ra8_rmac_mrgc_mpde), rmac0.MRGC & @as(u32, c.k_ra8_rmac_mrgc_mpde));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_set_magic_packet(c.k_ra8_rmac_port_0, false));
    try std.testing.expectEqual(@as(u32, 0), rmac0.MRGC & @as(u32, c.k_ra8_rmac_mrgc_mpde));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_set_lpi(c.k_ra8_rmac_port_count, true));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_set_magic_packet(c.k_ra8_rmac_port_count, true));
}

test "rmac loopback" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_set_loopback(c.k_ra8_rmac_port_0, true));
    try std.testing.expectEqual(@as(u32, c.k_ra8_rmac_mlbc_lbme), rmac0.MLBC);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_set_loopback(c.k_ra8_rmac_port_0, false));
    try std.testing.expectEqual(@as(u32, 0), rmac0.MLBC);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_set_loopback(c.k_ra8_rmac_port_count, true));
}

test "rmac ptp filter" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_set_ptp_filter(c.k_ra8_rmac_port_0, 5, 12, 0x88, true, true));
    const expected: u32 = 12 | (@as(u32, 0x88) << 8) | (@as(u32, 1) << 16) | (@as(u32, 1) << 17);
    try std.testing.expectEqual(expected, rmac0.MPFC[5]);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_rmac_set_ptp_filter(c.k_ra8_rmac_port_0, c.k_ra8_rmac_ptp_filter_count, 0, 0, false, false),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_rmac_set_ptp_filter(c.k_ra8_rmac_port_count, 0, 0, 0, false, false),
    );
}

test "rmac read stats" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));
    stampStatsCounters(rmac0);

    var s = std.mem.zeroes(c.ra8_rmac_stats_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_read_stats(c.k_ra8_rmac_port_0, &s));
    try std.testing.expectEqual(@as(u32, 0x10), s.pause_tx_manual);
    try std.testing.expectEqual(@as(u32, 0x14), s.eee_count);
    try std.testing.expectEqual(@as(u32, 0x21), s.pfc_tx_manual[1]);
    try std.testing.expectEqual(@as(u32, 0x31), s.pfc_tx_auto[1]);
    try std.testing.expectEqual(@as(u32, 0x47), s.pfc_rx[7]);
    try std.testing.expectEqual(@as(u32, 0x51), s.rx_hdr_crc_err);
    try std.testing.expectEqual(@as(u32, 0x66), s.rx_bytes_p_lower);
    try std.testing.expectEqual(@as(u32, 0x79), s.tx_bytes_p_lower);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_rmac_read_stats(c.k_ra8_rmac_port_0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_read_stats(c.k_ra8_rmac_port_count, &s));
}

test "rmac attach + dispatch" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_1, &cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_rmac_attach_handler(c.k_ra8_rmac_port_1, stubCb, @ptrFromInt(0xABCD)),
    );

    const rmac1: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_1));
    rmac1.MEIS = k_rmac_stamp_meis2;
    rmac1.MMIS0 = k_rmac_stamp_mmis02;
    rmac1.MMIS1 = k_rmac_stamp_mmis12;
    rmac1.MMIS2 = 0x00000003;

    c.ra8_rmac_dispatch(c.k_ra8_rmac_port_1);
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);
    try std.testing.expectEqual(@as(u32, 0x12345678), s_cb_last_err);
    try std.testing.expectEqual(@as(u32, 0x00000F00), s_cb_last_m0);
    try std.testing.expectEqual(@as(u32, 0x0000000A), s_cb_last_m1);
    try std.testing.expectEqual(@as(u32, 0x00000003), s_cb_last_m2);
    try std.testing.expectEqual(c.k_ra8_rmac_port_1, s_cb_last_port);

    try std.testing.expectEqual(@as(u32, 0), rmac1.MEIS);
    try std.testing.expectEqual(@as(u32, 0), rmac1.MMIS0);

    // Detach
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_attach_handler(c.k_ra8_rmac_port_1, null, null));
    rmac1.MEIS = k_rmac_stamp_meis3;
    c.ra8_rmac_dispatch(c.k_ra8_rmac_port_1);
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);

    // Bad port
    c.ra8_rmac_dispatch(c.k_ra8_rmac_port_count);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_attach_handler(c.k_ra8_rmac_port_count, stubCb, null));
}

test "rmac stop + resume" {
    prep();
    var cfg = defaultCfg();
    cfg.rx_filter = c.k_ra8_rmac_mrafc_unicast_match | c.k_ra8_rmac_mrafc_broadcast;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_enter_stop(c.k_ra8_rmac_port_0));
    try std.testing.expectEqual(@as(u32, 0), rmac0.MRAFC);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_exit_stop(c.k_ra8_rmac_port_0));
    try std.testing.expectEqual(@as(u32, cfg.rx_filter), rmac0.MRAFC);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_enter_stop(c.k_ra8_rmac_port_count));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_exit_stop(c.k_ra8_rmac_port_count));
}

test "rmac deinit" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_deinit(c.k_ra8_rmac_port_0));
    try std.testing.expectEqual(@as(u32, 0), rmac0.MRAFC);
    try std.testing.expectEqual(@as(u32, 0), rmac0.MEIE);
    try std.testing.expectEqual(@as(u32, 0), rmac0.MMIE0);
    try std.testing.expectEqual(@as(u32, 0), rmac0.MMIE1);
    try std.testing.expectEqual(@as(u32, 0), rmac0.MMIE2);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_deinit(c.k_ra8_rmac_port_count));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_rmac (per-port Ethernet MAC driver).
//! MAC-core public-API contract tests (init, filters, link modes, pause/PFC,
//! stats, dispatch, lifecycle).

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_regs = @import("ra8_regs");
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;
const rmac_regs = ra8_regs.rmac;

const RmacStatus = extern struct {
    err_status: u32 = 0,
    mon_status: [3]u32 = @splat(0),
    phy_monitor: u32 = 0,
    mrmac0: u32 = 0,
    mrmac1: u32 = 0,
};

const RmacStats = extern struct {
    pause_tx_manual: u32 = 0,
    pause_tx_auto: u32 = 0,
    pause_rx: u32 = 0,
    false_carrier: u32 = 0,
    eee_count: u32 = 0,
    pfc_tx_manual: [rmac_regs.ra8_rmac_pfc_group_count]u32 = @splat(0),
    pfc_tx_auto: [rmac_regs.ra8_rmac_pfc_group_count]u32 = @splat(0),
    pfc_rx: [rmac_regs.ra8_rmac_pfc_rx_count]u32 = @splat(0),
    rx_overflow: u32 = 0,
    rx_hdr_crc_err: u32 = 0,
    rx_good_e: u32 = 0,
    rx_good_p: u32 = 0,
    rx_broadcast: u32 = 0,
    rx_multicast: u32 = 0,
    rx_unicast: u32 = 0,
    rx_phy_err: u32 = 0,
    rx_nibble_err: u32 = 0,
    rx_fcs_err: u32 = 0,
    rx_final_frag_miss: u32 = 0,
    rx_c_frag_err: u32 = 0,
    rx_frag_count_err: u32 = 0,
    rx_filter_rejected: u32 = 0,
    rx_total: u32 = 0,
    rx_good_undersize: u32 = 0,
    rx_bad_undersize: u32 = 0,
    rx_good_oversize: u32 = 0,
    rx_bad_oversize: u32 = 0,
    rx_bytes_e_upper: u32 = 0,
    rx_bytes_e_lower: u32 = 0,
    rx_bytes_p_upper: u32 = 0,
    rx_bytes_p_lower: u32 = 0,
    tx_good_e: u32 = 0,
    tx_good_p: u32 = 0,
    tx_broadcast: u32 = 0,
    tx_multicast: u32 = 0,
    tx_unicast: u32 = 0,
    tx_error: u32 = 0,
    tx_bytes_e_upper: u32 = 0,
    tx_bytes_e_lower: u32 = 0,
    tx_bytes_p_upper: u32 = 0,
    tx_bytes_p_lower: u32 = 0,
};

const rmac_cfg_err_irq_enable: u32 = 0xCAFEBABE;
const rmac_cfg_mon0_irq_enable: u32 = 0x00001FFF;
const rmac_cfg_mon1_irq_enable: u32 = 0x0000000F;
const rmac_cfg_mon2_irq_enable: u32 = 0x00000007;
const rmac_stamp_meis: u32 = 0xC0FFEE00;
const rmac_stamp_mmis0: u32 = 0x00001234;
const rmac_stamp_mmis1: u32 = 0x0000000F;
const rmac_stamp_mmis2: u32 = 0x00000005;
const rmac_stamp_mapftct: u32 = 0x11;
const rmac_stamp_mpfrct: u32 = 0x12;
const rmac_stamp_mfcict: u32 = 0x13;
const rmac_stamp_meeect: u32 = 0x14;
const rmac_stamp_mmpcftct: u32 = 0x21;
const rmac_stamp_mapcftct: u32 = 0x30;
const rmac_stamp_mapcftct2: u32 = 0x31;
const rmac_lit_x40: u32 = 0x40;
const rmac_stamp_mrovfc: u32 = 0x50;
const rmac_stamp_mrhcrcec: u32 = 0x51;
const rmac_stamp_mrgfce: u32 = 0x52;
const rmac_stamp_mrgfcp: u32 = 0x53;
const rmac_stamp_mrbfc: u32 = 0x54;
const rmac_stamp_mrmfc: u32 = 0x55;
const rmac_stamp_mrufc: u32 = 0x56;
const rmac_stamp_mrpefc: u32 = 0x57;
const rmac_stamp_mrnefc: u32 = 0x58;
const rmac_stamp_mrfmefc: u32 = 0x59;
const rmac_stamp_mrffmefc: u32 = 0x5A;
const rmac_stamp_mrcfcefc: u32 = 0x5B;
const rmac_stamp_mrfcefc: u32 = 0x5C;
const rmac_stamp_mrrcfefc: u32 = 0x5D;
const rmac_stamp_mrfc: u32 = 0x5E;
const rmac_stamp_mrguefc: u32 = 0x5F;
const rmac_stamp_mrbuefc: u32 = 0x60;
const rmac_stamp_mrgoefc: u32 = 0x61;
const rmac_stamp_mrboefc: u32 = 0x62;
const rmac_stamp_mrxbceu: u32 = 0x63;
const rmac_stamp_mrxbcel: u32 = 0x64;
const rmac_stamp_mrxbcpu: u32 = 0x65;
const rmac_stamp_mrxbcpl: u32 = 0x66;
const rmac_stamp_mtgfce: u32 = 0x70;
const rmac_stamp_mtgfcp: u32 = 0x71;
const rmac_stamp_mtbfc: u32 = 0x72;
const rmac_stamp_mtmfc: u32 = 0x73;
const rmac_stamp_mtufc: u32 = 0x74;
const rmac_stamp_mtefc: u32 = 0x75;
const rmac_stamp_mtxbceu: u32 = 0x76;
const rmac_stamp_mtxbcel: u32 = 0x77;
const rmac_stamp_mtxbcpu: u32 = 0x78;
const rmac_stamp_mtxbcpl: u32 = 0x79;
const rmac_stamp_meis2: u32 = 0x12345678;
const rmac_stamp_mmis02: u32 = 0x00000F00;
const rmac_stamp_mmis12: u32 = 0x0000000A;
const rmac_stamp_meis3: u32 = 0x11111111;

var cb_count: u32 = 0;
var cb_last_err: u32 = 0;
var cb_last_m0: u32 = 0;
var cb_last_m1: u32 = 0;
var cb_last_m2: u32 = 0;
var cb_last_port: rmac_regs.Ra8RmacPort = rmac_regs.ra8_rmac_port_0;

fn stubCb(ctx: ?*anyopaque, port: rmac_regs.Ra8RmacPort, err: u32, m0: u32, m1: u32, m2: u32) callconv(.c) void {
    _ = ctx;
    cb_count += 1;
    cb_last_err = err;
    cb_last_m0 = m0;
    cb_last_m1 = m1;
    cb_last_m2 = m2;
    cb_last_port = port;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
    cb_count = 0;
    cb_last_err = 0;
    cb_last_m0 = 0;
    cb_last_m1 = 0;
    cb_last_m2 = 0;
    cb_last_port = rmac_regs.ra8_rmac_port_0;
}

fn defaultCfg() hal.eth.RmacConfig {
    var cfg: hal.eth.RmacConfig = std.mem.zeroInit(hal.eth.RmacConfig, .{});
    cfg.rx_filter = rmac_regs.ra8_rmac_mrafc_unicast_match;
    cfg.err_irq_enable = rmac_cfg_err_irq_enable;
    cfg.mon0_irq_enable = rmac_cfg_mon0_irq_enable;
    cfg.mon1_irq_enable = rmac_cfg_mon1_irq_enable;
    cfg.mon2_irq_enable = rmac_cfg_mon2_irq_enable;
    cfg.phy_interface = rmac_regs.ra8_rmac_pis_gmii;
    cfg.link_speed = rmac_regs.ra8_rmac_lsc_1000mbit;
    cfg.duplex = rmac_regs.ra8_rmac_duplex_full;
    return cfg;
}

fn stampRxCounters(reg: *volatile rmac_regs.RRmacRegs) void {
    reg.MMPFTCT = 0x10;
    reg.MAPFTCT = rmac_stamp_mapftct;
    reg.MPFRCT = rmac_stamp_mpfrct;
    reg.MFCICT = rmac_stamp_mfcict;
    reg.MEEECT = rmac_stamp_meeect;
    reg.MMPCFTCT[0] = 0x20;
    reg.MMPCFTCT[1] = rmac_stamp_mmpcftct;
    reg.MAPCFTCT[0] = rmac_stamp_mapcftct;
    reg.MAPCFTCT[1] = rmac_stamp_mapcftct2;
    var i: usize = 0;
    while (i < rmac_regs.ra8_rmac_pfc_rx_count) : (i += 1) {
        reg.MPCFRCT[i] = rmac_lit_x40 + @as(u32, @intCast(i));
    }
    reg.MROVFC = rmac_stamp_mrovfc;
    reg.MRHCRCEC = rmac_stamp_mrhcrcec;
    reg.MRGFCE = rmac_stamp_mrgfce;
    reg.MRGFCP = rmac_stamp_mrgfcp;
    reg.MRBFC = rmac_stamp_mrbfc;
    reg.MRMFC = rmac_stamp_mrmfc;
    reg.MRUFC = rmac_stamp_mrufc;
    reg.MRPEFC = rmac_stamp_mrpefc;
    reg.MRNEFC = rmac_stamp_mrnefc;
    reg.MRFMEFC = rmac_stamp_mrfmefc;
    reg.MRFFMEFC = rmac_stamp_mrffmefc;
    reg.MRCFCEFC = rmac_stamp_mrcfcefc;
    reg.MRFCEFC = rmac_stamp_mrfcefc;
    reg.MRRCFEFC = rmac_stamp_mrrcfefc;
    reg.MRFC = rmac_stamp_mrfc;
    reg.MRGUEFC = rmac_stamp_mrguefc;
    reg.MRBUEFC = rmac_stamp_mrbuefc;
    reg.MRGOEFC = rmac_stamp_mrgoefc;
    reg.MRBOEFC = rmac_stamp_mrboefc;
    reg.MRXBCEU = rmac_stamp_mrxbceu;
    reg.MRXBCEL = rmac_stamp_mrxbcel;
    reg.MRXBCPU = rmac_stamp_mrxbcpu;
    reg.MRXBCPL = rmac_stamp_mrxbcpl;
}

fn stampTxCounters(reg: *volatile rmac_regs.RRmacRegs) void {
    reg.MTGFCE = rmac_stamp_mtgfce;
    reg.MTGFCP = rmac_stamp_mtgfcp;
    reg.MTBFC = rmac_stamp_mtbfc;
    reg.MTMFC = rmac_stamp_mtmfc;
    reg.MTUFC = rmac_stamp_mtufc;
    reg.MTEFC = rmac_stamp_mtefc;
    reg.MTXBCEU = rmac_stamp_mtxbceu;
    reg.MTXBCEL = rmac_stamp_mtxbcel;
    reg.MTXBCPU = rmac_stamp_mtxbcpu;
    reg.MTXBCPL = rmac_stamp_mtxbcpl;
}

fn stampStatsCounters(reg: *volatile rmac_regs.RRmacRegs) void {
    stampRxCounters(reg);
    stampTxCounters(reg);
}

test "rmac init happy" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));
    try std.testing.expectEqual(@as(u32, rmac_regs.ra8_rmac_mrafc_unicast_match), rmac0.MRAFC);
    try std.testing.expectEqual(@as(u32, 0xCAFEBABE), rmac0.MEIE);
    try std.testing.expectEqual(@as(u32, 0x00001FFF), rmac0.MMIE0);
    try std.testing.expectEqual(@as(u32, 0x0000000F), rmac0.MMIE1);
    try std.testing.expectEqual(@as(u32, 0x00000007), rmac0.MMIE2);
}

test "rmac init null cfg" {
    prep();
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, null));
}

test "rmac init bad port" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_count, &cfg));
}

test "rmac init bad iface" {
    prep();
    var cfg = defaultCfg();
    cfg.phy_interface = 1; // 1 is Reserved
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
}

test "rmac init bad speed" {
    prep();
    var cfg = defaultCfg();
    cfg.link_speed = rmac_regs.ra8_rmac_lsc_count;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
}

test "rmac set mac address" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_1, &cfg));
    const mac: [rmac_regs.ra8_rmac_mac_byte_count]u8 = .{ 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_set_mac_address(rmac_regs.ra8_rmac_port_1, &mac));

    const expected_mrmac0: u32 = (@as(u32, 0x12) << 8) | 0x34;
    const expected_mrmac1: u32 = (@as(u32, 0x56) << 24) | (@as(u32, 0x78) << 16) | (@as(u32, 0x9A) << 8) | 0xBC;
    const rmac1: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_1));
    try std.testing.expectEqual(expected_mrmac0, rmac1.MRMAC0);
    try std.testing.expectEqual(expected_mrmac1, rmac1.MRMAC1);

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_rmac_set_mac_address(rmac_regs.ra8_rmac_port_1, null));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_set_mac_address(rmac_regs.ra8_rmac_port_count, &mac));
}

test "rmac set rx filter" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_rmac_set_rx_filter(
            rmac_regs.ra8_rmac_port_0,
            rmac_regs.ra8_rmac_mrafc_promiscuous | rmac_regs.ra8_rmac_mrafc_perfect_unicast,
        ),
    );
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));
    try std.testing.expectEqual(
        @as(u32, rmac_regs.ra8_rmac_mrafc_promiscuous | rmac_regs.ra8_rmac_mrafc_perfect_unicast),
        rmac0.MRAFC,
    );
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_rmac_set_rx_filter(rmac_regs.ra8_rmac_port_count, rmac_regs.ra8_rmac_mrafc_broadcast),
    );
}

test "rmac status read + clear" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));
    rmac0.MEIS = rmac_stamp_meis;
    rmac0.MMIS0 = rmac_stamp_mmis0;
    rmac0.MMIS1 = rmac_stamp_mmis1;
    rmac0.MMIS2 = rmac_stamp_mmis2;
    rmac0.MPIM = rmac_regs.ra8_rmac_mpim_pls;

    var snap: RmacStatus = .{};
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_get_status(rmac_regs.ra8_rmac_port_0, &snap));
    try std.testing.expectEqual(@as(u32, 0xC0FFEE00), snap.err_status);
    try std.testing.expectEqual(@as(u32, 0x00001234), snap.mon_status[0]);
    try std.testing.expectEqual(@as(u32, 0x0000000F), snap.mon_status[1]);
    try std.testing.expectEqual(@as(u32, 0x00000005), snap.mon_status[2]);
    try std.testing.expectEqual(@as(u32, rmac_regs.ra8_rmac_mpim_pls), snap.phy_monitor);

    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_rmac_clear_status(rmac_regs.ra8_rmac_port_0, 0x00FF00FF, 0x00000FFF, 0x0000000F, 0x00000007),
    );
    try std.testing.expectEqual(@as(u32, 0xC000EE00), rmac0.MEIS);
    try std.testing.expectEqual(@as(u32, 0x00001000), rmac0.MMIS0);
    try std.testing.expectEqual(@as(u32, 0x00000000), rmac0.MMIS1);
    try std.testing.expectEqual(@as(u32, 0x00000000), rmac0.MMIS2);

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_rmac_get_status(rmac_regs.ra8_rmac_port_0, null));
}

test "rmac set link modes" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));

    const ifaces = [_]rmac_regs.Ra8RmacPis{ rmac_regs.ra8_rmac_pis_mii, rmac_regs.ra8_rmac_pis_gmii };
    const speeds = [_]rmac_regs.Ra8RmacLsc{
        rmac_regs.ra8_rmac_lsc_10mbit,
        rmac_regs.ra8_rmac_lsc_100mbit,
        rmac_regs.ra8_rmac_lsc_1000mbit,
    };
    const duplexes = [_]rmac_regs.Ra8RmacDuplex{ rmac_regs.ra8_rmac_duplex_half, rmac_regs.ra8_rmac_duplex_full };

    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));
    for (ifaces) |iface| {
        for (speeds) |speed| {
            for (duplexes) |duplex| {
                try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_set_link(rmac_regs.ra8_rmac_port_0, iface, speed, duplex));
                const mpic = rmac0.MPIC;
                try std.testing.expectEqual(@as(u32, iface) & 0x7, mpic & 0x7);
                try std.testing.expectEqual(@as(u32, speed) & 0x7, (mpic >> 3) & 0x7);
                const pipp_expected: u32 = if (duplex == rmac_regs.ra8_rmac_duplex_full) 1 else 0;
                try std.testing.expectEqual(pipp_expected, (mpic >> 9) & 0x1);
            }
        }
    }

    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_rmac_set_link(rmac_regs.ra8_rmac_port_0, 1, rmac_regs.ra8_rmac_lsc_10mbit, rmac_regs.ra8_rmac_duplex_full),
    );
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_rmac_set_link(rmac_regs.ra8_rmac_port_0, rmac_regs.ra8_rmac_pis_mii, rmac_regs.ra8_rmac_lsc_count, rmac_regs.ra8_rmac_duplex_full),
    );
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_rmac_set_link(rmac_regs.ra8_rmac_port_count, rmac_regs.ra8_rmac_pis_mii, rmac_regs.ra8_rmac_lsc_10mbit, rmac_regs.ra8_rmac_duplex_full),
    );
}

test "rmac frame size + vlan" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_set_frame_size(rmac_regs.ra8_rmac_port_0, false, 64, 9018));
    const expected_e: u32 = (@as(u32, 9018) << 0) | (@as(u32, 64) << 16);
    try std.testing.expectEqual(expected_e, rmac0.MRFSCE);

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_set_frame_size(rmac_regs.ra8_rmac_port_0, true, 60, 1518));
    const expected_p: u32 = (@as(u32, 1518) << 0) | (@as(u32, 60) << 16);
    try std.testing.expectEqual(expected_p, rmac0.MRFSCP);

    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_set_frame_size(rmac_regs.ra8_rmac_port_0, false, 9018, 64));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_set_frame_size(rmac_regs.ra8_rmac_port_count, false, 64, 1518));

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_set_vlan_framing(rmac_regs.ra8_rmac_port_0, true, true));
    try std.testing.expectEqual(@as(u32, rmac_regs.ra8_rmac_mtffc_dpad | rmac_regs.ra8_rmac_mtffc_fcm), rmac0.MTFFC);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_set_vlan_framing(rmac_regs.ra8_rmac_port_0, false, false));
    try std.testing.expectEqual(@as(u32, 0), rmac0.MTFFC);
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_set_vlan_framing(rmac_regs.ra8_rmac_port_count, true, true));
}

test "rmac pause + pfc" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));

    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_rmac_set_pause_frame(rmac_regs.ra8_rmac_port_0, rmac_regs.ra8_rmac_pause_mode_802_3x, 0xFFFF, 0x42, 0x1F),
    );
    const expected_mtpfc: u32 = (@as(u32, 0xFFFF) << 0) | (@as(u32, 0x42) << 16) | (@as(u32, 0x1F) << 27);
    try std.testing.expectEqual(expected_mtpfc, rmac0.MTPFC);
    try std.testing.expectEqual(@as(u32, 0), rmac0.MTPFC2);

    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_rmac_set_pause_frame(rmac_regs.ra8_rmac_port_0, rmac_regs.ra8_rmac_pause_mode_pfc, 0x1234, 0x10, 0x05),
    );
    try std.testing.expectEqual(@as(u32, 1 << 26), rmac0.MTPFC2);

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_set_pfc_group(rmac_regs.ra8_rmac_port_0, rmac_regs.ra8_rmac_pfc_group_0, 0xAA));
    try std.testing.expectEqual(@as(u32, 0xAA), rmac0.MTPFC3[0]);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_set_pfc_group(rmac_regs.ra8_rmac_port_0, rmac_regs.ra8_rmac_pfc_group_1, 0x55));
    try std.testing.expectEqual(@as(u32, 0x55), rmac0.MTPFC3[1]);

    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_set_pfc_group(rmac_regs.ra8_rmac_port_0, rmac_regs.ra8_rmac_pfc_group_count, 0xFF));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_set_pause_frame(rmac_regs.ra8_rmac_port_count, rmac_regs.ra8_rmac_pause_mode_pfc, 0, 0, 0));
}

test "rmac lpi + magic packet" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_set_lpi(rmac_regs.ra8_rmac_port_0, true));
    try std.testing.expectEqual(@as(u32, rmac_regs.ra8_rmac_meeec_lpitr), rmac0.MEEEC);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_set_lpi(rmac_regs.ra8_rmac_port_0, false));
    try std.testing.expectEqual(@as(u32, 0), rmac0.MEEEC);

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_set_magic_packet(rmac_regs.ra8_rmac_port_0, true));
    try std.testing.expectEqual(@as(u32, rmac_regs.ra8_rmac_mrgc_mpde), rmac0.MRGC & @as(u32, rmac_regs.ra8_rmac_mrgc_mpde));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_set_magic_packet(rmac_regs.ra8_rmac_port_0, false));
    try std.testing.expectEqual(@as(u32, 0), rmac0.MRGC & @as(u32, rmac_regs.ra8_rmac_mrgc_mpde));

    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_set_lpi(rmac_regs.ra8_rmac_port_count, true));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_set_magic_packet(rmac_regs.ra8_rmac_port_count, true));
}

test "rmac loopback" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_set_loopback(rmac_regs.ra8_rmac_port_0, true));
    try std.testing.expectEqual(@as(u32, rmac_regs.ra8_rmac_mlbc_lbme), rmac0.MLBC);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_set_loopback(rmac_regs.ra8_rmac_port_0, false));
    try std.testing.expectEqual(@as(u32, 0), rmac0.MLBC);
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_set_loopback(rmac_regs.ra8_rmac_port_count, true));
}

test "rmac ptp filter" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_set_ptp_filter(rmac_regs.ra8_rmac_port_0, 5, 12, 0x88, true, true));
    const expected: u32 = 12 | (@as(u32, 0x88) << 8) | (@as(u32, 1) << 16) | (@as(u32, 1) << 17);
    try std.testing.expectEqual(expected, rmac0.MPFC[5]);

    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_rmac_set_ptp_filter(rmac_regs.ra8_rmac_port_0, rmac_regs.ra8_rmac_ptp_filter_count, 0, 0, false, false),
    );
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_rmac_set_ptp_filter(rmac_regs.ra8_rmac_port_count, 0, 0, 0, false, false),
    );
}

test "rmac read stats" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));
    stampStatsCounters(rmac0);

    var s: RmacStats = .{};
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_read_stats(rmac_regs.ra8_rmac_port_0, &s));
    try std.testing.expectEqual(@as(u32, 0x10), s.pause_tx_manual);
    try std.testing.expectEqual(@as(u32, 0x14), s.eee_count);
    try std.testing.expectEqual(@as(u32, 0x21), s.pfc_tx_manual[1]);
    try std.testing.expectEqual(@as(u32, 0x31), s.pfc_tx_auto[1]);
    try std.testing.expectEqual(@as(u32, 0x47), s.pfc_rx[7]);
    try std.testing.expectEqual(@as(u32, 0x51), s.rx_hdr_crc_err);
    try std.testing.expectEqual(@as(u32, 0x66), s.rx_bytes_p_lower);
    try std.testing.expectEqual(@as(u32, 0x79), s.tx_bytes_p_lower);

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_rmac_read_stats(rmac_regs.ra8_rmac_port_0, null));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_read_stats(rmac_regs.ra8_rmac_port_count, &s));
}

test "rmac attach + dispatch" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_1, &cfg));
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_rmac_attach_handler(rmac_regs.ra8_rmac_port_1, stubCb, @ptrFromInt(0xABCD)),
    );

    const rmac1: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_1));
    rmac1.MEIS = rmac_stamp_meis2;
    rmac1.MMIS0 = rmac_stamp_mmis02;
    rmac1.MMIS1 = rmac_stamp_mmis12;
    rmac1.MMIS2 = 0x00000003;

    hal.abi.ra8_rmac_dispatch(rmac_regs.ra8_rmac_port_1);
    try std.testing.expectEqual(@as(u32, 1), cb_count);
    try std.testing.expectEqual(@as(u32, 0x12345678), cb_last_err);
    try std.testing.expectEqual(@as(u32, 0x00000F00), cb_last_m0);
    try std.testing.expectEqual(@as(u32, 0x0000000A), cb_last_m1);
    try std.testing.expectEqual(@as(u32, 0x00000003), cb_last_m2);
    try std.testing.expectEqual(rmac_regs.ra8_rmac_port_1, cb_last_port);

    try std.testing.expectEqual(@as(u32, 0), rmac1.MEIS);
    try std.testing.expectEqual(@as(u32, 0), rmac1.MMIS0);

    // Detach
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_attach_handler(rmac_regs.ra8_rmac_port_1, null, null));
    rmac1.MEIS = rmac_stamp_meis3;
    hal.abi.ra8_rmac_dispatch(rmac_regs.ra8_rmac_port_1);
    try std.testing.expectEqual(@as(u32, 1), cb_count);

    // Bad port
    hal.abi.ra8_rmac_dispatch(rmac_regs.ra8_rmac_port_count);
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_attach_handler(rmac_regs.ra8_rmac_port_count, stubCb, null));
}

test "rmac stop + resume" {
    prep();
    var cfg = defaultCfg();
    cfg.rx_filter = rmac_regs.ra8_rmac_mrafc_unicast_match | rmac_regs.ra8_rmac_mrafc_broadcast;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_enter_stop(rmac_regs.ra8_rmac_port_0));
    try std.testing.expectEqual(@as(u32, 0), rmac0.MRAFC);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_exit_stop(rmac_regs.ra8_rmac_port_0));
    try std.testing.expectEqual(@as(u32, cfg.rx_filter), rmac0.MRAFC);
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_enter_stop(rmac_regs.ra8_rmac_port_count));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_exit_stop(rmac_regs.ra8_rmac_port_count));
}

test "rmac deinit" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_deinit(rmac_regs.ra8_rmac_port_0));
    try std.testing.expectEqual(@as(u32, 0), rmac0.MRAFC);
    try std.testing.expectEqual(@as(u32, 0), rmac0.MEIE);
    try std.testing.expectEqual(@as(u32, 0), rmac0.MMIE0);
    try std.testing.expectEqual(@as(u32, 0), rmac0.MMIE1);
    try std.testing.expectEqual(@as(u32, 0), rmac0.MMIE2);
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_deinit(rmac_regs.ra8_rmac_port_count));
}

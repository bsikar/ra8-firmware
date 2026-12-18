//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure logic, register offsets, and constants for the RA8D2 RMAC driver
//! (RA8FW-1528), ported from ra8_rmac.c.

pub const port_count: u8 = 2;
pub const port_bases = [port_count]usize{ 0x403C_B000, 0x403C_D000 };
pub const mstp_eswm: u16 = (2 << 8) | 30;

pub const pis_mii: u8 = 0;
pub const pis_gmii: u8 = 2;
pub const lsc_count: u8 = 5;
pub const ptp_filter_count: u8 = 16;
pub const pfc_group_count: u8 = 2;

pub const mdc_default_hz: u32 = 1_000_000;
pub const mdc_psmcs_max: u32 = 127;
pub const mdio_poll_budget: u32 = 100_000;

pub const off_mpsm: usize = 0x0000;
pub const off_mpic: usize = 0x0004;
pub const off_mioc: usize = 0x0010;
pub const off_mtffc: usize = 0x0020;
pub const off_mtpfc: usize = 0x0024;
pub const off_mtpfc2: usize = 0x0028;
pub const off_mtpfc30: usize = 0x0030;
pub const off_mrgc: usize = 0x0080;
pub const off_mrmac0: usize = 0x0084;
pub const off_mrmac1: usize = 0x0088;
pub const off_mrafc: usize = 0x008C;
pub const off_mrfsce: usize = 0x009C;
pub const off_mrfscp: usize = 0x00A0;
pub const off_mpfc0: usize = 0x0100;
pub const off_meeec: usize = 0x0184;
pub const off_mlbc: usize = 0x0188;
pub const off_meis: usize = 0x0200;
pub const off_meie: usize = 0x0204;
pub const off_meid: usize = 0x0208;
pub const off_mmis0: usize = 0x0210;
pub const off_mmie0: usize = 0x0214;
pub const off_mmid0: usize = 0x0218;
pub const off_mmis1: usize = 0x0220;
pub const off_mmie1: usize = 0x0224;
pub const off_mmid1: usize = 0x0228;
pub const off_mmis2: usize = 0x0230;
pub const off_mmie2: usize = 0x0234;
pub const off_mmid2: usize = 0x0238;

pub const mpsm_psme: u32 = 1;
pub const mmis1_pracs: u32 = 1 << 0;
pub const mmis1_pwacs: u32 = 1 << 1;
pub const mmis1_paacs: u32 = 1 << 2;

pub const mdio_op_c22_write: u8 = 1;
pub const mdio_op_c22_read: u8 = 2;
pub const mdio_op_c45_address: u8 = 0;
pub const mdio_op_c45_write: u8 = 1;
pub const mdio_op_c45_read: u8 = 3;

pub const mtffc_dpad: u32 = 1 << 0;
pub const mtffc_fcm: u32 = 1 << 1;
pub const mrgc_mpde: u32 = 1 << 3;
pub const mlbc_lbme: u32 = 1 << 0;
pub const meeec_lpitr: u32 = 1 << 0;
pub const duplex_full: u8 = 1;
pub const pause_mode_pfc: u8 = 1;
pub const mask_all: u32 = 0xFFFF_FFFF;

/// Clause-22/45 MDIO hold/capture timing in MPIC: PSMHT=4 (bits 26:24) and
/// PSMCT=7 (bits 30:28). Leaving both 0 causes MDIO reads to return 0xFFFF
/// on EK-RA8D2's GPY111 PHY after reset.
pub const mpic_mdio_timing: u32 = (4 << 24) | (7 << 28);
pub const mpic_mdio_timing_mask: u32 = (0x7 << 24) | (0x7 << 28);

/// Mirrors `ra8_rmac_config_t`.
pub const Config = extern struct {
    rx_filter: u32,
    err_irq_enable: u32,
    mon0_irq_enable: u32,
    mon1_irq_enable: u32,
    mon2_irq_enable: u32,
    phy_interface: u8,
    link_speed: u8,
    duplex: u8,
    eswclk_hz: u32,
    mdc_hz: u32,
};

comptime {
    if (@sizeOf(Config) != 32 or @offsetOf(Config, "phy_interface") != 20 or @offsetOf(Config, "eswclk_hz") != 24) {
        @compileError("ra8_rmac_config_t layout");
    }
}

pub fn portOk(port: u8) bool {
    return port < port_count;
}

pub fn pisOk(iface: u8) bool {
    return iface == pis_mii or iface == pis_gmii;
}

pub fn calcPsmcs(eswclk_hz: u32, mdc_hz: u32) u32 {
    if (eswclk_hz == 0 or mdc_hz == 0) return mdc_psmcs_max;
    var psmcs = (eswclk_hz / mdc_hz) / 2;
    if (psmcs == 0) psmcs = 1;
    psmcs -= 1;
    return @min(psmcs, mdc_psmcs_max);
}

pub fn makeMpic(iface: u8, speed: u8, duplex: u8, psmcs: u32) u32 {
    const pis: u32 = @as(u32, iface) & 0x7;
    const lsc: u32 = (@as(u32, speed) & 0x7) << 3;
    const pipp: u32 = if (duplex == duplex_full) (1 << 9) else 0;
    const psmcs_field: u32 = (psmcs & 0x7F) << 16;
    return pis | lsc | pipp | psmcs_field;
}

pub fn packMacWords(mac: *const [6]u8) struct { mrmac0: u32, mrmac1: u32 } {
    const m0 = ((@as(u32, mac[0]) << 8) | @as(u32, mac[1])) & 0xFFFF;
    const m1 = (@as(u32, mac[2]) << 24) |
        (@as(u32, mac[3]) << 16) |
        (@as(u32, mac[4]) << 8) |
        @as(u32, mac[5]);
    return .{ .mrmac0 = m0, .mrmac1 = m1 };
}

pub fn mpsmWord(pda: u8, pra: u8, op: u8, prd: u16, mff: bool) u32 {
    return ((@as(u32, pda) & 0x1F) << 3) |
        ((@as(u32, pra) & 0x1F) << 8) |
        ((@as(u32, op) & 0x3) << 13) |
        (@as(u32, prd) << 16) |
        (if (mff) @as(u32, 1 << 2) else @as(u32, 0)) |
        mpsm_psme;
}

pub fn extractPrd(mpsm: u32) u16 {
    return @truncate((mpsm >> 16) & 0xFFFF);
}

// --- tests ---

const std = @import("std");
const rmac = @This();

test "port and phy interface predicates" {
    try std.testing.expect(rmac.portOk(0));
    try std.testing.expect(rmac.portOk(1));
    try std.testing.expect(!rmac.portOk(2));
    try std.testing.expect(rmac.pisOk(rmac.pis_mii));
    try std.testing.expect(rmac.pisOk(rmac.pis_gmii));
    try std.testing.expect(!rmac.pisOk(1));
}

test "psmcs and mpic encoding" {
    try std.testing.expectEqual(@as(u32, 127), rmac.calcPsmcs(0, 1_000_000));
    try std.testing.expectEqual(@as(u32, 127), rmac.calcPsmcs(200_000_000, 0));
    try std.testing.expectEqual(@as(u32, 49), rmac.calcPsmcs(100_000_000, 1_000_000));
    try std.testing.expectEqual(@as(u32, 0), rmac.calcPsmcs(1_000_000, 1_000_000));

    const mpic = rmac.makeMpic(rmac.pis_gmii, 2, rmac.duplex_full, 49);
    try std.testing.expectEqual(@as(u32, 2 | (2 << 3) | (1 << 9) | (49 << 16)), mpic);
}

test "mac packing and mpsm encoding" {
    const mac = [6]u8{ 0x02, 0x11, 0x22, 0x33, 0x44, 0x55 };
    const w = rmac.packMacWords(&mac);
    try std.testing.expectEqual(@as(u32, 0x0211), w.mrmac0);
    try std.testing.expectEqual(@as(u32, 0x2233_4455), w.mrmac1);

    const mpsm = rmac.mpsmWord(3, 5, rmac.mdio_op_c45_write, 0xABCD, true);
    try std.testing.expectEqual(@as(u16, 0xABCD), rmac.extractPrd(mpsm));
    try std.testing.expectEqual(@as(u32, 1), mpsm & rmac.mpsm_psme);
    try std.testing.expectEqual(@as(u32, 1 << 2), mpsm & (1 << 2));
}

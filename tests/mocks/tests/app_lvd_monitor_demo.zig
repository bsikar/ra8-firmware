// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: LVD / PVD VCC-monitor bring-up (pure logic).
//! Mirrors examples/ek_ra8d2/lvd_monitor_demo/src/main.

const std = @import("std");
const soc = @import("ra8_regs");

const t_lvd_prcr_unlock: u16 = 0xA508;

fn computeOk(above: bool, crossed: bool) u8 {
    return if (above and !crossed) 1 else 0;
}

fn decodeAbove(sr: u8) bool {
    return (sr & @as(u8, @intCast(soc.lvd.ra8_lvd_sr_mask_mon))) != 0;
}

fn decodeCrossed(sr: u8) bool {
    return (sr & @as(u8, @intCast(soc.lvd.ra8_lvd_sr_mask_det))) != 0;
}

// MC/DC: Decision `above && !crossed` (2 conditions).
test "lvd_monitor_demo: ok = above && !crossed (MC/DC)" {
    try std.testing.expectEqual(@as(u8, 1), computeOk(true, false));
    try std.testing.expectEqual(@as(u8, 0), computeOk(false, false));
    try std.testing.expectEqual(@as(u8, 0), computeOk(true, true));
    try std.testing.expectEqual(@as(u8, 0), computeOk(false, true));
}

// PVD1SR.MON / PVD1SR.DET decode both bits independently.
test "lvd_monitor_demo: decode MON/DET from PVD1SR" {
    const sr_above: u8 = @intCast(soc.lvd.ra8_lvd_sr_mask_mon);
    const sr_cross: u8 = @intCast(soc.lvd.ra8_lvd_sr_mask_det);

    try std.testing.expect(decodeAbove(sr_above));
    try std.testing.expect(!decodeAbove(0));
    try std.testing.expect(decodeCrossed(sr_cross));
    try std.testing.expect(!decodeCrossed(0));

    try std.testing.expectEqual(@as(u8, 1), computeOk(decodeAbove(sr_above), decodeCrossed(sr_above)));
    const sr_brownout: u8 = @intCast(soc.lvd.ra8_lvd_sr_mask_det);
    try std.testing.expectEqual(@as(u8, 0), computeOk(decodeAbove(sr_brownout), decodeCrossed(sr_brownout)));
}

// PRCR unlock word carries the 0xA5 key + PRC3 bit.
test "lvd_monitor_demo: PRCR unlock = key | PRC3 (0xA508)" {
    const composed: u16 = @intCast(soc.system.ra8_prcr_key | soc.system.ra8_prcr_grp3_pvd);
    try std.testing.expectEqual(t_lvd_prcr_unlock, composed);
    try std.testing.expectEqual(@as(u16, @intCast(soc.system.ra8_prcr_key)), composed & 0xFF00);
    try std.testing.expect((composed & @as(u16, @intCast(soc.system.ra8_prcr_grp3_pvd))) != 0);
    try std.testing.expectEqual(@as(u16, @intCast(soc.system.ra8_prcr_key)), @as(u16, @intCast(soc.system.ra8_prcr_lock_all)));
}

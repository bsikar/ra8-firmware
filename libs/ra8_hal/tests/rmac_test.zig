const std = @import("std");
const rmac = @import("rmac");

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

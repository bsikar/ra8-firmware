//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const mt = @import("mipi_phy_timing");

test "computeFreq matches HUM 64.2.2 formula" {
    const pll: mt.Pll = .{ .idiv = 0, .pmul = 1, .nfmul = 3, .nmul_int = 100 };
    try std.testing.expectEqual(@as(u32, 1206), mt.computeFreq(&pll, 24));
    const pll_third: mt.Pll = .{ .idiv = 1, .pmul = 2, .nfmul = 1, .nmul_int = 150 };
    try std.testing.expectEqual(@as(u32, 450), mt.computeFreq(&pll_third, 24));
}

test "findTiming resolves DSI and CSI buckets and rejects bad inputs" {
    try std.testing.expectEqual(@as(usize, 36), mt.dsi_table.len);
    try std.testing.expectEqual(@as(usize, 48), mt.csi_table.len);
    const t_dsi = try mt.findTiming(mt.mode_dsi_host, 125, 95);
    try std.testing.expectEqual(@as(u32, 0x000124F9), t_dsi.tinit);
    try std.testing.expectEqual(@as(u8, 0x58), t_dsi.tclkpost);
    const t_csi = try mt.findTiming(mt.mode_csi_device, 50, 720);
    try std.testing.expectEqual(@as(u32, 0x00007531), t_csi.tinit);
    try std.testing.expectError(error.InvalidArg, mt.findTiming(2, 125, 100));
    try std.testing.expectError(error.InvalidArg, mt.findTiming(mt.mode_dsi_host, 125, 79));
    try std.testing.expectError(error.InvalidArg, mt.findTiming(mt.mode_dsi_host, 125, 721));
    try std.testing.expectError(error.NotSupported, mt.findTiming(mt.mode_dsi_host, 99, 100));
}

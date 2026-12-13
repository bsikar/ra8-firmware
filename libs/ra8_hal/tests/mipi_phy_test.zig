//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const phy = @import("mipi_phy");
const timing = phy.timing;

const MockHw = struct {
    regs: [32]u32 = @splat(0),
    unstopped_mode: ?u8 = null,

    pub fn read32(self: *MockHw, off: usize) u32 {
        if (off == phy.off_sfr) return phy.sfr_ready_mask;
        return self.regs[off >> 2];
    }
    pub fn write32(self: *MockHw, off: usize, val: u32) void {
        self.regs[off >> 2] = val;
    }
    pub fn unstopMstp(self: *MockHw, mode: u8) void {
        self.unstopped_mode = mode;
    }
    pub fn logInfo(_: *MockHw, _: [*:0]const u8) void {}
    pub fn logNull(_: *MockHw, _: [*:0]const u8) void {}
    pub fn logErr(_: *MockHw, _: [*:0]const u8, _: u16) void {}
};

test "init programs DSI host registers and rejects bad lanes" {
    var hw = MockHw{};
    var s = phy.State{};
    const t: timing.Timing = .{
        .tinit = 0x1234, .tclkprep = 1, .tclksett = 2, .tclkmiss = 3,
        .thsprep = 4, .thssett = 5, .tclkzero = 6, .tclkpre = 7,
        .tclkpost = 8, .tclktrl = 9, .thszero = 10, .thstrl = 11,
        .thsexit = 12, .tlpx = 13,
    };
    const cfg: phy.Config = .{
        .mode = phy.mode_dsi_host, .pclka_mhz = 100, .line_rate_mbps = 400,
        .lane_count = 2, .clk_mode = phy.clk_continuous, .eotp = phy.eotp_enabled,
        .pll = .{ .idiv = 0, .pmul = 1, .nfmul = 0, .nmul_int = 80 },
        .escdiv = 5, .p_timing = &t,
    };
    try std.testing.expectEqual(@as(u16, 0), phy.init(&hw, &s, &cfg));
    try std.testing.expectEqual(@as(?u8, phy.mode_dsi_host), hw.unstopped_mode);
    try std.testing.expectEqual(phy.ocr_dphyen, hw.regs[phy.off_ocr >> 2]);
    try std.testing.expectEqual(@as(u32, 99), hw.regs[phy.off_refcr >> 2]);

    var bad = cfg;
    bad.lane_count = 4;
    try std.testing.expectEqual(@as(u16, 0x107), phy.init(&hw, &s, &bad));
}

test "lane count and enable state track constraints" {
    var s = phy.State{};
    try std.testing.expectEqual(@as(u16, 0), phy.setLaneCount(&s, 1));
    try std.testing.expect(!phy.isLaneEnabled(&s, phy.lane_d1));
    try std.testing.expectEqual(@as(u16, 0x103), phy.setLaneEnable(&s, phy.lane_d1, true));
    try std.testing.expectEqual(@as(u16, 0x107), phy.setLaneEnable(&s, phy.lane_d2, true));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const a = @import("adc");

const Hw = struct {
    mem: [0x2300 / 4]u32 = @splat(0),

    pub fn read32(self: *Hw, off: usize) u32 {
        return self.mem[off / 4];
    }
    pub fn write32(self: *Hw, off: usize, val: u32) void {
        self.mem[off / 4] = val;
    }
};

const Ops = struct {
    mstp_id: u16 = 0,
    pub fn mstpEnable(self: *Ops, id: u16) u16 {
        self.mstp_id = id;
        return 0;
    }
    pub fn mstpDisable(_: *Ops, _: u16) u16 {
        return 0;
    }
    pub fn startupWait(_: *Ops) void {}
    pub fn info(_: *Ops, _: [*:0]const u8) void {}
    pub fn err(_: *Ops, _: [*:0]const u8) void {}
    pub fn errCode(_: *Ops, _: [*:0]const u8, _: u16) void {}
};

test "adc init, readChannel, resolution, and scan groups" {
    var hw = Hw{};
    var ops = Ops{};
    var st = a.State{};
    try std.testing.expectEqual(a.ok, a.init(&hw, &ops, &st));
    try std.testing.expectEqual(a.mstp_adc16h, ops.mstp_id);

    hw.write32(a.addr(2), 0x1234);
    var raw: u16 = 0;
    try std.testing.expectEqual(a.ok, a.readChannel(&hw, &ops, 2, &raw));
    try std.testing.expectEqual(@as(u16, 0x1234), raw);
    try std.testing.expectEqual(a.out_of_range, a.readChannel(&hw, &ops, 23, &raw));

    const cfg = a.ScanGroupCfg{ .num_channels = 2, .channels = .{ 1, 3, 0, 0, 0, 0, 0, 0 }, .trigger = 1 };
    try std.testing.expectEqual(a.ok, a.configureScanGroup(&hw, &ops, &st, 2, &cfg));
    hw.write32(a.addr(1), 0x0AA0);
    hw.write32(a.addr(3), 0x0550);
    var buf: [4]u16 = undefined;
    var cnt: u8 = 0;
    try std.testing.expectEqual(a.ok, a.readGroupResults(&hw, &ops, &st, 2, &buf, &cnt));
    try std.testing.expectEqual(@as(u8, 2), cnt);
    try std.testing.expectEqual(@as(u16, 0x0AA0), buf[0]);
    try std.testing.expectEqual(@as(u16, 0x0550), buf[1]);
}

test "adc compare window, oversampling, and configured init guards" {
    var hw = Hw{};
    var ops = Ops{};
    var st = a.State{};
    const bad = a.AdcCfg{ .right_aligned = false };
    try std.testing.expectEqual(a.not_supported, a.initConfigured(&hw, &ops, &st, &bad));

    try std.testing.expectEqual(a.invalid_arg, a.setCompareWindow(&hw, 0, 500, 100));
    try std.testing.expectEqual(a.ok, a.setCompareWindow(&hw, 5, 100, 500));
    try std.testing.expectEqual(@as(u32, (500 << 16) | 100), hw.read32(a.adcmptbr(5)));
    try std.testing.expectEqual(a.ok, a.setOversampling(&hw, &ops, 4, 2));
    try std.testing.expectEqual(@as(u32, 0x0402), hw.read32(a.addopcrb(4)) & 0xF03);
}

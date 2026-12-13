//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const ecm = @import("usb_hcdc_ecm");

const FakeOps = struct {
    fail_cfg_call: u8 = 0xFF,
    cfg_calls: u8 = 0,

    pub fn hostInit(_: *FakeOps, _: u8) u16 {
        return 0;
    }
    pub fn hostDeinit(_: *FakeOps, _: u8) u16 {
        return 0;
    }
    pub fn hostSetUact(_: *FakeOps, _: u8, _: bool) u16 {
        return 0;
    }
    pub fn hostBusReset(_: *FakeOps, _: u8, _: bool) u16 {
        return 0;
    }
    pub fn hostSetupRequest(_: *FakeOps, _: u8, _: anytype) u16 {
        return 0;
    }
    pub fn setAddress(_: *FakeOps, _: u8, _: u8) u16 {
        return 0;
    }
    pub fn configureEndpoint(self: *FakeOps, _: u8, _: u8, _: u8, _: u8, _: u8, _: u16) u16 {
        self.cfg_calls += 1;
        return if (self.cfg_calls == self.fail_cfg_call) 0x204 else 0;
    }
    pub fn queueIn(_: *FakeOps, _: u8, _: u8, _: ?[*]const u8, _: u16) u16 {
        return 0;
    }
    pub fn queueOut(_: *FakeOps, _: u8, _: u8, _: [*]u8, inout_len: *u16, _: bool) u16 {
        inout_len.* = 64;
        return 0;
    }
    pub fn infoVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
    pub fn err(_: *FakeOps, _: [*:0]const u8) void {}
    pub fn errVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
};

test "hcdc_ecm step, pipe-failure seams (call 1 and call 2), parseMac, filters" {
    var ops = FakeOps{};
    var st = ecm.State{};
    try std.testing.expectEqual(ecm.ok, ecm.init(&ops, &st, 1));

    ops.fail_cfg_call = 1;
    var i: usize = 0;
    while (i < 9) : (i += 1) try std.testing.expectEqual(ecm.ok, ecm.step(&ops, &st));
    try std.testing.expectEqual(@as(u16, 0x204), ecm.step(&ops, &st));

    ops.cfg_calls = 0;
    ops.fail_cfg_call = 2;
    try std.testing.expectEqual(@as(u16, 0x204), ecm.step(&ops, &st));

    ops.fail_cfg_call = 0xFF;
    try std.testing.expectEqual(ecm.ok, ecm.step(&ops, &st));
    try std.testing.expect(st.attached);

    var mac: [6]u8 = @splat(0);
    try std.testing.expectEqual(ecm.ok, ecm.parseMac(&ops, "001122aAbBcC", &mac));
    try std.testing.expectEqualSlices(u8, &.{ 0x00, 0x11, 0x22, 0xAA, 0xBB, 0xCC }, &mac);
    try std.testing.expectEqual(ecm.err_invalid_arg, ecm.parseMac(&ops, "001122zzbbcc", &mac));

    try std.testing.expectEqual(ecm.ok, ecm.setPacketFilter(&ops, &st, ecm.filter_all));
    try std.testing.expectEqual(ecm.err_invalid_arg, ecm.setPacketFilter(&ops, &st, 0x8000));
    try std.testing.expectEqual(ecm.err_invalid_arg, ecm.sendFrame(&ops, &st, "x", 1515));
    try std.testing.expectEqual(ecm.ok, ecm.close(&ops, &st));
}

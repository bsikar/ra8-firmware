//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const hcdc = @import("usb_hcdc");

const FakeOps = struct {
    fail_cfg_call: u8 = 0xFF,
    cfg_calls: u8 = 0,
    setups: u32 = 0,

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
    pub fn hostSetupRequest(self: *FakeOps, _: u8, _: anytype) u16 {
        self.setups += 1;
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
        inout_len.* = 2;
        return 0;
    }
    pub fn infoVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
    pub fn err(_: *FakeOps, _: [*:0]const u8) void {}
    pub fn errVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
};

test "hcdc step, pipe-failure seams (call 1 and call 2), send/recv, line coding" {
    var ops = FakeOps{};
    var st = hcdc.State{};
    try std.testing.expectEqual(hcdc.ok, hcdc.init(&ops, &st, 1));

    ops.fail_cfg_call = 1;
    var i: usize = 0;
    while (i < 7) : (i += 1) try std.testing.expectEqual(hcdc.ok, hcdc.step(&ops, &st));
    try std.testing.expectEqual(@as(u16, 0x204), hcdc.step(&ops, &st));

    ops.cfg_calls = 0;
    ops.fail_cfg_call = 2;
    try std.testing.expectEqual(@as(u16, 0x204), hcdc.step(&ops, &st));

    ops.fail_cfg_call = 0xFF;
    try std.testing.expectEqual(hcdc.ok, hcdc.step(&ops, &st));
    try std.testing.expect(st.attached);

    try std.testing.expectEqual(hcdc.ok, hcdc.send(&ops, &st, "hi", 2));
    var rx: [8]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(hcdc.ok, hcdc.recv(&ops, &st, &rx, 8, &got));
    try std.testing.expectEqual(@as(u16, 2), got);
    try std.testing.expectEqual(hcdc.ok, hcdc.setLineCoding(&ops, &st, 115200, 0, 0));
    try std.testing.expectEqual(hcdc.err_invalid_arg, hcdc.setLineCoding(&ops, &st, 0, 0, 0));
    try std.testing.expectEqual(hcdc.ok, hcdc.close(&ops, &st));
}

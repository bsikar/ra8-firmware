//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const hhid = @import("usb_hhid");

const FakeOps = struct {
    fail_cfg_call: u8 = 0xFF,
    cfg_calls: u8 = 0,
    setups: u32 = 0,
    qout_len: u16 = 4,

    pub fn pick(_: *FakeOps, _: u8) ?*const FakeOps {
        return null;
    }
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
    pub fn queueOut(self: *FakeOps, _: u8, _: u8, buf: [*]u8, inout_len: *u16, _: bool) u16 {
        const n = @min(inout_len.*, self.qout_len);
        @memset(buf[0..n], 0xAA);
        inout_len.* = n;
        return 0;
    }
    pub fn infoVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
    pub fn err(_: *FakeOps, _: [*:0]const u8) void {}
    pub fn errVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
};

test "hhid lifecycle, step machine, pipe-failure seam, and transfers" {
    var ops = FakeOps{};
    var st = hhid.State{};
    try std.testing.expectEqual(hhid.err_invalid_arg, hhid.init(&ops, &st, 9));
    try std.testing.expectEqual(hhid.ok, hhid.init(&ops, &st, 0));

    // Pipe config failure leg (ported from test_ra8_usb_hhid_pipe_cov.c)
    ops.fail_cfg_call = 1;
    var i: usize = 0;
    while (i < 7) : (i += 1) try std.testing.expectEqual(hhid.ok, hhid.step(&ops, &st));
    try std.testing.expectEqual(@as(u16, 0x204), hhid.step(&ops, &st));

    ops.fail_cfg_call = 0xFF;
    try std.testing.expectEqual(hhid.ok, hhid.step(&ops, &st));
    try std.testing.expectEqual(hhid.ok, hhid.step(&ops, &st));
    try std.testing.expect(st.attached);

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(hhid.ok, hhid.getInputReport(&ops, &st, &buf, 8, &got));
    try std.testing.expectEqual(@as(u16, 4), got);
    try std.testing.expectEqual(hhid.ok, hhid.setProtocol(&ops, &st, 1));
    try std.testing.expectEqual(hhid.err_invalid_arg, hhid.setProtocol(&ops, &st, 9));
    try std.testing.expectEqual(hhid.ok, hhid.close(&ops, &st));
}

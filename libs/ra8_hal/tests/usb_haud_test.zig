//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const haud = @import("usb_haud");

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
        inout_len.* = 16;
        return 0;
    }
    pub fn infoVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
    pub fn err(_: *FakeOps, _: [*:0]const u8) void {}
    pub fn errVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
};

test "haud step, pipe failure seam, format/volume/mute, samples" {
    var ops = FakeOps{};
    var st = haud.State{};
    try std.testing.expectEqual(haud.ok, haud.init(&ops, &st, 1));

    ops.fail_cfg_call = 1;
    var i: usize = 0;
    while (i < 7) : (i += 1) try std.testing.expectEqual(haud.ok, haud.step(&ops, &st));
    try std.testing.expectEqual(@as(u16, 0x204), haud.step(&ops, &st));

    ops.fail_cfg_call = 0xFF;
    try std.testing.expectEqual(haud.ok, haud.step(&ops, &st));
    try std.testing.expect(st.attached);

    try std.testing.expectEqual(haud.err_invalid_arg, haud.setFormat(&ops, &st, 0, 16, 48000));
    try std.testing.expectEqual(haud.err_invalid_arg, haud.setFormat(&ops, &st, 2, 16, 4000));
    try std.testing.expectEqual(haud.ok, haud.setFormat(&ops, &st, 2, 24, 96000));
    try std.testing.expectEqual(haud.ok, haud.setVolume(&ops, &st, 0, -512));
    try std.testing.expectEqual(haud.ok, haud.setMute(&ops, &st, 0, true));

    const pcm: [32]u8 = @splat(0x11);
    try std.testing.expectEqual(haud.ok, haud.sendSamples(&ops, &st, &pcm, 32));
    var rx: [32]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(haud.err_invalid_state, haud.recvSamples(&ops, &st, &rx, 32, &got));
    st.device.iso_in_ep = 2;
    try std.testing.expectEqual(haud.ok, haud.recvSamples(&ops, &st, &rx, 32, &got));
    try std.testing.expectEqual(@as(u16, 16), got);
    try std.testing.expectEqual(haud.ok, haud.close(&ops, &st));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB host Audio 1.0 class driver (was ra8_usb_haud.c).

const hc = @import("usb_host_ctrl.zig");

pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_invalid_state: u16 = 0x104;
pub const err_hw_init_failed: u16 = 0x201;
pub const err_null_ptr: u16 = 0x504;

pub const pipe_iso_in: u8 = 1;
pub const pipe_iso_out: u8 = 2;

pub const HaudDevice = extern struct {
    device_address: u8 = 0,
    ac_interface: u8 = 0,
    as_interface: u8 = 0,
    feature_unit_id: u8 = 0,
    iso_in_ep: u8 = 0,
    iso_out_ep: u8 = 0,
    channel_count: u8 = 0,
    bits_per_sample: u8 = 0,
    iso_in_max_packet: u16 = 0,
    iso_out_max_packet: u16 = 0,
    vendor_id: u16 = 0,
    product_id: u16 = 0,
    sample_rate_min_hz: u32 = 0,
    sample_rate_max_hz: u32 = 0,
};

pub const AttachFn = *const fn (?*anyopaque, *const HaudDevice) callconv(.c) void;

pub const State = struct {
    initialized: bool = false,
    attached: bool = false,
    speed: u8 = 0,
    step: u8 = 0,
    attach_cb: ?AttachFn = null,
    attach_ctx: ?*anyopaque = null,
    device: HaudDevice = .{},
};

fn isoMaxPacket(speed: u8) u16 {
    return if (speed == 1) 1024 else 1023;
}

fn configurePipes(ops: anytype, st: *const State) u16 {
    var err: u16 = ok;
    if (st.device.iso_out_ep != 0) {
        err = ops.configureEndpoint(st.speed, pipe_iso_out, st.device.iso_out_ep, 0, 2, st.device.iso_out_max_packet);
        if (err != ok) {
            ops.errVal("haud: iso-out cfg", err);
            return err;
        }
    }
    if (st.device.iso_in_ep != 0) {
        err = ops.configureEndpoint(st.speed, pipe_iso_in, st.device.iso_in_ep, 1, 2, st.device.iso_in_max_packet);
    }
    return err;
}

fn walkConfig(st: *State) void {
    st.device.device_address = 1;
    st.device.ac_interface = 0;
    st.device.as_interface = 1;
    st.device.feature_unit_id = 2;
    st.device.iso_out_ep = 1;
    st.device.iso_in_ep = 0;
    st.device.channel_count = 2;
    st.device.bits_per_sample = 16;
    st.device.iso_out_max_packet = isoMaxPacket(st.speed);
    st.device.iso_in_max_packet = 0;
    st.device.sample_rate_min_hz = 48_000;
    st.device.sample_rate_max_hz = 48_000;
}

fn preflight(st: *const State) u16 {
    if (!st.initialized or !st.attached) return err_invalid_state;
    return ok;
}

fn formatOk(channels: u8, bits: u8, rate: u32) bool {
    return channels >= 1 and channels <= 8 and bits >= 8 and bits <= 32 and rate >= 8_000 and rate <= 192_000;
}

pub fn init(ops: anytype, st: *State, speed: u8) u16 {
    if (speed != 0 and speed != 1) return err_invalid_arg;
    const usb_err = ops.hostInit(speed);
    if (usb_err != ok) {
        ops.errVal("ra8_usb_host_init failed", usb_err);
        return err_hw_init_failed;
    }
    st.speed = speed;
    st.step = 0;
    st.attached = false;
    st.attach_cb = null;
    st.attach_ctx = null;
    st.device = .{};
    st.initialized = true;
    ops.infoVal("host-Audio ready", speed);
    return ok;
}

pub fn close(ops: anytype, st: *State) u16 {
    if (!st.initialized) return err_invalid_state;
    _ = ops.hostSetUact(st.speed, false);
    const err = ops.hostDeinit(st.speed);
    st.initialized = false;
    st.attached = false;
    st.attach_cb = null;
    st.attach_ctx = null;
    st.step = 0;
    return err;
}

pub fn attachCallback(st: *State, on_attach: ?AttachFn, ctx: ?*anyopaque) u16 {
    if (!st.initialized) return err_invalid_state;
    st.attach_cb = on_attach;
    st.attach_ctx = ctx;
    return ok;
}

pub fn setFormat(ops: anytype, st: *State, channels: u8, bits: u8, rate: u32) u16 {
    const pre = preflight(st);
    if (pre != ok) return pre;
    if (!formatOk(channels, bits, rate)) return err_invalid_arg;

    st.device.channel_count = channels;
    st.device.bits_per_sample = bits;
    st.device.sample_rate_min_hz = rate;
    st.device.sample_rate_max_hz = rate;
    const target_ep = if (st.device.iso_out_ep != 0) st.device.iso_out_ep else st.device.iso_in_ep;
    const setup = hc.SetupPacket{
        .bm_request_type = 0x22,
        .b_request = 0x01,
        .w_value = 0x0100,
        .w_index = target_ep,
        .w_length = 3,
    };
    return ops.hostSetupRequest(st.speed, &setup);
}

pub fn setVolume(ops: anytype, st: *const State, channel: u8, _: i16) u16 {
    const pre = preflight(st);
    if (pre != ok) return pre;
    const setup = hc.SetupPacket{
        .bm_request_type = 0x21,
        .b_request = 0x01,
        .w_value = 0x0200 | @as(u16, channel),
        .w_index = (@as(u16, st.device.feature_unit_id) << 8) | st.device.ac_interface,
        .w_length = 2,
    };
    return ops.hostSetupRequest(st.speed, &setup);
}

pub fn setMute(ops: anytype, st: *const State, channel: u8, _: bool) u16 {
    const pre = preflight(st);
    if (pre != ok) return pre;
    const setup = hc.SetupPacket{
        .bm_request_type = 0x21,
        .b_request = 0x01,
        .w_value = 0x0100 | @as(u16, channel),
        .w_index = (@as(u16, st.device.feature_unit_id) << 8) | st.device.ac_interface,
        .w_length = 1,
    };
    return ops.hostSetupRequest(st.speed, &setup);
}

pub fn sendSamples(ops: anytype, st: *const State, buf_opt: ?[*]const u8, len_bytes: u16) u16 {
    const buf = buf_opt orelse return err_null_ptr;
    const pre = preflight(st);
    if (pre != ok) return pre;
    if (len_bytes == 0) return err_invalid_arg;
    if (st.device.iso_out_ep == 0) return err_invalid_state;
    return ops.queueIn(st.speed, pipe_iso_out, buf, len_bytes);
}

pub fn recvSamples(ops: anytype, st: *const State, buf_opt: ?[*]u8, max_len: u16, got_opt: ?*u16) u16 {
    const buf = buf_opt orelse {
        ops.err("recv_samples: buf");
        return err_null_ptr;
    };
    const got = got_opt orelse {
        ops.err("recv_samples: got_len_bytes");
        return err_null_ptr;
    };
    const pre = preflight(st);
    if (pre != ok) return pre;
    if (max_len == 0) return err_invalid_arg;
    if (st.device.iso_in_ep == 0) return err_invalid_state;
    var inout_len = max_len;
    const err = ops.queueOut(st.speed, pipe_iso_in, buf, &inout_len, true);
    got.* = if (err == ok) inout_len else 0;
    return err;
}

pub fn step(ops: anytype, st: *State) u16 {
    if (!st.initialized) return err_invalid_state;
    switch (st.step) {
        0 => {
            st.step = 1;
            return ops.hostBusReset(st.speed, true);
        },
        1 => {
            const rel = ops.hostBusReset(st.speed, false);
            if (rel != ok) return rel;
            st.step = 2;
            const s = hc.SetupPacket{ .bm_request_type = 0x00, .b_request = 0x05, .w_value = 1, .w_index = 0, .w_length = 0 };
            return ops.hostSetupRequest(st.speed, &s);
        },
        2 => {
            const addr_err = ops.setAddress(st.speed, 1);
            if (addr_err != ok) return addr_err;
            st.step = 3;
            const s = hc.SetupPacket{ .bm_request_type = 0x80, .b_request = 0x06, .w_value = 0x0100, .w_index = 0, .w_length = 18 };
            return ops.hostSetupRequest(st.speed, &s);
        },
        3 => {
            st.step = 4;
            const s = hc.SetupPacket{ .bm_request_type = 0x80, .b_request = 0x06, .w_value = 0x0200, .w_index = 0, .w_length = 9 };
            return ops.hostSetupRequest(st.speed, &s);
        },
        4 => {
            walkConfig(st);
            st.step = 5;
            const s = hc.SetupPacket{ .bm_request_type = 0x00, .b_request = 0x09, .w_value = 1, .w_index = 0, .w_length = 0 };
            return ops.hostSetupRequest(st.speed, &s);
        },
        5 => {
            st.step = 6;
            const s = hc.SetupPacket{ .bm_request_type = 0x01, .b_request = 0x0B, .w_value = 1, .w_index = 1, .w_length = 0 };
            return ops.hostSetupRequest(st.speed, &s);
        },
        6 => {
            st.step = 7;
            return ok;
        },
        7 => {
            const pipes_err = configurePipes(ops, st);
            if (pipes_err != ok) {
                ops.errVal("haud: configure pipes", pipes_err);
                return pipes_err;
            }
            st.attached = true;
            st.step = 8;
            if (st.attach_cb) |cb| cb(st.attach_ctx, &st.device);
            return ok;
        },
        else => return ok,
    }
}

// --- tests ---

const std = @import("std");
const test_sut = @This();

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
    var st = test_sut.State{};
    try std.testing.expectEqual(test_sut.ok, test_sut.init(&ops, &st, 1));

    ops.fail_cfg_call = 1;
    var i: usize = 0;
    while (i < 7) : (i += 1) try std.testing.expectEqual(test_sut.ok, test_sut.step(&ops, &st));
    try std.testing.expectEqual(@as(u16, 0x204), test_sut.step(&ops, &st));

    ops.fail_cfg_call = 0xFF;
    try std.testing.expectEqual(test_sut.ok, test_sut.step(&ops, &st));
    try std.testing.expect(st.attached);

    try std.testing.expectEqual(test_sut.err_invalid_arg, test_sut.setFormat(&ops, &st, 0, 16, 48000));
    try std.testing.expectEqual(test_sut.err_invalid_arg, test_sut.setFormat(&ops, &st, 2, 16, 4000));
    try std.testing.expectEqual(test_sut.ok, test_sut.setFormat(&ops, &st, 2, 24, 96000));
    try std.testing.expectEqual(test_sut.ok, test_sut.setVolume(&ops, &st, 0, -512));
    try std.testing.expectEqual(test_sut.ok, test_sut.setMute(&ops, &st, 0, true));

    const pcm: [32]u8 = @splat(0x11);
    try std.testing.expectEqual(test_sut.ok, test_sut.sendSamples(&ops, &st, &pcm, 32));
    var rx: [32]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(test_sut.err_invalid_state, test_sut.recvSamples(&ops, &st, &rx, 32, &got));
    st.device.iso_in_ep = 2;
    try std.testing.expectEqual(test_sut.ok, test_sut.recvSamples(&ops, &st, &rx, 32, &got));
    try std.testing.expectEqual(@as(u16, 16), got);
    try std.testing.expectEqual(test_sut.ok, test_sut.close(&ops, &st));
}

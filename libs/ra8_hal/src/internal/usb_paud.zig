//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB device-Audio (UAC1) class shim (RA8FW-614). Holds the format,
//! volume and setup-handler shadow; the device core is reached through a
//! `usb` ops value so host tests can stand in for the controller.

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const invalid_state: u16 = 0x104;
pub const not_supported: u16 = 0x107;
pub const null_ptr: u16 = 0x504;
pub const hw_init_failed: u16 = 0x201;

pub const speed_fs: u8 = 0;
pub const speed_hs: u8 = 1;
pub const pipe_iso_in: u8 = 1;
pub const pipe_iso_out: u8 = 2;
pub const ep_iso_in_addr: u8 = 1;
pub const ep_iso_out_addr: u8 = 2;
pub const dir_out: u8 = 0;
pub const dir_in: u8 = 1;
const type_iso: u8 = 2;
pub const max_packet_fs_default: u16 = 192;
pub const max_packet_hs: u16 = 1024;

const class_envelopes = [_]u8{ 0xA1, 0x21, 0xA2, 0x22 };
const class_requests = [_]u8{ 0x01, 0x81, 0x02, 0x82, 0x03, 0x83, 0x04, 0x84, 0xFF };

pub const Format = extern struct {
    sample_rate_hz: u32,
    channels: u8,
    bytes_per_sample: u8,
};

const default_format = Format{ .sample_rate_hz = 48000, .channels = 2, .bytes_per_sample = 2 };

pub const Setup = extern struct {
    bm_request_type: u8,
    b_request: u8,
    w_value: u16,
    w_index: u16,
    w_length: u16,
};

pub const SetupFn = *const fn (ctx: ?*anyopaque, setup: *const Setup) callconv(.c) u16;

pub const State = struct {
    initialized: bool = false,
    speed: u8 = 0,
    iso_max_packet: u16 = 0,
    desc: ?[*]const u8 = null,
    desc_len: u16 = 0,
    format: Format = .{ .sample_rate_hz = 0, .channels = 0, .bytes_per_sample = 0 },
    volume_q8_8: i16 = 0,
    setup_cb: ?SetupFn = null,
    setup_ctx: ?*anyopaque = null,
};

pub fn isoMaxPacket(speed: u8) u16 {
    return if (speed == speed_hs) max_packet_hs else max_packet_fs_default;
}

fn contains(set: []const u8, v: u8) bool {
    for (set) |x| if (x == v) return true;
    return false;
}

pub fn isClassEnvelope(bm: u8) bool {
    return contains(&class_envelopes, bm);
}

pub fn isKnownClassRequest(b_request: u8) bool {
    return contains(&class_requests, b_request);
}

fn resetShadow(s: *State, speed: u8) void {
    s.speed = speed;
    s.iso_max_packet = isoMaxPacket(speed);
    s.desc = null;
    s.desc_len = 0;
    s.format = default_format;
    s.volume_q8_8 = 0;
    s.setup_cb = null;
    s.setup_ctx = null;
}

pub fn init(s: *State, usb: anytype, speed: u8) u16 {
    if (speed != speed_fs and speed != speed_hs) return invalid_arg;
    const usb_err = usb.deviceInit(speed);
    if (usb_err != ok) {
        usb.errVal("ra8_usb_device_init failed", usb_err);
        return hw_init_failed;
    }
    resetShadow(s, speed);
    const mp = isoMaxPacket(speed);
    _ = usb.configureEndpoint(speed, pipe_iso_in, ep_iso_in_addr, dir_in, type_iso, mp);
    _ = usb.configureEndpoint(speed, pipe_iso_out, ep_iso_out_addr, dir_out, type_iso, mp);
    s.initialized = true;
    usb.infoVal("device-Audio ready", speed);
    return ok;
}

pub fn close(s: *State, usb: anytype) u16 {
    if (!s.initialized) return invalid_state;
    _ = usb.deviceAttach(s.speed, false);
    const e = usb.deviceDeinit(s.speed);
    s.initialized = false;
    s.desc = null;
    s.setup_cb = null;
    s.setup_ctx = null;
    return e;
}

pub fn setDescriptors(s: *State, usb: anytype, desc: ?[*]const u8, len: u16) u16 {
    if (!s.initialized) return invalid_state;
    const d = desc orelse {
        usb.err("set_descriptors: desc");
        return null_ptr;
    };
    if (len == 0) return invalid_arg;
    s.desc = d;
    s.desc_len = len;
    return ok;
}

pub fn sendFrame(s: *State, usb: anytype, frame: ?[*]const u8, len: u16) u16 {
    if (!s.initialized) return invalid_state;
    if (len == 0) return invalid_arg;
    const ptr = frame orelse return null_ptr;
    if (len > s.iso_max_packet) return invalid_arg;
    return usb.queueIn(s.speed, pipe_iso_in, ptr, len);
}

pub fn recvFrame(s: *State, usb: anytype, buf: ?[*]u8, max_len: u16, got_len: ?*u16) u16 {
    const b = buf orelse {
        usb.err("recv_frame: buf");
        return null_ptr;
    };
    const g = got_len orelse {
        usb.err("recv_frame: got_len");
        return null_ptr;
    };
    if (!s.initialized) return invalid_state;
    if (max_len == 0) return invalid_arg;
    var inout: u16 = max_len;
    const e = usb.queueOut(s.speed, pipe_iso_out, b, &inout, true);
    g.* = if (e == ok) inout else 0;
    return e;
}

pub fn setFormat(s: *State, f: Format) u16 {
    if (!s.initialized) return invalid_state;
    if (f.sample_rate_hz == 0) return invalid_arg;
    if (f.channels < 1 or f.channels > 2) return invalid_arg;
    if (f.bytes_per_sample < 1 or f.bytes_per_sample > 4) return invalid_arg;
    s.format = f;
    return ok;
}

pub fn handleSetup(s: *State, usb: anytype, setup: ?*const Setup) u16 {
    const p = setup orelse {
        usb.err("handle_setup: setup");
        return null_ptr;
    };
    if (!s.initialized) return invalid_state;
    if (!isClassEnvelope(p.bm_request_type)) return not_supported;
    if (!isKnownClassRequest(p.b_request)) return not_supported;
    if (s.setup_cb) |cb| {
        if (cb(s.setup_ctx, p) != ok) return usb.controlResponse(s.speed, false);
    }
    return usb.controlResponse(s.speed, true);
}

const std = @import("std");
const pa = @This();

const Fake = struct {
    init_ret: u16 = 0,
    deinit_ret: u16 = 0,
    out_len: u16 = 0,
    out_ret: u16 = 0,
    configured: u8 = 0,
    last_mp: u16 = 0,
    attached: ?bool = null,
    accepted: ?bool = null,
    queued: u16 = 0,
    errs: u8 = 0,
    infos: u8 = 0,

    pub fn deviceInit(f: *Fake, _: u8) u16 {
        return f.init_ret;
    }
    pub fn deviceDeinit(f: *Fake, _: u8) u16 {
        return f.deinit_ret;
    }
    pub fn deviceAttach(f: *Fake, _: u8, a: bool) u16 {
        f.attached = a;
        return 0;
    }
    pub fn configureEndpoint(f: *Fake, _: u8, _: u8, _: u8, _: u8, ty: u8, mp: u16) u16 {
        std.debug.assert(ty == pa.type_iso);
        f.configured += 1;
        f.last_mp = mp;
        return 0;
    }
    pub fn queueIn(f: *Fake, _: u8, pipe: u8, _: [*]const u8, len: u16) u16 {
        std.debug.assert(pipe == pa.pipe_iso_in);
        f.queued = len;
        return 0;
    }
    pub fn queueOut(f: *Fake, _: u8, _: u8, _: [*]u8, inout: *u16, _: bool) u16 {
        inout.* = f.out_len;
        return f.out_ret;
    }
    pub fn controlResponse(f: *Fake, _: u8, accept: bool) u16 {
        f.accepted = accept;
        return 0;
    }
    pub fn err(f: *Fake, _: [*:0]const u8) void {
        f.errs += 1;
    }
    pub fn errVal(f: *Fake, _: [*:0]const u8, _: u32) void {
        f.errs += 1;
    }
    pub fn infoVal(f: *Fake, _: [*:0]const u8, _: u32) void {
        f.infos += 1;
    }
};

fn ready(s: *pa.State, f: *Fake, speed: u8) !void {
    try std.testing.expectEqual(pa.ok, pa.init(s, f, speed));
}

test "init rejects a bad speed before touching the device" {
    var s = pa.State{};
    var f = Fake{};
    try std.testing.expectEqual(pa.invalid_arg, pa.init(&s, &f, 2));
    try std.testing.expectEqual(@as(u8, 0), f.configured);
}

test "device init failure logs and maps to hw_init_failed" {
    var s = pa.State{};
    var f = Fake{ .init_ret = 0x109 };
    try std.testing.expectEqual(pa.hw_init_failed, pa.init(&s, &f, pa.speed_fs));
    try std.testing.expectEqual(@as(u8, 1), f.errs);
    try std.testing.expect(!s.initialized);
}

test "init sets the default format and both iso pipes" {
    var s = pa.State{};
    var f = Fake{};
    try ready(&s, &f, pa.speed_hs);
    try std.testing.expectEqual(@as(u8, 2), f.configured);
    try std.testing.expectEqual(@as(u16, 1024), f.last_mp);
    try std.testing.expectEqual(@as(u32, 48000), s.format.sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 1), f.infos);
}

test "calls before init report invalid_state" {
    var s = pa.State{};
    var f = Fake{};
    const b = [_]u8{1};
    try std.testing.expectEqual(pa.invalid_state, pa.close(&s, &f));
    try std.testing.expectEqual(pa.invalid_state, pa.sendFrame(&s, &f, &b, 1));
    try std.testing.expectEqual(pa.invalid_state, pa.setFormat(&s, pa.default_format));
}

test "send_frame checks null, then size against the FS packet" {
    var s = pa.State{};
    var f = Fake{};
    try ready(&s, &f, pa.speed_fs);
    var b: [200]u8 = @splat(0);
    try std.testing.expectEqual(pa.null_ptr, pa.sendFrame(&s, &f, null, 4));
    try std.testing.expectEqual(pa.null_ptr, pa.sendFrame(&s, &f, null, 193));
    try std.testing.expectEqual(pa.invalid_arg, pa.sendFrame(&s, &f, null, 0));
    try std.testing.expectEqual(pa.invalid_arg, pa.sendFrame(&s, &f, &b, 0));
    try std.testing.expectEqual(pa.invalid_arg, pa.sendFrame(&s, &f, &b, 193));
    try std.testing.expectEqual(pa.ok, pa.sendFrame(&s, &f, &b, 192));
    try std.testing.expectEqual(@as(u16, 192), f.queued);
}

test "recv_frame checks pointers first and zeroes got_len on error" {
    var s = pa.State{};
    var f = Fake{ .out_len = 7 };
    var b: [8]u8 = @splat(0);
    var got: u16 = 99;
    try std.testing.expectEqual(pa.null_ptr, pa.recvFrame(&s, &f, null, 8, &got));
    try std.testing.expectEqual(pa.invalid_state, pa.recvFrame(&s, &f, &b, 8, &got));
    try ready(&s, &f, pa.speed_fs);
    try std.testing.expectEqual(pa.ok, pa.recvFrame(&s, &f, &b, 8, &got));
    try std.testing.expectEqual(@as(u16, 7), got);
    f.out_ret = 0x10A;
    try std.testing.expectEqual(@as(u16, 0x10A), pa.recvFrame(&s, &f, &b, 8, &got));
    try std.testing.expectEqual(@as(u16, 0), got);
}

test "set_format enforces rate, channel and sample-size bounds" {
    var s = pa.State{};
    var f = Fake{};
    try ready(&s, &f, pa.speed_fs);
    try std.testing.expectEqual(pa.invalid_arg, pa.setFormat(&s, .{ .sample_rate_hz = 0, .channels = 1, .bytes_per_sample = 2 }));
    try std.testing.expectEqual(pa.invalid_arg, pa.setFormat(&s, .{ .sample_rate_hz = 8000, .channels = 3, .bytes_per_sample = 2 }));
    try std.testing.expectEqual(pa.invalid_arg, pa.setFormat(&s, .{ .sample_rate_hz = 8000, .channels = 1, .bytes_per_sample = 5 }));
    try std.testing.expectEqual(pa.ok, pa.setFormat(&s, .{ .sample_rate_hz = 8000, .channels = 1, .bytes_per_sample = 4 }));
    try std.testing.expectEqual(@as(u32, 8000), s.format.sample_rate_hz);
}

fn failCb(_: ?*anyopaque, _: *const pa.Setup) callconv(.c) u16 {
    return 0x104;
}

test "handle_setup filters envelopes and requests, NAKs a failing handler" {
    var s = pa.State{};
    var f = Fake{};
    try ready(&s, &f, pa.speed_fs);
    var p = pa.Setup{ .bm_request_type = 0x80, .b_request = 0x01, .w_value = 0, .w_index = 0, .w_length = 0 };
    try std.testing.expectEqual(pa.not_supported, pa.handleSetup(&s, &f, &p));
    p.bm_request_type = 0x21;
    p.b_request = 0x05;
    try std.testing.expectEqual(pa.not_supported, pa.handleSetup(&s, &f, &p));
    p.b_request = 0xFF;
    try std.testing.expectEqual(pa.ok, pa.handleSetup(&s, &f, &p));
    try std.testing.expectEqual(@as(?bool, true), f.accepted);
    s.setup_cb = failCb;
    try std.testing.expectEqual(pa.ok, pa.handleSetup(&s, &f, &p));
    try std.testing.expectEqual(@as(?bool, false), f.accepted);
}

test "close detaches, returns the deinit code and clears the handler" {
    var s = pa.State{};
    var f = Fake{ .deinit_ret = 0x203 };
    try ready(&s, &f, pa.speed_fs);
    s.setup_cb = failCb;
    try std.testing.expectEqual(@as(u16, 0x203), pa.close(&s, &f));
    try std.testing.expectEqual(@as(?bool, false), f.attached);
    try std.testing.expect(!s.initialized and s.setup_cb == null);
}

test "set_descriptors needs a pointer and a length" {
    var s = pa.State{};
    var f = Fake{};
    try ready(&s, &f, pa.speed_fs);
    const d = [_]u8{ 9, 2 };
    try std.testing.expectEqual(pa.null_ptr, pa.setDescriptors(&s, &f, null, 2));
    try std.testing.expectEqual(pa.invalid_arg, pa.setDescriptors(&s, &f, &d, 0));
    try std.testing.expectEqual(pa.ok, pa.setDescriptors(&s, &f, &d, 2));
    try std.testing.expectEqual(@as(u16, 2), s.desc_len);
}

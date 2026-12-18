//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB CDC-ACM device class (RA8FW-623). The USB device stack is reached
//! through a `usb` ops value so host tests can stand in for ra8_usb_*.

pub const Setup = @import("usb_paud.zig").Setup;

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const invalid_state: u16 = 0x104;
pub const not_supported: u16 = 0x107;
pub const no_data: u16 = 0x10A;
pub const hw_init_failed: u16 = 0x201;
pub const null_ptr: u16 = 0x504;

pub const speed_fs: u8 = 0;
pub const speed_hs: u8 = 1;
pub const dir_out: u8 = 0;
pub const dir_in: u8 = 1;
pub const type_bulk: u8 = 0;
pub const type_intr: u8 = 1;

pub const pipe_bulk_in: u8 = 1;
pub const pipe_bulk_out: u8 = 2;
pub const pipe_intr_in: u8 = 6;
pub const ep_bulk_in: u8 = 1;
pub const ep_bulk_out: u8 = 2;
pub const ep_intr_in: u8 = 3;
pub const bulk_mp_fs: u16 = 64;
pub const bulk_mp_hs: u16 = 512;
pub const intr_mp: u16 = 8;

const req_set_line_coding: u8 = 0x20;
const req_get_line_coding: u8 = 0x21;
const req_set_control_line_state: u8 = 0x22;
pub const line_state_dtr: u16 = 0x0001;
const line_state_rts: u16 = 0x0002;
const bm_class_iface: u8 = 0x21;
const bm_class_in: u8 = 0xA1;

const line_coding_len = 7;
const data_stage_polls: u16 = 1000;

/// ra8_usb_cdc_line_coding_t.
pub const LineCoding = extern struct {
    dte_rate: u32,
    char_format: u8,
    parity_type: u8,
    data_bits: u8,
};

const default_coding = LineCoding{ .dte_rate = 9600, .char_format = 0, .parity_type = 0, .data_bits = 8 };

pub const State = struct {
    initialized: bool = false,
    speed: u8 = 0,
    coding: LineCoding = default_coding,
    dtr: bool = false,
    rts: bool = false,
};

/// RA8_RETURN_ON_ERROR: log the message and the code, hand the code back.
fn logged(usb: anytype, rc: u16, msg: [*:0]const u8) u16 {
    if (rc != ok) {
        usb.err(msg);
        usb.errVal("Error", rc);
    }
    return rc;
}

fn configurePipes(usb: anytype, speed: u8) u16 {
    const mp = if (speed == speed_hs) bulk_mp_hs else bulk_mp_fs;
    var rc = usb.configureEndpoint(speed, pipe_bulk_in, ep_bulk_in, dir_in, type_bulk, mp);
    if (rc != ok) return logged(usb, rc, "cdc: bulk-in cfg");
    rc = usb.configureEndpoint(speed, pipe_bulk_out, ep_bulk_out, dir_out, type_bulk, mp);
    if (rc != ok) return logged(usb, rc, "cdc: bulk-out cfg");
    return usb.configureEndpoint(speed, pipe_intr_in, ep_intr_in, dir_in, type_intr, intr_mp);
}

/// Decode a SET_LINE_CODING payload; short or null payloads are ignored.
pub fn applyLineCoding(s: *State, data: ?[*]const u8, len: u16) void {
    const d = data orelse return;
    if (len < line_coding_len) return;
    s.coding.dte_rate = @as(u32, d[0]) | (@as(u32, d[1]) << 8) | (@as(u32, d[2]) << 16) | (@as(u32, d[3]) << 24);
    s.coding.char_format = d[4];
    s.coding.parity_type = d[5];
    s.coding.data_bits = d[6];
}

pub fn init(s: *State, usb: anytype, speed: u8) u16 {
    if (speed != speed_fs and speed != speed_hs) return invalid_arg;
    const usb_err = usb.deviceInit(speed);
    if (usb_err != ok) {
        usb.errVal("ra8_usb_device_init failed", usb_err);
        return hw_init_failed;
    }
    s.speed = speed;
    s.dtr = false;
    s.rts = false;
    s.coding = default_coding;
    const pipes = configurePipes(usb, speed);
    if (pipes != ok) {
        _ = usb.deviceDeinit(speed);
        return pipes;
    }
    s.initialized = true;
    usb.info("CDC ready");
    return ok;
}

pub fn deinit(s: *State, usb: anytype) u16 {
    if (!s.initialized) return invalid_state;
    _ = usb.attach(s.speed, false);
    const rc = usb.deviceDeinit(s.speed);
    s.initialized = false;
    s.dtr = false;
    s.rts = false;
    return rc;
}

pub fn attach(s: *State, usb: anytype, attached: bool) u16 {
    if (!s.initialized) return invalid_state;
    return usb.attach(s.speed, attached);
}

pub fn send(s: *State, usb: anytype, data: ?[*]const u8, len: u16) u16 {
    if (!s.initialized) return invalid_state;
    if (data == null and len != 0) return invalid_arg;
    return usb.queueIn(s.speed, pipe_bulk_in, data, len);
}

/// Null checks are the ABI's; this is the part after them.
pub fn recv(s: *State, usb: anytype, buf: [*]u8, inout_len: *u16) u16 {
    if (!s.initialized) return invalid_state;
    if (inout_len.* == 0) return invalid_arg;
    return usb.queueOut(s.speed, pipe_bulk_out, buf, inout_len, true);
}

fn pullDataStage(s: *State, usb: anytype, buf: []u8, out_len: *u16) u16 {
    out_len.* = 0;
    const armed = usb.dcpOutArm(s.speed);
    if (armed != ok) return armed;
    var rc = no_data;
    for (0..data_stage_polls) |_| {
        rc = usb.dcpOutRead(s.speed, buf.ptr, @intCast(buf.len), out_len);
        if (rc != no_data) return rc;
    }
    return rc;
}

fn dispatch(s: *State, usb: anytype, setup: *const Setup) u16 {
    switch (setup.b_request) {
        req_set_line_coding => {
            var buf: [line_coding_len + 1]u8 = @splat(0);
            var plen: u16 = 0;
            if (pullDataStage(s, usb, &buf, &plen) == ok) applyLineCoding(s, &buf, plen);
            return usb.controlResponse(s.speed, true);
        },
        req_get_line_coding => return usb.controlResponse(s.speed, true),
        req_set_control_line_state => {
            s.dtr = (setup.w_value & line_state_dtr) != 0;
            s.rts = (setup.w_value & line_state_rts) != 0;
            return usb.controlResponse(s.speed, true);
        },
        else => return not_supported,
    }
}

pub fn handleSetup(s: *State, usb: anytype, setup: *const Setup) u16 {
    if (!s.initialized) return invalid_state;
    if (setup.bm_request_type != bm_class_iface and setup.bm_request_type != bm_class_in) return not_supported;
    return dispatch(s, usb, setup);
}

// --- tests ---

const std = @import("std");
const test_sut = @This();

const Fake = struct {
    init_ret: u16 = 0,
    cfg_fail_at: ?u8 = null,
    cfg_calls: u8 = 0,
    mps: [3]u16 = .{ 0, 0, 0 },
    deinits: u8 = 0,
    detached: bool = false,
    arm_ret: u16 = 0,
    reads: u16 = 0,
    read_ret: u16 = test_sut.no_data,
    payload: [8]u8 = .{ 0, 0, 0, 0, 0, 0, 0, 0 },
    payload_len: u16 = 0,
    acks: u8 = 0,
    queued_pipe: u8 = 0,
    errs: u8 = 0,
    infos: u8 = 0,

    pub fn deviceInit(f: *Fake, _: u8) u16 {
        return f.init_ret;
    }
    pub fn deviceDeinit(f: *Fake, _: u8) u16 {
        f.deinits += 1;
        return 0x203;
    }
    pub fn attach(f: *Fake, _: u8, attached: bool) u16 {
        f.detached = !attached;
        return 0;
    }
    pub fn configureEndpoint(f: *Fake, _: u8, _: u8, _: u8, _: u8, _: u8, mp: u16) u16 {
        defer f.cfg_calls += 1;
        f.mps[f.cfg_calls] = mp;
        return if (f.cfg_fail_at == f.cfg_calls) 0x203 else 0;
    }
    pub fn queueIn(f: *Fake, _: u8, pipe: u8, _: ?[*]const u8, _: u16) u16 {
        f.queued_pipe = pipe;
        return 0;
    }
    pub fn queueOut(f: *Fake, _: u8, pipe: u8, _: [*]u8, _: *u16, rearm: bool) u16 {
        f.queued_pipe = pipe;
        return if (rearm) 0 else 0x103;
    }
    pub fn dcpOutArm(f: *Fake, _: u8) u16 {
        return f.arm_ret;
    }
    pub fn dcpOutRead(f: *Fake, _: u8, buf: [*]u8, cap: u16, out: *u16) u16 {
        f.reads += 1;
        if (f.read_ret != 0) return f.read_ret;
        @memcpy(buf[0..f.payload_len], f.payload[0..f.payload_len]);
        out.* = f.payload_len;
        std.debug.assert(cap == test_sut.line_coding_len + 1);
        return 0;
    }
    pub fn controlResponse(f: *Fake, _: u8, accept: bool) u16 {
        if (accept) f.acks += 1;
        return 0;
    }
    pub fn info(f: *Fake, _: [*:0]const u8) void {
        f.infos += 1;
    }
    pub fn err(f: *Fake, _: [*:0]const u8) void {
        f.errs += 1;
    }
    pub fn errVal(f: *Fake, _: [*:0]const u8, _: u32) void {
        f.errs += 1;
    }
};

fn testSetup(req: u8, value: u16) test_sut.Setup {
    return .{ .bm_request_type = test_sut.bm_class_iface, .b_request = req, .w_value = value, .w_index = 0, .w_length = 7 };
}

fn ready(f: *Fake) test_sut.State {
    var s: test_sut.State = .{};
    std.debug.assert(test_sut.init(&s, f, test_sut.speed_hs) == test_sut.ok);
    return s;
}

test "init rejects a bad speed and maps a device-init failure" {
    var f: Fake = .{};
    var s: test_sut.State = .{};
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.init(&s, &f, 2));
    f.init_ret = 0x203;
    try std.testing.expectEqual(test_sut.hw_init_failed, test_sut.init(&s, &f, test_sut.speed_fs));
    try std.testing.expectEqual(@as(u8, 1), f.errs);
    try std.testing.expect(!s.initialized);
}

test "init sizes bulk pipes by speed and resets the line coding" {
    var f: Fake = .{};
    var s: test_sut.State = .{ .coding = .{ .dte_rate = 1, .char_format = 2, .parity_type = 3, .data_bits = 4 } };
    try std.testing.expectEqual(test_sut.ok, test_sut.init(&s, &f, test_sut.speed_hs));
    try std.testing.expectEqualSlices(u16, &.{ 512, 512, 8 }, &f.mps);
    try std.testing.expectEqual(test_sut.default_coding, s.coding);
    try std.testing.expectEqual(@as(u8, 1), f.infos);
    f = .{};
    _ = test_sut.init(&s, &f, test_sut.speed_fs);
    try std.testing.expectEqualSlices(u16, &.{ 64, 64, 8 }, &f.mps);
}

test "a pipe failure deinits the device and logs twice for bulk pipes" {
    var f: Fake = .{ .cfg_fail_at = 1 };
    var s: test_sut.State = .{};
    try std.testing.expectEqual(@as(u16, 0x203), test_sut.init(&s, &f, test_sut.speed_fs));
    try std.testing.expectEqual(@as(u8, 1), f.deinits);
    try std.testing.expectEqual(@as(u8, 2), f.errs);
    f = .{ .cfg_fail_at = 2 };
    try std.testing.expectEqual(@as(u16, 0x203), test_sut.init(&s, &f, test_sut.speed_fs));
    try std.testing.expectEqual(@as(u8, 0), f.errs);
    try std.testing.expect(!s.initialized);
}

test "calls before init report invalid state" {
    var f: Fake = .{};
    var s: test_sut.State = .{};
    var buf: [1]u8 = undefined;
    var n: u16 = 1;
    const st = testSetup(test_sut.req_get_line_coding, 0);
    try std.testing.expectEqual(test_sut.invalid_state, test_sut.deinit(&s, &f));
    try std.testing.expectEqual(test_sut.invalid_state, test_sut.attach(&s, &f, true));
    try std.testing.expectEqual(test_sut.invalid_state, test_sut.send(&s, &f, null, 0));
    try std.testing.expectEqual(test_sut.invalid_state, test_sut.recv(&s, &f, &buf, &n));
    try std.testing.expectEqual(test_sut.invalid_state, test_sut.handleSetup(&s, &f, &st));
}

test "deinit detaches, clears line state and returns the deinit code" {
    var f: Fake = .{};
    var s = ready(&f);
    s.dtr = true;
    try std.testing.expectEqual(@as(u16, 0x203), test_sut.deinit(&s, &f));
    try std.testing.expect(f.detached and !s.initialized and !s.dtr);
}

test "send and recv validate then use the bulk pipes" {
    var f: Fake = .{};
    var s = ready(&f);
    var buf: [4]u8 = undefined;
    var n: u16 = 0;
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.send(&s, &f, null, 3));
    try std.testing.expectEqual(test_sut.ok, test_sut.send(&s, &f, null, 0));
    try std.testing.expectEqual(test_sut.pipe_bulk_in, f.queued_pipe);
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.recv(&s, &f, &buf, &n));
    n = 4;
    try std.testing.expectEqual(test_sut.ok, test_sut.recv(&s, &f, &buf, &n));
    try std.testing.expectEqual(test_sut.pipe_bulk_out, f.queued_pipe);
}

test "apply line coding decodes little-endian and ignores short payloads" {
    var s: test_sut.State = .{};
    const p = [_]u8{ 0x00, 0xC2, 0x01, 0x00, 2, 1, 7 };
    test_sut.applyLineCoding(&s, &p, 6);
    try std.testing.expectEqual(test_sut.default_coding, s.coding);
    test_sut.applyLineCoding(&s, null, 7);
    try std.testing.expectEqual(test_sut.default_coding, s.coding);
    test_sut.applyLineCoding(&s, &p, 7);
    try std.testing.expectEqual(test_sut.LineCoding{ .dte_rate = 115200, .char_format = 2, .parity_type = 1, .data_bits = 7 }, s.coding);
}

test "set line coding pulls the data stage and acks even when it fails" {
    var f: Fake = .{};
    var s = ready(&f);
    f.read_ret = 0;
    f.payload = .{ 0x80, 0x25, 0, 0, 0, 0, 8, 0 };
    f.payload_len = 7;
    const st = testSetup(test_sut.req_set_line_coding, 0);
    try std.testing.expectEqual(test_sut.ok, test_sut.handleSetup(&s, &f, &st));
    try std.testing.expectEqual(@as(u32, 0x2580), s.coding.dte_rate);
    f.read_ret = test_sut.no_data;
    f.reads = 0;
    try std.testing.expectEqual(test_sut.ok, test_sut.handleSetup(&s, &f, &st));
    try std.testing.expectEqual(test_sut.data_stage_polls, f.reads);
    f.arm_ret = 0x203;
    f.reads = 0;
    try std.testing.expectEqual(test_sut.ok, test_sut.handleSetup(&s, &f, &st));
    try std.testing.expectEqual(@as(u16, 0), f.reads);
    try std.testing.expectEqual(@as(u8, 3), f.acks);
}

test "control line state sets DTR and RTS from wValue" {
    var f: Fake = .{};
    var s = ready(&f);
    var st = testSetup(test_sut.req_set_control_line_state, 0x3);
    try std.testing.expectEqual(test_sut.ok, test_sut.handleSetup(&s, &f, &st));
    try std.testing.expect(s.dtr and s.rts);
    st.w_value = test_sut.line_state_rts;
    _ = test_sut.handleSetup(&s, &f, &st);
    try std.testing.expect(!s.dtr and s.rts);
}

test "setup rejects other request types and unknown requests" {
    var f: Fake = .{};
    var s = ready(&f);
    var st = testSetup(test_sut.req_get_line_coding, 0);
    st.bm_request_type = 0x80;
    try std.testing.expectEqual(test_sut.not_supported, test_sut.handleSetup(&s, &f, &st));
    st.bm_request_type = test_sut.bm_class_in;
    try std.testing.expectEqual(test_sut.ok, test_sut.handleSetup(&s, &f, &st));
    st.b_request = 0x23;
    try std.testing.expectEqual(test_sut.not_supported, test_sut.handleSetup(&s, &f, &st));
}

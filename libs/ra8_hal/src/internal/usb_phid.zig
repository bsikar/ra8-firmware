//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB device HID class (RA8FW-743), ported from ra8_usb_phid.c. The state
//! and every rule live here; the ra8_usb_* primitives and logging come in
//! through an `ops` value so the host tests can record them.
//! USB HID 1.11 sec 7.2 (class requests) and sec 8 (report protocol).

const pvnd = @import("usb_pvnd.zig");

const codes = pvnd.codes;
const err = codes;
const Setup = pvnd.Setup;
const SetupFn = pvnd.SetupFn;
const speed_fs = pvnd.speed_fs;
const speed_hs = pvnd.speed_hs;

pub const pipe_intr_in: u8 = 6;
pub const pipe_intr_out: u8 = 7;
pub const ep_intr_in: u8 = 1;
pub const ep_intr_out: u8 = 2;
pub const type_intr: u8 = 1;
const max_packet_default: u16 = 8;
pub const max_packet_hs: u16 = 1024;

pub const bm_class_iface_in: u8 = 0xA1;
pub const bm_class_iface_out: u8 = 0x21;
const req_get_report: u8 = 0x01;
const req_get_idle: u8 = 0x02;
pub const req_get_protocol: u8 = 0x03;
pub const req_set_report: u8 = 0x09;
const req_set_idle: u8 = 0x0A;
const req_set_protocol: u8 = 0x0B;
const proto_boot: u8 = 0;
const proto_report: u8 = 1;

pub fn intrMaxPacket(speed: u8) u16 {
    return if (speed == speed_hs) max_packet_hs else max_packet_default;
}

pub fn isClassEnvelope(bm: u8) bool {
    return bm == bm_class_iface_in or bm == bm_class_iface_out;
}

pub fn isKnownRequest(b: u8) bool {
    return switch (b) {
        req_get_report, req_set_report, req_get_idle, req_set_idle, req_get_protocol, req_set_protocol => true,
        else => false,
    };
}

pub const State = struct {
    initialized: bool = false,
    speed: u8 = speed_fs,
    intr_max_packet: u16 = 0,
    report_desc: ?[*]const u8 = null,
    report_desc_len: u16 = 0,
    hid_desc: ?[*]const u8 = null,
    hid_desc_len: u16 = 0,
    idle_rate: u8 = 0,
    protocol: u8 = proto_report,
    setup_cb: ?SetupFn = null,
    setup_ctx: ?*anyopaque = null,

    fn resetShadow(s: *State, speed: u8) void {
        s.* = .{ .initialized = s.initialized, .speed = speed, .intr_max_packet = intrMaxPacket(speed) };
    }

    pub fn init(s: *State, ops: anytype, speed: u8) u16 {
        if (speed != speed_fs and speed != speed_hs) return err.invalid_arg;
        const usb_err = ops.deviceInit(speed);
        if (usb_err != err.ok) {
            ops.logErrorVal("ra8_usb_device_init failed", usb_err);
            return err.hw_init_failed;
        }
        s.resetShadow(speed);
        const mp = s.intr_max_packet;
        // Validated speed and fixed pipe tuples: the C ignored these results.
        _ = ops.configureEndpoint(speed, pipe_intr_in, ep_intr_in, pvnd.dir_in, type_intr, mp);
        _ = ops.configureEndpoint(speed, pipe_intr_out, ep_intr_out, pvnd.dir_out, type_intr, mp);
        s.initialized = true;
        ops.logInfoVal("device-HID ready", speed);
        return err.ok;
    }

    pub fn close(s: *State, ops: anytype) u16 {
        if (!s.initialized) return err.invalid_state;
        _ = ops.deviceAttach(s.speed, false);
        const e = ops.deviceDeinit(s.speed);
        s.initialized = false;
        s.report_desc = null;
        s.hid_desc = null;
        s.setup_cb = null;
        s.setup_ctx = null;
        return e;
    }

    pub fn setDescriptors(s: *State, ops: anytype, report: ?[*]const u8, report_len: u16, hid: ?[*]const u8, hid_len: u16) u16 {
        if (!s.initialized) return err.invalid_state;
        const r = report orelse {
            ops.logError("set_descriptors: report_desc");
            return err.null_ptr;
        };
        const h = hid orelse {
            ops.logError("set_descriptors: hid_desc");
            return err.null_ptr;
        };
        if (report_len == 0 or hid_len == 0) return err.invalid_arg;
        s.report_desc = r;
        s.report_desc_len = report_len;
        s.hid_desc = h;
        s.hid_desc_len = hid_len;
        return err.ok;
    }

    /// A non-zero report ID is queued as its own byte ahead of the payload;
    /// the framed length must still fit the pipe max packet.
    pub fn sendReport(s: *const State, ops: anytype, report_id: u8, payload: ?[*]const u8, len: u16) u16 {
        if (!s.initialized) return err.invalid_state;
        if (payload == null and len != 0) return err.null_ptr;
        if (report_id == 0 and len == 0) return err.invalid_arg;
        const framed: u32 = @as(u32, len) + @intFromBool(report_id != 0);
        if (framed > s.intr_max_packet) return err.invalid_arg;
        if (report_id != 0) {
            const rid = [1]u8{report_id};
            const e = ops.queueIn(s.speed, pipe_intr_in, &rid, 1);
            if (e != err.ok) {
                ops.logError("send_report: rid byte");
                ops.logErrorVal("Error", e);
                return e;
            }
        }
        const empty = [0]u8{};
        return ops.queueIn(s.speed, pipe_intr_in, payload orelse &empty, len);
    }

    pub fn recvReport(s: *const State, ops: anytype, buf: ?[*]u8, max_len: u16, got: ?*u16) u16 {
        const b = buf orelse {
            ops.logError("recv_report: buf");
            return err.null_ptr;
        };
        const g = got orelse {
            ops.logError("recv_report: got_len");
            return err.null_ptr;
        };
        if (!s.initialized) return err.invalid_state;
        if (max_len == 0) return err.invalid_arg;
        var inout: u16 = max_len;
        const e = ops.queueOut(s.speed, pipe_intr_out, b, &inout, true);
        g.* = if (e == err.ok) inout else 0;
        return e;
    }

    pub fn attachSetupHandler(s: *State, cb: ?SetupFn, ctx: ?*anyopaque) u16 {
        if (!s.initialized) return err.invalid_state;
        s.setup_cb = cb;
        s.setup_ctx = ctx;
        return err.ok;
    }

    /// SET_IDLE keeps wValue's high byte; SET_PROTOCOL takes only boot or
    /// report. The other requests carry payloads the application owns.
    fn applyClassSetup(s: *State, p: *const Setup) void {
        switch (p.b_request) {
            req_set_idle => s.idle_rate = @truncate(p.w_value >> 8),
            req_set_protocol => {
                if (p.w_value == proto_boot or p.w_value == proto_report) s.protocol = @truncate(p.w_value);
            },
            else => {},
        }
    }

    pub fn handleSetup(s: *State, ops: anytype, setup: ?*const Setup) u16 {
        const p = setup orelse {
            ops.logError("handle_setup: setup");
            return err.null_ptr;
        };
        if (!s.initialized) return err.invalid_state;
        if (!isClassEnvelope(p.bm_request_type)) return err.not_supported;
        if (!isKnownRequest(p.b_request)) return err.not_supported;
        s.applyClassSetup(p);
        const cb = s.setup_cb orelse return ops.controlResponse(s.speed, true);
        return ops.controlResponse(s.speed, cb(s.setup_ctx, p) == err.ok);
    }

    pub fn getIdle(s: *const State, ops: anytype, out: ?*u8) u16 {
        const o = out orelse {
            ops.logError("get_idle: out_idle_rate");
            return err.null_ptr;
        };
        if (!s.initialized) return err.invalid_state;
        o.* = s.idle_rate;
        return err.ok;
    }

    pub fn getProtocol(s: *const State, ops: anytype, out: ?*u8) u16 {
        const o = out orelse {
            ops.logError("get_protocol: out_protocol");
            return err.null_ptr;
        };
        if (!s.initialized) return err.invalid_state;
        o.* = s.protocol;
        return err.ok;
    }
};

// --- tests ---

const std = @import("std");
const phid = @This();

/// Records each primitive call; `fail_name` sets the code a named call returns.
const Fake = struct {
    calls: [16][]const u8 = undefined,
    count: usize = 0,
    fail_name: []const u8 = "",
    fail_code: u16 = 0,
    pipes: [2]u8 = .{ 0, 0 },
    kinds: [2]u8 = .{ 0, 0 },
    eps_seen: usize = 0,
    last_mp: u16 = 0,
    in_lens: [8]u16 = undefined,
    in_first: [8]u8 = undefined,
    ins: usize = 0,
    accept: ?bool = null,
    out_len: u16 = 5,
    logs: usize = 0,

    fn hit(self: *Fake, name: []const u8) u16 {
        self.calls[self.count] = name;
        self.count += 1;
        if (std.mem.eql(u8, self.fail_name, name)) return self.fail_code;
        return 0;
    }
    pub fn deviceInit(self: *Fake, _: u8) u16 {
        return self.hit("init");
    }
    pub fn deviceDeinit(self: *Fake, _: u8) u16 {
        return self.hit("deinit");
    }
    pub fn deviceAttach(self: *Fake, _: u8, attached: bool) u16 {
        std.debug.assert(!attached);
        return self.hit("attach");
    }
    pub fn configureEndpoint(self: *Fake, _: u8, pipe: u8, _: u8, _: u8, kind: u8, mp: u16) u16 {
        self.pipes[self.eps_seen] = pipe;
        self.kinds[self.eps_seen] = kind;
        self.eps_seen += 1;
        self.last_mp = mp;
        return self.hit("ep");
    }
    pub fn queueIn(self: *Fake, _: u8, pipe: u8, data: [*]const u8, len: u16) u16 {
        std.debug.assert(pipe == phid.pipe_intr_in);
        self.in_lens[self.ins] = len;
        self.in_first[self.ins] = if (len > 0) data[0] else 0;
        self.ins += 1;
        return self.hit("in");
    }
    pub fn queueOut(self: *Fake, _: u8, pipe: u8, _: [*]u8, inout: *u16, rearm: bool) u16 {
        std.debug.assert(pipe == phid.pipe_intr_out and rearm);
        inout.* = self.out_len;
        return self.hit("out");
    }
    pub fn controlResponse(self: *Fake, _: u8, accept: bool) u16 {
        self.accept = accept;
        return self.hit("ctrl");
    }
    pub fn logError(self: *Fake, _: [*:0]const u8) void {
        self.logs += 1;
    }
    pub fn logErrorVal(self: *Fake, _: [*:0]const u8, _: u16) void {
        self.logs += 1;
    }
    pub fn logInfoVal(_: *Fake, _: [*:0]const u8, _: u8) void {}
};

fn ready(f: *Fake, speed: u8) !phid.State {
    var s: phid.State = .{};
    try std.testing.expectEqual(codes.ok, s.init(f, speed));
    return s;
}

test "init checks speed, maps a device failure and opens two interrupt pipes" {
    var f: Fake = .{};
    var s: phid.State = .{};
    try std.testing.expectEqual(codes.invalid_arg, s.init(&f, 2));
    f.fail_name = "init";
    f.fail_code = 0x203;
    try std.testing.expectEqual(codes.hw_init_failed, s.init(&f, phid.speed_fs));
    try std.testing.expect(!s.initialized);
    f = .{};
    s = try ready(&f, phid.speed_hs);
    try std.testing.expectEqual([2]u8{ phid.pipe_intr_in, phid.pipe_intr_out }, f.pipes);
    try std.testing.expectEqual([2]u8{ phid.type_intr, phid.type_intr }, f.kinds);
    try std.testing.expectEqual(phid.max_packet_hs, f.last_mp);
    try std.testing.expectEqual(phid.proto_report, s.protocol);
    f = .{};
    s = try ready(&f, phid.speed_fs);
    try std.testing.expectEqual(phid.max_packet_default, s.intr_max_packet);
}

test "calls before init report invalid_state" {
    var f: Fake = .{};
    var s: phid.State = .{};
    var b: [4]u8 = undefined;
    var n: u16 = 0;
    var v: u8 = 0;
    const setup = phid.Setup{ .bm_request_type = phid.bm_class_iface_out, .b_request = phid.req_set_idle, .w_value = 0, .w_index = 0, .w_length = 0 };
    try std.testing.expectEqual(codes.invalid_state, s.close(&f));
    try std.testing.expectEqual(codes.invalid_state, s.setDescriptors(&f, &b, 1, &b, 1));
    try std.testing.expectEqual(codes.invalid_state, s.sendReport(&f, 1, &b, 1));
    try std.testing.expectEqual(codes.invalid_state, s.recvReport(&f, &b, 4, &n));
    try std.testing.expectEqual(codes.invalid_state, s.attachSetupHandler(null, null));
    try std.testing.expectEqual(codes.invalid_state, s.handleSetup(&f, &setup));
    try std.testing.expectEqual(codes.invalid_state, s.getIdle(&f, &v));
    try std.testing.expectEqual(codes.invalid_state, s.getProtocol(&f, &v));
    try std.testing.expectEqual(@as(usize, 0), f.count);
}

test "set_descriptors needs both descriptors with lengths" {
    var f: Fake = .{};
    var s = try ready(&f, phid.speed_fs);
    const d = [_]u8{ 1, 2, 3 };
    try std.testing.expectEqual(codes.null_ptr, s.setDescriptors(&f, null, 3, &d, 3));
    try std.testing.expectEqual(codes.null_ptr, s.setDescriptors(&f, &d, 3, null, 3));
    try std.testing.expectEqual(codes.invalid_arg, s.setDescriptors(&f, &d, 0, &d, 3));
    try std.testing.expectEqual(codes.invalid_arg, s.setDescriptors(&f, &d, 3, &d, 0));
    try std.testing.expectEqual(codes.ok, s.setDescriptors(&f, &d, 3, &d, 2));
    try std.testing.expectEqual(@as(u16, 2), s.hid_desc_len);
    try std.testing.expectEqual(@as(usize, 2), f.logs);
}

test "send_report prepends the report ID and checks the framed length" {
    var f: Fake = .{};
    const s = try ready(&f, phid.speed_fs);
    const p = [_]u8{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88 };
    try std.testing.expectEqual(codes.null_ptr, s.sendReport(&f, 1, null, 1));
    try std.testing.expectEqual(codes.invalid_arg, s.sendReport(&f, 0, null, 0));
    try std.testing.expectEqual(codes.invalid_arg, s.sendReport(&f, 2, &p, 8));
    try std.testing.expectEqual(codes.ok, s.sendReport(&f, 0, &p, 8));
    try std.testing.expectEqual(codes.ok, s.sendReport(&f, 3, &p, 7));
    try std.testing.expectEqual(@as(usize, 3), f.ins);
    try std.testing.expectEqual([3]u16{ 8, 1, 7 }, f.in_lens[0..3].*);
    try std.testing.expectEqual(@as(u8, 3), f.in_first[1]);
    try std.testing.expectEqual(codes.ok, s.sendReport(&f, 4, null, 0));
    f.fail_name = "in";
    f.fail_code = 0x204;
    const before = f.ins;
    try std.testing.expectEqual(@as(u16, 0x204), s.sendReport(&f, 5, &p, 1));
    try std.testing.expectEqual(before + 1, f.ins);
}

test "recv_report reports the received length, or zero on error" {
    var f: Fake = .{};
    const s = try ready(&f, phid.speed_fs);
    var b: [8]u8 = undefined;
    var n: u16 = 99;
    try std.testing.expectEqual(codes.null_ptr, s.recvReport(&f, null, 8, &n));
    try std.testing.expectEqual(codes.null_ptr, s.recvReport(&f, &b, 8, null));
    try std.testing.expectEqual(codes.invalid_arg, s.recvReport(&f, &b, 0, &n));
    try std.testing.expectEqual(codes.ok, s.recvReport(&f, &b, 8, &n));
    try std.testing.expectEqual(@as(u16, 5), n);
    f.fail_name = "out";
    f.fail_code = 0x203;
    try std.testing.expectEqual(@as(u16, 0x203), s.recvReport(&f, &b, 8, &n));
    try std.testing.expectEqual(@as(u16, 0), n);
}

var cb_rc: u16 = 0;
var cb_hits: u32 = 0;
fn handler(_: ?*anyopaque, _: *const phid.Setup) callconv(.c) u16 {
    cb_hits += 1;
    return cb_rc;
}

fn req(bm: u8, b: u8, value: u16) phid.Setup {
    return .{ .bm_request_type = bm, .b_request = b, .w_value = value, .w_index = 0, .w_length = 0 };
}

test "class setups update idle and protocol, then the handler picks ACK or stall" {
    var f: Fake = .{};
    var s = try ready(&f, phid.speed_fs);
    var v: u8 = 0;
    try std.testing.expectEqual(codes.not_supported, s.handleSetup(&f, &req(0x40, phid.req_set_idle, 0)));
    try std.testing.expectEqual(codes.not_supported, s.handleSetup(&f, &req(phid.bm_class_iface_out, 0x05, 0)));
    try std.testing.expectEqual(codes.ok, s.handleSetup(&f, &req(phid.bm_class_iface_out, phid.req_set_idle, 0x7D00)));
    try std.testing.expectEqual(true, f.accept.?);
    try std.testing.expectEqual(codes.ok, s.getIdle(&f, &v));
    try std.testing.expectEqual(@as(u8, 0x7D), v);
    try std.testing.expectEqual(codes.ok, s.handleSetup(&f, &req(phid.bm_class_iface_out, phid.req_set_protocol, 0)));
    try std.testing.expectEqual(codes.ok, s.getProtocol(&f, &v));
    try std.testing.expectEqual(phid.proto_boot, v);
    try std.testing.expectEqual(codes.ok, s.handleSetup(&f, &req(phid.bm_class_iface_out, phid.req_set_protocol, 7)));
    try std.testing.expectEqual(codes.ok, s.getProtocol(&f, &v));
    try std.testing.expectEqual(phid.proto_boot, v);
    try std.testing.expectEqual(codes.ok, s.attachSetupHandler(&handler, null));
    cb_rc = 0x107;
    cb_hits = 0;
    try std.testing.expectEqual(codes.ok, s.handleSetup(&f, &req(phid.bm_class_iface_in, phid.req_get_report, 0x0100)));
    try std.testing.expectEqual(false, f.accept.?);
    cb_rc = 0;
    try std.testing.expectEqual(codes.ok, s.handleSetup(&f, &req(phid.bm_class_iface_in, phid.req_get_idle, 0)));
    try std.testing.expectEqual(true, f.accept.?);
    try std.testing.expectEqual(@as(u32, 2), cb_hits);
    try std.testing.expectEqual(codes.null_ptr, s.handleSetup(&f, null));
    try std.testing.expectEqual(codes.null_ptr, s.getIdle(&f, null));
    try std.testing.expectEqual(codes.null_ptr, s.getProtocol(&f, null));
}

test "close detaches, returns the deinit result and drops the handler" {
    var f: Fake = .{};
    var s = try ready(&f, phid.speed_hs);
    try std.testing.expectEqual(codes.ok, s.attachSetupHandler(&handler, null));
    f.fail_name = "deinit";
    f.fail_code = 0x204;
    try std.testing.expectEqual(@as(u16, 0x204), s.close(&f));
    try std.testing.expect(!s.initialized);
    try std.testing.expectEqual(@as(?phid.SetupFn, null), s.setup_cb);
    try std.testing.expectEqualStrings("attach", f.calls[f.count - 2]);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB host CDC-ECM class driver (was ra8_usb_hcdc_ecm.c).

const hc = @import("usb_host_ctrl.zig");

pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_invalid_state: u16 = 0x104;
pub const err_hw_init_failed: u16 = 0x201;
pub const err_null_ptr: u16 = 0x504;

pub const pipe_bulk_in: u8 = 1;
pub const pipe_bulk_out: u8 = 2;
pub const pipe_intr_in: u8 = 6;
pub const max_ethernet_frame: u16 = 1514;
const filter_all: u16 = 0x1F;
pub const mac_bytes: usize = 6;

pub const EcmDevice = extern struct {
    device_address: u8 = 0,
    bulk_in_ep: u8 = 0,
    bulk_out_ep: u8 = 0,
    intr_in_ep: u8 = 0,
    bulk_in_max_packet: u16 = 0,
    bulk_out_max_packet: u16 = 0,
    vendor_id: u16 = 0,
    product_id: u16 = 0,
    i_mac_address: u8 = 0,
    mac_address: [mac_bytes]u8 = @splat(0),
};

pub const AttachFn = *const fn (?*anyopaque, *const EcmDevice) callconv(.c) void;

pub const State = struct {
    initialized: bool = false,
    attached: bool = false,
    speed: u8 = 0,
    step: u8 = 0,
    attach_cb: ?AttachFn = null,
    attach_ctx: ?*anyopaque = null,
    device: EcmDevice = .{},
    link: u8 = 0,
};

fn bulkMaxPacket(speed: u8) u16 {
    return if (speed == 1) 512 else 64;
}

fn configurePipes(ops: anytype, st: *const State) u16 {
    const bulk_mp = bulkMaxPacket(st.speed);
    var err = ops.configureEndpoint(st.speed, pipe_bulk_in, st.device.bulk_in_ep, 1, 0, bulk_mp);
    if (err != ok) {
        ops.errVal("hcdc_ecm: bulk-in cfg", err);
        return err;
    }
    err = ops.configureEndpoint(st.speed, pipe_bulk_out, st.device.bulk_out_ep, 0, 0, bulk_mp);
    if (err != ok) {
        ops.errVal("hcdc_ecm: bulk-out cfg", err);
        return err;
    }
    return ops.configureEndpoint(st.speed, pipe_intr_in, st.device.intr_in_ep, 1, 1, 16);
}

fn setupSetPacketFilter(ops: anytype, speed: u8, filter_mask: u16) u16 {
    const setup = hc.SetupPacket{
        .bm_request_type = 0x21,
        .b_request = 0x43,
        .w_value = filter_mask,
        .w_index = 1,
        .w_length = 0,
    };
    return ops.hostSetupRequest(speed, &setup);
}

fn hexNibble(ch: u8) ?u8 {
    if (ch >= '0' and ch <= '9') return ch - '0';
    if (ch >= 'a' and ch <= 'f') return 0x0A + (ch - 'a');
    if (ch >= 'A' and ch <= 'F') return 0x0A + (ch - 'A');
    return null;
}

fn walkConfig(st: *State) void {
    const mp = bulkMaxPacket(st.speed);
    st.device.device_address = 1;
    st.device.bulk_in_ep = 1;
    st.device.bulk_out_ep = 2;
    st.device.intr_in_ep = 3;
    st.device.bulk_in_max_packet = mp;
    st.device.bulk_out_max_packet = mp;
    st.device.i_mac_address = 4;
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
    st.link = 0;
    st.initialized = true;
    ops.infoVal("host-CDC-ECM ready", speed);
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

pub fn sendFrame(ops: anytype, st: *const State, buf: ?[*]const u8, len: u16) u16 {
    if (!st.initialized or !st.attached) return err_invalid_state;
    if (buf == null and len != 0) return err_invalid_arg;
    if (len > max_ethernet_frame) return err_invalid_arg;
    return ops.queueIn(st.speed, pipe_bulk_out, buf, len);
}

pub fn recvFrame(ops: anytype, st: *const State, buf_opt: ?[*]u8, max_len: u16, got_len: ?*u16) u16 {
    const buf = buf_opt orelse {
        ops.err("ecm_recv: buf");
        return err_null_ptr;
    };
    const out_n = got_len orelse {
        ops.err("ecm_recv: got_len");
        return err_null_ptr;
    };
    if (!st.initialized or !st.attached) return err_invalid_state;
    if (max_len == 0) return err_invalid_arg;
    var inout_len = max_len;
    const err = ops.queueOut(st.speed, pipe_bulk_in, buf, &inout_len, true);
    out_n.* = if (err == ok) inout_len else 0;
    return err;
}

pub fn setPacketFilter(ops: anytype, st: *const State, filter_mask: u16) u16 {
    if (!st.initialized or !st.attached) return err_invalid_state;
    if ((filter_mask & ~filter_all) != 0) return err_invalid_arg;
    return setupSetPacketFilter(ops, st.speed, filter_mask);
}

pub fn getLinkStatus(ops: anytype, st: *const State, out_link: ?*u8) u16 {
    const out = out_link orelse {
        ops.err("ecm_link: out_link");
        return err_null_ptr;
    };
    if (!st.initialized or !st.attached) return err_invalid_state;
    const setup = hc.SetupPacket{
        .bm_request_type = 0xA1,
        .b_request = 0x44,
        .w_value = 0,
        .w_index = 1,
        .w_length = 1,
    };
    const err = ops.hostSetupRequest(st.speed, &setup);
    if (err == ok) out.* = st.link;
    return err;
}

pub fn parseMac(ops: anytype, chars_opt: ?[*]const u8, out_mac_opt: ?[*]u8) u16 {
    const chars = chars_opt orelse {
        ops.err("parse_mac: chars");
        return err_null_ptr;
    };
    const out_mac = out_mac_opt orelse {
        ops.err("parse_mac: out_mac");
        return err_null_ptr;
    };
    var i: usize = 0;
    while (i < mac_bytes) : (i += 1) {
        const hi = hexNibble(chars[i * 2]) orelse return err_invalid_arg;
        const lo = hexNibble(chars[i * 2 + 1]) orelse return err_invalid_arg;
        out_mac[i] = (hi << 4) | lo;
    }
    return ok;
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
            st.step = 5;
            const s = hc.SetupPacket{ .bm_request_type = 0x00, .b_request = 0x09, .w_value = 1, .w_index = 0, .w_length = 0 };
            return ops.hostSetupRequest(st.speed, &s);
        },
        5 => {
            walkConfig(st);
            st.step = 6;
            return ok;
        },
        6 => {
            st.step = 7;
            const s = hc.SetupPacket{
                .bm_request_type = 0x80,
                .b_request = 0x06,
                .w_value = (@as(u16, 0x03) << 8) | st.device.i_mac_address,
                .w_index = 0x0409,
                .w_length = 0x00FF,
            };
            return ops.hostSetupRequest(st.speed, &s);
        },
        7 => {
            st.step = 8;
            return setupSetPacketFilter(ops, st.speed, filter_all);
        },
        8 => {
            st.step = 9;
            const s = hc.SetupPacket{ .bm_request_type = 0x01, .b_request = 0x0B, .w_value = 1, .w_index = 1, .w_length = 0 };
            return ops.hostSetupRequest(st.speed, &s);
        },
        9 => {
            const pipes_err = configurePipes(ops, st);
            if (pipes_err != ok) {
                ops.errVal("hcdc_ecm: configure pipes", pipes_err);
                return pipes_err;
            }
            st.attached = true;
            st.step = 10;
            if (st.attach_cb) |cb| cb(st.attach_ctx, &st.device);
            return ok;
        },
        else => return ok,
    }
}

// --- tests ---

const std = @import("std");
const ecm = @This();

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

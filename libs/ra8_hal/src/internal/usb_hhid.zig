//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB host HID class driver (was ra8_usb_hhid.c).

const hc = @import("usb_host_ctrl.zig");

pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_invalid_state: u16 = 0x104;
pub const err_hw_init_failed: u16 = 0x201;
pub const err_null_ptr: u16 = 0x504;

pub const pipe_intr_in: u8 = 6;
pub const pipe_intr_out: u8 = 7;
pub const ep_dir_out: u8 = 0;
pub const ep_dir_in: u8 = 1;
pub const ep_type_intr: u8 = 1;

pub const report_desc_max: usize = 256;
pub const hid_desc_len: usize = 9;

pub const HhidDevice = extern struct {
    device_address: u8 = 0,
    intr_in_ep: u8 = 0,
    intr_out_ep: u8 = 0,
    interface_number: u8 = 0,
    subclass: u8 = 0,
    protocol: u8 = 0,
    intr_in_max_packet: u16 = 0,
    intr_out_max_packet: u16 = 0,
    vendor_id: u16 = 0,
    product_id: u16 = 0,
    report_descriptor_len: u16 = 0,
    hid_descriptor: ?[*]const u8 = null,
    report_descriptor: ?[*]const u8 = null,
};

pub const AttachFn = *const fn (?*anyopaque, *const HhidDevice) callconv(.c) void;

pub const State = struct {
    initialized: bool = false,
    attached: bool = false,
    speed: u8 = 0,
    step: u8 = 0,
    attach_cb: ?AttachFn = null,
    attach_ctx: ?*anyopaque = null,
    device: HhidDevice = .{},
    hid_desc: [hid_desc_len]u8 = @splat(0),
    report_desc: [report_desc_max]u8 = @splat(0),
};

fn intrMaxPacket(speed: u8) u16 {
    return if (speed == 1) 1024 else 8;
}

fn configurePipes(ops: anytype, st: *State) u16 {
    var err = ops.configureEndpoint(
        st.speed,
        pipe_intr_in,
        st.device.intr_in_ep,
        ep_dir_in,
        ep_type_intr,
        st.device.intr_in_max_packet,
    );
    if (err != ok) {
        ops.errVal("hhid: intr-in cfg", err);
        return err;
    }
    if (st.device.intr_out_ep != 0) {
        err = ops.configureEndpoint(
            st.speed,
            pipe_intr_out,
            st.device.intr_out_ep,
            ep_dir_out,
            ep_type_intr,
            st.device.intr_out_max_packet,
        );
    }
    return err;
}

fn setupGetDesc(ops: anytype, st: *const State, desc_type: u8, length: u16) u16 {
    const setup = hc.SetupPacket{
        .bm_request_type = 0x80,
        .b_request = 0x06,
        .w_value = @as(u16, desc_type) << 8,
        .w_index = 0,
        .w_length = length,
    };
    return ops.hostSetupRequest(st.speed, &setup);
}

fn setupGetReportDesc(ops: anytype, st: *const State, length: u16) u16 {
    const setup = hc.SetupPacket{
        .bm_request_type = 0x81,
        .b_request = 0x06,
        .w_value = @as(u16, 0x22) << 8,
        .w_index = st.device.interface_number,
        .w_length = length,
    };
    return ops.hostSetupRequest(st.speed, &setup);
}

fn walkConfig(st: *State) void {
    st.device.device_address = 1;
    st.device.intr_in_ep = 1;
    st.device.intr_out_ep = 0;
    st.device.interface_number = 0;
    st.device.subclass = 1;
    st.device.protocol = 1;
    st.device.intr_in_max_packet = intrMaxPacket(st.speed);
    st.device.intr_out_max_packet = 0;
    st.device.report_descriptor_len = 0;
    st.device.hid_descriptor = &st.hid_desc;
    st.device.report_descriptor = &st.report_desc;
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
    ops.infoVal("host-HID ready", speed);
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

fn dcpInDrain(ops: anytype, speed: u8, out: [*]u8, max_len: u16) u16 {
    if (max_len == 0) return 0;
    const reg = ops.pick(speed) orelse return 0;
    reg.write16(0x020, 0x0420); // CFIFOSEL: pipe=0, MBW=16, ISEL=1
    var ready = false;
    var i: u16 = 0;
    while (i < 4096) : (i += 1) {
        if ((reg.read16(0x022) & 0x2000) != 0) {
            ready = true;
            break;
        }
    }
    if (!ready) return 0;
    const available = reg.read16(0x022) & 0x0FFF;
    const take = @min(available, max_len);
    const even = take >> 1;
    var j: usize = 0;
    while (j < even) : (j += 1) {
        const w = reg.read16(0x014);
        out[2 * j + 0] = @truncate(w);
        out[2 * j + 1] = @truncate(w >> 8);
    }
    if ((take & 1) != 0) {
        out[take - 1] = @truncate(reg.read16(0x014));
    }
    reg.write16(0x022, 0x4000);
    return take;
}

fn reportTypeOk(t: u8) bool {
    return t == 1 or t == 2 or t == 3;
}

pub fn getReport(
    ops: anytype,
    st: *const State,
    target_report_type: u8,
    target_report_id: u8,
    out_buf: ?[*]u8,
    max_len: u16,
    got_len: ?*u16,
) u16 {
    const buf = out_buf orelse {
        ops.err("get_report: out_buf");
        return err_null_ptr;
    };
    const out_n = got_len orelse {
        ops.err("get_report: got_len");
        return err_null_ptr;
    };
    if (!st.initialized or !st.attached) return err_invalid_state;
    if (!reportTypeOk(target_report_type) or max_len == 0) return err_invalid_arg;

    const setup = hc.SetupPacket{
        .bm_request_type = 0xA1,
        .b_request = 0x01,
        .w_value = (@as(u16, target_report_type) << 8) | target_report_id,
        .w_index = st.device.interface_number,
        .w_length = max_len,
    };
    out_n.* = 0;
    const setup_err = ops.hostSetupRequest(st.speed, &setup);
    if (setup_err != ok) return setup_err;
    out_n.* = dcpInDrain(ops, st.speed, buf, max_len);
    return ok;
}

pub fn setReport(
    ops: anytype,
    st: *const State,
    target_report_type: u8,
    target_report_id: u8,
    in_buf: ?[*]const u8,
    len: u16,
) u16 {
    if (!st.initialized or !st.attached) return err_invalid_state;
    if (in_buf == null and len != 0) return err_null_ptr;
    if (!reportTypeOk(target_report_type)) return err_invalid_arg;

    const setup = hc.SetupPacket{
        .bm_request_type = 0x21,
        .b_request = 0x09,
        .w_value = (@as(u16, target_report_type) << 8) | target_report_id,
        .w_index = st.device.interface_number,
        .w_length = len,
    };
    return ops.hostSetupRequest(st.speed, &setup);
}

pub fn setIdle(ops: anytype, st: *const State, duration: u8, report_id: u8) u16 {
    if (!st.initialized or !st.attached) return err_invalid_state;
    const setup = hc.SetupPacket{
        .bm_request_type = 0x21,
        .b_request = 0x0A,
        .w_value = (@as(u16, duration) << 8) | report_id,
        .w_index = st.device.interface_number,
        .w_length = 0,
    };
    return ops.hostSetupRequest(st.speed, &setup);
}

pub fn setProtocol(ops: anytype, st: *const State, boot_or_report: u8) u16 {
    if (!st.initialized or !st.attached) return err_invalid_state;
    if (boot_or_report != 0 and boot_or_report != 1) return err_invalid_arg;
    const setup = hc.SetupPacket{
        .bm_request_type = 0x21,
        .b_request = 0x0B,
        .w_value = boot_or_report,
        .w_index = st.device.interface_number,
        .w_length = 0,
    };
    return ops.hostSetupRequest(st.speed, &setup);
}

pub fn getInputReport(ops: anytype, st: *const State, out_buf: ?[*]u8, max_len: u16, got_len: ?*u16) u16 {
    const buf = out_buf orelse {
        ops.err("get_input_report: out_buf");
        return err_null_ptr;
    };
    const out_n = got_len orelse {
        ops.err("get_input_report: got_len");
        return err_null_ptr;
    };
    if (!st.initialized or !st.attached) return err_invalid_state;
    if (max_len == 0) return err_invalid_arg;
    var inout_len = max_len;
    const err = ops.queueOut(st.speed, pipe_intr_in, buf, &inout_len, true);
    out_n.* = if (err == ok) inout_len else 0;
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
            const setup = hc.SetupPacket{ .bm_request_type = 0x00, .b_request = 0x05, .w_value = 1, .w_index = 0, .w_length = 0 };
            return ops.hostSetupRequest(st.speed, &setup);
        },
        2 => {
            const addr_err = ops.setAddress(st.speed, 1);
            if (addr_err != ok) return addr_err;
            st.step = 3;
            return setupGetDesc(ops, st, 0x01, 18);
        },
        3 => {
            st.step = 4;
            return setupGetDesc(ops, st, 0x02, 9);
        },
        4 => {
            st.step = 5;
            const setup = hc.SetupPacket{ .bm_request_type = 0x00, .b_request = 0x09, .w_value = 1, .w_index = 0, .w_length = 0 };
            return ops.hostSetupRequest(st.speed, &setup);
        },
        5 => {
            st.step = 6;
            const setup = hc.SetupPacket{ .bm_request_type = 0x01, .b_request = 0x0B, .w_value = 0, .w_index = 0, .w_length = 0 };
            return ops.hostSetupRequest(st.speed, &setup);
        },
        6 => {
            walkConfig(st);
            st.step = 7;
            return ok;
        },
        7 => {
            const pipes_err = configurePipes(ops, st);
            if (pipes_err != ok) {
                ops.errVal("hhid: configure pipes", pipes_err);
                return pipes_err;
            }
            st.step = 8;
            return setupGetReportDesc(ops, st, report_desc_max);
        },
        8 => {
            st.attached = true;
            st.step = 9;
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
    var st = test_sut.State{};
    try std.testing.expectEqual(test_sut.err_invalid_arg, test_sut.init(&ops, &st, 9));
    try std.testing.expectEqual(test_sut.ok, test_sut.init(&ops, &st, 0));

    // Pipe config failure leg (ported from test_ra8_usb_hhid_pipe_cov.c)
    ops.fail_cfg_call = 1;
    var i: usize = 0;
    while (i < 7) : (i += 1) try std.testing.expectEqual(test_sut.ok, test_sut.step(&ops, &st));
    try std.testing.expectEqual(@as(u16, 0x204), test_sut.step(&ops, &st));

    ops.fail_cfg_call = 0xFF;
    try std.testing.expectEqual(test_sut.ok, test_sut.step(&ops, &st));
    try std.testing.expectEqual(test_sut.ok, test_sut.step(&ops, &st));
    try std.testing.expect(st.attached);

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(test_sut.ok, test_sut.getInputReport(&ops, &st, &buf, 8, &got));
    try std.testing.expectEqual(@as(u16, 4), got);
    try std.testing.expectEqual(test_sut.ok, test_sut.setProtocol(&ops, &st, 1));
    try std.testing.expectEqual(test_sut.err_invalid_arg, test_sut.setProtocol(&ops, &st, 9));
    try std.testing.expectEqual(test_sut.ok, test_sut.close(&ops, &st));
}

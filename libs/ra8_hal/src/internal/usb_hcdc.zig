//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB host CDC-ACM class driver (was ra8_usb_hcdc.c).

const hc = @import("usb_host_ctrl.zig");

pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_invalid_state: u16 = 0x104;
pub const err_hw_init_failed: u16 = 0x201;
pub const err_null_ptr: u16 = 0x504;

pub const pipe_bulk_in: u8 = 1;
pub const pipe_bulk_out: u8 = 2;
pub const pipe_intr_in: u8 = 6;

pub const HcdcDevice = extern struct {
    device_address: u8 = 0,
    bulk_in_ep: u8 = 0,
    bulk_out_ep: u8 = 0,
    intr_in_ep: u8 = 0,
    bulk_in_max_packet: u16 = 0,
    bulk_out_max_packet: u16 = 0,
    vendor_id: u16 = 0,
    product_id: u16 = 0,
};

pub const AttachFn = *const fn (?*anyopaque, *const HcdcDevice) callconv(.c) void;

pub const State = struct {
    initialized: bool = false,
    attached: bool = false,
    speed: u8 = 0,
    step: u8 = 0,
    attach_cb: ?AttachFn = null,
    attach_ctx: ?*anyopaque = null,
    device: HcdcDevice = .{},
};

fn bulkMaxPacket(speed: u8) u16 {
    return if (speed == 1) 512 else 64;
}

fn configurePipes(ops: anytype, st: *const State) u16 {
    const bulk_mp = bulkMaxPacket(st.speed);
    var err = ops.configureEndpoint(st.speed, pipe_bulk_in, st.device.bulk_in_ep, 1, 0, bulk_mp);
    if (err != ok) {
        ops.errVal("hcdc: bulk-in cfg", err);
        return err;
    }
    err = ops.configureEndpoint(st.speed, pipe_bulk_out, st.device.bulk_out_ep, 0, 0, bulk_mp);
    if (err != ok) {
        ops.errVal("hcdc: bulk-out cfg", err);
        return err;
    }
    return ops.configureEndpoint(st.speed, pipe_intr_in, st.device.intr_in_ep, 1, 1, 8);
}

fn walkConfig(st: *State) void {
    const mp = bulkMaxPacket(st.speed);
    st.device.device_address = 1;
    st.device.bulk_in_ep = 1;
    st.device.bulk_out_ep = 2;
    st.device.intr_in_ep = 3;
    st.device.bulk_in_max_packet = mp;
    st.device.bulk_out_max_packet = mp;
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
    ops.infoVal("host-CDC ready", speed);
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

pub fn send(ops: anytype, st: *const State, data: ?[*]const u8, len: u16) u16 {
    if (!st.initialized or !st.attached) return err_invalid_state;
    if (data == null and len != 0) return err_invalid_arg;
    return ops.queueIn(st.speed, pipe_bulk_out, data, len);
}

pub fn recv(ops: anytype, st: *const State, out_buf: ?[*]u8, max_len: u16, got_len: ?*u16) u16 {
    const buf = out_buf orelse {
        ops.err("hcdc_recv: out_buf");
        return err_null_ptr;
    };
    const out_n = got_len orelse {
        ops.err("hcdc_recv: got_len");
        return err_null_ptr;
    };
    if (!st.initialized or !st.attached) return err_invalid_state;
    if (max_len == 0) return err_invalid_arg;
    var inout_len = max_len;
    const err = ops.queueOut(st.speed, pipe_bulk_in, buf, &inout_len, true);
    out_n.* = if (err == ok) inout_len else 0;
    return err;
}

pub fn setLineCoding(ops: anytype, st: *const State, baud: u32, parity: u8, stop_bits: u8) u16 {
    if (!st.initialized or !st.attached) return err_invalid_state;
    if (baud < 1 or parity > 4 or stop_bits > 2) return err_invalid_arg;
    const setup = hc.SetupPacket{
        .bm_request_type = 0x21,
        .b_request = 0x20,
        .w_value = 0,
        .w_index = 0,
        .w_length = 7,
    };
    return ops.hostSetupRequest(st.speed, &setup);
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
            st.step = 6;
            const s = hc.SetupPacket{ .bm_request_type = 0x01, .b_request = 0x0B, .w_value = 0, .w_index = 0, .w_length = 0 };
            return ops.hostSetupRequest(st.speed, &s);
        },
        6 => {
            walkConfig(st);
            st.step = 7;
            return ok;
        },
        7 => {
            const pipes_err = configurePipes(ops, st);
            if (pipes_err != ok) {
                ops.errVal("hcdc: configure pipes", pipes_err);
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

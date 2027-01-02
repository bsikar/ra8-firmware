//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig CDC-ACM and HID device class implementations.

const std = @import("std");
const t = @import("usb_types");
const dev = @import("usb_device.zig");
const sys = @import("usb_system.zig");

const max_pkt: usize = 64;

const CdcInstance = struct {
    in_use: bool = false,
    param: t.CdcAcmConfig = .{},
    ep_in: ?*t.Endpoint = null,
    ep_out: ?*t.Endpoint = null,
    line_coding: [7]u8 = .{ 0x00, 0xC2, 0x01, 0x00, 0x00, 0x00, 0x08 }, // 115200 8N1
    dtr_rts: u16 = 0,
};

const HidInstance = struct {
    in_use: bool = false,
    param: t.HidConfig = .{},
    ep_in: ?*t.Endpoint = null,
    idle_rate: u8 = 0,
    protocol: u8 = 1,
    in_buf: [64]u8 = @splat(0),
};

var cdc_state: CdcInstance = .{};
var hid_state: HidInstance = .{};

pub fn resetState() void {
    cdc_state = .{};
    hid_state = .{};
}

fn findEndpoints(
    iface: *t.Interface,
    ep_in: *?*t.Endpoint,
    ep_out: *?*t.Endpoint,
    want_attr: u8,
) void {
    ep_in.* = null;
    ep_out.* = null;
    var cur = iface.first_endpoint;
    var ep_steps: usize = 0;
    while (cur) |ep| {
        if (ep_steps >= 32) break;
        ep_steps += 1;
        const attr = ep.descriptor.bmAttributes & 0x03;
        const addr = ep.descriptor.bEndpointAddress;
        if (attr == want_attr) {
            if ((addr & 0x80) != 0) {
                if (ep_in.* == null) ep_in.* = ep;
            } else {
                if (ep_out.* == null) ep_out.* = ep;
            }
        }
        cur = ep.next_endpoint;
    }
}

pub fn cdcAcmClassEntry(command: ?*t.ClassCommand) u32 {
    const cmd = command orelse return t.status_error;
    switch (cmd.request) {
        t.class_cmd_initialize => {
            cdc_state = .{ .in_use = true };
            if (cmd.parameter) |p| {
                const param: *const t.CdcAcmConfig = @ptrCast(@alignCast(p));
                cdc_state.param = param.*;
            }
            return t.status_ok;
        },
        t.class_cmd_uninitialize => {
            cdc_state = .{};
            return t.status_ok;
        },
        t.class_cmd_activate => {
            if (cmd.interface) |ip| {
                const iface: *t.Interface = @ptrCast(@alignCast(ip));
                var in_ep: ?*t.Endpoint = null;
                var out_ep: ?*t.Endpoint = null;
                findEndpoints(iface, &in_ep, &out_ep, 2); // Bulk
                if (in_ep != null) cdc_state.ep_in = in_ep;
                if (out_ep != null) cdc_state.ep_out = out_ep;
                iface.class_instance = &cdc_state;
                if (iface.descriptor.bInterfaceClass != 0x02) {
                    // Data interface (class 0x0A): trigger activate once bulk EPs bind.
                    if (cdc_state.param.activate) |act| {
                        act(&cdc_state);
                    }
                } else if (in_ep != null and out_ep != null) {
                    if (cdc_state.param.activate) |act| {
                        act(&cdc_state);
                    }
                }
            }
            return t.status_ok;
        },
        t.class_cmd_deactivate => {
            if (cdc_state.param.deactivate) |deact| {
                deact(&cdc_state);
            }
            cdc_state.ep_in = null;
            cdc_state.ep_out = null;
            return t.status_ok;
        },
        t.class_cmd_request => {
            const tr: *t.Transfer = @ptrCast(@alignCast(cmd.parameter orelse return t.status_error));
            const slave = sys.system_device orelse return t.status_error;
            const setup = &tr.setup;
            const b_req = setup[1];
            const w_val = @as(u16, setup[2]) | (@as(u16, setup[3]) << 8);
            const w_len = @as(u16, setup[6]) | (@as(u16, setup[7]) << 8);
            switch (b_req) {
                0x20 => { // SET_LINE_CODING
                    if (tr.data_ptr) |dp| {
                        const n = @min(@as(usize, tr.actual_len), cdc_state.line_coding.len);
                        @memcpy(cdc_state.line_coding[0..n], dp[0..n]);
                    }
                    if (cdc_state.param.parameter_change) |chg| chg(&cdc_state);
                    return t.status_ok;
                },
                0x21 => { // GET_LINE_CODING
                    return dev.replyEp0In(slave, tr, &cdc_state.line_coding, w_len);
                },
                0x22 => { // SET_CONTROL_LINE_STATE
                    cdc_state.dtr_rts = w_val;
                    if (cdc_state.param.parameter_change) |chg| chg(&cdc_state);
                    return t.status_ok;
                },
                0x23 => return t.status_ok, // SEND_BREAK
                else => return t.status_error,
            }
        },
        else => return t.status_ok,
    }
}

pub fn cdcAcmRead(
    cdc_acm: ?*CdcInstance,
    buffer: ?[*]u8,
    requested_length: usize,
    actual_length: ?*usize,
) u32 {
    if (actual_length) |out| out.* = 0;
    const inst = cdc_acm orelse return t.status_error;
    if (requested_length > 0 and buffer == null) return t.status_error;
    const ep = inst.ep_out orelse return t.status_error;
    const tr = &ep.transfer_request;
    tr.data_ptr = buffer;
    tr.current_data_ptr = buffer;
    tr.timeout = t.wait_forever;
    const rc = dev.transferRequest(tr, max_pkt, requested_length);
    if (actual_length) |out| out.* = tr.actual_len;
    return rc;
}

pub fn cdcAcmWrite(
    cdc_acm: ?*CdcInstance,
    buffer: ?[*]u8,
    requested_length: usize,
    actual_length: ?*usize,
) u32 {
    if (actual_length) |out| out.* = 0;
    const inst = cdc_acm orelse return t.status_error;
    if (requested_length > 0 and buffer == null) return t.status_error;
    const ep = inst.ep_in orelse return t.status_error;
    const tr = &ep.transfer_request;
    tr.data_ptr = buffer;
    tr.current_data_ptr = buffer;
    tr.timeout = t.wait_forever;
    const rc = dev.transferRequest(tr, requested_length, requested_length);
    if (actual_length) |out| out.* = tr.actual_len;
    return rc;
}

pub fn hidClassEntry(command: ?*t.ClassCommand) u32 {
    const cmd = command orelse return t.status_error;
    switch (cmd.request) {
        t.class_cmd_initialize => {
            hid_state = .{ .in_use = true };
            if (cmd.parameter) |p| {
                const param: *const t.HidConfig = @ptrCast(@alignCast(p));
                hid_state.param = param.*;
            }
            return t.status_ok;
        },
        t.class_cmd_uninitialize => {
            hid_state = .{};
            return t.status_ok;
        },
        t.class_cmd_activate => {
            if (cmd.interface) |ip| {
                const iface: *t.Interface = @ptrCast(@alignCast(ip));
                var out_ep: ?*t.Endpoint = null;
                findEndpoints(iface, &hid_state.ep_in, &out_ep, 3); // Interrupt
                iface.class_instance = &hid_state;
            }
            if (hid_state.param.activate) |act| act(&hid_state);
            return t.status_ok;
        },
        t.class_cmd_deactivate => {
            if (hid_state.param.deactivate) |deact| deact(&hid_state);
            hid_state.ep_in = null;
            return t.status_ok;
        },
        t.class_cmd_request => {
            const tr: *t.Transfer = @ptrCast(@alignCast(cmd.parameter orelse return t.status_error));
            const slave = sys.system_device orelse return t.status_error;
            const setup = &tr.setup;
            const b_req = setup[1];
            const w_val = @as(u16, setup[2]) | (@as(u16, setup[3]) << 8);
            const w_len = @as(u16, setup[6]) | (@as(u16, setup[7]) << 8);
            if (b_req == 0x06 and (w_val >> 8) == 0x22) { // GET_DESCRIPTOR(HID_REPORT)
                const addr = hid_state.param.report_address orelse return t.status_error;
                const len: usize = @intCast(hid_state.param.report_length);
                return dev.replyEp0In(slave, tr, addr[0..len], w_len);
            }
            switch (b_req) {
                0x01 => { // GET_REPORT
                    if (hid_state.param.get_callback) |cb| {
                        var ev: t.HidEvent = .{
                            .report_id = @truncate(w_val),
                            .report_type = w_val >> 8,
                        };
                        if (cb(&hid_state, &ev) != t.status_ok) return t.status_error;
                        const n = @min(@as(usize, ev.length), ev.buffer.len);
                        return dev.replyEp0In(slave, tr, ev.buffer[0..n], w_len);
                    }
                    return t.status_error;
                },
                0x02 => return dev.replyEp0In(slave, tr, &[_]u8{hid_state.idle_rate}, w_len),
                0x03 => return dev.replyEp0In(slave, tr, &[_]u8{hid_state.protocol}, w_len),
                0x09 => { // SET_REPORT
                    if (hid_state.param.callback) |cb| {
                        var ev: t.HidEvent = .{
                            .report_id = @truncate(w_val),
                            .report_type = w_val >> 8,
                            .length = 0,
                        };
                        if (tr.data_ptr) |dp| {
                            const n = @min(@as(usize, tr.actual_len), ev.buffer.len);
                            @memcpy(ev.buffer[0..n], dp[0..n]);
                            ev.length = @intCast(n);
                        }
                        return cb(&hid_state, &ev);
                    }
                    return t.status_ok;
                },
                0x0A => {
                    hid_state.idle_rate = @truncate(w_val >> 8);
                    return t.status_ok;
                },
                0x0B => {
                    hid_state.protocol = @truncate(w_val);
                    return t.status_ok;
                },
                else => return t.status_error,
            }
        },
        else => return t.status_ok,
    }
}

pub fn hidEventSet(
    hid: ?*HidInstance,
    hid_event: ?*const t.HidEvent,
) u32 {
    const inst = hid orelse return t.status_error;
    const ev = hid_event orelse return t.status_error;
    const ep = inst.ep_in orelse return t.status_error;
    const len = @min(@as(usize, ev.length), @min(inst.in_buf.len, ev.buffer.len));
    @memcpy(inst.in_buf[0..len], ev.buffer[0..len]);

    const tr = &ep.transfer_request;
    tr.data_ptr = &inst.in_buf;
    tr.current_data_ptr = &inst.in_buf;
    tr.timeout = t.wait_forever;
    return dev.transferRequest(tr, @intCast(len), @intCast(len));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USBX CDC-ACM and HID device class compatibility implementations.

const std = @import("std");
const t = @import("usb_types");
const dev = @import("usb_device.zig");
const sys = @import("usb_system.zig");

const max_pkt: usize = 64;

const CdcInstance = struct {
    in_use: bool = false,
    param: t.UxSlaveClassCdcAcmParameter = .{},
    ep_in: ?*t.UxSlaveEndpoint = null,
    ep_out: ?*t.UxSlaveEndpoint = null,
    line_coding: [7]u8 = .{ 0x00, 0xC2, 0x01, 0x00, 0x00, 0x00, 0x08 }, // 115200 8N1
    dtr_rts: u16 = 0,
};

const HidInstance = struct {
    in_use: bool = false,
    param: t.UxSlaveClassHidParameter = .{},
    ep_in: ?*t.UxSlaveEndpoint = null,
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
    iface: *t.UxSlaveInterface,
    ep_in: *?*t.UxSlaveEndpoint,
    ep_out: *?*t.UxSlaveEndpoint,
    want_attr: u8,
) void {
    ep_in.* = null;
    ep_out.* = null;
    var cur = iface.ux_slave_interface_first_endpoint;
    var ep_steps: usize = 0;
    while (cur) |ep| {
        if (ep_steps >= 32) break;
        ep_steps += 1;
        const attr = ep.ux_slave_endpoint_descriptor.bmAttributes & 0x03;
        const addr = ep.ux_slave_endpoint_descriptor.bEndpointAddress;
        if (attr == want_attr) {
            if ((addr & 0x80) != 0) {
                if (ep_in.* == null) ep_in.* = ep;
            } else {
                if (ep_out.* == null) ep_out.* = ep;
            }
        }
        cur = ep.ux_slave_endpoint_next_endpoint;
    }
}

pub fn _ux_device_class_cdc_acm_entry(command: ?*t.UxSlaveClassCommand) callconv(.c) u32 {
    const cmd = command orelse return t.UX_ERROR;
    switch (cmd.ux_slave_class_command_request) {
        t.UX_SLAVE_CLASS_COMMAND_INITIALIZE => {
            cdc_state = .{ .in_use = true };
            if (cmd.ux_slave_class_command_parameter) |p| {
                const param: *const t.UxSlaveClassCdcAcmParameter = @ptrCast(@alignCast(p));
                cdc_state.param = param.*;
            }
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_UNINITIALIZE => {
            cdc_state = .{};
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_ACTIVATE => {
            if (cmd.ux_slave_class_command_interface) |ip| {
                const iface: *t.UxSlaveInterface = @ptrCast(@alignCast(ip));
                var in_ep: ?*t.UxSlaveEndpoint = null;
                var out_ep: ?*t.UxSlaveEndpoint = null;
                findEndpoints(iface, &in_ep, &out_ep, 2); // Bulk
                if (in_ep != null) cdc_state.ep_in = in_ep;
                if (out_ep != null) cdc_state.ep_out = out_ep;
                iface.ux_slave_interface_class_instance = &cdc_state;
                if (iface.ux_slave_interface_descriptor.bInterfaceClass != 0x02) {
                    // Data interface (class 0x0A): trigger activate once bulk EPs bind.
                    if (cdc_state.param.ux_slave_class_cdc_acm_instance_activate) |act| {
                        act(&cdc_state);
                    }
                } else if (in_ep != null and out_ep != null) {
                    if (cdc_state.param.ux_slave_class_cdc_acm_instance_activate) |act| {
                        act(&cdc_state);
                    }
                }
            }
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_DEACTIVATE => {
            if (cdc_state.param.ux_slave_class_cdc_acm_instance_deactivate) |deact| {
                deact(&cdc_state);
            }
            cdc_state.ep_in = null;
            cdc_state.ep_out = null;
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_REQUEST => {
            const tr: *t.UxSlaveTransfer = @ptrCast(@alignCast(cmd.ux_slave_class_command_parameter orelse return t.UX_ERROR));
            const slave = sys.system_slave orelse return t.UX_ERROR;
            const setup = &tr.ux_slave_transfer_request_setup;
            const b_req = setup[1];
            const w_val = @as(u16, setup[2]) | (@as(u16, setup[3]) << 8);
            const w_len = @as(u16, setup[6]) | (@as(u16, setup[7]) << 8);
            switch (b_req) {
                0x20 => { // SET_LINE_CODING
                    if (tr.ux_slave_transfer_request_data_pointer) |dp| {
                        const n = @min(@as(usize, tr.ux_slave_transfer_request_actual_length), cdc_state.line_coding.len);
                        @memcpy(cdc_state.line_coding[0..n], dp[0..n]);
                    }
                    if (cdc_state.param.ux_slave_class_cdc_acm_parameter_change) |chg| chg(&cdc_state);
                    return t.UX_SUCCESS;
                },
                0x21 => { // GET_LINE_CODING
                    return dev.replyEp0In(slave, tr, &cdc_state.line_coding, w_len);
                },
                0x22 => { // SET_CONTROL_LINE_STATE
                    cdc_state.dtr_rts = w_val;
                    if (cdc_state.param.ux_slave_class_cdc_acm_parameter_change) |chg| chg(&cdc_state);
                    return t.UX_SUCCESS;
                },
                0x23 => return t.UX_SUCCESS, // SEND_BREAK
                else => return t.UX_ERROR,
            }
        },
        else => return t.UX_SUCCESS,
    }
}

pub fn _ux_device_class_cdc_acm_read(
    cdc_acm: ?*CdcInstance,
    buffer: ?[*]u8,
    requested_length: usize,
    actual_length: ?*usize,
) u32 {
    if (actual_length) |out| out.* = 0;
    const inst = cdc_acm orelse return t.UX_ERROR;
    if (requested_length > 0 and buffer == null) return t.UX_ERROR;
    const ep = inst.ep_out orelse return t.UX_ERROR;
    const tr = &ep.ux_slave_endpoint_transfer_request;
    tr.ux_slave_transfer_request_data_pointer = buffer;
    tr.ux_slave_transfer_request_current_data_pointer = buffer;
    tr.ux_slave_transfer_request_timeout = t.UX_WAIT_FOREVER;
    const rc = dev.transferRequest(tr, max_pkt, requested_length);
    if (actual_length) |out| out.* = tr.ux_slave_transfer_request_actual_length;
    return rc;
}

pub fn _ux_device_class_cdc_acm_write(
    cdc_acm: ?*CdcInstance,
    buffer: ?[*]u8,
    requested_length: usize,
    actual_length: ?*usize,
) u32 {
    if (actual_length) |out| out.* = 0;
    const inst = cdc_acm orelse return t.UX_ERROR;
    if (requested_length > 0 and buffer == null) return t.UX_ERROR;
    const ep = inst.ep_in orelse return t.UX_ERROR;
    const tr = &ep.ux_slave_endpoint_transfer_request;
    tr.ux_slave_transfer_request_data_pointer = buffer;
    tr.ux_slave_transfer_request_current_data_pointer = buffer;
    tr.ux_slave_transfer_request_timeout = t.UX_WAIT_FOREVER;
    const rc = dev.transferRequest(tr, requested_length, requested_length);
    if (actual_length) |out| out.* = tr.ux_slave_transfer_request_actual_length;
    return rc;
}

pub fn _ux_device_class_hid_entry(command: ?*t.UxSlaveClassCommand) callconv(.c) u32 {
    const cmd = command orelse return t.UX_ERROR;
    switch (cmd.ux_slave_class_command_request) {
        t.UX_SLAVE_CLASS_COMMAND_INITIALIZE => {
            hid_state = .{ .in_use = true };
            if (cmd.ux_slave_class_command_parameter) |p| {
                const param: *const t.UxSlaveClassHidParameter = @ptrCast(@alignCast(p));
                hid_state.param = param.*;
            }
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_UNINITIALIZE => {
            hid_state = .{};
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_ACTIVATE => {
            if (cmd.ux_slave_class_command_interface) |ip| {
                const iface: *t.UxSlaveInterface = @ptrCast(@alignCast(ip));
                var out_ep: ?*t.UxSlaveEndpoint = null;
                findEndpoints(iface, &hid_state.ep_in, &out_ep, 3); // Interrupt
                iface.ux_slave_interface_class_instance = &hid_state;
            }
            if (hid_state.param.ux_slave_class_hid_instance_activate) |act| act(&hid_state);
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_DEACTIVATE => {
            if (hid_state.param.ux_slave_class_hid_instance_deactivate) |deact| deact(&hid_state);
            hid_state.ep_in = null;
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_REQUEST => {
            const tr: *t.UxSlaveTransfer = @ptrCast(@alignCast(cmd.ux_slave_class_command_parameter orelse return t.UX_ERROR));
            const slave = sys.system_slave orelse return t.UX_ERROR;
            const setup = &tr.ux_slave_transfer_request_setup;
            const b_req = setup[1];
            const w_val = @as(u16, setup[2]) | (@as(u16, setup[3]) << 8);
            const w_len = @as(u16, setup[6]) | (@as(u16, setup[7]) << 8);
            if (b_req == 0x06 and (w_val >> 8) == 0x22) { // GET_DESCRIPTOR(HID_REPORT)
                const addr = hid_state.param.ux_device_class_hid_parameter_report_address orelse return t.UX_ERROR;
                const len: usize = @intCast(hid_state.param.ux_device_class_hid_parameter_report_length);
                return dev.replyEp0In(slave, tr, addr[0..len], w_len);
            }
            switch (b_req) {
                0x01 => { // GET_REPORT
                    if (hid_state.param.ux_device_class_hid_parameter_get_callback) |cb| {
                        var ev: t.UxSlaveClassHidEvent = .{
                            .ux_device_class_hid_event_report_id = @truncate(w_val),
                            .ux_device_class_hid_event_report_type = w_val >> 8,
                        };
                        if (cb(&hid_state, &ev) != t.UX_SUCCESS) return t.UX_ERROR;
                        const n = @min(@as(usize, ev.ux_device_class_hid_event_length), ev.ux_device_class_hid_event_buffer.len);
                        return dev.replyEp0In(slave, tr, ev.ux_device_class_hid_event_buffer[0..n], w_len);
                    }
                    return t.UX_ERROR;
                },
                0x02 => return dev.replyEp0In(slave, tr, &[_]u8{hid_state.idle_rate}, w_len),
                0x03 => return dev.replyEp0In(slave, tr, &[_]u8{hid_state.protocol}, w_len),
                0x09 => { // SET_REPORT
                    if (hid_state.param.ux_device_class_hid_parameter_callback) |cb| {
                        var ev: t.UxSlaveClassHidEvent = .{
                            .ux_device_class_hid_event_report_id = @truncate(w_val),
                            .ux_device_class_hid_event_report_type = w_val >> 8,
                            .ux_device_class_hid_event_length = 0,
                        };
                        if (tr.ux_slave_transfer_request_data_pointer) |dp| {
                            const n = @min(@as(usize, tr.ux_slave_transfer_request_actual_length), ev.ux_device_class_hid_event_buffer.len);
                            @memcpy(ev.ux_device_class_hid_event_buffer[0..n], dp[0..n]);
                            ev.ux_device_class_hid_event_length = @intCast(n);
                        }
                        return cb(&hid_state, &ev);
                    }
                    return t.UX_SUCCESS;
                },
                0x0A => {
                    hid_state.idle_rate = @truncate(w_val >> 8);
                    return t.UX_SUCCESS;
                },
                0x0B => {
                    hid_state.protocol = @truncate(w_val);
                    return t.UX_SUCCESS;
                },
                else => return t.UX_ERROR,
            }
        },
        else => return t.UX_SUCCESS,
    }
}

pub fn _ux_device_class_hid_event_set(
    hid: ?*HidInstance,
    hid_event: ?*const t.UxSlaveClassHidEvent,
) u32 {
    const inst = hid orelse return t.UX_ERROR;
    const ev = hid_event orelse return t.UX_ERROR;
    const ep = inst.ep_in orelse return t.UX_ERROR;
    const len = @min(@as(usize, ev.ux_device_class_hid_event_length), @min(inst.in_buf.len, ev.ux_device_class_hid_event_buffer.len));
    @memcpy(inst.in_buf[0..len], ev.ux_device_class_hid_event_buffer[0..len]);

    const tr = &ep.ux_slave_endpoint_transfer_request;
    tr.ux_slave_transfer_request_data_pointer = &inst.in_buf;
    tr.ux_slave_transfer_request_current_data_pointer = &inst.in_buf;
    tr.ux_slave_transfer_request_timeout = t.UX_WAIT_FOREVER;
    return dev.transferRequest(tr, @intCast(len), @intCast(len));
}

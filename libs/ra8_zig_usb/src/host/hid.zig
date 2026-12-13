//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB Host HID 1.11 class driver supporting Boot Protocol (Keyboard / Mouse)
//! and Report Protocol (Report Descriptor fetch + short-item parser, GET/SET
//! Report/Idle/Protocol, Interrupt IN/OUT). Zero heap allocation.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const desc = @import("../core/descriptor.zig");
const hcd_mod = @import("../hal/hcd.zig");
const host_stack = @import("stack.zig");
const dev_hid = @import("../device/hid.zig");

pub const UsbError = ch9.UsbError;
pub const HostStack = host_stack.HostStack;
pub const EnumeratedDevice = host_stack.EnumeratedDevice;

/// Decoded 8-byte Boot Keyboard input report.
pub const BootKeyboardReport = struct {
    modifiers: u8,
    reserved: u8,
    keys: [6]u8,

    pub fn decode(data: []const u8) UsbError!BootKeyboardReport {
        if (data.len < 8) return error.ProtocolError;
        return .{
            .modifiers = data[0],
            .reserved = data[1],
            .keys = data[2..8].*,
        };
    }
};

/// Decoded Boot Mouse input report (3 or 4 bytes).
pub const BootMouseReport = struct {
    buttons: u8,
    dx: i8,
    dy: i8,
    wheel: i8 = 0,

    pub fn decode(data: []const u8) UsbError!BootMouseReport {
        if (data.len < 3) return error.ProtocolError;
        return .{
            .buttons = data[0],
            .dx = @bitCast(data[1]),
            .dy = @bitCast(data[2]),
            .wheel = if (data.len >= 4) @bitCast(data[3]) else 0,
        };
    }
};

/// Summary extracted by parsing a raw HID 1.11 Report Descriptor.
pub const ReportDescSummary = struct {
    usage_page: u16 = 0,
    top_usage: u16 = 0,
    input_bits: u32 = 0,
    output_bits: u32 = 0,
    feature_bits: u32 = 0,
    has_report_ids: bool = false,
};

/// Zero-allocation HID 1.11 Report Descriptor short-item parser.
pub fn parseReportDescriptor(raw: []const u8) UsbError!ReportDescSummary {
    var summary: ReportDescSummary = .{};
    var report_size: u32 = 0;
    var report_count: u32 = 0;
    var seen_top_usage = false;
    var i: usize = 0;

    while (i < raw.len) {
        const prefix = raw[i];
        i += 1;
        if (prefix == 0xFE) {
            // Long item: length byte + tag byte + payload
            if (i + 2 > raw.len) return error.InvalidDescriptor;
            const long_len = raw[i];
            i += 2 + long_len;
            if (i > raw.len) return error.InvalidDescriptor;
            continue;
        }
        const size_code: u2 = @truncate(prefix & 0x03);
        const item_len: usize = switch (size_code) {
            0 => 0,
            1 => 1,
            2 => 2,
            3 => 4,
        };
        if (i + item_len > raw.len) return error.InvalidDescriptor;
        var val: u32 = 0;
        for (0..item_len) |b| {
            val |= @as(u32, raw[i + b]) << @intCast(b * 8);
        }
        i += item_len;

        const item_type: u2 = @truncate((prefix >> 2) & 0x03);
        const tag: u4 = @truncate((prefix >> 4) & 0x0F);

        switch (item_type) {
            0 => { // Main items
                const total_bits = report_size * report_count;
                switch (tag) {
                    0x8 => summary.input_bits += total_bits, // Input
                    0x9 => summary.output_bits += total_bits, // Output
                    0xB => summary.feature_bits += total_bits, // Feature
                    else => {},
                }
            },
            1 => { // Global items
                switch (tag) {
                    0x0 => {
                        if (summary.usage_page == 0) summary.usage_page = @truncate(val);
                    },
                    0x7 => report_size = val,
                    0x8 => summary.has_report_ids = true,
                    0x9 => report_count = val,
                    else => {},
                }
            },
            2 => { // Local items
                if (tag == 0x0 and !seen_top_usage) {
                    summary.top_usage = @truncate(val);
                    seen_top_usage = true;
                }
            },
            else => {},
        }
    }
    return summary;
}

/// Zero-allocation USB Host HID driver.
pub const HostHid = struct {
    pub const max_report_desc_len: usize = 256;

    dev_addr: u7,
    mps0: u16,
    iface_num: u8,
    subclass: u8,
    interface_protocol: u8,
    pipe_in: hcd_mod.PipeHandle,
    pipe_out: ?hcd_mod.PipeHandle = null,
    hid_desc: ?desc.HidDesc = null,
    report_desc_buf: [max_report_desc_len]u8 = @splat(0),
    report_desc_len: usize = 0,

    pub fn attach(host: *HostStack, dev: *const EnumeratedDevice) UsbError!HostHid {
        var iter = desc.DescIter.init(dev.configSlice());
        var found_iface: ?desc.InterfaceDesc = null;
        var found_hid: ?desc.HidDesc = null;
        var ep_in_desc: ?desc.EndpointDesc = null;
        var ep_out_desc: ?desc.EndpointDesc = null;

        while (try iter.next()) |raw| {
            switch (raw.desc_type) {
                .interface => {
                    const iface = try desc.InterfaceDesc.decode(raw.bytes);
                    if (iface.interface_class == ch9.ClassCode.hid and found_iface == null) {
                        found_iface = iface;
                    } else if (found_iface != null) {
                        break;
                    }
                },
                .hid => {
                    if (found_iface != null) {
                        found_hid = try desc.HidDesc.decode(raw.bytes);
                    }
                },
                .endpoint => {
                    if (found_iface != null) {
                        const ep = try desc.EndpointDesc.decode(raw.bytes);
                        if (ep.transferType() == .interrupt) {
                            if (ep.address.isIn() and ep_in_desc == null) {
                                ep_in_desc = ep;
                            } else if (ep.address.isOut() and ep_out_desc == null) {
                                ep_out_desc = ep;
                            }
                        }
                    }
                },
                else => {},
            }
        }

        const iface = found_iface orelse return error.NotFound;
        const ep_in = ep_in_desc orelse return error.InvalidDescriptor;
        const pipe_in = try host.openPipe(dev, ep_in);
        errdefer host.hcd.closePipe(pipe_in);
        const pipe_out = if (ep_out_desc) |eo| try host.openPipe(dev, eo) else null;

        return .{
            .dev_addr = dev.address,
            .mps0 = dev.ep0MaxPacket(),
            .iface_num = iface.interface_number,
            .subclass = iface.interface_subclass,
            .interface_protocol = iface.interface_protocol,
            .pipe_in = pipe_in,
            .pipe_out = pipe_out,
            .hid_desc = found_hid,
        };
    }

    pub fn detach(self: *HostHid, host: *HostStack) void {
        host.hcd.closePipe(self.pipe_in);
        if (self.pipe_out) |p| host.hcd.closePipe(p);
    }

    pub fn fetchReportDescriptor(self: *HostHid, host: *HostStack) UsbError![]const u8 {
        const expected_len: u16 = if (self.hid_desc) |hd|
            @min(hd.report_desc_length, @as(u16, max_report_desc_len))
        else
            max_report_desc_len;
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .interface),
            .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
            .w_value = @as(u16, @backingInt(ch9.DescriptorType.hid_report)) << 8,
            .w_index = self.iface_num,
            .w_length = expected_len,
        };
        const got = try host.hcd.controlIn(
            self.dev_addr,
            self.mps0,
            setup,
            self.report_desc_buf[0..expected_len],
        );
        self.report_desc_len = got.len;
        return self.report_desc_buf[0..self.report_desc_len];
    }

    pub fn setProtocol(self: *const HostHid, host: *HostStack, proto: dev_hid.HidProtocol) UsbError!void {
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = dev_hid.HidRequest.set_protocol,
            .w_value = @backingInt(proto),
            .w_index = self.iface_num,
            .w_length = 0,
        };
        try host.hcd.controlOut(self.dev_addr, self.mps0, setup, &.{});
    }

    pub fn getProtocol(self: *const HostHid, host: *HostStack) UsbError!dev_hid.HidProtocol {
        var buf: [1]u8 = .{0};
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
            .b_request = dev_hid.HidRequest.get_protocol,
            .w_value = 0,
            .w_index = self.iface_num,
            .w_length = 1,
        };
        const got = try host.hcd.controlIn(self.dev_addr, self.mps0, setup, &buf);
        if (got.len < 1 or got[0] > 1) return error.ProtocolError;
        return @fromBackingInt(@intCast(got[0]));
    }

    pub fn setIdle(self: *const HostHid, host: *HostStack, duration: u8, report_id: u8) UsbError!void {
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = dev_hid.HidRequest.set_idle,
            .w_value = (@as(u16, duration) << 8) | report_id,
            .w_index = self.iface_num,
            .w_length = 0,
        };
        try host.hcd.controlOut(self.dev_addr, self.mps0, setup, &.{});
    }

    pub fn setReport(self: *const HostHid, host: *HostStack, report_type: u8, report_id: u8, data: []const u8) UsbError!void {
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = dev_hid.HidRequest.set_report,
            .w_value = (@as(u16, report_type) << 8) | report_id,
            .w_index = self.iface_num,
            .w_length = @intCast(data.len),
        };
        try host.hcd.controlOut(self.dev_addr, self.mps0, setup, data);
    }

    pub fn getReport(self: *const HostHid, host: *HostStack, report_type: u8, report_id: u8, out: []u8) UsbError!usize {
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
            .b_request = dev_hid.HidRequest.get_report,
            .w_value = (@as(u16, report_type) << 8) | report_id,
            .w_index = self.iface_num,
            .w_length = @intCast(out.len),
        };
        const got = try host.hcd.controlIn(self.dev_addr, self.mps0, setup, out);
        return got.len;
    }

    pub fn pollInputReport(self: *const HostHid, host: *HostStack, out: []u8) UsbError!usize {
        return host.hcd.interruptIn(self.pipe_in, out);
    }

    pub fn sendOutputReport(self: *const HostHid, host: *HostStack, data: []const u8) UsbError!usize {
        if (self.pipe_out) |p| {
            return host.hcd.interruptOut(p, data);
        }
        try self.setReport(host, 2, 0, data);
        return data.len;
    }
};

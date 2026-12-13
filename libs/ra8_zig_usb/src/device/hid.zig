//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB Device HID 1.11 class driver supporting Boot Keyboard, Boot Mouse, and
//! Generic Report Protocol devices. Zero heap allocation.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const desc = @import("../core/descriptor.zig");
const dcd_mod = @import("../hal/dcd.zig");
const dev_stack = @import("stack.zig");

pub const UsbError = ch9.UsbError;
pub const Dcd = dcd_mod.Dcd;

pub const HidRequest = struct {
    pub const get_report: u8 = 0x01;
    pub const get_idle: u8 = 0x02;
    pub const get_protocol: u8 = 0x03;
    pub const set_report: u8 = 0x09;
    pub const set_idle: u8 = 0x0A;
    pub const set_protocol: u8 = 0x0B;
};

pub const HidProtocol = enum(u8) {
    boot = 0,
    report = 1,
};

pub const HidSubclass = struct {
    pub const none: u8 = 0;
    pub const boot: u8 = 1;
};

pub const HidInterfaceProto = struct {
    pub const none: u8 = 0;
    pub const keyboard: u8 = 1;
    pub const mouse: u8 = 2;
};

/// Standard USB HID 1.11 Boot Keyboard Report Descriptor (63 bytes).
pub const boot_keyboard_report_desc = [_]u8{
    0x05, 0x01, // Usage Page (Generic Desktop)
    0x09, 0x06, // Usage (Keyboard)
    0xA1, 0x01, // Collection (Application)
    0x05, 0x07, //   Usage Page (Key Codes)
    0x19, 0xE0, //   Usage Minimum (224)
    0x29, 0xE7, //   Usage Maximum (231)
    0x15, 0x00, //   Logical Minimum (0)
    0x25, 0x01, //   Logical Maximum (1)
    0x75, 0x01, //   Report Size (1)
    0x95, 0x08, //   Report Count (8)
    0x81, 0x02, //   Input (Data, Variable, Absolute) - Modifier byte
    0x95, 0x01, //   Report Count (1)
    0x75, 0x08, //   Report Size (8)
    0x81, 0x01, //   Input (Constant) - Reserved byte
    0x95, 0x05, //   Report Count (5)
    0x75, 0x01, //   Report Size (1)
    0x05, 0x08, //   Usage Page (LEDs)
    0x19, 0x01, //   Usage Minimum (1)
    0x29, 0x05, //   Usage Maximum (5)
    0x91, 0x02, //   Output (Data, Variable, Absolute) - LED report
    0x95, 0x01, //   Report Count (1)
    0x75, 0x03, //   Report Size (3)
    0x91, 0x01, //   Output (Constant) - LED padding
    0x95, 0x06, //   Report Count (6)
    0x75, 0x08, //   Report Size (8)
    0x15, 0x00, //   Logical Minimum (0)
    0x25, 0x65, //   Logical Maximum (101)
    0x05, 0x07, //   Usage Page (Key Codes)
    0x19, 0x00, //   Usage Minimum (0)
    0x29, 0x65, //   Usage Maximum (101)
    0x81, 0x00, //   Input (Data, Array) - Key arrays (6 bytes)
    0xC0, //       End Collection
};

/// Standard USB HID 1.11 Boot Mouse Report Descriptor (52 bytes).
pub const boot_mouse_report_desc = [_]u8{
    0x05, 0x01, // Usage Page (Generic Desktop)
    0x09, 0x02, // Usage (Mouse)
    0xA1, 0x01, // Collection (Application)
    0x09, 0x01, //   Usage (Pointer)
    0xA1, 0x00, //   Collection (Physical)
    0x05, 0x09, //     Usage Page (Buttons)
    0x19, 0x01, //     Usage Minimum (1)
    0x29, 0x03, //     Usage Maximum (3)
    0x15, 0x00, //     Logical Minimum (0)
    0x25, 0x01, //     Logical Maximum (1)
    0x95, 0x03, //     Report Count (3)
    0x75, 0x01, //     Report Size (1)
    0x81, 0x02, //     Input (Data, Variable, Absolute)
    0x95, 0x01, //     Report Count (1)
    0x75, 0x05, //     Report Size (5)
    0x81, 0x01, //     Input (Constant)
    0x05, 0x01, //     Usage Page (Generic Desktop)
    0x09, 0x30, //     Usage (X)
    0x09, 0x31, //     Usage (Y)
    0x09, 0x38, //     Usage (Wheel)
    0x15, 0x81, //     Logical Minimum (-127)
    0x25, 0x7F, //     Logical Maximum (127)
    0x75, 0x08, //     Report Size (8)
    0x95, 0x03, //     Report Count (3)
    0x81, 0x06, //     Input (Data, Variable, Relative)
    0xC0, //         End Collection
    0xC0, //       End Collection
};

pub const HidConfig = struct {
    iface_num: u8 = 0,
    subclass: u8 = HidSubclass.boot,
    interface_protocol: u8 = HidInterfaceProto.keyboard,
    ep_in: ch9.EndpointAddr = ch9.EndpointAddr.init(1, .in),
    ep_out: ?ch9.EndpointAddr = null,
    ep_mps: u16 = 64,
    interval_ms: u8 = 10,
    report_desc: []const u8 = &boot_keyboard_report_desc,
};

/// Zero-allocation USB HID Device class driver.
pub const HidDevice = struct {
    pub const max_report_len: usize = 64;

    cfg: HidConfig,
    configured: bool = false,
    protocol: HidProtocol = .report,
    idle_rate: u8 = 0,

    last_in_report: [max_report_len]u8 = @splat(0),
    last_in_len: usize = 0,
    in_busy: bool = false,

    last_out_report: [max_report_len]u8 = @splat(0),
    last_out_len: usize = 0,
    out_pending: bool = false,
    out_pkt: [max_report_len]u8 = @splat(0),

    pub fn init(cfg: HidConfig) HidDevice {
        return .{ .cfg = cfg };
    }

    pub fn classDriver(self: *HidDevice) dev_stack.ClassDriver {
        return .{ .ptr = self, .vtable = &vtable };
    }

    pub fn writeDescriptors(self: *const HidDevice, w: *desc.DescWriter) UsbError!void {
        const num_eps: u8 = if (self.cfg.ep_out != null) 2 else 1;
        try w.writeInterface(.{
            .interface_number = self.cfg.iface_num,
            .num_endpoints = num_eps,
            .interface_class = ch9.ClassCode.hid,
            .interface_subclass = self.cfg.subclass,
            .interface_protocol = self.cfg.interface_protocol,
        });
        try w.writeHid(.{
            .report_desc_length = @intCast(self.cfg.report_desc.len),
        });
        try w.writeEndpoint(.{
            .address = self.cfg.ep_in,
            .attributes = @backingInt(ch9.TransferType.interrupt),
            .max_packet_size = self.cfg.ep_mps,
            .interval = self.cfg.interval_ms,
        });
        if (self.cfg.ep_out) |ep_out| {
            try w.writeEndpoint(.{
                .address = ep_out,
                .attributes = @backingInt(ch9.TransferType.interrupt),
                .max_packet_size = self.cfg.ep_mps,
                .interval = self.cfg.interval_ms,
            });
        }
    }

    /// Queue an HID input report on Interrupt IN (also cached for `GET_REPORT`).
    pub fn sendInputReport(self: *HidDevice, dcd: Dcd, report: []const u8) UsbError!void {
        if (!self.configured) return error.InvalidState;
        if (report.len > max_report_len) return error.BufferTooSmall;
        if (self.in_busy) return error.Busy;
        @memcpy(self.last_in_report[0..report.len], report);
        self.last_in_len = report.len;
        self.in_busy = true;
        try dcd.queueIn(self.cfg.ep_in, self.last_in_report[0..report.len]);
    }

    /// Consume the most recent Output report received via `SET_REPORT` or Interrupt OUT.
    pub fn takeOutputReport(self: *HidDevice, out: []u8) ?usize {
        if (!self.out_pending) return null;
        const n = @min(self.last_out_len, out.len);
        @memcpy(out[0..n], self.last_out_report[0..n]);
        self.out_pending = false;
        return n;
    }

    fn armOut(self: *HidDevice, dcd: Dcd) void {
        if (self.cfg.ep_out) |ep_out| {
            const mps: usize = @min(@as(usize, self.cfg.ep_mps), max_report_len);
            dcd.queueOut(ep_out, self.out_pkt[0..mps]) catch {};
        }
    }

    const vtable = dev_stack.ClassDriver.VTable{
        .onConfigure = vtOnConfigure,
        .onDeconfigure = vtOnDeconfigure,
        .onReset = vtOnReset,
        .onSetInterface = vtOnSetInterface,
        .onControlSetup = vtOnControlSetup,
        .onControlOutData = vtOnControlOutData,
        .onXferComplete = vtOnXferComplete,
    };

    fn fromCtx(ctx: *anyopaque) *HidDevice {
        return @ptrCast(@alignCast(ctx));
    }

    fn vtOnConfigure(ctx: *anyopaque, dcd: Dcd, _: u8) UsbError!void {
        const self = fromCtx(ctx);
        self.configured = true;
        self.in_busy = false;
        self.armOut(dcd);
    }

    fn vtOnDeconfigure(ctx: *anyopaque, _: Dcd) void {
        const self = fromCtx(ctx);
        self.configured = false;
        self.in_busy = false;
    }

    fn vtOnReset(ctx: *anyopaque, _: Dcd) void {
        const self = fromCtx(ctx);
        self.configured = false;
        self.protocol = .report;
        self.idle_rate = 0;
        self.in_busy = false;
        self.out_pending = false;
    }

    fn vtOnSetInterface(_: *anyopaque, _: Dcd, _: u8, _: u8) UsbError!bool {
        return false;
    }

    fn vtOnControlSetup(
        ctx: *anyopaque,
        _: Dcd,
        setup: ch9.SetupPacket,
        resp_buf: []u8,
    ) dev_stack.ControlAction {
        const self = fromCtx(ctx);
        if (setup.recipient() != .interface or setup.w_index != self.cfg.iface_num) return .unhandled;

        // Standard GET_DESCRIPTOR for HID (0x21) or HID Report (0x22).
        if (setup.requestType() == .standard and
            setup.b_request == @backingInt(ch9.StandardRequest.get_descriptor))
        {
            switch (setup.descType()) {
                .hid => {
                    var w = desc.DescWriter.init(resp_buf);
                    w.writeHid(.{ .report_desc_length = @intCast(self.cfg.report_desc.len) }) catch return .stall;
                    return .{ .send_in = w.written() };
                },
                .hid_report => {
                    return .{ .send_in = self.cfg.report_desc };
                },
                else => return .unhandled,
            }
        }

        if (setup.requestType() != .class) return .unhandled;

        switch (setup.b_request) {
            HidRequest.get_report => {
                if (setup.direction() != .in) return .stall;
                return .{ .send_in = self.last_in_report[0..self.last_in_len] };
            },
            HidRequest.set_report => {
                if (setup.direction() != .out or setup.w_length == 0 or setup.w_length > max_report_len) {
                    return .stall;
                }
                return .{ .recv_out = setup.w_length };
            },
            HidRequest.get_idle => {
                if (setup.direction() != .in or setup.w_length < 1) return .stall;
                resp_buf[0] = self.idle_rate;
                return .{ .send_in = resp_buf[0..1] };
            },
            HidRequest.set_idle => {
                if (setup.direction() != .out or setup.w_length != 0) return .stall;
                self.idle_rate = @truncate(setup.w_value >> 8);
                return .ack;
            },
            HidRequest.get_protocol => {
                if (setup.direction() != .in or setup.w_length < 1) return .stall;
                resp_buf[0] = @backingInt(self.protocol);
                return .{ .send_in = resp_buf[0..1] };
            },
            HidRequest.set_protocol => {
                if (setup.direction() != .out or setup.w_length != 0 or setup.w_value > 1) return .stall;
                self.protocol = @fromBackingInt(@intCast(@as(u8, @intCast(setup.w_value))));
                return .ack;
            },
            else => return .stall,
        }
    }

    fn vtOnControlOutData(
        ctx: *anyopaque,
        _: Dcd,
        setup: ch9.SetupPacket,
        data: []const u8,
    ) dev_stack.ControlOutResult {
        const self = fromCtx(ctx);
        if (setup.b_request == HidRequest.set_report and data.len <= max_report_len) {
            @memcpy(self.last_out_report[0..data.len], data);
            self.last_out_len = data.len;
            self.out_pending = true;
            return .ack;
        }
        return .stall;
    }

    fn vtOnXferComplete(
        ctx: *anyopaque,
        dcd: Dcd,
        ep_addr: ch9.EndpointAddr,
        status: ch9.XferStatus,
        bytes: usize,
    ) void {
        const self = fromCtx(ctx);
        if (ep_addr.raw == self.cfg.ep_in.raw) {
            self.in_busy = false;
        } else if (self.cfg.ep_out) |ep_out| {
            if (ep_addr.raw == ep_out.raw) {
                if (status == .ok and bytes <= max_report_len) {
                    @memcpy(self.last_out_report[0..bytes], self.out_pkt[0..bytes]);
                    self.last_out_len = bytes;
                    self.out_pending = true;
                }
                if (self.configured) self.armOut(dcd);
            }
        }
    }
};

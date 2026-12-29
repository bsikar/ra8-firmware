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

const UsbError = ch9.UsbError;
const Dcd = dcd_mod.Dcd;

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

pub const HidReportType = struct {
    pub const input: u8 = 1;
    pub const output: u8 = 2;
    pub const feature: u8 = 3;
};

pub const KeyboardMod = struct {
    pub const left_ctrl: u8 = 0x01;
    pub const left_shift: u8 = 0x02;
    pub const left_alt: u8 = 0x04;
    pub const left_gui: u8 = 0x08;
    pub const right_ctrl: u8 = 0x10;
    pub const right_shift: u8 = 0x20;
    pub const right_alt: u8 = 0x40;
    pub const right_gui: u8 = 0x80;
};

pub const KeyboardLed = struct {
    pub const num_lock: u8 = 0x01;
    pub const caps_lock: u8 = 0x02;
    pub const scroll_lock: u8 = 0x04;
    pub const compose: u8 = 0x08;
    pub const kana: u8 = 0x10;
};

/// Media / Consumer Control 16-bit button bitfield report (Usage Page 0x0C).
pub const ConsumerControlReport = struct {
    play_pause: bool = false,
    stop: bool = false,
    next_track: bool = false,
    prev_track: bool = false,
    volume_up: bool = false,
    volume_down: bool = false,
    mute: bool = false,
    fast_forward: bool = false,

    pub const wire_len: usize = 2;

    pub fn toMask(self: ConsumerControlReport) u16 {
        var m: u16 = 0;
        if (self.play_pause) m |= 0x0001;
        if (self.stop) m |= 0x0002;
        if (self.next_track) m |= 0x0004;
        if (self.prev_track) m |= 0x0008;
        if (self.volume_up) m |= 0x0010;
        if (self.volume_down) m |= 0x0020;
        if (self.mute) m |= 0x0040;
        if (self.fast_forward) m |= 0x0080;
        return m;
    }

    pub fn fromMask(m: u16) ConsumerControlReport {
        return .{
            .play_pause = (m & 0x0001) != 0,
            .stop = (m & 0x0002) != 0,
            .next_track = (m & 0x0004) != 0,
            .prev_track = (m & 0x0008) != 0,
            .volume_up = (m & 0x0010) != 0,
            .volume_down = (m & 0x0020) != 0,
            .mute = (m & 0x0040) != 0,
            .fast_forward = (m & 0x0080) != 0,
        };
    }

    pub fn encode(self: ConsumerControlReport, out: *[wire_len]u8) void {
        std.mem.writeInt(u16, out, self.toMask(), .little);
    }

    pub fn decode(data: []const u8) UsbError!ConsumerControlReport {
        if (data.len < wire_len) return error.ProtocolError;
        return fromMask(std.mem.readInt(u16, data[0..2], .little));
    }
};

/// Standard USB HID 1.11 Media / Consumer Control Report Descriptor (Usage Page 0x0C).
pub const consumer_control_report_desc = [_]u8{
    0x05, 0x0C, // Usage Page (Consumer Devices)
    0x09, 0x01, // Usage (Consumer Control)
    0xA1, 0x01, // Collection (Application)
    0x15, 0x00, //   Logical Minimum (0)
    0x25, 0x01, //   Logical Maximum (1)
    0x75, 0x01, //   Report Size (1)
    0x95, 0x08, //   Report Count (8)
    0x09, 0xCD, //   Usage (Play/Pause)
    0x09, 0xB7, //   Usage (Stop)
    0x09, 0xB5, //   Usage (Scan Next Track)
    0x09, 0xB6, //   Usage (Scan Previous Track)
    0x09, 0xE9, //   Usage (Volume Increment)
    0x09, 0xEA, //   Usage (Volume Decrement)
    0x09, 0xE2, //   Usage (Mute)
    0x09, 0xB3, //   Usage (Fast Forward)
    0x81, 0x02, //   Input (Data, Variable, Absolute)
    0x95, 0x01, //   Report Count (1)
    0x75, 0x08, //   Report Size (8)
    0x81, 0x01, //   Input (Constant) - reserved byte
    0xC0, //       End Collection
};

/// Standard Vendor-Defined HID Report Descriptor (Usage Page 0xFF00):
/// 64-byte Input, 64-byte Output, and 64-byte Feature reports.
pub const vendor_hid_report_desc = [_]u8{
    0x06, 0x00, 0xFF, // Usage Page (Vendor Defined 0xFF00)
    0x09, 0x01, //       Usage (Vendor Usage 1)
    0xA1, 0x01, //       Collection (Application)
    0x15, 0x00, //         Logical Minimum (0)
    0x26, 0xFF, 0x00, //   Logical Maximum (255)
    0x75, 0x08, //         Report Size (8)
    0x95, 0x40, //         Report Count (64)
    0x09, 0x02, //         Usage (Vendor Input)
    0x81, 0x02, //         Input (Data, Variable, Absolute)
    0x09, 0x03, //         Usage (Vendor Output)
    0x91, 0x02, //         Output (Data, Variable, Absolute)
    0x09, 0x04, //         Usage (Vendor Feature)
    0xB1, 0x02, //         Feature (Data, Variable, Absolute)
    0xC0, //             End Collection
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

    last_feature_report: [max_report_len]u8 = @splat(0),
    last_feature_len: usize = 0,
    feature_pending: bool = false,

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

    /// Convenience helper: queue an 8-byte Boot Keyboard input report.
    pub fn sendKeyboardReport(self: *HidDevice, dcd: Dcd, modifiers: u8, keys: [6]u8) UsbError!void {
        var pkt = [_]u8{ modifiers, 0, keys[0], keys[1], keys[2], keys[3], keys[4], keys[5] };
        try self.sendInputReport(dcd, &pkt);
    }

    /// Convenience helper: queue a 2-byte Media / Consumer Control input report.
    pub fn sendConsumerReport(self: *HidDevice, dcd: Dcd, report: ConsumerControlReport) UsbError!void {
        var pkt: [ConsumerControlReport.wire_len]u8 = undefined;
        report.encode(&pkt);
        try self.sendInputReport(dcd, &pkt);
    }

    /// Update the cached Feature report served on `GET_REPORT(Feature)`.
    pub fn setFeatureReport(self: *HidDevice, report: []const u8) UsbError!void {
        if (report.len > max_report_len) return error.BufferTooSmall;
        @memcpy(self.last_feature_report[0..report.len], report);
        self.last_feature_len = report.len;
    }

    /// Consume the most recent Output report received via `SET_REPORT(Output)` or Interrupt OUT.
    pub fn takeOutputReport(self: *HidDevice, out: []u8) ?usize {
        if (!self.out_pending) return null;
        const n = @min(self.last_out_len, out.len);
        @memcpy(out[0..n], self.last_out_report[0..n]);
        self.out_pending = false;
        return n;
    }

    /// Consume the most recent Feature report received via `SET_REPORT(Feature)`.
    pub fn takeFeatureReport(self: *HidDevice, out: []u8) ?usize {
        if (!self.feature_pending) return null;
        const n = @min(self.last_feature_len, out.len);
        @memcpy(out[0..n], self.last_feature_report[0..n]);
        self.feature_pending = false;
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
        self.feature_pending = false;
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
                const rep_type: u8 = @truncate(setup.w_value >> 8);
                return switch (rep_type) {
                    HidReportType.input => .{ .send_in = self.last_in_report[0..self.last_in_len] },
                    HidReportType.output => .{ .send_in = self.last_out_report[0..self.last_out_len] },
                    HidReportType.feature => .{ .send_in = self.last_feature_report[0..self.last_feature_len] },
                    else => .stall,
                };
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
            const rep_type: u8 = @truncate(setup.w_value >> 8);
            switch (rep_type) {
                HidReportType.output => {
                    @memcpy(self.last_out_report[0..data.len], data);
                    self.last_out_len = data.len;
                    self.out_pending = true;
                    return .ack;
                },
                HidReportType.feature => {
                    @memcpy(self.last_feature_report[0..data.len], data);
                    self.last_feature_len = data.len;
                    self.feature_pending = true;
                    return .ack;
                },
                else => return .stall,
            }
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

test {
    _ = device_hid_tests;
}

const device_hid_tests = struct {
    const usb = @import("../root.zig");
    const dev_hid = usb.device.hid;
    const host_stack = usb.host.stack;
    const host_hid = usb.host.hid;
    const wire = usb.sim.wire_bus;

    test "Host HID <-> Device HID Boot Keyboard: Report Descriptor parse, Protocol, LEDs, Keystrokes" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();

        var hid_dev = dev_hid.HidDevice.init(.{
            .subclass = dev_hid.HidSubclass.boot,
            .interface_protocol = dev_hid.HidInterfaceProto.keyboard,
            .report_desc = &dev_hid.boot_keyboard_report_desc,
        });

        var cfg_buf: [64]u8 = undefined;
        var w = desc.DescWriter.init(&cfg_buf);
        try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try hid_dev.writeDescriptors(&w);
        _ = try w.endConfig();

        var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
            .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2003 },
            .config_desc = w.written(),
        });
        node.bindStack(&dstack);
        try dstack.registerClass(hid_dev.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const enum_dev = try hstack.enumerateRoot();

        var hhid = try host_hid.HostHid.attach(&hstack, enum_dev);
        defer hhid.detach(&hstack);

        // Fetch and parse HID Report Descriptor.
        const rdesc = try hhid.fetchReportDescriptor(&hstack);
        try std.testing.expectEqualSlices(u8, &dev_hid.boot_keyboard_report_desc, rdesc);
        const summary = try host_hid.parseReportDescriptor(rdesc);
        try std.testing.expectEqual(@as(u16, 0x01), summary.usage_page); // Generic Desktop
        try std.testing.expectEqual(@as(u16, 0x06), summary.top_usage); // Keyboard
        try std.testing.expectEqual(@as(u32, 64), summary.input_bits); // 8-byte boot kbd report
        try std.testing.expectEqual(@as(u32, 8), summary.output_bits); // 1-byte LED report

        // SET_PROTOCOL / GET_PROTOCOL / SET_IDLE.
        try hhid.setProtocol(&hstack, .boot);
        try std.testing.expectEqual(dev_hid.HidProtocol.boot, try hhid.getProtocol(&hstack));
        try hhid.setIdle(&hstack, 25, 0);
        try std.testing.expectEqual(@as(u8, 25), hid_dev.idle_rate);

        // Host sends CapsLock + NumLock LED report via SET_REPORT.
        try hhid.setReport(&hstack, 2, 0, &[_]u8{0x03});
        var led_buf: [8]u8 = undefined;
        const led_n = hid_dev.takeOutputReport(&led_buf).?;
        try std.testing.expectEqual(@as(usize, 1), led_n);
        try std.testing.expectEqual(@as(u8, 0x03), led_buf[0]);

        // Device sends Boot Keyboard report (Left Shift + 'A' keycode 0x04).
        const kbd_pkt = [_]u8{ 0x02, 0x00, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00 };
        try hid_dev.sendInputReport(node.dcd(), &kbd_pkt);
        var rx_buf: [16]u8 = undefined;
        const rx_n = try hhid.pollInputReport(&hstack, &rx_buf);
        const kbd = try host_hid.BootKeyboardReport.decode(rx_buf[0..rx_n]);
        try std.testing.expectEqual(@as(u8, 0x02), kbd.modifiers);
        try std.testing.expectEqual(@as(u8, 0x04), kbd.keys[0]);

        // GET_REPORT returns the cached input report.
        var get_buf: [8]u8 = undefined;
        const gn = try hhid.getReport(&hstack, 1, 0, &get_buf);
        try std.testing.expectEqualSlices(u8, &kbd_pkt, get_buf[0..gn]);
    }

    test "Host HID <-> Device HID Boot Mouse with Interrupt OUT" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();

        var hid_dev = dev_hid.HidDevice.init(.{
            .subclass = dev_hid.HidSubclass.boot,
            .interface_protocol = dev_hid.HidInterfaceProto.mouse,
            .ep_out = ch9.EndpointAddr.init(1, .out),
            .report_desc = &dev_hid.boot_mouse_report_desc,
        });

        var cfg_buf: [64]u8 = undefined;
        var w = desc.DescWriter.init(&cfg_buf);
        try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try hid_dev.writeDescriptors(&w);
        _ = try w.endConfig();

        var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
            .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2004 },
            .config_desc = w.written(),
        });
        node.bindStack(&dstack);
        try dstack.registerClass(hid_dev.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const enum_dev = try hstack.enumerateRoot();
        var hhid = try host_hid.HostHid.attach(&hstack, enum_dev);
        defer hhid.detach(&hstack);

        const rdesc = try hhid.fetchReportDescriptor(&hstack);
        const summary = try host_hid.parseReportDescriptor(rdesc);
        try std.testing.expectEqual(@as(u16, 0x02), summary.top_usage); // Mouse
        try std.testing.expectEqual(@as(u32, 32), summary.input_bits); // 4-byte mouse report

        const mouse_pkt = [_]u8{ 0x01, @bitCast(@as(i8, -12)), @bitCast(@as(i8, 25)), @bitCast(@as(i8, -1)) };
        try hid_dev.sendInputReport(node.dcd(), &mouse_pkt);
        var rx: [8]u8 = undefined;
        const n = try hhid.pollInputReport(&hstack, &rx);
        const m = try host_hid.BootMouseReport.decode(rx[0..n]);
        try std.testing.expectEqual(@as(u8, 0x01), m.buttons);
        try std.testing.expectEqual(@as(i8, -12), m.dx);
        try std.testing.expectEqual(@as(i8, 25), m.dy);
        try std.testing.expectEqual(@as(i8, -1), m.wheel);

        // Send output report over Interrupt OUT endpoint.
        const out_payload = [_]u8{ 0xAA, 0x55 };
        _ = try hhid.sendOutputReport(&hstack, &out_payload);
        var dev_out: [8]u8 = undefined;
        const dev_out_n = hid_dev.takeOutputReport(&dev_out).?;
        try std.testing.expectEqualSlices(u8, &out_payload, dev_out[0..dev_out_n]);
    }
};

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

const UsbError = ch9.UsbError;
const HostStack = host_stack.HostStack;
const EnumeratedDevice = host_stack.EnumeratedDevice;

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

    pub fn encode(self: BootKeyboardReport, out: *[8]u8) void {
        out[0] = self.modifiers;
        out[1] = self.reserved;
        @memcpy(out[2..8], &self.keys);
    }
};

pub const ConsumerControlReport = dev_hid.ConsumerControlReport;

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

    pub fn isKeyboard(self: ReportDescSummary) bool {
        return self.usage_page == 0x0001 and self.top_usage == 0x0006;
    }

    pub fn isMouse(self: ReportDescSummary) bool {
        return self.usage_page == 0x0001 and self.top_usage == 0x0002;
    }

    pub fn isConsumerControl(self: ReportDescSummary) bool {
        return self.usage_page == 0x000C and self.top_usage == 0x0001;
    }

    pub fn isVendorDefined(self: ReportDescSummary) bool {
        return self.usage_page >= 0xFF00;
    }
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
                switch (tag) {
                    0x8 => {
                        const total_bits = std.math.mul(u32, report_size, report_count) catch return error.InvalidDescriptor;
                        summary.input_bits = std.math.add(u32, summary.input_bits, total_bits) catch return error.InvalidDescriptor;
                    },
                    0x9 => {
                        const total_bits = std.math.mul(u32, report_size, report_count) catch return error.InvalidDescriptor;
                        summary.output_bits = std.math.add(u32, summary.output_bits, total_bits) catch return error.InvalidDescriptor;
                    },
                    0xB => {
                        const total_bits = std.math.mul(u32, report_size, report_count) catch return error.InvalidDescriptor;
                        summary.feature_bits = std.math.add(u32, summary.feature_bits, total_bits) catch return error.InvalidDescriptor;
                    },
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
        return attachInterface(host, dev, null);
    }

    /// Attach to a specific HID interface number (or the first HID interface if `target_iface == null`).
    pub fn attachInterface(
        host: *HostStack,
        dev: *const EnumeratedDevice,
        target_iface: ?u8,
    ) UsbError!HostHid {
        var iter = desc.DescIter.init(dev.configSlice());
        var found_iface: ?desc.InterfaceDesc = null;
        var found_hid: ?desc.HidDesc = null;
        var ep_in_desc: ?desc.EndpointDesc = null;
        var ep_out_desc: ?desc.EndpointDesc = null;

        while (try iter.next()) |raw| {
            switch (raw.desc_type) {
                .interface => {
                    const iface = try desc.InterfaceDesc.decode(raw.bytes);
                    const matches_num = if (target_iface) |ti| iface.interface_number == ti else true;
                    if (iface.interface_class == ch9.ClassCode.hid and matches_num and found_iface == null) {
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
        if (data.len > std.math.maxInt(u16)) return error.InvalidArg;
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
        if (out.len > std.math.maxInt(u16)) return error.InvalidArg;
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
        try self.setReport(host, dev_hid.HidReportType.output, 0, data);
        return data.len;
    }

    pub fn getIdle(self: *const HostHid, host: *HostStack, report_id: u8) UsbError!u8 {
        var buf: [1]u8 = .{0};
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
            .b_request = dev_hid.HidRequest.get_idle,
            .w_value = report_id,
            .w_index = self.iface_num,
            .w_length = 1,
        };
        const got = try host.hcd.controlIn(self.dev_addr, self.mps0, setup, &buf);
        if (got.len < 1) return error.ProtocolError;
        return got[0];
    }

    pub fn setFeatureReport(self: *const HostHid, host: *HostStack, report_id: u8, data: []const u8) UsbError!void {
        try self.setReport(host, dev_hid.HidReportType.feature, report_id, data);
    }

    pub fn getFeatureReport(self: *const HostHid, host: *HostStack, report_id: u8, out: []u8) UsbError!usize {
        return self.getReport(host, dev_hid.HidReportType.feature, report_id, out);
    }

    pub fn pollKeyboardReport(self: *const HostHid, host: *HostStack) UsbError!BootKeyboardReport {
        var raw: [8]u8 = @splat(0);
        const n = try self.pollInputReport(host, &raw);
        return BootKeyboardReport.decode(raw[0..n]);
    }

    pub fn pollConsumerReport(self: *const HostHid, host: *HostStack) UsbError!ConsumerControlReport {
        var raw: [ConsumerControlReport.wire_len]u8 = @splat(0);
        const n = try self.pollInputReport(host, &raw);
        return ConsumerControlReport.decode(raw[0..n]);
    }

    pub fn sendVendorReport(self: *const HostHid, host: *HostStack, data: []const u8) UsbError!usize {
        return self.sendOutputReport(host, data);
    }

    pub fn pollVendorReport(self: *const HostHid, host: *HostStack, out: []u8) UsbError!usize {
        return self.pollInputReport(host, out);
    }
};

test {
    _ = hid_classes_tests;
}

const hid_classes_tests = struct {
    const usb = @import("../root.zig");
    const dev_stack = usb.device.stack;
    const composite = usb.device.composite;
    const host_hid = usb.host.hid;
    const wire = usb.sim.wire_bus;

    test "HID Media/Consumer-Control device & host report descriptor and media keys" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();

        var media_dev = dev_hid.HidDevice.init(.{
            .subclass = dev_hid.HidSubclass.none,
            .interface_protocol = dev_hid.HidInterfaceProto.none,
            .report_desc = &dev_hid.consumer_control_report_desc,
        });
        var cfg_buf: [64]u8 = undefined;
        var w = desc.DescWriter.init(&cfg_buf);
        try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try media_dev.writeDescriptors(&w);
        _ = try w.endConfig();

        var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
            .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2030 },
            .config_desc = w.written(),
        });
        node.bindStack(&dstack);
        try dstack.registerClass(media_dev.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const dev = try hstack.enumerateRoot();
        var hhid = try host_hid.HostHid.attach(&hstack, dev);
        defer hhid.detach(&hstack);

        const rdesc = try hhid.fetchReportDescriptor(&hstack);
        const summary = try host_hid.parseReportDescriptor(rdesc);
        try std.testing.expect(summary.isConsumerControl());
        try std.testing.expectEqual(@as(u16, 0x000C), summary.usage_page);
        try std.testing.expectEqual(@as(u16, 0x0001), summary.top_usage);
        try std.testing.expectEqual(@as(u32, 16), summary.input_bits);

        // Device sends Play/Pause + Volume Up -> Host decodes ConsumerControlReport.
        try media_dev.sendConsumerReport(node.dcd(), .{ .play_pause = true, .volume_up = true });
        const rep = try hhid.pollConsumerReport(&hstack);
        try std.testing.expect(rep.play_pause and rep.volume_up);
        try std.testing.expect(!rep.mute and !rep.next_track);

        // Device sends Mute + Next Track.
        try media_dev.sendConsumerReport(node.dcd(), .{ .mute = true, .next_track = true });
        const rep2 = try hhid.pollConsumerReport(&hstack);
        try std.testing.expect(rep2.mute and rep2.next_track and !rep2.play_pause);
    }

    test "Vendor-Defined HID (0xFF00): 64-byte Interrupt IN/OUT and Feature Report roundtrip" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();

        var vnd_dev = dev_hid.HidDevice.init(.{
            .subclass = dev_hid.HidSubclass.none,
            .interface_protocol = dev_hid.HidInterfaceProto.none,
            .ep_in = ch9.EndpointAddr.init(1, .in),
            .ep_out = ch9.EndpointAddr.init(1, .out),
            .ep_mps = 64,
            .report_desc = &dev_hid.vendor_hid_report_desc,
        });
        var cfg_buf: [64]u8 = undefined;
        var w = desc.DescWriter.init(&cfg_buf);
        try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try vnd_dev.writeDescriptors(&w);
        _ = try w.endConfig();

        var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
            .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2031 },
            .config_desc = w.written(),
        });
        node.bindStack(&dstack);
        try dstack.registerClass(vnd_dev.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const dev = try hstack.enumerateRoot();
        var hhid = try host_hid.HostHid.attach(&hstack, dev);
        defer hhid.detach(&hstack);

        const rdesc = try hhid.fetchReportDescriptor(&hstack);
        const summary = try host_hid.parseReportDescriptor(rdesc);
        try std.testing.expect(summary.isVendorDefined());
        try std.testing.expectEqual(@as(u16, 0xFF00), summary.usage_page);
        try std.testing.expectEqual(@as(u32, 64 * 8), summary.input_bits);
        try std.testing.expectEqual(@as(u32, 64 * 8), summary.output_bits);
        try std.testing.expectEqual(@as(u32, 64 * 8), summary.feature_bits);

        // 64-byte bidirectional vendor interrupt reports.
        var tx_out: [64]u8 = undefined;
        var tx_in: [64]u8 = undefined;
        for (0..64) |i| {
            tx_out[i] = @truncate(i +% 0x10);
            tx_in[i] = @truncate(0xFF - i);
        }
        try std.testing.expectEqual(@as(usize, 64), try hhid.sendVendorReport(&hstack, &tx_out));
        var dev_rx: [64]u8 = undefined;
        try std.testing.expectEqual(@as(usize, 64), vnd_dev.takeOutputReport(&dev_rx).?);
        try std.testing.expectEqualSlices(u8, &tx_out, &dev_rx);

        try vnd_dev.sendInputReport(node.dcd(), &tx_in);
        var host_rx: [64]u8 = undefined;
        try std.testing.expectEqual(@as(usize, 64), try hhid.pollVendorReport(&hstack, &host_rx));
        try std.testing.expectEqualSlices(u8, &tx_in, &host_rx);

        // Feature report SET_REPORT(Feature) -> device consumes -> device updates -> GET_REPORT(Feature).
        const feat_set = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF, 0x01, 0x02, 0x03, 0x04 };
        try hhid.setFeatureReport(&hstack, 0, &feat_set);
        var dev_feat: [16]u8 = undefined;
        const dfn = vnd_dev.takeFeatureReport(&dev_feat).?;
        try std.testing.expectEqualSlices(u8, &feat_set, dev_feat[0..dfn]);

        const feat_reply = [_]u8{ 0xCA, 0xFE, 0xBA, 0xBE, 0x42 };
        try vnd_dev.setFeatureReport(&feat_reply);
        var host_feat: [16]u8 = undefined;
        const hfn = try hhid.getFeatureReport(&hstack, 0, &host_feat);
        try std.testing.expectEqualSlices(u8, &feat_reply, host_feat[0..hfn]);
    }

    test "Composite 3-interface HID (Keyboard + Consumer Control + Vendor HID) on Device & Host" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();

        var b = composite.CompositeBuilder.init(.{ .vendor_id = 0x045B, .product_id = 0x2032 });
        const kbd_cfg = try b.addHid(.{
            .subclass = dev_hid.HidSubclass.boot,
            .interface_protocol = dev_hid.HidInterfaceProto.keyboard,
            .report_desc = &dev_hid.boot_keyboard_report_desc,
        });
        const media_cfg = try b.addHid(.{
            .report_desc = &dev_hid.consumer_control_report_desc,
        });
        const vnd_cfg = try b.addHid(.{
            .with_out_ep = true,
            .report_desc = &dev_hid.vendor_hid_report_desc,
        });

        var kbd_dev = dev_hid.HidDevice.init(kbd_cfg);
        var media_dev = dev_hid.HidDevice.init(media_cfg);
        var vnd_dev = dev_hid.HidDevice.init(vnd_cfg);

        var cfg_buf: [256]u8 = undefined;
        var w = desc.DescWriter.init(&cfg_buf);
        try b.beginConfig(&w);
        try kbd_dev.writeDescriptors(&w);
        try media_dev.writeDescriptors(&w);
        try vnd_dev.writeDescriptors(&w);
        _ = try w.endConfig();
        _ = try composite.CompositeBuilder.validateConfig(w.written());

        var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
            .device_desc = b.buildDeviceDesc(),
            .config_desc = w.written(),
        });
        node.bindStack(&dstack);
        try dstack.registerClass(kbd_dev.classDriver());
        try dstack.registerClass(media_dev.classDriver());
        try dstack.registerClass(vnd_dev.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const dev = try hstack.enumerateRoot();

        // Host attaches simultaneously to all 3 HID interfaces by interface number!
        var h_kbd = try host_hid.HostHid.attachInterface(&hstack, dev, kbd_cfg.iface_num);
        defer h_kbd.detach(&hstack);
        var h_media = try host_hid.HostHid.attachInterface(&hstack, dev, media_cfg.iface_num);
        defer h_media.detach(&hstack);
        var h_vnd = try host_hid.HostHid.attachInterface(&hstack, dev, vnd_cfg.iface_num);
        defer h_vnd.detach(&hstack);

        try std.testing.expect((try host_hid.parseReportDescriptor(try h_kbd.fetchReportDescriptor(&hstack))).isKeyboard());
        try std.testing.expect((try host_hid.parseReportDescriptor(try h_media.fetchReportDescriptor(&hstack))).isConsumerControl());
        try std.testing.expect((try host_hid.parseReportDescriptor(try h_vnd.fetchReportDescriptor(&hstack))).isVendorDefined());

        // Keyboard IDLE GET/SET + keystroke + LED.
        try h_kbd.setIdle(&hstack, 12, 0);
        try std.testing.expectEqual(@as(u8, 12), try h_kbd.getIdle(&hstack, 0));
        try kbd_dev.sendKeyboardReport(node.dcd(), dev_hid.KeyboardMod.left_ctrl, .{ 0x06, 0, 0, 0, 0, 0 }); // Ctrl+C
        const krep = try h_kbd.pollKeyboardReport(&hstack);
        try std.testing.expectEqual(dev_hid.KeyboardMod.left_ctrl, krep.modifiers);
        try std.testing.expectEqual(@as(u8, 0x06), krep.keys[0]);

        // Consumer control simultaneously.
        try media_dev.sendConsumerReport(node.dcd(), .{ .volume_down = true });
        const mrep = try h_media.pollConsumerReport(&hstack);
        try std.testing.expect(mrep.volume_down);

        // Vendor HID simultaneously.
        const cmd = [_]u8{ 0x5A, 0xA5, 0x01, 0x02 };
        _ = try h_vnd.sendVendorReport(&hstack, &cmd);
        var vrx: [16]u8 = undefined;
        try std.testing.expectEqualSlices(u8, &cmd, vrx[0..vnd_dev.takeOutputReport(&vrx).?]);
    }
};

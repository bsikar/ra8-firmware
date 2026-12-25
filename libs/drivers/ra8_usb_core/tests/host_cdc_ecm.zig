//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wire-loopback integration tests for USB Host CDC-ECM Ethernet driver
//! against a mock CDC-ECM Device over `WireBus`.

const std = @import("std");
const usb = @import("ra8_usb_core");
const ch9 = usb.ch9;
const desc = usb.descriptor;
const dcd_mod = usb.dcd;
const dev_stack = usb.device.stack;
const host_stack = usb.host.stack;
const host_ecm = usb.host.cdc_ecm;
const wire = usb.sim.wire_bus;

/// Minimal CDC-ECM Device class driver used to exercise `HostCdcEcm` end-to-end.
const MockCdcEcmDevice = struct {
    ep_intr: ch9.EndpointAddr = ch9.EndpointAddr.init(1, .in),
    ep_in: ch9.EndpointAddr = ch9.EndpointAddr.init(2, .in),
    ep_out: ch9.EndpointAddr = ch9.EndpointAddr.init(2, .out),
    bulk_mps: u16 = 64,
    data_alt: u8 = 0,
    packet_filter: u16 = 0,
    tx_ok_stat: u32 = 42,

    rx_frame: [1536]u8 = @splat(0),
    rx_len: usize = 0,
    rx_complete: bool = false,
    rx_pkt: [64]u8 = @splat(0),

    tx_frame: [1536]u8 = @splat(0),
    tx_len: usize = 0,
    tx_off: usize = 0,
    tx_need_zlp: bool = false,
    notif_buf: [16]u8 = @splat(0),

    fn classDriver(self: *MockCdcEcmDevice) dev_stack.ClassDriver {
        return .{ .ptr = self, .vtable = &vtable };
    }

    fn writeDescriptors(self: *const MockCdcEcmDevice, w: *desc.DescWriter, i_mac: u8) !void {
        try w.writeInterface(.{
            .interface_number = 0,
            .alternate_setting = 0,
            .num_endpoints = 1,
            .interface_class = ch9.ClassCode.cdc,
            .interface_subclass = 0x06, // ECM
            .interface_protocol = 0x00,
        });
        try w.writeCdcHeader(0x0110);
        try w.writeCdcUnion(0, 1);
        try w.writeCdcEcm(.{ .i_mac_address = i_mac, .max_segment_size = 1514 });
        try w.writeEndpoint(.{
            .address = self.ep_intr,
            .attributes = @backingInt(ch9.TransferType.interrupt),
            .max_packet_size = 16,
            .interval = 10,
        });
        // Data Interface Alt 0 (inactive, 0 endpoints)
        try w.writeInterface(.{
            .interface_number = 1,
            .alternate_setting = 0,
            .num_endpoints = 0,
            .interface_class = ch9.ClassCode.cdc_data,
            .interface_subclass = 0x00,
            .interface_protocol = 0x00,
        });
        // Data Interface Alt 1 (active, Bulk IN + OUT)
        try w.writeInterface(.{
            .interface_number = 1,
            .alternate_setting = 1,
            .num_endpoints = 2,
            .interface_class = ch9.ClassCode.cdc_data,
            .interface_subclass = 0x00,
            .interface_protocol = 0x00,
        });
        try w.writeEndpoint(.{
            .address = self.ep_in,
            .attributes = @backingInt(ch9.TransferType.bulk),
            .max_packet_size = self.bulk_mps,
            .interval = 0,
        });
        try w.writeEndpoint(.{
            .address = self.ep_out,
            .attributes = @backingInt(ch9.TransferType.bulk),
            .max_packet_size = self.bulk_mps,
            .interval = 0,
        });
    }

    fn sendLinkNotification(self: *MockCdcEcmDevice, dcd: dcd_mod.Dcd, up: bool) !void {
        self.notif_buf[0] = ch9.makeRequestType(.in, .class, .interface);
        self.notif_buf[1] = 0x00; // NETWORK_CONNECTION
        std.mem.writeInt(u16, self.notif_buf[2..4], if (up) 1 else 0, .little);
        std.mem.writeInt(u16, self.notif_buf[4..6], 0, .little);
        std.mem.writeInt(u16, self.notif_buf[6..8], 0, .little);
        try dcd.queueIn(self.ep_intr, self.notif_buf[0..8]);
    }

    fn sendSpeedNotification(self: *MockCdcEcmDevice, dcd: dcd_mod.Dcd, dl: u32, ul: u32) !void {
        self.notif_buf[0] = ch9.makeRequestType(.in, .class, .interface);
        self.notif_buf[1] = 0x2A; // CONNECTION_SPEED_CHANGE
        std.mem.writeInt(u16, self.notif_buf[2..4], 0, .little);
        std.mem.writeInt(u16, self.notif_buf[4..6], 0, .little);
        std.mem.writeInt(u16, self.notif_buf[6..8], 8, .little);
        std.mem.writeInt(u32, self.notif_buf[8..12], dl, .little);
        std.mem.writeInt(u32, self.notif_buf[12..16], ul, .little);
        try dcd.queueIn(self.ep_intr, self.notif_buf[0..16]);
    }

    fn queueTxFrame(self: *MockCdcEcmDevice, dcd: dcd_mod.Dcd, frame: []const u8) !void {
        @memcpy(self.tx_frame[0..frame.len], frame);
        self.tx_len = frame.len;
        self.tx_off = 0;
        self.tx_need_zlp = (frame.len > 0 and (frame.len % self.bulk_mps) == 0);
        try self.pumpTx(dcd);
    }

    fn pumpTx(self: *MockCdcEcmDevice, dcd: dcd_mod.Dcd) !void {
        if (self.tx_off >= self.tx_len) {
            if (self.tx_need_zlp) {
                self.tx_need_zlp = false;
                try dcd.queueIn(self.ep_in, self.tx_frame[0..0]);
            }
            return;
        }
        const chunk = @min(self.tx_len - self.tx_off, @as(usize, self.bulk_mps));
        const slice = self.tx_frame[self.tx_off .. self.tx_off + chunk];
        self.tx_off += chunk;
        try dcd.queueIn(self.ep_in, slice);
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

    fn fromCtx(ctx: *anyopaque) *MockCdcEcmDevice {
        return @ptrCast(@alignCast(ctx));
    }

    fn vtOnConfigure(_: *anyopaque, _: dcd_mod.Dcd, _: u8) ch9.UsbError!void {}
    fn vtOnDeconfigure(ctx: *anyopaque, _: dcd_mod.Dcd) void {
        fromCtx(ctx).data_alt = 0;
    }
    fn vtOnReset(ctx: *anyopaque, _: dcd_mod.Dcd) void {
        fromCtx(ctx).data_alt = 0;
    }

    fn vtOnSetInterface(ctx: *anyopaque, dcd: dcd_mod.Dcd, iface: u8, alt: u8) ch9.UsbError!bool {
        const self = fromCtx(ctx);
        if (iface == 1) {
            self.data_alt = alt;
            if (alt == 1) {
                self.rx_len = 0;
                self.rx_complete = false;
                try dcd.queueOut(self.ep_out, &self.rx_pkt);
            }
            return true;
        }
        return false;
    }

    fn vtOnControlSetup(
        ctx: *anyopaque,
        _: dcd_mod.Dcd,
        setup: ch9.SetupPacket,
        resp_buf: []u8,
    ) dev_stack.ControlAction {
        const self = fromCtx(ctx);
        if (setup.requestType() != .class or setup.recipient() != .interface or setup.w_index != 0) {
            return .unhandled;
        }
        switch (setup.b_request) {
            host_ecm.EcmRequest.set_ethernet_packet_filter => {
                self.packet_filter = setup.w_value;
                return .ack;
            },
            host_ecm.EcmRequest.get_ethernet_statistic => {
                std.mem.writeInt(u32, resp_buf[0..4], self.tx_ok_stat, .little);
                return .{ .send_in = resp_buf[0..4] };
            },
            else => return .stall,
        }
    }

    fn vtOnControlOutData(_: *anyopaque, _: dcd_mod.Dcd, _: ch9.SetupPacket, _: []const u8) dev_stack.ControlOutResult {
        return .stall;
    }

    fn vtOnXferComplete(
        ctx: *anyopaque,
        dcd: dcd_mod.Dcd,
        ep_addr: ch9.EndpointAddr,
        status: ch9.XferStatus,
        bytes: usize,
    ) void {
        const self = fromCtx(ctx);
        if (status != .ok) return;
        if (ep_addr.raw == self.ep_out.raw) {
            if (bytes > 0 and self.rx_len + bytes <= self.rx_frame.len) {
                @memcpy(self.rx_frame[self.rx_len .. self.rx_len + bytes], self.rx_pkt[0..bytes]);
                self.rx_len += bytes;
            }
            if (bytes < self.bulk_mps) {
                self.rx_complete = true;
            }
            dcd.queueOut(self.ep_out, &self.rx_pkt) catch {};
        } else if (ep_addr.raw == self.ep_in.raw) {
            self.pumpTx(dcd) catch {};
        }
    }
};

test "Host CDC-ECM: MAC parse, alt-setting activation, filter/stat, notifications, and ZLP Ethernet frames" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();

    var ecm_dev = MockCdcEcmDevice{};
    var cfg_buf: [128]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = 2, .configuration_value = 1 });
    try ecm_dev.writeDescriptors(&w, 3);
    _ = try w.endConfig();

    const strings = [_][]const u8{ "RA8 Labs", "RA8 CDC-ECM NIC", "02112233AABB" };
    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = .{
            .device_class = ch9.ClassCode.cdc,
            .vendor_id = 0x045B,
            .product_id = 0x2007,
        },
        .config_desc = w.written(),
        .strings = &strings,
    });
    node.bindStack(&dstack);
    try dstack.registerClass(ecm_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const enum_dev = try hstack.enumerateRoot();

    var hecm = try host_ecm.HostCdcEcm.attach(&hstack, enum_dev);
    defer hecm.detach(&hstack);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x02, 0x11, 0x22, 0x33, 0xAA, 0xBB }, &hecm.mac_addr);
    try std.testing.expectEqual(@as(u16, 1514), hecm.max_segment_size);
    try std.testing.expectEqual(@as(u8, 1), ecm_dev.data_alt);

    // Packet filter and Ethernet statistics control requests.
    try hecm.setPacketFilter(&hstack, host_ecm.PacketFilter.default_mask);
    try std.testing.expectEqual(host_ecm.PacketFilter.default_mask, ecm_dev.packet_filter);
    try std.testing.expectEqual(@as(u32, 42), try hecm.getStatistic(&hstack, 1));

    // Interrupt IN notifications: NETWORK_CONNECTION + CONNECTION_SPEED_CHANGE.
    try ecm_dev.sendLinkNotification(node.dcd(), true);
    const n1 = (try hecm.pollNotification(&hstack)).?;
    try std.testing.expectEqual(true, n1.network_connection);
    try std.testing.expect(hecm.link_up);

    try ecm_dev.sendSpeedNotification(node.dcd(), 100_000_000, 100_000_000);
    const n2 = (try hecm.pollNotification(&hstack)).?;
    try std.testing.expectEqual(@as(u32, 100_000_000), n2.connection_speed_change.dl_bit_rate);
    try std.testing.expectEqual(@as(u32, 100_000_000), hecm.ul_bit_rate);

    // Send 128-byte Ethernet frame (exact 2 * 64 MPS -> Host must emit trailing ZLP!).
    var tx_eth: [128]u8 = undefined;
    for (&tx_eth, 0..) |*b, i| b.* = @truncate(i ^ 0x55);
    try hecm.sendFrame(&hstack, &tx_eth);
    try std.testing.expect(ecm_dev.rx_complete);
    try std.testing.expectEqual(@as(usize, 128), ecm_dev.rx_len);
    try std.testing.expectEqualSlices(u8, &tx_eth, ecm_dev.rx_frame[0..128]);

    // Receive 128-byte Ethernet frame (exact 2 * 64 + ZLP) from device.
    try ecm_dev.queueTxFrame(node.dcd(), &tx_eth);
    var rx_eth: [256]u8 = @splat(0);
    const rx_n = try hecm.recvFrame(&hstack, &rx_eth);
    try std.testing.expectEqual(@as(usize, 128), rx_n);
    try std.testing.expectEqualSlices(u8, &tx_eth, rx_eth[0..rx_n]);
}

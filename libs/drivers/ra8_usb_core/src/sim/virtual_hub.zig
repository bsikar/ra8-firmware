//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Virtual USB 2.0 Hub Device (`VirtualHubDevice`) running on a `WireBus` root
//! port so `HostHub` can exercise real Chapter 11 Hub descriptors, port power,
//! port reset, status-change interrupt bitmaps, and external downstream device
//! enumeration and hot-unplug over the wire loopback. Zero heap allocation.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const desc = @import("../core/descriptor.zig");
const dcd_mod = @import("../hal/dcd.zig");
const dev_stack = @import("../device/stack.zig");
const host_hub = @import("../host/hub.zig");
const wire_bus = @import("wire_bus.zig");

const UsbError = ch9.UsbError;
const Dcd = dcd_mod.Dcd;

const PortState = struct {
    powered: bool = false,
    connected: bool = false,
    enabled: bool = false,
    suspended: bool = false,
    over_current: bool = false,
    speed: ch9.Speed = .full,
    c_connection: bool = false,
    c_enable: bool = false,
    c_suspend: bool = false,
    c_over_current: bool = false,
    c_reset: bool = false,

    fn toHubPortStatus(self: PortState) host_hub.HubPortStatus {
        var st: u16 = 0;
        if (self.connected) st |= 0x0001;
        if (self.enabled) st |= 0x0002;
        if (self.suspended) st |= 0x0004;
        if (self.over_current) st |= 0x0008;
        if (self.powered) st |= 0x0100;
        if (self.speed == .low) st |= 0x0200;
        if (self.speed == .high) st |= 0x0400;

        var ch: u16 = 0;
        if (self.c_connection) ch |= 0x0001;
        if (self.c_enable) ch |= 0x0002;
        if (self.c_suspend) ch |= 0x0004;
        if (self.c_over_current) ch |= 0x0008;
        if (self.c_reset) ch |= 0x0010;
        return .{ .status_bits = st, .change_bits = ch };
    }

    fn hasChanges(self: PortState) bool {
        return self.c_connection or self.c_enable or self.c_suspend or
            self.c_over_current or self.c_reset;
    }
};

/// Virtual USB 2.0 external Hub class driver attached to a `WireBus`.
pub const VirtualHubDevice = struct {
    pub const max_ports: usize = wire_bus.WireBus.max_nodes - 1;

    bus: *wire_bus.WireBus,
    num_ports: u8,
    /// Offset into `WireBus` downstream slots so cascaded hubs occupy disjoint slots.
    node_offset: u8 = 0,
    ep_intr: ch9.EndpointAddr = ch9.EndpointAddr.init(1, .in),
    ports: [max_ports]PortState = @splat(.{}),
    configured: bool = false,
    status_pkt: [2]u8 = @splat(0),

    pub fn init(bus: *wire_bus.WireBus, num_ports: u8) VirtualHubDevice {
        return initWithOffset(bus, num_ports, 0);
    }

    pub fn initWithOffset(bus: *wire_bus.WireBus, num_ports: u8, node_offset: u8) VirtualHubDevice {
        const avail: u8 = if (node_offset >= max_ports) 0 else @as(u8, max_ports) - node_offset;
        return .{
            .bus = bus,
            .num_ports = @min(num_ports, avail),
            .node_offset = node_offset,
        };
    }

    pub fn portNode(self: *const VirtualHubDevice, port: u8) UsbError!*wire_bus.WireDeviceNode {
        if (port == 0 or port > self.num_ports) return error.InvalidArg;
        return self.bus.downstreamNode(self.node_offset + port);
    }

    pub fn classDriver(self: *VirtualHubDevice) dev_stack.ClassDriver {
        return .{ .ptr = self, .vtable = &vtable };
    }

    pub fn writeDescriptors(self: *const VirtualHubDevice, w: *desc.DescWriter) UsbError!void {
        try w.writeInterface(.{
            .interface_number = 0,
            .num_endpoints = 1,
            .interface_class = ch9.ClassCode.hub,
            .interface_subclass = 0,
            .interface_protocol = 0,
        });
        try w.writeEndpoint(.{
            .address = self.ep_intr,
            .attributes = @backingInt(ch9.TransferType.interrupt),
            .max_packet_size = 2,
            .interval = 12,
        });
    }

    /// Plug a downstream `DeviceStack` into 1-based hub port `port`.
    pub fn plugPort(self: *VirtualHubDevice, dcd: Dcd, port: u8, speed: ch9.Speed) UsbError!void {
        const node = try self.portNode(port);
        node.speed = speed;
        node.attached = true;
        node.bus_enabled = false;
        const p = &self.ports[port - 1];
        p.connected = true;
        p.enabled = false;
        p.suspended = false;
        p.speed = speed;
        p.c_connection = true;
        self.notifyChanges(dcd);
    }

    /// Unplug the downstream device from 1-based hub port `port`.
    pub fn unplugPort(self: *VirtualHubDevice, dcd: Dcd, port: u8) UsbError!void {
        const node = try self.portNode(port);
        node.bus_enabled = false;
        node.attached = false;
        const p = &self.ports[port - 1];
        p.connected = false;
        p.enabled = false;
        p.suspended = false;
        p.c_connection = true;
        self.notifyChanges(dcd);
    }

    /// Inject a port over-current fault (USB 2.0 sec 11.12.5) to test host recovery.
    pub fn injectOverCurrent(self: *VirtualHubDevice, dcd: Dcd, port: u8) UsbError!void {
        const node = try self.portNode(port);
        node.bus_enabled = false;
        const p = &self.ports[port - 1];
        p.enabled = false;
        p.powered = false;
        p.over_current = true;
        p.c_over_current = true;
        self.notifyChanges(dcd);
    }

    fn notifyChanges(self: *VirtualHubDevice, dcd: Dcd) void {
        if (!self.configured) return;
        var bitmap: u16 = 0;
        for (0..self.num_ports) |i| {
            if (self.ports[i].hasChanges()) {
                bitmap |= @as(u16, 1) << @intCast(i + 1);
            }
        }
        if (bitmap != 0) {
            std.mem.writeInt(u16, &self.status_pkt, bitmap, .little);
            dcd.queueIn(self.ep_intr, &self.status_pkt) catch {};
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

    fn fromCtx(ctx: *anyopaque) *VirtualHubDevice {
        return @ptrCast(@alignCast(ctx));
    }

    fn vtOnConfigure(ctx: *anyopaque, dcd: Dcd, _: u8) UsbError!void {
        const self = fromCtx(ctx);
        self.configured = true;
        self.notifyChanges(dcd);
    }

    fn vtOnDeconfigure(ctx: *anyopaque, _: Dcd) void {
        fromCtx(ctx).configured = false;
    }

    fn vtOnReset(ctx: *anyopaque, _: Dcd) void {
        const self = fromCtx(ctx);
        self.configured = false;
    }

    fn vtOnSetInterface(_: *anyopaque, _: Dcd, _: u8, _: u8) UsbError!bool {
        return false;
    }

    fn vtOnControlSetup(
        ctx: *anyopaque,
        dcd: Dcd,
        setup: ch9.SetupPacket,
        resp_buf: []u8,
    ) dev_stack.ControlAction {
        const self = fromCtx(ctx);
        if (setup.requestType() != .class) return .unhandled;

        // GET_DESCRIPTOR(HUB 0x29) & GET_HUB_STATUS
        if (setup.recipient() == .device) {
            if (setup.b_request == @backingInt(ch9.StandardRequest.get_descriptor) and
                setup.descType() == .hub)
            {
                const hd = desc.HubDesc{ .num_ports = self.num_ports };
                const n = hd.encode(resp_buf) catch return .stall;
                return .{ .send_in = resp_buf[0..n] };
            }
            if (setup.b_request == @backingInt(ch9.StandardRequest.get_status) and
                setup.direction() == .in and setup.w_length >= 4)
            {
                var raw: [4]u8 = undefined;
                (host_hub.HubStatus{}).encode(&raw);
                @memcpy(resp_buf[0..4], &raw);
                return .{ .send_in = resp_buf[0..4] };
            }
        }

        if (setup.recipient() != .other) return .unhandled;
        const port: u8 = @truncate(setup.w_index & 0xFF);
        if (port == 0 or port > self.num_ports) return .stall;
        const p = &self.ports[port - 1];

        const req: ch9.StandardRequest = @fromBackingInt(@intCast(setup.b_request));
        switch (req) {
            .get_status => {
                if (setup.direction() != .in or setup.w_length < 4) return .stall;
                var raw: [4]u8 = undefined;
                p.toHubPortStatus().encode(&raw);
                @memcpy(resp_buf[0..4], &raw);
                return .{ .send_in = resp_buf[0..4] };
            },
            .set_feature => {
                const feat: host_hub.HubFeature = @fromBackingInt(@intCast(setup.w_value));
                switch (feat) {
                    .port_power => {
                        p.powered = true;
                        p.over_current = false;
                        const node = self.portNode(port) catch return .stall;
                        if (node.in_use and node.attached) {
                            p.connected = true;
                            p.speed = node.speed;
                            p.c_connection = true;
                            self.notifyChanges(dcd);
                        }
                        return .ack;
                    },
                    .port_reset => {
                        if (!p.powered or !p.connected) return .ack;
                        const node = self.portNode(port) catch return .stall;
                        node.resetOnBus() catch return .stall;
                        p.enabled = true;
                        p.suspended = false;
                        p.c_reset = true;
                        self.notifyChanges(dcd);
                        return .ack;
                    },
                    .port_suspend => {
                        if (p.enabled and !p.suspended) {
                            p.suspended = true;
                            if (self.portNode(port)) |node| {
                                node.suspendOnBus() catch {};
                            } else |_| {}
                        }
                        return .ack;
                    },
                    else => return .ack,
                }
            },
            .clear_feature => {
                const feat: host_hub.HubFeature = @fromBackingInt(@intCast(setup.w_value));
                switch (feat) {
                    .c_port_connection => p.c_connection = false,
                    .c_port_enable => p.c_enable = false,
                    .c_port_suspend => p.c_suspend = false,
                    .c_port_over_current => {
                        p.c_over_current = false;
                        p.over_current = false;
                    },
                    .c_port_reset => p.c_reset = false,
                    .port_suspend => {
                        if (p.suspended) {
                            p.suspended = false;
                            p.c_suspend = true;
                            if (self.portNode(port)) |node| {
                                node.resumeOnBus() catch {};
                            } else |_| {}
                            self.notifyChanges(dcd);
                        }
                    },
                    .port_enable => {
                        p.enabled = false;
                        if (self.portNode(port)) |node| {
                            node.bus_enabled = false;
                        } else |_| {}
                    },
                    else => {},
                }
                return .ack;
            },
            else => return .stall,
        }
    }

    fn vtOnControlOutData(_: *anyopaque, _: Dcd, _: ch9.SetupPacket, _: []const u8) dev_stack.ControlOutResult {
        return .stall;
    }

    fn vtOnXferComplete(_: *anyopaque, _: Dcd, _: ch9.EndpointAddr, _: ch9.XferStatus, _: usize) void {}
};

test {
    _ = host_hub_stress_tests;
}

const host_hub_stress_tests = struct {
    const usb = @import("../root.zig");
    const dev_cdc = usb.device.cdc_acm;
    const dev_msc = usb.device.msc_bot;
    const dev_hid = usb.device.hid;
    const host_stack = usb.host.stack;
    const host_msc = usb.host.msc;
    const host_hid = usb.host.hid;
    const wire = usb.sim.wire_bus;
    const vhub = usb.sim.virtual_hub;

    test "Cascaded 2-tier Hub topology (Root -> Hub1 -> Hub2 -> MSC/HID/CDC) and recursive detach" {
        var bus = wire.WireBus.init();

        // Tier-1 Hub on root port (3 ports -> wire slots 1..3).
        const root_node = bus.rootNode();
        var hub1 = vhub.VirtualHubDevice.initWithOffset(&bus, 3, 0);
        var hub1_cfg: [64]u8 = undefined;
        var hw1 = desc.DescWriter.init(&hub1_cfg);
        try hw1.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try hub1.writeDescriptors(&hw1);
        _ = try hw1.endConfig();
        var hub1_stack = dev_stack.DeviceStack.init(root_node.dcd(), .{
            .device_desc = .{ .device_class = ch9.ClassCode.hub, .vendor_id = 0x045B, .product_id = 0x1001 },
            .config_desc = hw1.written(),
        });
        root_node.bindStack(&hub1_stack);
        try hub1_stack.registerClass(hub1.classDriver());
        try hub1_stack.start();

        // Hub1 Port 1 (wire slot 1): MSC RamDisk.
        const n_msc = try hub1.portNode(1);
        var disk = dev_msc.RamDisk(4, 512){};
        var msc_dev = dev_msc.MscBotDevice.init(.{}, disk.blockDevice());
        var msc_cfg: [64]u8 = undefined;
        var mw = desc.DescWriter.init(&msc_cfg);
        try mw.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try msc_dev.writeDescriptors(&mw);
        _ = try mw.endConfig();
        var msc_stack = dev_stack.DeviceStack.init(n_msc.dcd(), .{
            .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x1010 },
            .config_desc = mw.written(),
        });
        n_msc.bindStack(&msc_stack);
        try msc_stack.registerClass(msc_dev.classDriver());
        try msc_stack.start();

        // Hub1 Port 2 (wire slot 2): Tier-2 Hub (2 ports -> wire slots 5..6).
        const n_hub2 = try hub1.portNode(2);
        var hub2 = vhub.VirtualHubDevice.initWithOffset(&bus, 2, 4);
        var hub2_cfg: [64]u8 = undefined;
        var hw2 = desc.DescWriter.init(&hub2_cfg);
        try hw2.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try hub2.writeDescriptors(&hw2);
        _ = try hw2.endConfig();
        var hub2_stack = dev_stack.DeviceStack.init(n_hub2.dcd(), .{
            .device_desc = .{ .device_class = ch9.ClassCode.hub, .vendor_id = 0x045B, .product_id = 0x1002 },
            .config_desc = hw2.written(),
        });
        n_hub2.bindStack(&hub2_stack);
        try hub2_stack.registerClass(hub2.classDriver());
        try hub2_stack.start();

        // Hub2 Port 1 (wire slot 5): HID Keyboard.
        const n_hid = try hub2.portNode(1);
        var hid_dev = dev_hid.HidDevice.init(.{});
        var hid_cfg: [64]u8 = undefined;
        var iw = desc.DescWriter.init(&hid_cfg);
        try iw.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try hid_dev.writeDescriptors(&iw);
        _ = try iw.endConfig();
        var hid_stack = dev_stack.DeviceStack.init(n_hid.dcd(), .{
            .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x1020 },
            .config_desc = iw.written(),
        });
        n_hid.bindStack(&hid_stack);
        try hid_stack.registerClass(hid_dev.classDriver());
        try hid_stack.start();

        // Hub2 Port 2 (wire slot 6): CDC-ACM.
        const n_cdc = try hub2.portNode(2);
        var cdc_dev = dev_cdc.CdcAcmDevice.init(.{});
        var cdc_cfg: [128]u8 = undefined;
        var cw = desc.DescWriter.init(&cdc_cfg);
        try cw.beginConfig(.{ .num_interfaces = 2, .configuration_value = 1 });
        try cdc_dev.writeDescriptors(&cw);
        _ = try cw.endConfig();
        var cdc_stack = dev_stack.DeviceStack.init(n_cdc.dcd(), .{
            .device_desc = .{
                .device_class = ch9.ClassCode.misc,
                .device_subclass = 0x02,
                .device_protocol = 0x01,
                .vendor_id = 0x045B,
                .product_id = 0x1021,
            },
            .config_desc = cw.written(),
        });
        n_cdc.bindStack(&cdc_stack);
        try cdc_stack.registerClass(cdc_dev.classDriver());
        try cdc_stack.start();

        // Enumerate Hub1 -> Hub1 children (MSC + Hub2) -> Hub2 children (HID + CDC).
        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const hub1_enum = try hstack.enumerateRoot();
        var hhub1 = try host_hub.HostHub.attach(&hstack, hub1_enum);
        defer hhub1.detach(&hstack);
        const hst = try hhub1.getHubStatus(&hstack);
        try std.testing.expect(!hst.overCurrent());

        try hhub1.powerAllPorts(&hstack);
        try std.testing.expectEqual(@as(usize, 2), try hhub1.scanAllPorts(&hstack));

        const hub2_addr = hhub1.port_children[1];
        const hub2_enum = hstack.getDeviceConst(hub2_addr).?;
        try std.testing.expectEqual(ch9.ClassCode.hub, hub2_enum.device_desc.device_class);

        var hhub2 = try host_hub.HostHub.attach(&hstack, hub2_enum);
        try hhub2.powerAllPorts(&hstack);
        try std.testing.expectEqual(@as(usize, 2), try hhub2.scanAllPorts(&hstack));
        // Total 5 active USB devices: Hub1, MSC, Hub2, HID, CDC!
        try std.testing.expectEqual(@as(usize, 5), hstack.activeDeviceCount());

        // Exercise live I/O across both hub tiers simultaneously!
        var hmsc = try host_msc.HostMsc.attach(&hstack, hstack.getDeviceConst(hhub1.port_children[0]).?);
        defer hmsc.detach(&hstack);
        try std.testing.expect(try hmsc.testUnitReady(&hstack, 0));

        var hhid = try host_hid.HostHid.attach(&hstack, hstack.getDeviceConst(hhub2.port_children[0]).?);
        try hid_dev.sendKeyboardReport(n_hid.dcd(), dev_hid.KeyboardMod.left_shift, .{ 0x04, 0, 0, 0, 0, 0 });
        const krep = try hhid.pollKeyboardReport(&hstack);
        try std.testing.expectEqual(@as(u8, 0x04), krep.keys[0]);

        const cdc_addr = hhub2.port_children[1];
        const cdc_out = try hstack.hcd.openPipe(.{
            .dev_addr = cdc_addr,
            .ep_addr = cdc_dev.cfg.ep_out,
            .xfer_type = .bulk,
            .max_packet_size = 64,
        });
        _ = try hstack.hcd.bulkOut(cdc_out, "tier2");
        var cdc_rx: [16]u8 = undefined;
        try std.testing.expectEqualStrings("tier2", cdc_rx[0..cdc_dev.read(n_cdc.dcd(), &cdc_rx)]);

        // Unplug Hub2 from Hub1 Port 2 -> recursive detach removes Hub2 + HID + CDC; Hub1 + MSC stay alive!
        hhid.detach(&hstack);
        try hub1.unplugPort(root_node.dcd(), 2);
        const rep = try hhub1.processStatusChange(&hstack);
        try std.testing.expectEqual(@as(usize, 1), rep.removals);
        try std.testing.expectEqual(@as(usize, 2), hstack.activeDeviceCount()); // Hub1 + MSC only!
        try std.testing.expect(try hmsc.testUnitReady(&hstack, 0));
    }

    test "Host Hub port suspend/resume and over-current fault recovery" {
        var bus = wire.WireBus.init();
        const root_node = bus.rootNode();
        var hub_dev = vhub.VirtualHubDevice.init(&bus, 2);
        var hub_cfg: [64]u8 = undefined;
        var hw = desc.DescWriter.init(&hub_cfg);
        try hw.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try hub_dev.writeDescriptors(&hw);
        _ = try hw.endConfig();
        var hub_stack = dev_stack.DeviceStack.init(root_node.dcd(), .{
            .device_desc = .{ .device_class = ch9.ClassCode.hub, .vendor_id = 0x045B, .product_id = 0x1009 },
            .config_desc = hw.written(),
        });
        root_node.bindStack(&hub_stack);
        try hub_stack.registerClass(hub_dev.classDriver());
        try hub_stack.start();

        const p1 = try hub_dev.portNode(1);
        var hid_dev = dev_hid.HidDevice.init(.{});
        var hid_cfg: [64]u8 = undefined;
        var iw = desc.DescWriter.init(&hid_cfg);
        try iw.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try hid_dev.writeDescriptors(&iw);
        _ = try iw.endConfig();
        var hid_stack = dev_stack.DeviceStack.init(p1.dcd(), .{
            .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x1030 },
            .config_desc = iw.written(),
        });
        p1.bindStack(&hid_stack);
        try hid_stack.registerClass(hid_dev.classDriver());
        try hid_stack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const hub_enum = try hstack.enumerateRoot();
        var hhub = try host_hub.HostHub.attach(&hstack, hub_enum);
        defer hhub.detach(&hstack);
        try hhub.powerAllPorts(&hstack);
        _ = try hhub.scanAllPorts(&hstack);
        try std.testing.expectEqual(ch9.DeviceState.configured, hid_stack.state);

        // Port suspend -> child enters Suspended; Port resume -> child returns to Configured.
        try hhub.suspendPort(&hstack, 1);
        try std.testing.expectEqual(ch9.DeviceState.suspended, hid_stack.state);
        try std.testing.expect((try hhub.getPortStatus(&hstack, 1)).suspended());

        try hhub.resumePort(&hstack, 1);
        try std.testing.expectEqual(ch9.DeviceState.configured, hid_stack.state);
        try std.testing.expect(!(try hhub.getPortStatus(&hstack, 1)).suspended());

        // Inject over-current fault on Port 1 -> processStatusChange detaches child & repowers -> re-enumerate!
        try hub_dev.injectOverCurrent(root_node.dcd(), 1);
        const oc_rep = try hhub.processStatusChange(&hstack);
        try std.testing.expectEqual(@as(usize, 1), oc_rep.over_currents);
        try std.testing.expectEqual(@as(u7, 0), hhub.port_children[0]);
        try std.testing.expectEqual(@as(usize, 1), hstack.activeDeviceCount()); // Hub only

        // Re-scan enumerates device cleanly after power restoration.
        try std.testing.expectEqual(@as(usize, 1), try hhub.scanAllPorts(&hstack));
        try std.testing.expectEqual(@as(usize, 2), hstack.activeDeviceCount());
        try std.testing.expectEqual(ch9.DeviceState.configured, hid_stack.state);
    }

    test "Host Hub 200-cycle hot-plug/unplug recovery stress suite with address wrap-around" {
        var bus = wire.WireBus.init();
        const root_node = bus.rootNode();
        var hub_dev = vhub.VirtualHubDevice.init(&bus, 3);
        var hub_cfg: [64]u8 = undefined;
        var hw = desc.DescWriter.init(&hub_cfg);
        try hw.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try hub_dev.writeDescriptors(&hw);
        _ = try hw.endConfig();
        var hub_stack = dev_stack.DeviceStack.init(root_node.dcd(), .{
            .device_desc = .{ .device_class = ch9.ClassCode.hub, .vendor_id = 0x045B, .product_id = 0x10AA },
            .config_desc = hw.written(),
        });
        root_node.bindStack(&hub_stack);
        try hub_stack.registerClass(hub_dev.classDriver());
        try hub_stack.start();

        // Prepare 3 downstream HID devices on ports 1, 2, 3.
        var hids: [3]dev_hid.HidDevice = .{
            dev_hid.HidDevice.init(.{}),
            dev_hid.HidDevice.init(.{ .report_desc = &dev_hid.consumer_control_report_desc }),
            dev_hid.HidDevice.init(.{ .report_desc = &dev_hid.vendor_hid_report_desc }),
        };
        var cfgs: [3][64]u8 = undefined;
        var cfg_lens: [3]usize = undefined;
        var stacks: [3]dev_stack.DeviceStack = undefined;
        for (0..3) |i| {
            const pnode = try hub_dev.portNode(@intCast(i + 1));
            var w = desc.DescWriter.init(&cfgs[i]);
            try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
            try hids[i].writeDescriptors(&w);
            cfg_lens[i] = try w.endConfig();
            stacks[i] = dev_stack.DeviceStack.init(pnode.dcd(), .{
                .device_desc = .{ .vendor_id = 0x045B, .product_id = @intCast(0x3000 + i) },
                .config_desc = cfgs[i][0..cfg_lens[i]],
            });
            pnode.bindStack(&stacks[i]);
            try stacks[i].registerClass(hids[i].classDriver());
            try stacks[i].start();
        }

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const hub_enum = try hstack.enumerateRoot();
        var hhub = try host_hub.HostHub.attach(&hstack, hub_enum);
        defer hhub.detach(&hstack);
        try hhub.powerAllPorts(&hstack);
        try std.testing.expectEqual(@as(usize, 3), try hhub.scanAllPorts(&hstack));
        try std.testing.expectEqual(@as(usize, 4), hstack.activeDeviceCount());

        // Run 200 hot-unplug / hot-replug + live I/O verification cycles (>127 addresses!).
        var saw_addr_wrap = false;
        var prev_max_addr: u7 = 0;
        for (0..200) |cycle| {
            const port: u8 = @intCast((cycle % 3) + 1);
            const idx: usize = port - 1;

            if (cycle % 5 == 0) {
                // Fast swap: unplug & plug before host polls!
                try hub_dev.unplugPort(root_node.dcd(), port);
                try hub_dev.plugPort(root_node.dcd(), port, .full);
                const rep = try hhub.processStatusChange(&hstack);
                try std.testing.expectEqual(@as(usize, 1), rep.arrivals);
            } else {
                // Standard unplug -> poll -> detach -> plug -> poll -> enumerate.
                try hub_dev.unplugPort(root_node.dcd(), port);
                const r1 = try hhub.processStatusChange(&hstack);
                try std.testing.expectEqual(@as(usize, 1), r1.removals);
                try std.testing.expectEqual(@as(u7, 0), hhub.port_children[idx]);
                try std.testing.expectEqual(@as(usize, 3), hstack.activeDeviceCount());

                try hub_dev.plugPort(root_node.dcd(), port, .full);
                const r2 = try hhub.processStatusChange(&hstack);
                try std.testing.expectEqual(@as(usize, 1), r2.arrivals);
            }

            const new_addr = hhub.port_children[idx];
            try std.testing.expect(new_addr != 0 and new_addr != hub_enum.address);
            if (new_addr < prev_max_addr and prev_max_addr > 100) saw_addr_wrap = true;
            if (new_addr > prev_max_addr) prev_max_addr = new_addr;
            try std.testing.expectEqual(@as(usize, 4), hstack.activeDeviceCount());

            // Verify live HID I/O on the freshly enumerated device!
            const dev = hstack.getDeviceConst(new_addr).?;
            var hhid = try host_hid.HostHid.attach(&hstack, dev);
            defer hhid.detach(&hstack);
            const pnode = try hub_dev.portNode(port);
            const payload = [_]u8{ @truncate(cycle), 0xA5 };
            try hids[idx].sendInputReport(pnode.dcd(), &payload);
            var rx: [8]u8 = undefined;
            const n = try hhid.pollInputReport(&hstack, &rx);
            try std.testing.expectEqualSlices(u8, &payload, rx[0..n]);
        }

        try std.testing.expect(saw_addr_wrap);
        try std.testing.expectEqual(@as(usize, 4), hstack.activeDeviceCount());
    }
};

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB 2.0 Host Hub class driver (Chapter 11) supporting external hub descriptor
//! discovery, per-port power/reset/status control, interrupt status-change
//! polling, and downstream child enumeration/detachment. Zero heap allocation.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const desc = @import("../core/descriptor.zig");
const hcd_mod = @import("../hal/hcd.zig");
const host_stack = @import("stack.zig");

const UsbError = ch9.UsbError;
const HostStack = host_stack.HostStack;
const EnumeratedDevice = host_stack.EnumeratedDevice;

/// Hub class feature selectors (USB 2.0 Table 11-17).
pub const HubFeature = enum(u16) {
    port_connection = 0,
    port_enable = 1,
    port_suspend = 2,
    port_over_current = 3,
    port_reset = 4,
    port_power = 8,
    port_low_speed = 9,
    c_port_connection = 16,
    c_port_enable = 17,
    c_port_suspend = 18,
    c_port_over_current = 19,
    c_port_reset = 20,
};

/// Decoded 4-byte `GET_PORT_STATUS` response (USB 2.0 sec 11.24.2.7).
pub const HubPortStatus = struct {
    status_bits: u16 = 0,
    change_bits: u16 = 0,

    pub fn decode(data: []const u8) UsbError!HubPortStatus {
        if (data.len < 4) return error.ProtocolError;
        return .{
            .status_bits = std.mem.readInt(u16, data[0..2], .little),
            .change_bits = std.mem.readInt(u16, data[2..4], .little),
        };
    }

    pub fn encode(self: HubPortStatus, out: *[4]u8) void {
        std.mem.writeInt(u16, out[0..2], self.status_bits, .little);
        std.mem.writeInt(u16, out[2..4], self.change_bits, .little);
    }

    pub fn connected(self: HubPortStatus) bool {
        return (self.status_bits & 0x0001) != 0;
    }
    pub fn enabled(self: HubPortStatus) bool {
        return (self.status_bits & 0x0002) != 0;
    }
    pub fn powered(self: HubPortStatus) bool {
        return (self.status_bits & 0x0100) != 0;
    }
    pub fn resetting(self: HubPortStatus) bool {
        return (self.status_bits & 0x0010) != 0;
    }
    pub fn speed(self: HubPortStatus) ch9.Speed {
        if ((self.status_bits & 0x0200) != 0) return .low;
        if ((self.status_bits & 0x0400) != 0) return .high;
        return .full;
    }
    pub fn suspended(self: HubPortStatus) bool {
        return (self.status_bits & 0x0004) != 0;
    }
    pub fn overCurrent(self: HubPortStatus) bool {
        return (self.status_bits & 0x0008) != 0;
    }
    pub fn connectChanged(self: HubPortStatus) bool {
        return (self.change_bits & 0x0001) != 0;
    }
    pub fn enableChanged(self: HubPortStatus) bool {
        return (self.change_bits & 0x0002) != 0;
    }
    pub fn suspendChanged(self: HubPortStatus) bool {
        return (self.change_bits & 0x0004) != 0;
    }
    pub fn overCurrentChanged(self: HubPortStatus) bool {
        return (self.change_bits & 0x0008) != 0;
    }
    pub fn resetChanged(self: HubPortStatus) bool {
        return (self.change_bits & 0x0010) != 0;
    }
};

/// Decoded 4-byte `GET_HUB_STATUS` response (USB 2.0 sec 11.24.2.6).
pub const HubStatus = struct {
    status_bits: u16 = 0,
    change_bits: u16 = 0,

    pub fn decode(data: []const u8) UsbError!HubStatus {
        if (data.len < 4) return error.ProtocolError;
        return .{
            .status_bits = std.mem.readInt(u16, data[0..2], .little),
            .change_bits = std.mem.readInt(u16, data[2..4], .little),
        };
    }

    pub fn encode(self: HubStatus, out: *[4]u8) void {
        std.mem.writeInt(u16, out[0..2], self.status_bits, .little);
        std.mem.writeInt(u16, out[2..4], self.change_bits, .little);
    }

    pub fn localPowerLost(self: HubStatus) bool {
        return (self.status_bits & 0x0001) != 0;
    }
    pub fn overCurrent(self: HubStatus) bool {
        return (self.status_bits & 0x0002) != 0;
    }
    pub fn localPowerChanged(self: HubStatus) bool {
        return (self.change_bits & 0x0001) != 0;
    }
    pub fn overCurrentChanged(self: HubStatus) bool {
        return (self.change_bits & 0x0002) != 0;
    }
};

/// Summary returned by `HostHub.processStatusChange`.
pub const PortChangeReport = struct {
    changed_bitmap: u16 = 0,
    arrivals: usize = 0,
    removals: usize = 0,
    over_currents: usize = 0,
    enum_errors: usize = 0,
};

/// Zero-allocation USB Host Hub driver.
pub const HostHub = struct {
    pub const max_ports: usize = 15;

    dev_addr: u7 = 0,
    mps0: u16 = 64,
    hub_desc: desc.HubDesc = .{ .num_ports = 0 },
    intr_pipe: ?hcd_mod.PipeHandle = null,
    /// Maps 1-based port index (`port - 1`) to enumerated child USB address (0 = empty).
    port_children: [max_ports]u7 = @splat(0),

    /// Attach to an enumerated USB Hub device (`bDeviceClass == 0x09`).
    pub fn attach(host: *HostStack, dev: *const EnumeratedDevice) UsbError!HostHub {
        if (dev.device_desc.device_class != ch9.ClassCode.hub) return error.NotFound;

        // Read Hub Class Descriptor (type 0x29).
        var raw_buf: [32]u8 = @splat(0);
        const get_hub = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.in, .class, .device),
            .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
            .w_value = @as(u16, @backingInt(ch9.DescriptorType.hub)) << 8,
            .w_index = 0,
            .w_length = @intCast(raw_buf.len),
        };
        const got = try host.hcd.controlIn(dev.address, dev.ep0MaxPacket(), get_hub, &raw_buf);
        const parsed = try desc.HubDesc.decode(got);

        // Locate optional Interrupt IN status-change endpoint.
        var intr_pipe: ?hcd_mod.PipeHandle = null;
        var iter = desc.DescIter.init(dev.configSlice());
        while (try iter.next()) |raw| {
            if (raw.desc_type == .endpoint) {
                const ep = try desc.EndpointDesc.decode(raw.bytes);
                if (ep.address.isIn() and ep.transferType() == .interrupt) {
                    intr_pipe = try host.openPipe(dev, ep);
                    break;
                }
            }
        }

        return .{
            .dev_addr = dev.address,
            .mps0 = dev.ep0MaxPacket(),
            .hub_desc = parsed,
            .intr_pipe = intr_pipe,
        };
    }

    pub fn detach(self: *HostHub, host: *HostStack) void {
        if (self.intr_pipe) |p| {
            host.hcd.closePipe(p);
            self.intr_pipe = null;
        }
        for (&self.port_children) |*child| {
            if (child.* != 0) {
                host.detachDevice(child.*);
                child.* = 0;
            }
        }
    }

    pub fn getHubStatus(self: *const HostHub, host: *HostStack) UsbError!HubStatus {
        var buf: [4]u8 = @splat(0);
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.in, .class, .device),
            .b_request = @backingInt(ch9.StandardRequest.get_status),
            .w_value = 0,
            .w_index = 0,
            .w_length = 4,
        };
        const got = try host.hcd.controlIn(self.dev_addr, self.mps0, setup, &buf);
        return HubStatus.decode(got);
    }

    pub fn getPortStatus(self: *const HostHub, host: *HostStack, port: u8) UsbError!HubPortStatus {
        if (port == 0 or port > self.hub_desc.num_ports) return error.InvalidArg;
        var buf: [4]u8 = @splat(0);
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.in, .class, .other),
            .b_request = @backingInt(ch9.StandardRequest.get_status),
            .w_value = 0,
            .w_index = port,
            .w_length = 4,
        };
        const got = try host.hcd.controlIn(self.dev_addr, self.mps0, setup, &buf);
        return HubPortStatus.decode(got);
    }

    pub fn setPortFeature(self: *const HostHub, host: *HostStack, port: u8, feat: HubFeature) UsbError!void {
        if (port == 0 or port > self.hub_desc.num_ports) return error.InvalidArg;
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.out, .class, .other),
            .b_request = @backingInt(ch9.StandardRequest.set_feature),
            .w_value = @backingInt(feat),
            .w_index = port,
            .w_length = 0,
        };
        try host.hcd.controlOut(self.dev_addr, self.mps0, setup, &.{});
    }

    pub fn clearPortFeature(self: *const HostHub, host: *HostStack, port: u8, feat: HubFeature) UsbError!void {
        if (port == 0 or port > self.hub_desc.num_ports) return error.InvalidArg;
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.out, .class, .other),
            .b_request = @backingInt(ch9.StandardRequest.clear_feature),
            .w_value = @backingInt(feat),
            .w_index = port,
            .w_length = 0,
        };
        try host.hcd.controlOut(self.dev_addr, self.mps0, setup, &.{});
    }

    /// Power on every downstream port (`PORT_POWER`).
    pub fn powerAllPorts(self: *const HostHub, host: *HostStack) UsbError!void {
        var port: u8 = 1;
        while (port <= self.hub_desc.num_ports) : (port += 1) {
            try self.setPortFeature(host, port, .port_power);
        }
    }

    /// Poll the hub's interrupt IN status-change bitmap (bit N = port N changed).
    pub fn pollStatusChange(self: *const HostHub, host: *HostStack) UsbError!u16 {
        const pipe = self.intr_pipe orelse return 0;
        var buf: [2]u8 = @splat(0);
        const n = host.hcd.interruptIn(pipe, &buf) catch |err| switch (err) {
            error.Nak => return 0,
            else => return err,
        };
        if (n == 0) return 0;
        if (n == 1) return buf[0];
        return std.mem.readInt(u16, &buf, .little);
    }

    /// Suspend a downstream port (`SET_FEATURE(PORT_SUSPEND)`).
    pub fn suspendPort(self: *const HostHub, host: *HostStack, port: u8) UsbError!void {
        try self.setPortFeature(host, port, .port_suspend);
    }

    /// Resume a suspended downstream port (`CLEAR_FEATURE(PORT_SUSPEND)`).
    pub fn resumePort(self: *const HostHub, host: *HostStack, port: u8) UsbError!void {
        try self.clearPortFeature(host, port, .port_suspend);
        const st = try self.getPortStatus(host, port);
        if (st.suspendChanged()) {
            try self.clearPortFeature(host, port, .c_port_suspend);
        }
    }

    /// Recover a port from an over-current fault by detaching any child, clearing
    /// `C_PORT_OVER_CURRENT`, and re-applying `PORT_POWER`.
    pub fn recoverPortOverCurrent(self: *HostHub, host: *HostStack, port: u8) UsbError!void {
        if (port == 0 or port > self.hub_desc.num_ports) return error.InvalidArg;
        const slot_idx: usize = port - 1;
        if (self.port_children[slot_idx] != 0) {
            host.detachDevice(self.port_children[slot_idx]);
            self.port_children[slot_idx] = 0;
        }
        try self.clearPortFeature(host, port, .c_port_over_current);
        try self.setPortFeature(host, port, .port_power);
    }

    /// Reset a connected downstream port and enumerate the child device on it.
    /// Handles fast swap (disconnect + reconnect between polls) cleanly.
    pub fn enumeratePort(self: *HostHub, host: *HostStack, port: u8) UsbError!?*EnumeratedDevice {
        if (port == 0 or port > self.hub_desc.num_ports) return error.InvalidArg;
        const st = try self.getPortStatus(host, port);
        const conn_changed = st.connectChanged();
        if (conn_changed) {
            try self.clearPortFeature(host, port, .c_port_connection);
        }
        if (st.enableChanged()) {
            try self.clearPortFeature(host, port, .c_port_enable);
        }
        const slot_idx: usize = port - 1;
        if (!st.connected()) {
            if (self.port_children[slot_idx] != 0) {
                host.detachDevice(self.port_children[slot_idx]);
                self.port_children[slot_idx] = 0;
            }
            return null;
        }
        // If connection changed while a child was previously recorded, detach stale child first.
        if (conn_changed and self.port_children[slot_idx] != 0) {
            host.detachDevice(self.port_children[slot_idx]);
            self.port_children[slot_idx] = 0;
        }
        // Already enumerated and still connected without swap.
        if (self.port_children[slot_idx] != 0) {
            return host.getDevice(self.port_children[slot_idx]);
        }

        // Assert PORT_RESET, then read status & clear C_PORT_RESET.
        try self.setPortFeature(host, port, .port_reset);
        const post = try self.getPortStatus(host, port);
        if (post.resetChanged()) {
            try self.clearPortFeature(host, port, .c_port_reset);
        }
        if (!post.connected() or !post.enabled()) return error.Disconnected;

        const child = try host.enumerateDownstream(self.dev_addr, port, post.speed());
        self.port_children[slot_idx] = child.address;
        return child;
    }

    /// Poll the interrupt status-change bitmap and reconcile every changed port
    /// (arrivals, removals, fast swaps, over-current faults, and suspend changes).
    pub fn processStatusChange(self: *HostHub, host: *HostStack) UsbError!PortChangeReport {
        var report: PortChangeReport = .{};
        const bitmap = try self.pollStatusChange(host);
        report.changed_bitmap = bitmap;
        if (bitmap == 0) return report;

        var port: u8 = 1;
        while (port <= self.hub_desc.num_ports) : (port += 1) {
            if ((bitmap & (@as(u16, 1) << @intCast(port))) == 0) continue;
            const st = try self.getPortStatus(host, port);
            if (st.overCurrentChanged() or st.overCurrent()) {
                try self.recoverPortOverCurrent(host, port);
                report.over_currents += 1;
                continue;
            }
            if (st.suspendChanged()) {
                try self.clearPortFeature(host, port, .c_port_suspend);
            }
            const had_child = self.port_children[port - 1] != 0;
            if (self.enumeratePort(host, port)) |maybe_child| {
                if (maybe_child != null and (!had_child or st.connectChanged())) {
                    report.arrivals += 1;
                } else if (maybe_child == null and had_child) {
                    report.removals += 1;
                }
            } else |_| {
                report.enum_errors += 1;
                if (had_child and self.port_children[port - 1] != 0) {
                    host.detachDevice(self.port_children[port - 1]);
                    self.port_children[port - 1] = 0;
                    report.removals += 1;
                }
            }
        }
        return report;
    }

    /// Scan all downstream ports: enumerate new arrivals and detach removals.
    /// Returns the number of newly enumerated or still-active child devices.
    pub fn scanAllPorts(self: *HostHub, host: *HostStack) UsbError!usize {
        var active: usize = 0;
        var port: u8 = 1;
        while (port <= self.hub_desc.num_ports) : (port += 1) {
            if (try self.enumeratePort(host, port)) |_| {
                active += 1;
            }
        }
        return active;
    }
};

test {
    _ = host_hub_tests;
}

const host_hub_tests = struct {
    const usb = @import("../root.zig");
    const dev_stack = usb.device.stack;
    const dev_msc = usb.device.msc_bot;
    const dev_hid = usb.device.hid;
    const host_hub = usb.host.hub;
    const host_msc = usb.host.msc;
    const host_hid = usb.host.hid;
    const wire = usb.sim.wire_bus;
    const vhub = usb.sim.virtual_hub;

    test "Host Hub enumerates external MSC (port 1) + HID Mouse (port 2) concurrently and handles hot-unplug" {
        var bus = wire.WireBus.init();

        // Root Port: 4-port Virtual Hub
        const root_node = bus.rootNode();
        var hub_dev = vhub.VirtualHubDevice.init(&bus, 4);
        var hub_cfg_buf: [64]u8 = undefined;
        var hw = desc.DescWriter.init(&hub_cfg_buf);
        try hw.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try hub_dev.writeDescriptors(&hw);
        _ = try hw.endConfig();

        var hub_stack = dev_stack.DeviceStack.init(root_node.dcd(), .{
            .device_desc = .{
                .device_class = ch9.ClassCode.hub,
                .vendor_id = 0x045B,
                .product_id = 0x0009,
            },
            .config_desc = hw.written(),
        });
        root_node.bindStack(&hub_stack);
        try hub_stack.registerClass(hub_dev.classDriver());
        try hub_stack.start();

        // Downstream Hub Port 1: MSC RamDisk
        const p1_node = try bus.downstreamNode(1);
        var disk = dev_msc.RamDisk(8, 512){};
        var msc_dev = dev_msc.MscBotDevice.init(.{}, disk.blockDevice());
        var msc_cfg_buf: [64]u8 = undefined;
        var mw = desc.DescWriter.init(&msc_cfg_buf);
        try mw.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try msc_dev.writeDescriptors(&mw);
        _ = try mw.endConfig();
        var msc_stack = dev_stack.DeviceStack.init(p1_node.dcd(), .{
            .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2010 },
            .config_desc = mw.written(),
        });
        p1_node.bindStack(&msc_stack);
        try msc_stack.registerClass(msc_dev.classDriver());
        try msc_stack.start();

        // Downstream Hub Port 2: HID Boot Mouse
        const p2_node = try bus.downstreamNode(2);
        var hid_dev = dev_hid.HidDevice.init(.{
            .subclass = dev_hid.HidSubclass.boot,
            .interface_protocol = dev_hid.HidInterfaceProto.mouse,
            .report_desc = &dev_hid.boot_mouse_report_desc,
        });
        var hid_cfg_buf: [64]u8 = undefined;
        var iw = desc.DescWriter.init(&hid_cfg_buf);
        try iw.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try hid_dev.writeDescriptors(&iw);
        _ = try iw.endConfig();
        var hid_stack = dev_stack.DeviceStack.init(p2_node.dcd(), .{
            .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2011 },
            .config_desc = iw.written(),
        });
        p2_node.bindStack(&hid_stack);
        try hid_stack.registerClass(hid_dev.classDriver());
        try hid_stack.start();

        // Host brings up root port and enumerates Hub.
        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const hub_enum = try hstack.enumerateRoot();
        try std.testing.expectEqual(ch9.ClassCode.hub, hub_enum.device_desc.device_class);

        var hhub = try host_hub.HostHub.attach(&hstack, hub_enum);
        defer hhub.detach(&hstack);
        try std.testing.expectEqual(@as(u8, 4), hhub.hub_desc.num_ports);

        // Power all downstream ports -> status-change bitmap flags ports 1 & 2.
        try hhub.powerAllPorts(&hstack);
        const changes = try hhub.pollStatusChange(&hstack);
        try std.testing.expect((changes & (1 << 1)) != 0);
        try std.testing.expect((changes & (1 << 2)) != 0);

        // Scan and enumerate all downstream ports!
        const active = try hhub.scanAllPorts(&hstack);
        try std.testing.expectEqual(@as(usize, 2), active);
        try std.testing.expectEqual(@as(usize, 3), hstack.activeDeviceCount());

        const msc_addr = hhub.port_children[0];
        const hid_addr = hhub.port_children[1];
        try std.testing.expect(msc_addr != 0 and hid_addr != 0 and msc_addr != hid_addr);

        // Bind HostMsc & HostHid concurrently to the two downstream devices behind the Hub.
        var hmsc = try host_msc.HostMsc.attach(&hstack, hstack.getDeviceConst(msc_addr).?);
        defer hmsc.detach(&hstack);
        var hhid = try host_hid.HostHid.attach(&hstack, hstack.getDeviceConst(hid_addr).?);

        // Talk to MSC on Port 1: Write10 + Read10.
        var blk_tx: [512]u8 = @splat(0x5A);
        blk_tx[0] = 0xCA;
        blk_tx[511] = 0xFE;
        try hmsc.write10(&hstack, 0, 1, 1, &blk_tx);
        var blk_rx: [512]u8 = @splat(0);
        try hmsc.read10(&hstack, 0, 1, 1, &blk_rx);
        try std.testing.expectEqualSlices(u8, &blk_tx, &blk_rx);

        // Talk to HID Mouse on Port 2 simultaneously.
        try hid_dev.sendInputReport(p2_node.dcd(), &[_]u8{ 0x02, 5, @bitCast(@as(i8, -3)), 0 });
        var m_raw: [8]u8 = undefined;
        const mn = try hhid.pollInputReport(&hstack, &m_raw);
        const mouse = try host_hid.BootMouseReport.decode(m_raw[0..mn]);
        try std.testing.expectEqual(@as(u8, 0x02), mouse.buttons);
        try std.testing.expectEqual(@as(i8, 5), mouse.dx);

        // Hot-unplug Port 2 HID Mouse -> Hub notifies change -> scan detaches addr 3 while Port 1 stays alive!
        hhid.detach(&hstack);
        try hub_dev.unplugPort(root_node.dcd(), 2);
        const ch2 = try hhub.pollStatusChange(&hstack);
        try std.testing.expect((ch2 & (1 << 2)) != 0);
        const active_after = try hhub.scanAllPorts(&hstack);
        try std.testing.expectEqual(@as(usize, 1), active_after);
        try std.testing.expectEqual(@as(u7, 0), hhub.port_children[1]);
        try std.testing.expect(hstack.getDeviceConst(hid_addr) == null);
        try std.testing.expect(try hmsc.testUnitReady(&hstack, 0));
    }
};

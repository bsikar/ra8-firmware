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

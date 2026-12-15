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

pub const UsbError = ch9.UsbError;
pub const Dcd = dcd_mod.Dcd;

const PortState = struct {
    powered: bool = false,
    connected: bool = false,
    enabled: bool = false,
    speed: ch9.Speed = .full,
    c_connection: bool = false,
    c_reset: bool = false,

    fn toHubPortStatus(self: PortState) host_hub.HubPortStatus {
        var st: u16 = 0;
        if (self.connected) st |= 0x0001;
        if (self.enabled) st |= 0x0002;
        if (self.powered) st |= 0x0100;
        if (self.speed == .low) st |= 0x0200;
        if (self.speed == .high) st |= 0x0400;

        var ch: u16 = 0;
        if (self.c_connection) ch |= 0x0001;
        if (self.c_reset) ch |= 0x0010;
        return .{ .status_bits = st, .change_bits = ch };
    }
};

/// Virtual USB 2.0 external Hub class driver attached to a `WireBus`.
pub const VirtualHubDevice = struct {
    pub const max_ports: usize = wire_bus.WireBus.max_nodes - 1;

    bus: *wire_bus.WireBus,
    num_ports: u8,
    ep_intr: ch9.EndpointAddr = ch9.EndpointAddr.init(1, .in),
    ports: [max_ports]PortState = @splat(.{}),
    configured: bool = false,
    status_pkt: [2]u8 = @splat(0),

    pub fn init(bus: *wire_bus.WireBus, num_ports: u8) VirtualHubDevice {
        return .{
            .bus = bus,
            .num_ports = @min(num_ports, @as(u8, max_ports)),
        };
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
        if (port == 0 or port > self.num_ports) return error.InvalidArg;
        const node = try self.bus.downstreamNode(port);
        node.speed = speed;
        node.bus_enabled = false;
        const p = &self.ports[port - 1];
        p.connected = true;
        p.enabled = false;
        p.speed = speed;
        p.c_connection = true;
        self.notifyChanges(dcd);
    }

    /// Unplug the downstream device from 1-based hub port `port`.
    pub fn unplugPort(self: *VirtualHubDevice, dcd: Dcd, port: u8) UsbError!void {
        if (port == 0 or port > self.num_ports) return error.InvalidArg;
        const node = try self.bus.downstreamNode(port);
        node.bus_enabled = false;
        node.attached = false;
        const p = &self.ports[port - 1];
        p.connected = false;
        p.enabled = false;
        p.c_connection = true;
        self.notifyChanges(dcd);
    }

    fn notifyChanges(self: *VirtualHubDevice, dcd: Dcd) void {
        if (!self.configured) return;
        var bitmap: u16 = 0;
        for (0..self.num_ports) |i| {
            if (self.ports[i].c_connection or self.ports[i].c_reset) {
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

        // GET_DESCRIPTOR(HUB 0x29)
        if (setup.recipient() == .device and
            setup.b_request == @backingInt(ch9.StandardRequest.get_descriptor) and
            setup.descType() == .hub)
        {
            const hd = desc.HubDesc{ .num_ports = self.num_ports };
            const n = hd.encode(resp_buf) catch return .stall;
            return .{ .send_in = resp_buf[0..n] };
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
                        const node = self.bus.downstreamNode(port) catch return .stall;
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
                        const node = self.bus.downstreamNode(port) catch return .stall;
                        node.resetOnBus() catch return .stall;
                        p.enabled = true;
                        p.c_reset = true;
                        self.notifyChanges(dcd);
                        return .ack;
                    },
                    else => return .ack,
                }
            },
            .clear_feature => {
                const feat: host_hub.HubFeature = @fromBackingInt(@intCast(setup.w_value));
                switch (feat) {
                    .c_port_connection => p.c_connection = false,
                    .c_port_reset => p.c_reset = false,
                    .port_enable => {
                        p.enabled = false;
                        if (self.bus.downstreamNode(port)) |node| {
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

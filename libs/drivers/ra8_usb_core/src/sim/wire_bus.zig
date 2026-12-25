//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic zero-allocation in-memory USB 2.0 wire-loopback fabric.
//! Connects a `HostStack` (`Hcd`) to up to `max_nodes` `DeviceStack` (`Dcd`)
//! instances (root port + external virtual hub downstream ports) over exact
//! USB control, bulk, interrupt, and isochronous wire semantics.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const dcd_mod = @import("../hal/dcd.zig");
const hcd_mod = @import("../hal/hcd.zig");
const dev_stack = @import("../device/stack.zig");

const UsbError = ch9.UsbError;

const EpInState = struct {
    configured: bool = false,
    xfer_type: ch9.TransferType = .bulk,
    mps: u16 = 64,
    stalled: bool = false,
    pending: bool = false,
    buf: [512]u8 = @splat(0),
    len: usize = 0,
};

const EpOutState = struct {
    configured: bool = false,
    xfer_type: ch9.TransferType = .bulk,
    mps: u16 = 64,
    stalled: bool = false,
    dst: ?[]u8 = null,
};

const Ep0Status = enum {
    idle,
    sent_in,
    armed_out,
    acked,
    stalled,
};

/// Single device attachment slot on a `WireBus`, implementing `Dcd`.
pub const WireDeviceNode = struct {
    in_use: bool = false,
    attached: bool = false,
    /// Only enabled nodes respond to bus traffic at their current address.
    bus_enabled: bool = false,
    speed: ch9.Speed = .full,
    address: u7 = 0,
    pending_address: ?u7 = null,
    suspended: bool = false,
    remote_wakeup_signaled: bool = false,
    remote_wakeup_count: u32 = 0,
    stack: ?*dev_stack.DeviceStack = null,

    ep_in: [16]EpInState = @splat(.{}),
    ep_out: [16]EpOutState = @splat(.{}),

    ep0_in_buf: [512]u8 = @splat(0),
    ep0_in_len: usize = 0,
    ep0_out_dst: ?[]u8 = null,
    ep0_status: Ep0Status = .idle,

    pub fn dcd(self: *WireDeviceNode) dcd_mod.Dcd {
        return .{ .ptr = self, .vtable = &vtable };
    }

    pub fn bindStack(self: *WireDeviceNode, stack: *dev_stack.DeviceStack) void {
        self.stack = stack;
    }

    pub fn resetOnBus(self: *WireDeviceNode) UsbError!void {
        self.address = 0;
        self.pending_address = null;
        self.suspended = false;
        self.remote_wakeup_signaled = false;
        self.ep_in = @splat(.{});
        self.ep_out = @splat(.{});
        self.ep0_status = .idle;
        self.ep0_out_dst = null;
        self.bus_enabled = true;
        if (self.stack) |s| {
            try s.handleEvent(.{ .bus_reset = self.speed });
        }
    }

    /// Drive USB bus suspend signaling to this device node.
    pub fn suspendOnBus(self: *WireDeviceNode) UsbError!void {
        if (!self.attached) return error.Disconnected;
        self.suspended = true;
        self.remote_wakeup_signaled = false;
        if (self.stack) |s| {
            try s.handleEvent(.suspend_bus);
        }
    }

    /// Drive host-initiated USB bus resume signaling to this device node.
    pub fn resumeOnBus(self: *WireDeviceNode) UsbError!void {
        if (!self.attached) return error.Disconnected;
        self.suspended = false;
        if (self.stack) |s| {
            try s.handleEvent(.resume_bus);
        }
    }

    const vtable = dcd_mod.Dcd.VTable{
        .init = vtInit,
        .deinit = vtDeinit,
        .attach = vtAttach,
        .getSpeed = vtGetSpeed,
        .setAddress = vtSetAddress,
        .configureEndpoint = vtConfigureEndpoint,
        .unconfigureEndpoint = vtUnconfigureEndpoint,
        .stallEndpoint = vtStallEndpoint,
        .clearStall = vtClearStall,
        .isStalled = vtIsStalled,
        .queueIn = vtQueueIn,
        .queueOut = vtQueueOut,
        .ep0Send = vtEp0Send,
        .ep0Receive = vtEp0Receive,
        .ep0StatusAck = vtEp0StatusAck,
        .ep0Stall = vtEp0Stall,
        .remoteWakeup = vtRemoteWakeup,
        .pollEvent = vtPollEvent,
    };

    fn fromCtx(ctx: *anyopaque) *WireDeviceNode {
        return @ptrCast(@alignCast(ctx));
    }

    fn vtInit(ctx: *anyopaque) UsbError!void {
        const self = fromCtx(ctx);
        self.in_use = true;
    }

    fn vtDeinit(ctx: *anyopaque) void {
        const self = fromCtx(ctx);
        self.attached = false;
        self.bus_enabled = false;
        self.address = 0;
        self.ep_in = @splat(.{});
        self.ep_out = @splat(.{});
    }

    fn vtAttach(ctx: *anyopaque, attached: bool) UsbError!void {
        const self = fromCtx(ctx);
        self.attached = attached;
        if (!attached) self.bus_enabled = false;
    }

    fn vtGetSpeed(ctx: *anyopaque) ch9.Speed {
        return fromCtx(ctx).speed;
    }

    fn vtSetAddress(ctx: *anyopaque, address: u7) UsbError!void {
        const self = fromCtx(ctx);
        // Per USB 2.0 sec 9.4.6, new address takes effect after status stage completes.
        self.pending_address = address;
    }

    fn vtConfigureEndpoint(ctx: *anyopaque, cfg: ch9.EndpointConfig) UsbError!void {
        const self = fromCtx(ctx);
        const ep_num = cfg.addr.num();
        if (ep_num == 0) return error.InvalidArg;
        if (cfg.addr.isIn()) {
            self.ep_in[ep_num] = .{
                .configured = true,
                .xfer_type = cfg.xfer_type,
                .mps = cfg.max_packet_size,
            };
        } else {
            self.ep_out[ep_num] = .{
                .configured = true,
                .xfer_type = cfg.xfer_type,
                .mps = cfg.max_packet_size,
            };
        }
    }

    fn vtUnconfigureEndpoint(ctx: *anyopaque, addr: ch9.EndpointAddr) UsbError!void {
        const self = fromCtx(ctx);
        const ep_num = addr.num();
        if (addr.isIn()) {
            self.ep_in[ep_num] = .{};
        } else {
            self.ep_out[ep_num] = .{};
        }
    }

    fn vtStallEndpoint(ctx: *anyopaque, addr: ch9.EndpointAddr) UsbError!void {
        const self = fromCtx(ctx);
        const ep_num = addr.num();
        if (addr.isIn()) {
            self.ep_in[ep_num].stalled = true;
        } else {
            self.ep_out[ep_num].stalled = true;
        }
    }

    fn vtClearStall(ctx: *anyopaque, addr: ch9.EndpointAddr) UsbError!void {
        const self = fromCtx(ctx);
        const ep_num = addr.num();
        if (addr.isIn()) {
            self.ep_in[ep_num].stalled = false;
        } else {
            self.ep_out[ep_num].stalled = false;
        }
    }

    fn vtIsStalled(ctx: *anyopaque, addr: ch9.EndpointAddr) bool {
        const self = fromCtx(ctx);
        const ep_num = addr.num();
        return if (addr.isIn()) self.ep_in[ep_num].stalled else self.ep_out[ep_num].stalled;
    }

    fn vtQueueIn(ctx: *anyopaque, addr: ch9.EndpointAddr, data: []const u8) UsbError!void {
        const self = fromCtx(ctx);
        const ep = &self.ep_in[addr.num()];
        if (!ep.configured) return error.InvalidState;
        if (data.len > ep.buf.len) return error.BufferTooSmall;
        @memcpy(ep.buf[0..data.len], data);
        ep.len = data.len;
        ep.pending = true;
    }

    fn vtQueueOut(ctx: *anyopaque, addr: ch9.EndpointAddr, buf: []u8) UsbError!void {
        const self = fromCtx(ctx);
        const ep = &self.ep_out[addr.num()];
        if (!ep.configured) return error.InvalidState;
        ep.dst = buf;
    }

    fn vtEp0Send(ctx: *anyopaque, data: []const u8) UsbError!void {
        const self = fromCtx(ctx);
        if (data.len > self.ep0_in_buf.len) return error.BufferTooSmall;
        @memcpy(self.ep0_in_buf[0..data.len], data);
        self.ep0_in_len = data.len;
        self.ep0_status = .sent_in;
    }

    fn vtEp0Receive(ctx: *anyopaque, buf: []u8) UsbError!void {
        const self = fromCtx(ctx);
        self.ep0_out_dst = buf;
        self.ep0_status = .armed_out;
    }

    fn vtEp0StatusAck(ctx: *anyopaque) UsbError!void {
        const self = fromCtx(ctx);
        self.ep0_status = .acked;
    }

    fn vtEp0Stall(ctx: *anyopaque) UsbError!void {
        const self = fromCtx(ctx);
        self.ep0_status = .stalled;
    }

    fn vtRemoteWakeup(ctx: *anyopaque) UsbError!void {
        const self = fromCtx(ctx);
        if (!self.suspended) return error.InvalidState;
        self.suspended = false;
        self.remote_wakeup_signaled = true;
        self.remote_wakeup_count += 1;
        if (self.stack) |s| {
            try s.handleEvent(.resume_bus);
        }
    }
    fn vtPollEvent(_: *anyopaque) ?dcd_mod.DcdEvent {
        return null;
    }
};

/// Cumulative wire-level transfer telemetry collected by `WireBus`.
pub const BusStats = struct {
    control_xfers: u64 = 0,
    control_bytes: u64 = 0,
    bulk_out_xfers: u64 = 0,
    bulk_out_bytes: u64 = 0,
    bulk_in_xfers: u64 = 0,
    bulk_in_bytes: u64 = 0,
    intr_out_xfers: u64 = 0,
    intr_out_bytes: u64 = 0,
    intr_in_xfers: u64 = 0,
    intr_in_bytes: u64 = 0,
    iso_out_xfers: u64 = 0,
    iso_out_bytes: u64 = 0,
    iso_in_xfers: u64 = 0,
    iso_in_bytes: u64 = 0,
    stalls: u64 = 0,
    naks: u64 = 0,
    bus_resets: u64 = 0,

    pub fn totalBulkBytes(self: BusStats) u64 {
        return self.bulk_out_bytes + self.bulk_in_bytes;
    }

    pub fn totalIsoBytes(self: BusStats) u64 {
        return self.iso_out_bytes + self.iso_in_bytes;
    }
};

/// In-memory USB 2.0 loopback bus implementing `Hcd` and owning up to `max_nodes` device slots.
/// Slot 0 is the root port; slots 1..max_nodes-1 are downstream virtual hub ports.
pub const WireBus = struct {
    pub const max_nodes: usize = 12;

    nodes: [max_nodes]WireDeviceNode = @splat(.{}),
    root_powered: bool = false,
    root_active: bool = false,
    next_pipe_id: u8 = 1,
    stats: BusStats = .{},

    pub fn init() WireBus {
        return .{};
    }

    pub fn initInPlace(self: *WireBus) void {
        self.* = .{};
    }

    pub fn resetStats(self: *WireBus) void {
        self.stats = .{};
    }

    /// Suspend all attached bus nodes.
    pub fn suspendAll(self: *WireBus) UsbError!void {
        for (&self.nodes) |*node| {
            if (node.in_use and node.attached) {
                try node.suspendOnBus();
            }
        }
    }

    /// Resume all attached bus nodes.
    pub fn resumeAll(self: *WireBus) UsbError!void {
        for (&self.nodes) |*node| {
            if (node.in_use and node.attached and node.suspended) {
                try node.resumeOnBus();
            }
        }
    }

    pub fn hcd(self: *WireBus) hcd_mod.Hcd {
        return .{ .ptr = self, .vtable = &vtable };
    }

    pub fn rootNode(self: *WireBus) *WireDeviceNode {
        return &self.nodes[0];
    }

    pub fn downstreamNode(self: *WireBus, port_1based: u8) UsbError!*WireDeviceNode {
        if (port_1based == 0 or port_1based >= max_nodes) return error.InvalidArg;
        return &self.nodes[port_1based];
    }

    fn findActiveNodeByAddr(self: *WireBus, addr: u7) ?*WireDeviceNode {
        for (&self.nodes) |*node| {
            if (node.in_use and node.attached and node.bus_enabled and node.address == addr) {
                return node;
            }
        }
        return null;
    }

    const vtable = hcd_mod.Hcd.VTable{
        .init = vtInit,
        .deinit = vtDeinit,
        .portPower = vtPortPower,
        .portReset = vtPortReset,
        .portStatus = vtPortStatus,
        .setBusActive = vtSetBusActive,
        .openPipe = vtOpenPipe,
        .closePipe = vtClosePipe,
        .controlTransfer = vtControlTransfer,
        .bulkOut = vtBulkOut,
        .bulkIn = vtBulkIn,
        .interruptOut = vtIntrOut,
        .interruptIn = vtIntrIn,
        .isoOut = vtIsoOut,
        .isoIn = vtIsoIn,
        .clearPipeHalt = vtClearPipeHalt,
    };

    fn fromCtx(ctx: *anyopaque) *WireBus {
        return @ptrCast(@alignCast(ctx));
    }

    fn vtInit(_: *anyopaque) UsbError!void {}

    fn vtDeinit(ctx: *anyopaque) void {
        const self = fromCtx(ctx);
        self.root_powered = false;
        self.root_active = false;
    }

    fn vtPortPower(ctx: *anyopaque, on: bool) UsbError!void {
        fromCtx(ctx).root_powered = on;
    }

    fn vtPortReset(ctx: *anyopaque) UsbError!void {
        const self = fromCtx(ctx);
        const root = &self.nodes[0];
        if (!root.in_use or !root.attached) return error.Disconnected;
        self.stats.bus_resets += 1;
        try root.resetOnBus();
    }

    fn vtPortStatus(ctx: *anyopaque) hcd_mod.RootPortStatus {
        const self = fromCtx(ctx);
        const root = &self.nodes[0];
        const conn = root.in_use and root.attached;
        return .{
            .connected = conn,
            .enabled = conn and root.bus_enabled and self.root_active,
            .powered = self.root_powered,
            .speed = root.speed,
        };
    }

    fn vtSetBusActive(ctx: *anyopaque, active: bool) UsbError!void {
        fromCtx(ctx).root_active = active;
    }

    fn vtOpenPipe(ctx: *anyopaque, cfg: hcd_mod.PipeConfig) UsbError!hcd_mod.PipeHandle {
        const self = fromCtx(ctx);
        const id = self.next_pipe_id;
        self.next_pipe_id +%= 1;
        if (self.next_pipe_id == 0) self.next_pipe_id = 1;
        return .{
            .id = id,
            .dev_addr = cfg.dev_addr,
            .ep_addr = cfg.ep_addr,
            .xfer_type = cfg.xfer_type,
            .max_packet_size = cfg.max_packet_size,
            .interval = cfg.interval,
        };
    }

    fn vtClosePipe(_: *anyopaque, _: hcd_mod.PipeHandle) void {}

    fn vtControlTransfer(
        ctx: *anyopaque,
        dev_addr: u7,
        _: u16,
        setup: ch9.SetupPacket,
        data_out: []const u8,
        data_in: []u8,
    ) UsbError!usize {
        const self = fromCtx(ctx);
        const node = self.findActiveNodeByAddr(dev_addr) orelse return error.Disconnected;
        const stack = node.stack orelse return error.Disconnected;

        node.ep0_status = .idle;
        node.ep0_out_dst = null;
        node.ep0_in_len = 0;

        self.stats.control_xfers += 1;
        try stack.handleEvent(.{ .setup = setup });

        if (node.ep0_status == .stalled) {
            self.stats.stalls += 1;
            return error.Stalled;
        }

        if (setup.direction() == .out and setup.w_length > 0) {
            if (node.ep0_status != .armed_out) {
                self.stats.stalls += 1;
                return error.Stalled;
            }
            const dst = node.ep0_out_dst orelse {
                self.stats.stalls += 1;
                return error.Stalled;
            };
            const copy_len = @min(data_out.len, dst.len);
            @memcpy(dst[0..copy_len], data_out[0..copy_len]);
            node.ep0_out_dst = null;
            node.ep0_status = .idle;
            try stack.handleEvent(.{ .xfer_complete = .{
                .ep_addr = ch9.EndpointAddr.init(0, .out),
                .status = .ok,
                .bytes_transferred = copy_len,
            } });
            if (node.ep0_status == .stalled) {
                self.stats.stalls += 1;
                return error.Stalled;
            }
            if (node.ep0_status != .acked) return error.ProtocolError;
            self.stats.control_bytes += copy_len;
            return copy_len;
        }

        if (setup.direction() == .in and setup.w_length > 0) {
            if (node.ep0_status != .sent_in) return error.ProtocolError;
            const copy_len = @min(node.ep0_in_len, data_in.len);
            @memcpy(data_in[0..copy_len], node.ep0_in_buf[0..copy_len]);
            try stack.handleEvent(.{ .xfer_complete = .{
                .ep_addr = ch9.EndpointAddr.init(0, .in),
                .status = .ok,
                .bytes_transferred = copy_len,
            } });
            self.stats.control_bytes += copy_len;
            return copy_len;
        }

        // No-data control transfer status stage.
        if (node.ep0_status != .acked) return error.ProtocolError;
        if (node.pending_address) |new_addr| {
            node.address = new_addr;
            node.pending_address = null;
        }
        return 0;
    }

    fn vtBulkOut(ctx: *anyopaque, pipe: hcd_mod.PipeHandle, data: []const u8) UsbError!usize {
        const self = fromCtx(ctx);
        const n = try self.doDataOut(pipe, data);
        self.stats.bulk_out_xfers += 1;
        self.stats.bulk_out_bytes += n;
        return n;
    }

    fn vtBulkIn(ctx: *anyopaque, pipe: hcd_mod.PipeHandle, buf: []u8) UsbError!usize {
        const self = fromCtx(ctx);
        const n = try self.doDataIn(pipe, buf);
        self.stats.bulk_in_xfers += 1;
        self.stats.bulk_in_bytes += n;
        return n;
    }

    fn vtIntrOut(ctx: *anyopaque, pipe: hcd_mod.PipeHandle, data: []const u8) UsbError!usize {
        const self = fromCtx(ctx);
        const n = try self.doDataOut(pipe, data);
        self.stats.intr_out_xfers += 1;
        self.stats.intr_out_bytes += n;
        return n;
    }

    fn vtIntrIn(ctx: *anyopaque, pipe: hcd_mod.PipeHandle, buf: []u8) UsbError!usize {
        const self = fromCtx(ctx);
        const n = try self.doDataIn(pipe, buf);
        self.stats.intr_in_xfers += 1;
        self.stats.intr_in_bytes += n;
        return n;
    }

    fn vtIsoOut(ctx: *anyopaque, pipe: hcd_mod.PipeHandle, data: []const u8) UsbError!usize {
        const self = fromCtx(ctx);
        const n = try self.doDataOut(pipe, data);
        self.stats.iso_out_xfers += 1;
        self.stats.iso_out_bytes += n;
        return n;
    }

    fn vtIsoIn(ctx: *anyopaque, pipe: hcd_mod.PipeHandle, buf: []u8) UsbError!usize {
        const self = fromCtx(ctx);
        const n = try self.doDataIn(pipe, buf);
        self.stats.iso_in_xfers += 1;
        self.stats.iso_in_bytes += n;
        return n;
    }

    fn doDataOut(self: *WireBus, pipe: hcd_mod.PipeHandle, data: []const u8) UsbError!usize {
        const node = self.findActiveNodeByAddr(pipe.dev_addr) orelse return error.Disconnected;
        const stack = node.stack orelse return error.Disconnected;
        const ep = &node.ep_out[pipe.ep_addr.num()];
        if (!ep.configured) return error.InvalidState;
        if (ep.stalled) {
            self.stats.stalls += 1;
            return error.Stalled;
        }
        const dst = ep.dst orelse {
            self.stats.naks += 1;
            return error.Nak;
        };
        const copy_len = @min(data.len, dst.len);
        @memcpy(dst[0..copy_len], data[0..copy_len]);
        ep.dst = null;
        try stack.handleEvent(.{ .xfer_complete = .{
            .ep_addr = pipe.ep_addr,
            .status = .ok,
            .bytes_transferred = copy_len,
        } });
        return copy_len;
    }

    fn doDataIn(self: *WireBus, pipe: hcd_mod.PipeHandle, buf: []u8) UsbError!usize {
        const node = self.findActiveNodeByAddr(pipe.dev_addr) orelse return error.Disconnected;
        const stack = node.stack orelse return error.Disconnected;
        const ep = &node.ep_in[pipe.ep_addr.num()];
        if (!ep.configured) return error.InvalidState;
        if (ep.stalled) {
            self.stats.stalls += 1;
            return error.Stalled;
        }
        if (!ep.pending) {
            self.stats.naks += 1;
            return error.Nak;
        }
        const copy_len = @min(ep.len, buf.len);
        @memcpy(buf[0..copy_len], ep.buf[0..copy_len]);
        ep.pending = false;
        ep.len = 0;
        try stack.handleEvent(.{ .xfer_complete = .{
            .ep_addr = pipe.ep_addr,
            .status = .ok,
            .bytes_transferred = copy_len,
        } });
        return copy_len;
    }

    fn vtClearPipeHalt(_: *anyopaque, _: hcd_mod.PipeHandle) UsbError!void {}
};

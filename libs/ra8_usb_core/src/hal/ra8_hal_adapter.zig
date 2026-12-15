//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Adapter bridging `ra8_usb_core` (`Dcd` and `Hcd` traits) to the Ring-3
//! Renesas RA8D2 `ra8_hal` USB driver (`ra8_usb_device.h` / `ra8_usb_host.h`).
//!
//! Uses an injectable `Ra8HalOps` vtable so both on-target `ra8_usb_*` link-time
//! C ABI bindings and host unit tests share the exact same pipe allocation and
//! status mapping logic with zero heap allocation.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const dcd_mod = @import("dcd.zig");
const hcd_mod = @import("hcd.zig");

pub const UsbError = ch9.UsbError;

/// Matches `ra8_usb_speed_t` in `libs/ra8_hal/inc/ra8_usb_device.h`.
pub const Ra8Speed = enum(u8) {
    fs = 0,
    hs = 1,
};

/// Matches `ra8_usb_ep_dir_t` in `libs/ra8_hal/inc/ra8_usb_device.h`.
pub const Ra8EpDir = enum(u8) {
    out = 0,
    in = 1,
};

/// Matches `ra8_usb_ep_type_t` in `libs/ra8_hal/inc/ra8_usb_device.h`.
pub const Ra8EpType = enum(u8) {
    bulk = 0,
    intr = 1,
    iso = 2,
};

/// Matches `ra8_usb_setup_t` C ABI layout.
pub const Ra8Setup = extern struct {
    bm_request_type: u8,
    b_request: u8,
    w_value: u16,
    w_index: u16,
    w_length: u16,

    pub fn toCh9(self: Ra8Setup) ch9.SetupPacket {
        return .{
            .bm_request_type = self.bm_request_type,
            .b_request = self.b_request,
            .w_value = self.w_value,
            .w_index = self.w_index,
            .w_length = self.w_length,
        };
    }

    pub fn fromCh9(s: ch9.SetupPacket) Ra8Setup {
        return .{
            .bm_request_type = s.bm_request_type,
            .b_request = s.b_request,
            .w_value = s.w_value,
            .w_index = s.w_index,
            .w_length = s.w_length,
        };
    }
};

/// Matches `ra8_err_t` status conventions (0 = ok, negative = error).
pub const Ra8Err = i32;
pub const ra8_ok: Ra8Err = 0;

/// Injectable operations table matching `ra8_usb_device.h` & `ra8_usb_host.h`.
pub const Ra8HalOps = struct {
    device_init: *const fn (speed: Ra8Speed) callconv(.c) Ra8Err,
    device_deinit: *const fn (speed: Ra8Speed) callconv(.c) Ra8Err,
    device_attach: *const fn (speed: Ra8Speed, attached: bool) callconv(.c) Ra8Err,
    set_address: *const fn (speed: Ra8Speed, addr: u8) callconv(.c) Ra8Err,
    configure_endpoint: *const fn (
        speed: Ra8Speed,
        pipe_num: u8,
        ep_num: u8,
        dir: Ra8EpDir,
        ep_type: Ra8EpType,
        mps: u16,
    ) callconv(.c) Ra8Err,
    stall_endpoint: *const fn (speed: Ra8Speed, pipe_num: u8) callconv(.c) Ra8Err,
    queue_in: *const fn (speed: Ra8Speed, pipe_num: u8, data: [*]const u8, len: u16) callconv(.c) Ra8Err,
    queue_out: *const fn (speed: Ra8Speed, pipe_num: u8, buf: [*]u8, cap: u16, out_rx: *u16) callconv(.c) Ra8Err,
    control_response: *const fn (speed: Ra8Speed, accept: bool) callconv(.c) Ra8Err,
    dcp_in_data: *const fn (speed: Ra8Speed, data: [*]const u8, len: u16) callconv(.c) Ra8Err,
    dcp_out_arm: *const fn (speed: Ra8Speed) callconv(.c) Ra8Err,
    dcp_out_read: *const fn (speed: Ra8Speed, buf: [*]u8, cap: u16, out_rx: *u16) callconv(.c) Ra8Err,

    host_init: *const fn (speed: Ra8Speed) callconv(.c) Ra8Err,
    host_deinit: *const fn (speed: Ra8Speed) callconv(.c) Ra8Err,
    host_bus_reset: *const fn (speed: Ra8Speed, assert_reset: bool) callconv(.c) Ra8Err,
    host_set_uact: *const fn (speed: Ra8Speed, enable: bool) callconv(.c) Ra8Err,
    host_line_state: *const fn (speed: Ra8Speed) callconv(.c) u16,
    host_set_target: *const fn (speed: Ra8Speed, dev_addr: u8) callconv(.c) Ra8Err,
    host_control_xfer: *const fn (
        speed: Ra8Speed,
        setup: *const Ra8Setup,
        buf: ?[*]u8,
        len: u16,
        out_actual: *u16,
    ) callconv(.c) Ra8Err,
    host_pipe_setup: *const fn (
        speed: Ra8Speed,
        pipe_num: u8,
        ep_num: u8,
        dir: Ra8EpDir,
        mps: u16,
    ) callconv(.c) Ra8Err,
    host_bulk_out: *const fn (speed: Ra8Speed, pipe_num: u8, data: [*]const u8, len: u16) callconv(.c) Ra8Err,
    host_bulk_in: *const fn (speed: Ra8Speed, pipe_num: u8, buf: [*]u8, cap: u16, out_rx: *u16) callconv(.c) Ra8Err,
};

fn mapErr(rc: Ra8Err) UsbError!void {
    if (rc == ra8_ok) return;
    return error.IoError;
}

fn mapEpType(t: ch9.TransferType) UsbError!Ra8EpType {
    return switch (t) {
        .bulk => .bulk,
        .interrupt => .intr,
        .isochronous => .iso,
        .control => error.InvalidArg,
    };
}

/// Pipe allocation rules per Renesas RA8D2 USBFS/USBHS hardware:
/// PIPE1..PIPE2 = Isochronous / Bulk, PIPE1..PIPE5 = Bulk, PIPE6..PIPE9 = Interrupt.
const PipeSlot = struct {
    in_use: bool = false,
    ep_addr: ch9.EndpointAddr = .{ .raw = 0 },
    xfer_type: ch9.TransferType = .bulk,
    stalled: bool = false,
    mps: u16 = 0,
};

/// `Dcd` implementation backed by `ra8_hal` `Ra8HalOps`.
pub const Ra8DcdAdapter = struct {
    speed: Ra8Speed,
    ops: *const Ra8HalOps,
    pipes: [10]PipeSlot = @splat(.{}),
    events: [16]dcd_mod.DcdEvent = undefined,
    ev_head: usize = 0,
    ev_tail: usize = 0,
    ev_count: usize = 0,

    pub fn init(speed: Ra8Speed, ops: *const Ra8HalOps) Ra8DcdAdapter {
        return .{ .speed = speed, .ops = ops };
    }

    pub fn pushEvent(self: *Ra8DcdAdapter, ev: dcd_mod.DcdEvent) bool {
        if (self.ev_count >= self.events.len) return false;
        self.events[self.ev_tail] = ev;
        self.ev_tail = (self.ev_tail + 1) % self.events.len;
        self.ev_count += 1;
        return true;
    }

    fn allocPipe(self: *Ra8DcdAdapter, cfg: ch9.EndpointConfig) UsbError!u8 {
        const range: struct { lo: u8, hi: u8 } = switch (cfg.xfer_type) {
            .isochronous => .{ .lo = 1, .hi = 2 },
            .bulk => .{ .lo = 1, .hi = 5 },
            .interrupt => .{ .lo = 6, .hi = 9 },
            .control => return error.InvalidArg,
        };
        var p: u8 = range.lo;
        while (p <= range.hi) : (p += 1) {
            if (self.pipes[p].in_use and self.pipes[p].ep_addr.raw == cfg.addr.raw) {
                return p;
            }
        }
        p = range.lo;
        while (p <= range.hi) : (p += 1) {
            if (!self.pipes[p].in_use) {
                self.pipes[p] = .{
                    .in_use = true,
                    .ep_addr = cfg.addr,
                    .xfer_type = cfg.xfer_type,
                    .stalled = false,
                    .mps = cfg.max_packet_size,
                };
                return p;
            }
        }
        return error.NoResources;
    }

    fn findPipe(self: *const Ra8DcdAdapter, addr: ch9.EndpointAddr) ?u8 {
        for (1..10) |i| {
            if (self.pipes[i].in_use and self.pipes[i].ep_addr.raw == addr.raw) {
                return @intCast(i);
            }
        }
        return null;
    }

    pub fn dcd(self: *Ra8DcdAdapter) dcd_mod.Dcd {
        return .{ .ptr = self, .vtable = &vtable };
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

    fn fromCtx(ctx: *anyopaque) *Ra8DcdAdapter {
        return @ptrCast(@alignCast(ctx));
    }

    fn vtInit(ctx: *anyopaque) UsbError!void {
        const self = fromCtx(ctx);
        try mapErr(self.ops.device_init(self.speed));
    }

    fn vtDeinit(ctx: *anyopaque) void {
        const self = fromCtx(ctx);
        _ = self.ops.device_deinit(self.speed);
        self.pipes = @splat(.{});
    }

    fn vtAttach(ctx: *anyopaque, attached: bool) UsbError!void {
        const self = fromCtx(ctx);
        try mapErr(self.ops.device_attach(self.speed, attached));
    }

    fn vtGetSpeed(ctx: *anyopaque) ch9.Speed {
        const self = fromCtx(ctx);
        return if (self.speed == .hs) .high else .full;
    }

    fn vtSetAddress(ctx: *anyopaque, address: u7) UsbError!void {
        const self = fromCtx(ctx);
        try mapErr(self.ops.set_address(self.speed, address));
    }

    fn vtConfigureEndpoint(ctx: *anyopaque, cfg: ch9.EndpointConfig) UsbError!void {
        const self = fromCtx(ctx);
        const pipe = try self.allocPipe(cfg);
        const dir: Ra8EpDir = if (cfg.addr.isIn()) .in else .out;
        const ep_type = try mapEpType(cfg.xfer_type);
        try mapErr(self.ops.configure_endpoint(
            self.speed,
            pipe,
            cfg.addr.num(),
            dir,
            ep_type,
            cfg.max_packet_size,
        ));
    }

    fn vtUnconfigureEndpoint(ctx: *anyopaque, addr: ch9.EndpointAddr) UsbError!void {
        const self = fromCtx(ctx);
        const pipe = self.findPipe(addr) orelse return error.NotFound;
        self.pipes[pipe] = .{};
    }

    fn vtStallEndpoint(ctx: *anyopaque, addr: ch9.EndpointAddr) UsbError!void {
        const self = fromCtx(ctx);
        const pipe = self.findPipe(addr) orelse return error.NotFound;
        try mapErr(self.ops.stall_endpoint(self.speed, pipe));
        self.pipes[pipe].stalled = true;
    }

    fn vtClearStall(ctx: *anyopaque, addr: ch9.EndpointAddr) UsbError!void {
        const self = fromCtx(ctx);
        const pipe = self.findPipe(addr) orelse return error.NotFound;
        self.pipes[pipe].stalled = false;
        const dir: Ra8EpDir = if (addr.isIn()) .in else .out;
        const ep_type = try mapEpType(self.pipes[pipe].xfer_type);
        try mapErr(self.ops.configure_endpoint(
            self.speed,
            pipe,
            addr.num(),
            dir,
            ep_type,
            self.pipes[pipe].mps,
        ));
    }

    fn vtIsStalled(ctx: *anyopaque, addr: ch9.EndpointAddr) bool {
        const self = fromCtx(ctx);
        const pipe = self.findPipe(addr) orelse return false;
        return self.pipes[pipe].stalled;
    }

    fn vtQueueIn(ctx: *anyopaque, addr: ch9.EndpointAddr, data: []const u8) UsbError!void {
        const self = fromCtx(ctx);
        const pipe = self.findPipe(addr) orelse return error.NotFound;
        if (data.len > std.math.maxInt(u16)) return error.InvalidArg;
        try mapErr(self.ops.queue_in(self.speed, pipe, data.ptr, @intCast(data.len)));
        _ = self.pushEvent(.{ .xfer_complete = .{
            .ep_addr = addr,
            .status = .ok,
            .bytes_transferred = data.len,
        } });
    }

    fn vtQueueOut(ctx: *anyopaque, addr: ch9.EndpointAddr, buf: []u8) UsbError!void {
        const self = fromCtx(ctx);
        const pipe = self.findPipe(addr) orelse return error.NotFound;
        if (buf.len > std.math.maxInt(u16)) return error.InvalidArg;
        var rx: u16 = 0;
        try mapErr(self.ops.queue_out(self.speed, pipe, buf.ptr, @intCast(buf.len), &rx));
        _ = self.pushEvent(.{ .xfer_complete = .{
            .ep_addr = addr,
            .status = .ok,
            .bytes_transferred = rx,
        } });
    }

    fn vtEp0Send(ctx: *anyopaque, data: []const u8) UsbError!void {
        const self = fromCtx(ctx);
        if (data.len > std.math.maxInt(u16)) return error.InvalidArg;
        try mapErr(self.ops.dcp_in_data(self.speed, data.ptr, @intCast(data.len)));
    }

    fn vtEp0Receive(ctx: *anyopaque, buf: []u8) UsbError!void {
        const self = fromCtx(ctx);
        if (buf.len > std.math.maxInt(u16)) return error.InvalidArg;
        try mapErr(self.ops.dcp_out_arm(self.speed));
        var rx: u16 = 0;
        try mapErr(self.ops.dcp_out_read(self.speed, buf.ptr, @intCast(buf.len), &rx));
        _ = self.pushEvent(.{ .xfer_complete = .{
            .ep_addr = ch9.EndpointAddr.init(0, .out),
            .status = .ok,
            .bytes_transferred = rx,
        } });
    }

    fn vtEp0StatusAck(ctx: *anyopaque) UsbError!void {
        const self = fromCtx(ctx);
        try mapErr(self.ops.control_response(self.speed, true));
    }

    fn vtEp0Stall(ctx: *anyopaque) UsbError!void {
        const self = fromCtx(ctx);
        try mapErr(self.ops.control_response(self.speed, false));
    }

    fn vtRemoteWakeup(_: *anyopaque) UsbError!void {
        return;
    }

    fn vtPollEvent(ctx: *anyopaque) ?dcd_mod.DcdEvent {
        const self = fromCtx(ctx);
        if (self.ev_count == 0) return null;
        const ev = self.events[self.ev_head];
        self.ev_head = (self.ev_head + 1) % self.events.len;
        self.ev_count -= 1;
        return ev;
    }
};

/// `Hcd` implementation backed by `ra8_hal` `Ra8HalOps`.
pub const Ra8HcdAdapter = struct {
    speed: Ra8Speed,
    ops: *const Ra8HalOps,
    powered: bool = false,
    enabled: bool = false,
    pipes: [10]bool = @splat(false),

    pub fn init(speed: Ra8Speed, ops: *const Ra8HalOps) Ra8HcdAdapter {
        return .{ .speed = speed, .ops = ops };
    }

    pub fn hcd(self: *Ra8HcdAdapter) hcd_mod.Hcd {
        return .{ .ptr = self, .vtable = &vtable };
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
        .interruptOut = vtBulkOut,
        .interruptIn = vtBulkIn,
        .isoOut = vtBulkOut,
        .isoIn = vtBulkIn,
        .clearPipeHalt = vtClearPipeHalt,
    };

    fn fromCtx(ctx: *anyopaque) *Ra8HcdAdapter {
        return @ptrCast(@alignCast(ctx));
    }

    fn vtInit(ctx: *anyopaque) UsbError!void {
        const self = fromCtx(ctx);
        try mapErr(self.ops.host_init(self.speed));
    }

    fn vtDeinit(ctx: *anyopaque) void {
        const self = fromCtx(ctx);
        _ = self.ops.host_deinit(self.speed);
        self.powered = false;
        self.enabled = false;
        self.pipes = @splat(false);
    }

    fn vtPortPower(ctx: *anyopaque, on: bool) UsbError!void {
        const self = fromCtx(ctx);
        self.powered = on;
    }

    fn vtPortReset(ctx: *anyopaque) UsbError!void {
        const self = fromCtx(ctx);
        try mapErr(self.ops.host_bus_reset(self.speed, true));
        try mapErr(self.ops.host_bus_reset(self.speed, false));
        try mapErr(self.ops.host_set_uact(self.speed, true));
        self.enabled = true;
    }

    fn vtPortStatus(ctx: *anyopaque) hcd_mod.RootPortStatus {
        const self = fromCtx(ctx);
        const lnst = self.ops.host_line_state(self.speed) & 0x03;
        return .{
            .connected = lnst != 0,
            .enabled = self.enabled and lnst != 0,
            .powered = self.powered,
            .speed = if (lnst == 0x02) .low else if (self.speed == .hs) .high else .full,
        };
    }

    fn vtSetBusActive(ctx: *anyopaque, active: bool) UsbError!void {
        const self = fromCtx(ctx);
        try mapErr(self.ops.host_set_uact(self.speed, active));
        self.enabled = active;
    }

    fn vtOpenPipe(ctx: *anyopaque, cfg: hcd_mod.PipeConfig) UsbError!hcd_mod.PipeHandle {
        const self = fromCtx(ctx);
        const lo: u8 = if (cfg.xfer_type == .interrupt) 6 else 1;
        const hi: u8 = if (cfg.xfer_type == .interrupt) 9 else 5;
        var p: u8 = lo;
        while (p <= hi) : (p += 1) {
            if (!self.pipes[p]) {
                try mapErr(self.ops.host_set_target(self.speed, cfg.dev_addr));
                const dir: Ra8EpDir = if (cfg.ep_addr.isIn()) .in else .out;
                try mapErr(self.ops.host_pipe_setup(self.speed, p, cfg.ep_addr.num(), dir, cfg.max_packet_size));
                self.pipes[p] = true;
                return .{
                    .id = p,
                    .dev_addr = cfg.dev_addr,
                    .ep_addr = cfg.ep_addr,
                    .xfer_type = cfg.xfer_type,
                    .max_packet_size = cfg.max_packet_size,
                    .interval = cfg.interval,
                };
            }
        }
        return error.NoResources;
    }

    fn vtClosePipe(ctx: *anyopaque, pipe: hcd_mod.PipeHandle) void {
        const self = fromCtx(ctx);
        if (pipe.id < self.pipes.len) self.pipes[pipe.id] = false;
    }

    fn vtControlTransfer(
        ctx: *anyopaque,
        dev_addr: u7,
        _: u16,
        setup: ch9.SetupPacket,
        data_out: []const u8,
        data_in: []u8,
    ) UsbError!usize {
        const self = fromCtx(ctx);
        try mapErr(self.ops.host_set_target(self.speed, dev_addr));
        const raw_setup = Ra8Setup.fromCh9(setup);
        var actual: u16 = 0;
        if (setup.direction() == .in and setup.w_length > 0) {
            const cap: u16 = @intCast(@min(data_in.len, setup.w_length));
            try mapErr(self.ops.host_control_xfer(self.speed, &raw_setup, data_in.ptr, cap, &actual));
            return actual;
        }
        if (data_out.len > 0) {
            // Host HAL takes mutable buffer pointer for both directions.
            try mapErr(self.ops.host_control_xfer(
                self.speed,
                &raw_setup,
                @constCast(data_out.ptr),
                @intCast(data_out.len),
                &actual,
            ));
            return actual;
        }
        try mapErr(self.ops.host_control_xfer(self.speed, &raw_setup, null, 0, &actual));
        return 0;
    }

    fn vtBulkOut(ctx: *anyopaque, pipe: hcd_mod.PipeHandle, data: []const u8) UsbError!usize {
        const self = fromCtx(ctx);
        if (data.len > std.math.maxInt(u16)) return error.InvalidArg;
        try mapErr(self.ops.host_set_target(self.speed, pipe.dev_addr));
        try mapErr(self.ops.host_bulk_out(self.speed, pipe.id, data.ptr, @intCast(data.len)));
        return data.len;
    }

    fn vtBulkIn(ctx: *anyopaque, pipe: hcd_mod.PipeHandle, buf: []u8) UsbError!usize {
        const self = fromCtx(ctx);
        if (buf.len > std.math.maxInt(u16)) return error.InvalidArg;
        try mapErr(self.ops.host_set_target(self.speed, pipe.dev_addr));
        var rx: u16 = 0;
        try mapErr(self.ops.host_bulk_in(self.speed, pipe.id, buf.ptr, @intCast(buf.len), &rx));
        return rx;
    }

    fn vtClearPipeHalt(ctx: *anyopaque, pipe: hcd_mod.PipeHandle) UsbError!void {
        const self = fromCtx(ctx);
        try mapErr(self.ops.host_set_target(self.speed, pipe.dev_addr));
        const dir: Ra8EpDir = if (pipe.ep_addr.isIn()) .in else .out;
        try mapErr(self.ops.host_pipe_setup(
            self.speed,
            pipe.id,
            pipe.ep_addr.num(),
            dir,
            pipe.max_packet_size,
        ));
    }
};

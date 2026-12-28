//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Adapter bridging `ra8_usb_core` (`Dcd` and `Hcd` traits) to the Ring-3
//! Renesas RA8D2 `ra8_hal` USB driver (`ra8_hal.usb`).
//!
//! Uses an injectable `Ra8HalOps` vtable so both on-target `ra8_usb_*` link-time
//! C ABI bindings and host unit tests share the exact same pipe allocation and
//! status mapping logic with zero heap allocation.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const dcd_mod = @import("dcd.zig");
const hcd_mod = @import("hcd.zig");

const UsbError = ch9.UsbError;

/// USB bus speed enum matching `ra8_usb_speed_t`.
pub const Ra8Speed = enum(u8) {
    fs = 0,
    hs = 1,
};

/// USB endpoint direction enum matching `ra8_usb_ep_dir_t`.
pub const Ra8EpDir = enum(u8) {
    out = 0,
    in = 1,
};

/// USB endpoint transfer type enum matching `ra8_usb_ep_type_t`.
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

/// Injectable operations table matching `ra8_hal.usb`.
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

    fn selectPipe(self: *const Ra8DcdAdapter, cfg: ch9.EndpointConfig) UsbError!u8 {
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
        const pipe = try self.selectPipe(cfg);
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
        self.pipes[pipe] = .{
            .in_use = true,
            .ep_addr = cfg.addr,
            .xfer_type = cfg.xfer_type,
            .stalled = false,
            .mps = cfg.max_packet_size,
        };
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
        self.pipes[pipe].stalled = false;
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
        if (rx > buf.len) return error.IoError;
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
        if (rx > buf.len) return error.IoError;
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

    fn validatePipe(self: *const Ra8HcdAdapter, id: u8) UsbError!void {
        if (id == 0 or id >= self.pipes.len or !self.pipes[id]) return error.InvalidArg;
    }

    fn vtOpenPipe(ctx: *anyopaque, cfg: hcd_mod.PipeConfig) UsbError!hcd_mod.PipeHandle {
        const self = fromCtx(ctx);
        const range: struct { lo: u8, hi: u8 } = switch (cfg.xfer_type) {
            .isochronous => .{ .lo = 1, .hi = 2 },
            .bulk => .{ .lo = 1, .hi = 5 },
            .interrupt => .{ .lo = 6, .hi = 9 },
            .control => return error.InvalidArg,
        };
        var p: u8 = range.lo;
        while (p <= range.hi) : (p += 1) {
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
            if (actual > cap) return error.IoError;
            return actual;
        }
        if (data_out.len > 0) {
            if (data_out.len > std.math.maxInt(u16)) return error.InvalidArg;
            // Host HAL takes mutable buffer pointer for both directions.
            try mapErr(self.ops.host_control_xfer(
                self.speed,
                &raw_setup,
                @constCast(data_out.ptr),
                @intCast(data_out.len),
                &actual,
            ));
            if (actual > data_out.len) return error.IoError;
            return actual;
        }
        try mapErr(self.ops.host_control_xfer(self.speed, &raw_setup, null, 0, &actual));
        return 0;
    }

    fn vtBulkOut(ctx: *anyopaque, pipe: hcd_mod.PipeHandle, data: []const u8) UsbError!usize {
        const self = fromCtx(ctx);
        try self.validatePipe(pipe.id);
        if (data.len > std.math.maxInt(u16)) return error.InvalidArg;
        try mapErr(self.ops.host_set_target(self.speed, pipe.dev_addr));
        try mapErr(self.ops.host_bulk_out(self.speed, pipe.id, data.ptr, @intCast(data.len)));
        return data.len;
    }

    fn vtBulkIn(ctx: *anyopaque, pipe: hcd_mod.PipeHandle, buf: []u8) UsbError!usize {
        const self = fromCtx(ctx);
        try self.validatePipe(pipe.id);
        if (buf.len > std.math.maxInt(u16)) return error.InvalidArg;
        try mapErr(self.ops.host_set_target(self.speed, pipe.dev_addr));
        var rx: u16 = 0;
        try mapErr(self.ops.host_bulk_in(self.speed, pipe.id, buf.ptr, @intCast(buf.len), &rx));
        if (rx > buf.len) return error.IoError;
        return rx;
    }

    fn vtClearPipeHalt(ctx: *anyopaque, pipe: hcd_mod.PipeHandle) UsbError!void {
        const self = fromCtx(ctx);
        try self.validatePipe(pipe.id);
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

const MockState = struct {
    dev_inited: bool = false,
    attached: bool = false,
    last_addr: u8 = 0,
    last_pipe: u8 = 0,
    last_ep_type: Ra8EpType = .bulk,
    stalled_pipe: u8 = 0,
    host_inited: bool = false,
    uact: bool = false,
    reset_pulses: u32 = 0,
    line_state: u16 = 0x01, // J-state (full-speed connected)
    fail_next: bool = false,
};

var mock_state: MockState = .{};

fn okOrFail() Ra8Err {
    if (mock_state.fail_next) {
        mock_state.fail_next = false;
        return -1;
    }
    return ra8_ok;
}

fn mockDevInit(_: Ra8Speed) callconv(.c) Ra8Err {
    mock_state.dev_inited = true;
    return okOrFail();
}
fn mockDevDeinit(_: Ra8Speed) callconv(.c) Ra8Err {
    mock_state.dev_inited = false;
    return ra8_ok;
}
fn mockDevAttach(_: Ra8Speed, attached: bool) callconv(.c) Ra8Err {
    mock_state.attached = attached;
    return okOrFail();
}
fn mockSetAddr(_: Ra8Speed, addr: u8) callconv(.c) Ra8Err {
    mock_state.last_addr = addr;
    return okOrFail();
}
fn mockCfgEp(
    _: Ra8Speed,
    pipe: u8,
    _: u8,
    _: Ra8EpDir,
    ep_type: Ra8EpType,
    _: u16,
) callconv(.c) Ra8Err {
    mock_state.last_pipe = pipe;
    mock_state.last_ep_type = ep_type;
    return okOrFail();
}
fn mockStall(_: Ra8Speed, pipe: u8) callconv(.c) Ra8Err {
    mock_state.stalled_pipe = pipe;
    return okOrFail();
}
fn mockQueueIn(_: Ra8Speed, _: u8, _: [*]const u8, _: u16) callconv(.c) Ra8Err {
    return okOrFail();
}
fn mockQueueOut(_: Ra8Speed, _: u8, buf: [*]u8, cap: u16, out_rx: *u16) callconv(.c) Ra8Err {
    const n: u16 = @min(cap, 4);
    for (0..n) |i| buf[i] = 0x42;
    out_rx.* = n;
    return okOrFail();
}
fn mockCtrlResp(_: Ra8Speed, _: bool) callconv(.c) Ra8Err {
    return okOrFail();
}
fn mockDcpIn(_: Ra8Speed, _: [*]const u8, _: u16) callconv(.c) Ra8Err {
    return okOrFail();
}
fn mockDcpOutArm(_: Ra8Speed) callconv(.c) Ra8Err {
    return okOrFail();
}
fn mockDcpOutRead(_: Ra8Speed, buf: [*]u8, cap: u16, out_rx: *u16) callconv(.c) Ra8Err {
    const n: u16 = @min(cap, 2);
    for (0..n) |i| buf[i] = 0x77;
    out_rx.* = n;
    return okOrFail();
}
fn mockHostInit(_: Ra8Speed) callconv(.c) Ra8Err {
    mock_state.host_inited = true;
    return okOrFail();
}
fn mockHostDeinit(_: Ra8Speed) callconv(.c) Ra8Err {
    mock_state.host_inited = false;
    return ra8_ok;
}
fn mockHostReset(_: Ra8Speed, assert_reset: bool) callconv(.c) Ra8Err {
    if (assert_reset) mock_state.reset_pulses += 1;
    return okOrFail();
}
fn mockHostUact(_: Ra8Speed, en: bool) callconv(.c) Ra8Err {
    mock_state.uact = en;
    return okOrFail();
}
fn mockHostLineState(_: Ra8Speed) callconv(.c) u16 {
    return mock_state.line_state;
}
fn mockHostTarget(_: Ra8Speed, addr: u8) callconv(.c) Ra8Err {
    mock_state.last_addr = addr;
    return okOrFail();
}
fn mockHostCtrl(
    _: Ra8Speed,
    _: *const Ra8Setup,
    buf: ?[*]u8,
    len: u16,
    out_actual: *u16,
) callconv(.c) Ra8Err {
    if (buf) |b| {
        for (0..len) |i| b[i] = @truncate(i);
    }
    out_actual.* = len;
    return okOrFail();
}
fn mockHostPipe(_: Ra8Speed, pipe: u8, _: u8, _: Ra8EpDir, _: u16) callconv(.c) Ra8Err {
    mock_state.last_pipe = pipe;
    return okOrFail();
}
fn mockHostBulkOut(_: Ra8Speed, _: u8, _: [*]const u8, _: u16) callconv(.c) Ra8Err {
    return okOrFail();
}
fn mockHostBulkIn(_: Ra8Speed, _: u8, buf: [*]u8, cap: u16, out_rx: *u16) callconv(.c) Ra8Err {
    const n: u16 = @min(cap, 8);
    for (0..n) |i| buf[i] = 0xAA;
    out_rx.* = n;
    return okOrFail();
}

const mock_ops = Ra8HalOps{
    .device_init = mockDevInit,
    .device_deinit = mockDevDeinit,
    .device_attach = mockDevAttach,
    .set_address = mockSetAddr,
    .configure_endpoint = mockCfgEp,
    .stall_endpoint = mockStall,
    .queue_in = mockQueueIn,
    .queue_out = mockQueueOut,
    .control_response = mockCtrlResp,
    .dcp_in_data = mockDcpIn,
    .dcp_out_arm = mockDcpOutArm,
    .dcp_out_read = mockDcpOutRead,
    .host_init = mockHostInit,
    .host_deinit = mockHostDeinit,
    .host_bus_reset = mockHostReset,
    .host_set_uact = mockHostUact,
    .host_line_state = mockHostLineState,
    .host_set_target = mockHostTarget,
    .host_control_xfer = mockHostCtrl,
    .host_pipe_setup = mockHostPipe,
    .host_bulk_out = mockHostBulkOut,
    .host_bulk_in = mockHostBulkIn,
};

test "Ra8DcdAdapter enforces RA8D2 pipe ranges, stall tracking, and event delivery" {
    mock_state = .{};
    var adapter = Ra8DcdAdapter.init(.hs, &mock_ops);
    const d = adapter.dcd();

    try d.init();
    try std.testing.expect(mock_state.dev_inited);
    try std.testing.expectEqual(ch9.Speed.high, d.getSpeed());
    try d.attach(true);
    try std.testing.expect(mock_state.attached);

    // Bulk maps to PIPE1..PIPE5, Interrupt maps to PIPE6..PIPE9.
    const ep_bulk = ch9.EndpointAddr.init(1, .in);
    try d.configureEndpoint(.{ .addr = ep_bulk, .xfer_type = .bulk, .max_packet_size = 512 });
    try std.testing.expect(mock_state.last_pipe >= 1 and mock_state.last_pipe <= 5);

    const ep_intr = ch9.EndpointAddr.init(2, .in);
    try d.configureEndpoint(.{ .addr = ep_intr, .xfer_type = .interrupt, .max_packet_size = 16 });
    try std.testing.expect(mock_state.last_pipe >= 6 and mock_state.last_pipe <= 9);

    try d.stallEndpoint(ep_bulk);
    try std.testing.expect(d.isStalled(ep_bulk));
    try d.clearStall(ep_bulk);
    try std.testing.expect(!d.isStalled(ep_bulk));

    try d.queueIn(ep_bulk, "ping");
    const ev = d.pollEvent().?;
    try std.testing.expectEqual(@as(usize, 4), ev.xfer_complete.bytes_transferred);

    mock_state.fail_next = true;
    try std.testing.expectError(error.IoError, d.setAddress(7));
    d.deinit();
}

test "Ra8HcdAdapter manages host reset, speed detection, pipes, and transfers" {
    mock_state = .{};
    var adapter = Ra8HcdAdapter.init(.fs, &mock_ops);
    const h = adapter.hcd();

    try h.init();
    try std.testing.expect(mock_state.host_inited);
    try h.portPower(true);
    try h.portReset();
    try std.testing.expectEqual(@as(u32, 1), mock_state.reset_pulses);
    try std.testing.expect(mock_state.uact);

    const st = h.portStatus();
    try std.testing.expect(st.connected and st.enabled and st.powered);
    try std.testing.expectEqual(ch9.Speed.full, st.speed);

    const p_bulk = try h.openPipe(.{
        .dev_addr = 3,
        .ep_addr = ch9.EndpointAddr.init(1, .in),
        .xfer_type = .bulk,
        .max_packet_size = 64,
    });
    try std.testing.expect(p_bulk.id >= 1 and p_bulk.id <= 5);

    var rx: [16]u8 = @splat(0);
    const got = try h.bulkIn(p_bulk, &rx);
    try std.testing.expectEqual(@as(usize, 8), got);
    try std.testing.expectEqual(@as(u8, 0xAA), rx[0]);

    h.closePipe(p_bulk);
    h.deinit();
    try std.testing.expect(!mock_state.host_inited);
}

test "Ra8DcdAdapter rolls back failed endpoint configure and preserves stall on failed clear" {
    mock_state = .{};
    var adapter = Ra8DcdAdapter.init(.hs, &mock_ops);
    const d = adapter.dcd();
    const ep1 = ch9.EndpointAddr.init(1, .in);

    // Failed configure must not leak a hardware pipe slot.
    mock_state.fail_next = true;
    try std.testing.expectError(error.IoError, d.configureEndpoint(.{ .addr = ep1, .xfer_type = .bulk, .max_packet_size = 512 }));
    try std.testing.expectError(error.NotFound, d.stallEndpoint(ep1));

    // Subsequent configure succeeds and claims PIPE1.
    try d.configureEndpoint(.{ .addr = ep1, .xfer_type = .bulk, .max_packet_size = 512 });
    try std.testing.expectEqual(@as(u8, 1), mock_state.last_pipe);

    // Failed clearStall must leave endpoint stalled.
    try d.stallEndpoint(ep1);
    try std.testing.expect(d.isStalled(ep1));
    mock_state.fail_next = true;
    try std.testing.expectError(error.IoError, d.clearStall(ep1));
    try std.testing.expect(d.isStalled(ep1));
}

test "Ra8HcdAdapter rejects invalid pipe configs, closed pipes, and oversized control data" {
    mock_state = .{};
    var adapter = Ra8HcdAdapter.init(.fs, &mock_ops);
    const h = adapter.hcd();

    try std.testing.expectError(error.InvalidArg, h.openPipe(.{
        .dev_addr = 1,
        .ep_addr = ch9.EndpointAddr.init(0, .out),
        .xfer_type = .control,
        .max_packet_size = 64,
    }));

    // Isochronous pipes are restricted to PIPE1..PIPE2 on RA8D2.
    const iso1 = try h.openPipe(.{ .dev_addr = 1, .ep_addr = ch9.EndpointAddr.init(1, .in), .xfer_type = .isochronous, .max_packet_size = 64 });
    const iso2 = try h.openPipe(.{ .dev_addr = 1, .ep_addr = ch9.EndpointAddr.init(2, .in), .xfer_type = .isochronous, .max_packet_size = 64 });
    try std.testing.expectEqual(@as(u8, 1), iso1.id);
    try std.testing.expectEqual(@as(u8, 2), iso2.id);
    try std.testing.expectError(error.NoResources, h.openPipe(.{ .dev_addr = 1, .ep_addr = ch9.EndpointAddr.init(3, .in), .xfer_type = .isochronous, .max_packet_size = 64 }));

    // Closed pipe must reject transfers and halt clear.
    h.closePipe(iso1);
    var rx: [8]u8 = @splat(0);
    try std.testing.expectError(error.InvalidArg, h.bulkIn(iso1, &rx));
    try std.testing.expectError(error.InvalidArg, h.bulkOut(iso1, "hi"));
    try std.testing.expectError(error.InvalidArg, h.clearPipeHalt(iso1));

    // Control OUT transfer larger than u16 max must return InvalidArg instead of trapping.
    var big_out: [65536]u8 = @splat(0);
    const setup = ch9.SetupPacket{ .bm_request_type = 0x00, .b_request = 0x00, .w_value = 0, .w_index = 0, .w_length = 0 };
    try std.testing.expectError(error.InvalidArg, h.controlTransfer(1, 64, setup, &big_out, &rx));
}

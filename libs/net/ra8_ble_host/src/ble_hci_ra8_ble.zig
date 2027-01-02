//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig HCI H4 transport adapter between `ra8_ble_host` and the
//! `ra8_ble` HAL ring. Uses `fw_rtos` native mutex serialization on
//! freestanding targets with zero heap allocation.

const builtin = @import("builtin");
const fw_core = @import("fw_core");
const runtime = @import("runtime.zig");
const types = @import("types.zig");
const ble_opts = @import("ble_host_options");

const use_rtos = ble_opts.has_rtos_runtime and builtin.os.tag == .freestanding;

pub const Ra8Err = fw_core.err.Err;
pub const ok: Ra8Err = fw_core.err.ok;
pub const not_initialized: Ra8Err = fw_core.err.not_initialized;

pub const h4_cmd: u8 = 0x01;
pub const h4_acl: u8 = 0x02;
pub const h4_evt: u8 = 0x04;

pub const evt_buf_max: usize = 258; // 1 H4 type + 2 HCI evt hdr + 255 params
pub const acl_buf_max: usize = 260; // 1 H4 type + 4 HCI ACL hdr + 255 payload

pub const EventFn = *const fn (?*anyopaque, u8, ?[*]const u8, u8) void;
pub const AclFn = *const fn (?*anyopaque, u16, ?[*]const u8, u16) void;
pub const H4RxFn = *const fn (h4_pkt: []const u8) types.BleError!void;

pub const HalOps = struct {
    attach_event_handler: *const fn (?EventFn, ?*anyopaque) Ra8Err = defaultAttachEvent,
    attach_acl_handler: *const fn (?AclFn, ?*anyopaque) Ra8Err = defaultAttachAcl,
    dispatch: *const fn () Ra8Err = defaultDispatch,
    send_command: *const fn (u16, ?[*]const u8, u8) Ra8Err = defaultSendCommand,
    send_acl_data: *const fn (u16, ?[*]const u8, u16) Ra8Err = defaultSendAcl,
};

fn defaultAttachEvent(fn_ptr: ?EventFn, ctx: ?*anyopaque) Ra8Err {
    if (comptime !ble_opts.link_hal_externs) return ok;
    return @import("ra8_ext_ic").abi.ra8_ble_attach_event_handler(@ptrCast(fn_ptr), ctx);
}

fn defaultAttachAcl(fn_ptr: ?AclFn, ctx: ?*anyopaque) Ra8Err {
    if (comptime !ble_opts.link_hal_externs) return ok;
    return @import("ra8_ext_ic").abi.ra8_ble_attach_acl_handler(@ptrCast(fn_ptr), ctx);
}

fn defaultDispatch() Ra8Err {
    if (comptime !ble_opts.link_hal_externs) return ok;
    return @import("ra8_ext_ic").abi.ra8_ble_dispatch();
}

fn defaultSendCommand(opcode: u16, params: ?[*]const u8, params_len: u8) Ra8Err {
    if (comptime !ble_opts.link_hal_externs) return ok;
    return @import("ra8_ext_ic").abi.ra8_ble_hci_send_command(opcode, params, params_len);
}

fn defaultSendAcl(handle: u16, payload: ?[*]const u8, len: u16) Ra8Err {
    if (comptime !ble_opts.link_hal_externs) return ok;
    return @import("ra8_ext_ic").abi.ra8_ble_hci_send_acl_data(handle, payload, len);
}

var hal_ops: HalOps = .{};
var rx_handler: H4RxFn = runtime.enqueueH4Rx;

pub fn setHalOps(ops: HalOps) void {
    hal_ops = ops;
}

pub fn resetHalOps() void {
    hal_ops = .{};
}

pub fn setRxHandler(cb: H4RxFn) void {
    rx_handler = cb;
}

pub fn resetRxHandler() void {
    rx_handler = runtime.enqueueH4Rx;
}

const State = enum(u8) {
    idle = 0,
    running = 1,
};

var state: State = .idle;

var hci_mtx: if (use_rtos) @import("fw_rtos").fw_os_rtos.MutexStorage else void =
    if (use_rtos) .{} else {};
var hci_mtx_ready: if (use_rtos) bool else void = if (use_rtos) false else {};

fn ensureMutexInit() void {
    if (comptime !use_rtos) return;
    if (hci_mtx_ready) return;
    const rt = @import("rtos_runtime");
    rt.ensureInit();
    if (rt.FwOs.mutexInit(&hci_mtx, false) == @import("fw_rtos").fw_os_rtos.Err.ok) {
        hci_mtx_ready = true;
    }
}

fn lockHci() void {
    if (comptime !use_rtos) return;
    if (hci_mtx_ready) {
        const rt = @import("rtos_runtime");
        _ = rt.FwOs.mutexLock(&hci_mtx, @import("fw_rtos").fw_os_rtos.wait_forever);
    }
}

fn unlockHci() void {
    if (comptime !use_rtos) return;
    if (hci_mtx_ready) {
        const rt = @import("rtos_runtime");
        _ = rt.FwOs.mutexUnlock(&hci_mtx);
    }
}

fn internalEventCb(
    ctx: ?*anyopaque,
    evt_code: u8,
    params: ?[*]const u8,
    params_len: u8,
) void {
    _ = ctx;
    if (state != .running) return;
    if (params == null and params_len > 0) return;

    var pkt: [evt_buf_max]u8 = undefined;
    pkt[0] = h4_evt;
    pkt[1] = evt_code;
    pkt[2] = params_len;
    if (params_len > 0) {
        const src = params orelse return;
        @memcpy(pkt[3 .. 3 + params_len], src[0..params_len]);
    }
    rx_handler(pkt[0 .. 3 + @as(usize, params_len)]) catch {};
}

fn internalAclCb(
    ctx: ?*anyopaque,
    handle: u16,
    payload: ?[*]const u8,
    len: u16,
) void {
    _ = ctx;
    if (state != .running) return;
    if (payload == null and len > 0) return;
    if (5 + @as(usize, len) > acl_buf_max) return;

    var pkt: [acl_buf_max]u8 = undefined;
    pkt[0] = h4_acl;
    pkt[1] = @truncate(handle & 0xFF);
    pkt[2] = @truncate((handle >> 8) & 0xFF);
    pkt[3] = @truncate(len & 0xFF);
    pkt[4] = @truncate((len >> 8) & 0xFF);
    if (len > 0) {
        const src = payload orelse return;
        @memcpy(pkt[5 .. 5 + len], src[0..len]);
    }
    rx_handler(pkt[0 .. 5 + @as(usize, len)]) catch {};
}

/// Bind `ra8_ble` HCI event and ACL callbacks into `ra8_ble_host`.
pub fn init() Ra8Err {
    ensureMutexInit();

    const err = hal_ops.attach_event_handler(internalEventCb, null);
    if (err != ok) return err;

    const acl_err = hal_ops.attach_acl_handler(internalAclCb, null);
    if (acl_err != ok) {
        _ = hal_ops.attach_event_handler(null, null);
        return acl_err;
    }

    state = .running;
    return ok;
}

/// Detach `ra8_ble` HCI callbacks.
pub fn deinit() Ra8Err {
    if (state != .running) return ok;
    state = .idle;
    _ = hal_ops.attach_event_handler(null, null);
    _ = hal_ops.attach_acl_handler(null, null);
    return ok;
}

/// Pump inbound `ra8_ble` HCI traffic serialized against host TX.
pub fn dispatch() Ra8Err {
    if (state != .running) return not_initialized;
    lockHci();
    const err = hal_ops.dispatch();
    unlockHci();
    return err;
}

/// Forward an outbound H4 packet (Command or ACL) from `ra8_ble_host` to `ra8_ble`.
pub fn sendH4(h4_pkt: []const u8) types.BleError!void {
    if (h4_pkt.len < 2) return error.InvalidLength;
    switch (h4_pkt[0]) {
        h4_cmd => {
            if (h4_pkt.len < 4) return error.InvalidLength;
            const opcode: u16 = @as(u16, h4_pkt[1]) | (@as(u16, h4_pkt[2]) << 8);
            const params_len = h4_pkt[3];
            if (h4_pkt.len < 4 + @as(usize, params_len)) return error.InvalidLength;
            const params: ?[*]const u8 = if (params_len == 0) null else h4_pkt[4..].ptr;
            lockHci();
            const err = hal_ops.send_command(opcode, params, params_len);
            unlockHci();
            if (err != ok) return error.TransportFailed;
        },
        h4_acl => {
            if (h4_pkt.len < 5) return error.InvalidLength;
            const handle: u16 = @as(u16, h4_pkt[1]) | (@as(u16, h4_pkt[2]) << 8);
            const len: u16 = @as(u16, h4_pkt[3]) | (@as(u16, h4_pkt[4]) << 8);
            if (h4_pkt.len < 5 + @as(usize, len)) return error.InvalidLength;
            const payload: ?[*]const u8 = if (len == 0) null else h4_pkt[5..].ptr;
            lockHci();
            const err = hal_ops.send_acl_data(handle, payload, len);
            unlockHci();
            if (err != ok) return error.TransportFailed;
        },
        else => return error.InvalidPacketType,
    }
}

test {
    @import("std").testing.refAllDecls(ble_hci_ra8_ble_tests);
}

const ble_hci_ra8_ble_tests = struct {
    const std = @import("std");
    const hci_ra8 = @import("ble_hci_ra8_ble.zig");

    var mock_evt_cb: ?hci_ra8.EventFn = null;
    var mock_evt_ctx: ?*anyopaque = null;
    var mock_acl_cb: ?hci_ra8.AclFn = null;
    var mock_acl_ctx: ?*anyopaque = null;
    var mock_sent_opcode: u16 = 0;
    var mock_sent_cmd_len: u8 = 0;
    var mock_sent_acl_handle: u16 = 0;
    var mock_sent_acl_len: u16 = 0;
    var mock_rx_buf: [260]u8 = @splat(0);
    var mock_rx_len: usize = 0;
    var mock_rx_calls: u32 = 0;
    var mock_dispatch_calls: u32 = 0;

    fn resetMocks() void {
        mock_evt_cb = null;
        mock_evt_ctx = null;
        mock_acl_cb = null;
        mock_acl_ctx = null;
        mock_sent_opcode = 0;
        mock_sent_cmd_len = 0;
        mock_sent_acl_handle = 0;
        mock_sent_acl_len = 0;
        mock_rx_buf = @splat(0);
        mock_rx_len = 0;
        mock_rx_calls = 0;
        mock_dispatch_calls = 0;
    }

    fn mockRxHandler(pkt: []const u8) types.BleError!void {
        if (pkt.len > mock_rx_buf.len) return error.BufferTooSmall;
        @memcpy(mock_rx_buf[0..pkt.len], pkt);
        mock_rx_len = pkt.len;
        mock_rx_calls += 1;
    }

    fn mockAttachEvent(fn_ptr: ?hci_ra8.EventFn, ctx: ?*anyopaque) Ra8Err {
        mock_evt_cb = fn_ptr;
        mock_evt_ctx = ctx;
        return ok;
    }
    fn mockAttachAcl(fn_ptr: ?hci_ra8.AclFn, ctx: ?*anyopaque) Ra8Err {
        mock_acl_cb = fn_ptr;
        mock_acl_ctx = ctx;
        return ok;
    }
    fn mockDispatch() Ra8Err {
        mock_dispatch_calls += 1;
        return ok;
    }
    fn mockSendCmd(opcode: u16, _: ?[*]const u8, params_len: u8) Ra8Err {
        mock_sent_opcode = opcode;
        mock_sent_cmd_len = params_len;
        return ok;
    }
    fn mockSendAcl(handle: u16, _: ?[*]const u8, len: u16) Ra8Err {
        mock_sent_acl_handle = handle;
        mock_sent_acl_len = len;
        return ok;
    }

    test "ble_hci_ra8_ble init, H4 command/ACL TX, event/ACL RX callbacks, dispatch, and deinit" {
        resetMocks();
        hci_ra8.setRxHandler(mockRxHandler);
        defer hci_ra8.resetRxHandler();
        hci_ra8.setHalOps(.{
            .attach_event_handler = mockAttachEvent,
            .attach_acl_handler = mockAttachAcl,
            .dispatch = mockDispatch,
            .send_command = mockSendCmd,
            .send_acl_data = mockSendAcl,
        });
        defer hci_ra8.resetHalOps();

        try std.testing.expectEqual(ok, hci_ra8.init());
        try std.testing.expect(mock_evt_cb != null);
        try std.testing.expect(mock_acl_cb != null);

        const cmd = [_]u8{ hci_ra8.h4_cmd, 0x03, 0x0C, 0x01, 0xAA };
        try hci_ra8.sendH4(&cmd);
        try std.testing.expectEqual(@as(u16, 0x0C03), mock_sent_opcode);
        try std.testing.expectEqual(@as(u8, 1), mock_sent_cmd_len);

        const evt_params = [_]u8{ 0x01, 0x03, 0x0C, 0x00 };
        mock_evt_cb.?(mock_evt_ctx, 0x0E, &evt_params, evt_params.len);
        try std.testing.expectEqual(@as(u32, 1), mock_rx_calls);
        try std.testing.expectEqual(@as(usize, 7), mock_rx_len);
        try std.testing.expectEqual(hci_ra8.h4_evt, mock_rx_buf[0]);
        try std.testing.expectEqual(@as(u8, 0x0E), mock_rx_buf[1]);
        try std.testing.expectEqual(@as(u8, 4), mock_rx_buf[2]);

        const acl_payload = [_]u8{ 0x11, 0x22 };
        mock_acl_cb.?(mock_acl_ctx, 0x0042, &acl_payload, acl_payload.len);
        try std.testing.expectEqual(@as(u32, 2), mock_rx_calls);
        try std.testing.expectEqual(@as(usize, 7), mock_rx_len);
        try std.testing.expectEqual(hci_ra8.h4_acl, mock_rx_buf[0]);

        try hci_ra8.sendH4(mock_rx_buf[0..mock_rx_len]);
        try std.testing.expectEqual(@as(u16, 0x0042), mock_sent_acl_handle);
        try std.testing.expectEqual(@as(u16, 2), mock_sent_acl_len);

        try std.testing.expectEqual(ok, hci_ra8.dispatch());
        try std.testing.expectEqual(@as(u32, 1), mock_dispatch_calls);

        try std.testing.expectError(error.InvalidLength, hci_ra8.sendH4(&.{0x01}));
        try std.testing.expectError(error.InvalidPacketType, hci_ra8.sendH4(&.{ 0xFF, 0x00 }));

        try std.testing.expectEqual(ok, hci_ra8.deinit());
        try std.testing.expect(mock_evt_cb == null);
        try std.testing.expect(mock_acl_cb == null);
        try std.testing.expectEqual(not_initialized, hci_ra8.dispatch());
    }
};

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Apache NimBLE HCI transport adapter against the `ra8_ble` HCI ring.

const builtin = @import("builtin");
pub const abi = @import("nimble_abi_types.zig");
const tx = @import("tx_types");
const runtime = @import("runtime.zig");
const types = @import("types.zig");

const is_freestanding = builtin.os.tag == .freestanding;

pub const EventFn = *const fn (?*anyopaque, u8, ?[*]const u8, u8) void;
pub const AclFn = *const fn (?*anyopaque, u16, ?[*]const u8, u16) void;

pub const HsOps = struct {
    alloc_evt: *const fn (i32) ?*anyopaque = runtime.ble_transport_alloc_evt,
    free: *const fn (?*anyopaque) void = runtime.ble_transport_free,
    to_hs_evt: *const fn (?*anyopaque) i32 = runtime.ble_transport_to_hs_evt,
    alloc_acl_from_ll: *const fn () ?*abi.OsMbuf = runtime.ble_transport_alloc_acl_from_ll,
    to_hs_acl: *const fn (?*abi.OsMbuf) i32 = runtime.ble_transport_to_hs_acl,
    mbuf_append: *const fn (?*abi.OsMbuf, ?*const anyopaque, u16) i32 = runtime.os_mbuf_append,
    mbuf_copydata: *const fn (?*const abi.OsMbuf, i32, i32, ?*anyopaque) i32 = runtime.os_mbuf_copydata,
    mbuf_len: *const fn (?*const abi.OsMbuf) u16 = runtime.os_mbuf_len,
    mbuf_free_chain: *const fn (?*abi.OsMbuf) i32 = runtime.os_mbuf_free_chain,
};

const ble_opts = @import("ble_host_options");

pub const HalOps = struct {
    attach_event_handler: *const fn (?EventFn, ?*anyopaque) abi.Ra8Err = defaultAttachEvent,
    attach_acl_handler: *const fn (?AclFn, ?*anyopaque) abi.Ra8Err = defaultAttachAcl,
    dispatch: *const fn () abi.Ra8Err = defaultDispatch,
    send_command: *const fn (u16, ?[*]const u8, u8) abi.Ra8Err = defaultSendCommand,
    send_acl_data: *const fn (u16, ?[*]const u8, u16) abi.Ra8Err = defaultSendAcl,
};

fn defaultAttachEvent(fn_ptr: ?EventFn, ctx: ?*anyopaque) abi.Ra8Err {
    if (comptime !ble_opts.link_hal_externs) return abi.ok;
    return @import("ra8_ext_ic").abi.ra8_ble_attach_event_handler(@ptrCast(fn_ptr), ctx);
}

fn defaultAttachAcl(fn_ptr: ?AclFn, ctx: ?*anyopaque) abi.Ra8Err {
    if (comptime !ble_opts.link_hal_externs) return abi.ok;
    return @import("ra8_ext_ic").abi.ra8_ble_attach_acl_handler(@ptrCast(fn_ptr), ctx);
}

fn defaultDispatch() abi.Ra8Err {
    if (comptime !ble_opts.link_hal_externs) return abi.ok;
    return @import("ra8_ext_ic").abi.ra8_ble_dispatch();
}

fn defaultSendCommand(opcode: u16, params: ?[*]const u8, params_len: u8) abi.Ra8Err {
    if (comptime !ble_opts.link_hal_externs) return abi.ok;
    return @import("ra8_ext_ic").abi.ra8_ble_hci_send_command(opcode, params, params_len);
}

fn defaultSendAcl(handle: u16, payload: ?[*]const u8, len: u16) abi.Ra8Err {
    if (comptime !ble_opts.link_hal_externs) return abi.ok;
    return @import("ra8_ext_ic").abi.ra8_ble_hci_send_acl_data(handle, payload, len);
}

var hs_ops: HsOps = .{};
var hal_ops: HalOps = .{};

pub fn setHsOps(ops: HsOps) void {
    hs_ops = ops;
}

pub fn resetHsOps() void {
    hs_ops = .{};
}

pub fn setHalOps(ops: HalOps) void {
    hal_ops = ops;
}

pub fn resetHalOps() void {
    hal_ops = .{};
}

const State = enum(u8) {
    idle = 0,
    running = 1,
};

const EvtLayout = struct {
    const off_code: usize = 0;
    const off_len: usize = 1;
    const off_params: usize = 2;
};

const AclLayout = struct {
    const off_handle_lo: usize = 0;
    const off_handle_hi: usize = 1;
    const off_len_lo: usize = 2;
    const off_len_hi: usize = 3;
    const off_payload: usize = 4;
    const header_len: usize = 4;
};

var state: State = .idle;

var hci_mtx: if (is_freestanding) tx.TxMutex else void =
    if (is_freestanding) .{} else {};
var hci_mtx_ready: if (is_freestanding) bool else void = if (is_freestanding) false else {};
var mtx_name: if (is_freestanding) [7:0]tx.CHAR else void =
    if (is_freestanding) "ble_hci".* else {};

fn lockHci() void {
    if (!is_freestanding) return;
    if (hci_mtx_ready and tx._tx_thread_identify() != null) {
        _ = tx._tx_mutex_get(&hci_mtx, tx.TX_WAIT_FOREVER);
    }
}

fn unlockHci() void {
    if (!is_freestanding) return;
    if (hci_mtx_ready and tx._tx_thread_identify() != null) {
        _ = tx._tx_mutex_put(&hci_mtx);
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

    const raw = hs_ops.alloc_evt(0) orelse return;
    const hci_evt: [*]u8 = @ptrCast(raw);
    hci_evt[EvtLayout.off_code] = evt_code;
    hci_evt[EvtLayout.off_len] = params_len;
    if (params_len > 0) {
        const src = params orelse return;
        @memcpy(hci_evt[EvtLayout.off_params .. EvtLayout.off_params + params_len], src[0..params_len]);
    }
    _ = hs_ops.to_hs_evt(raw);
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

    const om = hs_ops.alloc_acl_from_ll() orelse return;

    const hdr = [AclLayout.header_len]u8{
        @truncate(handle),
        @truncate(handle >> 8),
        @truncate(len),
        @truncate(len >> 8),
    };
    if (hs_ops.mbuf_append(om, &hdr, AclLayout.header_len) != 0) {
        _ = hs_ops.mbuf_free_chain(om);
        return;
    }
    if (len > 0 and hs_ops.mbuf_append(om, payload, len) != 0) {
        _ = hs_ops.mbuf_free_chain(om);
        return;
    }
    _ = hs_ops.to_hs_acl(om);
}

/// Attach inbound callbacks to `ra8_ble` and prepare adapter serialization.
pub fn ble_hci_ra8_ble_init() abi.Ra8Err {
    if (is_freestanding and !hci_mtx_ready) {
        if (tx._tx_mutex_create(&hci_mtx, &mtx_name, tx.TX_INHERIT) != tx.TX_SUCCESS) {
            return abi.not_initialized;
        }
        hci_mtx_ready = true;
    }
    if (hal_ops.attach_event_handler(internalEventCb, null) != abi.ok) {
        return abi.not_initialized;
    }
    if (hal_ops.attach_acl_handler(internalAclCb, null) != abi.ok) {
        return abi.not_initialized;
    }
    state = .running;
    return abi.ok;
}

/// Detach inbound callbacks from `ra8_ble`.
pub fn ble_hci_ra8_ble_deinit() abi.Ra8Err {
    state = .idle;
    _ = hal_ops.attach_event_handler(null, null);
    _ = hal_ops.attach_acl_handler(null, null);
    return abi.ok;
}

/// Poll and dispatch inbound HCI traffic under the adapter TX/RX lock.
pub fn ble_hci_ra8_ble_dispatch() abi.Ra8Err {
    lockHci();
    const err = hal_ops.dispatch();
    unlockHci();
    return err;
}

/// LL-side transport init hook called by NimBLE `ble_transport_init`.
pub fn ble_transport_ll_init() void {
    if (state != .running) {
        _ = ble_hci_ra8_ble_init();
    }
}

fn sendLlCmd(buf: ?*anyopaque) types.BleError!void {
    const ptr = buf orelse return error.InvalidParameter;
    defer hs_ops.free(ptr);
    const bytes: [*]const u8 = @ptrCast(ptr);
    const opcode: u16 = @as(u16, bytes[0]) | (@as(u16, bytes[1]) << 8);
    const params_len: u8 = bytes[2];
    const params: ?[*]const u8 = if (params_len == 0) null else bytes + 3;

    lockHci();
    const err = hal_ops.send_command(opcode, params, params_len);
    unlockHci();
    if (err != abi.ok) return error.TransportFailed;
}

/// Forward an HCI command buffer from NimBLE host to `ra8_ble`.
pub fn ble_transport_to_ll_cmd_impl(buf: ?*anyopaque) i32 {
    return abi.toNimbleStatus(sendLlCmd(buf));
}

fn sendLlAcl(om_opt: ?*abi.OsMbuf) types.BleError!void {
    const om = om_opt orelse return error.InvalidParameter;
    const total = hs_ops.mbuf_len(om);
    if (total < AclLayout.header_len or total > abi.acl_buf_max) {
        _ = hs_ops.mbuf_free_chain(om);
        return error.InvalidLength;
    }

    var flat: [abi.acl_buf_max]u8 = undefined;
    if (hs_ops.mbuf_copydata(om, 0, @intCast(total), &flat) != abi.nimble_ok) {
        _ = hs_ops.mbuf_free_chain(om);
        return error.BufferTooSmall;
    }
    _ = hs_ops.mbuf_free_chain(om);

    const handle: u16 = @as(u16, flat[AclLayout.off_handle_lo]) |
        (@as(u16, flat[AclLayout.off_handle_hi]) << 8);
    const len: u16 = @as(u16, flat[AclLayout.off_len_lo]) |
        (@as(u16, flat[AclLayout.off_len_hi]) << 8);
    if (len > total - AclLayout.header_len) {
        return error.InvalidLength;
    }

    const payload: ?[*]const u8 = if (len == 0) null else flat[AclLayout.off_payload..].ptr;
    lockHci();
    const err = hal_ops.send_acl_data(handle, payload, len);
    unlockHci();
    if (err != abi.ok) return error.TransportFailed;
}

/// Forward an ACL mbuf chain from NimBLE host to `ra8_ble`.
pub fn ble_transport_to_ll_acl_impl(om_opt: ?*abi.OsMbuf) i32 {
    return abi.toNimbleStatus(sendLlAcl(om_opt));
}

/// Accept and free ISO mbuf chains until BLE Audio ISO is supported.
pub fn ble_transport_to_ll_iso_impl(om_opt: ?*abi.OsMbuf) i32 {
    if (om_opt) |om| {
        _ = hs_ops.mbuf_free_chain(om);
    }
    return abi.nimble_ok;
}

test {
    @import("std").testing.refAllDecls(ble_hci_ra8_ble_tests);
}

const ble_hci_ra8_ble_tests = struct {
    const std = @import("std");
    const ble = @import("root.zig");

    // SPDX-License-Identifier: MIT
    // Copyright (c) 2026 Brighton Sikarskie

    const hci_ra8 = ble.hci_ra8_ble;
    const t_abi = hci_ra8.abi;

    var mock_evt_cb: ?hci_ra8.EventFn = null;
    var mock_evt_ctx: ?*anyopaque = null;
    var mock_acl_cb: ?hci_ra8.AclFn = null;
    var mock_acl_ctx: ?*anyopaque = null;
    var mock_sent_opcode: u16 = 0;
    var mock_sent_cmd_len: u8 = 0;
    var mock_sent_acl_handle: u16 = 0;
    var mock_sent_acl_len: u16 = 0;
    var mock_hs_evt_buf: [t_abi.evt_buf_max]u8 = @splat(0);
    var mock_hs_evt_called: u32 = 0;
    var mock_hs_acl_called: u32 = 0;
    var mock_dispatch_calls: u32 = 0;
    var mock_mbuf_storage: [t_abi.acl_buf_max]u8 = @splat(0);
    var mock_mbuf: t_abi.OsMbuf = .{};

    fn resetMocks() void {
        mock_evt_cb = null;
        mock_evt_ctx = null;
        mock_acl_cb = null;
        mock_acl_ctx = null;
        mock_sent_opcode = 0;
        mock_sent_cmd_len = 0;
        mock_sent_acl_handle = 0;
        mock_sent_acl_len = 0;
        mock_hs_evt_called = 0;
        mock_hs_acl_called = 0;
        mock_dispatch_calls = 0;
        mock_mbuf_storage = @splat(0);
        mock_mbuf = .{ .om_data = &mock_mbuf_storage, .om_len = 0 };
    }

    fn mockAllocEvt(_: i32) ?*anyopaque {
        return &mock_hs_evt_buf;
    }
    fn mockFree(_: ?*anyopaque) void {}
    fn mockToHsEvt(_: ?*anyopaque) i32 {
        mock_hs_evt_called += 1;
        return 0;
    }
    fn mockAllocAclFromLl() ?*t_abi.OsMbuf {
        mock_mbuf = .{ .om_data = &mock_mbuf_storage, .om_len = 0 };
        return &mock_mbuf;
    }
    fn mockToHsAcl(_: ?*t_abi.OsMbuf) i32 {
        mock_hs_acl_called += 1;
        return 0;
    }
    fn mockMbufAppendInner(om_opt: ?*t_abi.OsMbuf, data_opt: ?*const anyopaque, len: u16) types.BleError!void {
        const om = om_opt orelse return error.InvalidParameter;
        if (len == 0) return;
        const data = data_opt orelse return error.InvalidParameter;
        if (@as(usize, om.om_len) + @as(usize, len) > mock_mbuf_storage.len) return error.BufferTooSmall;
        const src: [*]const u8 = @ptrCast(data);
        @memcpy(mock_mbuf_storage[om.om_len .. om.om_len + len], src[0..len]);
        om.om_len += len;
    }
    fn mockMbufAppend(om_opt: ?*t_abi.OsMbuf, data_opt: ?*const anyopaque, len: u16) i32 {
        return t_abi.toNimbleStatus(mockMbufAppendInner(om_opt, data_opt, len));
    }
    fn mockMbufCopydataInner(om_opt: ?*const t_abi.OsMbuf, off: i32, len: i32, dst_opt: ?*anyopaque) types.BleError!void {
        const om = om_opt orelse return error.InvalidParameter;
        const dst = dst_opt orelse return error.InvalidParameter;
        if (off < 0 or len < 0) return error.InvalidParameter;
        const uoff: usize = @intCast(off);
        const ulen: usize = @intCast(len);
        if (uoff + ulen > om.om_len) return error.InvalidLength;
        const out: [*]u8 = @ptrCast(dst);
        @memcpy(out[0..ulen], mock_mbuf_storage[uoff .. uoff + ulen]);
    }
    fn mockMbufCopydata(om_opt: ?*const t_abi.OsMbuf, off: i32, len: i32, dst_opt: ?*anyopaque) i32 {
        return t_abi.toNimbleStatus(mockMbufCopydataInner(om_opt, off, len, dst_opt));
    }
    fn mockMbufLen(om_opt: ?*const t_abi.OsMbuf) u16 {
        const om = om_opt orelse return 0;
        return om.om_len;
    }
    fn mockMbufFreeChain(_: ?*t_abi.OsMbuf) i32 {
        return 0;
    }
    fn mockAttachEvent(fn_ptr: ?hci_ra8.EventFn, ctx: ?*anyopaque) u16 {
        mock_evt_cb = fn_ptr;
        mock_evt_ctx = ctx;
        return t_abi.ok;
    }
    fn mockAttachAcl(fn_ptr: ?hci_ra8.AclFn, ctx: ?*anyopaque) u16 {
        mock_acl_cb = fn_ptr;
        mock_acl_ctx = ctx;
        return t_abi.ok;
    }
    fn mockDispatch() u16 {
        mock_dispatch_calls += 1;
        return t_abi.ok;
    }
    fn mockSendCmd(opcode: u16, _: ?[*]const u8, params_len: u8) u16 {
        mock_sent_opcode = opcode;
        mock_sent_cmd_len = params_len;
        return t_abi.ok;
    }
    fn mockSendAcl(handle: u16, _: ?[*]const u8, len: u16) u16 {
        mock_sent_acl_handle = handle;
        mock_sent_acl_len = len;
        return t_abi.ok;
    }

    test "ble_hci_ra8_ble init, command, acl, callbacks, and deinit" {
        resetMocks();
        hci_ra8.setHsOps(.{
            .alloc_evt = mockAllocEvt,
            .free = mockFree,
            .to_hs_evt = mockToHsEvt,
            .alloc_acl_from_ll = mockAllocAclFromLl,
            .to_hs_acl = mockToHsAcl,
            .mbuf_append = mockMbufAppend,
            .mbuf_copydata = mockMbufCopydata,
            .mbuf_len = mockMbufLen,
            .mbuf_free_chain = mockMbufFreeChain,
        });
        defer hci_ra8.resetHsOps();
        hci_ra8.setHalOps(.{
            .attach_event_handler = mockAttachEvent,
            .attach_acl_handler = mockAttachAcl,
            .dispatch = mockDispatch,
            .send_command = mockSendCmd,
            .send_acl_data = mockSendAcl,
        });
        defer hci_ra8.resetHalOps();

        try std.testing.expectEqual(t_abi.ok, hci_ra8.ble_hci_ra8_ble_init());
        try std.testing.expect(mock_evt_cb != null);
        try std.testing.expect(mock_acl_cb != null);

        var cmd = [_]u8{ 0x03, 0x0C, 0x01, 0xAA };
        try std.testing.expectEqual(@as(i32, 0), hci_ra8.ble_transport_to_ll_cmd_impl(&cmd));
        try std.testing.expectEqual(@as(u16, 0x0C03), mock_sent_opcode);
        try std.testing.expectEqual(@as(u8, 1), mock_sent_cmd_len);

        const evt_params = [_]u8{ 0x01, 0x03, 0x0C, 0x00 };
        mock_evt_cb.?(mock_evt_ctx, 0x0E, &evt_params, evt_params.len);
        try std.testing.expectEqual(@as(u32, 1), mock_hs_evt_called);
        try std.testing.expectEqual(@as(u8, 0x0E), mock_hs_evt_buf[0]);
        try std.testing.expectEqual(@as(u8, 4), mock_hs_evt_buf[1]);

        const acl_payload = [_]u8{ 0x11, 0x22 };
        mock_acl_cb.?(mock_acl_ctx, 0x0042, &acl_payload, acl_payload.len);
        try std.testing.expectEqual(@as(u32, 1), mock_hs_acl_called);
        try std.testing.expectEqual(@as(u16, 6), mock_mbuf.om_len);
        try std.testing.expectEqual(@as(i32, 0), hci_ra8.ble_transport_to_ll_acl_impl(&mock_mbuf));
        try std.testing.expectEqual(@as(u16, 0x0042), mock_sent_acl_handle);
        try std.testing.expectEqual(@as(u16, 2), mock_sent_acl_len);

        try std.testing.expectEqual(t_abi.ok, hci_ra8.ble_hci_ra8_ble_dispatch());
        try std.testing.expectEqual(@as(u32, 1), mock_dispatch_calls);

        try std.testing.expectEqual(t_abi.nimble_err, hci_ra8.ble_transport_to_ll_cmd_impl(null));
        try std.testing.expectEqual(t_abi.nimble_err, hci_ra8.ble_transport_to_ll_acl_impl(null));

        try std.testing.expectEqual(t_abi.ok, hci_ra8.ble_hci_ra8_ble_deinit());
        try std.testing.expect(mock_evt_cb == null);
        try std.testing.expect(mock_acl_cb == null);
    }
};

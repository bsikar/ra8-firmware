//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Apache NimBLE HCI transport adapter against the `ra8_ble` HCI ring.

const builtin = @import("builtin");
pub const abi = @import("nimble_abi_types.zig");
const tx = @import("tx_types");
const runtime = @import("runtime.zig");

const is_freestanding = builtin.os.tag == .freestanding;

pub const EventFn = *const fn (?*anyopaque, u8, ?[*]const u8, u8) callconv(.c) void;
pub const AclFn = *const fn (?*anyopaque, u16, ?[*]const u8, u16) callconv(.c) void;

extern fn ra8_ble_attach_event_handler(fn_ptr: ?EventFn, ctx: ?*anyopaque) callconv(.c) abi.Ra8Err;
extern fn ra8_ble_attach_acl_handler(fn_ptr: ?AclFn, ctx: ?*anyopaque) callconv(.c) abi.Ra8Err;
extern fn ra8_ble_dispatch() callconv(.c) abi.Ra8Err;
extern fn ra8_ble_hci_send_command(opcode: u16, params: ?[*]const u8, params_len: u8) callconv(.c) abi.Ra8Err;
extern fn ra8_ble_hci_send_acl_data(handle: u16, payload: ?[*]const u8, len: u16) callconv(.c) abi.Ra8Err;

pub const HsOps = struct {
    alloc_evt: *const fn (i32) callconv(.c) ?*anyopaque = runtime.ble_transport_alloc_evt,
    free: *const fn (?*anyopaque) callconv(.c) void = runtime.ble_transport_free,
    to_hs_evt: *const fn (?*anyopaque) callconv(.c) i32 = runtime.ble_transport_to_hs_evt,
    alloc_acl_from_ll: *const fn () callconv(.c) ?*abi.OsMbuf = runtime.ble_transport_alloc_acl_from_ll,
    to_hs_acl: *const fn (?*abi.OsMbuf) callconv(.c) i32 = runtime.ble_transport_to_hs_acl,
    mbuf_append: *const fn (?*abi.OsMbuf, ?*const anyopaque, u16) callconv(.c) i32 = runtime.os_mbuf_append,
    mbuf_copydata: *const fn (?*const abi.OsMbuf, i32, i32, ?*anyopaque) callconv(.c) i32 = runtime.os_mbuf_copydata,
    mbuf_len: *const fn (?*const abi.OsMbuf) callconv(.c) u16 = runtime.os_mbuf_len,
    mbuf_free_chain: *const fn (?*abi.OsMbuf) callconv(.c) i32 = runtime.os_mbuf_free_chain,
};

const ble_opts = @import("ble_host_options");

pub const HalOps = struct {
    attach_event_handler: *const fn (?EventFn, ?*anyopaque) callconv(.c) abi.Ra8Err = defaultAttachEvent,
    attach_acl_handler: *const fn (?AclFn, ?*anyopaque) callconv(.c) abi.Ra8Err = defaultAttachAcl,
    dispatch: *const fn () callconv(.c) abi.Ra8Err = defaultDispatch,
    send_command: *const fn (u16, ?[*]const u8, u8) callconv(.c) abi.Ra8Err = defaultSendCommand,
    send_acl_data: *const fn (u16, ?[*]const u8, u16) callconv(.c) abi.Ra8Err = defaultSendAcl,
};

fn defaultAttachEvent(fn_ptr: ?EventFn, ctx: ?*anyopaque) callconv(.c) abi.Ra8Err {
    if (comptime !ble_opts.link_hal_externs) return abi.k_ra8_ok;
    return ra8_ble_attach_event_handler(fn_ptr, ctx);
}

fn defaultAttachAcl(fn_ptr: ?AclFn, ctx: ?*anyopaque) callconv(.c) abi.Ra8Err {
    if (comptime !ble_opts.link_hal_externs) return abi.k_ra8_ok;
    return ra8_ble_attach_acl_handler(fn_ptr, ctx);
}

fn defaultDispatch() callconv(.c) abi.Ra8Err {
    if (comptime !ble_opts.link_hal_externs) return abi.k_ra8_ok;
    return ra8_ble_dispatch();
}

fn defaultSendCommand(opcode: u16, params: ?[*]const u8, params_len: u8) callconv(.c) abi.Ra8Err {
    if (comptime !ble_opts.link_hal_externs) return abi.k_ra8_ok;
    return ra8_ble_hci_send_command(opcode, params, params_len);
}

fn defaultSendAcl(handle: u16, payload: ?[*]const u8, len: u16) callconv(.c) abi.Ra8Err {
    if (comptime !ble_opts.link_hal_externs) return abi.k_ra8_ok;
    return ra8_ble_hci_send_acl_data(handle, payload, len);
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
) callconv(.c) void {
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
) callconv(.c) void {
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
pub fn ble_hci_ra8_ble_init() callconv(.c) abi.Ra8Err {
    if (is_freestanding and !hci_mtx_ready) {
        if (tx._tx_mutex_create(&hci_mtx, &mtx_name, tx.TX_INHERIT) != tx.TX_SUCCESS) {
            return abi.k_ra8_err_not_initialized;
        }
        hci_mtx_ready = true;
    }
    if (hal_ops.attach_event_handler(internalEventCb, null) != abi.k_ra8_ok) {
        return abi.k_ra8_err_not_initialized;
    }
    if (hal_ops.attach_acl_handler(internalAclCb, null) != abi.k_ra8_ok) {
        return abi.k_ra8_err_not_initialized;
    }
    state = .running;
    return abi.k_ra8_ok;
}

/// Detach inbound callbacks from `ra8_ble`.
pub fn ble_hci_ra8_ble_deinit() callconv(.c) abi.Ra8Err {
    state = .idle;
    _ = hal_ops.attach_event_handler(null, null);
    _ = hal_ops.attach_acl_handler(null, null);
    return abi.k_ra8_ok;
}

/// Poll and dispatch inbound HCI traffic under the adapter TX/RX lock.
pub fn ble_hci_ra8_ble_dispatch() callconv(.c) abi.Ra8Err {
    lockHci();
    const err = hal_ops.dispatch();
    unlockHci();
    return err;
}

/// LL-side transport init hook called by NimBLE `ble_transport_init`.
pub fn ble_transport_ll_init() callconv(.c) void {
    if (state != .running) {
        _ = ble_hci_ra8_ble_init();
    }
}

/// Forward an HCI command buffer from NimBLE host to `ra8_ble`.
pub fn ble_transport_to_ll_cmd_impl(buf: ?*anyopaque) callconv(.c) i32 {
    const ptr = buf orelse return -1;
    const bytes: [*]const u8 = @ptrCast(ptr);
    const opcode: u16 = @as(u16, bytes[0]) | (@as(u16, bytes[1]) << 8);
    const params_len: u8 = bytes[2];
    const params: ?[*]const u8 = if (params_len == 0) null else bytes + 3;

    lockHci();
    const err = hal_ops.send_command(opcode, params, params_len);
    unlockHci();
    hs_ops.free(ptr);
    return if (err == abi.k_ra8_ok) 0 else -1;
}

/// Forward an ACL mbuf chain from NimBLE host to `ra8_ble`.
pub fn ble_transport_to_ll_acl_impl(om_opt: ?*abi.OsMbuf) callconv(.c) i32 {
    const om = om_opt orelse return -1;
    const total = hs_ops.mbuf_len(om);
    if (total < AclLayout.header_len or total > abi.acl_buf_max) {
        _ = hs_ops.mbuf_free_chain(om);
        return -1;
    }

    var flat: [abi.acl_buf_max]u8 = undefined;
    if (hs_ops.mbuf_copydata(om, 0, @intCast(total), &flat) != 0) {
        _ = hs_ops.mbuf_free_chain(om);
        return -1;
    }
    _ = hs_ops.mbuf_free_chain(om);

    const handle: u16 = @as(u16, flat[AclLayout.off_handle_lo]) |
        (@as(u16, flat[AclLayout.off_handle_hi]) << 8);
    const len: u16 = @as(u16, flat[AclLayout.off_len_lo]) |
        (@as(u16, flat[AclLayout.off_len_hi]) << 8);
    if (len > total - AclLayout.header_len) {
        return -1;
    }

    const payload: ?[*]const u8 = if (len == 0) null else flat[AclLayout.off_payload..].ptr;
    lockHci();
    const err = hal_ops.send_acl_data(handle, payload, len);
    unlockHci();
    return if (err == abi.k_ra8_ok) 0 else -1;
}

/// Accept and free ISO mbuf chains until BLE Audio ISO is supported.
pub fn ble_transport_to_ll_iso_impl(om_opt: ?*abi.OsMbuf) callconv(.c) i32 {
    if (om_opt) |om| {
        _ = hs_ops.mbuf_free_chain(om);
    }
    return 0;
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Apache NimBLE HCI transport adapter against the `ra8_ble` HCI ring.

const builtin = @import("builtin");
const std = @import("std");
const c = @import("c");

comptime {
    if (c.MYNEWT_VAL_BLE_TRANSPORT_EVT_SIZE < c.k_ble_hci_ra8_ble_evt_buf_max) {
        @compileError("MYNEWT_VAL_BLE_TRANSPORT_EVT_SIZE must fit full HCI events");
    }
}

const is_freestanding = builtin.os.tag == .freestanding;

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

var s_state: State = .idle;

var s_hci_mtx: if (is_freestanding) c.TX_MUTEX else void =
    if (is_freestanding) std.mem.zeroes(c.TX_MUTEX) else {};
var s_hci_mtx_ready: if (is_freestanding) u8 else void = if (is_freestanding) 0 else {};
var s_mtx_name: if (is_freestanding) [8]c.CHAR else void =
    if (is_freestanding) .{ 'b', 'l', 'e', '_', 'h', 'c', 'i', 0 } else {};

fn lockHci() void {
    if (!is_freestanding) return;
    if (s_hci_mtx_ready != 0 and c.tx_thread_identify() != null) {
        _ = c.tx_mutex_get(&s_hci_mtx, c.TX_WAIT_FOREVER);
    }
}

fn unlockHci() void {
    if (!is_freestanding) return;
    if (s_hci_mtx_ready != 0 and c.tx_thread_identify() != null) {
        _ = c.tx_mutex_put(&s_hci_mtx);
    }
}

fn internalEventCb(
    ctx: ?*anyopaque,
    evt_code: u8,
    params: [*c]const u8,
    params_len: u8,
) callconv(.c) void {
    _ = ctx;
    if (s_state != .running) return;
    if (params == null and params_len > 0) return;

    const raw = c.ble_transport_alloc_evt(0) orelse return;
    const hci_evt: [*]u8 = @ptrCast(raw);
    hci_evt[EvtLayout.off_code] = evt_code;
    hci_evt[EvtLayout.off_len] = params_len;
    if (params_len > 0) {
        const src: [*]const u8 = @ptrCast(params);
        @memcpy(hci_evt[EvtLayout.off_params .. EvtLayout.off_params + params_len], src[0..params_len]);
    }
    _ = c.ble_transport_to_hs_evt(raw);
}

fn internalAclCb(
    ctx: ?*anyopaque,
    handle: u16,
    payload: [*c]const u8,
    len: u16,
) callconv(.c) void {
    _ = ctx;
    if (s_state != .running) return;
    if (payload == null and len > 0) return;

    const om = c.ble_transport_alloc_acl_from_ll() orelse return;

    const hdr = [AclLayout.header_len]u8{
        @truncate(handle),
        @truncate(handle >> 8),
        @truncate(len),
        @truncate(len >> 8),
    };
    if (c.os_mbuf_append(om, &hdr, AclLayout.header_len) != 0) {
        _ = c.os_mbuf_free_chain(om);
        return;
    }
    if (len > 0 and c.os_mbuf_append(om, payload, len) != 0) {
        _ = c.os_mbuf_free_chain(om);
        return;
    }
    _ = c.ble_transport_to_hs_acl(om);
}

/// Attach inbound callbacks to `ra8_ble` and prepare adapter serialization.
pub export fn ble_hci_ra8_ble_init() callconv(.c) c.ra8_err_t {
    if (is_freestanding and s_hci_mtx_ready == 0) {
        if (c.tx_mutex_create(&s_hci_mtx, &s_mtx_name, c.TX_INHERIT) != c.TX_SUCCESS) {
            return c.k_ra8_err_not_initialized;
        }
        s_hci_mtx_ready = 1;
    }
    if (c.ra8_ble_attach_event_handler(internalEventCb, null) != c.k_ra8_ok) {
        return c.k_ra8_err_not_initialized;
    }
    if (c.ra8_ble_attach_acl_handler(internalAclCb, null) != c.k_ra8_ok) {
        return c.k_ra8_err_not_initialized;
    }
    s_state = .running;
    return c.k_ra8_ok;
}

/// Detach inbound callbacks from `ra8_ble`.
pub export fn ble_hci_ra8_ble_deinit() callconv(.c) c.ra8_err_t {
    s_state = .idle;
    _ = c.ra8_ble_attach_event_handler(null, null);
    _ = c.ra8_ble_attach_acl_handler(null, null);
    return c.k_ra8_ok;
}

/// Poll and dispatch inbound HCI traffic under the adapter TX/RX lock.
pub export fn ble_hci_ra8_ble_dispatch() callconv(.c) c.ra8_err_t {
    lockHci();
    const err = c.ra8_ble_dispatch();
    unlockHci();
    return err;
}

/// LL-side transport init hook called by NimBLE `ble_transport_init`.
pub export fn ble_transport_ll_init() callconv(.c) void {
    if (s_state != .running) {
        _ = ble_hci_ra8_ble_init();
    }
}

/// Forward an HCI command buffer from NimBLE host to `ra8_ble`.
pub export fn ble_transport_to_ll_cmd_impl(buf: ?*anyopaque) callconv(.c) c_int {
    const ptr = buf orelse return -1;
    const bytes: [*]const u8 = @ptrCast(ptr);
    const opcode: u16 = @as(u16, bytes[0]) | (@as(u16, bytes[1]) << 8);
    const params_len: u8 = bytes[2];
    const params: [*c]const u8 = if (params_len == 0) null else @ptrCast(&bytes[3]);

    lockHci();
    const err = c.ra8_ble_hci_send_command(opcode, params, params_len);
    unlockHci();
    c.ble_transport_free(ptr);
    return if (err == c.k_ra8_ok) 0 else -1;
}

/// Forward an ACL mbuf chain from NimBLE host to `ra8_ble`.
pub export fn ble_transport_to_ll_acl_impl(om_opt: ?*c.struct_os_mbuf) callconv(.c) c_int {
    const om = om_opt orelse return -1;
    const total = c.os_mbuf_len(om);
    if (total < AclLayout.header_len or total > c.k_ble_hci_ra8_ble_acl_buf_max) {
        _ = c.os_mbuf_free_chain(om);
        return -1;
    }

    var flat: [c.k_ble_hci_ra8_ble_acl_buf_max]u8 = undefined;
    if (c.os_mbuf_copydata(om, 0, @intCast(total), &flat) != 0) {
        _ = c.os_mbuf_free_chain(om);
        return -1;
    }
    _ = c.os_mbuf_free_chain(om);

    const handle: u16 = @as(u16, flat[AclLayout.off_handle_lo]) |
        (@as(u16, flat[AclLayout.off_handle_hi]) << 8);
    const len: u16 = @as(u16, flat[AclLayout.off_len_lo]) |
        (@as(u16, flat[AclLayout.off_len_hi]) << 8);
    if (len + AclLayout.header_len > total) {
        return -1;
    }

    const payload: [*c]const u8 = if (len == 0) null else @ptrCast(&flat[AclLayout.off_payload]);
    lockHci();
    const err = c.ra8_ble_hci_send_acl_data(handle, payload, len);
    unlockHci();
    return if (err == c.k_ra8_ok) 0 else -1;
}

/// Accept and free ISO mbuf chains until BLE Audio ISO is supported.
pub export fn ble_transport_to_ll_iso_impl(om_opt: ?*c.struct_os_mbuf) callconv(.c) c_int {
    if (om_opt) |om| {
        _ = c.os_mbuf_free_chain(om);
    }
    return 0;
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for BLE (RA8FW-759). Framing and dispatch are in internal/ble.zig; this file owns
//! the one transport state, the callbacks and the log lines.

const common = @import("hal_common.zig");
const ble = @import("internal/ble.zig");

const tag = "BLE";
const ok = common.ok;
const err_no_mem: u16 = 0x102;

const EventFn = *const fn (ctx: ?*anyopaque, code: u8, params: [*]const u8, len: u8) callconv(.c) void;
const AclFn = *const fn (ctx: ?*anyopaque, handle: u16, payload: [*]const u8, len: u16) callconv(.c) void;

pub const state_slot = common.SharedVar(ble.State, "__ra8_hal_ble_state", .{});
pub const bound_slot = common.SharedVar(ble.Transport, "__ra8_hal_ble_bound", .{});
pub const loopback_slot = common.SharedVar(bool, "__ra8_hal_ble_loopback", false);
pub const evt_fn_slot = common.SharedVar(?EventFn, "__ra8_hal_ble_evt_fn", null);
pub const evt_ctx_slot = common.SharedVar(?*anyopaque, "__ra8_hal_ble_evt_ctx", null);
pub const acl_fn_slot = common.SharedVar(?AclFn, "__ra8_hal_ble_acl_fn", null);
pub const acl_ctx_slot = common.SharedVar(?*anyopaque, "__ra8_hal_ble_acl_ctx", null);

fn loopbackActive() bool {
    return if (comptime common.hosted) loopback_slot.ptr().* else false;
}

fn transportBound() bool {
    return bound_slot.ptr().*.send != null or loopbackActive();
}

const Sink = struct {
    pub fn event(_: Sink, code: u8, params: []const u8) void {
        if (evt_fn_slot.ptr().*) |f| f(evt_ctx_slot.ptr().*, code, params.ptr, @intCast(params.len));
    }
    pub fn acl(_: Sink, handle: u16, payload: []const u8) void {
        if (acl_fn_slot.ptr().*) |f| f(acl_ctx_slot.ptr().*, handle, payload.ptr, @intCast(payload.len));
    }
};

fn errOf(s: ble.Status) u16 {
    return switch (s) {
        .ok => ok,
        .invalid_arg => common.err_invalid_arg,
        .not_supported => common.err_not_supported,
    };
}

/// RA8_CHECK_NULL_PTR: log the message, return null_ptr.
fn bytes(p: ?[*]const u8, len: usize) []const u8 {
    return if (p) |q| q[0..len] else &.{};
}

pub fn ra8_ble_open(cfg: ?*const ble.Config) u16 {
    const c = cfg orelse return common.nullPtr(tag, "cfg must not be NULL");
    const s = ble.cfgCheck(c.*);
    if (s != .ok) return errOf(s);
    if (state_slot.ptr().*.open) return common.err_invalid_arg;
    state_slot.ptr().*.open = true;
    state_slot.ptr().*.reset();
    common.logInfo(tag, "BLE HCI transport open");
    return ok;
}

pub fn ra8_ble_close() u16 {
    if (!state_slot.ptr().*.open) return common.err_invalid_arg;
    state_slot.ptr().*.open = false;
    loopback_slot.ptr().* = false;
    common.logInfo(tag, "BLE HCI transport closed");
    return ok;
}

pub fn ra8_ble_bind_transport(transport: ?*const ble.Transport) u16 {
    const t = transport orelse return common.nullPtr(tag, "transport must not be NULL");
    if (t.send == null) return common.nullPtr(tag, "transport.send must not be NULL");
    bound_slot.ptr().* = t.*;
    loopback_slot.ptr().* = false;
    return ok;
}

pub fn ra8_ble_unbind_transport() u16 {
    bound_slot.ptr().* = .{};
    loopback_slot.ptr().* = false;
    return ok;
}

pub fn ra8_ble_rx_push(h4_pkt: ?[*]const u8, len: u16) u16 {
    const pkt = h4_pkt orelse return common.nullPtr(tag, "h4_pkt must not be NULL");
    if (!state_slot.ptr().*.open or !transportBound()) return common.err_not_initialized;
    return switch (state_slot.ptr().*.pushRx(pkt[0..len])) {
        .ok => ok,
        .invalid_arg => common.err_invalid_arg,
        .no_mem => err_no_mem,
    };
}

pub fn ra8_ble_hci_send_command(opcode: u16, params: ?[*]const u8, params_len: u8) u16 {
    if (!state_slot.ptr().*.open) return common.err_not_initialized;
    if (params == null and params_len > 0) return common.err_null_ptr;
    if (bound_slot.ptr().*.send) |send_fn| {
        var frame: [ble.max_cmd_packet]u8 = @splat(0);
        const total = ble.frameCommand(&frame, opcode, bytes(params, params_len));
        return send_fn(bound_slot.ptr().*.ctx, &frame, total);
    }
    if (loopbackActive()) {
        state_slot.ptr().*.sendCommand(opcode, bytes(params, params_len));
        return ok;
    }
    return common.err_not_initialized;
}

pub fn ra8_ble_hci_send_acl_data(handle: u16, payload: ?[*]const u8, len: u16) u16 {
    if (!state_slot.ptr().*.open) return common.err_not_initialized;
    if (payload == null and len > 0) return common.err_null_ptr;
    if (len > ble.max_acl_payload) return common.err_invalid_arg;
    if (bound_slot.ptr().*.send) |send_fn| {
        var frame: [ble.max_acl_packet]u8 = @splat(0);
        const total = ble.frameAcl(&frame, handle, bytes(payload, len));
        return send_fn(bound_slot.ptr().*.ctx, &frame, total);
    }
    if (loopbackActive()) {
        state_slot.ptr().*.sendAcl(handle, bytes(payload, len));
        return ok;
    }
    return common.err_not_initialized;
}

pub fn ra8_ble_attach_event_handler(f: ?EventFn, ctx: ?*anyopaque) u16 {
    evt_fn_slot.ptr().* = f;
    evt_ctx_slot.ptr().* = ctx;
    return ok;
}

pub fn ra8_ble_attach_acl_handler(f: ?AclFn, ctx: ?*anyopaque) u16 {
    acl_fn_slot.ptr().* = f;
    acl_ctx_slot.ptr().* = ctx;
    return ok;
}

pub fn ra8_ble_dispatch() u16 {
    if (!state_slot.ptr().*.open or !transportBound()) return common.err_not_initialized;
    if (bound_slot.ptr().*.poll) |poll_fn| {
        const poll_err = poll_fn(bound_slot.ptr().*.ctx);
        if (poll_err != ok) return poll_err;
    }
    return errOf(state_slot.ptr().*.dispatch(Sink{}));
}

pub fn ra8_ble_set_random_address(addr: ?[*]const u8) u16 {
    const a = addr orelse return common.nullPtr(tag, "addr must not be NULL");
    return ra8_ble_hci_send_command(ble.op_random_address, a, ble.addr_bytes);
}

pub fn ra8_ble_set_advertising_data(data: ?[*]const u8, len: u8) u16 {
    if (len > ble.adv_data_max) return common.err_invalid_arg;
    if (data == null and len > 0) return common.err_null_ptr;
    var buf: [1 + ble.adv_data_max]u8 = @splat(0);
    buf[0] = len;
    @memcpy(buf[1 .. 1 + len], bytes(data, len));
    return ra8_ble_hci_send_command(ble.op_adv_data, &buf, 1 + ble.adv_data_max);
}

pub fn ra8_ble_set_advertising_enable(enable: u8) u16 {
    const param = [1]u8{@intFromBool(enable != 0)};
    return ra8_ble_hci_send_command(ble.op_adv_enable, &param, 1);
}

pub fn ra8_ble_scan_start(active: u8, interval: u16, window: u16) u16 {
    if (!ble.scanWindowOk(interval, window)) return common.err_invalid_arg;
    if (!state_slot.ptr().*.open) return common.err_not_initialized;
    const params = ble.scanParams(active, interval, window);
    const err = ra8_ble_hci_send_command(ble.op_scan_params, &params, params.len);
    if (err != ok) return err;
    const enable = [2]u8{ 1, 0 };
    return ra8_ble_hci_send_command(ble.op_scan_enable, &enable, enable.len);
}

/// RA8_TEST_HELPER: host-only opt-in enabling in-memory loopback transport.
pub fn testBindLoopback() u16 {
    bound_slot.ptr().* = .{};
    loopback_slot.ptr().* = true;
    return ok;
}

/// Test-only helper exported for host integration tests.
pub fn testResetCapture() void {
    state_slot.ptr().*.reset();
}

/// RA8_TEST_HELPER: NULL or empty leaves the cursor alone.
pub fn testInjectRx(data: ?[*]const u8, len: u16) void {
    const d = data orelse return;
    state_slot.ptr().*.inject(d[0..len]);
}

/// RA8_TEST_HELPER: the capture buffer, with its length when asked.
pub fn testTxCapture(out_len: ?*u16) [*]const u8 {
    if (out_len) |p| p.* = state_slot.ptr().*.tx_len;
    return &state_slot.ptr().*.tx;
}

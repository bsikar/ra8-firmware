// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const hci_ra8 = @import("ble_hci_ra8_ble");
const abi = hci_ra8.abi;

var mock_evt_cb: ?*const fn (?*anyopaque, u8, [*c]const u8, u8) callconv(.c) void = null;
var mock_evt_ctx: ?*anyopaque = null;
var mock_acl_cb: ?*const fn (?*anyopaque, u16, [*c]const u8, u16) callconv(.c) void = null;
var mock_acl_ctx: ?*anyopaque = null;
var mock_sent_opcode: u16 = 0;
var mock_sent_cmd_len: u8 = 0;
var mock_sent_acl_handle: u16 = 0;
var mock_sent_acl_len: u16 = 0;
var mock_hs_evt_buf: [abi.evt_buf_max]u8 = @splat(0);
var mock_hs_evt_called: u32 = 0;
var mock_hs_acl_called: u32 = 0;
var mock_dispatch_calls: u32 = 0;
var mock_mbuf_storage: [abi.acl_buf_max]u8 = @splat(0);
var mock_mbuf: abi.OsMbuf = .{};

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

export fn ble_transport_alloc_evt(_: c_int) callconv(.c) ?*anyopaque {
    return &mock_hs_evt_buf;
}

export fn ble_transport_free(_: ?*anyopaque) callconv(.c) void {}

export fn ble_transport_to_hs_evt(_: ?*anyopaque) callconv(.c) c_int {
    mock_hs_evt_called += 1;
    return 0;
}

export fn ble_transport_alloc_acl_from_ll() callconv(.c) ?*abi.OsMbuf {
    mock_mbuf = .{ .om_data = &mock_mbuf_storage, .om_len = 0 };
    return &mock_mbuf;
}

export fn ble_transport_to_hs_acl(_: ?*abi.OsMbuf) callconv(.c) c_int {
    mock_hs_acl_called += 1;
    return 0;
}

export fn os_mbuf_append(om_opt: ?*abi.OsMbuf, data_opt: ?*const anyopaque, len: u16) callconv(.c) c_int {
    const om = om_opt orelse return -1;
    const data = data_opt orelse return if (len == 0) 0 else -1;
    if (@as(usize, om.om_len) + @as(usize, len) > mock_mbuf_storage.len) return -1;
    const src: [*]const u8 = @ptrCast(data);
    @memcpy(mock_mbuf_storage[om.om_len .. om.om_len + len], src[0..len]);
    om.om_len += len;
    return 0;
}

export fn os_mbuf_copydata(om_opt: ?*const abi.OsMbuf, off: c_int, len: c_int, dst_opt: ?*anyopaque) callconv(.c) c_int {
    const om = om_opt orelse return -1;
    const dst = dst_opt orelse return -1;
    if (off < 0 or len < 0) return -1;
    const uoff: usize = @intCast(off);
    const ulen: usize = @intCast(len);
    if (uoff + ulen > om.om_len) return -1;
    const out: [*]u8 = @ptrCast(dst);
    @memcpy(out[0..ulen], mock_mbuf_storage[uoff .. uoff + ulen]);
    return 0;
}

export fn os_mbuf_len(om_opt: ?*const abi.OsMbuf) callconv(.c) u16 {
    const om = om_opt orelse return 0;
    return om.om_len;
}

export fn os_mbuf_free_chain(_: ?*abi.OsMbuf) callconv(.c) c_int {
    return 0;
}

export fn ra8_ble_attach_event_handler(
    fn_ptr: ?*const fn (?*anyopaque, u8, [*c]const u8, u8) callconv(.c) void,
    ctx: ?*anyopaque,
) callconv(.c) u16 {
    mock_evt_cb = fn_ptr;
    mock_evt_ctx = ctx;
    return abi.k_ra8_ok;
}

export fn ra8_ble_attach_acl_handler(
    fn_ptr: ?*const fn (?*anyopaque, u16, [*c]const u8, u16) callconv(.c) void,
    ctx: ?*anyopaque,
) callconv(.c) u16 {
    mock_acl_cb = fn_ptr;
    mock_acl_ctx = ctx;
    return abi.k_ra8_ok;
}

export fn ra8_ble_dispatch() callconv(.c) u16 {
    mock_dispatch_calls += 1;
    return abi.k_ra8_ok;
}

export fn ra8_ble_hci_send_command(opcode: u16, _: [*c]const u8, params_len: u8) callconv(.c) u16 {
    mock_sent_opcode = opcode;
    mock_sent_cmd_len = params_len;
    return abi.k_ra8_ok;
}

export fn ra8_ble_hci_send_acl_data(handle: u16, _: [*c]const u8, len: u16) callconv(.c) u16 {
    mock_sent_acl_handle = handle;
    mock_sent_acl_len = len;
    return abi.k_ra8_ok;
}

test "ble_hci_ra8_ble init, command, acl, callbacks, and deinit" {
    resetMocks();
    try std.testing.expectEqual(abi.k_ra8_ok, hci_ra8.ble_hci_ra8_ble_init());
    try std.testing.expect(mock_evt_cb != null);
    try std.testing.expect(mock_acl_cb != null);

    var cmd = [_]u8{ 0x03, 0x0C, 0x01, 0xAA };
    try std.testing.expectEqual(@as(c_int, 0), hci_ra8.ble_transport_to_ll_cmd_impl(&cmd));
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
    try std.testing.expectEqual(@as(c_int, 0), hci_ra8.ble_transport_to_ll_acl_impl(&mock_mbuf));
    try std.testing.expectEqual(@as(u16, 0x0042), mock_sent_acl_handle);
    try std.testing.expectEqual(@as(u16, 2), mock_sent_acl_len);

    try std.testing.expectEqual(abi.k_ra8_ok, hci_ra8.ble_hci_ra8_ble_dispatch());
    try std.testing.expectEqual(@as(u32, 1), mock_dispatch_calls);

    try std.testing.expectEqual(abi.k_ra8_ok, hci_ra8.ble_hci_ra8_ble_deinit());
    try std.testing.expect(mock_evt_cb == null);
    try std.testing.expect(mock_acl_cb == null);
}

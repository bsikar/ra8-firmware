// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const alloc = @import("nimble_port_alloc");
const c6link = @import("ble_hci_c6link");

var mock_crit_calls: u32 = 0;

export fn ble_npl_hw_enter_critical() callconv(.c) u32 {
    mock_crit_calls += 1;
    return mock_crit_calls;
}

export fn ble_npl_hw_exit_critical(ctx: u32) callconv(.c) void {
    _ = ctx;
}

var mock_c6_open: bool = true;
var mock_bt_started: bool = false;
var mock_bt_stop_calls: u32 = 0;
var mock_rx_cb: ?c6link.HciRxFn = null;
var mock_rx_ctx: ?*anyopaque = null;
var mock_transport: ?c6link.BleTransport = null;
var mock_sent_len: u16 = 0;
var mock_sent_buf: [64]u8 = @splat(0);
var mock_pushed_len: u16 = 0;
var mock_pushed_buf: [64]u8 = @splat(0);
var mock_poll_err: u16 = c6link.k_ra8_ok;
var mock_poll_rx_frame: ?[]const u8 = null;

fn resetMocks() void {
    mock_crit_calls = 0;
    mock_c6_open = true;
    mock_bt_started = false;
    mock_bt_stop_calls = 0;
    mock_rx_cb = null;
    mock_rx_ctx = null;
    mock_transport = null;
    mock_sent_len = 0;
    mock_pushed_len = 0;
    mock_poll_err = c6link.k_ra8_ok;
    mock_poll_rx_frame = null;
}

export fn ra8_c6link_is_open(link: *const anyopaque) callconv(.c) bool {
    _ = link;
    return mock_c6_open;
}

export fn ra8_c6link_bt_start(link: *anyopaque) callconv(.c) u16 {
    _ = link;
    mock_bt_started = true;
    return c6link.k_ra8_ok;
}

export fn ra8_c6link_bt_stop(link: *anyopaque) callconv(.c) u16 {
    _ = link;
    mock_bt_stop_calls += 1;
    mock_bt_started = false;
    return c6link.k_ra8_ok;
}

export fn ra8_c6link_set_hci_rx(link: *anyopaque, cb: ?c6link.HciRxFn, ctx: ?*anyopaque) callconv(.c) u16 {
    _ = link;
    mock_rx_cb = cb;
    mock_rx_ctx = ctx;
    return c6link.k_ra8_ok;
}

export fn ra8_c6link_hci_send(link: *anyopaque, h4_pkt: ?[*]const u8, len: u16) callconv(.c) u16 {
    _ = link;
    const pkt = h4_pkt orelse return c6link.k_ra8_err_null_ptr;
    const n: usize = @min(len, mock_sent_buf.len);
    @memcpy(mock_sent_buf[0..n], pkt[0..n]);
    mock_sent_len = len;
    return c6link.k_ra8_ok;
}

export fn ra8_c6link_poll(link: *anyopaque, max_transactions: u16, stats: ?*c6link.C6LinkStats) callconv(.c) u16 {
    _ = link;
    _ = max_transactions;
    if (stats) |s| s.events += 1;
    if (mock_poll_rx_frame) |frame| {
        if (mock_rx_cb) |cb| {
            cb(mock_rx_ctx, frame.ptr, @intCast(frame.len));
        }
    }
    return mock_poll_err;
}

export fn ra8_ble_bind_transport(transport: *const c6link.BleTransport) callconv(.c) u16 {
    mock_transport = transport.*;
    return c6link.k_ra8_ok;
}

export fn ra8_ble_unbind_transport() callconv(.c) u16 {
    mock_transport = null;
    return c6link.k_ra8_ok;
}

export fn ra8_ble_rx_push(h4_pkt: ?[*]const u8, len: u16) callconv(.c) u16 {
    const pkt = h4_pkt orelse return c6link.k_ra8_err_null_ptr;
    const n: usize = @min(len, mock_pushed_buf.len);
    @memcpy(mock_pushed_buf[0..n], pkt[0..n]);
    mock_pushed_len = len;
    return c6link.k_ra8_ok;
}

export fn ra8_log_emit_error_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void {
    _ = tag;
    _ = message;
    _ = value;
}

test "nimble_port_alloc aligns, coalesces, and preserves bytes across realloc" {
    var heap: alloc.Heap = .{};
    const p1 = heap.mallocLocked(alloc.Heap.alignSize(0)) orelse return error.OutOfMemory;
    const p2 = heap.mallocLocked(alloc.Heap.alignSize(13)) orelse return error.OutOfMemory;
    try std.testing.expect(@intFromPtr(p1) % alloc.align_bytes == 0);
    try std.testing.expect(@intFromPtr(p2) % alloc.align_bytes == 0);
    try std.testing.expect(@intFromPtr(p2) >= @intFromPtr(p1) + 8);

    const bytes2: [*]u8 = @ptrCast(p2);
    bytes2[0] = 0xAA;
    bytes2[1] = 0x55;
    bytes2[12] = 0xCC;

    const p2_shrunk = heap.reallocLocked(p2, 8) orelse return error.OutOfMemory;
    try std.testing.expectEqual(p2, p2_shrunk);

    heap.freeLocked(p1);
    const p2_grown = heap.reallocLocked(p2_shrunk, 128) orelse return error.OutOfMemory;
    const grown_bytes: [*]const u8 = @ptrCast(p2_grown);
    try std.testing.expectEqual(@as(u8, 0xAA), grown_bytes[0]);
    try std.testing.expectEqual(@as(u8, 0x55), grown_bytes[1]);

    heap.freeLocked(p2_grown);
    const full = heap.mallocLocked(alloc.pool_bytes) orelse return error.CoalesceFailed;
    heap.freeLocked(full);

    const c_ptr = alloc.nimble_port_malloc(24) orelse return error.OutOfMemory;
    const c_grown = alloc.nimble_port_realloc(c_ptr, 64) orelse return error.OutOfMemory;
    try std.testing.expect(alloc.nimble_port_realloc(c_grown, 0) == null);
    try std.testing.expect(mock_crit_calls >= 3);
}

test "ble_hci_c6link init, send, poll, and deinit lifecycle" {
    resetMocks();
    try std.testing.expect(!c6link.ble_hci_c6link_is_bound());
    try std.testing.expectEqual(c6link.k_ra8_err_null_ptr, c6link.ble_hci_c6link_init(null));

    var dummy_link: u32 = 0x12345678;
    mock_c6_open = false;
    try std.testing.expectEqual(c6link.k_ra8_err_not_initialized, c6link.ble_hci_c6link_init(&dummy_link));
    try std.testing.expect(!c6link.ble_hci_c6link_is_bound());

    mock_c6_open = true;
    try std.testing.expectEqual(c6link.k_ra8_ok, c6link.ble_hci_c6link_init(&dummy_link));
    try std.testing.expect(c6link.ble_hci_c6link_is_bound());
    try std.testing.expect(mock_bt_started);
    try std.testing.expect(mock_rx_cb != null);
    const tp = mock_transport orelse return error.NotBound;

    const hci_cmd = [_]u8{ 0x01, 0x03, 0x0C, 0x00 };
    try std.testing.expectEqual(c6link.k_ra8_ok, tp.send(tp.ctx, &hci_cmd, hci_cmd.len));
    try std.testing.expectEqual(@as(u16, hci_cmd.len), mock_sent_len);
    try std.testing.expectEqualSlices(u8, &hci_cmd, mock_sent_buf[0..hci_cmd.len]);

    const hci_evt = [_]u8{ 0x04, 0x0E, 0x04, 0x01, 0x03, 0x0C, 0x00 };
    mock_poll_rx_frame = &hci_evt;
    mock_poll_err = c6link.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c6link.k_ra8_ok, tp.poll(tp.ctx));
    try std.testing.expectEqual(@as(u16, hci_evt.len), mock_pushed_len);
    try std.testing.expectEqualSlices(u8, &hci_evt, mock_pushed_buf[0..hci_evt.len]);

    try std.testing.expectEqual(c6link.k_ra8_ok, c6link.ble_hci_c6link_deinit());
    try std.testing.expect(!c6link.ble_hci_c6link_is_bound());
    try std.testing.expect(!mock_bt_started);
    try std.testing.expectEqual(@as(u32, 1), mock_bt_stop_calls);
}

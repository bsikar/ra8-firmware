//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `priv_c6link_rpc_event` over native `ra8_c6proto.schema.RpcMessage`.

const std = @import("std");
const ra8_c6proto = @import("ra8_c6proto");
const event_abi = @import("event_abi");
const c = @import("c6link_rpc_h");

const schema = ra8_c6proto.schema;

const Seen = struct {
    emits: usize = 0,
    link: ?*c.fw_c6link_t = null,
    ev: c.fw_c6link_event_t = std.mem.zeroes(c.fw_c6link_event_t),
};

var seen: Seen = .{};

export fn priv_c6link_emit(link: ?*c.fw_c6link_t, ev: ?*const c.fw_c6link_event_t) callconv(.c) void {
    seen.emits += 1;
    seen.link = link;
    seen.ev = ev.?.*;
}

fn run(msg: *const schema.RpcMessage) !c.fw_c6link_event_t {
    var link = std.mem.zeroes(c.fw_c6link_t);
    seen = .{};
    event_abi.priv_c6link_rpc_event(&link, msg);
    try std.testing.expectEqual(@as(usize, 1), seen.emits);
    try std.testing.expectEqual(@as(?*c.fw_c6link_t, &link), seen.link);
    return seen.ev;
}

test "boot event carries reset reason" {
    const msg = schema.RpcMessage.initEvent(0, .{ .esp_init = .{ .cp_reset_reason = 9 } });
    const ev = try run(&msg);
    try std.testing.expectEqual(@as(c.fw_c6link_event_kind_t, c.k_ra8_c6link_event_boot), ev.kind);
    try std.testing.expectEqual(@as(u32, 9), ev.reset_reason);
}

test "connected event copies ssid, channel and bssid" {
    var inner: schema.WifiEventStaConnected = .{ .channel = 11 };
    try inner.ssid.copyFrom("lab");
    try inner.bssid.copyFrom(&.{ 1, 2, 3, 4, 5, 6 });
    const msg = schema.RpcMessage.initEvent(0, .{ .sta_connected = .{ .sta_connected = inner } });
    const ev = try run(&msg);
    try std.testing.expectEqual(@as(c.fw_c6link_event_kind_t, c.k_ra8_c6link_event_sta_connected), ev.kind);
    try std.testing.expectEqual(@as(u8, 3), ev.ssid_len);
    try std.testing.expectEqualStrings("lab", ev.ssid[0..3]);
    try std.testing.expectEqual(@as(u8, 11), ev.channel);
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4, 5, 6 }, &ev.bssid.octet);
}

test "disconnected event copies ssid, reason, rssi and bssid" {
    var inner: schema.WifiEventStaDisconnected = .{ .reason = 201, .rssi = -72 };
    try inner.ssid.copyFrom("gone");
    try inner.bssid.copyFrom(&.{ 6, 5, 4, 3, 2, 1 });
    const msg = schema.RpcMessage.initEvent(0, .{ .sta_disconnected = .{ .sta_disconnected = inner } });
    const ev = try run(&msg);
    try std.testing.expectEqual(@as(c.fw_c6link_event_kind_t, c.k_ra8_c6link_event_sta_disconnected), ev.kind);
    try std.testing.expectEqual(@as(u8, 4), ev.ssid_len);
    try std.testing.expectEqual(@as(u16, 201), ev.reason);
    try std.testing.expectEqual(@as(i8, -72), ev.rssi);
    try std.testing.expectEqualSlices(u8, &.{ 6, 5, 4, 3, 2, 1 }, &ev.bssid.octet);
}

test "wifi_event_no_args and scan_done events" {
    const wifi_msg = schema.RpcMessage.initEvent(0, .{ .wifi_event_no_args = .{ .event_id = 42 } });
    const wifi_ev = try run(&wifi_msg);
    try std.testing.expectEqual(@as(c.fw_c6link_event_kind_t, c.k_ra8_c6link_event_wifi), wifi_ev.kind);
    try std.testing.expectEqual(@as(i32, 42), wifi_ev.wifi_event_id);

    var link = std.mem.zeroes(c.fw_c6link_t);
    seen = .{};
    const scan_msg = schema.RpcMessage.initEvent(0, .{ .sta_scan_done = .{} });
    event_abi.priv_c6link_rpc_event(&link, &scan_msg);
    try std.testing.expect(link.scan_done);
    try std.testing.expectEqual(@as(c.fw_c6link_event_kind_t, c.k_ra8_c6link_event_scan_done), seen.ev.kind);
}

test "missing body emits kind only; null and unmodelled events emit nothing" {
    const hollow = schema.RpcMessage.initEvent(0, .{ .sta_connected = .{} });
    const ev = try run(&hollow);
    try std.testing.expectEqual(@as(c.fw_c6link_event_kind_t, c.k_ra8_c6link_event_sta_connected), ev.kind);
    try std.testing.expectEqual(@as(u8, 0), ev.ssid_len);

    var link = std.mem.zeroes(c.fw_c6link_t);
    seen = .{};
    event_abi.priv_c6link_rpc_event(null, &hollow);
    event_abi.priv_c6link_rpc_event(&link, null);
    const hb = schema.RpcMessage.initEvent(0, .{ .heartbeat = .{ .hb_num = 1 } });
    event_abi.priv_c6link_rpc_event(&link, &hb);
    try std.testing.expectEqual(@as(usize, 0), seen.emits);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Event dispatch over native `c6proto.schema.RpcMessage`.

const std = @import("std");
const c6proto = @import("c6proto");
const event_abi = @import("c6link_lib").event;
const c = @import("c6link_rpc_h");

const schema = c6proto.schema;

const Seen = struct {
    emits: usize = 0,
    ev: c.Event = std.mem.zeroes(c.Event),
};

var seen: Seen = .{};

fn onEvent(_: ?*anyopaque, ev: ?*const c.Event) callconv(.c) void {
    seen.emits += 1;
    seen.ev = ev.?.*;
}

fn run(msg: *const schema.RpcMessage) !c.Event {
    var link = std.mem.zeroes(c.Link);
    link.event_cb = onEvent;
    seen = .{};
    event_abi.dispatch(&link, msg);
    try std.testing.expectEqual(@as(usize, 1), seen.emits);
    return seen.ev;
}

test "boot event carries reset reason" {
    const msg = schema.RpcMessage.initEvent(0, .{ .esp_init = .{ .cp_reset_reason = 9 } });
    const ev = try run(&msg);
    try std.testing.expectEqual(@as(c.EventKind, c.k_ra8_c6link_event_boot), ev.kind);
    try std.testing.expectEqual(@as(u32, 9), ev.reset_reason);
}

test "connected event copies ssid, channel and bssid" {
    var inner: schema.WifiEventStaConnected = .{ .channel = 11 };
    try inner.ssid.copyFrom("lab");
    try inner.bssid.copyFrom(&.{ 1, 2, 3, 4, 5, 6 });
    const msg = schema.RpcMessage.initEvent(0, .{ .sta_connected = .{ .sta_connected = inner } });
    const ev = try run(&msg);
    try std.testing.expectEqual(@as(c.EventKind, c.k_ra8_c6link_event_sta_connected), ev.kind);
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
    try std.testing.expectEqual(@as(c.EventKind, c.k_ra8_c6link_event_sta_disconnected), ev.kind);
    try std.testing.expectEqual(@as(u8, 4), ev.ssid_len);
    try std.testing.expectEqualStrings("gone", ev.ssid[0..4]);
    try std.testing.expectEqual(@as(u16, 201), ev.reason);
    try std.testing.expectEqual(@as(i8, -72), ev.rssi);
    try std.testing.expectEqualSlices(u8, &.{ 6, 5, 4, 3, 2, 1 }, &ev.bssid.octet);
}

test "scan done sets link flag and emits scan_done event" {
    var link = std.mem.zeroes(c.Link);
    link.event_cb = onEvent;
    seen = .{};
    const msg = schema.RpcMessage.initEvent(0, .{ .sta_scan_done = .{} });
    event_abi.dispatch(&link, &msg);
    try std.testing.expect(link.scan_done);
    try std.testing.expectEqual(@as(usize, 1), seen.emits);
    try std.testing.expectEqual(@as(c.EventKind, c.k_ra8_c6link_event_scan_done), seen.ev.kind);
}

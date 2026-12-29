//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Decode native `c6proto.schema.RpcMessage` event announcements and emit
//! each modelled event through `emitAbi`.

const std = @import("std");
const c6proto = @import("c6proto");
const emit_mod = @import("fw_c6link_emit.zig");
const field = @import("fw_c6link_field.zig");
const header = @import("c6link_rpc_api.zig");

const c = header.c;
const schema = c6proto.schema;

fn decode(ev: *c.Event, msg: *const schema.RpcMessage) bool {
    const event = switch (msg.payload) {
        .event => |e| e,
        else => return false,
    };
    switch (event) {
        .esp_init => |body| {
            ev.kind = c.ra8_c6link_event_boot;
            ev.reset_reason = body.cp_reset_reason;
        },
        .sta_connected => |body| {
            ev.kind = c.ra8_c6link_event_sta_connected;
            if (body.sta_connected) |inner| {
                ev.ssid_len = field.copyStrSlice(&ev.ssid, inner.ssid.slice());
                ev.channel = @truncate(inner.channel);
                _ = field.copyMacSlice(@ptrCast(&ev.bssid), inner.bssid.slice());
            }
        },
        .sta_disconnected => |body| {
            ev.kind = c.ra8_c6link_event_sta_disconnected;
            if (body.sta_disconnected) |inner| {
                ev.ssid_len = field.copyStrSlice(&ev.ssid, inner.ssid.slice());
                ev.reason = @truncate(inner.reason);
                ev.rssi = @truncate(inner.rssi);
                _ = field.copyMacSlice(@ptrCast(&ev.bssid), inner.bssid.slice());
            }
        },
        .wifi_event_no_args => |body| {
            ev.kind = c.ra8_c6link_event_wifi;
            ev.wifi_event_id = body.event_id;
        },
        .sta_scan_done => ev.kind = c.ra8_c6link_event_scan_done,
        else => return false,
    }
    return true;
}

/// Dispatch one decoded event message to the link callback.
pub fn dispatch(link: *c.Link, msg: *const schema.RpcMessage) void {
    if (msg.msg_id == .event_sta_scan_done) link.scan_done = true;
    var ev: c.Event = .{};
    if (decode(&ev, msg)) emit_mod.emit(link, &ev);
}

test {
    std.testing.refAllDecls(abi_tests);
}

const abi_self = @This();

const abi_tests = struct {
    const event_abi = abi_self;

    const t_schema = c6proto.schema;

    const Seen = struct {
        emits: usize = 0,
        ev: c.Event = .{},
    };

    var seen: Seen = .{};

    fn onEvent(_: ?*anyopaque, ev: ?*const c.Event) void {
        seen.emits += 1;
        seen.ev = ev.?.*;
    }

    fn run(msg: *const t_schema.RpcMessage) !c.Event {
        var link: c.Link = .{};
        link.event_cb = onEvent;
        seen = .{};
        event_abi.dispatch(&link, msg);
        try std.testing.expectEqual(@as(usize, 1), seen.emits);
        return seen.ev;
    }

    test "boot event carries reset reason" {
        const msg = t_schema.RpcMessage.initEvent(0, .{ .esp_init = .{ .cp_reset_reason = 9 } });
        const ev = try run(&msg);
        try std.testing.expectEqual(@as(c.EventKind, c.ra8_c6link_event_boot), ev.kind);
        try std.testing.expectEqual(@as(u32, 9), ev.reset_reason);
    }

    test "connected event copies ssid, channel and bssid" {
        var inner: t_schema.WifiEventStaConnected = .{ .channel = 11 };
        try inner.ssid.copyFrom("lab");
        try inner.bssid.copyFrom(&.{ 1, 2, 3, 4, 5, 6 });
        const msg = t_schema.RpcMessage.initEvent(0, .{ .sta_connected = .{ .sta_connected = inner } });
        const ev = try run(&msg);
        try std.testing.expectEqual(@as(c.EventKind, c.ra8_c6link_event_sta_connected), ev.kind);
        try std.testing.expectEqual(@as(u8, 3), ev.ssid_len);
        try std.testing.expectEqualStrings("lab", ev.ssid[0..3]);
        try std.testing.expectEqual(@as(u8, 11), ev.channel);
        try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4, 5, 6 }, &ev.bssid.octet);
    }

    test "disconnected event copies ssid, reason, rssi and bssid" {
        var inner: t_schema.WifiEventStaDisconnected = .{ .reason = 201, .rssi = -72 };
        try inner.ssid.copyFrom("gone");
        try inner.bssid.copyFrom(&.{ 6, 5, 4, 3, 2, 1 });
        const msg = t_schema.RpcMessage.initEvent(0, .{ .sta_disconnected = .{ .sta_disconnected = inner } });
        const ev = try run(&msg);
        try std.testing.expectEqual(@as(c.EventKind, c.ra8_c6link_event_sta_disconnected), ev.kind);
        try std.testing.expectEqual(@as(u8, 4), ev.ssid_len);
        try std.testing.expectEqualStrings("gone", ev.ssid[0..4]);
        try std.testing.expectEqual(@as(u16, 201), ev.reason);
        try std.testing.expectEqual(@as(i8, -72), ev.rssi);
        try std.testing.expectEqualSlices(u8, &.{ 6, 5, 4, 3, 2, 1 }, &ev.bssid.octet);
    }

    test "scan done sets link flag and emits scan_done event" {
        var link: c.Link = .{};
        link.event_cb = onEvent;
        seen = .{};
        const msg = t_schema.RpcMessage.initEvent(0, .{ .sta_scan_done = .{} });
        event_abi.dispatch(&link, &msg);
        try std.testing.expect(link.scan_done);
        try std.testing.expectEqual(@as(usize, 1), seen.emits);
        try std.testing.expectEqual(@as(c.EventKind, c.ra8_c6link_event_scan_done), seen.ev.kind);
    }
};

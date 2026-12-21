//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Decode native `ra8_c6proto.schema.RpcMessage` event announcements and emit
//! each modelled event through `priv_c6link_emit`.

const std = @import("std");
const ra8_c6proto = @import("ra8_c6proto");
const field = @import("fw_c6link_field.zig");
const header = @import("c6link_rpc_c.zig");

const c = header.c;
const schema = ra8_c6proto.schema;

fn decode(ev: *c.fw_c6link_event_t, msg: *const schema.RpcMessage) bool {
    const event = switch (msg.payload) {
        .event => |e| e,
        else => return false,
    };
    switch (event) {
        .esp_init => |body| {
            ev.kind = c.k_ra8_c6link_event_boot;
            ev.reset_reason = body.cp_reset_reason;
        },
        .sta_connected => |body| {
            ev.kind = c.k_ra8_c6link_event_sta_connected;
            if (body.sta_connected) |inner| {
                ev.ssid_len = field.copyStrSlice(&ev.ssid, inner.ssid.slice());
                ev.channel = @truncate(inner.channel);
                _ = field.copyMacSlice(@ptrCast(&ev.bssid), inner.bssid.slice());
            }
        },
        .sta_disconnected => |body| {
            ev.kind = c.k_ra8_c6link_event_sta_disconnected;
            if (body.sta_disconnected) |inner| {
                ev.ssid_len = field.copyStrSlice(&ev.ssid, inner.ssid.slice());
                ev.reason = @truncate(inner.reason);
                ev.rssi = @truncate(inner.rssi);
                _ = field.copyMacSlice(@ptrCast(&ev.bssid), inner.bssid.slice());
            }
        },
        .wifi_event_no_args => |body| {
            ev.kind = c.k_ra8_c6link_event_wifi;
            ev.wifi_event_id = body.event_id;
        },
        .sta_scan_done => ev.kind = c.k_ra8_c6link_event_scan_done,
        else => return false,
    }
    return true;
}

/// Dispatch one decoded event message to the link callback.
pub fn dispatch(link: *c.fw_c6link_t, msg: *const schema.RpcMessage) void {
    if (msg.msg_id == .event_sta_scan_done) link.scan_done = true;
    var ev = std.mem.zeroes(c.fw_c6link_event_t);
    if (decode(&ev, msg)) c.priv_c6link_emit(link, &ev);
}

/// `priv_c6link_rpc_event`: decode one announcement and emit it once.
/// `msg_v` points to a `ra8_c6proto.schema.RpcMessage`.
pub export fn priv_c6link_rpc_event(link: ?*c.fw_c6link_t, msg_v: ?*const anyopaque) callconv(.c) void {
    const handle = link orelse return;
    const msg: *const schema.RpcMessage = @ptrCast(@alignCast(msg_v orelse return));
    dispatch(handle, msg);
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared implementation of the bounded C6 link model-test fixture.

const std = @import("std");
const c = @import("support_test_compat");
const c6m = @import("c6_model_api").forC(c);

const internal_arena_bytes: usize = 4096;
const internal_event_slots: usize = 8;

var s_arena: [internal_arena_bytes]u8 align(@alignOf(usize)) = @splat(0);
var s_link: c.fw_c6link_t = .{};
var s_events: [internal_event_slots]c.fw_c6link_event_t = @splat(.{});
var s_event_count: u8 = 0;
var s_rx_len: u16 = 0;

fn assertCond(ok: bool, msg: []const u8) void {
    if (!ok) {
        std.debug.print("ra8_c6link_model_test assertion failed: {s}\n", .{msg});
        std.process.exit(1);
    }
}

fn internalOnEvent(context: ?*anyopaque, event: ?*const c.fw_c6link_event_t) callconv(.c) void {
    _ = context;
    const ev = event orelse return;
    if (s_event_count < internal_event_slots) {
        s_events[s_event_count] = ev.*;
        s_event_count += 1;
    }
}

fn internalOnRx(context: ?*anyopaque, frame: ?[*]const u8, length: u16) callconv(.c) void {
    _ = context;
    assertCond(frame != null, "frame != null");
    s_rx_len = length;
}

export fn priv_c6link_test_cfg(config: *c.fw_c6link_cfg_t) callconv(.c) void {
    config.* = .{};
    c6m.ra8_c6_model_bind(&config.transport);
    config.arena = &s_arena[0];
    config.arena_bytes = @intCast(s_arena.len);
    config.event_cb = &internalOnEvent;
    config.rx_cb = &internalOnRx;
}

export fn priv_c6link_test_reset() callconv(.c) void {
    c6m.ra8_c6_model_reset();
    s_event_count = 0;
    s_rx_len = 0;
    s_link = .{};

    var config: c.fw_c6link_cfg_t = .{};
    priv_c6link_test_cfg(&config);
    assertCond(c.fw_c6link_open(&s_link, &config) == c.k_ra8_ok, "fw_c6link_open");
}

export fn priv_c6link_test_bringup() callconv(.c) void {
    priv_c6link_test_reset();
    var version: c.fw_c6link_fw_version_t = .{};
    assertCond(
        c.fw_c6link_await_ready(&s_link, c.k_ra8_c6link_announce_transfers, &version) == c.k_ra8_ok,
        "fw_c6link_await_ready",
    );
    assertCond(c6m.ra8_c6_model().*.caps_seen, "caps_seen");
    assertCond(version.chip_id == c6m.k_c6m_chip_id, "version.chip_id == k_c6m_chip_id");
    s_event_count = 0;
    c6m.ra8_c6_model().*.seen_n = 0;
}

export fn priv_c6link_test_link() callconv(.c) *c.fw_c6link_t {
    return &s_link;
}

export fn priv_c6link_test_event_count() callconv(.c) u8 {
    return s_event_count;
}

export fn priv_c6link_test_event(index: u8) callconv(.c) ?*const c.fw_c6link_event_t {
    return if (index < internal_event_slots) &s_events[index] else null;
}

export fn priv_c6link_test_rx_len() callconv(.c) u16 {
    return s_rx_len;
}

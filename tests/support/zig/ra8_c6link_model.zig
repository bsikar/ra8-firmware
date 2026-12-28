// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared pure-Zig implementation of the bounded C6 link model-test fixture.
//!
//! W5C boundary: `internalOnEvent` and `internalOnRx` keep `callconv(.c)` until
//! `libs/net/fw_c6link/src/internal/c6link_types.zig` drops `callconv(.c)` on
//! `Cfg.{event_cb,rx_cb}`.

const std = @import("std");
const err = @import("fw_core").err;
const fw_c6link = @import("fw_c6link");
pub const c6_model = @import("ra8_c6_model");

const internal_arena_bytes: usize = 4096;
const internal_event_slots: usize = 8;
const announce_transfers: u16 = 8;

var s_arena: [internal_arena_bytes]u8 align(@alignOf(usize)) = @splat(0);
var s_link: fw_c6link.Link = .{};
var s_events: [internal_event_slots]fw_c6link.Event = @splat(.{});
var s_event_count: u8 = 0;
var s_rx_len: u16 = 0;

fn assertCond(ok: bool, msg: []const u8) void {
    if (!ok) {
        std.debug.print("ra8_c6link_model_test assertion failed: {s}\n", .{msg});
        std.process.exit(1);
    }
}

fn internalOnEvent(context: ?*anyopaque, ev_ptr: ?*const fw_c6link.Event) callconv(.c) void {
    _ = context;
    const ev = ev_ptr orelse return;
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

pub fn cfg(config: *fw_c6link.Cfg) void {
    config.* = .{};
    c6_model.bind(&config.transport);
    config.arena = &s_arena;
    config.arena_bytes = @intCast(s_arena.len);
    config.event_cb = &internalOnEvent;
    config.rx_cb = &internalOnRx;
}

pub fn reset() void {
    c6_model.reset();
    s_event_count = 0;
    s_rx_len = 0;
    s_link = .{};

    var config: fw_c6link.Cfg = .{};
    cfg(&config);
    assertCond(fw_c6link.lib.lifecycle.fw_c6link_open(&s_link, &config) == err.ok, "fw_c6link_open");
}

pub fn bringup() void {
    reset();
    var version: fw_c6link.FwVersion = .{};
    assertCond(
        fw_c6link.lib.ready.fw_c6link_await_ready(&s_link, announce_transfers, &version) == err.ok,
        "fw_c6link_await_ready",
    );
    assertCond(c6_model.model().*.caps_seen, "caps_seen");
    assertCond(version.chip_id == c6_model.c6m_chip_id, "version.chip_id == c6m_chip_id");
    s_event_count = 0;
    c6_model.model().*.seen_n = 0;
}

pub fn link() *fw_c6link.Link {
    return &s_link;
}

pub fn eventCount() u8 {
    return s_event_count;
}

pub fn event(index: u8) ?*const fw_c6link.Event {
    return if (index < internal_event_slots) &s_events[index] else null;
}

pub fn rxLen() u16 {
    return s_rx_len;
}

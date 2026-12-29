//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for the handle lifecycle: `fw_c6link_open`, `fw_c6link_close`,
//! `fw_c6link_is_open` and `fw_c6link_last_fault`, as `fw_c6link`
//! declares them. The handle comes from the pure-Zig `c6link_h` ABI module.

const std = @import("std");
const Err = @import("abi_err.zig");
const header = @import("c6link_c.zig");

/// The public `fw_c6link` type view of the handle and its configuration.
const c = header.c;

comptime {
    if (Err.null_ptr != c.null_ptr) @compileError("k_ra8_err_null_ptr drifted");
    if (Err.invalid_state != c.invalid_state) @compileError("k_ra8_err_invalid_state drifted");
    if (Err.invalid_size != c.invalid_size) @compileError("k_ra8_err_invalid_size drifted");
    if (Err.not_initialized != c.not_initialized) @compileError("k_ra8_err_not_initialized drifted");
}

/// The first reason `cfg` is unusable, or `ok`.
///
/// Every transport row and the arena are required, and the arena must hold
/// the largest message this library decodes.
fn checkCfg(cfg: *const c.Cfg) u16 {
    const seam = cfg.transport;
    if (seam.transfer == null or seam.handshake_active == null or seam.delay_ms == null) return Err.null_ptr;
    if (cfg.arena == null) return Err.null_ptr;
    if (cfg.arena_bytes < c.ra8_c6link_arena_min) return Err.invalid_size;
    return Err.ok;
}

/// `fw_c6link_open`: bind a configuration to a closed handle.
///
/// Copies the seam, callbacks and arena, and starts a fresh session: no
/// request outstanding, no fault, no pump counters, nothing staged.
pub fn fw_c6link_open(link: ?*c.Link, cfg: ?*const c.Cfg) c.Ra8Err {
    const handle = link orelse return Err.null_ptr;
    const config = cfg orelse return Err.null_ptr;
    if (handle.open) return Err.invalid_state;
    const bad = checkCfg(config);
    if (bad != Err.ok) return bad;

    handle.transport = config.transport;
    handle.event_cb = config.event_cb;
    handle.rx_cb = config.rx_cb;
    handle.cb_ctx = config.cb_ctx;
    handle.arena = config.arena;
    handle.arena_bytes = config.arena_bytes;
    handle.arena_used = 0;
    handle.arena_last = 0;
    handle.next_uid = 0;
    handle.wait = .{};
    handle.fault = .{};
    handle.stats = null;
    handle.hci_rx_cb = null;
    handle.hci_ctx = null;
    handle.tx_len = 0;
    handle.tx_if = 0;
    handle.tx_pkt_type = 0;
    handle.boot_seen = false;
    handle.open = true;
    return Err.ok;
}

/// `fw_c6link_close`: unbind an open handle.
///
/// The seam, callbacks and arena are forgotten; the recorded fault is kept
/// so it can still be read after close.
pub fn fw_c6link_close(link: ?*c.Link) c.Ra8Err {
    const handle = link orelse return Err.null_ptr;
    if (!handle.open) return Err.not_initialized;

    handle.transport = .{};
    handle.event_cb = null;
    handle.rx_cb = null;
    handle.cb_ctx = null;
    handle.arena = null;
    handle.stats = null;
    handle.hci_rx_cb = null;
    handle.hci_ctx = null;
    handle.tx_len = 0;
    handle.tx_pkt_type = 0;
    handle.wait = .{};
    handle.open = false;
    return Err.ok;
}

/// `fw_c6link_is_open`: has an open succeeded with no close since?
pub fn fw_c6link_is_open(link: ?*const c.Link) bool {
    const handle = link orelse return false;
    return handle.open;
}

/// `fw_c6link_last_fault`: copy out the last failing request.
pub fn fw_c6link_last_fault(link: ?*const c.Link, out: ?*c.Fault) c.Ra8Err {
    const handle = link orelse return Err.null_ptr;
    const dst = out orelse return Err.null_ptr;
    dst.* = handle.fault;
    return Err.ok;
}

test {
    std.testing.refAllDecls(abi_tests);
}

const abi_self = @This();

const abi_tests = struct {
    const lifecycle = abi_self;

    const Code = struct {
        pub const ok: u16 = 0;
        pub const invalid_state: u16 = 0x104;
        pub const invalid_size: u16 = 0x105;
        pub const not_initialized: u16 = 0x10F;
        pub const null_ptr: u16 = 0x504;
    };

    var arena: [c.ra8_c6link_arena_min]u8 = undefined;
    var marker: u8 = 0;

    fn transfer(_: ?*anyopaque, _: ?[*]const u8, _: ?[*]u8, _: u16) c.Ra8Err {
        return Code.ok;
    }

    fn handshakeActive(_: ?*anyopaque) bool {
        return false;
    }

    fn delayMs(_: ?*anyopaque, _: u16) void {}

    fn onEvent(_: ?*anyopaque, _: ?*const c.Event) void {}

    fn goodCfg() c.Cfg {
        var cfg: c.Cfg = .{};
        cfg.transport.transfer = transfer;
        cfg.transport.handshake_active = handshakeActive;
        cfg.transport.delay_ms = delayMs;
        cfg.arena = &arena;
        cfg.arena_bytes = arena.len;
        cfg.event_cb = onEvent;
        cfg.cb_ctx = &marker;
        return cfg;
    }

    fn code(err: c.Ra8Err) u16 {
        return @intCast(err);
    }

    test "open binds the configuration and starts a clean session" {
        var link: c.Link = .{};
        var stats: c.Stats = .{};
        link.arena_used = 7;
        link.arena_last = 3;
        link.next_uid = 9;
        link.wait.armed = true;
        link.fault.rpc_id = 5;
        link.stats = &stats;
        link.tx_len = 12;
        link.tx_if = 2;
        link.boot_seen = true;
        const cfg = goodCfg();
        try std.testing.expectEqual(Code.ok, code(lifecycle.fw_c6link_open(&link, &cfg)));
        try std.testing.expect(link.open);
        try std.testing.expect(lifecycle.fw_c6link_is_open(&link));
        try std.testing.expectEqual(@as(?[*]u8, &arena), link.arena);
        try std.testing.expectEqual(@as(u32, arena.len), link.arena_bytes);
        try std.testing.expectEqual(@as(?*anyopaque, &marker), link.cb_ctx);
        try std.testing.expect(link.event_cb != null and link.rx_cb == null);
        try std.testing.expect(link.transport.transfer != null);
        try std.testing.expectEqual(@as(u32, 0), link.arena_used + link.arena_last + link.next_uid);
        try std.testing.expect(!link.wait.armed and link.fault.rpc_id == 0);
        try std.testing.expect(link.stats == null);
        try std.testing.expectEqual(@as(u16, 0), link.tx_len);
        try std.testing.expectEqual(@as(u8, 0), link.tx_if);
        try std.testing.expect(!link.boot_seen);
    }

    test "open refuses null arguments and an already-open handle" {
        var link: c.Link = .{};
        const cfg = goodCfg();
        try std.testing.expectEqual(Code.null_ptr, code(lifecycle.fw_c6link_open(null, &cfg)));
        try std.testing.expectEqual(Code.null_ptr, code(lifecycle.fw_c6link_open(&link, null)));
        try std.testing.expectEqual(Code.ok, code(lifecycle.fw_c6link_open(&link, &cfg)));
        try std.testing.expectEqual(Code.invalid_state, code(lifecycle.fw_c6link_open(&link, &cfg)));
    }

    test "open refuses each missing transport row, a missing arena and a small arena" {
        var link: c.Link = .{};
        var cfg = goodCfg();
        cfg.transport.transfer = null;
        try std.testing.expectEqual(Code.null_ptr, code(lifecycle.fw_c6link_open(&link, &cfg)));
        cfg = goodCfg();
        cfg.transport.handshake_active = null;
        try std.testing.expectEqual(Code.null_ptr, code(lifecycle.fw_c6link_open(&link, &cfg)));
        cfg = goodCfg();
        cfg.transport.delay_ms = null;
        try std.testing.expectEqual(Code.null_ptr, code(lifecycle.fw_c6link_open(&link, &cfg)));
        cfg = goodCfg();
        cfg.arena = null;
        try std.testing.expectEqual(Code.null_ptr, code(lifecycle.fw_c6link_open(&link, &cfg)));
        cfg = goodCfg();
        cfg.arena_bytes = c.ra8_c6link_arena_min - 1;
        try std.testing.expectEqual(Code.invalid_size, code(lifecycle.fw_c6link_open(&link, &cfg)));
        try std.testing.expect(!link.open);
    }

    test "close forgets the session but keeps the fault, and the handle reopens" {
        var link: c.Link = .{};
        var stats: c.Stats = .{};
        const cfg = goodCfg();
        try std.testing.expectEqual(Code.ok, code(lifecycle.fw_c6link_open(&link, &cfg)));
        link.stats = &stats;
        link.hci_ctx = &stats;
        link.tx_len = 4;
        link.tx_pkt_type = 1;
        link.wait.armed = true;
        link.fault.rpc_id = 11;
        try std.testing.expectEqual(Code.ok, code(lifecycle.fw_c6link_close(&link)));
        try std.testing.expect(!lifecycle.fw_c6link_is_open(&link));
        try std.testing.expect(link.transport.transfer == null and link.event_cb == null);
        try std.testing.expect(link.cb_ctx == null and link.arena == null and link.stats == null);
        try std.testing.expect(link.hci_rx_cb == null and link.hci_ctx == null);
        try std.testing.expect(link.tx_len == 0 and link.tx_pkt_type == 0 and !link.wait.armed);
        try std.testing.expectEqual(@as(u32, 11), link.fault.rpc_id);
        try std.testing.expectEqual(Code.not_initialized, code(lifecycle.fw_c6link_close(&link)));
        try std.testing.expectEqual(Code.ok, code(lifecycle.fw_c6link_open(&link, &cfg)));
    }

    test "close and is_open on a null handle" {
        try std.testing.expectEqual(Code.null_ptr, code(lifecycle.fw_c6link_close(null)));
        try std.testing.expect(!lifecycle.fw_c6link_is_open(null));
    }

    test "last_fault copies the recorded fault and refuses nulls" {
        var link: c.Link = .{};
        link.fault.rpc_id = 0x101;
        link.fault.resp = -3;
        var out: c.Fault = .{};
        try std.testing.expectEqual(Code.ok, code(lifecycle.fw_c6link_last_fault(&link, &out)));
        try std.testing.expectEqual(@as(u32, 0x101), out.rpc_id);
        try std.testing.expectEqual(@as(i32, -3), out.resp);
        try std.testing.expectEqual(Code.null_ptr, code(lifecycle.fw_c6link_last_fault(null, &out)));
        try std.testing.expectEqual(Code.null_ptr, code(lifecycle.fw_c6link_last_fault(&link, null)));
    }
};

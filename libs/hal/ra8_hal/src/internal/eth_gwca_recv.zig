//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GWCA default receive and RX queue re-arm (RA8FW-857, was part of
//! ra8_eth_gwca_default). Exports live in src/eth_gwca_recv.zig.
//! `hw` supplies rxFrame(...), reloadQueue(qi) and nullPtr(msg).

const mmio_bus = @import("mmio_bus.zig");
pub const q = @import("eth_gwca_queue.zig");

/// `k_ra8_gwdcc_dt_lempty` (queue disabled) and `k_ra8_gwdcc_dt_link`.
pub const dt_lempty: u8 = 12;
pub const dt_link: u8 = 14;

/// Mirror of `ra8_eth_gwca_default_state_t`.
pub const DefaultState = extern struct {
    linkfix_table: ?[*]volatile q.Desc = null,
    linkfix_count: u32 = 0,
    rx_chain: ?[*]volatile q.Desc = null,
    rx_depth: u32 = 0,
    rx_pool: ?[*]u8 = null,
    rx_slot_bytes: u32 = 0,
    rx_queue_index: u32 = 0,
    rx_head: u32 = 0,
    tx_chain: ?[*]volatile q.ExtDesc = null,
    tx_depth: u32 = 0,
    tx_pool: ?[*]u8 = null,
    tx_slot_bytes: u32 = 0,
    tx_queue_index: u32 = 0,
    tx_tail: u32 = 0,
    mac_port: u8 = 0,
};

comptime {
    if (@sizeOf(usize) == 4) {
        if (@sizeOf(DefaultState) != 60) @compileError("DefaultState size");
        if (@offsetOf(DefaultState, "rx_queue_index") != 24 or @offsetOf(DefaultState, "rx_head") != 28) @compileError("DefaultState rx");
        if (@offsetOf(DefaultState, "tx_chain") != 32 or @offsetOf(DefaultState, "mac_port") != 56) @compileError("DefaultState tx");
    }
}

/// When the GWCA idle-disabled the queue (terminator LEMPTY), restore the
/// LINK back to chain[0], clean the terminator, snap the cursor to 0, and
/// reload the queue. Returns any D-cache or reload error fail-closed.
pub fn rearmIfDisabled(hw: anytype, chain: [*]volatile q.Desc, depth: u32, qi: u32, cursor: *u32) u16 {
    const term = &chain[depth - 1];
    const inv_err = hw.dcacheInvalidate(@ptrCast(@volatileCast(term)), @sizeOf(q.Desc));
    if (inv_err != q.ok) return inv_err;
    if (q.getDt(term) != dt_lempty) return q.ok;
    q.setLinkfixEntry(term, @intFromPtr(&chain[0]));
    q.setDt(term, dt_link);
    const cln_err = hw.dcacheClean(@ptrCast(@volatileCast(term)), @sizeOf(q.Desc));
    if (cln_err != q.ok) return cln_err;
    hw.dsb();
    const reload_err = hw.reloadQueue(qi);
    if (reload_err != q.ok) return reload_err;
    cursor.* = 0;
    return q.ok;
}

pub fn recv(hw: anytype, state: ?*DefaultState, out: ?[*]u8, capacity: u32, out_len: ?*u32) u16 {
    const s = state orelse return hw.nullPtr("default_recv: state null");
    const err = hw.rxFrame(s.rx_chain, s.rx_depth, &s.rx_head, out, capacity, s.rx_slot_bytes, out_len);
    if (err == q.no_data) {
        const ch = s.rx_chain orelse return hw.nullPtr("default_recv: rx_chain null");
        if (s.rx_depth < 2) return q.invalid_arg;
        const rearm_err = rearmIfDisabled(hw, ch, s.rx_depth, s.rx_queue_index, &s.rx_head);
        if (rearm_err != q.ok) return rearm_err;
    }
    return err;
}

const std = @import("std");
const r = @This();

/// rxFrame returns a canned code; reloadQueue records the queue index.
const Hw = struct {
    code: u16,
    reloaded: *?u32,
    inv_err: u16 = q.ok,
    clean_err: u16 = q.ok,
    reload_err: u16 = q.ok,
    pub fn rxFrame(self: Hw, _: ?[*]volatile q.Desc, _: u32, _: *u32, _: ?[*]u8, _: u32, _: u32, _: ?*u32) u16 {
        return self.code;
    }
    pub fn dcacheInvalidate(self: Hw, _: ?*const anyopaque, _: u32) u16 {
        return self.inv_err;
    }
    pub fn dcacheClean(self: Hw, _: ?*const anyopaque, _: u32) u16 {
        return self.clean_err;
    }
    pub const dsb = mmio_bus.NoopOps.dsb;
    pub fn reloadQueue(self: Hw, qi: u32) u16 {
        self.reloaded.* = qi;
        return self.reload_err;
    }
    pub const nullPtr = mmio_bus.NoopOps.nullPtr;
};

/// Descriptor pointers are 40-bit, so the ring is a file-scope global
/// (the image's data section sits below 1 TiB); stack addresses are not.
var ring: [4]q.Desc = undefined;

fn freshRing() ![]q.Desc {
    if (@intFromPtr(&ring) >= (@as(usize, 1) << 40)) return error.SkipZigTest;
    ring = @splat(.{});
    return &ring;
}

fn testState(chain: []q.Desc) r.DefaultState {
    var s: r.DefaultState = .{};
    s.rx_chain = chain.ptr;
    s.rx_depth = @intCast(chain.len);
    s.rx_queue_index = 3;
    s.rx_head = 2;
    return s;
}

test "no_data with a LEMPTY terminator relinks to chain[0], resets the head and reloads" {
    const chain = try freshRing();
    q.setDt(&chain[3], r.dt_lempty);
    var s = testState(chain);
    var reloaded: ?u32 = null;
    try std.testing.expectEqual(q.no_data, r.recv(Hw{ .code = q.no_data, .reloaded = &reloaded }, &s, null, 0, null));
    try std.testing.expectEqual(r.dt_link, q.getDt(&chain[3]));
    try std.testing.expectEqual(@as(?[*]u8, @ptrCast(&chain[0])), q.decodePtr(&chain[3]));
    try std.testing.expectEqual(@as(u32, 0), s.rx_head);
    try std.testing.expectEqual(@as(?u32, 3), reloaded);
}

test "a live terminator or a received frame leaves the ring alone" {
    const chain = try freshRing();
    q.setDt(&chain[3], r.dt_link);
    var s = testState(chain);
    var reloaded: ?u32 = null;
    try std.testing.expectEqual(q.no_data, r.recv(Hw{ .code = q.no_data, .reloaded = &reloaded }, &s, null, 0, null));
    q.setDt(&chain[3], r.dt_lempty);
    try std.testing.expectEqual(q.ok, r.recv(Hw{ .code = q.ok, .reloaded = &reloaded }, &s, null, 0, null));
    try std.testing.expectEqual(@as(?u32, null), reloaded);
    try std.testing.expectEqual(@as(u32, 2), s.rx_head);
}

test "null state is rejected" {
    var reloaded: ?u32 = null;
    try std.testing.expectEqual(q.null_ptr, r.recv(Hw{ .code = q.ok, .reloaded = &reloaded }, null, null, 0, null));
}

test "recv rearm propagates D-cache and reload failures fail-closed" {
    const chain = try freshRing();
    q.setDt(&chain[3], r.dt_lempty);
    var s = testState(chain);
    var reloaded: ?u32 = null;
    try std.testing.expectEqual(q.null_ptr, r.recv(Hw{ .code = q.no_data, .reloaded = &reloaded, .inv_err = q.null_ptr }, &s, null, 0, null));
    try std.testing.expectEqual(@as(?u32, null), reloaded);
    try std.testing.expectEqual(@as(u32, 2), s.rx_head);

    try std.testing.expectEqual(q.null_ptr, r.recv(Hw{ .code = q.no_data, .reloaded = &reloaded, .clean_err = q.null_ptr }, &s, null, 0, null));
    try std.testing.expectEqual(@as(?u32, null), reloaded);

    q.setDt(&chain[3], r.dt_lempty);
    try std.testing.expectEqual(q.hw_timeout, r.recv(Hw{ .code = q.no_data, .reloaded = &reloaded, .reload_err = q.hw_timeout }, &s, null, 0, null));
    try std.testing.expectEqual(@as(?u32, 3), reloaded);
    try std.testing.expectEqual(@as(u32, 2), s.rx_head);
}

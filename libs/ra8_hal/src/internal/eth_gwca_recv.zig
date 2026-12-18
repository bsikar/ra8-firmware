//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GWCA default receive and RX queue re-arm (RA8FW-857, was part of
//! ra8_eth_gwca_default.c). Exports live in src/eth_gwca_recv_abi.zig.
//! `hw` supplies rxFrame(...), reloadQueue(qi) and nullPtr(msg).

pub const q = @import("eth_gwca_queue.zig");

/// `k_ra8_gwdcc_dt_lempty` (queue disabled) and `k_ra8_gwdcc_dt_link`.
pub const dt_lempty: u8 = 12;
pub const dt_link: u8 = 14;

/// Mirror of `ra8_eth_gwca_default_state_t` (ra8_eth_gwca.h).
pub const DefaultState = extern struct {
    linkfix_table: ?[*]volatile q.Desc,
    linkfix_count: u32,
    rx_chain: ?[*]volatile q.Desc,
    rx_depth: u32,
    rx_pool: ?[*]u8,
    rx_slot_bytes: u32,
    rx_queue_index: u32,
    rx_head: u32,
    tx_chain: ?[*]volatile q.ExtDesc,
    tx_depth: u32,
    tx_pool: ?[*]u8,
    tx_slot_bytes: u32,
    tx_queue_index: u32,
    tx_tail: u32,
    mac_port: u8,
};

comptime {
    if (@sizeOf(usize) == 4) {
        if (@sizeOf(DefaultState) != 60) @compileError("DefaultState size");
        if (@offsetOf(DefaultState, "rx_queue_index") != 24 or @offsetOf(DefaultState, "rx_head") != 28) @compileError("DefaultState rx");
        if (@offsetOf(DefaultState, "tx_chain") != 32 or @offsetOf(DefaultState, "mac_port") != 56) @compileError("DefaultState tx");
    }
}

/// When the GWCA idle-disabled the queue (terminator LEMPTY), restore the
/// LINK back to chain[0], snap the cursor to 0 and reload the queue.
pub fn rearmIfDisabled(hw: anytype, chain: [*]volatile q.Desc, depth: u32, qi: u32, cursor: *u32) void {
    const term = &chain[depth - 1];
    if (q.getDt(term) != dt_lempty) return;
    q.setLinkfixEntry(term, @intFromPtr(&chain[0]));
    q.setDt(term, dt_link);
    cursor.* = 0;
    _ = hw.reloadQueue(qi);
}

pub fn recv(hw: anytype, state: ?*DefaultState, out: ?[*]u8, capacity: u32, out_len: ?*u32) u16 {
    const s = state orelse return hw.nullPtr("default_recv: state null");
    const err = hw.rxFrame(s.rx_chain, s.rx_depth, &s.rx_head, out, capacity, s.rx_slot_bytes, out_len);
    if (err == q.no_data) rearmIfDisabled(hw, s.rx_chain.?, s.rx_depth, s.rx_queue_index, &s.rx_head);
    return err;
}

// --- tests ---

const std = @import("std");
const r = @This();

/// rxFrame returns a canned code; reloadQueue records the queue index.
const Hw = struct {
    code: u16,
    reloaded: *?u32,
    pub fn rxFrame(self: Hw, _: ?[*]volatile q.Desc, _: u32, _: *u32, _: ?[*]u8, _: u32, _: u32, _: ?*u32) u16 {
        return self.code;
    }
    pub fn reloadQueue(self: Hw, qi: u32) u16 {
        self.reloaded.* = qi;
        return q.ok;
    }
    pub fn nullPtr(_: Hw, _: [*:0]const u8) u16 {
        return q.null_ptr;
    }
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
    var s = std.mem.zeroes(r.DefaultState);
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

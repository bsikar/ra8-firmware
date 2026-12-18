//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GWCA default send on the extended-descriptor TX ring (RA8FW-858, was part
//! of ra8_eth_gwca_default.c). Exports live in src/eth_gwca_send_abi.zig.
//! `hw` supplies dsb(), reloadQueue(qi), kickTx(qi), txDone(desc, iter),
//! nullPtr(msg) and logError(msg).

const std = @import("std");
const recv = @import("eth_gwca_recv.zig");
const q = recv.q;
const DefaultState = recv.DefaultState;
const ExtDesc = q.ExtDesc;

/// `k_ra8_gwca_info1_tx_fmt_direct` and the DV field (ra8_ether_regs.h).
pub const info1_fmt_direct: u32 = 1 << 2;
pub const info1_dv_shift: u5 = 16;
pub const info1_dv_mask: u32 = 0x7F << 16;
/// `k_ra8_eth_gwca_tx_done_spin`.
pub const tx_done_spin: u32 = 2_000_000;
pub const dt_fsingle: u8 = 8;
pub const hw_timeout: u16 = 0x203;

/// INFO1[63:32] for a frame to one MAC port: DV = 1 << port. Ports past the
/// 7-bit DV field give 0 (the C shift was undefined at 32 and up).
fn info1Hi(mac_port: u8) u32 {
    const dv = std.math.shl(u32, 1, mac_port);
    return (dv << info1_dv_shift) & info1_dv_mask;
}

/// When the GWCA idle-disabled the TX queue (terminator LEMPTY), LINK the
/// terminator back to chain[0] and reload the queue (result ignored).
pub fn rearmExt(hw: anytype, chain: [*]volatile ExtDesc, depth: u32, qi: u32) void {
    const term = &chain[depth - 1].base;
    if (q.getDt(term) != recv.dt_lempty) return;
    q.setLinkfixEntry(term, @intFromPtr(&chain[0]));
    q.setDt(term, recv.dt_link);
    _ = hw.reloadQueue(qi);
}

/// Spin until the GWCA writes slot 0 back (DT leaves FSINGLE).
pub fn waitTx0(hw: anytype, d: *volatile ExtDesc) u16 {
    var i: u32 = 0;
    while (i < tx_done_spin) : (i += 1) {
        if (hw.txDone(d, i)) return q.ok;
    }
    hw.logError("default_send: TX completion timeout");
    return hw_timeout;
}

pub fn send(hw: anytype, state: ?*DefaultState, frame: ?[*]const u8, len: u32) u16 {
    const s = state orelse return hw.nullPtr("default_send: state null");
    const f = frame orelse return hw.nullPtr("default_send: frame null");
    if (len == 0 or len > s.tx_slot_bytes) return q.invalid_arg;
    const chain = s.tx_chain.?;
    rearmExt(hw, chain, s.tx_depth, s.tx_queue_index);
    const d = &chain[0];
    @memcpy(s.tx_pool.?[0..len], f[0..len]);
    q.setDs(&d.base, len);
    d.info1_lo = info1_fmt_direct;
    d.info1_hi = info1Hi(s.mac_port);
    q.setDt(&d.base, dt_fsingle);
    s.tx_tail = 0;
    hw.dsb();
    const reload_err = hw.reloadQueue(s.tx_queue_index);
    if (reload_err != q.ok) return reload_err;
    const kick_err = hw.kickTx(s.tx_queue_index);
    if (kick_err != q.ok) return kick_err;
    return waitTx0(hw, d);
}

// --- tests ---

const t = @This();

/// Records the call order; txDone reports done from iteration `done_at`.
const Hw = struct {
    log: *std.ArrayList(u8),
    done_at: u32,
    kick: u16 = q.ok,
    pub fn dsb(self: Hw) void {
        self.log.append(std.testing.allocator, 'd') catch unreachable;
    }
    pub fn reloadQueue(self: Hw, _: u32) u16 {
        self.log.append(std.testing.allocator, 'r') catch unreachable;
        return q.ok;
    }
    pub fn kickTx(self: Hw, _: u32) u16 {
        self.log.append(std.testing.allocator, 'k') catch unreachable;
        return self.kick;
    }
    pub fn txDone(self: Hw, _: *volatile t.ExtDesc, iter: u32) bool {
        return iter >= self.done_at;
    }
    pub fn nullPtr(_: Hw, _: [*:0]const u8) u16 {
        return q.null_ptr;
    }
    pub fn logError(self: Hw, _: [*:0]const u8) void {
        self.log.append(std.testing.allocator, 'e') catch unreachable;
    }
};

/// Descriptor pointers are 40-bit, so the ring is a file-scope global.
var ring: [4]t.ExtDesc = undefined;
var pool: [64]u8 = undefined;

fn freshState() !t.DefaultState {
    if (@intFromPtr(&ring) >= (@as(usize, 1) << 40)) return error.SkipZigTest;
    ring = @splat(.{});
    var s = std.mem.zeroes(t.DefaultState);
    s.tx_chain = &ring;
    s.tx_depth = 4;
    s.tx_pool = &pool;
    s.tx_slot_bytes = pool.len;
    s.tx_queue_index = 2;
    s.tx_tail = 3;
    s.mac_port = 1;
    return s;
}

test "send fills slot 0 and kicks after the barrier" {
    var log: std.ArrayList(u8) = .empty;
    defer log.deinit(std.testing.allocator);
    var s = try freshState();
    const frame = [_]u8{ 1, 2, 3, 4, 5 };
    try std.testing.expectEqual(q.ok, t.send(Hw{ .log = &log, .done_at = 3 }, &s, &frame, frame.len));
    try std.testing.expectEqualStrings("drk", log.items);
    try std.testing.expectEqualSlices(u8, &frame, pool[0..5]);
    try std.testing.expectEqual(@as(u32, 5), q.getDs(&ring[0].base));
    try std.testing.expectEqual(t.dt_fsingle, q.getDt(&ring[0].base));
    try std.testing.expectEqual(@as(u32, 4), ring[0].info1_lo);
    try std.testing.expectEqual(@as(u32, 0x20000), ring[0].info1_hi);
    try std.testing.expectEqual(@as(u32, 0), s.tx_tail);
}

test "send rejects bad args and times out" {
    var log: std.ArrayList(u8) = .empty;
    defer log.deinit(std.testing.allocator);
    var s = try freshState();
    const frame: [65]u8 = @splat(0);
    const hw = Hw{ .log = &log, .done_at = std.math.maxInt(u32) };
    try std.testing.expectEqual(q.null_ptr, t.send(hw, null, &frame, 1));
    try std.testing.expectEqual(q.null_ptr, t.send(hw, &s, null, 1));
    try std.testing.expectEqual(q.invalid_arg, t.send(hw, &s, &frame, 0));
    try std.testing.expectEqual(q.invalid_arg, t.send(hw, &s, &frame, 65));
    try std.testing.expectEqual(t.hw_timeout, t.send(hw, &s, &frame, 8));
    try std.testing.expectEqualStrings("drke", log.items);
}

test "send re-arms an idle ring and info1Hi stays in DV" {
    var log: std.ArrayList(u8) = .empty;
    defer log.deinit(std.testing.allocator);
    var s = try freshState();
    q.setDt(&ring[3].base, 12);
    const frame = [_]u8{9};
    try std.testing.expectEqual(q.ok, t.send(Hw{ .log = &log, .done_at = 0 }, &s, &frame, 1));
    try std.testing.expectEqualStrings("rdrk", log.items);
    try std.testing.expectEqual(@as(u8, 14), q.getDt(&ring[3].base));
    try std.testing.expectEqual(@intFromPtr(&ring[0]), @intFromPtr(q.decodePtr(&ring[3].base).?));
    try std.testing.expectEqual(@as(u32, 0x400000), t.info1Hi(6));
    try std.testing.expectEqual(@as(u32, 0), t.info1Hi(7));
    try std.testing.expectEqual(@as(u32, 0), t.info1Hi(40));
}

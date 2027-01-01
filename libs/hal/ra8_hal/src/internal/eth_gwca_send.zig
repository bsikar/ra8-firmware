//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GWCA default send on the extended-descriptor TX ring (RA8FW-858, was part
//! of ra8_eth_gwca_default). Exports live in src/eth_gwca_send.zig.
//! `hw` supplies dsb(), reloadQueue(qi), kickTx(qi), txDone(desc, iter),
//! nullPtr(msg) and logError(msg).

const mmio_bus = @import("mmio_bus.zig");
const std = @import("std");
const recv = @import("eth_gwca_recv.zig");
const q = recv.q;
const DefaultState = recv.DefaultState;
const ExtDesc = q.ExtDesc;

/// GWCA TX direct-format INFO1 constant and DV field.
pub const info1_fmt_direct: u32 = 1 << 2;
pub const info1_dv_shift: u5 = 16;
pub const info1_dv_mask: u32 = 0x7F << 16;
/// GWCA TX completion poll budget.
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
/// terminator back to chain[0], clean the descriptor, and reload the queue.
pub fn rearmExt(hw: anytype, chain: [*]volatile ExtDesc, depth: u32, qi: u32) u16 {
    const term_ext = &chain[depth - 1];
    const inv_err = hw.dcacheInvalidate(@ptrCast(@volatileCast(term_ext)), @sizeOf(ExtDesc));
    if (inv_err != q.ok) {
        hw.logError("default_send: tx term inv");
        return inv_err;
    }
    const term = &term_ext.base;
    if (q.getDt(term) != recv.dt_lempty) return q.ok;
    q.setLinkfixEntry(term, @intFromPtr(&chain[0]));
    q.setDt(term, recv.dt_link);
    const cln_err = hw.dcacheClean(@ptrCast(@volatileCast(term_ext)), @sizeOf(ExtDesc));
    if (cln_err != q.ok) {
        hw.logError("default_send: tx term clean");
        return cln_err;
    }
    hw.dsb();
    return hw.reloadQueue(qi);
}

/// Spin until the GWCA writes slot 0 back (DT leaves FSINGLE), invalidating
/// the descriptor line before each check so D-cache never hides DMA write-back.
pub fn waitTx0(hw: anytype, d: *volatile ExtDesc) u16 {
    var i: u32 = 0;
    while (i < tx_done_spin) : (i += 1) {
        const inv_err = hw.dcacheInvalidate(@ptrCast(@volatileCast(d)), @sizeOf(ExtDesc));
        if (inv_err != q.ok) {
            hw.logError("default_send: tx wait inv");
            return inv_err;
        }
        if (hw.txDone(d, i)) return q.ok;
    }
    hw.logError("default_send: TX completion timeout");
    return hw_timeout;
}

pub fn send(hw: anytype, state: ?*DefaultState, frame: ?[*]const u8, len: u32) u16 {
    const s = state orelse return hw.nullPtr("default_send: state null");
    const f = frame orelse return hw.nullPtr("default_send: frame null");
    if (len == 0 or len > s.tx_slot_bytes or s.tx_depth < 2) return q.invalid_arg;
    const chain = s.tx_chain orelse return hw.nullPtr("default_send: tx_chain null");
    const tx_pool = s.tx_pool orelse return hw.nullPtr("default_send: tx_pool null");
    const rearm_err = rearmExt(hw, chain, s.tx_depth, s.tx_queue_index);
    if (rearm_err != q.ok) return rearm_err;
    const d = &chain[0];
    @memcpy(tx_pool[0..len], f[0..len]);
    const pool_err = hw.dcacheClean(tx_pool, len);
    if (pool_err != q.ok) {
        hw.logError("default_send: tx pool clean");
        return pool_err;
    }
    q.setDs(&d.base, len);
    d.info1_lo = info1_fmt_direct;
    d.info1_hi = info1Hi(s.mac_port);
    q.setDt(&d.base, dt_fsingle);
    s.tx_tail = 0;
    const desc_err = hw.dcacheClean(@ptrCast(@volatileCast(d)), @sizeOf(ExtDesc));
    if (desc_err != q.ok) {
        hw.logError("default_send: tx desc clean");
        return desc_err;
    }
    hw.dsb();
    const reload_err = hw.reloadQueue(s.tx_queue_index);
    if (reload_err != q.ok) return reload_err;
    const kick_err = hw.kickTx(s.tx_queue_index);
    if (kick_err != q.ok) return kick_err;
    return waitTx0(hw, d);
}

/// Error returned when all TX ring descriptor slots are currently in flight.
pub const err_busy: u16 = 0x201;

/// Pipelined multi-descriptor asynchronous GWCA TX ring (`RA8FW-2473`).
/// Uses slots `0 .. usable - 1` (reserving slot `depth - 1` for the LINK/LEMPTY
/// terminator) with IRQ-driven completion reclamation instead of single-slot polling.
pub const AsyncTxRing = struct {
    head: u32 = 0, // next slot to enqueue
    tail: u32 = 0, // oldest in-flight slot to reclaim
    in_flight: u32 = 0,
    completed_total: u32 = 0,
    irq_events: u32 = 0,

    pub fn usableSlots(depth: u32) u32 {
        return if (depth > 1) depth - 1 else 0;
    }

    pub fn freeSlots(self: *const AsyncTxRing, depth: u32) u32 {
        return usableSlots(depth) -| self.in_flight;
    }

    /// Reclaim any descriptors whose DT is no longer `dt_fsingle` (written back by GWCA).
    pub fn reclaim(self: *AsyncTxRing, hw: anytype, state: *DefaultState) u32 {
        const chain = state.tx_chain orelse return 0;
        const usable = usableSlots(state.tx_depth);
        if (usable == 0) return 0;
        var reclaimed: u32 = 0;
        while (self.in_flight > 0) {
            const d = &chain[self.tail];
            if (hw.dcacheInvalidate(@ptrCast(@volatileCast(d)), @sizeOf(ExtDesc)) != q.ok) break;
            if (!hw.txDone(d, reclaimed)) break;
            self.tail = (self.tail + 1) % usable;
            self.in_flight -= 1;
            self.completed_total += 1;
            reclaimed += 1;
        }
        return reclaimed;
    }

    /// Enqueue a frame into the next free descriptor slot and kick GWCA without blocking.
    pub fn enqueueAsync(self: *AsyncTxRing, hw: anytype, state: ?*DefaultState, frame: ?[*]const u8, len: u32) u16 {
        const s = state orelse return hw.nullPtr("async_send: state null");
        const f = frame orelse return hw.nullPtr("async_send: frame null");
        const usable = usableSlots(s.tx_depth);
        if (len == 0 or len > s.tx_slot_bytes or usable == 0) return q.invalid_arg;
        const chain = s.tx_chain orelse return hw.nullPtr("async_send: tx_chain null");
        const tx_pool = s.tx_pool orelse return hw.nullPtr("async_send: tx_pool null");

        // Reclaim finished descriptors before checking ring pressure.
        if (self.in_flight >= usable) {
            _ = self.reclaim(hw, s);
            if (self.in_flight >= usable) return err_busy;
        }

        const rearm_err = rearmExt(hw, chain, s.tx_depth, s.tx_queue_index);
        if (rearm_err != q.ok) return rearm_err;

        const slot = self.head;
        const slot_off = @as(usize, slot) * @as(usize, s.tx_slot_bytes);
        const dst_buf = tx_pool + slot_off;
        @memcpy(dst_buf[0..len], f[0..len]);
        const pool_err = hw.dcacheClean(dst_buf, len);
        if (pool_err != q.ok) return pool_err;

        const d = &chain[slot];
        q.setLinkfixEntry(&d.base, @intFromPtr(dst_buf));
        q.setDs(&d.base, len);
        d.info1_lo = info1_fmt_direct;
        d.info1_hi = info1Hi(s.mac_port);
        q.setDt(&d.base, dt_fsingle);

        const desc_err = hw.dcacheClean(@ptrCast(@volatileCast(d)), @sizeOf(ExtDesc));
        if (desc_err != q.ok) return desc_err;
        hw.dsb();

        self.head = (self.head + 1) % usable;
        self.in_flight += 1;
        s.tx_tail = slot;

        const reload_err = hw.reloadQueue(s.tx_queue_index);
        if (reload_err != q.ok) return reload_err;
        return hw.kickTx(s.tx_queue_index);
    }

    /// IRQ handler hook: records TX completion interrupt and reclaims completed slots.
    pub fn onTxIrq(self: *AsyncTxRing, hw: anytype, state: *DefaultState) u32 {
        self.irq_events += 1;
        return self.reclaim(hw, state);
    }
};

const t = @This();
var dummy_count: usize = 0;

/// Records the call order; txDone reports done from iteration `done_at`.
const Hw = struct {
    log: *std.ArrayList(u8),
    done_at: u32,
    kick: u16 = q.ok,
    reload_err: u16 = q.ok,
    clean_fail_at: ?usize = null,
    inv_fail_at: ?usize = null,
    clean_calls: *usize = &dummy_count,
    inv_calls: *usize = &dummy_count,
    pub fn dsb(self: Hw) void {
        self.log.append(std.testing.allocator, 'd') catch unreachable;
    }
    pub fn dcacheClean(self: Hw, _: ?*const anyopaque, _: u32) u16 {
        const n = self.clean_calls.*;
        self.clean_calls.* = n + 1;
        self.log.append(std.testing.allocator, 'c') catch unreachable;
        if (self.clean_fail_at) |at| if (n == at) return q.null_ptr;
        return q.ok;
    }
    pub fn dcacheInvalidate(self: Hw, _: ?*const anyopaque, _: u32) u16 {
        const n = self.inv_calls.*;
        self.inv_calls.* = n + 1;
        if (n < 4) self.log.append(std.testing.allocator, 'i') catch unreachable;
        if (self.inv_fail_at) |at| if (n == at) return q.null_ptr;
        return q.ok;
    }
    pub fn reloadQueue(self: Hw, _: u32) u16 {
        self.log.append(std.testing.allocator, 'r') catch unreachable;
        return self.reload_err;
    }
    pub fn kickTx(self: Hw, _: u32) u16 {
        self.log.append(std.testing.allocator, 'k') catch unreachable;
        return self.kick;
    }
    pub fn txDone(self: Hw, _: *volatile t.ExtDesc, iter: u32) bool {
        return iter >= self.done_at;
    }
    pub const nullPtr = mmio_bus.NoopOps.nullPtr;
    pub fn logError(self: Hw, _: [:0]const u8) void {
        self.log.append(std.testing.allocator, 'e') catch unreachable;
    }
};

/// Descriptor pointers are 40-bit, so the ring is a file-scope global.
var ring: [4]t.ExtDesc = undefined;
var pool: [64]u8 = undefined;

fn freshState() !t.DefaultState {
    if (@intFromPtr(&ring) >= (@as(usize, 1) << 40)) return error.SkipZigTest;
    ring = @splat(.{});
    var s: t.DefaultState = .{};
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
    var cc: usize = 0;
    var ic: usize = 0;
    try std.testing.expectEqual(q.ok, t.send(Hw{ .log = &log, .done_at = 3, .clean_calls = &cc, .inv_calls = &ic }, &s, &frame, frame.len));
    try std.testing.expectEqualStrings("iccdrkiii", log.items);
    try std.testing.expectEqual(@as(usize, 2), cc);
    try std.testing.expectEqual(@as(usize, 5), ic);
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
    var cc: usize = 0;
    var ic: usize = 0;
    const hw = Hw{ .log = &log, .done_at = std.math.maxInt(u32), .clean_calls = &cc, .inv_calls = &ic };
    try std.testing.expectEqual(q.null_ptr, t.send(hw, null, &frame, 1));
    try std.testing.expectEqual(q.null_ptr, t.send(hw, &s, null, 1));
    try std.testing.expectEqual(q.invalid_arg, t.send(hw, &s, &frame, 0));
    try std.testing.expectEqual(q.invalid_arg, t.send(hw, &s, &frame, 65));
    try std.testing.expectEqual(t.hw_timeout, t.send(hw, &s, &frame, 8));
    try std.testing.expectEqualStrings("iccdrkiiie", log.items);
}

test "send re-arms an idle ring and info1Hi stays in DV" {
    var log: std.ArrayList(u8) = .empty;
    defer log.deinit(std.testing.allocator);
    var s = try freshState();
    q.setDt(&ring[3].base, 12);
    const frame = [_]u8{9};
    var cc: usize = 0;
    var ic: usize = 0;
    try std.testing.expectEqual(q.ok, t.send(Hw{ .log = &log, .done_at = 0, .clean_calls = &cc, .inv_calls = &ic }, &s, &frame, 1));
    try std.testing.expectEqualStrings("icdrccdrki", log.items);
    try std.testing.expectEqual(@as(u8, 14), q.getDt(&ring[3].base));
    try std.testing.expectEqual(@intFromPtr(&ring[0]), @intFromPtr(q.decodePtr(&ring[3].base).?));
    try std.testing.expectEqual(@as(u32, 0x400000), t.info1Hi(6));
    try std.testing.expectEqual(@as(u32, 0), t.info1Hi(7));
    try std.testing.expectEqual(@as(u32, 0), t.info1Hi(40));
}

test "send fails closed on D-cache clean, invalidate, or rearm reload errors" {
    var s = try freshState();
    const frame = [_]u8{ 0xAA, 0xBB, 0xCC };
    {
        var log: std.ArrayList(u8) = .empty;
        defer log.deinit(std.testing.allocator);
        var cc: usize = 0;
        var ic: usize = 0;
        const hw = Hw{ .log = &log, .done_at = 0, .clean_fail_at = 0, .clean_calls = &cc, .inv_calls = &ic };
        try std.testing.expectEqual(q.null_ptr, t.send(hw, &s, &frame, frame.len));
        try std.testing.expectEqualStrings("ice", log.items);
    }
    {
        var log: std.ArrayList(u8) = .empty;
        defer log.deinit(std.testing.allocator);
        var cc: usize = 0;
        var ic: usize = 0;
        const hw = Hw{ .log = &log, .done_at = 0, .clean_fail_at = 1, .clean_calls = &cc, .inv_calls = &ic };
        try std.testing.expectEqual(q.null_ptr, t.send(hw, &s, &frame, frame.len));
        try std.testing.expectEqualStrings("icce", log.items);
    }
    {
        var log: std.ArrayList(u8) = .empty;
        defer log.deinit(std.testing.allocator);
        var cc: usize = 0;
        var ic: usize = 0;
        const hw = Hw{ .log = &log, .done_at = 5, .inv_fail_at = 1, .clean_calls = &cc, .inv_calls = &ic };
        try std.testing.expectEqual(q.null_ptr, t.send(hw, &s, &frame, frame.len));
        try std.testing.expectEqualStrings("iccdrkie", log.items);
    }
    {
        var log: std.ArrayList(u8) = .empty;
        defer log.deinit(std.testing.allocator);
        var cc: usize = 0;
        var ic: usize = 0;
        q.setDt(&ring[3].base, 12);
        const hw = Hw{ .log = &log, .done_at = 0, .reload_err = t.hw_timeout, .clean_calls = &cc, .inv_calls = &ic };
        try std.testing.expectEqual(t.hw_timeout, t.send(hw, &s, &frame, frame.len));
        try std.testing.expectEqualStrings("icdr", log.items);
    }
}

var async_pool: [3 * 64]u8 = undefined;

test "RA8FW-2473: AsyncTxRing pipelines multi-descriptor TX and reclaims on IRQ without polling" {
    if (@intFromPtr(&ring) >= (@as(usize, 1) << 40) or @intFromPtr(&async_pool) >= (@as(usize, 1) << 40)) return error.SkipZigTest;
    var log: std.ArrayList(u8) = .empty;
    defer log.deinit(std.testing.allocator);
    ring = @splat(.{});
    var s: t.DefaultState = .{};
    s.tx_chain = &ring;
    s.tx_depth = 4; // 3 usable data slots + 1 terminator
    s.tx_pool = &async_pool;
    s.tx_slot_bytes = 64;
    s.tx_queue_index = 2;
    s.mac_port = 1;

    var cc: usize = 0;
    var ic: usize = 0;
    const hw_busy = Hw{ .log = &log, .done_at = std.math.maxInt(u32), .clean_calls = &cc, .inv_calls = &ic };
    var tx = t.AsyncTxRing{};
    const f1 = [_]u8{ 0x11, 0x22, 0x33 };
    const f2 = [_]u8{ 0x44, 0x55, 0x66, 0x77 };
    const f3 = [_]u8{ 0x88, 0x99 };

    try std.testing.expectEqual(q.ok, tx.enqueueAsync(hw_busy, &s, &f1, f1.len));
    try std.testing.expectEqual(q.ok, tx.enqueueAsync(hw_busy, &s, &f2, f2.len));
    try std.testing.expectEqual(q.ok, tx.enqueueAsync(hw_busy, &s, &f3, f3.len));
    try std.testing.expectEqual(@as(u32, 3), tx.in_flight);
    try std.testing.expectEqual(@as(u32, 0), tx.freeSlots(s.tx_depth));
    try std.testing.expectEqual(t.err_busy, tx.enqueueAsync(hw_busy, &s, &f1, f1.len));

    // Simulate TX completion IRQ reclaiming all 3 pipelined slots.
    const hw_done = Hw{ .log = &log, .done_at = 0, .clean_calls = &cc, .inv_calls = &ic };
    try std.testing.expectEqual(@as(u32, 3), tx.onTxIrq(hw_done, &s));
    try std.testing.expectEqual(@as(u32, 0), tx.in_flight);
    try std.testing.expectEqual(@as(u32, 3), tx.completed_total);
    try std.testing.expectEqual(@as(u32, 1), tx.irq_events);
}

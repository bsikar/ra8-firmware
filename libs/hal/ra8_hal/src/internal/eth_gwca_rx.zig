//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GWCA RX frame drain (RA8FW-856, was part of ra8_eth_gwca_default).
//! Exports live in src/eth_gwca_rx.zig. `hw` supplies
//! findSlot(chain, depth, dt, start, out) and nullPtr(msg).

pub const q = @import("eth_gwca_queue.zig");

/// Copies the slot's frame out after invalidating its DMA buffer, then hands
/// the slot back to the DMAC as FEMPTY with DS restored and descriptor cleaned.
pub fn drainSlot(hw: anytype, desc: *volatile q.Desc, out: [*]u8, capacity: u32, slot_bytes: u32, out_len: *u32) u16 {
    const buf = q.decodePtr(desc) orelse return q.invalid_arg;
    const ds = q.getDs(desc);
    if (ds > capacity) return q.invalid_arg;
    if (ds > 0 and !q.isNonCacheableSpan(@intFromPtr(buf), ds)) {
        const inv_err = hw.dcacheInvalidate(buf, ds);
        if (inv_err != q.ok) return inv_err;
    }
    @memcpy(out[0..ds], buf[0..ds]);
    out_len.* = ds;
    q.setDs(desc, slot_bytes);
    q.setDt(desc, q.dt_fempty);
    // Avoid cleaning 8B descriptors when the ring lives in non-cacheable SRAM
    // (0x2210_0000..0x2219_FFFF) so adjacent descriptors on a 32B cache line
    // are never clobbered (RA8FW-2197).
    const desc_ptr: *const anyopaque = @ptrCast(@volatileCast(desc));
    if (!q.isNonCacheableSpan(@intFromPtr(desc_ptr), @sizeOf(q.Desc))) {
        const cln_err = hw.dcacheClean(desc_ptr, @sizeOf(q.Desc));
        if (cln_err != q.ok) return cln_err;
    }
    hw.dsb();
    return q.ok;
}

/// Invalidates the RX descriptor ring, finds the next FSINGLE slot from the
/// head cursor, drains it coherently, and advances the cursor.
pub fn rxFrame(
    hw: anytype,
    chain: ?[*]volatile q.Desc,
    depth: u32,
    head: ?*u32,
    out: ?[*]u8,
    capacity: u32,
    slot_bytes: u32,
    out_len: ?*u32,
) u16 {
    const ch = chain orelse return hw.nullPtr("rx_frame: chain null");
    const h = head orelse return hw.nullPtr("rx_frame: head_idx null");
    const o = out orelse return hw.nullPtr("rx_frame: out_frame null");
    const len = out_len orelse return hw.nullPtr("rx_frame: out_len null");
    if (capacity == 0 or depth < 2) return q.invalid_arg;
    const ring_bytes_res = @mulWithOverflow(depth, @as(u32, @sizeOf(q.Desc)));
    if (ring_bytes_res[1] != 0) return q.invalid_arg;
    const ring_ptr: *const anyopaque = @ptrCast(@volatileCast(ch));
    if (!q.isNonCacheableSpan(@intFromPtr(ring_ptr), ring_bytes_res[0])) {
        const inv_ring_err = hw.dcacheInvalidate(ring_ptr, ring_bytes_res[0]);
        if (inv_ring_err != q.ok) return inv_ring_err;
    } else {
        hw.dsb();
    }
    const count = depth - 1;
    var slot: u32 = 0;
    const err = hw.findSlot(ch, depth, q.dt_fsingle, h.* % count, &slot);
    if (err != q.ok) return err;
    const drain = drainSlot(hw, &ch[slot], o, capacity, slot_bytes, len);
    if (drain != q.ok) return drain;
    h.* = (slot + 1) % count;
    return q.ok;
}

const std = @import("std");
const rx = @This();

/// findSlot is the real queue search; nullPtr records the message.
var rx_dummy_cnt: usize = 0;

const Hw = struct {
    last: *?[]const u8,
    inv_fail_at: ?usize = null,
    clean_fail: bool = false,
    inv_calls: *usize = &rx_dummy_cnt,
    clean_calls: *usize = &rx_dummy_cnt,
    dsb_calls: *usize = &rx_dummy_cnt,
    pub fn findSlot(self: Hw, chain: [*]volatile q.Desc, depth: u32, dt: u8, start: u32, out: *u32) u16 {
        return q.findSlot(self, chain, depth, dt, start, out);
    }
    pub fn dcacheInvalidate(self: Hw, _: ?*const anyopaque, _: u32) u16 {
        const n = self.inv_calls.*;
        self.inv_calls.* = n + 1;
        if (self.inv_fail_at) |at| if (n == at) return q.null_ptr;
        return q.ok;
    }
    pub fn dcacheClean(self: Hw, _: ?*const anyopaque, _: u32) u16 {
        self.clean_calls.* += 1;
        return if (self.clean_fail) q.null_ptr else q.ok;
    }
    pub fn dsb(self: Hw) void {
        self.dsb_calls.* += 1;
    }
    pub fn nullPtr(self: Hw, msg: [:0]const u8) u16 {
        self.last.* = msg;
        return q.null_ptr;
    }
};

/// Descriptor pointers are 40-bit (ptr_h:ptr_l), so frame buffers live in
/// the image's data section, which sits below 1 TiB on Linux, macOS and
/// Windows. Stack and heap addresses can be above it.
var bufs: [3][16]u8 = undefined;

fn lowOrSkip() !void {
    if (@intFromPtr(&bufs) >= (@as(usize, 1) << 40)) return error.SkipZigTest;
}

fn point(d: *q.Desc, buf: []u8) void {
    const addr: u64 = @intFromPtr(buf.ptr);
    d.ptr_h = @truncate(addr >> 32);
    d.ptr_l = @truncate(addr);
}

test "rxFrame copies the FSINGLE slot, re-arms it FEMPTY and advances the head" {
    try lowOrSkip();
    var last: ?[]const u8 = null;
    var chain: [4]q.Desc = @splat(.{});
    for (0..3) |i| {
        point(&chain[i], &bufs[i]);
        q.setDt(&chain[i], q.dt_fempty);
    }
    @memcpy(bufs[1][0..5], "hello");
    q.setDs(&chain[1], 5);
    q.setDt(&chain[1], q.dt_fsingle);
    var head: u32 = 0;
    var out: [16]u8 = undefined;
    var len: u32 = 0;
    try std.testing.expectEqual(q.ok, rx.rxFrame(Hw{ .last = &last }, &chain, 4, &head, &out, out.len, 16, &len));
    try std.testing.expectEqualStrings("hello", out[0..len]);
    try std.testing.expectEqual(@as(u32, 2), head);
    try std.testing.expectEqual(q.dt_fempty, q.getDt(&chain[1]));
    try std.testing.expectEqual(@as(u32, 16), q.getDs(&chain[1]));
    try std.testing.expectEqual(q.no_data, rx.rxFrame(Hw{ .last = &last }, &chain, 4, &head, &out, out.len, 16, &len));
}

test "rxFrame rejects a frame larger than the caller's buffer and leaves the slot" {
    try lowOrSkip();
    var last: ?[]const u8 = null;
    var chain: [2]q.Desc = @splat(.{});
    point(&chain[0], &bufs[0]);
    q.setDs(&chain[0], 12);
    q.setDt(&chain[0], q.dt_fsingle);
    var head: u32 = 0;
    var out: [8]u8 = undefined;
    var len: u32 = 0;
    try std.testing.expectEqual(q.invalid_arg, rx.rxFrame(Hw{ .last = &last }, &chain, 2, &head, &out, out.len, 16, &len));
    try std.testing.expectEqual(q.dt_fsingle, q.getDt(&chain[0]));
    try std.testing.expectEqual(@as(u32, 0), head);
}

test "rxFrame argument checks" {
    var last: ?[]const u8 = null;
    var chain: [4]q.Desc = @splat(.{});
    var head: u32 = 0;
    var out: [8]u8 = undefined;
    var len: u32 = 0;
    const hw = Hw{ .last = &last };
    try std.testing.expectEqual(q.null_ptr, rx.rxFrame(hw, null, 4, &head, &out, 8, 16, &len));
    try std.testing.expectEqualStrings("rx_frame: chain null", last.?);
    try std.testing.expectEqual(q.null_ptr, rx.rxFrame(hw, &chain, 4, &head, &out, 8, 16, null));
    try std.testing.expectEqualStrings("rx_frame: out_len null", last.?);
    try std.testing.expectEqual(q.invalid_arg, rx.rxFrame(hw, &chain, 4, &head, &out, 0, 16, &len));
    try std.testing.expectEqual(q.invalid_arg, rx.rxFrame(hw, &chain, 1, &head, &out, 8, 16, &len));
}

test "rxFrame runs ring+buffer D-cache invalidate, cleans re-armed descriptor, and fails closed" {
    try lowOrSkip();
    var last: ?[]const u8 = null;
    var chain: [4]q.Desc = @splat(.{});
    for (0..3) |i| {
        point(&chain[i], &bufs[i]);
        q.setDt(&chain[i], q.dt_fempty);
    }
    @memcpy(bufs[0][0..4], "ping");
    q.setDs(&chain[0], 4);
    q.setDt(&chain[0], q.dt_fsingle);
    var head: u32 = 0;
    var out: [16]u8 = @splat(0);
    var len: u32 = 0;

    var ic: usize = 0;
    var cc: usize = 0;
    var dc: usize = 0;
    const hw_inv_ring = Hw{ .last = &last, .inv_fail_at = 0, .inv_calls = &ic, .clean_calls = &cc, .dsb_calls = &dc };
    try std.testing.expectEqual(q.null_ptr, rx.rxFrame(hw_inv_ring, &chain, 4, &head, &out, out.len, 16, &len));
    try std.testing.expectEqual(@as(u32, 0), head);
    try std.testing.expectEqual(q.dt_fsingle, q.getDt(&chain[0]));

    ic = 0;
    const hw_inv_buf = Hw{ .last = &last, .inv_fail_at = 1, .inv_calls = &ic, .clean_calls = &cc, .dsb_calls = &dc };
    try std.testing.expectEqual(q.null_ptr, rx.rxFrame(hw_inv_buf, &chain, 4, &head, &out, out.len, 16, &len));
    try std.testing.expectEqual(@as(u32, 0), head);
    try std.testing.expectEqual(q.dt_fsingle, q.getDt(&chain[0]));

    ic = 0;
    cc = 0;
    const hw_cln = Hw{ .last = &last, .clean_fail = true, .inv_calls = &ic, .clean_calls = &cc, .dsb_calls = &dc };
    try std.testing.expectEqual(q.null_ptr, rx.rxFrame(hw_cln, &chain, 4, &head, &out, out.len, 16, &len));
    try std.testing.expectEqual(@as(u32, 0), head);

    q.setDs(&chain[0], 4);
    q.setDt(&chain[0], q.dt_fsingle);
    ic = 0;
    cc = 0;
    dc = 0;
    const hw_ok = Hw{ .last = &last, .inv_calls = &ic, .clean_calls = &cc, .dsb_calls = &dc };
    try std.testing.expectEqual(q.ok, rx.rxFrame(hw_ok, &chain, 4, &head, &out, out.len, 16, &len));
    try std.testing.expectEqualStrings("ping", out[0..len]);
    try std.testing.expectEqual(@as(usize, 2), ic);
    try std.testing.expectEqual(@as(usize, 1), cc);
    try std.testing.expectEqual(@as(usize, 1), dc);
    try std.testing.expectEqual(@as(u32, 1), head);
}

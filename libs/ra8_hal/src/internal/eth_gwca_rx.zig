//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GWCA RX frame drain (RA8FW-856, was part of ra8_eth_gwca_default.c).
//! Exports live in src/eth_gwca_rx_abi.zig. `hw` supplies
//! findSlot(chain, depth, dt, start, out) and nullPtr(msg).

pub const q = @import("eth_gwca_queue.zig");

/// Copies the slot's frame out and hands the slot back to the DMAC as
/// FEMPTY with DS restored to the full slot size.
pub fn drainSlot(desc: *volatile q.Desc, out: [*]u8, capacity: u32, slot_bytes: u32, out_len: *u32) u16 {
    const buf = q.decodePtr(desc) orelse return q.invalid_arg;
    const ds = q.getDs(desc);
    if (ds > capacity) return q.invalid_arg;
    @memcpy(out[0..ds], buf[0..ds]);
    out_len.* = ds;
    q.setDs(desc, slot_bytes);
    q.setDt(desc, q.dt_fempty);
    return q.ok;
}

/// Finds the next FSINGLE slot from the head cursor, drains it, advances.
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
    const count = depth - 1;
    var slot: u32 = 0;
    const err = hw.findSlot(ch, depth, q.dt_fsingle, h.* % count, &slot);
    if (err != q.ok) return err;
    const drain = drainSlot(&ch[slot], o, capacity, slot_bytes, len);
    if (drain != q.ok) return drain;
    h.* = (slot + 1) % count;
    return q.ok;
}

// --- tests ---

const std = @import("std");
const rx = @This();

/// findSlot is the real queue search; nullPtr records the message.
const Hw = struct {
    last: *?[]const u8,
    pub fn findSlot(self: Hw, chain: [*]volatile q.Desc, depth: u32, dt: u8, start: u32, out: *u32) u16 {
        return q.findSlot(self, chain, depth, dt, start, out);
    }
    pub fn nullPtr(self: Hw, msg: [*:0]const u8) u16 {
        self.last.* = std.mem.span(msg);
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

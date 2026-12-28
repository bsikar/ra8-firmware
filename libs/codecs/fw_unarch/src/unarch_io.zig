//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Flat-memory backing for the shared unarchiver read seam (`unarch_io`).

const std = @import("std");

/// Positioned byte reader callback shared by tar, gzip, and xz unarchivers.
pub const ReadFn = *const fn (ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) usize;

/// Flat-memory view descriptor.
pub const UnarchMem = struct {
    base: ?[*]const u8 = null,
    len: usize = 0,
};

/// Serve `[offset, offset + len)` clamped to the view's bounds by plain copy.
/// Reads at or past the end return 0 (EOF), as does a null context, view base,
/// or destination.
pub fn memRead(
    ctx: ?*anyopaque,
    offset: u64,
    buf: ?*anyopaque,
    len: usize,
) usize {
    const raw_ctx = ctx orelse return 0;
    if (@intFromPtr(raw_ctx) % @alignOf(UnarchMem) != 0) return 0;
    const m: *const UnarchMem = @ptrCast(@alignCast(raw_ctx));
    const base = m.base orelse return 0;
    const dst_raw = buf orelse return 0;
    if (offset >= m.len) return 0;
    const avail: u64 = @as(u64, m.len) - offset;
    const n: usize = @intCast(@min(@as(u64, len), avail));
    if (n == 0) return 0;
    const dst: [*]u8 = @ptrCast(dst_raw);
    const start: usize = @intCast(offset);
    @memcpy(dst[0..n], base[start..][0..n]);
    return n;
}

pub const unarch_mem_read = memRead;

var live_mem = UnarchMem{};
const null_mem = UnarchMem{ .base = null, .len = 4 };

fn stubView(base: [*]const u8, len: usize) *anyopaque {
    live_mem = .{ .base = base, .len = len };
    return @ptrCast(&live_mem);
}

test "null context, base, or destination read zero" {
    var payload: [8]u8 = .{ 1, 2, 3, 4, 5, 6, 7, 8 };
    var out: [8]u8 = undefined;
    const view = stubView(&payload, payload.len);
    try std.testing.expectEqual(@as(usize, 0), memRead(null, 0, &out, 4));
    try std.testing.expectEqual(@as(usize, 0), memRead(@ptrCast(@constCast(&null_mem)), 0, &out, 4));
    try std.testing.expectEqual(@as(usize, 0), memRead(view, 0, null, 4));
}

test "reads at or past the end read zero (EOF)" {
    var payload: [8]u8 = .{ 1, 2, 3, 4, 5, 6, 7, 8 };
    var out: [8]u8 = undefined;
    const view = stubView(&payload, payload.len);
    try std.testing.expectEqual(@as(usize, 0), memRead(view, payload.len, &out, 4));
    try std.testing.expectEqual(@as(usize, 0), memRead(view, payload.len + 1, &out, 4));
    try std.testing.expectEqual(@as(usize, 0), memRead(view, std.math.maxInt(u64), &out, 4));
}

test "reads clamp to the view's bounds" {
    var payload: [8]u8 = .{ 1, 2, 3, 4, 5, 6, 7, 8 };
    var out: [8]u8 = undefined;
    const view = stubView(&payload, payload.len);
    try std.testing.expectEqual(@as(usize, 8), memRead(view, 0, &out, 8));
    try std.testing.expectEqualSlices(u8, &payload, out[0..8]);
    try std.testing.expectEqual(@as(usize, 5), memRead(view, 3, &out, 16));
    try std.testing.expectEqualSlices(u8, payload[3..], out[0..5]);
}

test "zero-length request reads zero without touching anything" {
    var payload: [8]u8 = .{ 1, 2, 3, 4, 5, 6, 7, 8 };
    var out: [8]u8 = @splat(0);
    const view = stubView(&payload, payload.len);
    try std.testing.expectEqual(@as(usize, 0), memRead(view, 0, &out, 0));
    try std.testing.expectEqual(@as(usize, 0), memRead(view, payload.len, &out, 0));
    const zeros: [8]u8 = @splat(0);
    try std.testing.expectEqualSlices(u8, &zeros, &out);
}

test "adversarial: unaligned context pointer returns zero instead of trapping" {
    var raw: [32]u8 align(16) = @splat(0);
    var out: [8]u8 = @splat(0);
    const unaligned: *anyopaque = @ptrCast(&raw[1]);
    try std.testing.expectEqual(@as(usize, 0), memRead(unaligned, 0, &out, 4));
}

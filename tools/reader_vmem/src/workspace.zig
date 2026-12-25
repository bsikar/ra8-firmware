//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Checked split-region planning for reader_vmem cache RAM.

const std = @import("std");
const fw_mem = @import("fw_mem");

pub const frame_bytes: u32 = 4096;
pub const bucket_count: u32 = 1024;
pub const max_alignment: usize = @alignOf(std.c.max_align_t);

pub const Need = struct {
    frame_offset: usize,
    frame_bytes: usize,
    meta_offset: usize,
    meta_bytes: usize,
    key_offset: usize,
    key_bytes: usize,
    bucket_offset: usize,
    bucket_bytes: usize,
    total_bytes: usize,
};

pub const View = struct {
    frame_mem: [*]u8,
    meta: [*]fw_mem.keycache.Cell,
    keys: [*]fw_mem.vmem.Key,
    buckets: [*]i32,
};

fn placeRegion(cursor: usize, size: usize) ?struct { offset: usize, next: usize } {
    const rem = cursor % max_alignment;
    const pad = if (rem == 0) 0 else max_alignment - rem;
    const offset = std.math.add(usize, cursor, pad) catch return null;
    const next = std.math.add(usize, offset, size) catch return null;
    return .{ .offset = offset, .next = next };
}

fn regionValid(offset: usize, bytes: usize, total: usize) bool {
    return offset <= total and bytes <= (total - offset) and (offset % max_alignment) == 0;
}

/// Compute exact aligned workspace byte offsets and total high-water for `budget` frames.
pub fn require(budget: u32) ?Need {
    if (budget == 0) return null;
    const fbytes = std.math.mul(usize, budget, frame_bytes) catch return null;
    const mbytes = std.math.mul(usize, budget, @sizeOf(fw_mem.keycache.Cell)) catch return null;
    const kbytes = std.math.mul(usize, budget, @sizeOf(fw_mem.vmem.Key)) catch return null;
    const bbytes = std.math.mul(usize, bucket_count, @sizeOf(i32)) catch return null;

    var cursor: usize = 0;
    const r0 = placeRegion(cursor, fbytes) orelse return null;
    cursor = r0.next;
    const r1 = placeRegion(cursor, mbytes) orelse return null;
    cursor = r1.next;
    const r2 = placeRegion(cursor, kbytes) orelse return null;
    cursor = r2.next;
    const r3 = placeRegion(cursor, bbytes) orelse return null;

    return .{
        .frame_offset = r0.offset,
        .frame_bytes = fbytes,
        .meta_offset = r1.offset,
        .meta_bytes = mbytes,
        .key_offset = r2.offset,
        .key_bytes = kbytes,
        .bucket_offset = r3.offset,
        .bucket_bytes = bbytes,
        .total_bytes = r3.next,
    };
}

/// Bind aligned typed cache pointers into caller-owned `backing` matching `need`.
pub fn bind(backing: []u8, need: Need) ?View {
    if (need.frame_bytes == 0 or need.bucket_bytes == 0) return null;
    if (need.total_bytes == 0 or backing.len < need.total_bytes) return null;
    if ((@intFromPtr(backing.ptr) % max_alignment) != 0) return null;
    if (!regionValid(need.frame_offset, need.frame_bytes, need.total_bytes) or
        !regionValid(need.meta_offset, need.meta_bytes, need.total_bytes) or
        !regionValid(need.key_offset, need.key_bytes, need.total_bytes) or
        !regionValid(need.bucket_offset, need.bucket_bytes, need.total_bytes))
    {
        return null;
    }
    return .{
        .frame_mem = backing.ptr + need.frame_offset,
        .meta = @ptrCast(@alignCast(backing.ptr + need.meta_offset)),
        .keys = @ptrCast(@alignCast(backing.ptr + need.key_offset)),
        .buckets = @ptrCast(@alignCast(backing.ptr + need.bucket_offset)),
    };
}

test "reader_vmem workspace require rejects zero budget and aligns every region" {
    const testing = std.testing;
    try testing.expectEqual(@as(?Need, null), require(0));
    const need = require(16).?;
    try testing.expectEqual(@as(usize, 0), need.frame_offset % max_alignment);
    try testing.expectEqual(@as(usize, 0), need.meta_offset % max_alignment);
    try testing.expectEqual(@as(usize, 0), need.key_offset % max_alignment);
    try testing.expectEqual(@as(usize, 0), need.bucket_offset % max_alignment);
    try testing.expect(regionValid(need.frame_offset, need.frame_bytes, need.total_bytes));
    try testing.expect(regionValid(need.bucket_offset, need.bucket_bytes, need.total_bytes));
    try testing.expect(need.total_bytes >= 16 * frame_bytes);
}

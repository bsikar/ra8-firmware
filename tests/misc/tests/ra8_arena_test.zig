// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_arena.c`.

const std = @import("std");
const c = @import("c");

const k_t_region_bytes: u32 = 4096;

var s_region: [k_t_region_bytes]u8 align(16) = @splat(0);

fn hostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

test "arena carve / align / remaining" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var a = std.mem.zeroes(c.ra8_arena_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_init(&a, &s_region, k_t_region_bytes));
    var rem: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&a, &rem));
    try std.testing.expectEqual(k_t_region_bytes, rem);

    var p1: ?*anyopaque = null;
    var p2: ?*anyopaque = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_carve(&a, 100, 8, &p1));
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(p1.?) % 8);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_carve(&a, 64, 64, &p2));
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(p2.?) % 64);
    try std.testing.expect(@intFromPtr(p2.?) >= @intFromPtr(p1.?) + 100);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&a, &rem));
    try std.testing.expect(rem < k_t_region_bytes);

    var rem_before: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&a, &rem_before));
    var big: ?*anyopaque = null;
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_arena_carve(&a, k_t_region_bytes, 4, &big));
    var rem_after: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&a, &rem_after));
    try std.testing.expectEqual(rem_before, rem_after);
}

test "arena validation" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var a = std.mem.zeroes(c.ra8_arena_t);
    var ptr: ?*anyopaque = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_arena_init(null, &s_region, k_t_region_bytes));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_arena_init(&a, null, k_t_region_bytes));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_arena_init(&a, &s_region, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_init(&a, &s_region, k_t_region_bytes));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_arena_carve(null, 8, 8, &ptr));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_arena_carve(&a, 8, 8, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_arena_carve(&a, 0, 8, &ptr));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_arena_carve(&a, 8, 0, &ptr));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_arena_carve(&a, 8, 6, &ptr));
    var rem: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_arena_remaining(null, &rem));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_arena_remaining(&a, null));
}

test "arena carve_all fills a workspace" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var a = std.mem.zeroes(c.ra8_arena_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_init(&a, &s_region, k_t_region_bytes));

    var records: ?*anyopaque = null;
    var tile: ?*anyopaque = null;
    var scratch: ?*anyopaque = null;
    var trailer: ?*anyopaque = null;
    const slots = [_]c.ra8_arena_slot_t{
        .{ .bytes = 100, .@"align" = 4, .out_ptr = &records },
        .{ .bytes = 200, .@"align" = 32, .out_ptr = &tile },
        .{ .bytes = 64, .@"align" = 8, .out_ptr = &scratch },
        .{ .bytes = 1, .@"align" = 1, .out_ptr = &trailer },
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_carve_all(&a, &slots, slots.len));

    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(records.?) % 4);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(tile.?) % 32);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(scratch.?) % 8);
    try std.testing.expect(@intFromPtr(tile.?) >= @intFromPtr(records.?) + 100);
    try std.testing.expect(@intFromPtr(scratch.?) >= @intFromPtr(tile.?) + 200);
    try std.testing.expect(@intFromPtr(trailer.?) >= @intFromPtr(scratch.?) + 64);

    var rem: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&a, &rem));
    try std.testing.expect(rem < k_t_region_bytes);
}

test "arena carve_all is all-or-nothing" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var a = std.mem.zeroes(c.ra8_arena_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_init(&a, &s_region, k_t_region_bytes));
    var before: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&a, &before));

    var first: ?*anyopaque = null;
    var second: ?*anyopaque = null;
    const too_big = [_]c.ra8_arena_slot_t{
        .{ .bytes = 64, .@"align" = 8, .out_ptr = &first },
        .{ .bytes = k_t_region_bytes, .@"align" = 8, .out_ptr = &second },
    };
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_arena_carve_all(&a, &too_big, too_big.len));
    try std.testing.expect(first == null);
    try std.testing.expect(second == null);

    const bad_align = [_]c.ra8_arena_slot_t{
        .{ .bytes = 64, .@"align" = 8, .out_ptr = &first },
        .{ .bytes = 64, .@"align" = 6, .out_ptr = &second },
    };
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_arena_carve_all(&a, &bad_align, bad_align.len),
    );
    try std.testing.expect(first == null);

    const no_sink = [_]c.ra8_arena_slot_t{
        .{ .bytes = 64, .@"align" = 8, .out_ptr = null },
    };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_arena_carve_all(&a, &no_sink, no_sink.len));

    const zero_bytes = [_]c.ra8_arena_slot_t{
        .{ .bytes = 0, .@"align" = 8, .out_ptr = &first },
    };
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_arena_carve_all(&a, &zero_bytes, zero_bytes.len),
    );

    const one = [_]c.ra8_arena_slot_t{
        .{ .bytes = 8, .@"align" = 8, .out_ptr = &first },
    };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_arena_carve_all(null, &one, one.len));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_arena_carve_all(&a, null, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_arena_carve_all(&a, &one, 0));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_arena_carve_all(&a, &one, @as(u32, c.k_ra8_arena_slot_cap) + 1),
    );

    var after: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&a, &after));
    try std.testing.expectEqual(before, after);
}

test "arena high water across reset" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var a = std.mem.zeroes(c.ra8_arena_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_init(&a, &s_region, k_t_region_bytes));
    var peak: u32 = 1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_high_water(&a, &peak));
    try std.testing.expectEqual(@as(u32, 0), peak);

    var big: ?*anyopaque = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_carve(&a, 1000, 8, &big));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_high_water(&a, &peak));
    try std.testing.expectEqual(@as(u32, 1000), peak);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_reset(&a));
    var rem: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&a, &rem));
    try std.testing.expectEqual(k_t_region_bytes, rem);

    var small: ?*anyopaque = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_carve(&a, 8, 8, &small));
    try std.testing.expect(small == big);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_high_water(&a, &peak));
    try std.testing.expectEqual(@as(u32, 1000), peak);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_arena_high_water(null, &peak));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_arena_high_water(&a, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_arena_reset(null));
}

test "arena carve_remaining takes the tail" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var region: [256]u8 align(16) = @splat(0);
    var a = std.mem.zeroes(c.ra8_arena_t);
    var tail: ?*anyopaque = null;
    var bytes: u32 = 0;
    var remaining: u32 = 1;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_init(&a, &region, region.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_carve_remaining(&a, 1, &tail, &bytes));
    try std.testing.expectEqual(@intFromPtr(&region), @intFromPtr(tail.?));
    try std.testing.expectEqual(@as(u32, region.len), bytes);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&a, &remaining));
    try std.testing.expectEqual(@as(u32, 0), remaining);

    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_arena_carve_remaining(&a, 1, &tail, &bytes));

    var head: ?*anyopaque = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_init(&a, &region, region.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_carve(&a, 10, 1, &head));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_carve_remaining(&a, 16, &tail, &bytes));
    try std.testing.expectEqual(@intFromPtr(&region[16]), @intFromPtr(tail.?));
    try std.testing.expectEqual(@as(u32, region.len - 16), bytes);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&a, &remaining));
    try std.testing.expectEqual(@as(u32, 0), remaining);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_init(&a, &region, region.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_carve(&a, region.len, 1, &head));
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_arena_carve_remaining(&a, 1, &tail, &bytes));

    var peak: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_high_water(&a, &peak));
    try std.testing.expectEqual(@as(u32, region.len), peak);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_init(&a, &region, region.len));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_arena_carve_remaining(null, 1, &tail, &bytes));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_arena_carve_remaining(&a, 1, null, &bytes));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_arena_carve_remaining(&a, 1, &tail, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_arena_carve_remaining(&a, 0, &tail, &bytes));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_arena_carve_remaining(&a, 3, &tail, &bytes));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&a, &remaining));
    try std.testing.expectEqual(@as(u32, region.len), remaining);
}

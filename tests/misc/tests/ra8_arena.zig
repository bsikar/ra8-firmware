// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_arena`.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const fw_mem = @import("fw_mem");

const FwArena = fw_mem.arena.Arena;
const FwArenaSlot = fw_mem.arena.Slot;
const ra8_arena_slot_cap: u32 = fw_mem.arena.Limits.slot_cap;

fn fwArenaInit(arena: ?*FwArena, base: ?*anyopaque, size: u32) err.Err {
    const self = arena orelse return err.null_ptr;
    const region = base orelse return err.null_ptr;
    return fw_mem.arena.init(self, @ptrCast(region), size).code();
}
fn fwArenaCarve(arena: ?*FwArena, bytes: u32, alignment: u32, out_ptr: ?*?*anyopaque) err.Err {
    const self = arena orelse return err.null_ptr;
    const dst = out_ptr orelse return err.null_ptr;
    return fw_mem.arena.carve(self, bytes, alignment, dst).code();
}
fn fwArenaRemaining(arena: ?*const FwArena, out_rem: ?*u32) err.Err {
    const self = arena orelse return err.null_ptr;
    const dst = out_rem orelse return err.null_ptr;
    dst.* = fw_mem.arena.remaining(self);
    return err.ok;
}
fn fwArenaHighWater(arena: ?*const FwArena, out_hw: ?*u32) err.Err {
    const self = arena orelse return err.null_ptr;
    const dst = out_hw orelse return err.null_ptr;
    dst.* = fw_mem.arena.highWater(self);
    return err.ok;
}
fn fwArenaReset(arena: ?*FwArena) err.Err {
    const self = arena orelse return err.null_ptr;
    fw_mem.arena.reset(self);
    return err.ok;
}
fn fwArenaCarveAll(arena: ?*FwArena, slots: ?[*]const FwArenaSlot, count: u32) err.Err {
    const self = arena orelse return err.null_ptr;
    const ptr = slots orelse return err.null_ptr;
    return fw_mem.arena.carveAll(self, ptr[0..count]).code();
}
fn fwArenaCarveRemaining(arena: ?*FwArena, alignment: u32, min_bytes: u32, out_ptr: ?*?*anyopaque, out_bytes: ?*u32) err.Err {
    const self = arena orelse return err.null_ptr;
    const dst = out_ptr orelse return err.null_ptr;
    const size_dst = out_bytes orelse return err.null_ptr;
    return fw_mem.arena.carveRemaining(self, alignment, min_bytes, dst, size_dst).code();
}

const t_region_bytes: u32 = 4096;

var state_region: [t_region_bytes]u8 align(16) = @splat(0);

fn hostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

test "arena carve / align / remaining" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var a: FwArena = .{};
    try std.testing.expectEqual(err.ok, fwArenaInit(&a, &state_region, t_region_bytes));
    var rem: u32 = 0;
    try std.testing.expectEqual(err.ok, fwArenaRemaining(&a, &rem));
    try std.testing.expectEqual(t_region_bytes, rem);

    var p1: ?*anyopaque = null;
    var p2: ?*anyopaque = null;
    try std.testing.expectEqual(err.ok, fwArenaCarve(&a, 100, 8, &p1));
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(p1.?) % 8);
    try std.testing.expectEqual(err.ok, fwArenaCarve(&a, 64, 64, &p2));
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(p2.?) % 64);
    try std.testing.expect(@intFromPtr(p2.?) >= @intFromPtr(p1.?) + 100);

    try std.testing.expectEqual(err.ok, fwArenaRemaining(&a, &rem));
    try std.testing.expect(rem < t_region_bytes);

    var rem_before: u32 = 0;
    try std.testing.expectEqual(err.ok, fwArenaRemaining(&a, &rem_before));
    var big: ?*anyopaque = null;
    try std.testing.expectEqual(err.no_mem, fwArenaCarve(&a, t_region_bytes, 4, &big));
    var rem_after: u32 = 0;
    try std.testing.expectEqual(err.ok, fwArenaRemaining(&a, &rem_after));
    try std.testing.expectEqual(rem_before, rem_after);
}

test "arena validation" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var a: FwArena = .{};
    var ptr: ?*anyopaque = null;
    try std.testing.expectEqual(err.null_ptr, fwArenaInit(null, &state_region, t_region_bytes));
    try std.testing.expectEqual(err.null_ptr, fwArenaInit(&a, null, t_region_bytes));
    try std.testing.expectEqual(err.invalid_size, fwArenaInit(&a, &state_region, 0));

    try std.testing.expectEqual(err.ok, fwArenaInit(&a, &state_region, t_region_bytes));
    try std.testing.expectEqual(err.null_ptr, fwArenaCarve(null, 8, 8, &ptr));
    try std.testing.expectEqual(err.null_ptr, fwArenaCarve(&a, 8, 8, null));
    try std.testing.expectEqual(err.invalid_size, fwArenaCarve(&a, 0, 8, &ptr));
    try std.testing.expectEqual(err.invalid_arg, fwArenaCarve(&a, 8, 0, &ptr));
    try std.testing.expectEqual(err.invalid_arg, fwArenaCarve(&a, 8, 6, &ptr));
    var rem: u32 = 0;
    try std.testing.expectEqual(err.null_ptr, fwArenaRemaining(null, &rem));
    try std.testing.expectEqual(err.null_ptr, fwArenaRemaining(&a, null));
}

test "arena carve_all fills a workspace" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var a: FwArena = .{};
    try std.testing.expectEqual(err.ok, fwArenaInit(&a, &state_region, t_region_bytes));

    var records: ?*anyopaque = null;
    var tile: ?*anyopaque = null;
    var scratch: ?*anyopaque = null;
    var trailer: ?*anyopaque = null;
    const slots = [_]FwArenaSlot{
        .{ .bytes = 100, .@"align" = 4, .out_ptr = &records },
        .{ .bytes = 200, .@"align" = 32, .out_ptr = &tile },
        .{ .bytes = 64, .@"align" = 8, .out_ptr = &scratch },
        .{ .bytes = 1, .@"align" = 1, .out_ptr = &trailer },
    };
    try std.testing.expectEqual(err.ok, fwArenaCarveAll(&a, &slots, slots.len));

    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(records.?) % 4);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(tile.?) % 32);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(scratch.?) % 8);
    try std.testing.expect(@intFromPtr(tile.?) >= @intFromPtr(records.?) + 100);
    try std.testing.expect(@intFromPtr(scratch.?) >= @intFromPtr(tile.?) + 200);
    try std.testing.expect(@intFromPtr(trailer.?) >= @intFromPtr(scratch.?) + 64);

    var rem: u32 = 0;
    try std.testing.expectEqual(err.ok, fwArenaRemaining(&a, &rem));
    try std.testing.expect(rem < t_region_bytes);
}

test "arena carve_all is all-or-nothing" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var a: FwArena = .{};
    try std.testing.expectEqual(err.ok, fwArenaInit(&a, &state_region, t_region_bytes));
    var before: u32 = 0;
    try std.testing.expectEqual(err.ok, fwArenaRemaining(&a, &before));

    var first: ?*anyopaque = null;
    var second: ?*anyopaque = null;
    const too_big = [_]FwArenaSlot{
        .{ .bytes = 64, .@"align" = 8, .out_ptr = &first },
        .{ .bytes = t_region_bytes, .@"align" = 8, .out_ptr = &second },
    };
    try std.testing.expectEqual(err.no_mem, fwArenaCarveAll(&a, &too_big, too_big.len));
    try std.testing.expect(first == null);
    try std.testing.expect(second == null);

    const bad_align = [_]FwArenaSlot{
        .{ .bytes = 64, .@"align" = 8, .out_ptr = &first },
        .{ .bytes = 64, .@"align" = 6, .out_ptr = &second },
    };
    try std.testing.expectEqual(
        err.invalid_arg,
        fwArenaCarveAll(&a, &bad_align, bad_align.len),
    );
    try std.testing.expect(first == null);

    const no_sink = [_]FwArenaSlot{
        .{ .bytes = 64, .@"align" = 8, .out_ptr = null },
    };
    try std.testing.expectEqual(err.null_ptr, fwArenaCarveAll(&a, &no_sink, no_sink.len));

    const zero_bytes = [_]FwArenaSlot{
        .{ .bytes = 0, .@"align" = 8, .out_ptr = &first },
    };
    try std.testing.expectEqual(
        err.invalid_size,
        fwArenaCarveAll(&a, &zero_bytes, zero_bytes.len),
    );

    const one = [_]FwArenaSlot{
        .{ .bytes = 8, .@"align" = 8, .out_ptr = &first },
    };
    try std.testing.expectEqual(err.null_ptr, fwArenaCarveAll(null, &one, one.len));
    try std.testing.expectEqual(err.null_ptr, fwArenaCarveAll(&a, null, 1));
    try std.testing.expectEqual(err.invalid_arg, fwArenaCarveAll(&a, &one, 0));
    try std.testing.expectEqual(
        err.invalid_arg,
        fwArenaCarveAll(&a, &one, @as(u32, ra8_arena_slot_cap) + 1),
    );

    var after: u32 = 0;
    try std.testing.expectEqual(err.ok, fwArenaRemaining(&a, &after));
    try std.testing.expectEqual(before, after);
}

test "arena high water across reset" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var a: FwArena = .{};
    try std.testing.expectEqual(err.ok, fwArenaInit(&a, &state_region, t_region_bytes));
    var peak: u32 = 1;
    try std.testing.expectEqual(err.ok, fwArenaHighWater(&a, &peak));
    try std.testing.expectEqual(@as(u32, 0), peak);

    var big: ?*anyopaque = null;
    try std.testing.expectEqual(err.ok, fwArenaCarve(&a, 1000, 8, &big));
    try std.testing.expectEqual(err.ok, fwArenaHighWater(&a, &peak));
    try std.testing.expectEqual(@as(u32, 1000), peak);

    try std.testing.expectEqual(err.ok, fwArenaReset(&a));
    var rem: u32 = 0;
    try std.testing.expectEqual(err.ok, fwArenaRemaining(&a, &rem));
    try std.testing.expectEqual(t_region_bytes, rem);

    var small: ?*anyopaque = null;
    try std.testing.expectEqual(err.ok, fwArenaCarve(&a, 8, 8, &small));
    try std.testing.expect(small == big);
    try std.testing.expectEqual(err.ok, fwArenaHighWater(&a, &peak));
    try std.testing.expectEqual(@as(u32, 1000), peak);

    try std.testing.expectEqual(err.null_ptr, fwArenaHighWater(null, &peak));
    try std.testing.expectEqual(err.null_ptr, fwArenaHighWater(&a, null));
    try std.testing.expectEqual(err.null_ptr, fwArenaReset(null));
}

test "arena carve_remaining takes the tail" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var region: [256]u8 align(16) = @splat(0);
    var a: FwArena = .{};
    var tail: ?*anyopaque = null;
    var bytes: u32 = 0;
    var remaining: u32 = 1;

    try std.testing.expectEqual(err.ok, fwArenaInit(&a, &region, region.len));
    try std.testing.expectEqual(err.ok, fwArenaCarveRemaining(&a, 1, &tail, &bytes));
    try std.testing.expectEqual(@intFromPtr(&region), @intFromPtr(tail.?));
    try std.testing.expectEqual(@as(u32, region.len), bytes);
    try std.testing.expectEqual(err.ok, fwArenaRemaining(&a, &remaining));
    try std.testing.expectEqual(@as(u32, 0), remaining);

    try std.testing.expectEqual(err.no_mem, fwArenaCarveRemaining(&a, 1, &tail, &bytes));

    var head: ?*anyopaque = null;
    try std.testing.expectEqual(err.ok, fwArenaInit(&a, &region, region.len));
    try std.testing.expectEqual(err.ok, fwArenaCarve(&a, 10, 1, &head));
    try std.testing.expectEqual(err.ok, fwArenaCarveRemaining(&a, 16, &tail, &bytes));
    try std.testing.expectEqual(@intFromPtr(&region[16]), @intFromPtr(tail.?));
    try std.testing.expectEqual(@as(u32, region.len - 16), bytes);
    try std.testing.expectEqual(err.ok, fwArenaRemaining(&a, &remaining));
    try std.testing.expectEqual(@as(u32, 0), remaining);

    try std.testing.expectEqual(err.ok, fwArenaInit(&a, &region, region.len));
    try std.testing.expectEqual(err.ok, fwArenaCarve(&a, region.len, 1, &head));
    try std.testing.expectEqual(err.no_mem, fwArenaCarveRemaining(&a, 1, &tail, &bytes));

    var peak: u32 = 0;
    try std.testing.expectEqual(err.ok, fwArenaHighWater(&a, &peak));
    try std.testing.expectEqual(@as(u32, region.len), peak);

    try std.testing.expectEqual(err.ok, fwArenaInit(&a, &region, region.len));
    try std.testing.expectEqual(err.null_ptr, fwArenaCarveRemaining(null, 1, &tail, &bytes));
    try std.testing.expectEqual(err.null_ptr, fwArenaCarveRemaining(&a, 1, null, &bytes));
    try std.testing.expectEqual(err.null_ptr, fwArenaCarveRemaining(&a, 1, &tail, null));
    try std.testing.expectEqual(err.invalid_arg, fwArenaCarveRemaining(&a, 0, &tail, &bytes));
    try std.testing.expectEqual(err.invalid_arg, fwArenaCarveRemaining(&a, 3, &tail, &bytes));
    try std.testing.expectEqual(err.ok, fwArenaRemaining(&a, &remaining));
    try std.testing.expectEqual(@as(u32, region.len), remaining);
}

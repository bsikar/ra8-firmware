// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Fuzz tests for `fuzz_ra8_c6link_rpc`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_c6link = @import("fw_c6link");
const fuzz_common = @import("fuzz_common.zig");

const err = fw_core.err;

const c6_header: usize = 9;
const mode_wrap: u8 = 0x01;
const mode_armed: u8 = 0x02;
const c6_arena_bytes: usize = fw_c6link.types.ra8_c6link_arena_min;
const c6_frame_bytes: usize = fw_c6link.types.ra8_c6link_frame_bytes;

var link: fw_c6link.Link = .{};
var state_stats: fw_c6link.Stats = .{};
var state_arena: [c6_arena_bytes]u8 align(8) = undefined;
var frame: [c6_frame_bytes]u8 = undefined;

// Note for W5C: `fw_c6link.types.{EventCb,TakeFn}` still require C calling convention.
fn fuzzC6Event(_: ?*anyopaque, ev: ?*const fw_c6link.Event) callconv(.c) void {
    if (ev) |ptr| {
        const sink: u8 = @intCast(ptr.kind);
        std.mem.doNotOptimizeAway(sink);
    }
}

fn fuzzC6Take(_: ?*anyopaque, msg: ?*const anyopaque) callconv(.c) err.Err {
    if (msg == null) return err.validation_failed;
    const rpc: *const fw_c6link.proto.schema.RpcMessage = @ptrCast(@alignCast(msg.?));
    return if (rpc.msg_id != .invalid) err.ok else err.validation_failed;
}

fn fuzzC6Reset() void {
    link = .{};
    state_stats = .{};
    link.arena = &state_arena;
    link.arena_bytes = @intCast(state_arena.len);
    link.event_cb = fuzzC6Event;
    link.stats = &state_stats;
    link.open = true;
}

fn fuzzC6Wrap(body: []const u8) u16 {
    if (body.len > std.math.maxInt(u16)) return 0;
    var at: u16 = 0;
    if (fw_c6link.lib.wire.tlvOpen(&frame, @intCast(frame.len), @intCast(body.len), &at) != err.ok) {
        return 0;
    }
    if (@as(usize, at) + body.len > frame.len) return 0;
    @memcpy(frame[at..][0..body.len], body);
    return @intCast(@as(usize, at) + body.len);
}

fn fuzzOne(data: []const u8) !void {
    fuzz_common.installLogSink();
    if (data.len < c6_header or (data.len - c6_header) > c6_frame_bytes) return;

    const mode = data[0];
    const body = data[c6_header..];
    fuzzC6Reset();

    if ((mode & mode_armed) != 0) {
        link.wait.armed = true;
        link.wait.uid = std.mem.readInt(u32, data[1..5], .little);
        link.wait.resp_id = std.mem.readInt(u32, data[5..9], .little);
        link.wait.take = fuzzC6Take;
    }

    var source: []const u8 = body;
    var len: u16 = @intCast(body.len);
    if ((mode & mode_wrap) != 0) {
        len = fuzzC6Wrap(body);
        if (len == 0) return;
        source = frame[0..len];
    }

    const alloc_len: usize = if (len == 0) 1 else len;
    const payload = try std.testing.allocator.alloc(u8, alloc_len);
    defer std.testing.allocator.free(payload);
    if (len > 0) {
        @memcpy(payload[0..len], source[0..len]);
    }
    _ = fw_c6link.lib.consume.rpcConsume(&link, payload.ptr, len);

    try std.testing.expectEqual(@as(u32, 0), link.arena_used);
    try std.testing.expectEqual(@as(u32, 0), link.arena_last);
}

const seed_raw = [_]u8{ 0x00, 1, 0, 0, 0, 2, 0, 0, 0, 0x08, 0x01, 0x10, 0x01 };
const seed_wrapped_armed = [_]u8{ 0x03, 1, 0, 0, 0, 0x02, 0x01, 0, 0, 0x08, 0x02, 0x10, 0x01 };
const corpus = [_][]const u8{ &seed_raw, &seed_wrapped_armed };

test "c6link rpc_consume leaves decode arena empty across wrapped and armed paths" {
    for (corpus) |item| try fuzzOne(item);
}

test "fuzz: c6link rpc decode" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            var buf: [c6_header + c6_frame_bytes]u8 = undefined;
            try fuzzOne(fuzz_common.nextInput(smith, &buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&corpus);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}

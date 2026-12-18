// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/fuzz/src/fuzz_ra8_c6link_rpc.c`.

const std = @import("std");
const c = @import("fuzz_bench_test_compat");
const fuzz_common = @import("fuzz_common.zig");

const c6_header: usize = 9;
const mode_wrap: u8 = 0x01;
const mode_armed: u8 = 0x02;
const c6_arena_bytes: usize = c.k_ra8_c6link_arena_min;
const c6_frame_bytes: usize = c.k_ra8_c6link_frame_bytes;

var s_link: c.fw_c6link_t = .{};
var s_stats: c.fw_c6link_stats_t = .{};
var s_arena: [c6_arena_bytes]u8 align(8) = undefined;
var s_frame: [c6_frame_bytes]u8 = undefined;

fn fuzzC6Event(_: ?*anyopaque, ev: ?*const c.fw_c6link_event_t) callconv(.c) void {
    if (ev) |ptr| {
        const sink: u8 = @intCast(ptr.kind);
        std.mem.doNotOptimizeAway(sink);
    }
}

fn fuzzC6Take(_: ?*anyopaque, msg: ?*const anyopaque) callconv(.c) c.ra8_err_t {
    if (msg == null) return c.k_ra8_err_validation_failed;
    const rpc: *const c.Rpc = @ptrCast(@alignCast(msg.?));
    return if (rpc.msg_id != 0) c.k_ra8_ok else c.k_ra8_err_validation_failed;
}

fn fuzzC6Reset() void {
    s_link = .{};
    s_stats = .{};
    s_link.arena = &s_arena;
    s_link.arena_bytes = @intCast(s_arena.len);
    s_link.event_cb = fuzzC6Event;
    s_link.stats = &s_stats;
    s_link.open = true;
}

fn fuzzC6Wrap(body: []const u8) u16 {
    if (body.len > std.math.maxInt(u16)) return 0;
    var at: u16 = 0;
    if (c.priv_c6link_tlv_open(&s_frame, @intCast(s_frame.len), @intCast(body.len), &at) != c.k_ra8_ok) {
        return 0;
    }
    if (@as(usize, at) + body.len > s_frame.len) return 0;
    @memcpy(s_frame[at..][0..body.len], body);
    return @intCast(@as(usize, at) + body.len);
}

fn fuzzOne(data: []const u8) !void {
    fuzz_common.installLogSink();
    if (data.len < c6_header or (data.len - c6_header) > c6_frame_bytes) return;

    const mode = data[0];
    const body = data[c6_header..];
    fuzzC6Reset();

    if ((mode & mode_armed) != 0) {
        s_link.wait.armed = true;
        s_link.wait.uid = std.mem.readInt(u32, data[1..5], .little);
        s_link.wait.resp_id = std.mem.readInt(u32, data[5..9], .little);
        s_link.wait.take = fuzzC6Take;
    }

    var source: []const u8 = body;
    var len: u16 = @intCast(body.len);
    if ((mode & mode_wrap) != 0) {
        len = fuzzC6Wrap(body);
        if (len == 0) return;
        source = s_frame[0..len];
    }

    const alloc_len: usize = if (len == 0) 1 else len;
    const payload = try std.testing.allocator.alloc(u8, alloc_len);
    defer std.testing.allocator.free(payload);
    if (len > 0) {
        @memcpy(payload[0..len], source[0..len]);
    }
    _ = c.priv_c6link_rpc_consume(&s_link, payload.ptr, len);

    try std.testing.expectEqual(@as(u32, 0), s_link.arena_used);
    try std.testing.expectEqual(@as(u32, 0), s_link.arena_last);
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

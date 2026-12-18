// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/fuzz/src/fuzz_ra8_tls.c`.

const std = @import("std");
const c = @import("fuzz_bench_test_compat");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 4096;
const loop_cap: usize = 4096;
const recv_chunk: usize = 256;

const LoopCtx = struct {
    buf: [loop_cap]u8 = @splat(0),
    count: u16 = 0,
    head: u16 = 0,
    tail: u16 = 0,
    feed_data: []const u8 = &.{},
    feed_pos: usize = 0,
};

var s_loop: LoopCtx = .{};
var s_initialized: bool = false;

fn loopSend(_: ?*anyopaque, buf: [*c]const u8, len: usize, out_sent: ?*usize) callconv(.c) c.ra8_err_t {
    var written: usize = 0;
    while (written < len and s_loop.count < loop_cap) {
        s_loop.buf[s_loop.head] = buf[written];
        s_loop.head = @intCast((@as(usize, s_loop.head) + 1) % loop_cap);
        s_loop.count += 1;
        written += 1;
    }
    if (out_sent) |ptr| ptr.* = written;
    return c.k_ra8_ok;
}

fn loopRecv(_: ?*anyopaque, buf: [*c]u8, len: usize, out_received: ?*usize) callconv(.c) c.ra8_err_t {
    var produced: usize = 0;
    while (produced < len and s_loop.feed_pos < s_loop.feed_data.len) {
        buf[produced] = s_loop.feed_data[s_loop.feed_pos];
        s_loop.feed_pos += 1;
        produced += 1;
    }
    while (produced < len and s_loop.count > 0) {
        buf[produced] = s_loop.buf[s_loop.tail];
        s_loop.tail = @intCast((@as(usize, s_loop.tail) + 1) % loop_cap);
        s_loop.count -= 1;
        produced += 1;
    }
    if (out_received) |ptr| ptr.* = produced;
    return c.k_ra8_ok;
}

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > max_input) return;
    if (!s_initialized) {
        if (c.fw_tls_global_init() != c.k_ra8_ok) return;
        s_initialized = true;
    }

    s_loop = .{ .feed_data = data };

    var cfg: c.fw_tls_session_cfg_t = .{};
    cfg.transport.send = loopSend;
    cfg.transport.recv = loopRecv;
    cfg.transport.ctx = null;
    cfg.server_name = null;

    var session: c.fw_tls_session_t = null;
    if (c.fw_tls_session_open(&session, &cfg) != c.k_ra8_ok) return;
    _ = c.fw_tls_handshake(session);

    var sent: usize = 0;
    _ = c.fw_tls_send(session, data.ptr, data.len, &sent);

    var recv_buf: [recv_chunk]u8 = undefined;
    var received: usize = 0;
    _ = c.fw_tls_recv(session, &recv_buf, recv_buf.len, &received);

    _ = c.fw_tls_session_close(session);
}

const seed_tls_rec = [_]u8{ 0x16, 0x03, 0x01, 0x00, 0x05, 0x01, 0x00, 0x00, 0x01, 0x00 };
const seed_malformed = [_]u8{ 0xFF, 0xFF, 0xFF, 0xFF };
const corpus = [_][]const u8{ &seed_tls_rec, &seed_malformed };

test "tls loopback session handles arbitrary records safely" {
    for (corpus) |item| fuzzOne(item);
}

test "fuzz: tls session loopback" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            var buf: [max_input]u8 = undefined;
            fuzzOne(fuzz_common.nextInput(smith, &buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&corpus);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}

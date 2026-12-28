// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Fuzz tests for `fuzz_ra8_tls`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_tls = @import("fw_tls");
const fuzz_common = @import("fuzz_common.zig");

const err = fw_core.err;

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

var loop: LoopCtx = .{};
var initialized: bool = false;

// Note for W5C: `fw_tls.cfg.Transport.{send,recv}` still require C calling convention.
fn loopSend(_: ?*anyopaque, buf: ?[*]const u8, len: usize, out_sent: ?*usize) callconv(.c) err.Err {
    var written: usize = 0;
    while (written < len and loop.count < loop_cap) {
        loop.buf[loop.head] = buf.?[written];
        loop.head = @intCast((@as(usize, loop.head) + 1) % loop_cap);
        loop.count += 1;
        written += 1;
    }
    if (out_sent) |ptr| ptr.* = written;
    return err.ok;
}

fn loopRecv(_: ?*anyopaque, buf: ?[*]u8, len: usize, out_received: ?*usize) callconv(.c) err.Err {
    var produced: usize = 0;
    while (produced < len and loop.feed_pos < loop.feed_data.len) {
        buf.?[produced] = loop.feed_data[loop.feed_pos];
        loop.feed_pos += 1;
        produced += 1;
    }
    while (produced < len and loop.count > 0) {
        buf.?[produced] = loop.buf[loop.tail];
        loop.tail = @intCast((@as(usize, loop.tail) + 1) % loop_cap);
        loop.count -= 1;
        produced += 1;
    }
    if (out_received) |ptr| ptr.* = produced;
    return err.ok;
}

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > max_input) return;
    if (!initialized) {
        if (fw_tls.abi.fw_tls_global_init() != err.ok) return;
        initialized = true;
    }

    loop = .{ .feed_data = data };

    var cfg: fw_tls.cfg.Session = .{};
    cfg.transport.send = loopSend;
    cfg.transport.recv = loopRecv;
    cfg.transport.ctx = null;
    cfg.server_name = null;

    var session: ?*fw_tls.abi.Session = null;
    if (fw_tls.abi.fw_tls_session_open(&session, &cfg) != err.ok) return;
    _ = fw_tls.abi.fw_tls_handshake(session);

    var sent: usize = 0;
    _ = fw_tls.abi.fw_tls_send(session, data.ptr, data.len, &sent);

    var recv_buf: [recv_chunk]u8 = undefined;
    var received: usize = 0;
    _ = fw_tls.abi.fw_tls_recv(session, &recv_buf, recv_buf.len, &received);

    _ = fw_tls.abi.fw_tls_session_close(session);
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

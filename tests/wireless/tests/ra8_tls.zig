// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for the `fw_tls` Mbed TLS facade.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_tls = @import("fw_tls");
const fw_err = fw_core.err;

const count_unset: usize = 99;
const handle_below: usize = 0x100;
const loop_buf_capacity: usize = 256;

const LoopBio = struct {
    buf: [loop_buf_capacity]u8 = @splat(0),
    head: u16 = 0,
    tail: u16 = 0,
    count: u16 = 0,
};

var loop: LoopBio = .{};

fn errCode(val: anytype) fw_err.Err {
    return @intCast(val);
}

fn loopReset() void {
    loop = .{};
}

fn loopBioSend(
    ctx: ?*anyopaque,
    buf: ?[*]const u8,
    len: usize,
    out_sent: ?*usize,
) callconv(.c) fw_err.Err {
    _ = ctx;
    out_sent.?.* = 0;
    var written: usize = 0;
    while (written < len and loop.count < loop_buf_capacity) : (written += 1) {
        loop.buf[loop.head] = buf.?[written];
        loop.head = @intCast((@as(usize, loop.head) + 1) % loop_buf_capacity);
        loop.count += 1;
    }
    out_sent.?.* = written;
    return errCode(fw_err.ok);
}

fn loopBioRecv(
    ctx: ?*anyopaque,
    buf: ?[*]u8,
    len: usize,
    out_received: ?*usize,
) callconv(.c) fw_err.Err {
    _ = ctx;
    out_received.?.* = 0;
    var read: usize = 0;
    while (read < len and loop.count > 0) : (read += 1) {
        buf.?[read] = loop.buf[loop.tail];
        loop.tail = @intCast((@as(usize, loop.tail) + 1) % loop_buf_capacity);
        loop.count -= 1;
    }
    out_received.?.* = read;
    return errCode(fw_err.ok);
}

fn makeLoopbackCfg() fw_tls.cfg.Session {
    var cfg: fw_tls.cfg.Session = .{};
    cfg.transport.send = loopBioSend;
    cfg.transport.recv = loopBioRecv;
    cfg.transport.ctx = &loop;
    cfg.server_name = "test.local";
    return cfg;
}

test "global_deinit without init returns not_initialized" {
    try std.testing.expectEqual(errCode(fw_err.not_initialized), fw_tls.abi.fw_tls_global_deinit());
}

test "global_init refuses double-init" {
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_init());
    try std.testing.expectEqual(errCode(fw_err.exists), fw_tls.abi.fw_tls_global_init());
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_deinit());
}

test "session_open before global_init returns not_initialized" {
    var s: ?*fw_tls.abi.Session = null;
    const cfg = makeLoopbackCfg();
    try std.testing.expectEqual(errCode(fw_err.not_initialized), fw_tls.abi.fw_tls_session_open(&s, &cfg));
    try std.testing.expectEqual(@as(?*fw_tls.abi.Session, null), s);
}

test "session_open argument validation" {
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_init());

    var s: ?*fw_tls.abi.Session = @ptrFromInt(@alignOf(fw_tls.abi.Session));
    const cfg = makeLoopbackCfg();

    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_session_open(null, &cfg));

    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_session_open(&s, null));
    try std.testing.expectEqual(@as(?*fw_tls.abi.Session, null), s);

    var bad = makeLoopbackCfg();
    bad.transport.send = null;
    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_session_open(&s, &bad));
    try std.testing.expectEqual(@as(?*fw_tls.abi.Session, null), s);

    bad = makeLoopbackCfg();
    bad.transport.recv = null;
    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_session_open(&s, &bad));
    try std.testing.expectEqual(@as(?*fw_tls.abi.Session, null), s);

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_deinit());
}

test "session pool exhaustion returns no_mem" {
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_init());

    const cfg = makeLoopbackCfg();
    var sessions: [fw_tls.vocab.Limits.max_sessions]?*fw_tls.abi.Session = @splat(null);
    for (&sessions) |*slot| {
        try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_open(slot, &cfg));
        try std.testing.expect(slot.* != null);
    }

    var overflow: ?*fw_tls.abi.Session = null;
    try std.testing.expectEqual(errCode(fw_err.no_mem), fw_tls.abi.fw_tls_session_open(&overflow, &cfg));
    try std.testing.expectEqual(@as(?*fw_tls.abi.Session, null), overflow);

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_close(sessions[0]));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_open(&overflow, &cfg));
    try std.testing.expect(overflow != null);

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_close(overflow));
    for (sessions[1..]) |slot| {
        try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_close(slot));
    }

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_deinit());
}

test "session_close rejects bogus handles" {
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_init());

    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_session_close(null));

    var bogus_storage: [16]u8 align(@alignOf(fw_tls.abi.Session)) = @splat(0);
    const bogus: ?*fw_tls.abi.Session = @ptrCast(@alignCast(&bogus_storage));
    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_session_close(bogus));

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_deinit());
}

test "loopback handshake + send + recv round-trip" {
    loopReset();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_init());

    var s: ?*fw_tls.abi.Session = null;
    const cfg = makeLoopbackCfg();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_open(&s, &cfg));
    try std.testing.expect(s != null);

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_handshake(s));

    const payload = [2]u8{ 'h', 'i' };
    var sent: usize = 0;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_send(s, &payload, payload.len, &sent));
    try std.testing.expectEqual(payload.len, sent);

    var recv_buf: [8]u8 = @splat(0);
    var received: usize = 0;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_recv(s, &recv_buf, recv_buf.len, &received));
    try std.testing.expectEqual(payload.len, received);
    try std.testing.expectEqual(@as(u8, 'h'), recv_buf[0]);
    try std.testing.expectEqual(@as(u8, 'i'), recv_buf[1]);

    sent = count_unset;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_send(s, &payload, 0, &sent));
    try std.testing.expectEqual(@as(usize, 0), sent);

    received = count_unset;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_recv(s, &recv_buf, 0, &received));
    try std.testing.expectEqual(@as(usize, 0), received);

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_close(s));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_deinit());
}

test "send/recv argument validation" {
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_init());

    var s: ?*fw_tls.abi.Session = null;
    const cfg = makeLoopbackCfg();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_open(&s, &cfg));

    var buf: [4]u8 = @splat(0);
    var n: usize = 0;

    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_send(s, &buf, buf.len, null));
    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_recv(s, &buf, buf.len, null));

    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_send(null, &buf, buf.len, &n));
    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_recv(null, &buf, buf.len, &n));

    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_send(s, null, 4, &n));
    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_recv(s, null, 4, &n));

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_close(s));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_deinit());
}

// MC/DC: session_open BIO `(out_session == NULL || cfg == NULL || send == NULL || recv == NULL)`
// + `fw_tls_send` `(buf == NULL && len > 0)`.
test "tls MC/DC: session_open BIO + send NULL/len decisions" {
    loopReset();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_init());

    var s: ?*fw_tls.abi.Session = null;
    var v2 = makeLoopbackCfg();
    v2.transport.send = null;
    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_session_open(&s, &v2));

    s = null;
    var v3 = makeLoopbackCfg();
    v3.transport.recv = null;
    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_session_open(&s, &v3));

    const cfg_io = makeLoopbackCfg();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_open(&s, &cfg_io));
    const buf: [4]u8 = @splat(0);
    var sent: usize = 0;

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_send(s, null, 0, &sent));
    sent = 0;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_send(s, &buf, 0, &sent));
    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_send(s, null, 4, &sent));

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_close(s));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_deinit());
}

// MC/DC: `(buf == NULL) && (len > 0U)` in `fw_tls_recv`.
test "tls MC/DC: recv buf == NULL && len > 0" {
    loopReset();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_init());
    var s: ?*fw_tls.abi.Session = null;
    const cfg = makeLoopbackCfg();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_open(&s, &cfg));

    var buf: [4]u8 = @splat(0);
    var got: usize = 0;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_recv(s, null, 0, &got));
    got = 0;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_recv(s, &buf, 0, &got));
    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_recv(s, null, 4, &got));

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_close(s));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_deinit());
}

// MC/DC: `(session < base) || (session >= end)` in `internal_handle_valid`.
test "tls MC/DC: handle_valid (session<base || session>=end)" {
    loopReset();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_init());
    var s: ?*fw_tls.abi.Session = null;
    const cfg = makeLoopbackCfg();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_open(&s, &cfg));

    const below: ?*fw_tls.abi.Session = @ptrFromInt(handle_below);
    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_session_close(below));

    const above: ?*fw_tls.abi.Session = @ptrFromInt(std.math.maxInt(usize) & ~(@as(usize, @alignOf(fw_tls.abi.Session)) - 1));
    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_session_close(above));

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_close(s));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_deinit());
}

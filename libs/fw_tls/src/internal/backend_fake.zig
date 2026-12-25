//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The `RA8_OFF_TARGET` backend: no TLS at all, just enough to drive the
//! transport seam end to end. A handshake is one byte out and one byte back,
//! and payloads pass straight through, so the host suite exercises the BIO
//! contract with Mbed TLS unlinked.

const cfg = @import("cfg.zig");
const vocab = @import("vocab.zig");

const Err = vocab.Err;

/// The vocabulary this backend speaks, re-exported so a caller (and the host
/// suite) needs only this file.
const Session = cfg.Session;
const Status = vocab.Err;

/// TLS record content type: Handshake (22). The one byte the fake sends.
pub const content_handshake: u8 = 0x16;

/// Cipher-suite name this backend always reports.
pub const cipher_name = "off-target-loopback";

/// What a live session carries beyond its configuration.
pub const SlotState = extern struct {
    handshake_done: bool = false,
};

pub fn globalInit() u16 {
    return Err.ok;
}

pub fn sessionSetup(state: *SlotState, session: *const cfg.Session) u16 {
    _ = session;
    state.handshake_done = false;
    return Err.ok;
}

pub fn sessionFree(state: *SlotState) void {
    state.handshake_done = false;
}

/// Map a transport result onto what the handshake reports: a would-block
/// stays itself, every other failure is a comm error.
fn transportFault(status: u16) u16 {
    return if (status == Err.would_block) Err.would_block else Err.comm_error;
}

pub fn handshake(state: *SlotState, session: *const cfg.Session) u16 {
    const transport = session.transport;

    var out_byte: u8 = content_handshake;
    var sent: usize = 0;
    const send_fn = transport.send orelse return Err.comm_error;
    const send_rc = send_fn(transport.ctx, @ptrCast(&out_byte), 1, &sent);
    if (send_rc != Err.ok) return transportFault(send_rc);

    const recv_fn = transport.recv orelse return Err.comm_error;
    var in_byte: u8 = 0;
    var received: usize = 0;
    const recv_rc = recv_fn(transport.ctx, @ptrCast(&in_byte), 1, &received);
    if (recv_rc != Err.ok) return transportFault(recv_rc);

    state.handshake_done = true;
    return Err.ok;
}

pub fn send(state: *SlotState, session: *const cfg.Session, buf: []const u8, out_sent: *usize) u16 {
    _ = state;
    const transport = session.transport;
    const send_fn = transport.send orelse return Err.invalid_arg;
    return send_fn(transport.ctx, buf.ptr, buf.len, out_sent);
}

pub fn recv(state: *SlotState, session: *const cfg.Session, buf: []u8, out_received: *usize) u16 {
    _ = state;
    const transport = session.transport;
    const recv_fn = transport.recv orelse return Err.invalid_arg;
    return recv_fn(transport.ctx, buf.ptr, buf.len, out_received);
}

/// The fake has no negotiated suite, so the id stays zero and only the
/// deterministic name is reported.
pub fn cipherSuite(state: *const SlotState, out_id: *u16, out_name: *[]const u8) void {
    _ = state;
    out_id.* = 0;
    out_name.* = cipher_name;
}

pub fn verifyResult(state: *const SlotState) u32 {
    _ = state;
    return 0;
}

const std = @import("std");

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

/// A scripted transport: records what the backend handed it and replays the
/// status the case under test wants back.
const Wire = struct {
    var sent: [8]u8 = @splat(0);
    var sent_len: usize = 0;
    var send_status: u16 = Err.ok;
    var recv_status: u16 = Err.ok;
    var recv_byte: u8 = 0;
    var recv_calls: usize = 0;

    fn reset() void {
        sent_len = 0;
        send_status = Err.ok;
        recv_status = Err.ok;
        recv_byte = 0;
        recv_calls = 0;
    }

    fn sendCb(_: ?*anyopaque, buf: ?[*]const u8, len: usize, out_sent: ?*usize) callconv(.c) u16 {
        if (send_status != Err.ok) return send_status;
        @memcpy(sent[0..len], buf.?[0..len]);
        sent_len = len;
        out_sent.?.* = len;
        return Err.ok;
    }

    fn recvCb(_: ?*anyopaque, buf: ?[*]u8, len: usize, out_received: ?*usize) callconv(.c) u16 {
        recv_calls += 1;
        if (recv_status != Err.ok) return recv_status;
        buf.?[0] = recv_byte;
        out_received.?.* = @min(len, 1);
        return Err.ok;
    }

    fn session() cfg.Session {
        return .{ .transport = .{ .send = sendCb, .recv = recvCb, .ctx = null } };
    }
};

test "a handshake is one record byte out and one byte back" {
    Wire.reset();
    const config = Wire.session();
    var state: SlotState = .{};
    try std.testing.expectEqual(Err.ok, sessionSetup(&state, &config));

    try std.testing.expectEqual(Err.ok, handshake(&state, &config));
    try std.testing.expectEqual(@as(usize, 1), Wire.sent_len);
    try std.testing.expectEqual(content_handshake, Wire.sent[0]);
    try std.testing.expectEqual(@as(usize, 1), Wire.recv_calls);
    try std.testing.expect(state.handshake_done);
}

test "a blocked send stays would_block and never reaches the read half" {
    Wire.reset();
    Wire.send_status = Err.would_block;
    const config = Wire.session();
    var state: SlotState = .{};

    try std.testing.expectEqual(Err.would_block, handshake(&state, &config));
    try std.testing.expectEqual(@as(usize, 0), Wire.recv_calls);
    try std.testing.expect(!state.handshake_done);
}

test "any other send failure becomes a comm error" {
    Wire.reset();
    Wire.send_status = Err.hw_error;
    const config = Wire.session();
    var state: SlotState = .{};
    try std.testing.expectEqual(Err.comm_error, handshake(&state, &config));
}

test "a blocked read is would_block and a failed read is a comm error" {
    const config = Wire.session();
    var state: SlotState = .{};

    Wire.reset();
    Wire.recv_status = Err.would_block;
    try std.testing.expectEqual(Err.would_block, handshake(&state, &config));
    try std.testing.expect(!state.handshake_done);

    Wire.reset();
    Wire.recv_status = Err.comm_error;
    try std.testing.expectEqual(Err.comm_error, handshake(&state, &config));
}

test "payloads pass straight through to the transport" {
    Wire.reset();
    const config = Wire.session();
    var state: SlotState = .{};

    var moved: usize = 0;
    try std.testing.expectEqual(Err.ok, send(&state, &config, "hey", &moved));
    try std.testing.expectEqual(@as(usize, 3), moved);
    try std.testing.expectEqualStrings("hey", Wire.sent[0..3]);

    Wire.recv_byte = 'z';
    var inbox: [4]u8 = @splat(0);
    try std.testing.expectEqual(Err.ok, recv(&state, &config, &inbox, &moved));
    try std.testing.expectEqual(@as(usize, 1), moved);
    try std.testing.expectEqual(@as(u8, 'z'), inbox[0]);
}

test "the reported suite is the deterministic loopback name with a zero id" {
    var state: SlotState = .{};
    var id: u16 = 0xFFFF;
    var name: []const u8 = &.{};
    cipherSuite(&state, &id, &name);
    try std.testing.expectEqual(@as(u16, 0), id);
    try std.testing.expectEqualStrings("off-target-loopback", name);
    try std.testing.expectEqual(@as(u32, 0), verifyResult(&state));
}

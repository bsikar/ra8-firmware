//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The facade proper: module state, the order the checks run in, and the
//! hand-off to whichever backend the build selected. Everything here works
//! in slices; `tls_api.zig` above converts the caller's raw pointers,
//! and the backend below owns the protocol.

const build_config = @import("build_config");
const cfg = @import("cfg.zig");
const cstr = @import("cstr.zig");
const pool = @import("pool.zig");
const vocab = @import("vocab.zig");

const Err = vocab.Err;
const Limits = vocab.Limits;

/// The C chose its stack with `#ifdef RA8_OFF_TARGET`; this is the same
/// switch. Only the taken arm is analysed, so a host build never reaches the
/// pure-Zig TLS 1.3 stack.
const backend = if (build_config.off_target)
    @import("backend_fake.zig")
else
    @import("backend_tls13.zig");

/// The caller-facing records and status codes, re-exported so the membrane
/// above and the host suite need only this file.
const Session = cfg.Session;
const Status = vocab.Err;

/// One pool slot, backing exactly one `fw_tls_session_t`.
pub const Slot = struct {
    cfg: cfg.Session = .{},
    state: backend.SlotState = .{},

    pub fn initBlank() Slot {
        return .{};
    }

    pub fn resetInPlace(self: *Slot) void {
        self.cfg = .{};
        if (@hasDecl(backend.SlotState, "resetInPlace")) {
            self.state.resetInPlace();
        } else {
            self.state = .{};
        }
    }
};

const Sessions = pool.Pool(Slot, Limits.max_sessions);

var sessions: Sessions = .{};
var initialized: bool = false;

fn releaseOne(_: void, slot: *Slot) void {
    backend.sessionFree(&slot.state);
}

fn live(handle: ?*Slot) ?*Slot {
    if (!sessions.owns(handle)) return null;
    return handle;
}

pub fn globalInit() u16 {
    if (initialized) return Err.exists;
    sessions.reset({}, releaseOne);
    const status = backend.globalInit();
    if (status != Err.ok) return status;
    initialized = true;
    return Err.ok;
}

pub fn globalDeinit() u16 {
    if (!initialized) return Err.not_initialized;
    sessions.reset({}, releaseOne);
    initialized = false;
    return Err.ok;
}

pub fn sessionOpen(config: ?*const cfg.Session, out: *?*Slot) u16 {
    out.* = null;
    if (!initialized) return Err.not_initialized;
    const want = config orelse return Err.invalid_arg;
    if (want.transport.send == null or want.transport.recv == null) return Err.invalid_arg;

    const slot = sessions.acquire() orelse return Err.no_mem;
    slot.cfg = want.*;
    const status = backend.sessionSetup(&slot.state, &slot.cfg);
    if (status != Err.ok) {
        sessions.release(slot);
        return status;
    }
    out.* = slot;
    return Err.ok;
}

pub fn sessionClose(handle: ?*Slot) u16 {
    if (!initialized) return Err.not_initialized;
    const slot = live(handle) orelse return Err.invalid_arg;
    backend.sessionFree(&slot.state);
    sessions.release(slot);
    return Err.ok;
}

pub fn handshake(handle: ?*Slot) u16 {
    if (!initialized) return Err.not_initialized;
    const slot = live(handle) orelse return Err.invalid_arg;
    return backend.handshake(&slot.state, &slot.cfg);
}

/// `buf` is null when the caller passed a null pointer with a non-zero
/// length, which is the one shape the C rejects outright.
pub fn send(handle: ?*Slot, buf: ?[]const u8, out_sent: *usize) u16 {
    out_sent.* = 0;
    if (!initialized) return Err.not_initialized;
    const slot = live(handle) orelse return Err.invalid_arg;
    const bytes = buf orelse return Err.invalid_arg;
    if (bytes.len == 0) return Err.ok;
    return backend.send(&slot.state, &slot.cfg, bytes, out_sent);
}

pub fn recv(handle: ?*Slot, buf: ?[]u8, out_received: *usize) u16 {
    out_received.* = 0;
    if (!initialized) return Err.not_initialized;
    const slot = live(handle) orelse return Err.invalid_arg;
    const bytes = buf orelse return Err.invalid_arg;
    if (bytes.len == 0) return Err.ok;
    return backend.recv(&slot.state, &slot.cfg, bytes, out_received);
}

pub fn cipherSuite(handle: ?*Slot, out_id: *u16, out_name: []u8) u16 {
    if (!initialized) return Err.not_initialized;
    const slot = live(handle) orelse return Err.invalid_arg;
    var name: []const u8 = &.{};
    backend.cipherSuite(&slot.state, out_id, &name);
    if (name.len != 0) cstr.write(out_name, name);
    return Err.ok;
}

pub fn verifyResult(handle: ?*Slot, out_flags: *u32) u16 {
    if (!initialized) return Err.not_initialized;
    const slot = live(handle) orelse return Err.invalid_arg;
    out_flags.* = backend.verifyResult(&slot.state);
    return Err.ok;
}

/// Test-only: drop all state so each host case starts from a cold module.
fn resetForTest() void {
    sessions = .{};
    initialized = false;
}

const std = @import("std");

test {
    _ = @import("mss.zig");
    _ = @import("cstr.zig");
    _ = @import("pool.zig");
    _ = @import("backend_fake.zig");
    _ = @import("backend_tls13.zig");
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

fn okSend(_: ?*anyopaque, _: ?[*]const u8, len: usize, out_sent: ?*usize) u16 {
    out_sent.?.* = len;
    return Status.ok;
}

fn okRecv(_: ?*anyopaque, buf: ?[*]u8, len: usize, out_received: ?*usize) u16 {
    if (len > 0) buf.?[0] = 0x16;
    out_received.?.* = @min(len, 1);
    return Status.ok;
}

fn testConfig() cfg.Session {
    return .{ .transport = .{ .send = okSend, .recv = okRecv, .ctx = null } };
}

fn cold() void {
    resetForTest();
}

fn opened(want: *const cfg.Session) *Slot {
    var handle: ?*Slot = null;
    std.debug.assert(sessionOpen(want, &handle) == Status.ok);
    return handle.?;
}

test "init is one-shot and deinit is its mirror" {
    cold();
    try std.testing.expectEqual(Status.not_initialized, globalDeinit());
    try std.testing.expectEqual(Status.ok, globalInit());
    try std.testing.expectEqual(Status.exists, globalInit());
    try std.testing.expectEqual(Status.ok, globalDeinit());
    try std.testing.expectEqual(Status.not_initialized, globalDeinit());
}

test "every entry point refuses to run before init" {
    cold();
    var handle: ?*Slot = null;
    var moved: usize = 0;
    var id: u16 = 0;
    var flags: u32 = 0;
    var name: [8]u8 = @splat(0);

    const want = testConfig();
    try std.testing.expectEqual(Status.not_initialized, sessionOpen(&want, &handle));
    try std.testing.expectEqual(Status.not_initialized, sessionClose(null));
    try std.testing.expectEqual(Status.not_initialized, handshake(null));
    try std.testing.expectEqual(Status.not_initialized, send(null, "x", &moved));
    try std.testing.expectEqual(Status.not_initialized, recv(null, &name, &moved));
    try std.testing.expectEqual(Status.not_initialized, cipherSuite(null, &id, &name));
    try std.testing.expectEqual(Status.not_initialized, verifyResult(null, &flags));
}

test "open rejects a missing config and a half-wired transport" {
    cold();
    _ = globalInit();
    var handle: ?*Slot = null;

    try std.testing.expectEqual(Status.invalid_arg, sessionOpen(null, &handle));

    var half = testConfig();
    half.transport.recv = null;
    try std.testing.expectEqual(Status.invalid_arg, sessionOpen(&half, &handle));

    half = testConfig();
    half.transport.send = null;
    try std.testing.expectEqual(Status.invalid_arg, sessionOpen(&half, &handle));
}

test "the pool runs out after four sessions and recovers on close" {
    cold();
    _ = globalInit();
    const want = testConfig();

    var held: [4]*Slot = undefined;
    for (&held) |*slot| slot.* = opened(&want);

    var overflow: ?*Slot = null;
    try std.testing.expectEqual(Status.no_mem, sessionOpen(&want, &overflow));
    try std.testing.expect(overflow == null);

    try std.testing.expectEqual(Status.ok, sessionClose(held[1]));
    try std.testing.expectEqual(Status.ok, sessionOpen(&want, &overflow));
}

test "a closed handle stops being valid" {
    cold();
    _ = globalInit();
    const want = testConfig();
    const slot = opened(&want);

    try std.testing.expectEqual(Status.ok, sessionClose(slot));
    try std.testing.expectEqual(Status.invalid_arg, sessionClose(slot));
    try std.testing.expectEqual(Status.invalid_arg, handshake(slot));
}

test "deinit drops every live session" {
    cold();
    _ = globalInit();
    const want = testConfig();
    const slot = opened(&want);

    try std.testing.expectEqual(Status.ok, globalDeinit());
    try std.testing.expectEqual(Status.ok, globalInit());
    try std.testing.expectEqual(Status.invalid_arg, handshake(slot));
}

test "a null buffer with a length is rejected, and a zero length is a no-op" {
    cold();
    _ = globalInit();
    const want = testConfig();
    const slot = opened(&want);
    var moved: usize = 77;

    try std.testing.expectEqual(Status.invalid_arg, send(slot, null, &moved));
    try std.testing.expectEqual(@as(usize, 0), moved);
    moved = 88;
    try std.testing.expectEqual(Status.invalid_arg, recv(slot, null, &moved));
    try std.testing.expectEqual(@as(usize, 0), moved);

    const empty_in: []const u8 = &.{};
    var empty_out: [0]u8 = undefined;
    moved = 99;
    try std.testing.expectEqual(Status.ok, send(slot, empty_in, &moved));
    try std.testing.expectEqual(@as(usize, 0), moved);
    moved = 99;
    try std.testing.expectEqual(Status.ok, recv(slot, &empty_out, &moved));
    try std.testing.expectEqual(@as(usize, 0), moved);
}

test "a handshake drives the transport and traffic flows after it" {
    cold();
    _ = globalInit();
    const want = testConfig();
    const slot = opened(&want);

    try std.testing.expectEqual(Status.ok, handshake(slot));

    var moved: usize = 0;
    try std.testing.expectEqual(Status.ok, send(slot, "hello", &moved));
    try std.testing.expectEqual(@as(usize, 5), moved);

    var inbox: [4]u8 = @splat(0);
    try std.testing.expectEqual(Status.ok, recv(slot, &inbox, &moved));
    try std.testing.expectEqual(@as(usize, 1), moved);
}

test "the cipher suite lands in the caller's buffer and truncates to fit" {
    cold();
    _ = globalInit();
    const want = testConfig();
    const slot = opened(&want);

    var id: u16 = 0xFFFF;
    var roomy: [32]u8 = @splat(0xAA);
    try std.testing.expectEqual(Status.ok, cipherSuite(slot, &id, &roomy));
    try std.testing.expectEqual(@as(u16, 0), id);
    try std.testing.expectEqualStrings("off-target-loopback", roomy[0..19]);
    try std.testing.expectEqual(@as(u8, 0), roomy[19]);

    var tight: [4]u8 = @splat(0xAA);
    try std.testing.expectEqual(Status.ok, cipherSuite(slot, &id, &tight));
    try std.testing.expectEqualStrings("off", tight[0..3]);
    try std.testing.expectEqual(@as(u8, 0), tight[3]);
}

test "the verify result is clean on the loopback path" {
    cold();
    _ = globalInit();
    const want = testConfig();
    const slot = opened(&want);

    var flags: u32 = 0xDEAD;
    try std.testing.expectEqual(Status.ok, verifyResult(slot, &flags));
    try std.testing.expectEqual(@as(u32, 0), flags);
}

test "a stack pointer is never mistaken for a session" {
    cold();
    _ = globalInit();
    var forged: Slot = @as(Slot, .{});
    try std.testing.expectEqual(Status.invalid_arg, handshake(&forged));
    try std.testing.expectEqual(Status.invalid_arg, sessionClose(&forged));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const backend = @import("backend_tls13");

fn noopSend(_: ?*anyopaque, _: ?[*]const u8, _: usize, _: ?*usize) callconv(.c) u16 {
    return backend.Err.ok;
}

fn noopRecv(_: ?*anyopaque, _: ?[*]u8, _: usize, _: ?*usize) callconv(.c) u16 {
    return backend.Err.ok;
}

test "globalInit succeeds and inactive slot rejects handshake/send/recv cleanly" {
    try std.testing.expectEqual(backend.Err.ok, backend.globalInit());
    var slot: backend.SlotState = .{};
    const sess = backend.Session{
        .transport = .{ .send = noopSend, .recv = noopRecv, .ctx = null },
    };
    try std.testing.expectEqual(@as(u32, 1), backend.verifyResult(&slot));
    try std.testing.expectEqual(backend.Err.invalid_arg, backend.handshake(&slot, &sess));
    var moved: usize = 0;
    try std.testing.expectEqual(backend.Err.invalid_arg, backend.send(&slot, &sess, "abc", &moved));
    var rx: [8]u8 = undefined;
    try std.testing.expectEqual(backend.Err.invalid_arg, backend.recv(&slot, &sess, &rx, &moved));

    var cs_id: u16 = 99;
    var cs_name: []const u8 = "unchanged";
    backend.cipherSuite(&slot, &cs_id, &cs_name);
    try std.testing.expectEqual(@as(u16, 99), cs_id);
    try std.testing.expectEqualStrings("unchanged", cs_name);
}

test "sessionSetup handles invalid CA PEM fail-closed and sessionFree resets state" {
    var slot: backend.SlotState = .{};
    const bad_pem = "not-a-valid-pem";
    const sess = backend.Session{
        .transport = .{ .send = noopSend, .recv = noopRecv, .ctx = null },
        .server_name = "example.com",
        .verify_mode = .required,
        .ca_pem = bad_pem.ptr,
        .ca_pem_len = bad_pem.len,
    };
    try std.testing.expectEqual(backend.Err.ok, backend.sessionSetup(&slot, &sess));
    try std.testing.expect(slot.active);
    try std.testing.expect(!slot.has_trust_store);
    try std.testing.expectEqual(backend.Err.comm_error, backend.handshake(&slot, &sess));
    backend.sessionFree(&slot);
    try std.testing.expect(!slot.active);
}

test "sessionSetup accepts verify_mode .none and reports verified flags as 0" {
    var slot: backend.SlotState = .{};
    const sess = backend.Session{
        .transport = .{ .send = noopSend, .recv = noopRecv, .ctx = null },
        .verify_mode = .none,
    };
    try std.testing.expectEqual(backend.Err.ok, backend.sessionSetup(&slot, &sess));
    defer backend.sessionFree(&slot);
    try std.testing.expectEqual(@as(u32, 0), backend.verifyResult(&slot));
}

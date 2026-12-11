//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for the RA8 RSIP TRNG adapter covering both the shipped
//! fail-closed backend and an active hardware TRNG backend.

const std = @import("std");
const Err = @import("err").Err;
const rng = @import("rng_adapter");

const FakeHal = struct {
    backend: u8 = rng.rsip_backend_unsupported,
    trng_rc: u16 = Err.ok,
    calls: u32 = 0,
    last_op: u8 = 0xFF,
    last_len: u32 = 0,
    next_byte: u8 = 0x10,

    pub fn getBackend(self: *FakeHal, op: u8) u8 {
        self.last_op = op;
        return self.backend;
    }

    pub fn trngRead(self: *FakeHal, buf: [*]u8, len: u32) u16 {
        self.calls += 1;
        self.last_len = len;
        if (len == 0 or (len % rng.trng_word_bytes) != 0) return Err.invalid_arg;
        if (self.trng_rc != Err.ok) return self.trng_rc;
        for (0..len) |i| {
            buf[i] = self.next_byte;
            self.next_byte +%= 1;
        }
        return Err.ok;
    }
};

test "ready reports false when RSIP TRNG backend is unsupported or software" {
    var hal: FakeHal = .{ .backend = rng.rsip_backend_unsupported };
    var is_ready = true;

    try std.testing.expectEqual(Err.ok, rng.ready(&hal, &is_ready));
    try std.testing.expectEqual(rng.rsip_op_trng, hal.last_op);
    try std.testing.expect(!is_ready);

    hal.backend = rng.rsip_backend_software;
    is_ready = true;
    try std.testing.expectEqual(Err.ok, rng.ready(&hal, &is_ready));
    try std.testing.expect(!is_ready);
}

test "ready reports true when RSIP TRNG hardware backend is active" {
    var hal: FakeHal = .{ .backend = rng.rsip_backend_hardware };
    var is_ready = false;

    try std.testing.expectEqual(Err.ok, rng.ready(&hal, &is_ready));
    try std.testing.expect(is_ready);
}

test "ready rejects null output pointer" {
    var hal: FakeHal = .{};
    try std.testing.expectEqual(Err.invalid_arg, rng.ready(&hal, null));
}

test "fill fails closed with not_supported and leaves buffer untouched when backend is absent" {
    var hal: FakeHal = .{ .backend = rng.rsip_backend_unsupported };
    var buf = [_]u8{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE };

    try std.testing.expectEqual(Err.not_supported, rng.fill(&hal, &buf, buf.len));
    try std.testing.expectEqual(@as(u32, 0), hal.calls);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE }, &buf);
}

test "fill handles zero length and rejects null buffer with nonzero length" {
    var hal: FakeHal = .{ .backend = rng.rsip_backend_unsupported };

    try std.testing.expectEqual(Err.ok, rng.fill(&hal, null, 0));
    try std.testing.expectEqual(@as(u32, 0), hal.calls);
    try std.testing.expectEqual(Err.invalid_arg, rng.fill(&hal, null, 4));
}

test "fill drains exact word-aligned lengths from hardware TRNG" {
    var hal: FakeHal = .{ .backend = rng.rsip_backend_hardware };
    var buf: [8]u8 = @splat(0);

    try std.testing.expectEqual(Err.ok, rng.fill(&hal, &buf, buf.len));
    try std.testing.expectEqual(@as(u32, 1), hal.calls);
    try std.testing.expectEqual(@as(u32, 8), hal.last_len);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17 }, &buf);
}

test "fill supports non-word-aligned lengths via staged 4-byte draw" {
    var hal: FakeHal = .{ .backend = rng.rsip_backend_hardware };
    var small: [3]u8 = @splat(0);

    try std.testing.expectEqual(Err.ok, rng.fill(&hal, &small, small.len));
    try std.testing.expectEqual(@as(u32, 1), hal.calls);
    try std.testing.expectEqual(@as(u32, 4), hal.last_len);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x10, 0x11, 0x12 }, &small);

    var mixed: [6]u8 = @splat(0);
    try std.testing.expectEqual(Err.ok, rng.fill(&hal, &mixed, mixed.len));
    // One 4-byte tail draw + one 4-byte aligned draw.
    try std.testing.expectEqual(@as(u32, 3), hal.calls);
    try std.testing.expectEqual(@as(u32, 4), hal.last_len);
    // Tail bytes drawn first (0x14, 0x15), then aligned prefix (0x18..0x1B).
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x18, 0x19, 0x1A, 0x1B, 0x14, 0x15 }, &mixed);
}

test "fill leaves buffer untouched when hardware TRNG read fails" {
    var hal: FakeHal = .{
        .backend = rng.rsip_backend_hardware,
        .trng_rc = 0x203, // k_ra8_err_hw_timeout
    };
    var buf = [_]u8{ 0x55, 0x66, 0x77, 0x88, 0x99 };

    try std.testing.expectEqual(@as(u16, 0x203), rng.fill(&hal, &buf, buf.len));
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x55, 0x66, 0x77, 0x88, 0x99 }, &buf);
}

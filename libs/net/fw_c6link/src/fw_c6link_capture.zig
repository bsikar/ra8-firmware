//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for `fw_c6link_capture_bind`: a transport whose rows forward to an
//! inner transport and report each transaction and HANDSHAKE edge through
//! `internal/capture_line.zig`.

const std = @import("std");
const line = @import("internal/capture_line.zig");
const Err = @import("abi_err.zig");

/// The public `fw_c6link` type module (`c6link_h`).
pub const c = @import("c6link_h");

pub const CaptureSink = ?*const fn (ctx: ?*anyopaque, text: ?[*]const u8, len: u16) void;

pub const Capture = extern struct {
    inner: c.Transport = .{},
    sink: CaptureSink = null,
    sink_ctx: ?*anyopaque = null,
    seq: u32 = 0,
    handshake: u8 = 0,
};

/// No level reported yet.
const unknown: u8 = 0xFF;

/// A capture's sink as a `put` writer.
const Sink = struct {
    cap: *Capture,

    pub fn put(self: Sink, text: []const u8) void {
        const sink = self.cap.sink orelse return;
        const clamped: u16 = @intCast(@min(text.len, @as(usize, std.math.maxInt(u16))));
        sink(self.cap.sink_ctx, text.ptr, clamped);
    }
};

fn capture(ctx: ?*anyopaque) ?*Capture {
    const raw = ctx orelse return null;
    return @ptrCast(@alignCast(raw));
}

fn transfer(ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u16) c.Ra8Err {
    const cap = capture(ctx) orelse return Err.null_ptr;
    const clock = cap.inner.transfer orelse return Err.invalid_arg;
    const err = clock(cap.inner.ctx, tx, rx, len);
    const sink: Sink = .{ .cap = cap };
    if (tx) |t| line.frame(sink, cap.seq, "tx", t[0..len]);
    if (err == Err.ok) if (rx) |r| line.frame(sink, cap.seq, "rx", r[0..len]);
    cap.seq +%= 1;
    return err;
}

fn handshakeActive(ctx: ?*anyopaque) bool {
    const cap = capture(ctx) orelse return false;
    const sample = cap.inner.handshake_active orelse return false;
    const level = sample(cap.inner.ctx);
    const bit: u8 = @intFromBool(level);
    if (cap.handshake != bit) {
        line.edge(Sink{ .cap = cap }, cap.seq, level);
        cap.handshake = bit;
    }
    return level;
}

fn delayMs(ctx: ?*anyopaque, ms: u16) void {
    const cap = capture(ctx) orelse return;
    const delay = cap.inner.delay_ms orelse return;
    delay(cap.inner.ctx, ms);
}

/// `fw_c6link_capture_bind`: wrap `inner` and fill `out` with the capture rows.
pub fn fw_c6link_capture_bind(
    cap: ?*Capture,
    inner: ?*const c.Transport,
    sink: CaptureSink,
    sink_ctx: ?*anyopaque,
    out: ?*c.Transport,
) c.Ra8Err {
    const state = cap orelse return Err.null_ptr;
    const wrapped = inner orelse return Err.null_ptr;
    const bound = out orelse return Err.null_ptr;
    if (wrapped.transfer == null or wrapped.handshake_active == null or wrapped.delay_ms == null) return Err.invalid_arg;
    if (sink == null) return Err.invalid_arg;
    state.* = .{ .inner = wrapped.*, .sink = sink, .sink_ctx = sink_ctx, .seq = 0, .handshake = unknown };
    bound.* = .{ .transfer = transfer, .handshake_active = handshakeActive, .delay_ms = delayMs, .ctx = state };
    return Err.ok;
}

test {
    std.testing.refAllDecls(abi_tests);
}

const abi_self = @This();

const abi_tests = struct {
    const t_capture = abi_self;

    const frame_bytes: u16 = 1600;

    const Inner = struct {
        levels: [3]bool = .{ false, true, true },
        sampled: usize = 0,
        verdict: c.Ra8Err = 0,
        delayed: u32 = 0,
        reply: [4]u8 = .{ 0xDE, 0xAD, 0x00, 0x01 },
    };

    fn innerTransfer(ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u16) c.Ra8Err {
        const inner: *Inner = @ptrCast(@alignCast(ctx.?));
        _ = tx;
        @memset(rx.?[0..len], 0);
        @memcpy(rx.?[0..inner.reply.len], &inner.reply);
        return inner.verdict;
    }

    fn innerHandshake(ctx: ?*anyopaque) bool {
        const inner: *Inner = @ptrCast(@alignCast(ctx.?));
        const level = inner.levels[@min(inner.sampled, inner.levels.len - 1)];
        inner.sampled += 1;
        return level;
    }

    fn innerDelay(ctx: ?*anyopaque, ms: u16) void {
        const inner: *Inner = @ptrCast(@alignCast(ctx.?));
        inner.delayed += ms;
    }

    const Text = struct {
        buf: [8192]u8 = undefined,
        len: usize = 0,
        pieces: usize = 0,

        fn slice(self: *const Text) []const u8 {
            return self.buf[0..self.len];
        }
    };

    fn sink(ctx: ?*anyopaque, text: ?[*]const u8, len: u16) void {
        const out: *Text = @ptrCast(@alignCast(ctx.?));
        @memcpy(out.buf[out.len..][0..len], text.?[0..len]);
        out.len += len;
        out.pieces += 1;
    }

    fn innerRows(inner: *Inner) c.Transport {
        return .{ .transfer = innerTransfer, .handshake_active = innerHandshake, .delay_ms = innerDelay, .ctx = inner };
    }

    test "bound rows forward and report edges, tx and rx with trailing zeros dropped" {
        var inner: Inner = .{};
        var text: Text = .{};
        var cap: t_capture.Capture = undefined;
        var bound: c.Transport = undefined;
        const rows = innerRows(&inner);
        try std.testing.expectEqual(@as(c.Ra8Err, 0), t_capture.fw_c6link_capture_bind(&cap, &rows, sink, &text, &bound));

        var tx: [frame_bytes]u8 = @splat(0);
        tx[0] = 0x02;
        tx[1] = 0x00;
        tx[2] = 0x10;
        var rx: [frame_bytes]u8 = undefined;
        try std.testing.expect(!bound.handshake_active.?(bound.ctx));
        try std.testing.expect(bound.handshake_active.?(bound.ctx));
        try std.testing.expect(bound.handshake_active.?(bound.ctx));
        try std.testing.expectEqual(@as(c.Ra8Err, 0), bound.transfer.?(bound.ctx, &tx, &rx, frame_bytes));
        bound.delay_ms.?(bound.ctx, 7);

        try std.testing.expectEqualStrings(
            "c6cap 0 hs 0\nc6cap 0 hs 1\nc6cap 0 tx 020010\nc6cap 0 rx dead0001\n",
            text.slice(),
        );
        try std.testing.expectEqual(@as(u8, 0xDE), rx[0]);
        try std.testing.expectEqual(@as(u32, 1), cap.seq);
        try std.testing.expectEqual(@as(u32, 7), inner.delayed);
    }

    test "an all-zero frame has no hex, a failed transfer logs tx only, and long frames are chunked" {
        var inner: Inner = .{ .verdict = 0x402 };
        var text: Text = .{};
        var cap: t_capture.Capture = undefined;
        var bound: c.Transport = undefined;
        const rows = innerRows(&inner);
        try std.testing.expectEqual(@as(c.Ra8Err, 0), t_capture.fw_c6link_capture_bind(&cap, &rows, sink, &text, &bound));

        var tx: [frame_bytes]u8 = @splat(0);
        var rx: [frame_bytes]u8 = undefined;
        try std.testing.expectEqual(@as(c.Ra8Err, 0x402), bound.transfer.?(bound.ctx, &tx, &rx, frame_bytes));
        try std.testing.expectEqualStrings("c6cap 0 tx\n", text.slice());

        text = .{};
        @memset(tx[0..130], 0xAB);
        _ = bound.transfer.?(bound.ctx, &tx, &rx, frame_bytes);
        const got_line = text.slice();
        try std.testing.expect(std.mem.startsWith(u8, got_line, "c6cap 1 tx abab"));
        try std.testing.expectEqual(@as(usize, "c6cap 1 tx ".len + 260 + 1), got_line.len);
        // head, space, three hex chunks (64 + 64 + 2 bytes), newline
        try std.testing.expectEqual(@as(usize, 6), text.pieces);
    }

    test "bind refuses null pointers, a missing row and a missing sink" {
        var inner: Inner = .{};
        var text: Text = .{};
        var cap: t_capture.Capture = undefined;
        var bound: c.Transport = undefined;
        var rows = innerRows(&inner);
        try std.testing.expectEqual(@as(c.Ra8Err, 0x504), t_capture.fw_c6link_capture_bind(null, &rows, sink, &text, &bound));
        try std.testing.expectEqual(@as(c.Ra8Err, 0x504), t_capture.fw_c6link_capture_bind(&cap, null, sink, &text, &bound));
        try std.testing.expectEqual(@as(c.Ra8Err, 0x504), t_capture.fw_c6link_capture_bind(&cap, &rows, sink, &text, null));
        try std.testing.expectEqual(@as(c.Ra8Err, 0x103), t_capture.fw_c6link_capture_bind(&cap, &rows, null, &text, &bound));
        rows.delay_ms = null;
        try std.testing.expectEqual(@as(c.Ra8Err, 0x103), t_capture.fw_c6link_capture_bind(&cap, &rows, sink, &text, &bound));
    }

    test "t_capture transport wrappers handle null ctx safely without trapping" {
        var inner: Inner = .{};
        var text: Text = .{};
        var cap: t_capture.Capture = undefined;
        var bound: c.Transport = undefined;
        const rows = innerRows(&inner);
        try std.testing.expectEqual(@as(c.Ra8Err, 0), t_capture.fw_c6link_capture_bind(&cap, &rows, sink, &text, &bound));

        var tx: [4]u8 = @splat(0);
        var rx: [4]u8 = @splat(0);
        try std.testing.expectEqual(@as(c.Ra8Err, 0x504), bound.transfer.?(null, &tx, &rx, 4));
        try std.testing.expect(!bound.handshake_active.?(null));
        bound.delay_ms.?(null, 10);
        try std.testing.expectEqual(@as(usize, 0), text.pieces);
    }
};

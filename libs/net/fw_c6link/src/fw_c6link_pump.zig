//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for the poll pump: `pumpAbi`, which
//! `fw_c6link` uses internally for SPI pumping.
//!
//! `Link` comes from the pure-Zig `c6link_h` ABI module, so the
//! transport, the two frame buffers and the staged-payload fields are read at
//! the offsets the C compiler gives them. Data frames go to the dispatcher in
//! `fw_c6link_dispatch.zig`.

const builtin = @import("builtin");
const pump = @import("internal/pump.zig");
const frame = @import("internal/frame.zig");
const Err = @import("abi_err.zig");
const header = @import("c6link_c.zig");
const dispatcher = @import("fw_c6link_dispatch.zig");

/// The public `fw_c6link` type view of the handle and its counters.
const c = header.c;

comptime {
    if (@sizeOf(pump.Stats) != @sizeOf(c.Stats)) @compileError("Stats size drifted");
    for (@typeInfo(pump.Stats).@"struct".field_names) |name| {
        if (@offsetOf(pump.Stats, name) != @offsetOf(c.Stats, name)) {
            @compileError("Stats." ++ name ++ " offset drifted");
        }
    }
    if (frame.Frame.bytes != c.ra8_c6link_frame_bytes) @compileError("frame size drifted");
    if (pump.Timing.hs_wait_ms != c.ra8_c6link_hs_wait_ms) @compileError("hs_wait_ms drifted");
    if (pump.Timing.hs_poll_ms != c.ra8_c6link_hs_poll_ms) @compileError("hs_poll_ms drifted");
    if (pump.Timing.hs_giveup != c.ra8_c6link_hs_giveup) @compileError("hs_giveup drifted");
    if (pump.Timing.gap_ms != c.ra8_c6link_gap_ms) @compileError("gap_ms drifted");
    if (Err.spi_error != c.spi_error) @compileError("k_ra8_err_spi_error drifted");
    if (Err.hw_timeout != c.hw_timeout) @compileError("k_ra8_err_hw_timeout drifted");
}

/// The open handle seen as a pump port.
const LinkPort = struct {
    link: *c.Link,

    pub fn handshakeActive(self: LinkPort) bool {
        const sample = self.link.transport.handshake_active orelse return false;
        return sample(self.link.transport.ctx);
    }

    pub fn delayMs(self: LinkPort, ms: u16) void {
        const delay = self.link.transport.delay_ms orelse return;
        delay(self.link.transport.ctx, ms);
    }

    pub fn tx(self: LinkPort) []u8 {
        return &self.link.tx;
    }

    pub fn rx(self: LinkPort) []const u8 {
        return &self.link.rx;
    }

    pub fn takeStaged(self: LinkPort) ?pump.Staged {
        if (self.link.tx_len == 0) return null;
        const staged: pump.Staged = .{
            .if_type = self.link.tx_if,
            .len = self.link.tx_len,
            .pkt_type = self.link.tx_pkt_type,
        };
        self.link.tx_len = 0;
        self.link.tx_pkt_type = 0;
        return staged;
    }

    pub fn transfer(self: LinkPort) bool {
        const clock = self.link.transport.transfer orelse return false;
        return clock(self.link.transport.ctx, &self.link.tx, &self.link.rx, frame.Frame.bytes) == c.ok;
    }

    pub fn dispatch(self: LinkPort, view: frame.View) bool {
        return dispatcher.dispatch(self.link, .{ .offset = view.offset, .len = view.len, .if_type = view.if_type, .if_num = view.if_num });
    }
};

/// `pumpAbi`: clock up to `max_transactions` transactions.
///
/// Publishes `stats` on the handle for the dispatcher while the run lasts and
/// clears it after. Returns `k_ra8_err_spi_error` when the transport faults and
/// `k_ra8_err_hw_timeout` when nothing was clocked at all.
pub const TestHook = *const fn (link: *c.Link, max_transactions: u16, stats: *c.Stats) u16;
pub var test_hook: ?TestHook = null;

/// Direct Zig entry point: clock up to `max_transactions` SPI transactions.
pub fn runPump(link: *c.Link, max_transactions: u16, stats: *c.Stats) u16 {
    if (comptime builtin.is_test) {
        if (test_hook) |hook| return hook(link, max_transactions, stats);
    }
    link.stats = stats;
    defer link.stats = null;

    return switch (pump.run(LinkPort{ .link = link }, max_transactions, @ptrCast(stats))) {
        .ok => Err.ok,
        .bus_fault => Err.spi_error,
        .timeout => Err.hw_timeout,
    };
}

pub fn pumpAbi(
    link: ?*c.Link,
    max_transactions: u16,
    stats: ?*c.Stats,
) u16 {
    const handle = link orelse return Err.null_ptr;
    const counters = stats orelse return Err.null_ptr;
    return runPump(handle, max_transactions, counters);
}

test {
    @import("std").testing.refAllDecls(abi_tests);
}

const abi_self = @This();

const abi_tests = struct {
    const std = @import("std");
    const pump_abi = abi_self;
    const test_consume_mod = @import("fw_c6link_consume.zig");

    const frame_bytes: u16 = c.ra8_c6link_frame_bytes;

    /// What the stand-in transport and dispatcher saw.
    const Bench = struct {
        armed: bool = true,
        fail: bool = false,
        reply: [frame_bytes]u8 = @splat(0),
        dispatched: usize = 0,
        stats_seen: bool = false,
    };

    var bench: Bench = .{};

    fn transfer(ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u16) c.Ra8Err {
        _ = ctx;
        _ = tx;
        if (bench.fail) return @intCast(c.spi_error);
        @memcpy(rx.?[0..len], bench.reply[0..len]);
        return @intCast(c.ok);
    }

    fn handshakeActive(ctx: ?*anyopaque) bool {
        _ = ctx;
        return bench.armed;
    }

    fn delayMs(ctx: ?*anyopaque, ms: u16) void {
        _ = ctx;
        _ = ms;
    }

    fn consumeHook(link: *c.Link, payload: []const u8) bool {
        bench.stats_seen = link.stats != null;
        bench.dispatched += 1;
        return payload.len == 8;
    }

    fn openLink() c.Link {
        pump_abi.test_hook = null;
        test_consume_mod.test_hook = consumeHook;
        var link: c.Link = .{};
        link.transport.transfer = transfer;
        link.transport.handshake_active = handshakeActive;
        link.transport.delay_ms = delayMs;
        return link;
    }

    /// A data reply: header offset 12, payload length 8, serial interface, checksum.
    fn sealedReply() [frame_bytes]u8 {
        var buf: [frame_bytes]u8 = @splat(0);
        buf[0] = 3;
        std.mem.writeInt(u16, buf[2..4], 8, .little);
        std.mem.writeInt(u16, buf[4..6], 12, .little);
        var sum: u16 = 0;
        for (buf[0 .. 12 + 8]) |byte| sum +%= byte;
        std.mem.writeInt(u16, buf[6..8], sum, .little);
        return buf;
    }

    test "null handle or counters is a null-pointer error" {
        var link = openLink();
        var stats: c.Stats = .{};
        try std.testing.expectEqual(@as(u16, 0x504), pump_abi.pumpAbi(null, 1, &stats));
        try std.testing.expectEqual(@as(u16, 0x504), pump_abi.pumpAbi(&link, 1, null));
    }

    test "an RPC frame reaches the decoder with the counters published" {
        bench = .{ .reply = sealedReply() };
        var link = openLink();
        var stats: c.Stats = .{};
        try std.testing.expectEqual(@as(u16, 0), pump_abi.pumpAbi(&link, 4, &stats));
        try std.testing.expectEqual(@as(usize, 1), bench.dispatched);
        try std.testing.expect(bench.stats_seen);
        try std.testing.expect(link.stats == null);
        try std.testing.expectEqual(@as(u16, 1), stats.transfers);
        try std.testing.expectEqual(@as(u16, 1), stats.data);
    }

    test "a staged payload is consumed by the first transaction" {
        bench = .{};
        var link = openLink();
        link.tx_len = 24;
        link.tx_if = 4;
        link.tx_pkt_type = 0x01;
        var stats: c.Stats = .{};
        _ = pump_abi.pumpAbi(&link, 1, &stats);
        try std.testing.expectEqual(@as(u16, 0), link.tx_len);
        try std.testing.expectEqual(@as(u8, 0), link.tx_pkt_type);
        try std.testing.expectEqual(@as(u16, 24), std.mem.readInt(u16, link.tx[2..4], .little));
        try std.testing.expectEqual(@as(u8, 0x01), link.tx[11]);
    }

    test "a transport fault is a bus error and an absent peer a timeout" {
        bench = .{ .fail = true };
        var link = openLink();
        var stats: c.Stats = .{};
        try std.testing.expectEqual(@as(u16, 0x402), pump_abi.pumpAbi(&link, 4, &stats));
        try std.testing.expectEqual(@as(u16, 0), stats.transfers);

        bench = .{ .armed = false };
        stats = .{};
        try std.testing.expectEqual(@as(u16, 0x203), pump_abi.pumpAbi(&link, 64, &stats));
        try std.testing.expectEqual(@as(u16, 3), stats.hs_timeouts);
        try std.testing.expect(link.stats == null);
    }
};

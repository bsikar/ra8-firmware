//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The poll pump: wait for HANDSHAKE, clock one transaction, classify what
//! came back and route it, until the outstanding wait is answered or the
//! budget runs out. The link is polled, never interrupt-driven, so every byte
//! in either direction moves inside a transaction this loop starts.
//!
//! The loop is generic over a `port`, so it runs on the real handle through
//! the C ABI and on a scripted model in host tests. A port provides:
//! `handshakeActive() bool`, `delayMs(u16)`, `tx() []u8`, `rx() []const u8`,
//! `takeStaged() ?Staged`, `transfer() bool` and `dispatch(frame.View) bool`.

const frame = @import("frame.zig");

/// Handshake and pacing budget, in milliseconds and attempts.
pub const Timing = struct {
    /// How long one transaction waits for HANDSHAKE before giving up.
    pub const hs_wait_ms: u16 = 200;
    /// Gap between two HANDSHAKE samples.
    pub const hs_poll_ms: u16 = 1;
    /// Consecutive handshake misses after which the co-processor is absent.
    pub const hs_giveup: u16 = 3;
    /// Pause between two transactions.
    pub const gap_ms: u16 = 2;
};

/// `fw_c6link_stats_t`: counters for one pump run. The C ABI pins the layout.
pub const Stats = extern struct {
    transfers: u16 = 0,
    data: u16 = 0,
    idle: u16 = 0,
    bad_checksum: u16 = 0,
    malformed: u16 = 0,
    rpc_in: u16 = 0,
    events: u16 = 0,
    eth_in: u16 = 0,
    undecodable: u16 = 0,
    unrouted: u16 = 0,
    hs_timeouts: u16 = 0,
};

/// A payload the caller staged in the transmit buffer, waiting to be sealed.
pub const Staged = struct {
    if_type: u8,
    len: u16,
    pkt_type: u8 = 0,
};

/// How a pump run ended.
const Outcome = enum {
    /// At least one transaction was clocked.
    ok,
    /// The transport refused a transaction; the run stopped there.
    bus_fault,
    /// No transaction was clocked at all.
    timeout,
};

/// Wait, bounded, for the co-processor to arm HANDSHAKE.
fn handshake(port: anytype) bool {
    var waited: u16 = 0;
    while (waited < Timing.hs_wait_ms) : (waited += Timing.hs_poll_ms) {
        if (port.handshakeActive()) return true;
        port.delayMs(Timing.hs_poll_ms);
    }
    return false;
}

/// Seal the staged payload, or send the idle filler when nothing is staged.
fn stage(port: anytype) void {
    if (port.takeStaged()) |staged| {
        _ = frame.sealPkt(port.tx(), staged.if_type, 0, staged.pkt_type, staged.len);
    } else {
        frame.filler(port.tx());
    }
}

/// Count one classified frame and route it if it is real.
///
/// Classifies first and routes second, so a frame that failed its integrity
/// check reaches no consumer. `.priv_init` is accepted alongside `.data` via
/// the narrow RA8FW-276 `ESP_PRIV_EVENT_INIT` `if_num=0` checksum tolerance.
/// Returns true when the outstanding wait was satisfied and the pump should stop.
fn receive(port: anytype, stats: *Stats) bool {
    switch (frame.classify(port.rx())) {
        .idle => stats.idle +%= 1,
        .malformed => stats.malformed +%= 1,
        .bad_checksum => stats.bad_checksum +%= 1,
        .data, .priv_init => |view| {
            stats.data +%= 1;
            return port.dispatch(view);
        },
    }
    return false;
}

/// Clock up to `max_transactions` transactions through `port`.
///
/// Stops early when a dispatched frame answers the outstanding wait, when the
/// transport faults, or after `Timing.hs_giveup` handshake misses in a row: a
/// co-processor that never arms the line is not there, and spending the whole
/// budget re-asking would turn an unplugged harness into a long hang.
pub fn run(port: anytype, max_transactions: u16, stats: *Stats) Outcome {
    var misses: u16 = 0;
    var i: u16 = 0;
    while (i < max_transactions) : (i += 1) {
        if (!handshake(port)) {
            stats.hs_timeouts +%= 1;
            misses += 1;
            if (misses >= Timing.hs_giveup) break;
            continue;
        }
        misses = 0;
        stage(port);
        if (!port.transfer()) return .bus_fault;
        stats.transfers +%= 1;
        if (receive(port, stats)) break;
        port.delayMs(Timing.gap_ms);
    }
    return if (stats.transfers == 0) .timeout else .ok;
}

// --- tests ---

const std = @import("std");
const testing = std.testing;
const Frame = frame.Frame;

/// A scripted co-processor: a handshake pattern, one canned reply frame and a
/// transport that can be told to fail.
const Model = struct {
    tx_buf: [Frame.bytes]u8 = @splat(0xAA),
    rx_buf: [Frame.bytes]u8 = @splat(0),
    reply: [Frame.bytes]u8 = @splat(0),
    armed: bool = true,
    miss_pattern: []const bool = &.{},
    samples: usize = 0,
    slept_ms: u32 = 0,
    staged: ?Staged = null,
    fail_transfer: bool = false,
    sent_len: [8]u16 = @splat(0),
    sent: usize = 0,
    dispatched: usize = 0,
    stop_on_dispatch: bool = true,

    pub fn handshakeActive(self: *Model) bool {
        defer self.samples += 1;
        if (self.samples < self.miss_pattern.len) return self.miss_pattern[self.samples];
        return self.armed;
    }
    pub fn delayMs(self: *Model, ms: u16) void {
        self.slept_ms += ms;
    }
    pub fn tx(self: *Model) []u8 {
        return &self.tx_buf;
    }
    pub fn rx(self: *Model) []const u8 {
        return &self.rx_buf;
    }
    pub fn takeStaged(self: *Model) ?Staged {
        defer self.staged = null;
        return self.staged;
    }
    pub fn transfer(self: *Model) bool {
        if (self.fail_transfer) return false;
        if (self.sent < self.sent_len.len) {
            self.sent_len[self.sent] = std.mem.readInt(u16, self.tx_buf[frame.Hdr.len..][0..2], .little);
        }
        self.sent += 1;
        self.rx_buf = self.reply;
        return true;
    }
    pub fn dispatch(self: *Model, view: frame.View) bool {
        _ = view;
        self.dispatched += 1;
        return self.stop_on_dispatch;
    }
};

fn dataReply(model: *Model, len: u16) void {
    @memset(model.reply[Frame.header_bytes..][0..len], 0x5C);
    _ = frame.seal(&model.reply, 1, 0, len);
}

test "an absent co-processor gives up after three missed handshakes" {
    var model: Model = .{ .armed = false };
    var stats: Stats = .{};
    try std.testing.expectEqual(Outcome.timeout, run(&model, 64, &stats));
    try std.testing.expectEqual(@as(u16, 3), stats.hs_timeouts);
    try std.testing.expectEqual(@as(u16, 0), stats.transfers);
    try std.testing.expectEqual(@as(u32, 3 * Timing.hs_wait_ms), model.slept_ms);
}

test "idle replies run the whole budget with filler frames" {
    var model: Model = .{};
    frame.filler(&model.reply);
    var stats: Stats = .{};
    try std.testing.expectEqual(Outcome.ok, run(&model, 5, &stats));
    try std.testing.expectEqual(@as(u16, 5), stats.transfers);
    try std.testing.expectEqual(@as(u16, 5), stats.idle);
    try std.testing.expectEqual(@as(u16, 0), model.sent_len[0]);
    try std.testing.expectEqual(@as(u32, 5 * Timing.gap_ms), model.slept_ms);
}

test "a staged payload is sealed once, then filler follows" {
    var model: Model = .{ .staged = .{ .if_type = 2, .len = 40 } };
    frame.filler(&model.reply);
    var stats: Stats = .{};
    _ = run(&model, 2, &stats);
    try std.testing.expectEqual(@as(u16, 40), model.sent_len[0]);
    try std.testing.expectEqual(@as(u16, 0), model.sent_len[1]);
    try std.testing.expect(model.staged == null);
}

test "a transport fault stops the run before counting it" {
    var model: Model = .{ .fail_transfer = true };
    var stats: Stats = .{};
    try std.testing.expectEqual(Outcome.bus_fault, run(&model, 4, &stats));
    try std.testing.expectEqual(@as(u16, 0), stats.transfers);
}

test "a data frame that answers the wait stops the pump" {
    var model: Model = .{};
    dataReply(&model, 16);
    var stats: Stats = .{};
    try std.testing.expectEqual(Outcome.ok, run(&model, 10, &stats));
    try std.testing.expectEqual(@as(u16, 1), stats.transfers);
    try std.testing.expectEqual(@as(u16, 1), stats.data);
    try std.testing.expectEqual(@as(usize, 1), model.dispatched);
    try std.testing.expectEqual(@as(u32, 0), model.slept_ms);
}

test "frames that fail integrity are counted and never routed" {
    var model: Model = .{ .stop_on_dispatch = false };
    dataReply(&model, 16);
    model.reply[Frame.header_bytes] ^= 0xFF;
    var stats: Stats = .{};
    _ = run(&model, 2, &stats);
    try std.testing.expectEqual(@as(u16, 2), stats.bad_checksum);

    model = .{ .stop_on_dispatch = false };
    dataReply(&model, 16);
    model.reply[frame.Hdr.offset] = 5;
    stats = .{};
    _ = run(&model, 2, &stats);
    try std.testing.expectEqual(@as(u16, 2), stats.malformed);
    try std.testing.expectEqual(@as(usize, 0), model.dispatched);
}

test "a handshake that comes back resets the give-up count" {
    const pattern = @as([400]bool, @splat(false)) ++ [_]bool{true} ++ @as([400]bool, @splat(false)) ++ [_]bool{true};
    var model: Model = .{ .miss_pattern = &pattern, .armed = false };
    frame.filler(&model.reply);
    var stats: Stats = .{};
    try std.testing.expectEqual(Outcome.ok, run(&model, 6, &stats));
    try std.testing.expectEqual(@as(u16, 2), stats.transfers);
    try std.testing.expectEqual(@as(u16, 4), stats.hs_timeouts);
}

test "a staged payload with pkt_type seals header octet 11 once" {
    var model: Model = .{ .staged = .{ .if_type = 4, .len = 3, .pkt_type = 0x01 } };
    frame.filler(&model.reply);
    var stats: Stats = .{};
    _ = run(&model, 1, &stats);
    try std.testing.expectEqual(@as(u8, 0x01), model.tx_buf[frame.Hdr.pkt_type]);
    try std.testing.expectEqual(@as(u16, 3), model.sent_len[0]);
    try std.testing.expect(model.staged == null);

    _ = run(&model, 1, &stats);
    try std.testing.expectEqual(@as(u8, 0), model.tx_buf[frame.Hdr.pkt_type]);
    try std.testing.expectEqual(@as(u16, 0), model.sent_len[1]);
}

test "a bootup PRIV INIT event with if_num=0 checksum is counted as data and dispatched" {
    var model: Model = .{ .stop_on_dispatch = true };
    const init_payload = [_]u8{ frame.PrivInit.event, 3, 0x12, 1, 0x0D };
    @memcpy(model.reply[Frame.header_bytes..][0..init_payload.len], &init_payload);
    _ = frame.seal(&model.reply, frame.Iface.priv, 0, init_payload.len);
    model.reply[frame.Hdr.iface] = frame.Iface.priv | (2 << frame.PrivInit.ifnum_shift);

    var stats: Stats = .{};
    try std.testing.expectEqual(Outcome.ok, run(&model, 4, &stats));
    try std.testing.expectEqual(@as(u16, 1), stats.data);
    try std.testing.expectEqual(@as(u16, 0), stats.bad_checksum);
    try std.testing.expectEqual(@as(usize, 1), model.dispatched);

    // A non-INIT privileged frame with the same if_num mismatch stays bad_checksum.
    model = .{ .stop_on_dispatch = false };
    const non_init = [_]u8{ frame.PrivInit.event + 1, 3, 0x12, 1, 0x0D };
    @memcpy(model.reply[Frame.header_bytes..][0..non_init.len], &non_init);
    _ = frame.seal(&model.reply, frame.Iface.priv, 0, non_init.len);
    model.reply[frame.Hdr.iface] = frame.Iface.priv | (2 << frame.PrivInit.ifnum_shift);

    stats = .{};
    _ = run(&model, 2, &stats);
    try std.testing.expectEqual(@as(u16, 2), stats.bad_checksum);
    try std.testing.expectEqual(@as(u16, 0), stats.data);
    try std.testing.expectEqual(@as(usize, 0), model.dispatched);
}

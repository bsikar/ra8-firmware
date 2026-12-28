//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Input capture on GTCCRA for the timer adapter (RA8FW-299).
//!
//! A channel opened through `fw_timer_ra8_open_capture` is armed: GTCCRA
//! latches GTCNT on the routed edge sources instead of comparing. GTST.TCFA
//! is sticky per edge, so the first read after an edge folds it into a
//! per-channel `latched` flag and clears it; reads before any edge since the
//! open answer `would_block` rather than a stale register.

const std = @import("std");
const Err = @import("err").Err;
const claim = @import("claim");
const hal = @import("ra8_hal");
const gpt_backend = @import("gpt_backend.zig");

pub const GptBackend = gpt_backend.GptBackend;

const State = struct {
    armed: bool = false,
    latched: bool = false,
};

var states: [claim.channel_count]State = @splat(.{});

/// Whether `source_mask` names at least one source and only legal ones.
pub fn validSources(source_mask: u32) bool {
    return source_mask != 0 and (source_mask & ~hal.gpt.CapSrc.valid_mask) == 0;
}

/// Route `source_mask` into GTCCRA on an already-open channel and arm it.
pub fn armWith(be: GptBackend, channel: u8, source_mask: u32) u16 {
    const err = be.captureConfigure(channel, hal.gpt.Ccr.a, source_mask);
    if (err == Err.ok) states[channel] = .{ .armed = true };
    return err;
}

pub fn arm(channel: u8, source_mask: u32) u16 {
    return armWith(GptBackend.hardware(), channel, source_mask);
}

/// Return GTCCRA to compare use if armed, and forget the channel's state.
pub fn disarmWith(be: GptBackend, channel: u8) void {
    if (states[channel].armed) {
        _ = be.captureConfigure(channel, hal.gpt.Ccr.a, hal.gpt.CapSrc.none);
    }
    states[channel] = .{};
}

pub fn disarm(channel: u8) void {
    disarmWith(GptBackend.hardware(), channel);
}

/// The latched count, once an edge has landed since `arm`.
pub fn readWith(be: GptBackend, channel: u8, out_counts: ?*u32) u16 {
    if (!states[channel].armed) return Err.invalid_state;

    var status: u32 = 0;
    const err = be.getStatus(channel, &status);
    if (err != Err.ok) return err;

    if ((status & hal.gpt.Status.ccra) != 0) {
        states[channel].latched = true;
        _ = be.clearStatus(channel, hal.gpt.Status.ccra);
    }
    if (!states[channel].latched) return Err.would_block;
    return be.captureRead(channel, hal.gpt.Ccr.a, out_counts);
}

pub fn read(channel: u8, out_counts: ?*u32) u16 {
    return readWith(GptBackend.hardware(), channel, out_counts);
}

test "timer_capture validates sources and tracks arm/would_block/latch/disarm via MmioBus" {
    var bank = hal.mmio.SparseBank(16){};
    var mmio_be: gpt_backend.MmioGptBackend = .{ .bus = bank.bus() };
    const be = mmio_be.backend();

    try std.testing.expect(!validSources(0));
    try std.testing.expect(validSources(hal.gpt.CapSrc.valid_mask));
    try std.testing.expect(!validSources(~hal.gpt.CapSrc.valid_mask));

    disarmWith(be, 0);
    var out: u32 = 99;
    try std.testing.expectEqual(Err.invalid_state, readWith(be, 0, &out));

    try std.testing.expectEqual(Err.ok, armWith(be, 0, 1));
    try std.testing.expectEqual(Err.would_block, readWith(be, 0, &out));

    // Simulate an edge landing in GTST.TCFA and latched count in GTCCRA.
    bank.set(mmio_be.base + 0x34, hal.gpt.Status.ccra);
    bank.set(mmio_be.base + 0x4C, 0x1234);
    try std.testing.expectEqual(Err.ok, readWith(be, 0, &out));
    try std.testing.expectEqual(@as(u32, 0x1234), out);
    try std.testing.expectEqual(@as(u32, 0), bank.get(mmio_be.base + 0x34));

    disarmWith(be, 0);
    try std.testing.expectEqual(Err.invalid_state, readWith(be, 0, &out));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Input capture on GTCCRA and GTCCRB for the timer adapter (RA8FW-299).
//!
//! Each channel tracks armed/latched state independently for GTCCRA (ccr = 0,
//! GTICASR / GTST.TCFA) and GTCCRB (ccr = 1, GTICBSR / GTST.TCFB). Reads
//! before any edge since `arm` answer `would_block` rather than a stale
//! register value.

const std = @import("std");
const Err = @import("err").Err;
const claim = @import("claim");
const hal = @import("ra8_hal");
const gpt_backend = @import("gpt_backend.zig");

pub const GptBackend = gpt_backend.GptBackend;

pub const Ccr = struct {
    pub const a: u8 = 0;
    pub const b: u8 = 1;
    pub const count: usize = 2;
};

pub const status_ccra: u32 = hal.gpt.Status.ccra;
pub const status_ccrb: u32 = 0x02;

const State = struct {
    armed: bool = false,
    latched: bool = false,
};

var states: [claim.channel_count][Ccr.count]State = @splat(.{ .{}, .{} });

fn statusBit(ccr: u8) u32 {
    return if (ccr == Ccr.b) status_ccrb else status_ccra;
}

/// Whether `source_mask` names at least one source and only legal ones.
pub fn validSources(source_mask: u32) bool {
    return source_mask != 0 and (source_mask & ~hal.gpt.CapSrc.valid_mask) == 0;
}

pub fn isArmed(channel: u8, ccr: u8) bool {
    if (channel >= claim.channel_count or ccr >= Ccr.count) return false;
    return states[channel][ccr].armed;
}

/// Route `source_mask` into GTCCRA (`ccr=0`) or GTCCRB (`ccr=1`) and arm it.
pub fn armCcrWith(be: GptBackend, channel: u8, ccr: u8, source_mask: u32) u16 {
    if (channel >= claim.channel_count or ccr >= Ccr.count) return Err.invalid_arg;
    const err = be.captureConfigure(channel, ccr, source_mask);
    if (err == Err.ok) states[channel][ccr] = .{ .armed = true };
    return err;
}

pub fn armCcr(channel: u8, ccr: u8, source_mask: u32) u16 {
    return armCcrWith(GptBackend.hardware(), channel, ccr, source_mask);
}

/// Route `source_mask` into GTCCRA on an already-open channel and arm it.
pub fn armWith(be: GptBackend, channel: u8, source_mask: u32) u16 {
    return armCcrWith(be, channel, Ccr.a, source_mask);
}

pub fn arm(channel: u8, source_mask: u32) u16 {
    return armCcr(channel, Ccr.a, source_mask);
}

/// Return one CCR (`0`=GTCCRA, `1`=GTCCRB) to compare use if armed.
pub fn disarmCcrWith(be: GptBackend, channel: u8, ccr: u8) void {
    if (channel >= claim.channel_count or ccr >= Ccr.count) return;
    if (states[channel][ccr].armed) {
        _ = be.captureConfigure(channel, ccr, hal.gpt.CapSrc.none);
    }
    states[channel][ccr] = .{};
}

/// Return both GTCCRA and GTCCRB to compare use if armed, and forget state.
pub fn disarmWith(be: GptBackend, channel: u8) void {
    disarmCcrWith(be, channel, Ccr.a);
    disarmCcrWith(be, channel, Ccr.b);
}

pub fn disarm(channel: u8) void {
    disarmWith(GptBackend.hardware(), channel);
}

/// The latched count on GTCCRA (`ccr=0`) or GTCCRB (`ccr=1`), once an edge lands.
pub fn readCcrWith(be: GptBackend, channel: u8, ccr: u8, out_counts: ?*u32) u16 {
    if (channel >= claim.channel_count or ccr >= Ccr.count) return Err.invalid_arg;
    if (!states[channel][ccr].armed) return Err.invalid_state;

    var status: u32 = 0;
    const err = be.getStatus(channel, &status);
    if (err != Err.ok) return err;

    const flag = statusBit(ccr);
    if ((status & flag) != 0) {
        states[channel][ccr].latched = true;
        _ = be.clearStatus(channel, flag);
    }
    if (!states[channel][ccr].latched) return Err.would_block;
    return be.captureRead(channel, ccr, out_counts);
}

pub fn readCcr(channel: u8, ccr: u8, out_counts: ?*u32) u16 {
    return readCcrWith(GptBackend.hardware(), channel, ccr, out_counts);
}

/// The latched count on GTCCRA, once an edge has landed since `arm`.
pub fn readWith(be: GptBackend, channel: u8, out_counts: ?*u32) u16 {
    return readCcrWith(be, channel, Ccr.a, out_counts);
}

pub fn read(channel: u8, out_counts: ?*u32) u16 {
    return readCcr(channel, Ccr.a, out_counts);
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
    bank.set(mmio_be.base + 0x34, status_ccra);
    bank.set(mmio_be.base + 0x4C, 0x1234);
    try std.testing.expectEqual(Err.ok, readWith(be, 0, &out));
    try std.testing.expectEqual(@as(u32, 0x1234), out);
    try std.testing.expectEqual(@as(u32, 0), bank.get(mmio_be.base + 0x34));

    disarmWith(be, 0);
    try std.testing.expectEqual(Err.invalid_state, readWith(be, 0, &out));
}

test "timer_capture supports GTCCRB capture independently of GTCCRA" {
    var bank = hal.mmio.SparseBank(16){};
    var mmio_be: gpt_backend.MmioGptBackend = .{ .bus = bank.bus() };
    const be = mmio_be.backend();

    disarmWith(be, 1);
    var out: u32 = 0;
    try std.testing.expectEqual(Err.invalid_arg, armCcrWith(be, 1, 2, 0x10));
    try std.testing.expectEqual(Err.ok, armCcrWith(be, 1, Ccr.b, 0x300));
    try std.testing.expectEqual(@as(u32, 0x300), bank.get(mmio_be.base + 0x100 + 0x28));
    try std.testing.expectEqual(Err.would_block, readCcrWith(be, 1, Ccr.b, &out));
    try std.testing.expectEqual(Err.invalid_state, readCcrWith(be, 1, Ccr.a, &out));

    bank.set(mmio_be.base + 0x100 + 0x34, status_ccra | status_ccrb);
    bank.set(mmio_be.base + 0x100 + 0x50, 0x5678);
    try std.testing.expectEqual(Err.ok, readCcrWith(be, 1, Ccr.b, &out));
    try std.testing.expectEqual(@as(u32, 0x5678), out);
    // Only TCFB cleared; TCFA remains intact.
    try std.testing.expectEqual(status_ccra, bank.get(mmio_be.base + 0x100 + 0x34));

    disarmWith(be, 1);
    try std.testing.expectEqual(@as(u32, 0), bank.get(mmio_be.base + 0x100 + 0x28));
    try std.testing.expectEqual(Err.invalid_state, readCcrWith(be, 1, Ccr.b, &out));
}

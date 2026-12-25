//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Input capture on GTCCRA for the timer adapter (RA8FW-299, dev f00c0bbb0).
//!
//! A channel opened through `fw_timer_ra8_open_capture` is armed: GTCCRA
//! latches GTCNT on the routed edge sources instead of comparing. GTST.TCFA
//! is sticky per edge, so the first read after an edge folds it into a
//! per-channel `latched` flag and clears it; reads before any edge since the
//! open answer `would_block` rather than a stale register.

const Err = @import("err").Err;
const claim = @import("claim");
const hal = @import("ra8_hal");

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
pub fn arm(channel: u8, source_mask: u32) u16 {
    const err = hal.abi.ra8_gpt_capture_configure(channel, hal.gpt.Ccr.a, source_mask);
    if (err == Err.ok) states[channel] = .{ .armed = true };
    return err;
}

/// Return GTCCRA to compare use if armed, and forget the channel's state.
pub fn disarm(channel: u8) void {
    if (states[channel].armed) {
        _ = hal.abi.ra8_gpt_capture_configure(channel, hal.gpt.Ccr.a, hal.gpt.CapSrc.none);
    }
    states[channel] = .{};
}

/// The latched count, once an edge has landed since `arm`.
pub fn read(channel: u8, out_counts: ?*u32) u16 {
    if (!states[channel].armed) return Err.invalid_state;

    var status: u32 = 0;
    const err = hal.abi.ra8_gpt_get_status(channel, &status);
    if (err != Err.ok) return err;

    if ((status & hal.gpt.Status.ccra) != 0) {
        states[channel].latched = true;
        _ = hal.abi.ra8_gpt_clear_status(channel, hal.gpt.Status.ccra);
    }
    if (!states[channel].latched) return Err.would_block;
    return hal.abi.ra8_gpt_capture_read(channel, hal.gpt.Ccr.a, out_counts);
}

comptime {
    if (@import("builtin").is_test) {
        const Stub = struct {
            fn capCfg(_: u8, _: u8, _: u32) callconv(.c) u16 {
                return Err.ok;
            }
            fn getStatus(_: u8, out: ?*u32) callconv(.c) u16 {
                if (out) |p| p.* = 0;
                return Err.ok;
            }
            fn clearStatus(_: u8, _: u32) callconv(.c) u16 {
                return Err.ok;
            }
            fn capRead(_: u8, _: u8, out: ?*u32) callconv(.c) u16 {
                if (out) |p| p.* = 0;
                return Err.ok;
            }
        };
        @export(&Stub.capCfg, .{ .name = "ra8_gpt_capture_configure", .linkage = .weak });
        @export(&Stub.getStatus, .{ .name = "ra8_gpt_get_status", .linkage = .weak });
        @export(&Stub.clearStatus, .{ .name = "ra8_gpt_clear_status", .linkage = .weak });
        @export(&Stub.capRead, .{ .name = "ra8_gpt_capture_read", .linkage = .weak });
    }
}

test "timer_capture validates sources and tracks arm/would_block/disarm state" {
    const testing = @import("std").testing;
    try testing.expect(!validSources(0));
    try testing.expect(validSources(hal.gpt.CapSrc.valid_mask));
    try testing.expect(!validSources(~hal.gpt.CapSrc.valid_mask));

    disarm(0);
    var counts: u32 = 0;
    try testing.expectEqual(Err.invalid_state, read(0, &counts));
    try testing.expectEqual(Err.ok, arm(0, hal.gpt.CapSrc.valid_mask));
    try testing.expectEqual(Err.would_block, read(0, &counts));
    disarm(0);
    try testing.expectEqual(Err.invalid_state, read(0, &counts));
}

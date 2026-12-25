//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The startup zero-fill for regions the reset handler cannot reach.
//!
//! `Reset_Handler` copies `.data` out of MRAM and zeroes `.bss`, both of
//! which live in SRAM and answer from the first instruction after reset.
//! `.sdram_data` does not: every linker script places it `> SDRAM` as
//! `NOLOAD`, and the external window stays dark until the SDRAM controller
//! bring-up has run. Objects placed there still have static storage duration,
//! so C requires them to read as all-bits-zero before `main()` sees them.
//! This is the fill that makes that true, run at the first moment the window
//! answers.
//!
//! The whole target/host split lives in `sdramSection()`, the same shape
//! `internal/infrastructure/canary.zig` uses: on target the bounds are linker
//! symbols, off target there is no linker script, so a file-static stand-in
//! stands in for the section and the host suite drives that instead.

const builtin = @import("builtin");

/// Whether this build is an image rather than a host test binary.
const on_target = builtin.target.os.tag == .freestanding;

/// The host stand-in for `.sdram_data`, sized as the C sized it.
const stand_in = struct {
    pub const bytes: usize = 64;
};

extern var g_ra8_ls_ssdram: u8;
extern var g_ra8_ls_esdram: u8;

var host_window: [stand_in.bytes]u8 = @splat(0);

/// The `.sdram_data` section as a slice: the linker's bounds on target, the
/// stand-in window off it. An image that places nothing in SDRAM links both
/// symbols to the same address, so this comes back empty and the fill is a
/// no-op with no measurable cost.
pub fn sdramSection() []u8 {
    if (comptime !on_target) return &host_window;
    const start: [*]u8 = @ptrCast(&g_ra8_ls_ssdram);
    const end: [*]u8 = @ptrCast(&g_ra8_ls_esdram);
    const len = spanLength(@intFromPtr(start), @intFromPtr(end)) orelse 0;
    return start[0..len];
}

/// The bytes of a half-open `[start, end)` address span, or null when `end`
/// precedes `start`. Half-open is the contract the header states and the host
/// suite pins: the byte AT `end` survives, and an empty span is a success
/// that writes nothing.
pub fn spanLength(start: usize, end: usize) ?usize {
    if (end < start) return null;
    return end - start;
}

/// Clear every byte. Byte-wise, so an unaligned or odd-length span needs no
/// tail case; startup runs it once and it is on no hot path.
pub fn zero(bytes: []u8) void {
    @memset(bytes, 0);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const std = @import("std");

    const region = @import("region.zig");

    test "a span is half-open, so the byte at end is not counted" {
        var buf: [16]u8 = @splat(0xA5);
        const first = @intFromPtr(&buf[4]);
        const last = @intFromPtr(&buf[12]);
        try std.testing.expectEqual(@as(?usize, 8), region.spanLength(first, last));
    }

    test "an empty span is a length of zero, not a refusal" {
        var buf: [16]u8 = @splat(0xA5);
        const at = @intFromPtr(&buf[4]);
        try std.testing.expectEqual(@as(?usize, 0), region.spanLength(at, at));
    }

    test "end before start has no length at all" {
        var buf: [16]u8 = @splat(0xA5);
        const first = @intFromPtr(&buf[12]);
        const last = @intFromPtr(&buf[4]);
        try std.testing.expectEqual(@as(?usize, null), region.spanLength(first, last));
    }

    test "zeroing an interior span leaves both neighbours alone" {
        var buf: [16]u8 = @splat(0xA5);
        region.zero(buf[4..12]);
        for (buf[0..4]) |byte| try std.testing.expectEqual(@as(u8, 0xA5), byte);
        for (buf[4..12]) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
        for (buf[12..]) |byte| try std.testing.expectEqual(@as(u8, 0xA5), byte);
    }

    test "zeroing an empty slice writes nothing" {
        var buf: [4]u8 = @splat(0xA5);
        region.zero(buf[2..2]);
        for (buf) |byte| try std.testing.expectEqual(@as(u8, 0xA5), byte);
    }

    test "off target the section is the stand-in window, and the fill clears it" {
        const window = region.sdramSection();
        try std.testing.expectEqual(stand_in.bytes, window.len);
        @memset(window, 0xA5);
        region.zero(region.sdramSection());
        for (region.sdramSection()) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
    }
};

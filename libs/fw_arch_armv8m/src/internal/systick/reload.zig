//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SysTick reload arithmetic: core clock + tick rate -> SYST_RVR value.
//!
//! No MMIO here on purpose. This is the whole decidable part of the driver,
//! so it is a plain function over integers that the Zig tests can drive
//! without a register window.

/// Hardware bounds of the SysTick reload field.
pub const limits = struct {
    /// SYST_RVR is 24 bits; a larger reload cannot be represented.
    pub const rvr_max: u32 = 0x00FF_FFFF;
};

pub const ReloadError = error{
    /// A 0 Hz core or a 0 Hz tick rate: the division is meaningless.
    ZeroRate,
    /// The core is slower than one tick period, so `ticks - 1` would wrap.
    ClockBelowTick,
    /// Representable as a tick count, but wider than the 24-bit field.
    OutOfRange,
};

/// SYST_RVR value that makes `cpu_hz` produce `tick_hz` ticks per second.
pub fn reloadFor(cpu_hz: u32, tick_hz: u32) ReloadError!u32 {
    if (cpu_hz == 0 or tick_hz == 0) return error.ZeroRate;

    const ticks = cpu_hz / tick_hz;
    if (ticks == 0) return error.ClockBelowTick;

    const reload = ticks - 1;
    if (reload > limits.rvr_max) return error.OutOfRange;
    return reload;
}

/// Whether a caller-supplied reload fits the field, for the entry points that
/// take one directly instead of computing it.
pub fn fits(reload: u32) bool {
    return reload <= limits.rvr_max;
}

// --- tests ---

const std = @import("std");

test "reloadFor computes clock-driven reloads" {
    try std.testing.expectEqual(@as(u32, 999_999), try reloadFor(1_000_000_000, 1000));
    try std.testing.expectEqual(@as(u32, 239_999), try reloadFor(240_000_000, 1000));
    try std.testing.expectEqual(@as(u32, 0), try reloadFor(1000, 1000));
}

test "reloadFor rejects a zero core clock" {
    try std.testing.expectError(error.ZeroRate, reloadFor(0, 1000));
}

test "reloadFor rejects a zero tick rate" {
    try std.testing.expectError(error.ZeroRate, reloadFor(1_000_000, 0));
}

test "reloadFor rejects both rates zero" {
    try std.testing.expectError(error.ZeroRate, reloadFor(0, 0));
}

test "reloadFor rejects a core slower than one tick period" {
    try std.testing.expectError(error.ClockBelowTick, reloadFor(999, 1000));
    try std.testing.expectError(error.ClockBelowTick, reloadFor(1, 1000));
}

test "reloadFor rejects a reload wider than the 24-bit field" {
    // 0x1000000 ticks -> reload 0x00FFFFFF, the largest that fits.
    try std.testing.expectEqual(limits.rvr_max, try reloadFor(0x100_0000, 1));
    // One tick more overflows the field.
    try std.testing.expectError(error.OutOfRange, reloadFor(0x100_0001, 1));
}

test "fits tracks the 24-bit field bound" {
    try std.testing.expect(fits(0));
    try std.testing.expect(fits(limits.rvr_max));
    try std.testing.expect(!fits(limits.rvr_max + 1));
    try std.testing.expect(!fits(0xFFFF_FFFF));
}

test "rvr_max is the 24-bit mask" {
    try std.testing.expectEqual(@as(u32, 0x00FF_FFFF), limits.rvr_max);
}

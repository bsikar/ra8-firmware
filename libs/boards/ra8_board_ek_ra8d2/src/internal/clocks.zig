//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Board-standard PLL1 clock tree bring-up. The register-level transition is
//! the CGC HAL's job; this file's job is publishing the two board-qualified
//! rates an application is allowed to see, so no concrete clock driver
//! escapes into application code.

const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;
const vocab = @import("vocab.zig");

/// The rates the standard EK-RA8D2 tree settles on, for the standard EK-RA8D2 clock tree.
pub const Rates = struct {
    /// CPUCLK0 = PLL1P/1.
    pub const cpuclk0_hz: u32 = 1_000_000_000;
    /// PCLKA = PLL1P/8.
    pub const pclka_hz: u32 = 125_000_000;
};

/// Bring PLL1 up and publish the board rates.
///
/// On failure `out_rates` is left untouched, so a caller that ignores the
/// error code still cannot read a half-written record.
pub fn init(out_rates: ?*hal.ClockRates) u16 {
    const out = out_rates orelse return vocab.Err.invalid_arg;
    const err = hal.ra8_cgc_init();
    if (err != vocab.Err.ok) return err;
    out.* = .{ .cpuclk0_hz = Rates.cpuclk0_hz, .pclka_hz = Rates.pclka_hz };
    return vocab.Err.ok;
}

test "null output is rejected before the clock tree is touched" {
    reset();
    try std.testing.expectEqual(@as(u32, 0x103), clocks.init(null));
    try std.testing.expectEqual(@as(usize, 0), cgc_calls);
}

const std = @import("std");
const clocks = @This();

var cgc_result: u16 = 0;
var cgc_calls: usize = 0;

fn mockCgcInit() u16 {
    cgc_calls += 1;
    return cgc_result;
}

fn reset() void {
    clocks.setHooks(.{
        .cgc_init = &mockCgcInit,
    });
    cgc_result = 0;
    cgc_calls = 0;
}

const TestRates = extern struct { cpuclk0_hz: u32, pclka_hz: u32 };

test "a successful bring-up publishes the board rates" {
    reset();
    var rates: TestRates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    try std.testing.expectEqual(@as(u32, 0), clocks.init(@ptrCast(&rates)));
    try std.testing.expectEqual(@as(usize, 1), cgc_calls);
    try std.testing.expectEqual(clocks.Rates.cpuclk0_hz, rates.cpuclk0_hz);
    try std.testing.expectEqual(clocks.Rates.pclka_hz, rates.pclka_hz);
}

test "a CGC failure propagates and leaves the record untouched" {
    reset();
    cgc_result = 0x10F;
    var rates: TestRates = .{ .cpuclk0_hz = 0xDEAD, .pclka_hz = 0xBEEF };
    try std.testing.expectEqual(@as(u32, 0x10F), clocks.init(@ptrCast(&rates)));
    try std.testing.expectEqual(@as(u32, 0xDEAD), rates.cpuclk0_hz);
    try std.testing.expectEqual(@as(u32, 0xBEEF), rates.pclka_hz);
}

test "the published rates are the standard PLL1 tree" {
    try std.testing.expectEqual(@as(u32, 1_000_000_000), clocks.Rates.cpuclk0_hz);
    try std.testing.expectEqual(@as(u32, 125_000_000), clocks.Rates.pclka_hz);
}

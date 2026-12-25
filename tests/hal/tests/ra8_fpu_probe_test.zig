//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for `ra8_fpu_probe` (`ra8_fpu_dp_madd`).

const std = @import("std");
const fpu_probe = @import("ra8_fpu_probe");

test "ra8_fpu_dp_madd computes a*b+c across positive, negative, and fractional inputs" {
    try std.testing.expectEqual(@as(f64, 7.0), fpu_probe.ra8_fpu_dp_madd(2.0, 3.0, 1.0));
    try std.testing.expectEqual(@as(f64, -5.5), fpu_probe.ra8_fpu_dp_madd(-1.5, 4.0, 0.5));
    try std.testing.expectEqual(@as(f64, 0.5), fpu_probe.ra8_fpu_dp_madd(0.5, 0.5, 0.25));
    try std.testing.expectEqual(@as(f64, 42.0), fpu_probe.ra8_fpu_dp_madd(6.0, 7.0, 0.0));
    try std.testing.expectEqual(@as(f64, -12.25), fpu_probe.ra8_fpu_dp_madd(0.0, 999.0, -12.25));
}

test "ra8_fpu_dp_madd preserves full IEEE-754 binary64 significand precision" {
    // 2^40 * 2 + 1 and 2^52 + 1 are exact in f64 (53-bit significand) and lose precision in f32.
    try std.testing.expectEqual(@as(f64, 2199023255553.0), fpu_probe.ra8_fpu_dp_madd(1099511627776.0, 2.0, 1.0));
    try std.testing.expectEqual(@as(f64, 4503599627370497.0), fpu_probe.ra8_fpu_dp_madd(2251799813685248.0, 2.0, 1.0));
}

test "ra8_fpu_dp_madd propagates IEEE-754 special values" {
    const inf = std.math.inf(f64);
    const nan = std.math.nan(f64);
    try std.testing.expect(std.math.isPositiveInf(fpu_probe.ra8_fpu_dp_madd(inf, 2.0, 1.0)));
    try std.testing.expect(std.math.isNegativeInf(fpu_probe.ra8_fpu_dp_madd(-inf, 2.0, 1.0)));
    try std.testing.expect(std.math.isNan(fpu_probe.ra8_fpu_dp_madd(nan, 1.0, 0.0)));
    try std.testing.expect(std.math.isNan(fpu_probe.ra8_fpu_dp_madd(0.0, inf, 1.0)));
}

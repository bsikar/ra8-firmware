//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exact decimal to binary64, correctly rounded to nearest with ties to even.
//!
//! The value `mantissa * 10^scale` is held as a rational with the even factor
//! taken out: 10^scale becomes 5^scale in the numerator or denominator, and
//! the matching 2^scale stays an explicit shift. Long division then emits at
//! most 53 significant bits and the remainder decides the rounding, so no
//! floating-point arithmetic happens anywhere on the way.

const std = @import("std");
const Big = @import("big.zig");
const binary64 = @import("binary64.zig");

/// Bounds the conversion accepts.
const bounds = struct {
    pub const scale_max = 400;
    pub const digits_max = 17;
    /// Odd factor of the decimal radix; the even factor is the explicit shift.
    pub const decimal_prime = 5;
    /// Width the bounded quotient may occupy.
    pub const quotient_bits = 64;
};

const Refusal = error{
    /// The scale is outside the accepted range.
    ScaleOutOfRange,
    /// An intermediate outgrew the fixed capacity.
    Capacity,
    /// The exact value overflows or underflows binary64.
    OutOfRange,
};

/// The rational `mantissa * 5^scale`, with `2^scale` still to be applied.
const Rational = struct {
    numerator: Big,
    denominator: Big,

    fn build(mantissa: u64, scale: i32) error{Capacity}!Rational {
        var self = Rational{
            .numerator = Big.fromU64(mantissa),
            .denominator = Big.fromU64(1),
        };
        const count: u32 = @abs(scale);
        const factor = if (scale < 0) &self.denominator else &self.numerator;
        for (0..count) |_| try factor.mulSmall(bounds.decimal_prime);
        return self;
    }

    /// Order this rational, scaled by `2^binary_scale`, against `2^exponent`.
    ///
    /// A shift too wide for the fixed capacity is not an ambiguity: the side
    /// that could not be built is the larger one, so the ordering is forced.
    fn orderAgainstPower(self: *const Rational, binary_scale: i32, exponent: i32) std.math.Order {
        const shift = binary_scale - exponent;
        if (shift >= 0) {
            const shifted = self.numerator.shiftLeft(@intCast(shift)) catch return .gt;
            return shifted.order(&self.denominator);
        }
        const shifted = self.denominator.shiftLeft(@intCast(-shift)) catch return .lt;
        return self.numerator.order(&shifted);
    }

    /// Divide, shifted by `binary_shift`, rounding to nearest with ties to even.
    fn divideRounded(self: *const Rational, binary_shift: i32) Refusal!u64 {
        var work: Big = undefined;
        var divisor: Big = undefined;
        if (binary_shift >= 0) {
            work = self.numerator.shiftLeft(@intCast(binary_shift)) catch return Refusal.Capacity;
            divisor = self.denominator;
        } else {
            work = self.numerator;
            divisor = self.denominator.shiftLeft(@intCast(-binary_shift)) catch return Refusal.Capacity;
        }

        const top = @as(i32, work.bitLength()) - @as(i32, divisor.bitLength());
        if (top >= bounds.quotient_bits) return Refusal.Capacity;

        var quotient: u64 = 0;
        var bit = top;
        while (bit >= 0) : (bit -= 1) {
            const trial = divisor.shiftLeft(@intCast(bit)) catch return Refusal.Capacity;
            if (work.order(&trial) != .lt) {
                work.subtract(&trial);
                quotient |= @as(u64, 1) << @intCast(bit);
            }
        }

        // Twice the remainder against the divisor is the round-to-nearest
        // test; equality is the tie, broken towards an even quotient.
        const twice = work.shiftLeft(1) catch return Refusal.Capacity;
        const comparison = twice.order(&divisor);
        if (comparison == .gt or (comparison == .eq and (quotient & 1) != 0)) quotient += 1;
        return quotient;
    }
};

/// The binary64 nearest to `mantissa * 10^scale`, ties to even.
pub fn toBinary64(mantissa: u64, scale: i32, negative: bool) Refusal!f64 {
    if (scale < -bounds.scale_max or scale > bounds.scale_max) return Refusal.ScaleOutOfRange;
    if (mantissa == 0) return binary64.signedZero(negative);

    const rational = Rational.build(mantissa, scale) catch return Refusal.Capacity;

    // The bit lengths give the exponent to within one; the comparison against
    // 2^exponent settles which side of the power of two the value sits on.
    var exponent = @as(i32, rational.numerator.bitLength()) -
        @as(i32, rational.denominator.bitLength()) + scale;
    if (rational.orderAgainstPower(scale, exponent) == .lt) exponent -= 1;
    if (exponent > binary64.format.exponent_max) return Refusal.OutOfRange;

    const class: binary64.Class =
        if (exponent >= binary64.format.exponent_min) .normal else .subnormal;
    const shift = switch (class) {
        .normal => scale + binary64.format.fraction_bits - exponent,
        .subnormal => scale + binary64.format.subnormal_scale,
    };

    const quotient = try rational.divideRounded(shift);
    return binary64.encode(quotient, exponent, negative, class) catch Refusal.OutOfRange;
}

// --- tests ---

fn expectExact(expected: f64, mantissa: u64, scale: i32, negative: bool) !void {
    const actual = try toBinary64(mantissa, scale, negative);
    try std.testing.expectEqual(@as(u64, @bitCast(expected)), @as(u64, @bitCast(actual)));
}

test "integers convert exactly" {
    try expectExact(1.0, 1, 0, false);
    try expectExact(-1.0, 1, 0, true);
    try expectExact(10.0, 1, 1, false);
    try expectExact(1000000.0, 1, 6, false);
    try expectExact(9007199254740992.0, 9007199254740992, 0, false);
}

test "a zero mantissa is a signed zero at any accepted scale" {
    try expectExact(0.0, 0, 0, false);
    try expectExact(-0.0, 0, 0, true);
    try expectExact(0.0, 0, 400, false);
    try expectExact(-0.0, 0, -400, true);
}

test "negative scales round correctly to the nearest binary64" {
    try expectExact(0.1, 1, -1, false);
    try expectExact(0.5, 5, -1, false);
    try expectExact(1.5, 15, -1, false);
    try expectExact(3.1415926535897932, 31415926535897932, -16, false);
    try expectExact(2.2250738585072014e-308, 22250738585072014, -324, false);
}

test "ties round to even in both directions" {
    // Both are exactly halfway between two representable binary64 values.
    // 2^53 + 1 rounds down to 2^53; 2^53 + 3 rounds up to 2^53 + 4.
    try expectExact(9007199254740992.0, 9007199254740993, 0, false);
    try expectExact(9007199254740996.0, 9007199254740995, 0, false);
}

test "the value just under a power of two picks the lower exponent" {
    try expectExact(0.9999999999999999, 9999999999999999, -16, false);
    try expectExact(1.0000000000000002, 10000000000000002, -16, false);
}

test "subnormals convert, including the smallest one" {
    try expectExact(std.math.floatTrueMin(f64), 5, -324, false);
    try expectExact(-std.math.floatTrueMin(f64), 5, -324, true);
    try expectExact(std.math.floatMin(f64), 22250738585072014, -324, false);
}

test "a scale past the bound is refused before any work happens" {
    try std.testing.expectError(Refusal.ScaleOutOfRange, toBinary64(1, 401, false));
    try std.testing.expectError(Refusal.ScaleOutOfRange, toBinary64(1, -401, false));
    try std.testing.expectError(Refusal.ScaleOutOfRange, toBinary64(0, 401, false));
}

test "overflow and underflow are refusals, never infinity or zero" {
    try std.testing.expect(toBinary64(1, 309, false) catch null == null);
    try std.testing.expect(toBinary64(1, -400, false) catch null == null);
    try expectExact(std.math.floatMax(f64), 17976931348623157, 292, false);
}

test "the bounds are the ones the public header publishes" {
    try std.testing.expectEqual(@as(i32, 400), bounds.scale_max);
    try std.testing.expectEqual(@as(i32, 17), bounds.digits_max);
}

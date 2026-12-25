//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bit-exact TFLite / gemmlowp fixed-point quantization math for freestanding
//! targets, retiring `gemmlowp` fixed-point headers with zero dynamic allocation.

const std = @import("std");
const tflite = @import("tflite.zig");

pub const QuantizedMultiplier = struct {
    multiplier: i32,
    shift: i32,
};

pub const QuantError = error{
    ScaleNotPositive,
    LengthMismatch,
};

/// Decompose a positive real multiplier into `(multiplier, shift)` matching
/// `tflite::QuantizeMultiplier` so `x * real_multiplier ~= MultiplyByQuantizedMultiplier(x, m, s)`.
pub fn quantizeMultiplier(double_multiplier: f64) QuantizedMultiplier {
    if (!std.math.isFinite(double_multiplier) or double_multiplier <= 0.0) {
        return .{ .multiplier = 0, .shift = 0 };
    }
    const parts = std.math.frexp(double_multiplier);
    const q = parts.significand;
    var shift: i32 = parts.exponent;

    const scaled = q * @as(f64, @floatFromInt(@as(i64, 1) << 31));
    var q_fixed: i64 = @intFromFloat(@round(scaled));
    if (q_fixed >= (@as(i64, 1) << 31)) {
        q_fixed >>= 1;
        shift += 1;
    }
    if (shift < -31) {
        shift = 0;
        q_fixed = 0;
    }
    return .{
        .multiplier = @intCast(q_fixed),
        .shift = shift,
    };
}

/// Bit-exact equivalent of `gemmlowp::SaturatingRoundingDoublingHighMul`.
pub fn saturatingRoundingDoublingHighMul(a: i32, b: i32) i32 {
    if (a == std.math.minInt(i32) and b == std.math.minInt(i32)) {
        return std.math.maxInt(i32);
    }
    const ab_64: i64 = @as(i64, a) * @as(i64, b);
    const nudge: i64 = if (ab_64 >= 0)
        (@as(i64, 1) << 30)
    else
        (1 - (@as(i64, 1) << 30));
    const high = @divTrunc(ab_64 + nudge, @as(i64, 1) << 31);
    return @intCast(high);
}

/// Bit-exact equivalent of `gemmlowp::RoundingDivideByPOT`.
pub fn roundingDivideByPOT(x: i32, exponent: u5) i32 {
    if (exponent == 0) return x;
    const mask_u: u32 = (@as(u32, 1) << exponent) - 1;
    const mask: i32 = @bitCast(mask_u);
    const remainder: i32 = x & mask;
    const threshold: i32 = @as(i32, @intCast(mask_u >> 1)) + @as(i32, if (x < 0) 1 else 0);
    return (x >> exponent) + @as(i32, if (remainder > threshold) 1 else 0);
}

/// Bit-exact equivalent of `tflite::MultiplyByQuantizedMultiplier`.
pub fn multiplyByQuantizedMultiplier(x: i32, quantized_multiplier: i32, shift: i32) i32 {
    if (shift <= -31) return 0;
    const left_shift: u5 = if (shift > 0) @intCast(@min(shift, 31)) else 0;
    const right_shift: u5 = if (shift < 0) @intCast(-shift) else 0;
    const shifted = x *% (@as(i32, 1) << left_shift);
    const prod = saturatingRoundingDoublingHighMul(shifted, quantized_multiplier);
    return roundingDivideByPOT(prod, right_shift);
}

/// Compute quantized `[min, max]` clamp bounds for a fused TFLite activation.
pub fn activationBounds(
    comptime T: type,
    activation: tflite.Activation,
    scale: f32,
    zero_point: i32,
) [2]i32 {
    const qmin: i32 = std.math.minInt(T);
    const qmax: i32 = std.math.maxInt(T);
    if (!std.math.isFinite(scale) or scale <= 0.0) return .{ qmin, qmax };

    const quantizeReal = struct {
        fn call(val: f32, s: f32, zp: i32, lo: i32, hi: i32) i32 {
            const raw = @round(val / s);
            if (!std.math.isFinite(raw)) return lo;
            const lo_f: f32 = @floatFromInt(std.math.minInt(i32));
            const hi_f: f32 = 2147483520.0;
            const qi: i32 = if (raw <= lo_f)
                std.math.minInt(i32)
            else if (raw >= hi_f)
                std.math.maxInt(i32)
            else
                @intFromFloat(raw);
            return std.math.clamp(qi +| zp, lo, hi);
        }
    }.call;

    return switch (activation) {
        .relu => .{ @max(qmin, quantizeReal(0.0, scale, zero_point, qmin, qmax)), qmax },
        .relu_n1_to_1 => .{
            @max(qmin, quantizeReal(-1.0, scale, zero_point, qmin, qmax)),
            @min(qmax, quantizeReal(1.0, scale, zero_point, qmin, qmax)),
        },
        .relu6 => .{
            @max(qmin, quantizeReal(0.0, scale, zero_point, qmin, qmax)),
            @min(qmax, quantizeReal(6.0, scale, zero_point, qmin, qmax)),
        },
        else => .{ qmin, qmax },
    };
}

/// Affine quantize `in` -> `out` (`q = clamp(round(x / scale) + zp, min, max)`).
pub fn quantizeSlice(
    comptime T: type,
    in: []const f32,
    out: []T,
    scale: f32,
    zero_point: i32,
) QuantError!void {
    if (in.len != out.len) return error.LengthMismatch;
    if (!std.math.isFinite(scale) or scale <= 0.0) return error.ScaleNotPositive;
    const qmin: i32 = std.math.minInt(T);
    const qmax: i32 = std.math.maxInt(T);
    for (in, out) |real, *dst| {
        const scaled = real / scale;
        const rounded = if (std.math.isNan(scaled)) 0.0 else if (scaled >= 0.0) scaled + 0.5 else scaled - 0.5;
        const capped = std.math.clamp(rounded, -1.0e6, 1.0e6);
        const whole: i32 = @intFromFloat(capped);
        dst.* = @intCast(std.math.clamp(whole +| zero_point, qmin, qmax));
    }
}

/// Affine dequantize `in` -> `out` (`x = scale * (q - zp)`).
pub fn dequantizeSlice(
    comptime T: type,
    in: []const T,
    out: []f32,
    scale: f32,
    zero_point: i32,
) QuantError!void {
    if (in.len != out.len) return error.LengthMismatch;
    for (in, out) |q, *dst| {
        const diff = @as(i32, q) -% zero_point;
        dst.* = scale * @as(f32, @floatFromInt(diff));
    }
}

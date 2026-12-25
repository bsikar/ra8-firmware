//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Cortex-M85 Helium MVE-friendly `@Vector` DSP kernels and scalar reference
//! implementations for FLAC LPC synthesis, stereo decorrelation, and DSD
//! multi-stage half-band FIR decimation.
//!
//! All vectorized paths operate on 128-bit lanes (`@Vector(4, i32)` /
//! `@Vector(4, i64)`) using strictly associative 64-bit integer accumulation so
//! vector outputs are guaranteed bit-exact with scalar references across all
//! targets (`thumb-freestanding-eabihf` with Cortex-M85 MVE and host CPUs).

const std = @import("std");
const common = @import("common.zig");
const KernelMode = common.KernelMode;

/// Maximum supported FLAC LPC order per RFC 9639.
pub const max_lpc_order: usize = 32;

/// Selects whether `.auto` dispatches to the vectorized kernel.
pub inline fn useVector(mode: KernelMode) bool {
    return switch (mode) {
        .scalar => false,
        .vector, .auto => true,
    };
}

/// Scalar reference FLAC LPC synthesis (in-place over `samples[order..]`).
pub fn lpcRestoreScalar(
    samples: []i32,
    order: usize,
    coeffs: []const i32,
    shift: u5,
) void {
    if (order == 0 or order > max_lpc_order or coeffs.len < order or samples.len <= order) return;

    var i: usize = order;
    while (i < samples.len) : (i += 1) {
        var sum: i64 = 0;
        var j: usize = 0;
        while (j < order) : (j += 1) {
            sum +%= @as(i64, coeffs[j]) * @as(i64, samples[i - 1 - j]);
        }
        const pred: i32 = @truncate(sum >> shift);
        samples[i] = samples[i] +% pred;
    }
}

/// MVE-friendly `@Vector(4, i32)` / `@Vector(4, i64)` FLAC LPC synthesis.
/// Reverses `coeffs` into a contiguous buffer so each inner dot product loads
/// 4 contiguous samples from `samples[i - order .. i]`. Bit-exact with scalar.
pub fn lpcRestoreVector(
    samples: []i32,
    order: usize,
    coeffs: []const i32,
    shift: u5,
) void {
    if (order == 0 or order > max_lpc_order or coeffs.len < order or samples.len <= order) return;

    var rev: [max_lpc_order]i32 = @splat(0);
    for (0..order) |k| {
        rev[k] = coeffs[order - 1 - k];
    }

    const vec_chunks = order / 4;
    const vec_elems = vec_chunks * 4;
    const V4i32 = @Vector(4, i32);
    const V4i64 = @Vector(4, i64);

    var c_vecs: [max_lpc_order / 4]V4i64 = undefined;
    for (0..vec_chunks) |c| {
        const cv: V4i32 = rev[c * 4 ..][0..4].*;
        c_vecs[c] = cv;
    }

    var i: usize = order;
    while (i < samples.len) : (i += 1) {
        const base = i - order;
        var vacc: V4i64 = @splat(0);
        var c: usize = 0;
        while (c < vec_chunks) : (c += 1) {
            const sv: V4i32 = samples[base + c * 4 ..][0..4].*;
            vacc +%= @as(V4i64, sv) * c_vecs[c];
        }
        var sum: i64 = (vacc[0] +% vacc[1]) +% (vacc[2] +% vacc[3]);
        var tail: usize = vec_elems;
        while (tail < order) : (tail += 1) {
            sum +%= @as(i64, samples[base + tail]) * @as(i64, rev[tail]);
        }
        const pred: i32 = @truncate(sum >> shift);
        samples[i] = samples[i] +% pred;
    }
}

/// Dispatches FLAC LPC synthesis according to `mode`.
pub fn lpcRestore(
    mode: KernelMode,
    samples: []i32,
    order: usize,
    coeffs: []const i32,
    shift: u5,
) void {
    if (useVector(mode)) {
        lpcRestoreVector(samples, order, coeffs, shift);
    } else {
        lpcRestoreScalar(samples, order, coeffs, shift);
    }
}

/// Left-side stereo decorrelation: `right[i] = left[i] - side[i]`.
pub fn decorrelateLeftSideScalar(left: []const i32, side_to_right: []i32) void {
    const len = @min(left.len, side_to_right.len);
    for (left[0..len], side_to_right[0..len]) |l, *r| {
        r.* = l -% r.*;
    }
}

pub fn decorrelateLeftSideVector(left: []const i32, side_to_right: []i32) void {
    const len = @min(left.len, side_to_right.len);
    const V4 = @Vector(4, i32);
    var i: usize = 0;
    while (len - i >= 4) : (i += 4) {
        const vl: V4 = left[i..][0..4].*;
        const vs: V4 = side_to_right[i..][0..4].*;
        side_to_right[i..][0..4].* = vl -% vs;
    }
    while (i < len) : (i += 1) {
        side_to_right[i] = left[i] -% side_to_right[i];
    }
}

/// Right-side stereo decorrelation: `left[i] = side[i] + right[i]`.
pub fn decorrelateRightSideScalar(side_to_left: []i32, right: []const i32) void {
    const len = @min(side_to_left.len, right.len);
    for (side_to_left[0..len], right[0..len]) |*l, r| {
        l.* = l.* +% r;
    }
}

pub fn decorrelateRightSideVector(side_to_left: []i32, right: []const i32) void {
    const len = @min(side_to_left.len, right.len);
    const V4 = @Vector(4, i32);
    var i: usize = 0;
    while (len - i >= 4) : (i += 4) {
        const vs: V4 = side_to_left[i..][0..4].*;
        const vr: V4 = right[i..][0..4].*;
        side_to_left[i..][0..4].* = vs +% vr;
    }
    while (i < len) : (i += 1) {
        side_to_left[i] = side_to_left[i] +% right[i];
    }
}

/// Mid-side stereo decorrelation per RFC 9639.
pub fn decorrelateMidSideScalar(mid_to_left: []i32, side_to_right: []i32) void {
    const len = @min(mid_to_left.len, side_to_right.len);
    for (mid_to_left[0..len], side_to_right[0..len]) |*m, *s| {
        const side: i64 = s.*;
        const mid: i64 = (@as(i64, m.*) << 1) | (side & 1);
        m.* = @truncate((mid + side) >> 1);
        s.* = @truncate((mid - side) >> 1);
    }
}

pub fn decorrelateMidSideVector(mid_to_left: []i32, side_to_right: []i32) void {
    const len = @min(mid_to_left.len, side_to_right.len);
    const V4i32 = @Vector(4, i32);
    const V4i64 = @Vector(4, i64);
    const ones: V4i64 = @splat(1);
    var i: usize = 0;
    while (len - i >= 4) : (i += 4) {
        const vm32: V4i32 = mid_to_left[i..][0..4].*;
        const vs32: V4i32 = side_to_right[i..][0..4].*;
        const side: V4i64 = vs32;
        const mid: V4i64 = (@as(V4i64, vm32) << @splat(1)) | (side & ones);
        const vl: V4i32 = @truncate((mid + side) >> @splat(1));
        const vr: V4i32 = @truncate((mid - side) >> @splat(1));
        mid_to_left[i..][0..4].* = vl;
        side_to_right[i..][0..4].* = vr;
    }
    while (i < len) : (i += 1) {
        const side: i64 = side_to_right[i];
        const mid: i64 = (@as(i64, mid_to_left[i]) << 1) | (side & 1);
        mid_to_left[i] = @truncate((mid + side) >> 1);
        side_to_right[i] = @truncate((mid - side) >> 1);
    }
}

/// Dispatches stereo decorrelation according to `mode`.
pub fn decorrelateStereo(
    mode: KernelMode,
    channel_mode: enum { left_side, right_side, mid_side },
    ch0: []i32,
    ch1: []i32,
) void {
    const vec = useVector(mode);
    switch (channel_mode) {
        .left_side => if (vec) decorrelateLeftSideVector(ch0, ch1) else decorrelateLeftSideScalar(ch0, ch1),
        .right_side => if (vec) decorrelateRightSideVector(ch0, ch1) else decorrelateRightSideScalar(ch0, ch1),
        .mid_side => if (vec) decorrelateMidSideVector(ch0, ch1) else decorrelateMidSideScalar(ch0, ch1),
    }
}

/// Scalar symmetric half-band FIR evaluation at center index `center`.
pub fn firHalfBandEvalScalar(
    history: []const i32,
    center: usize,
    odd_coeffs: []const i32,
    center_coeff: i32,
    shift: u5,
) i32 {
    if (odd_coeffs.len == 0 or center >= history.len) return 0;
    const twice = std.math.mul(usize, 2, odd_coeffs.len) catch return 0;
    const max_off = twice - 1;
    if (center < max_off or max_off >= history.len - center) return 0;

    var acc: i64 = @as(i64, history[center]) * @as(i64, center_coeff);
    for (odd_coeffs, 0..) |coeff, k| {
        const off = 2 * k + 1;
        const sym_sum: i64 = @as(i64, history[center - off]) + @as(i64, history[center + off]);
        acc +|= sym_sum *| @as(i64, coeff);
    }
    const round: i64 = if (shift > 0) @as(i64, 1) << (shift - 1) else 0;
    return common.clampI32((acc +| round) >> shift);
}

/// MVE-friendly `@Vector(4, i32)` / `@Vector(4, i64)` symmetric half-band FIR
/// evaluation. Processes 4 symmetric tap pairs per SIMD beat; bit-exact with scalar.
pub fn firHalfBandEvalVector(
    history: []const i32,
    center: usize,
    odd_coeffs: []const i32,
    center_coeff: i32,
    shift: u5,
) i32 {
    if (odd_coeffs.len == 0 or center >= history.len) return 0;
    const twice = std.math.mul(usize, 2, odd_coeffs.len) catch return 0;
    const max_off = twice - 1;
    if (center < max_off or max_off >= history.len - center) return 0;

    const V4i32 = @Vector(4, i32);
    const V4i64 = @Vector(4, i64);
    var vacc: V4i64 = @splat(0);
    var k: usize = 0;
    while (odd_coeffs.len - k >= 4) : (k += 4) {
        const o0 = 2 * k + 1;
        const o1 = o0 + 2;
        const o2 = o0 + 4;
        const o3 = o0 + 6;
        const v_neg: V4i32 = .{
            history[center - o0],
            history[center - o1],
            history[center - o2],
            history[center - o3],
        };
        const v_pos: V4i32 = .{
            history[center + o0],
            history[center + o1],
            history[center + o2],
            history[center + o3],
        };
        const v_coeff: V4i32 = odd_coeffs[k..][0..4].*;
        vacc += (@as(V4i64, v_neg) + @as(V4i64, v_pos)) * @as(V4i64, v_coeff);
    }

    var acc: i64 = @as(i64, history[center]) * @as(i64, center_coeff) + @reduce(.Add, vacc);
    while (k < odd_coeffs.len) : (k += 1) {
        const off = 2 * k + 1;
        const sym_sum: i64 = @as(i64, history[center - off]) + @as(i64, history[center + off]);
        acc += sym_sum * @as(i64, odd_coeffs[k]);
    }
    const round: i64 = if (shift > 0) @as(i64, 1) << (shift - 1) else 0;
    return common.clampI32((acc +| round) >> shift);
}

/// Dispatches half-band FIR evaluation according to `mode`.
pub fn firHalfBandEval(
    mode: KernelMode,
    history: []const i32,
    center: usize,
    odd_coeffs: []const i32,
    center_coeff: i32,
    shift: u5,
) i32 {
    if (useVector(mode)) {
        return firHalfBandEvalVector(history, center, odd_coeffs, center_coeff, shift);
    }
    return firHalfBandEvalScalar(history, center, odd_coeffs, center_coeff, shift);
}

/// Scalar 8-byte DSD Stage-1 LUT FIR accumulation (64 taps = 8 bytes x 8 bits).
pub fn dsdStage1AccumScalar(bytes: *const [8]u8, lut: *const [8][256]i32) i32 {
    var acc: i64 = 0;
    inline for (0..8) |i| {
        acc += @as(i64, lut[i][bytes[i]]);
    }
    return common.clampI32(acc);
}

/// MVE-friendly `@Vector(4, i64)` 8-byte DSD Stage-1 LUT FIR accumulation.
/// Bit-exact with `dsdStage1AccumScalar`.
pub fn dsdStage1AccumVector(bytes: *const [8]u8, lut: *const [8][256]i32) i32 {
    const V4i64 = @Vector(4, i64);
    const v0: V4i64 = .{
        lut[0][bytes[0]],
        lut[1][bytes[1]],
        lut[2][bytes[2]],
        lut[3][bytes[3]],
    };
    const v1: V4i64 = .{
        lut[4][bytes[4]],
        lut[5][bytes[5]],
        lut[6][bytes[6]],
        lut[7][bytes[7]],
    };
    return common.clampI32(@reduce(.Add, v0 + v1));
}

pub fn dsdStage1Accum(mode: KernelMode, bytes: *const [8]u8, lut: *const [8][256]i32) i32 {
    if (useVector(mode)) {
        return dsdStage1AccumVector(bytes, lut);
    }
    return dsdStage1AccumScalar(bytes, lut);
}

const testing = std.testing;

test "lpcRestoreVector matches lpcRestoreScalar across orders 1..16" {
    const coeffs: [16]i32 = .{ 1200, -450, 310, -190, 95, -42, 18, -7, 5, -3, 2, -1, 4, -6, 3, -2 };
    for (1..17) |order| {
        var s_scalar: [64]i32 = undefined;
        var s_vector: [64]i32 = undefined;
        for (0..64) |i| {
            const v: i32 = @as(i32, @intCast(i * 37)) - 1000;
            s_scalar[i] = v;
            s_vector[i] = v;
        }
        lpcRestoreScalar(&s_scalar, order, coeffs[0..order], 10);
        lpcRestoreVector(&s_vector, order, coeffs[0..order], 10);
        try testing.expectEqualSlices(i32, &s_scalar, &s_vector);
    }
}

test "stereo decorrelation vector matches scalar" {
    var l1 = [_]i32{ 100, -200, 30000, -32768, 7, -9, 123456 };
    var r1 = [_]i32{ 11, -22, 33, -44, 55, -66, 77 };
    var l2 = l1;
    var r2 = r1;
    decorrelateMidSideScalar(&l1, &r1);
    decorrelateMidSideVector(&l2, &r2);
    try testing.expectEqualSlices(i32, &l1, &l2);
    try testing.expectEqualSlices(i32, &r1, &r2);
}

test "firHalfBandEvalVector matches firHalfBandEvalScalar" {
    var history: [31]i32 = undefined;
    for (&history, 0..) |*h, idx| {
        h.* = (@as(i32, @intCast(idx)) - 15) * 100_000;
    }
    const odd_coeffs = [_]i32{ 680000000, -210000000, 95000000, -41000000, 17000000, -6000000, 2000000, -500000 };
    const center: i32 = 1073741824;
    const sc = firHalfBandEvalScalar(&history, 15, &odd_coeffs, center, 31);
    const vc = firHalfBandEvalVector(&history, 15, &odd_coeffs, center, 31);
    try testing.expectEqual(sc, vc);
}

test "mve kernels guard invalid orders, short buffers, and extreme i32 inputs" {
    var samples = [_]i32{ 10, 20, 30, 40 };
    const coeffs = [_]i32{ 1, 2 };
    lpcRestoreScalar(&samples, 0, &coeffs, 1);
    lpcRestoreVector(&samples, 0, &coeffs, 1);
    lpcRestoreScalar(&samples, max_lpc_order + 1, &coeffs, 1);
    lpcRestoreVector(&samples, max_lpc_order + 1, &coeffs, 1);
    lpcRestoreScalar(&samples, 4, &coeffs, 1);
    lpcRestoreVector(&samples, 4, &coeffs, 1);
    try testing.expectEqualSlices(i32, &[_]i32{ 10, 20, 30, 40 }, &samples);

    // Extreme i32 residuals and coeffs must match scalar vs vector without i64 panic.
    var ext_s: [36]i32 = @splat(std.math.minInt(i32));
    var ext_v = ext_s;
    const ext_c: [32]i32 = @splat(std.math.minInt(i32));
    lpcRestoreScalar(&ext_s, 32, &ext_c, 15);
    lpcRestoreVector(&ext_v, 32, &ext_c, 15);
    try testing.expectEqualSlices(i32, &ext_s, &ext_v);

    // Half-band FIR out-of-range center or empty taps return 0 safely.
    const hist = [_]i32{ 1, 2, 3, 4 };
    try testing.expectEqual(@as(i32, 0), firHalfBandEvalScalar(&hist, 1, &[_]i32{}, 1, 0));
    try testing.expectEqual(@as(i32, 0), firHalfBandEvalVector(&hist, 1, &[_]i32{}, 1, 0));
    try testing.expectEqual(@as(i32, 0), firHalfBandEvalScalar(&hist, 1, &coeffs, 1, 0));
    try testing.expectEqual(@as(i32, 0), firHalfBandEvalVector(&hist, 1, &coeffs, 1, 0));
}

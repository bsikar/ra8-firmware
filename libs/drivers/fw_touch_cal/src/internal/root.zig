//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure calibration math for `fw_touch_cal`: the weighted least-squares
//! affine fit (Fang & Chang, Analog Dialogue 41-08), the 3x3 Cramer solve it
//! rests on, the pixel mapping with its clip, and the 36-byte `'TCAL'` storage
//! codec. Nothing here touches an injected seam or a hardware header, so every
//! branch is reachable from a plain unit test.
//!
//! The arithmetic is deliberately `f32` end to end: the
//! Cortex-M85 has a hardware FPU, and a Q15.16 rewrite would cost two extra
//! multiplies per mapped pixel for worse conditioning on the normal equations.

const std = @import("std");

/// Target points the guided run paints (`k_ra8_touch_cal_n_targets`).
pub const n_targets: u8 = 5;
/// Fewest sample pairs that still pin a unique solve (`..._min_targets`).
pub const min_targets: u8 = 3;
/// Most sample pairs the fit accepts (`k_ra8_touch_cal_max_targets`).
pub const max_targets: u8 = 5;
/// Serialised blob size in bytes (`k_ra8_touch_cal_blob_size`).
pub const blob_size: usize = 36;
/// On-storage format version (`k_ra8_touch_cal_storage_version`).
pub const storage_version: u8 = 1;
/// Affine coefficients in a matrix, and floats in the serialised blob.
const n_coeffs: usize = 6;

/// Byte offsets inside the serialised blob (`fw_touch_cal_layout_t`).
const offset = struct {
    pub const magic: usize = 0;
    pub const version: usize = 4;
    pub const reserved: usize = 5;
    pub const coeffs: usize = 8;
    pub const crc32: usize = 32;
};

/// `'TCAL'`, the blob's leading magic word (`fw_touch_cal_magic_t`).
const magic = [4]u8{ 0x54, 0x43, 0x41, 0x4C };

/// Reserved bytes between the version and the coefficients; always zero.
const reserved_len: usize = 3;

/// IEEE 802.3 CRC-32 seed, shared with `fw_epd_cal`.
const crc_init: u32 = 0xFFFFFFFF;
/// Reversed IEEE 802.3 polynomial.
const crc_poly: u32 = 0xEDB88320;

/// Floor for `|det|` below which the normal equations count as singular.
///
/// A real 1024x600 panel produces `|det|` in the 1e8..1e10 range, so 1e-3
/// only trips on genuinely collinear targets rather than on a noisy user.
const min_det: f32 = 1.0e-3;

/// Round-to-nearest bias applied before truncating a mapped float to a pixel.
const round_bias: f32 = 0.5;

/// One integer coordinate pair (`fw_touch_cal_point_t`).
///
/// Components are `i32` so an intermediate that lands off-panel does not wrap
/// before the clip in `applyMatrix` gets to it.
pub const Point = extern struct {
    x: i32 = 0,
    y: i32 = 0,
};

/// 2-D affine transform `screen = [a b; d e] * raw + [c; f]`
/// (`fw_touch_cal_matrix_t`).
pub const Matrix = extern struct {
    a: f32 = 0,
    b: f32 = 0,
    c: f32 = 0,
    d: f32 = 0,
    e: f32 = 0,
    f: f32 = 0,
};

/// Why a fit was refused.
const ComputeError = error{
    /// `n` outside [`min_targets`, `max_targets`].
    SampleCountOutOfRange,
    /// `|det|` below `min_det`: the targets are collinear.
    SingularSystem,
};

/// Why a decode was refused.
const DecodeError = error{
    /// Fewer than `blob_size` bytes were offered.
    ShortBuffer,
    /// Magic, version or a reserved byte is wrong.
    BadHeader,
    /// Header intact, body damaged.
    CrcMismatch,
};

/// Why an encode was refused.
const EncodeError = error{
    /// Destination is smaller than `blob_size`.
    ShortBuffer,
};

/// Compute the IEEE 802.3 CRC-32 of a byte span.
///
/// Bit-banged reflected-polynomial form, so the module stays independent of
/// `ra8_crc` and carries no 1 KiB lookup table for a 32-byte checksum.
fn crc32(data: []const u8) u32 {
    var crc: u32 = crc_init;
    for (data) |byte| {
        crc ^= byte;
        var bit: u8 = 0;
        while (bit < 8) : (bit += 1) {
            const mask: u32 = @bitCast(-%@as(i32, @intCast(crc & 1)));
            crc = (crc >> 1) ^ (crc_poly & mask);
        }
    }
    return crc ^ crc_init;
}

/// Write a 32-bit word little-endian, because the blob's byte order is a
/// property of the record and not of the compiler that wrote it.
fn packLe32(dst: *[4]u8, value: u32) void {
    std.mem.writeInt(u32, dst, value, .little);
}

/// Read a little-endian 32-bit word back.
fn unpackLe32(src: *const [4]u8) u32 {
    return std.mem.readInt(u32, src, .little);
}

/// The eleven running sums that assemble the normal equations
/// (`internal_lsq_sums_t`).
const Sums = struct {
    sx: f32 = 0,
    sy: f32 = 0,
    sxx: f32 = 0,
    syy: f32 = 0,
    sxy: f32 = 0,
    su: f32 = 0,
    sv: f32 = 0,
    sxu: f32 = 0,
    syu: f32 = 0,
    sxv: f32 = 0,
    syv: f32 = 0,
};

/// Accumulate the least-squares sums over paired raw and screen samples.
///
/// The two slices are walked in lockstep, so the shorter of them bounds the
/// fit; callers hand over equal-length spans.
fn accumulateSums(raw: []const Point, screen: []const Point) Sums {
    var s: Sums = .{};
    const count = @min(raw.len, screen.len);
    var i: usize = 0;
    while (i < count) : (i += 1) {
        const xi: f32 = @floatFromInt(raw[i].x);
        const yi: f32 = @floatFromInt(raw[i].y);
        const ui: f32 = @floatFromInt(screen[i].x);
        const vi: f32 = @floatFromInt(screen[i].y);
        s.sx += xi;
        s.sy += yi;
        s.sxx += xi * xi;
        s.syy += yi * yi;
        s.sxy += xi * yi;
        s.su += ui;
        s.sv += vi;
        s.sxu += xi * ui;
        s.syu += yi * ui;
        s.sxv += xi * vi;
        s.syv += yi * vi;
    }
    return s;
}

/// Determinant of a row-major 3x3 matrix.
fn det3(a: [9]f32) f32 {
    return (a[0] * ((a[4] * a[8]) - (a[5] * a[7]))) -
        (a[1] * ((a[3] * a[8]) - (a[5] * a[6]))) +
        (a[2] * ((a[3] * a[7]) - (a[4] * a[6])));
}

/// Solve `A * x = b` by Cramer's rule, or report the system as singular.
///
/// `null` rather than an error, because the caller folds the outcome into its
/// own return path exactly as the C `ok` out-parameter did.
fn solve3(a: [9]f32, b: [3]f32) ?[3]f32 {
    const det = det3(a);
    const abs_det = if (det < 0) -det else det;
    if (abs_det < min_det) return null;

    const dx = (b[0] * ((a[4] * a[8]) - (a[5] * a[7]))) -
        (a[1] * ((b[1] * a[8]) - (a[5] * b[2]))) +
        (a[2] * ((b[1] * a[7]) - (a[4] * b[2])));

    const dy = (a[0] * ((b[1] * a[8]) - (a[5] * b[2]))) -
        (b[0] * ((a[3] * a[8]) - (a[5] * a[6]))) +
        (a[2] * ((a[3] * b[2]) - (b[1] * a[6])));

    const dz = (a[0] * ((a[4] * b[2]) - (b[1] * a[7]))) -
        (a[1] * ((a[3] * b[2]) - (b[1] * a[6]))) +
        (b[0] * ((a[3] * a[7]) - (a[4] * a[6])));

    return .{ dx / det, dy / det, dz / det };
}

/// Fit the affine transform that carries `raw` onto `screen`.
///
/// Both axes share one coefficient matrix and differ only in their right-hand
/// side, so the two solves are co-determined: either the shared determinant
/// clears `min_det` and both succeed, or neither does. That is why the
/// singular case is one check here rather than a compound decision, and it is
/// the same reasoning the C carried as an MC/DC deactivation note.
pub fn compute(raw: []const Point, screen: []const Point, n: u8) ComputeError!Matrix {
    if (n < min_targets or n > max_targets) return error.SampleCountOutOfRange;

    const count: usize = n;
    const s = accumulateSums(raw[0..count], screen[0..count]);
    const fn_count: f32 = @floatFromInt(n);
    const normal = [9]f32{
        s.sxx, s.sxy, s.sx,
        s.sxy, s.syy, s.sy,
        s.sx,  s.sy,  fn_count,
    };

    const sol_u = solve3(normal, .{ s.sxu, s.syu, s.su }) orelse return error.SingularSystem;
    const sol_v = solve3(normal, .{ s.sxv, s.syv, s.sv }) orelse return error.SingularSystem;

    return .{
        .a = sol_u[0],
        .b = sol_u[1],
        .c = sol_u[2],
        .d = sol_v[0],
        .e = sol_v[1],
        .f = sol_v[2],
    };
}

/// Clip `v` into `[lo, hi]` (`internal_clip32`).
fn clip32(v: i32, lo: i32, hi: i32) i32 {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

/// Round a mapped coordinate away from zero and land it in `i32`.
///
/// The saturating bounds are the one place this is stricter than the C, which
/// left an out-of-range conversion undefined. A raw sample wild enough to
/// overflow here is clipped to the panel edge immediately afterwards, so the
/// saturation is invisible to every caller and the panel never sees a value
/// conjured out of undefined behaviour.
fn roundToPixel(value: f32) i32 {
    const biased = if (value >= 0) value + round_bias else value - round_bias;
    if (!(biased > @as(f32, @floatFromInt(std.math.minInt(i32))))) return std.math.minInt(i32);
    if (!(biased < @as(f32, @floatFromInt(std.math.maxInt(i32))))) return std.math.maxInt(i32);
    return @intFromFloat(biased);
}

/// Map one raw controller sample through `matrix` and clip it to the panel.
///
/// The clip is load-bearing rather than defensive: a least-squares fit maps
/// slightly off-panel raw samples past the panel edge by construction.
pub fn applyMatrix(raw: Point, matrix: Matrix, screen_width: u16, screen_height: u16) Point {
    const xf: f32 = @floatFromInt(raw.x);
    const yf: f32 = @floatFromInt(raw.y);
    const u = (matrix.a * xf) + (matrix.b * yf) + matrix.c;
    const v = (matrix.d * xf) + (matrix.e * yf) + matrix.f;

    return .{
        .x = clip32(roundToPixel(u), 0, @as(i32, screen_width) - 1),
        .y = clip32(roundToPixel(v), 0, @as(i32, screen_height) - 1),
    };
}

/// The five on-screen targets the guided run paints, in visit order:
/// top-left, top-right, bottom-right, bottom-left, centre.
pub fn targetsFor(screen_width: u16, screen_height: u16, inset_px: u16) [n_targets]Point {
    const w: i32 = screen_width;
    const h: i32 = screen_height;
    const ins: i32 = inset_px;
    return .{
        .{ .x = ins, .y = ins },
        .{ .x = w - 1 - ins, .y = ins },
        .{ .x = w - 1 - ins, .y = h - 1 - ins },
        .{ .x = ins, .y = h - 1 - ins },
        .{ .x = @divTrunc(w, 2), .y = @divTrunc(h, 2) },
    };
}

/// Does `inset_px` leave room between opposing targets on both axes?
pub fn insetFits(screen_width: u16, screen_height: u16, inset_px: u16) bool {
    const margin_total: u32 = @as(u32, inset_px) * 2;
    return margin_total < @as(u32, screen_width) and margin_total < @as(u32, screen_height);
}

/// The six coefficients in serialisation order.
fn coeffsOf(matrix: Matrix) [n_coeffs]f32 {
    return .{ matrix.a, matrix.b, matrix.c, matrix.d, matrix.e, matrix.f };
}

/// Rebuild a matrix from six coefficients in serialisation order.
fn matrixFrom(coeffs: [n_coeffs]f32) Matrix {
    return .{
        .a = coeffs[0],
        .b = coeffs[1],
        .c = coeffs[2],
        .d = coeffs[3],
        .e = coeffs[4],
        .f = coeffs[5],
    };
}

/// Pack a matrix into the 36-byte `'TCAL'` blob, CRC trailer included.
pub fn serialize(matrix: Matrix, dst: []u8) EncodeError!void {
    if (dst.len < blob_size) return error.ShortBuffer;

    const blob = dst[0..blob_size];
    @memcpy(blob[offset.magic..][0..magic.len], &magic);
    blob[offset.version] = storage_version;
    @memset(blob[offset.reserved..][0..reserved_len], 0);

    const coeffs = coeffsOf(matrix);
    for (coeffs, 0..) |coeff, i| {
        packLe32(blob[offset.coeffs + (i * 4) ..][0..4], @bitCast(coeff));
    }

    packLe32(blob[offset.crc32..][0..4], crc32(blob[0..offset.crc32]));
}

/// Decode a `'TCAL'` blob, rejecting a bad header before a bad checksum.
pub fn deserialize(src: []const u8) DecodeError!Matrix {
    if (src.len < blob_size) return error.ShortBuffer;

    const blob = src[0..blob_size];
    if (!std.mem.eql(u8, blob[offset.magic..][0..magic.len], &magic)) return error.BadHeader;
    if (blob[offset.version] != storage_version) return error.BadHeader;
    for (blob[offset.reserved..][0..reserved_len]) |byte| {
        if (byte != 0) return error.BadHeader;
    }

    const want = unpackLe32(blob[offset.crc32..][0..4]);
    const have = crc32(blob[0..offset.crc32]);
    if (want != have) return error.CrcMismatch;

    var coeffs: [n_coeffs]f32 = @splat(0);
    for (&coeffs, 0..) |*coeff, i| {
        coeff.* = @bitCast(unpackLe32(blob[offset.coeffs + (i * 4) ..][0..4]));
    }
    return matrixFrom(coeffs);
}

comptime {
    if (@sizeOf(Point) != 8) @compileError("fw_touch_cal_point_t size");
    if (@offsetOf(Point, "y") != 4) @compileError("fw_touch_cal_point_t y offset");
    if (@sizeOf(Matrix) != 24) @compileError("fw_touch_cal_matrix_t size");
    if (@offsetOf(Matrix, "f") != 20) @compileError("fw_touch_cal_matrix_t f offset");
    if (offset.crc32 + 4 != blob_size) @compileError("k_ra8_touch_cal_blob_size");
    if (offset.coeffs + (n_coeffs * 4) != offset.crc32) @compileError("coefficient span");
}

/// Map a raw sample through a known-good synthetic ground-truth transform.
fn truthMap(raw: Point, m: Matrix) Point {
    const xf: f32 = @floatFromInt(raw.x);
    const yf: f32 = @floatFromInt(raw.y);
    const u = (m.a * xf) + (m.b * yf) + m.c;
    const v = (m.d * xf) + (m.e * yf) + m.f;
    return .{
        .x = @intFromFloat(u + round_bias),
        .y = @intFromFloat(v + round_bias),
    };
}

test "crc32 matches the IEEE 802.3 check vector" {
    try std.testing.expectEqual(@as(u32, 0xCBF43926), crc32("123456789"));
    try std.testing.expectEqual(@as(u32, 0), crc32(""));
}

test "crc32 changes when any single byte flips" {
    var data = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    const base = crc32(&data);
    for (&data) |*byte| {
        byte.* ^= 0xFF;
        try std.testing.expect(crc32(&data) != base);
        byte.* ^= 0xFF;
    }
    try std.testing.expectEqual(base, crc32(&data));
}

test "little-endian packers round-trip" {
    var buf: [4]u8 = @splat(0);
    packLe32(&buf, 0x12345678);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x78, 0x56, 0x34, 0x12 }, &buf);
    try std.testing.expectEqual(@as(u32, 0x12345678), unpackLe32(&buf));
}

test "accumulateSums totals every term" {
    const raw = [_]Point{ .{ .x = 1, .y = 2 }, .{ .x = 3, .y = 4 } };
    const screen = [_]Point{ .{ .x = 10, .y = 20 }, .{ .x = 30, .y = 40 } };
    const s = accumulateSums(&raw, &screen);
    try std.testing.expectEqual(@as(f32, 4), s.sx);
    try std.testing.expectEqual(@as(f32, 6), s.sy);
    try std.testing.expectEqual(@as(f32, 10), s.sxx);
    try std.testing.expectEqual(@as(f32, 20), s.syy);
    try std.testing.expectEqual(@as(f32, 14), s.sxy);
    try std.testing.expectEqual(@as(f32, 40), s.su);
    try std.testing.expectEqual(@as(f32, 60), s.sv);
    try std.testing.expectEqual(@as(f32, 100), s.sxu);
    try std.testing.expectEqual(@as(f32, 140), s.syu);
    try std.testing.expectEqual(@as(f32, 140), s.sxv);
    try std.testing.expectEqual(@as(f32, 200), s.syv);
}

test "accumulateSums is bounded by the shorter span" {
    const raw = [_]Point{ .{ .x = 1, .y = 1 }, .{ .x = 5, .y = 5 } };
    const screen = [_]Point{.{ .x = 2, .y = 2 }};
    const s = accumulateSums(&raw, &screen);
    try std.testing.expectEqual(@as(f32, 1), s.sx);
}

test "det3 of the identity is one" {
    const identity = [9]f32{ 1, 0, 0, 0, 1, 0, 0, 0, 1 };
    try std.testing.expectEqual(@as(f32, 1), det3(identity));
}

test "solve3 recovers a known solution" {
    const identity = [9]f32{ 1, 0, 0, 0, 1, 0, 0, 0, 1 };
    const solution = solve3(identity, .{ 3, -4, 5 }).?;
    try std.testing.expectEqual(@as(f32, 3), solution[0]);
    try std.testing.expectEqual(@as(f32, -4), solution[1]);
    try std.testing.expectEqual(@as(f32, 5), solution[2]);
}

test "solve3 refuses a singular system" {
    const singular = [9]f32{ 1, 2, 3, 2, 4, 6, 3, 6, 9 };
    try std.testing.expect(solve3(singular, .{ 1, 2, 3 }) == null);
}

test "solve3 refuses a determinant just under the floor and accepts one just over" {
    const under = [9]f32{ min_det * 0.5, 0, 0, 0, 1, 0, 0, 0, 1 };
    try std.testing.expect(solve3(under, .{ 1, 1, 1 }) == null);
    const over = [9]f32{ min_det * 2.0, 0, 0, 0, 1, 0, 0, 0, 1 };
    try std.testing.expect(solve3(over, .{ 1, 1, 1 }) != null);
}

test "solve3 handles a negative determinant" {
    const flipped = [9]f32{ 0, 1, 0, 1, 0, 0, 0, 0, 1 };
    try std.testing.expectEqual(@as(f32, -1), det3(flipped));
    try std.testing.expect(solve3(flipped, .{ 2, 3, 4 }) != null);
}

test "compute rejects a sample count outside the accepted range" {
    const pts: [6]Point = @splat(.{});
    try std.testing.expectError(error.SampleCountOutOfRange, compute(&pts, &pts, 2));
    try std.testing.expectError(error.SampleCountOutOfRange, compute(&pts, &pts, 6));
    try std.testing.expectError(error.SampleCountOutOfRange, compute(&pts, &pts, 0));
}

test "compute rejects collinear targets as singular" {
    const raw = [_]Point{ .{ .x = 0, .y = 0 }, .{ .x = 100, .y = 100 }, .{ .x = 200, .y = 200 } };
    const screen = [_]Point{ .{ .x = 0, .y = 0 }, .{ .x = 10, .y = 10 }, .{ .x = 20, .y = 20 } };
    try std.testing.expectError(error.SingularSystem, compute(&raw, &screen, 3));
}

test "compute recovers a three-point exact fit" {
    const truth: Matrix = .{ .a = 0.25, .b = 0, .c = -25, .d = 0, .e = 0.20, .f = -10 };
    const raw = [_]Point{
        .{ .x = 100, .y = 100 },
        .{ .x = 3900, .y = 100 },
        .{ .x = 2000, .y = 3900 },
    };
    var screen: [3]Point = @splat(.{});
    for (raw, 0..) |point, i| screen[i] = truthMap(point, truth);

    const fitted = try compute(&raw, &screen, 3);
    try std.testing.expectApproxEqAbs(truth.a, fitted.a, 1.0e-3);
    try std.testing.expectApproxEqAbs(truth.e, fitted.e, 1.0e-3);
    try std.testing.expectApproxEqAbs(truth.c, fitted.c, 1.0e-1);
    try std.testing.expectApproxEqAbs(truth.f, fitted.f, 1.0e-1);
}

test "compute recovers a five-point least-squares fit that round-trips" {
    const truth: Matrix = .{ .a = 0.25, .b = 0.005, .c = 10, .d = 0.005, .e = 0.14, .f = 20 };
    const raw = [_]Point{
        .{ .x = 100, .y = 100 },
        .{ .x = 3800, .y = 200 },
        .{ .x = 3700, .y = 3700 },
        .{ .x = 300, .y = 3650 },
        .{ .x = 2000, .y = 1800 },
    };
    var screen: [5]Point = @splat(.{});
    for (raw, 0..) |point, i| screen[i] = truthMap(point, truth);

    const fitted = try compute(&raw, &screen, 5);
    for (raw, 0..) |point, i| {
        const mapped = applyMatrix(point, fitted, 1024, 600);
        try std.testing.expect(@abs(mapped.x - screen[i].x) <= 5);
        try std.testing.expect(@abs(mapped.y - screen[i].y) <= 5);
    }
}

test "clip32 holds the bounds" {
    try std.testing.expectEqual(@as(i32, 0), clip32(-5, 0, 99));
    try std.testing.expectEqual(@as(i32, 99), clip32(1000, 0, 99));
    try std.testing.expectEqual(@as(i32, 42), clip32(42, 0, 99));
    try std.testing.expectEqual(@as(i32, 0), clip32(0, 0, 99));
    try std.testing.expectEqual(@as(i32, 99), clip32(99, 0, 99));
}

test "roundToPixel rounds away from zero" {
    try std.testing.expectEqual(@as(i32, 1), roundToPixel(0.5));
    try std.testing.expectEqual(@as(i32, 0), roundToPixel(0.49));
    try std.testing.expectEqual(@as(i32, -1), roundToPixel(-0.5));
    try std.testing.expectEqual(@as(i32, 0), roundToPixel(-0.49));
    try std.testing.expectEqual(@as(i32, 3), roundToPixel(2.6));
}

test "roundToPixel saturates rather than overflowing" {
    try std.testing.expectEqual(std.math.maxInt(i32), roundToPixel(1.0e30));
    try std.testing.expectEqual(std.math.minInt(i32), roundToPixel(-1.0e30));
}

test "applyMatrix clips an identity transform to the panel" {
    const identity: Matrix = .{ .a = 1, .b = 0, .c = 0, .d = 0, .e = 1, .f = 0 };
    const low = applyMatrix(.{ .x = -50, .y = -50 }, identity, 100, 100);
    try std.testing.expectEqual(@as(i32, 0), low.x);
    try std.testing.expectEqual(@as(i32, 0), low.y);
    const high = applyMatrix(.{ .x = 9999, .y = 9999 }, identity, 100, 100);
    try std.testing.expectEqual(@as(i32, 99), high.x);
    try std.testing.expectEqual(@as(i32, 99), high.y);
    const mid = applyMatrix(.{ .x = 42, .y = 7 }, identity, 100, 100);
    try std.testing.expectEqual(@as(i32, 42), mid.x);
    try std.testing.expectEqual(@as(i32, 7), mid.y);
}

test "applyMatrix carries the cross terms" {
    const skewed: Matrix = .{ .a = 1, .b = 2, .c = 3, .d = 4, .e = 5, .f = 6 };
    const mapped = applyMatrix(.{ .x = 10, .y = 20 }, skewed, 1000, 1000);
    try std.testing.expectEqual(@as(i32, 53), mapped.x);
    try std.testing.expectEqual(@as(i32, 146), mapped.y);
}

test "targetsFor paints the corners then the centre" {
    const targets = targetsFor(1024, 600, 32);
    try std.testing.expectEqual(@as(usize, 5), targets.len);
    try std.testing.expectEqual(Point{ .x = 32, .y = 32 }, targets[0]);
    try std.testing.expectEqual(Point{ .x = 991, .y = 32 }, targets[1]);
    try std.testing.expectEqual(Point{ .x = 991, .y = 567 }, targets[2]);
    try std.testing.expectEqual(Point{ .x = 32, .y = 567 }, targets[3]);
    try std.testing.expectEqual(Point{ .x = 512, .y = 300 }, targets[4]);
}

test "insetFits rejects an inset that collapses either axis" {
    try std.testing.expect(insetFits(200, 200, 10));
    try std.testing.expect(!insetFits(100, 100, 60));
    try std.testing.expect(!insetFits(200, 100, 60));
    try std.testing.expect(!insetFits(100, 200, 60));
    // Exactly half the panel leaves the two targets on top of each other.
    try std.testing.expect(!insetFits(100, 100, 50));
    try std.testing.expect(insetFits(100, 100, 49));
}

test "coefficient helpers round-trip a matrix" {
    const m: Matrix = .{ .a = 1, .b = 2, .c = 3, .d = 4, .e = 5, .f = 6 };
    const coeffs = coeffsOf(m);
    try std.testing.expectEqualSlices(f32, &[_]f32{ 1, 2, 3, 4, 5, 6 }, &coeffs);
    try std.testing.expectEqual(m, matrixFrom(coeffs));
}

test "serialize writes the documented header and a checked trailer" {
    const m: Matrix = .{ .a = 0.25, .b = 0.001, .c = 5.5, .d = -0.01, .e = 0.19, .f = -3.25 };
    var blob: [blob_size]u8 = @splat(0xAA);
    try serialize(m, &blob);

    try std.testing.expectEqualSlices(u8, "TCAL", blob[0..4]);
    try std.testing.expectEqual(storage_version, blob[4]);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0, 0, 0 }, blob[5..8]);
    const trailer = unpackLe32(blob[offset.crc32..][0..4]);
    try std.testing.expectEqual(crc32(blob[0..offset.crc32]), trailer);
}

test "serialize refuses a short destination" {
    var small: [blob_size - 1]u8 = @splat(0);
    try std.testing.expectError(error.ShortBuffer, serialize(.{}, &small));
}

test "serialize then deserialize is bit-identical" {
    const m: Matrix = .{ .a = 0.25, .b = 0.001, .c = 5.5, .d = -0.01, .e = 0.19, .f = -3.25 };
    var blob: [blob_size]u8 = @splat(0);
    try serialize(m, &blob);
    const decoded = try deserialize(&blob);
    try std.testing.expectEqual(m, decoded);
}

test "deserialize refuses a short source" {
    var small: [blob_size - 1]u8 = @splat(0);
    try std.testing.expectError(error.ShortBuffer, deserialize(&small));
}

test "deserialize rejects every magic byte independently" {
    var blob: [blob_size]u8 = @splat(0);
    try serialize(.{ .a = 1, .e = 1 }, &blob);
    for (0..magic.len) |i| {
        var bad = blob;
        bad[offset.magic + i] ^= 0xFF;
        try std.testing.expectError(error.BadHeader, deserialize(&bad));
    }
}

test "deserialize rejects a wrong version and every non-zero reserved byte" {
    var blob: [blob_size]u8 = @splat(0);
    try serialize(.{ .a = 1, .e = 1 }, &blob);

    var bad_version = blob;
    bad_version[offset.version] = storage_version + 1;
    try std.testing.expectError(error.BadHeader, deserialize(&bad_version));

    for (0..reserved_len) |i| {
        var bad = blob;
        bad[offset.reserved + i] = 0x42;
        try std.testing.expectError(error.BadHeader, deserialize(&bad));
    }
}

test "deserialize rejects a damaged coefficient as a CRC mismatch" {
    var blob: [blob_size]u8 = @splat(0);
    try serialize(.{ .a = 1, .e = 1 }, &blob);
    var bad = blob;
    bad[offset.coeffs] ^= 0xFF;
    try std.testing.expectError(error.CrcMismatch, deserialize(&bad));
}

test "a header check precedes the checksum check" {
    // A blob with both a bad magic and a bad CRC reports the header, because a
    // blank flash page must read as 'never provisioned' rather than 'corrupt'.
    var blob: [blob_size]u8 = @splat(0);
    try std.testing.expectError(error.BadHeader, deserialize(&blob));
}

test "a full calibration survives a storage round-trip" {
    const truth: Matrix = .{ .a = 0.25, .b = 0, .c = 0, .d = 0, .e = 0.20, .f = 0 };
    const targets = targetsFor(1024, 600, 32);
    var raw: [n_targets]Point = @splat(.{});
    for (targets, 0..) |target, i| {
        raw[i] = .{
            .x = @intFromFloat(@as(f32, @floatFromInt(target.x)) / truth.a),
            .y = @intFromFloat(@as(f32, @floatFromInt(target.y)) / truth.e),
        };
    }

    const fitted = try compute(&raw, &targets, n_targets);
    var blob: [blob_size]u8 = @splat(0);
    try serialize(fitted, &blob);
    const reloaded = try deserialize(&blob);

    for (raw, 0..) |point, i| {
        const mapped = applyMatrix(point, reloaded, 1024, 600);
        try std.testing.expect(@abs(mapped.x - targets[i].x) <= 5);
        try std.testing.expect(@abs(mapped.y - targets[i].y) <= 5);
    }
}

test "inline touch_cal det3 and solve3 handle diagonal and singular matrices" {
    const diag = [9]f32{ 2, 0, 0, 0, 4, 0, 0, 0, 5 };
    try std.testing.expectApproxEqAbs(@as(f32, 40.0), det3(diag), 1e-4);
    const sol = solve3(diag, .{ 6, 12, 25 }).?;
    try std.testing.expectApproxEqAbs(@as(f32, 3.0), sol[0], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 3.0), sol[1], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 5.0), sol[2], 1e-4);

    const singular = [9]f32{ 1, 2, 3, 2, 4, 6, 3, 6, 9 };
    try std.testing.expect(solve3(singular, .{ 1, 2, 3 }) == null);
}

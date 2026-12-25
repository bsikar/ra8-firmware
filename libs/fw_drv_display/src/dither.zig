//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap E-Ink 16-gray (`GC16`/`GLR16`) and 1-bit (`A2`/`DU`) dithering
//! engine routed through `lut.PanelLut`.
//!
//! Supported algorithms (all 100% pure integer, zero runtime float/libm):
//! - **Floyd-Steinberg** error diffusion (serpentine or raster, clamped accumulator)
//! - **Atkinson** error diffusion (crisp text and line art, 3-row scratch)
//! - **8×8 Bayer** ordered dither (zero-state, zero-latency panning/scrolling)
//! - **8×8 Blue-Noise** ordered dither (tileable void-and-cluster, low visual structure)

const std = @import("std");
const ed060khe = @import("ed060khe.zig");
const lut_mod = @import("lut.zig");

/// Maximum image width supported by `ErrorScratch` (matches `ED060KHE`).
pub const max_width: usize = ed060khe.width_px;
/// Padded error line width (`+4` for 2-pixel left/right Atkinson halo without branches).
const scratch_stride: usize = max_width + 4;

/// Dither algorithm selector.
pub const Algorithm = enum {
    floyd_steinberg_serpentine,
    floyd_steinberg_raster,
    atkinson_serpentine,
    atkinson_raster,
    bayer_8x8,
    blue_noise_8x8,
};

/// Output quantization depth (both write packed 4-bpp pixels `0..15` for `ed060khe`).
pub const OutputDepth = enum {
    /// Full 16-level grayscale (`0..15`).
    gray4_16,
    /// Binary black/white (`0` or `15`) for fast `A2`/`DU` refresh modes.
    binary_1bit,
};

/// Errors produced by `dither` routines.
pub const Error = error{
    WidthTooLarge,
    BufferTooSmall,
    ZeroDimensions,
};

/// Reusable zero-heap error-diffusion line buffers (3 rows for Atkinson, 2 for Floyd-Steinberg).
/// Caller may place this in static BSS/DTCM or stack (~6.4 KiB) to avoid heap allocation.
pub const ErrorScratch = struct {
    rows: [3][scratch_stride]i16 = @splat(@splat(0)),

    pub fn clear(self: *ErrorScratch, width: usize) void {
        const len = @min(width + 4, scratch_stride);
        for (&self.rows) |*r| {
            @memset(r[0..len], 0);
        }
    }
};

/// Classic 8×8 Bayer ordered threshold matrix (`0..63`).
pub const bayer_8x8: [64]u8 = .{
    0,  32, 8,  40, 2,  34, 10, 42,
    48, 16, 56, 24, 50, 18, 58, 26,
    12, 44, 4,  36, 14, 46, 6,  38,
    60, 28, 52, 20, 62, 30, 54, 22,
    3,  35, 11, 43, 1,  33, 9,  41,
    51, 19, 59, 27, 49, 17, 57, 25,
    15, 47, 7,  39, 13, 45, 5,  37,
    63, 31, 55, 23, 61, 29, 53, 21,
};

/// Tileable 8×8 blue-noise (void-and-cluster) threshold matrix (`0..63`, every value appears once).
pub const blue_noise_8x8: [64]u8 = .{
    34, 29, 17, 21, 30, 35, 12, 6,
    60, 46, 5,  40, 53, 2,  49, 19,
    23, 10, 32, 15, 27, 43, 25, 57,
    42, 55, 50, 62, 7,  16, 37, 0,
    14, 3,  20, 36, 47, 59, 51, 28,
    48, 38, 63, 11, 24, 31, 4,  44,
    26, 18, 8,  45, 54, 1,  39, 61,
    56, 52, 33, 22, 13, 41, 58, 9,
};

/// Packed 4-bpp output row stride in bytes (`ceil(width / 2)`).
pub fn packedStride(width: usize) usize {
    return (width + 1) / 2;
}

/// Dither an 8-bit grayscale image (`src_gray8`, `width × height`, stride `src_stride`)
/// through `panel_lut` into packed 4-bpp output (`dst_packed`, stride `dst_stride`).
pub fn ditherImage(
    algo: Algorithm,
    depth: OutputDepth,
    panel_lut: *const lut_mod.PanelLut,
    src_gray8: []const u8,
    src_stride: usize,
    dst_packed: []u8,
    dst_stride: usize,
    width: usize,
    height: usize,
    scratch: ?*ErrorScratch,
) Error!void {
    if (width == 0 or height == 0) return error.ZeroDimensions;
    if (width > max_width) return error.WidthTooLarge;
    if (src_stride < width or dst_stride < packedStride(width)) return error.BufferTooSmall;
    if (src_gray8.len < (height - 1) * src_stride + width) return error.BufferTooSmall;
    if (dst_packed.len < (height - 1) * dst_stride + packedStride(width)) return error.BufferTooSmall;

    switch (algo) {
        .bayer_8x8 => {
            var y: usize = 0;
            while (y < height) : (y += 1) {
                ditherRowOrdered(
                    &bayer_8x8,
                    depth,
                    panel_lut,
                    src_gray8[y * src_stride ..][0..width],
                    dst_packed[y * dst_stride ..][0..packedStride(width)],
                    y,
                );
            }
        },
        .blue_noise_8x8 => {
            var y: usize = 0;
            while (y < height) : (y += 1) {
                ditherRowOrdered(
                    &blue_noise_8x8,
                    depth,
                    panel_lut,
                    src_gray8[y * src_stride ..][0..width],
                    dst_packed[y * dst_stride ..][0..packedStride(width)],
                    y,
                );
            }
        },
        .floyd_steinberg_serpentine, .floyd_steinberg_raster => {
            var local_scratch: ErrorScratch = undefined;
            const sc = scratch orelse &local_scratch;
            sc.clear(width);
            const serpentine = (algo == .floyd_steinberg_serpentine);
            ditherFloydSteinberg(depth, panel_lut, src_gray8, src_stride, dst_packed, dst_stride, width, height, serpentine, sc);
        },
        .atkinson_serpentine, .atkinson_raster => {
            var local_scratch: ErrorScratch = undefined;
            const sc = scratch orelse &local_scratch;
            sc.clear(width);
            const serpentine = (algo == .atkinson_serpentine);
            ditherAtkinson(depth, panel_lut, src_gray8, src_stride, dst_packed, dst_stride, width, height, serpentine, sc);
        },
    }
}

/// Zero-state single-row ordered dither (Bayer or Blue-Noise) for low-latency scrolling.
pub fn ditherRowOrdered(
    matrix: *const [64]u8,
    depth: OutputDepth,
    panel_lut: *const lut_mod.PanelLut,
    src_row: []const u8,
    dst_packed_row: []u8,
    y: usize,
) void {
    @memset(dst_packed_row, 0);
    const row_base: usize = (y & 7) * 8;
    const black_lum: i32 = panel_lut.levels[0];
    const white_lum: i32 = panel_lut.levels[15];
    const range: i32 = @max(1, white_lum - black_lum);
    // Step width in 8-bit units (`range` for 1-bit, `range / 15` for 16-gray).
    const step: i32 = switch (depth) {
        .gray4_16 => @max(1, @divTrunc(range + 7, 15)),
        .binary_1bit => range,
    };

    for (src_row, 0..) |raw_px, x| {
        const cal_lum: i32 = panel_lut.mapLuminance(raw_px);
        const m_val: i32 = matrix[row_base + (x & 7)];
        // Centered perturbation in `[-step/2, +step/2]` using `(2*m - 63) / 128`.
        const offset: i32 = @divTrunc((2 * m_val - 63) * step, 128);
        const perturbed: u8 = clampU8(cal_lum + offset);
        const q = quantize(panel_lut, depth, perturbed);
        putPackedNibble(dst_packed_row, x, q);
    }
}

fn ditherFloydSteinberg(
    depth: OutputDepth,
    panel_lut: *const lut_mod.PanelLut,
    src_gray8: []const u8,
    src_stride: usize,
    dst_packed: []u8,
    dst_stride: usize,
    width: usize,
    height: usize,
    serpentine: bool,
    sc: *ErrorScratch,
) void {
    var cur_row: usize = 0;
    var next_row: usize = 1;
    const clear_len = width + 4;

    var y: usize = 0;
    while (y < height) : (y += 1) {
        const src_row = src_gray8[y * src_stride ..][0..width];
        const dst_row = dst_packed[y * dst_stride ..][0..packedStride(width)];
        @memset(dst_row, 0);
        @memset(sc.rows[next_row][0..clear_len], 0);

        const rtl = serpentine and ((y & 1) == 1);
        var step_i: usize = 0;
        while (step_i < width) : (step_i += 1) {
            const x: usize = if (rtl) (width - 1 - step_i) else step_i;
            const sx: usize = x + 2; // halo offset

            const base_lum: i32 = panel_lut.mapLuminance(src_row[x]);
            const accum: i32 = base_lum + @as(i32, sc.rows[cur_row][sx]);
            const clamped: u8 = clampU8(accum);
            const q = quantize(panel_lut, depth, clamped);
            putPackedNibble(dst_row, x, q);

            const quant_lum: i32 = panel_lut.levelLuminance(q);
            const err: i32 = std.math.clamp(accum - quant_lum, -255, 255);

            if (!rtl) {
                addClampedError(&sc.rows[cur_row][sx + 1], @divTrunc(err * 7, 16));
                addClampedError(&sc.rows[next_row][sx - 1], @divTrunc(err * 3, 16));
                addClampedError(&sc.rows[next_row][sx], @divTrunc(err * 5, 16));
                addClampedError(&sc.rows[next_row][sx + 1], @divTrunc(err, 16));
            } else {
                addClampedError(&sc.rows[cur_row][sx - 1], @divTrunc(err * 7, 16));
                addClampedError(&sc.rows[next_row][sx + 1], @divTrunc(err * 3, 16));
                addClampedError(&sc.rows[next_row][sx], @divTrunc(err * 5, 16));
                addClampedError(&sc.rows[next_row][sx - 1], @divTrunc(err, 16));
            }
        }

        const tmp = cur_row;
        cur_row = next_row;
        next_row = tmp;
    }
}

fn ditherAtkinson(
    depth: OutputDepth,
    panel_lut: *const lut_mod.PanelLut,
    src_gray8: []const u8,
    src_stride: usize,
    dst_packed: []u8,
    dst_stride: usize,
    width: usize,
    height: usize,
    serpentine: bool,
    sc: *ErrorScratch,
) void {
    var r0: usize = 0;
    var r1: usize = 1;
    var r2: usize = 2;
    const clear_len = width + 4;

    var y: usize = 0;
    while (y < height) : (y += 1) {
        const src_row = src_gray8[y * src_stride ..][0..width];
        const dst_row = dst_packed[y * dst_stride ..][0..packedStride(width)];
        @memset(dst_row, 0);

        const rtl = serpentine and ((y & 1) == 1);
        var step_i: usize = 0;
        while (step_i < width) : (step_i += 1) {
            const x: usize = if (rtl) (width - 1 - step_i) else step_i;
            const sx: usize = x + 2; // 2-px halo on both left & right for x±2

            const base_lum: i32 = panel_lut.mapLuminance(src_row[x]);
            const accum: i32 = base_lum + @as(i32, sc.rows[r0][sx]);
            const clamped: u8 = clampU8(accum);
            const q = quantize(panel_lut, depth, clamped);
            putPackedNibble(dst_row, x, q);

            const quant_lum: i32 = panel_lut.levelLuminance(q);
            const err: i32 = std.math.clamp(accum - quant_lum, -255, 255);
            const eighth: i32 = @divTrunc(err, 8);

            if (!rtl) {
                addClampedError(&sc.rows[r0][sx + 1], eighth);
                addClampedError(&sc.rows[r0][sx + 2], eighth);
            } else {
                addClampedError(&sc.rows[r0][sx - 1], eighth);
                addClampedError(&sc.rows[r0][sx - 2], eighth);
            }
            addClampedError(&sc.rows[r1][sx - 1], eighth);
            addClampedError(&sc.rows[r1][sx], eighth);
            addClampedError(&sc.rows[r1][sx + 1], eighth);
            addClampedError(&sc.rows[r2][sx], eighth);
        }

        // Rotate 3 rows and clear the recycled furthest row.
        const old_r0 = r0;
        r0 = r1;
        r1 = r2;
        r2 = old_r0;
        @memset(sc.rows[r2][0..clear_len], 0);
    }
}

fn quantize(panel_lut: *const lut_mod.PanelLut, depth: OutputDepth, y8: u8) u4 {
    return switch (depth) {
        .gray4_16 => panel_lut.quantizeGray4(y8),
        .binary_1bit => panel_lut.quantizeBinary(y8),
    };
}

fn clampU8(v: i32) u8 {
    if (v <= 0) return 0;
    if (v >= 255) return 255;
    return @intCast(v);
}

fn addClampedError(slot: *i16, delta: i32) void {
    const sum: i32 = @as(i32, slot.*) + delta;
    slot.* = @intCast(std.math.clamp(sum, -512, 512));
}

fn putPackedNibble(dst_row: []u8, x: usize, gray4: u4) void {
    const idx = x >> 1;
    if ((x & 1) == 0) {
        dst_row[idx] = (dst_row[idx] & 0x0F) | (@as(u8, gray4) << 4);
    } else {
        dst_row[idx] = (dst_row[idx] & 0xF0) | @as(u8, gray4);
    }
}

fn getPackedNibble(row: []const u8, x: usize) u4 {
    const b = row[x >> 1];
    return if ((x & 1) == 0) @truncate(b >> 4) else @truncate(b & 0x0F);
}

test "bayer and blue-noise 8x8 matrices are exact permutations of 0..63" {
    for ([_]*const [64]u8{ &bayer_8x8, &blue_noise_8x8 }) |mat| {
        var seen: [64]bool = @splat(false);
        for (mat.*) |v| {
            try std.testing.expect(v < 64);
            try std.testing.expect(!seen[v]);
            seen[v] = true;
        }
    }
}

test "dither algorithms preserve mid-gray tone and avoid overflow on extreme inputs" {
    const cal = lut_mod.PanelCalibration.defaultLinear();
    const panel_lut = cal.resolveAtTemp(22);

    const w: usize = 32;
    const h: usize = 32;
    const stride = comptime packedStride(w);
    var src: [w * h]u8 = @splat(128);
    var dst: [h * stride]u8 = undefined;
    var scratch = ErrorScratch{};

    const algos = [_]Algorithm{
        .floyd_steinberg_serpentine,
        .floyd_steinberg_raster,
        .atkinson_serpentine,
        .bayer_8x8,
        .blue_noise_8x8,
    };

    for (algos) |algo| {
        // 1-bit binary mode must preserve ~50% luminance on uniform 128 gray.
        try ditherImage(algo, .binary_1bit, &panel_lut, &src, w, &dst, stride, w, h, &scratch);
        var white_count: usize = 0;
        for (0..h) |y| {
            for (0..w) |x| {
                const px = getPackedNibble(dst[y * stride ..][0..stride], x);
                try std.testing.expect(px == 0 or px == 15);
                if (px == 15) white_count += 1;
            }
        }
        // Expect 40%..60% white coverage on 128/255 mid-gray.
        try std.testing.expect(white_count >= 400 and white_count <= 624);

        // 16-gray mode must preserve mean gray level near 7.5 (sum around 7680).
        try ditherImage(algo, .gray4_16, &panel_lut, &src, w, &dst, stride, w, h, &scratch);
        var sum: usize = 0;
        for (0..h) |y| {
            for (0..w) |x| {
                sum += getPackedNibble(dst[y * stride ..][0..stride], x);
            }
        }
        try std.testing.expect(sum >= 7200 and sum <= 8200);
    }

    // Extreme alternating 0/255 checkerboard stress test -> zero overflow across all algorithms.
    for (0..h) |y| {
        for (0..w) |x| {
            src[y * w + x] = if (((x + y) & 1) == 0) 0 else 255;
        }
    }
    for (algos) |algo| {
        try ditherImage(algo, .gray4_16, &panel_lut, &src, w, &dst, stride, w, h, &scratch);
    }
}

test "dither serpentine differs from raster and matches deterministic golden checksums" {
    const cal = try lut_mod.PanelCalibration.fromParams(0x42, .{
        .gamma_permille = 1600,
        .contrast_permille = 1100,
        .black_point = 4,
        .white_point = 250,
        .temp_contrast_slope_per_10c = -10,
    });
    const panel_lut = cal.resolveAtTemp(25);

    const w: usize = 24;
    const h: usize = 16;
    const stride = comptime packedStride(w);
    var src: [w * h]u8 = undefined;
    for (0..h) |y| {
        for (0..w) |x| {
            src[y * w + x] = @intCast(((x * 11 + y * 13) * 255) / ((w - 1) * 11 + (h - 1) * 13));
        }
    }

    var dst_serp: [h * stride]u8 = undefined;
    var dst_rast: [h * stride]u8 = undefined;
    var dst_atk: [h * stride]u8 = undefined;
    var dst_bayer: [h * stride]u8 = undefined;
    var dst_blue: [h * stride]u8 = undefined;
    var scratch = ErrorScratch{};

    try ditherImage(.floyd_steinberg_serpentine, .gray4_16, &panel_lut, &src, w, &dst_serp, stride, w, h, &scratch);
    try ditherImage(.floyd_steinberg_raster, .gray4_16, &panel_lut, &src, w, &dst_rast, stride, w, h, &scratch);
    try ditherImage(.atkinson_serpentine, .binary_1bit, &panel_lut, &src, w, &dst_atk, stride, w, h, &scratch);
    try ditherImage(.bayer_8x8, .gray4_16, &panel_lut, &src, w, &dst_bayer, stride, w, h, &scratch);
    try ditherImage(.blue_noise_8x8, .gray4_16, &panel_lut, &src, w, &dst_blue, stride, w, h, &scratch);

    // Serpentine and raster diffusion produce distinct error patterns.
    try std.testing.expect(!std.mem.eql(u8, &dst_serp, &dst_rast));

    // Exact golden CRC-32 regression anchors across all five dithering paths.
    try std.testing.expectEqual(@as(u32, 0x060F_E68A), lut_mod.crc32(&dst_serp));
    try std.testing.expectEqual(@as(u32, 0x13F9_F7EB), lut_mod.crc32(&dst_rast));
    try std.testing.expectEqual(@as(u32, 0x2A26_CFA8), lut_mod.crc32(&dst_atk));
    try std.testing.expectEqual(@as(u32, 0x6DD3_A140), lut_mod.crc32(&dst_bayer));
    try std.testing.expectEqual(@as(u32, 0x534A_43BB), lut_mod.crc32(&dst_blue));

    // Dimension / buffer guard checks.
    try std.testing.expectError(error.ZeroDimensions, ditherImage(.bayer_8x8, .gray4_16, &panel_lut, &src, w, &dst_blue, stride, 0, h, null));
    try std.testing.expectError(error.WidthTooLarge, ditherImage(.bayer_8x8, .gray4_16, &panel_lut, &src, max_width + 1, &dst_blue, stride, max_width + 1, 1, null));
    try std.testing.expectError(error.BufferTooSmall, ditherImage(.bayer_8x8, .gray4_16, &panel_lut, &src, w, dst_blue[0..4], stride, w, h, null));
}

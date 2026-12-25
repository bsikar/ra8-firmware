//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap software ISP for `IMX708` raw 8-bit Bayer frames targeting
//! freestanding Cortex-M85 and the `ED060KHE` 16-gray E-Ink viewfinder.
//!
//! Features:
//! - RGGB / BGGR / GBRG / GRBG Bayer demosaic:
//!   - Fast 2×2 preview bin (half-res RGB888 or luma for 8 Hz `A2`/`DU` viewfinder)
//!   - Full-resolution bilinear demosaic (RGB888 or luma) with integer white balance
//! - 3×3 unsharp-mask luminance sharpening filter (zero heap, border-safe)
//! - 16-gray tone-mapping curve outputting packed 4-bpp (`0..15`, MSB-first)
//!   directly compatible with `fw_drv_display` (`blit.Surface` & `ed060khe`)

const std = @import("std");

/// Raw Bayer CFA 2×2 phase layout.
pub const BayerPattern = enum(u2) {
    rggb = 0,
    bggr = 1,
    gbrg = 2,
    grbg = 3,
};

/// 24-bit RGB pixel.
pub const Rgb = struct {
    r: u8,
    g: u8,
    b: u8,
};

/// Integer Q8.8 white-balance channel gains (`256 = 1.0x`).
pub const WbGains = struct {
    r_q8: u16 = 256,
    g_q8: u16 = 256,
    b_q8: u16 = 256,
};

/// Parametric 16-gray E-Ink tone-mapping configuration (pure integer, zero `libm`).
pub const ToneConfig = struct {
    /// Black-point input crush floor (`0..127`).
    black_point: u8 = 8,
    /// White-point input clip ceiling (`128..255`).
    white_point: u8 = 248,
    /// Contrast multiplier around midpoint 128 in permille (`500..2000`, `1000 = 1.0x`).
    contrast_permille: u16 = 1150,
    /// S-curve strength (`0..255`, `0 = linear`, `64 = mild E-Ink punch`).
    s_curve_strength: u8 = 48,
};

/// Materialized 256-entry luminance tone-mapping lookup table.
pub const ToneCurve = struct {
    lut: [256]u8,

    /// Build a monotonic tone-mapping LUT from `ToneConfig`.
    pub fn init(cfg: ToneConfig) Error!ToneCurve {
        if (cfg.black_point >= cfg.white_point) return error.InvalidConfig;
        if (cfg.contrast_permille < 500 or cfg.contrast_permille > 2000) return error.InvalidConfig;

        var table: [256]u8 = undefined;
        const span: i32 = @as(i32, cfg.white_point) - @as(i32, cfg.black_point);

        for (0..256) |i| {
            const x: i32 = @intCast(i);
            // Stretch [black_point..white_point] -> [0..255].
            const stretched: i32 = if (x <= cfg.black_point)
                0
            else if (x >= cfg.white_point)
                255
            else
                @divTrunc((x - @as(i32, cfg.black_point)) * 255 + @divTrunc(span, 2), span);

            // Apply contrast around 128.
            const centered: i32 = stretched - 128;
            var contrasted: i32 = 128 + @divTrunc(centered * @as(i32, cfg.contrast_permille), 1000);
            contrasted = std.math.clamp(contrasted, 0, 255);

            // Smooth integer S-curve: `3*t^2 - 2*t^3` blended by `s_curve_strength / 255`.
            if (cfg.s_curve_strength > 0) {
                const t: i64 = contrasted; // 0..255
                const smoothstep: i64 = @divTrunc((3 * 255 * t * t - 2 * t * t * t) + (255 * 255 / 2), 255 * 255);
                const w: i64 = cfg.s_curve_strength;
                contrasted = @intCast(std.math.clamp(
                    @divTrunc(contrasted * (255 - w) + smoothstep * w + 127, 255),
                    0,
                    255,
                ));
            }
            table[i] = @intCast(contrasted);
        }

        // Guarantee monotonic non-decreasing curve against rounding edges.
        var k: usize = 1;
        while (k < 256) : (k += 1) {
            if (table[k] < table[k - 1]) table[k] = table[k - 1];
        }
        return .{ .lut = table };
    }

    /// Return identity linear tone curve.
    pub fn identity() ToneCurve {
        var table: [256]u8 = undefined;
        for (0..256) |i| table[i] = @intCast(i);
        return .{ .lut = table };
    }

    pub fn map8(self: *const ToneCurve, y: u8) u8 {
        return self.lut[y];
    }

    /// Quantize 8-bit luma through curve to 4-bit E-Ink gray (`0..15`).
    pub fn mapGray4(self: *const ToneCurve, y: u8) u4 {
        const mapped: u16 = self.lut[y];
        return @intCast((mapped * 15 + 127) / 255);
    }

    pub fn isMonotonic(self: *const ToneCurve) bool {
        var i: usize = 1;
        while (i < 256) : (i += 1) {
            if (self.lut[i] < self.lut[i - 1]) return false;
        }
        return true;
    }
};

/// Errors produced by ISP routines.
pub const Error = error{
    InvalidDimensions,
    BufferTooSmall,
    InvalidConfig,
};

/// Packed 4-bpp row stride in bytes (`ceil(width / 2)`), matching `fw_drv_display`.
pub fn packedGray4Stride(width: u16) usize {
    return (@as(usize, width) + 1) / 2;
}

/// Pure-integer BT.601 RGB888 -> 8-bit luminance conversion.
pub fn rgbToLuma(r: u8, g: u8, b: u8) u8 {
    const y: u32 = (@as(u32, r) * 77 + @as(u32, g) * 150 + @as(u32, b) * 29 + 128) >> 8;
    return @intCast(@min(y, 255));
}

/// Fast 2×2 binned Bayer demosaic to half-resolution RGB888 (`(width/2) × (height/2)`).
/// Ideal for low-latency 8 Hz E-Ink viewfinder preview.
pub fn demosaicPreview2x2Rgb(
    bayer: []const u8,
    width: u16,
    height: u16,
    bayer_stride: usize,
    pattern: BayerPattern,
    wb: WbGains,
    dst_rgb: []u8,
    dst_rgb_stride: usize,
) Error!void {
    if (width < 2 or height < 2 or (width & 1) != 0 or (height & 1) != 0) return error.InvalidDimensions;
    if (bayer_stride < width) return error.BufferTooSmall;
    if (bayer.len < (@as(usize, height) - 1) * bayer_stride + width) return error.BufferTooSmall;

    const out_w: usize = width / 2;
    const out_h: usize = height / 2;
    if (dst_rgb_stride < out_w * 3) return error.BufferTooSmall;
    if (dst_rgb.len < (out_h - 1) * dst_rgb_stride + out_w * 3) return error.BufferTooSmall;

    var oy: usize = 0;
    while (oy < out_h) : (oy += 1) {
        const row0 = bayer[(oy * 2) * bayer_stride ..];
        const row1 = bayer[(oy * 2 + 1) * bayer_stride ..];
        const dst_row = dst_rgb[oy * dst_rgb_stride ..];
        var ox: usize = 0;
        while (ox < out_w) : (ox += 1) {
            const p00 = row0[ox * 2];
            const p01 = row0[ox * 2 + 1];
            const p10 = row1[ox * 2];
            const p11 = row1[ox * 2 + 1];
            const rgb = decodeQuad(p00, p01, p10, p11, pattern, wb);
            dst_row[ox * 3 + 0] = rgb.r;
            dst_row[ox * 3 + 1] = rgb.g;
            dst_row[ox * 3 + 2] = rgb.b;
        }
    }
}

/// Fast 2×2 binned Bayer demosaic directly to half-resolution 8-bit luminance.
pub fn demosaicPreview2x2Luma(
    bayer: []const u8,
    width: u16,
    height: u16,
    bayer_stride: usize,
    pattern: BayerPattern,
    wb: WbGains,
    dst_luma: []u8,
    dst_stride: usize,
) Error!void {
    if (width < 2 or height < 2 or (width & 1) != 0 or (height & 1) != 0) return error.InvalidDimensions;
    if (bayer_stride < width) return error.BufferTooSmall;
    if (bayer.len < (@as(usize, height) - 1) * bayer_stride + width) return error.BufferTooSmall;

    const out_w: usize = width / 2;
    const out_h: usize = height / 2;
    if (dst_stride < out_w) return error.BufferTooSmall;
    if (dst_luma.len < (out_h - 1) * dst_stride + out_w) return error.BufferTooSmall;

    var oy: usize = 0;
    while (oy < out_h) : (oy += 1) {
        const row0 = bayer[(oy * 2) * bayer_stride ..];
        const row1 = bayer[(oy * 2 + 1) * bayer_stride ..];
        const dst_row = dst_luma[oy * dst_stride ..];
        var ox: usize = 0;
        while (ox < out_w) : (ox += 1) {
            const rgb = decodeQuad(
                row0[ox * 2],
                row0[ox * 2 + 1],
                row1[ox * 2],
                row1[ox * 2 + 1],
                pattern,
                wb,
            );
            dst_row[ox] = rgbToLuma(rgb.r, rgb.g, rgb.b);
        }
    }
}

/// Full-resolution 3×3 bilinear Bayer demosaic to RGB888 (`width × height`).
pub fn demosaicBilinearRgb(
    bayer: []const u8,
    width: u16,
    height: u16,
    bayer_stride: usize,
    pattern: BayerPattern,
    wb: WbGains,
    dst_rgb: []u8,
    dst_rgb_stride: usize,
) Error!void {
    if (width < 2 or height < 2) return error.InvalidDimensions;
    if (bayer_stride < width or dst_rgb_stride < @as(usize, width) * 3) return error.BufferTooSmall;
    if (bayer.len < (@as(usize, height) - 1) * bayer_stride + width) return error.BufferTooSmall;
    if (dst_rgb.len < (@as(usize, height) - 1) * dst_rgb_stride + @as(usize, width) * 3) return error.BufferTooSmall;

    var y: usize = 0;
    while (y < height) : (y += 1) {
        const dst_row = dst_rgb[y * dst_rgb_stride ..];
        var x: usize = 0;
        while (x < width) : (x += 1) {
            const rgb = bilinearPixel(bayer, width, height, bayer_stride, x, y, pattern, wb);
            dst_row[x * 3 + 0] = rgb.r;
            dst_row[x * 3 + 1] = rgb.g;
            dst_row[x * 3 + 2] = rgb.b;
        }
    }
}

/// 3×3 unsharp-mask luminance sharpen (`strength_q4`: `0 = copy`, `8 = crisp`, `16 = strong`).
/// Writes to a separate destination buffer (zero heap, border-clamped).
pub fn sharpenLuma3x3(
    src_luma: []const u8,
    width: u16,
    height: u16,
    src_stride: usize,
    dst_luma: []u8,
    dst_stride: usize,
    strength_q4: u8,
) Error!void {
    if (width == 0 or height == 0) return error.InvalidDimensions;
    if (src_stride < width or dst_stride < width) return error.BufferTooSmall;
    if (src_luma.len < (@as(usize, height) - 1) * src_stride + width) return error.BufferTooSmall;
    if (dst_luma.len < (@as(usize, height) - 1) * dst_stride + width) return error.BufferTooSmall;

    var y: usize = 0;
    while (y < height) : (y += 1) {
        const y_up: usize = if (y == 0) 0 else y - 1;
        const y_dn: usize = if (y + 1 < height) y + 1 else height - 1;
        const row_up = src_luma[y_up * src_stride ..];
        const row_mid = src_luma[y * src_stride ..];
        const row_dn = src_luma[y_dn * src_stride ..];
        const out_row = dst_luma[y * dst_stride ..];

        var x: usize = 0;
        while (x < width) : (x += 1) {
            const c: i32 = row_mid[x];
            if (strength_q4 == 0) {
                out_row[x] = @intCast(c);
                continue;
            }
            const x_l: usize = if (x == 0) 0 else x - 1;
            const x_r: usize = if (x + 1 < width) x + 1 else width - 1;
            const lap: i32 = (4 * c) -
                @as(i32, row_up[x]) -
                @as(i32, row_dn[x]) -
                @as(i32, row_mid[x_l]) -
                @as(i32, row_mid[x_r]);
            const sharpened: i32 = c + @divTrunc(lap * @as(i32, strength_q4), 16);
            out_row[x] = @intCast(std.math.clamp(sharpened, 0, 255));
        }
    }
}

/// Apply 16-gray `ToneCurve` to 8-bit luma and pack directly into 4-bpp (`0..15`, MSB-first)
/// compatible with `fw_drv_display` (`blit.Surface` & `ed060khe`).
pub fn toneMapToGray4Packed(
    src_luma: []const u8,
    width: u16,
    height: u16,
    src_stride: usize,
    curve: *const ToneCurve,
    dst_packed: []u8,
    dst_stride: usize,
) Error!void {
    if (width == 0 or height == 0) return error.InvalidDimensions;
    const min_dst_stride = packedGray4Stride(width);
    if (src_stride < width or dst_stride < min_dst_stride) return error.BufferTooSmall;
    if (src_luma.len < (@as(usize, height) - 1) * src_stride + width) return error.BufferTooSmall;
    if (dst_packed.len < (@as(usize, height) - 1) * dst_stride + min_dst_stride) return error.BufferTooSmall;

    var y: usize = 0;
    while (y < height) : (y += 1) {
        const srow = src_luma[y * src_stride ..][0..width];
        const drow = dst_packed[y * dst_stride ..][0..min_dst_stride];
        @memset(drow, 0);

        var x: usize = 0;
        while (x < width) : (x += 1) {
            const g4: u4 = curve.mapGray4(srow[x]);
            const bi = x >> 1;
            if ((x & 1) == 0) {
                drow[bi] = (drow[bi] & 0x0F) | (@as(u8, g4) << 4);
            } else {
                drow[bi] = (drow[bi] & 0xF0) | @as(u8, g4);
            }
        }
    }
}

/// End-to-end zero-heap E-Ink viewfinder helper:
/// 2×2 Bayer preview bin -> optional 3×3 sharpen -> 16-gray tone-map -> packed 4-bpp.
/// Caller provides two temporary `(width/2) × (height/2)` scratch buffers when `sharpen_q4 > 0`
/// (or a single scratch buffer when `sharpen_q4 == 0`).
pub fn bayerToEinkPreview4bpp(
    bayer: []const u8,
    width: u16,
    height: u16,
    bayer_stride: usize,
    pattern: BayerPattern,
    wb: WbGains,
    sharpen_q4: u8,
    curve: *const ToneCurve,
    luma_scratch_a: []u8,
    luma_scratch_b: ?[]u8,
    dst_packed: []u8,
    dst_stride: usize,
) Error!void {
    if (width < 2 or height < 2 or (width & 1) != 0 or (height & 1) != 0) return error.InvalidDimensions;
    const pw: u16 = width / 2;
    const ph: u16 = height / 2;

    try demosaicPreview2x2Luma(bayer, width, height, bayer_stride, pattern, wb, luma_scratch_a, pw);

    const final_luma: []const u8 = if (sharpen_q4 > 0) blk: {
        const scratch_b = luma_scratch_b orelse return error.BufferTooSmall;
        try sharpenLuma3x3(luma_scratch_a, pw, ph, pw, scratch_b, pw, sharpen_q4);
        break :blk scratch_b;
    } else luma_scratch_a;

    try toneMapToGray4Packed(final_luma, pw, ph, pw, curve, dst_packed, dst_stride);
}

fn applyWb(val: u8, gain_q8: u16) u8 {
    const scaled: u32 = (@as(u32, val) * @as(u32, gain_q8) + 128) >> 8;
    return @intCast(@min(scaled, 255));
}

fn decodeQuad(p00: u8, p01: u8, p10: u8, p11: u8, pattern: BayerPattern, wb: WbGains) Rgb {
    var r: u8 = 0;
    var g: u8 = 0;
    var b: u8 = 0;
    switch (pattern) {
        .rggb => {
            r = p00;
            g = @intCast((@as(u16, p01) + @as(u16, p10) + 1) >> 1);
            b = p11;
        },
        .bggr => {
            b = p00;
            g = @intCast((@as(u16, p01) + @as(u16, p10) + 1) >> 1);
            r = p11;
        },
        .gbrg => {
            g = @intCast((@as(u16, p00) + @as(u16, p11) + 1) >> 1);
            b = p01;
            r = p10;
        },
        .grbg => {
            g = @intCast((@as(u16, p00) + @as(u16, p11) + 1) >> 1);
            r = p01;
            b = p10;
        },
    }
    return .{
        .r = applyWb(r, wb.r_q8),
        .g = applyWb(g, wb.g_q8),
        .b = applyWb(b, wb.b_q8),
    };
}

const Channel = enum { r, g_on_r, g_on_b, b };

fn siteChannel(x: usize, y: usize, pattern: BayerPattern) Channel {
    const odd_x = (x & 1) != 0;
    const odd_y = (y & 1) != 0;
    return switch (pattern) {
        .rggb => if (!odd_y) (if (!odd_x) .r else .g_on_r) else (if (!odd_x) .g_on_b else .b),
        .bggr => if (!odd_y) (if (!odd_x) .b else .g_on_b) else (if (!odd_x) .g_on_r else .r),
        .gbrg => if (!odd_y) (if (!odd_x) .g_on_b else .b) else (if (!odd_x) .r else .g_on_r),
        .grbg => if (!odd_y) (if (!odd_x) .g_on_r else .r) else (if (!odd_x) .b else .g_on_b),
    };
}

fn sampleClamped(bayer: []const u8, w: usize, h: usize, stride: usize, ix: i32, iy: i32) u16 {
    const cx: usize = @intCast(std.math.clamp(ix, 0, @as(i32, @intCast(w - 1))));
    const cy: usize = @intCast(std.math.clamp(iy, 0, @as(i32, @intCast(h - 1))));
    return bayer[cy * stride + cx];
}

fn bilinearPixel(
    bayer: []const u8,
    w: usize,
    h: usize,
    stride: usize,
    x: usize,
    y: usize,
    pattern: BayerPattern,
    wb: WbGains,
) Rgb {
    const ix: i32 = @intCast(x);
    const iy: i32 = @intCast(y);
    const c = sampleClamped(bayer, w, h, stride, ix, iy);
    const n = sampleClamped(bayer, w, h, stride, ix, iy - 1);
    const s = sampleClamped(bayer, w, h, stride, ix, iy + 1);
    const l = sampleClamped(bayer, w, h, stride, ix - 1, iy);
    const r_px = sampleClamped(bayer, w, h, stride, ix + 1, iy);
    const nw = sampleClamped(bayer, w, h, stride, ix - 1, iy - 1);
    const ne = sampleClamped(bayer, w, h, stride, ix + 1, iy - 1);
    const sw = sampleClamped(bayer, w, h, stride, ix - 1, iy + 1);
    const se = sampleClamped(bayer, w, h, stride, ix + 1, iy + 1);

    var r: u8 = 0;
    var g: u8 = 0;
    var b: u8 = 0;
    switch (siteChannel(x, y, pattern)) {
        .r => {
            r = @intCast(c);
            g = @intCast((n + s + l + r_px + 2) >> 2);
            b = @intCast((nw + ne + sw + se + 2) >> 2);
        },
        .b => {
            b = @intCast(c);
            g = @intCast((n + s + l + r_px + 2) >> 2);
            r = @intCast((nw + ne + sw + se + 2) >> 2);
        },
        .g_on_r => {
            g = @intCast(c);
            r = @intCast((l + r_px + 1) >> 1);
            b = @intCast((n + s + 1) >> 1);
        },
        .g_on_b => {
            g = @intCast(c);
            b = @intCast((l + r_px + 1) >> 1);
            r = @intCast((n + s + 1) >> 1);
        },
    }
    return .{
        .r = applyWb(r, wb.r_q8),
        .g = applyWb(g, wb.g_q8),
        .b = applyWb(b, wb.b_q8),
    };
}

fn fillSyntheticBayer(buf: []u8, w: usize, h: usize, pattern: BayerPattern, target: Rgb) void {
    for (0..h) |y| {
        for (0..w) |x| {
            buf[y * w + x] = switch (siteChannel(x, y, pattern)) {
                .r => target.r,
                .g_on_r, .g_on_b => target.g,
                .b => target.b,
            };
        }
    }
}

test "isp RGGB and BGGR preview 2x2 and bilinear full-res demosaic recover exact uniform colors" {
    const w: u16 = 8;
    const h: u16 = 8;
    var bayer: [w * h]u8 = undefined;
    const target = Rgb{ .r = 200, .g = 120, .b = 60 };

    for ([_]BayerPattern{ .rggb, .bggr, .gbrg, .grbg }) |pat| {
        fillSyntheticBayer(&bayer, w, h, pat, target);

        // 2x2 preview bin -> 4x4 RGB.
        var prev_rgb: [4 * 4 * 3]u8 = undefined;
        try demosaicPreview2x2Rgb(&bayer, w, h, w, pat, .{}, &prev_rgb, 4 * 3);
        for (0..16) |px| {
            try std.testing.expectEqual(target.r, prev_rgb[px * 3 + 0]);
            try std.testing.expectEqual(target.g, prev_rgb[px * 3 + 1]);
            try std.testing.expectEqual(target.b, prev_rgb[px * 3 + 2]);
        }

        // Full-res bilinear -> interior pixels match exact RGB.
        var full_rgb: [w * h * 3]u8 = undefined;
        try demosaicBilinearRgb(&bayer, w, h, w, pat, .{}, &full_rgb, w * 3);
        for (1..h - 1) |y| {
            for (1..w - 1) |x| {
                const off = (y * w + x) * 3;
                try std.testing.expectEqual(target.r, full_rgb[off + 0]);
                try std.testing.expectEqual(target.g, full_rgb[off + 1]);
                try std.testing.expectEqual(target.b, full_rgb[off + 2]);
            }
        }
    }
}

test "isp 3x3 sharpen enhances edges and 16-gray tone-map packs 4bpp cleanly" {
    // Step edge: left half 60, right half 180.
    const w: u16 = 8;
    const h: u16 = 4;
    var src: [w * h]u8 = undefined;
    for (0..h) |y| {
        for (0..w) |x| src[y * w + x] = if (x < 4) 60 else 180;
    }
    var sharp: [w * h]u8 = undefined;
    try sharpenLuma3x3(&src, w, h, w, &sharp, w, 8);
    // Flat interior remains unchanged; edge pixels increase contrast.
    try std.testing.expectEqual(@as(u8, 60), sharp[1 * w + 1]);
    try std.testing.expectEqual(@as(u8, 180), sharp[1 * w + 6]);
    try std.testing.expect(sharp[1 * w + 3] < 60);
    try std.testing.expect(sharp[1 * w + 4] > 180);

    // Tone curve is monotonic and packs 4-bpp MSB-first matching fw_drv_display.
    const curve = try ToneCurve.init(.{ .black_point = 10, .white_point = 245, .contrast_permille = 1200, .s_curve_strength = 64 });
    try std.testing.expect(curve.isMonotonic());
    var packed4: [h * packedGray4Stride(w)]u8 = undefined;
    try toneMapToGray4Packed(&sharp, w, h, w, &curve, &packed4, packedGray4Stride(w));
    // Left pixels dark, right pixels bright.
    const left_px: u4 = @truncate(packed4[0] >> 4);
    const right_px: u4 = @truncate(packed4[3] & 0x0F);
    try std.testing.expect(left_px < 5 and right_px > 10);

    // End-to-end Bayer -> E-Ink 4bpp preview pipeline check.
    var bayer: [16 * 16]u8 = undefined;
    fillSyntheticBayer(&bayer, 16, 16, .rggb, .{ .r = 250, .g = 250, .b = 250 });
    var sc_a: [8 * 8]u8 = undefined;
    var sc_b: [8 * 8]u8 = undefined;
    var preview4: [8 * packedGray4Stride(8)]u8 = undefined;
    try bayerToEinkPreview4bpp(&bayer, 16, 16, 16, .rggb, .{}, 4, &curve, &sc_a, &sc_b, &preview4, packedGray4Stride(8));
    for (preview4) |byte| try std.testing.expectEqual(@as(u8, 0xFF), byte);
}

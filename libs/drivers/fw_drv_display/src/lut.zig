//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Per-panel 16-gray calibration LUT engine (`RA8FW-969` / `RA8FW-267`) with
//! gamma/contrast/black-point/white-point synthesis, `-10..+50 °C` temperature
//! band interpolation, and CRC-32 protected binary persistence for NOR/SD.
//!
//! 100% pure-Zig, zero-heap, zero runtime floating-point (`libm`) dependencies.

const std = @import("std");

/// Number of calibration temperature anchor bands spanning `-10..+50 °C`.
pub const num_temp_bands: usize = 6;
/// Temperature anchor points in °C for each calibration band.
pub const temp_anchors_c: [num_temp_bands]i8 = .{ -10, 0, 10, 20, 35, 50 };

/// Number of native ED060KHE grayscale levels (`0 = black .. 15 = white`).
pub const gray_levels: usize = 16;

/// Serialized calibration blob size in bytes (`'ELUT'` v1).
pub const blob_size: usize = 128;
/// Magic header `'ELUT'`.
pub const magic = [4]u8{ 0x45, 0x4C, 0x55, 0x54 };
/// On-storage binary schema version.
pub const schema_version: u8 = 1;

/// Parameter safety bounds.
pub const min_gamma_permille: u16 = 500;
pub const max_gamma_permille: u16 = 3000;
pub const min_contrast_permille: u16 = 500;
pub const max_contrast_permille: u16 = 2000;

/// IEEE 802.3 CRC-32 polynomial (bit-banged, zero 1 KiB table).
const crc_init: u32 = 0xFFFF_FFFF;
const crc_poly: u32 = 0xEDB8_8320;

/// Comptime table: `round(-log2(y / 255.0) * 4096)` for `y = 1..255` (`Q12`).
const neg_log2_q12: [256]u16 = blk: {
    @setEvalBranchQuota(10_000);
    var t: [256]u16 = undefined;
    t[0] = 65535;
    var y: usize = 1;
    while (y < 256) : (y += 1) {
        const norm: f64 = @as(f64, @floatFromInt(y)) / 255.0;
        const val: f64 = -@log2(norm) * 4096.0;
        t[y] = @intFromFloat(@round(@max(0.0, val)));
    }
    break :blk t;
};

/// Comptime table: `round(2^(-i / 256.0) * 32768)` for `i = 0..256` (`Q15`).
const exp2_neg_frac_q15: [257]u16 = blk: {
    @setEvalBranchQuota(10_000);
    var t: [257]u16 = undefined;
    var i: usize = 0;
    while (i <= 256) : (i += 1) {
        const frac: f64 = @as(f64, @floatFromInt(i)) / 256.0;
        const val: f64 = @exp2(-frac) * 32768.0;
        t[i] = @intFromFloat(@round(val));
    }
    break :blk t;
};

/// Compute IEEE 802.3 CRC-32 over an arbitrary byte slice.
pub fn crc32(data: []const u8) u32 {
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

/// Pure integer fixed-point gamma curve `round(255 * (y / 255)^(gamma_permille / 1000))`.
/// Emits zero floating-point / `libm` calls on Cortex-M85.
pub fn applyGamma8(y: u8, gamma_permille: u16) u8 {
    if (y == 0) return 0;
    if (y == 255) return 255;
    if (gamma_permille == 1000) return y;

    const scaled_q12: u32 = (@as(u32, neg_log2_q12[y]) * @as(u32, gamma_permille) + 500) / 1000;
    const int_part: u32 = scaled_q12 >> 12;
    if (int_part >= 15) return 0;

    const frac_q12: u32 = scaled_q12 & 0x0FFF;
    const idx: usize = @intCast(frac_q12 >> 4); // 0..255
    const sub: u32 = frac_q12 & 0x0F;
    const e0: u32 = exp2_neg_frac_q15[idx];
    const e1: u32 = exp2_neg_frac_q15[idx + 1];
    const frac_q15: u32 = e0 - (((e0 - e1) * sub) >> 4);
    const shifted_q15: u32 = frac_q15 >> @as(u5, @intCast(int_part));
    const out: u32 = (shifted_q15 * 255 + 16384) >> 15;
    return @intCast(@min(@as(u32, 255), out));
}

/// Parametric per-panel calibration tuning.
pub const CalibrationParams = struct {
    /// Gamma exponent in permille (`1000 = 1.0`, `1800 = 1.8`, `2200 = 2.2`).
    gamma_permille: u16 = 1000,
    /// Contrast multiplier around midpoint 128 in permille (`1000 = 1.0`).
    contrast_permille: u16 = 1000,
    /// Calibrated panel black-point floor (`0..127`).
    black_point: u8 = 0,
    /// Calibrated panel white-point ceiling (`128..255`).
    white_point: u8 = 255,
    /// Temperature contrast shift per +10 °C in permille delta (`-100..+100`).
    /// Cold E-Ink glass typically has lower contrast; slight cold boost compensates.
    temp_contrast_slope_per_10c: i8 = -15,

    pub fn isValid(self: CalibrationParams) bool {
        if (self.gamma_permille < min_gamma_permille or self.gamma_permille > max_gamma_permille) return false;
        if (self.contrast_permille < min_contrast_permille or self.contrast_permille > max_contrast_permille) return false;
        if (self.black_point >= self.white_point) return false;
        if (self.temp_contrast_slope_per_10c < -100 or self.temp_contrast_slope_per_10c > 100) return false;
        return true;
    }
};

/// Materialized temperature-interpolated 16-gray + 256-entry tone LUT.
pub const PanelLut = struct {
    /// Calibrated 8-bit reflectance/tone anchors for the 16 native gray levels.
    levels: [gray_levels]u8,
    /// Forward 8-bit luminance calibration curve (`0..255 -> 0..255`).
    curve: [256]u8,
    /// Temperature (°C) this LUT was interpolated at.
    temp_c: i8,

    /// Map an 8-bit luminance value through the calibrated curve.
    pub fn mapLuminance(self: *const PanelLut, y8: u8) u8 {
        return self.curve[y8];
    }

    /// Quantize a calibrated 8-bit value to the nearest 4-bit panel gray level (`0..15`).
    pub fn quantizeGray4(self: *const PanelLut, calibrated_y8: u8) u4 {
        var best_idx: u4 = 0;
        var best_dist: u16 = 256;
        for (self.levels, 0..) |lvl, idx| {
            const dist: u16 = if (calibrated_y8 >= lvl) calibrated_y8 - lvl else lvl - calibrated_y8;
            if (dist < best_dist) {
                best_dist = dist;
                best_idx = @intCast(idx);
            }
        }
        return best_idx;
    }

    /// Quantize an 8-bit value directly to 1-bit black (`0`) or white (`15`) using panel midpoint.
    pub fn quantizeBinary(self: *const PanelLut, calibrated_y8: u8) u4 {
        const mid: u16 = (@as(u16, self.levels[0]) + @as(u16, self.levels[15])) / 2;
        return if (calibrated_y8 >= mid) 15 else 0;
    }

    /// Return the calibrated 8-bit luminance corresponding to a 4-bit gray level.
    pub fn levelLuminance(self: *const PanelLut, gray4: u4) u8 {
        return self.levels[gray4];
    }

    /// Check that both `levels` and `curve` are monotonically non-decreasing.
    pub fn isMonotonic(self: *const PanelLut) bool {
        var i: usize = 1;
        while (i < gray_levels) : (i += 1) {
            if (self.levels[i] < self.levels[i - 1]) return false;
        }
        var j: usize = 1;
        while (j < 256) : (j += 1) {
            if (self.curve[j] < self.curve[j - 1]) return false;
        }
        return true;
    }
};

/// Errors produced by calibration synthesis and binary persistence.
pub const Error = error{
    InvalidParams,
    NonMonotonicLut,
    ShortBuffer,
    BadMagic,
    UnsupportedSchema,
    CrcMismatch,
};

/// Persistent per-panel factory calibration profile spanning all 6 temperature bands.
pub const PanelCalibration = struct {
    panel_id: u32 = 0,
    params: CalibrationParams = .{},
    /// Per-temperature-band calibrated 16-gray tone tables (`6 × 16 = 96` bytes).
    band_levels: [num_temp_bands][gray_levels]u8,

    /// Synthesize a calibrated profile from `CalibrationParams` across all 6 temperature bands.
    pub fn fromParams(panel_id: u32, params: CalibrationParams) Error!PanelCalibration {
        if (!params.isValid()) return error.InvalidParams;
        var cal = PanelCalibration{
            .panel_id = panel_id,
            .params = params,
            .band_levels = undefined,
        };
        for (temp_anchors_c, 0..) |anchor_c, b| {
            cal.band_levels[b] = synthesizeBandLevels(params, anchor_c);
        }
        return cal;
    }

    /// Return default linear identity calibration (1:1 mapping across all temperatures).
    pub fn defaultLinear() PanelCalibration {
        const p: CalibrationParams = .{ .temp_contrast_slope_per_10c = 0 };
        var cal = PanelCalibration{
            .panel_id = 0,
            .params = p,
            .band_levels = undefined,
        };
        for (temp_anchors_c, 0..) |anchor_c, b| {
            cal.band_levels[b] = synthesizeBandLevels(p, anchor_c);
        }
        return cal;
    }

    /// Validate parameters and strict monotonicity of every temperature band.
    pub fn validate(self: *const PanelCalibration) Error!void {
        if (!self.params.isValid()) return error.InvalidParams;
        for (self.band_levels) |band| {
            var i: usize = 1;
            while (i < gray_levels) : (i += 1) {
                if (band[i] < band[i - 1]) return error.NonMonotonicLut;
            }
        }
    }

    /// Interpolate a `PanelLut` at any temperature (°C), clamping cleanly outside `-10..+50 °C`.
    pub fn resolveAtTemp(self: *const PanelCalibration, temp_c: i8) PanelLut {
        var levels: [gray_levels]u8 = undefined;

        if (temp_c <= temp_anchors_c[0]) {
            levels = self.band_levels[0];
        } else if (temp_c >= temp_anchors_c[num_temp_bands - 1]) {
            levels = self.band_levels[num_temp_bands - 1];
        } else {
            var lo: usize = 0;
            while (lo + 1 < num_temp_bands) : (lo += 1) {
                if (temp_c >= temp_anchors_c[lo] and temp_c <= temp_anchors_c[lo + 1]) break;
            }
            const t0: i32 = temp_anchors_c[lo];
            const t1: i32 = temp_anchors_c[lo + 1];
            const span: i32 = t1 - t0;
            const offset: i32 = @as(i32, temp_c) - t0;

            for (0..gray_levels) |k| {
                const a: i32 = self.band_levels[lo][k];
                const b: i32 = self.band_levels[lo + 1][k];
                const interp: i32 = a + @divTrunc((b - a) * offset * 2 + span, span * 2);
                levels[k] = @intCast(@max(0, @min(255, interp)));
            }
        }

        // Enforce monotonicity guard against rounding inversions.
        var k: usize = 1;
        while (k < gray_levels) : (k += 1) {
            if (levels[k] < levels[k - 1]) levels[k] = levels[k - 1];
        }

        // Build smooth 256-entry piecewise-linear curve through the 16 calibrated anchors.
        var curve: [256]u8 = undefined;
        for (0..256) |y| {
            const pos: u32 = @as(u32, @intCast(y)) * 15;
            const idx: usize = @intCast(pos / 255);
            const rem: u32 = pos % 255;
            if (idx >= 15) {
                curve[y] = levels[15];
            } else {
                const y0: u32 = levels[idx];
                const y1: u32 = levels[idx + 1];
                curve[y] = @intCast(y0 + (((y1 - y0) * rem + 127) / 255));
            }
        }

        return .{
            .levels = levels,
            .curve = curve,
            .temp_c = temp_c,
        };
    }

    /// Serialize calibration profile into a 128-byte CRC-32 protected record.
    pub fn serialize(self: *const PanelCalibration, dst: *[blob_size]u8) Error!void {
        try self.validate();
        @memset(dst, 0);
        @memcpy(dst[0..4], &magic);
        dst[4] = schema_version;
        dst[5] = 0; // flags
        std.mem.writeInt(u16, dst[6..8], @intCast(num_temp_bands * gray_levels), .little);
        std.mem.writeInt(u32, dst[8..12], self.panel_id, .little);
        std.mem.writeInt(u16, dst[12..14], self.params.gamma_permille, .little);
        std.mem.writeInt(u16, dst[14..16], self.params.contrast_permille, .little);
        dst[16] = self.params.black_point;
        dst[17] = self.params.white_point;
        dst[18] = @bitCast(self.params.temp_contrast_slope_per_10c);
        dst[19] = 0;

        var offset: usize = 20;
        for (self.band_levels) |band| {
            @memcpy(dst[offset..][0..gray_levels], &band);
            offset += gray_levels;
        }
        // Bytes [116..124] reserved zero; [124..128] IEEE CRC-32.
        const sum = crc32(dst[0..124]);
        std.mem.writeInt(u32, dst[124..128], sum, .little);
    }

    /// Deserialize and verify a 128-byte CRC-32 protected calibration record.
    pub fn deserialize(src: []const u8) Error!PanelCalibration {
        if (src.len < blob_size) return error.ShortBuffer;
        if (!std.mem.eql(u8, src[0..4], &magic)) return error.BadMagic;
        if (src[4] != schema_version) return error.UnsupportedSchema;

        const stored_crc = std.mem.readInt(u32, src[124..128], .little);
        const calc_crc = crc32(src[0..124]);
        if (stored_crc != calc_crc) return error.CrcMismatch;

        const payload_len = std.mem.readInt(u16, src[6..8], .little);
        if (payload_len != num_temp_bands * gray_levels) return error.InvalidParams;

        var cal = PanelCalibration{
            .panel_id = std.mem.readInt(u32, src[8..12], .little),
            .params = .{
                .gamma_permille = std.mem.readInt(u16, src[12..14], .little),
                .contrast_permille = std.mem.readInt(u16, src[14..16], .little),
                .black_point = src[16],
                .white_point = src[17],
                .temp_contrast_slope_per_10c = @bitCast(src[18]),
            },
            .band_levels = undefined,
        };

        var offset: usize = 20;
        for (0..num_temp_bands) |b| {
            @memcpy(&cal.band_levels[b], src[offset..][0..gray_levels]);
            offset += gray_levels;
        }

        try cal.validate();
        return cal;
    }
};

fn synthesizeBandLevels(params: CalibrationParams, temp_c: i8) [gray_levels]u8 {
    // Reference temperature is 20 C.
    const delta_c: i32 = @as(i32, temp_c) - 20;
    const contrast_delta: i32 = @divTrunc(delta_c * @as(i32, params.temp_contrast_slope_per_10c), 10);
    const eff_contrast: i32 = @max(
        @as(i32, min_contrast_permille),
        @min(@as(i32, max_contrast_permille), @as(i32, params.contrast_permille) + contrast_delta),
    );
    const span: i32 = @as(i32, params.white_point) - @as(i32, params.black_point);

    var out: [gray_levels]u8 = undefined;
    for (0..gray_levels) |k| {
        const linear_in: u8 = @intCast((k * 255 + 7) / 15);
        const g = applyGamma8(linear_in, params.gamma_permille);
        // Apply contrast around 128 in integer fixed-point.
        const centered: i32 = @as(i32, g) - 128;
        const contrasted: i32 = 128 + @divTrunc(centered * eff_contrast, 1000);
        const clamped: i32 = @max(0, @min(255, contrasted));
        // Map [0..255] into [black_point..white_point].
        const mapped: i32 = @as(i32, params.black_point) + @divTrunc(clamped * span + 127, 255);
        out[k] = @intCast(@max(0, @min(255, mapped)));
    }
    // Enforce exact non-decreasing monotonicity.
    var i: usize = 1;
    while (i < gray_levels) : (i += 1) {
        if (out[i] < out[i - 1]) out[i] = out[i - 1];
    }
    return out;
}

test "lut gamma, contrast, black/white point, and temperature interpolation preserve monotonicity" {
    const cal = try PanelCalibration.fromParams(0x2026_0001, .{
        .gamma_permille = 1800,
        .contrast_permille = 1150,
        .black_point = 12,
        .white_point = 244,
        .temp_contrast_slope_per_10c = -20,
    });
    try cal.validate();

    // Test across entire temperature range including clamped extremes (-20..+60 C).
    var t: i16 = -20;
    while (t <= 60) : (t += 5) {
        const resolved = cal.resolveAtTemp(@intCast(t));
        try std.testing.expect(resolved.isMonotonic());
        try std.testing.expect(resolved.levels[0] >= 12);
        try std.testing.expect(resolved.levels[15] <= 244);
        try std.testing.expect(resolved.curve[0] == resolved.levels[0]);
        try std.testing.expect(resolved.curve[255] == resolved.levels[15]);
    }

    // Mid-band interpolation at 15 C lies cleanly between 10 C and 20 C anchors.
    const l10 = cal.resolveAtTemp(10);
    const l15 = cal.resolveAtTemp(15);
    const l20 = cal.resolveAtTemp(20);
    for (0..gray_levels) |k| {
        const lo = @min(l10.levels[k], l20.levels[k]);
        const hi = @max(l10.levels[k], l20.levels[k]);
        try std.testing.expect(l15.levels[k] >= lo and l15.levels[k] <= hi);
    }
}

test "lut binary serialize/deserialize CRC-32 round-trip and corruption rejection" {
    const cal = try PanelCalibration.fromParams(0xCAFE_1300, .{
        .gamma_permille = 2200,
        .contrast_permille = 1050,
        .black_point = 8,
        .white_point = 248,
        .temp_contrast_slope_per_10c = -10,
    });

    var blob: [blob_size]u8 = undefined;
    try cal.serialize(&blob);

    const decoded = try PanelCalibration.deserialize(&blob);
    try std.testing.expectEqual(cal.panel_id, decoded.panel_id);
    try std.testing.expectEqual(cal.params, decoded.params);
    for (0..num_temp_bands) |b| {
        try std.testing.expectEqualSlices(u8, &cal.band_levels[b], &decoded.band_levels[b]);
    }

    // Exact golden CRC-32 anchor ensures stable on-flash format across builds/targets.
    const golden_crc: u32 = 0xC3BC_05A5;
    try std.testing.expectEqual(golden_crc, std.mem.readInt(u32, blob[124..128], .little));
    try std.testing.expectEqual(golden_crc, crc32(blob[0..124]));

    // Short buffer, bad magic, unsupported schema, and single-bit flip must all fail cleanly.
    try std.testing.expectError(error.ShortBuffer, PanelCalibration.deserialize(blob[0..64]));

    var bad_magic = blob;
    bad_magic[0] = 'X';
    try std.testing.expectError(error.BadMagic, PanelCalibration.deserialize(&bad_magic));

    var bad_ver = blob;
    bad_ver[4] = 99;
    try std.testing.expectError(error.UnsupportedSchema, PanelCalibration.deserialize(&bad_ver));

    var flipped = blob;
    flipped[50] ^= 0x01;
    try std.testing.expectError(error.CrcMismatch, PanelCalibration.deserialize(&flipped));

    // Reject non-monotonic tampered band table even with recomputed CRC.
    var non_mono = blob;
    non_mono[20 + 5] = 200;
    non_mono[20 + 6] = 100;
    std.mem.writeInt(u32, non_mono[124..128], crc32(non_mono[0..124]), .little);
    try std.testing.expectError(error.NonMonotonicLut, PanelCalibration.deserialize(&non_mono));
}

test "lut rejects invalid calibration parameters" {
    try std.testing.expectError(error.InvalidParams, PanelCalibration.fromParams(1, .{ .gamma_permille = 100 }));
    try std.testing.expectError(error.InvalidParams, PanelCalibration.fromParams(1, .{ .contrast_permille = 3000 }));
    try std.testing.expectError(error.InvalidParams, PanelCalibration.fromParams(1, .{ .black_point = 200, .white_point = 150 }));
}

test "PanelCalibration defaultLinear and extreme temperature clamps remain monotonic" {
    const cal = PanelCalibration.defaultLinear();
    try cal.validate();
    const cold = cal.resolveAtTemp(-128);
    const hot = cal.resolveAtTemp(127);
    try std.testing.expectEqual(@as(u8, 0), cold.curve[0]);
    try std.testing.expectEqual(@as(u8, 255), cold.curve[255]);
    try std.testing.expectEqual(@as(u8, 0), hot.curve[0]);
    try std.testing.expectEqual(@as(u8, 255), hot.curve[255]);
    for (1..256) |i| {
        try std.testing.expect(cold.curve[i] >= cold.curve[i - 1]);
        try std.testing.expect(hot.curve[i] >= hot.curve[i - 1]);
    }
}

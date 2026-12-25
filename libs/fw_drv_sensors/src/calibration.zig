//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Per-unit sensor calibration parameters and IEEE CRC-32 `'SCAL'` NVM binary
//! codec (zero heap, fixed 44-byte little-endian layout):
//! - Touch bezel offset, linear scale, and axis swap/invert
//! - ALS front-glass optical gain scalar and dark offset
//! - Accelerometer orthogonal 3x3 axis-mount remap matrix and zero-g bias

const std = @import("std");
const accel = @import("accel.zig");

pub const Error = error{
    CorruptCalibration,
    InvalidAxisMatrix,
    OutOfRange,
};

pub const TouchCalibration = struct {
    offset_x: i16 = 0,
    offset_y: i16 = 0,
    scale_x_permille: u16 = 1000,
    scale_y_permille: u16 = 1000,
    swap_xy: bool = false,
    invert_x: bool = false,
    invert_y: bool = false,

    pub fn validate(self: TouchCalibration) Error!void {
        if (self.offset_x < -200 or self.offset_x > 200) return Error.OutOfRange;
        if (self.offset_y < -200 or self.offset_y > 200) return Error.OutOfRange;
        if (self.scale_x_permille < 800 or self.scale_x_permille > 1200) return Error.OutOfRange;
        if (self.scale_y_permille < 800 or self.scale_y_permille > 1200) return Error.OutOfRange;
    }

    pub fn flagsByte(self: TouchCalibration) u8 {
        return (@as(u8, @intFromBool(self.swap_xy)) << 0) |
            (@as(u8, @intFromBool(self.invert_x)) << 1) |
            (@as(u8, @intFromBool(self.invert_y)) << 2);
    }

    pub fn apply(self: TouchCalibration, raw_x: u16, raw_y: u16, panel_w: u16, panel_h: u16) struct { x: u16, y: u16 } {
        const max_x: i32 = if (panel_w > 0) @as(i32, panel_w - 1) else 0;
        const max_y: i32 = if (panel_h > 0) @as(i32, panel_h - 1) else 0;

        var x: i32 = if (self.swap_xy) raw_y else raw_x;
        var y: i32 = if (self.swap_xy) raw_x else raw_y;

        if (self.invert_x) x = max_x - x;
        if (self.invert_y) y = max_y - y;

        const sx: i64 = @divTrunc(@as(i64, x) * self.scale_x_permille, 1000) + self.offset_x;
        const sy: i64 = @divTrunc(@as(i64, y) * self.scale_y_permille, 1000) + self.offset_y;
        x = @intCast(std.math.clamp(sx, 0, @as(i64, max_x)));
        y = @intCast(std.math.clamp(sy, 0, @as(i64, max_y)));

        return .{
            .x = @intCast(std.math.clamp(x, 0, max_x)),
            .y = @intCast(std.math.clamp(y, 0, max_y)),
        };
    }
};

pub const AlsCalibration = struct {
    /// Optical cover-glass attenuation gain scalar in permille (`200..5000`, `1000` = 1.0x).
    lux_scalar_permille: u16 = 1000,
    /// Dark current offset adjustment in milli-lux (`-50_000..+50_000`).
    dark_offset_milli_lux: i32 = 0,

    pub fn validate(self: AlsCalibration) Error!void {
        if (self.lux_scalar_permille < 200 or self.lux_scalar_permille > 5000) return Error.OutOfRange;
        if (self.dark_offset_milli_lux < -50_000 or self.dark_offset_milli_lux > 50_000) return Error.OutOfRange;
    }

    pub fn apply(self: AlsCalibration, raw_milli_lux: u32) u32 {
        const scaled: i64 = @intCast((@as(u64, raw_milli_lux) * self.lux_scalar_permille) / 1000);
        const adjusted = scaled + self.dark_offset_milli_lux;
        if (adjusted <= 0) return 0;
        return @intCast(@min(@as(u64, @intCast(adjusted)), std.math.maxInt(u32)));
    }
};

/// Signed physical sensor axis selector for PCB mount orientation remapping.
pub const AxisSource = enum(u8) {
    pos_x = 0,
    neg_x = 1,
    pos_y = 2,
    neg_y = 3,
    pos_z = 4,
    neg_z = 5,

    pub fn physicalAxis(self: AxisSource) u2 {
        return switch (self) {
            .pos_x, .neg_x => 0,
            .pos_y, .neg_y => 1,
            .pos_z, .neg_z => 2,
        };
    }

    pub fn extract(self: AxisSource, s: accel.SampleMg) i32 {
        return switch (self) {
            .pos_x => s.x_mg,
            .neg_x => 0 -| s.x_mg,
            .pos_y => s.y_mg,
            .neg_y => 0 -| s.y_mg,
            .pos_z => s.z_mg,
            .neg_z => 0 -| s.z_mg,
        };
    }

    pub fn fromByte(b: u8) Error!AxisSource {
        return switch (b) {
            0 => .pos_x,
            1 => .neg_x,
            2 => .pos_y,
            3 => .neg_y,
            4 => .pos_z,
            5 => .neg_z,
            else => Error.InvalidAxisMatrix,
        };
    }
};

pub const AccelCalibration = struct {
    map_x: AxisSource = .pos_x,
    map_y: AxisSource = .pos_y,
    map_z: AxisSource = .pos_z,
    bias_x_mg: i16 = 0,
    bias_y_mg: i16 = 0,
    bias_z_mg: i16 = 0,

    pub fn validate(self: AccelCalibration) Error!void {
        const ax = self.map_x.physicalAxis();
        const ay = self.map_y.physicalAxis();
        const az = self.map_z.physicalAxis();
        if (ax == ay or ax == az or ay == az) return Error.InvalidAxisMatrix;
        if (self.bias_x_mg < -300 or self.bias_x_mg > 300) return Error.OutOfRange;
        if (self.bias_y_mg < -300 or self.bias_y_mg > 300) return Error.OutOfRange;
        if (self.bias_z_mg < -300 or self.bias_z_mg > 300) return Error.OutOfRange;
    }

    /// Subtract physical sensor zero-g bias, then apply orthogonal mount remap matrix.
    pub fn apply(self: AccelCalibration, raw: accel.SampleMg) accel.SampleMg {
        const unbiased: accel.SampleMg = .{
            .x_mg = raw.x_mg - self.bias_x_mg,
            .y_mg = raw.y_mg - self.bias_y_mg,
            .z_mg = raw.z_mg - self.bias_z_mg,
        };
        return .{
            .x_mg = self.map_x.extract(unbiased),
            .y_mg = self.map_y.extract(unbiased),
            .z_mg = self.map_z.extract(unbiased),
        };
    }

    /// Estimate factory 1-point zero-g bias from a stationary flat-table reading.
    pub fn estimateZeroGBias(flat_raw: accel.SampleMg, expected_z_mg: i32) Error!struct { bx: i16, by: i16, bz: i16 } {
        const bx = flat_raw.x_mg;
        const by = flat_raw.y_mg;
        const bz = flat_raw.z_mg - expected_z_mg;
        if (bx < -300 or bx > 300 or by < -300 or by > 300 or bz < -300 or bz > 300) {
            return Error.OutOfRange;
        }
        return .{
            .bx = @intCast(bx),
            .by = @intCast(by),
            .bz = @intCast(bz),
        };
    }
};

/// Unified per-unit sensor calibration record persisted in NVM with `'SCAL'` header + IEEE CRC-32.
pub const SensorCalibration = struct {
    pub const magic_bytes = [4]u8{ 'S', 'C', 'A', 'L' };
    pub const format_version: u16 = 1;
    pub const encoded_size: usize = 44;

    touch: TouchCalibration = .{},
    als: AlsCalibration = .{},
    accel: AccelCalibration = .{},

    pub fn validate(self: SensorCalibration) Error!void {
        try self.touch.validate();
        try self.als.validate();
        try self.accel.validate();
    }

    pub fn toBytes(self: SensorCalibration) Error![encoded_size]u8 {
        try self.validate();
        var buf: [encoded_size]u8 = @splat(0);
        @memcpy(buf[0..4], &magic_bytes);
        std.mem.writeInt(u16, buf[4..6], format_version, .little);
        buf[6] = self.touch.flagsByte();
        buf[7] = 0;

        std.mem.writeInt(i16, buf[8..10], self.touch.offset_x, .little);
        std.mem.writeInt(i16, buf[10..12], self.touch.offset_y, .little);
        std.mem.writeInt(u16, buf[12..14], self.touch.scale_x_permille, .little);
        std.mem.writeInt(u16, buf[14..16], self.touch.scale_y_permille, .little);

        std.mem.writeInt(u16, buf[16..18], self.als.lux_scalar_permille, .little);
        std.mem.writeInt(u16, buf[18..20], 0, .little);
        std.mem.writeInt(i32, buf[20..24], self.als.dark_offset_milli_lux, .little);

        buf[24] = @backingInt(self.accel.map_x);
        buf[25] = @backingInt(self.accel.map_y);
        buf[26] = @backingInt(self.accel.map_z);
        buf[27] = 0;
        std.mem.writeInt(i16, buf[28..30], self.accel.bias_x_mg, .little);
        std.mem.writeInt(i16, buf[30..32], self.accel.bias_y_mg, .little);
        std.mem.writeInt(i16, buf[32..34], self.accel.bias_z_mg, .little);
        // Bytes 34..40 reserved zero for forward compatibility.

        const crc = std.hash.Crc32.hash(buf[0 .. encoded_size - 4]);
        std.mem.writeInt(u32, buf[encoded_size - 4 .. encoded_size], crc, .little);
        return buf;
    }

    pub fn fromBytes(raw: [encoded_size]u8) Error!SensorCalibration {
        if (!std.mem.eql(u8, raw[0..4], &magic_bytes)) return Error.CorruptCalibration;
        const ver = std.mem.readInt(u16, raw[4..6], .little);
        if (ver != format_version) return Error.CorruptCalibration;

        const stored_crc = std.mem.readInt(u32, raw[encoded_size - 4 .. encoded_size], .little);
        const calc_crc = std.hash.Crc32.hash(raw[0 .. encoded_size - 4]);
        if (stored_crc != calc_crc) return Error.CorruptCalibration;

        const tflags = raw[6];
        const cal: SensorCalibration = .{
            .touch = .{
                .swap_xy = (tflags & 0x01) != 0,
                .invert_x = (tflags & 0x02) != 0,
                .invert_y = (tflags & 0x04) != 0,
                .offset_x = std.mem.readInt(i16, raw[8..10], .little),
                .offset_y = std.mem.readInt(i16, raw[10..12], .little),
                .scale_x_permille = std.mem.readInt(u16, raw[12..14], .little),
                .scale_y_permille = std.mem.readInt(u16, raw[14..16], .little),
            },
            .als = .{
                .lux_scalar_permille = std.mem.readInt(u16, raw[16..18], .little),
                .dark_offset_milli_lux = std.mem.readInt(i32, raw[20..24], .little),
            },
            .accel = .{
                .map_x = try AxisSource.fromByte(raw[24]),
                .map_y = try AxisSource.fromByte(raw[25]),
                .map_z = try AxisSource.fromByte(raw[26]),
                .bias_x_mg = std.mem.readInt(i16, raw[28..30], .little),
                .bias_y_mg = std.mem.readInt(i16, raw[30..32], .little),
                .bias_z_mg = std.mem.readInt(i16, raw[32..34], .little),
            },
        };
        try cal.validate();
        return cal;
    }

    pub fn loadOrDefault(raw_opt: ?[encoded_size]u8) SensorCalibration {
        const raw = raw_opt orelse return .{};
        return fromBytes(raw) catch .{};
    }
};

test "calibration SCAL NVM codec round-trips all fields and rejects CRC or axis-matrix corruption" {
    const cal: SensorCalibration = .{
        .touch = .{
            .offset_x = -12,
            .offset_y = 18,
            .scale_x_permille = 1020,
            .scale_y_permille = 985,
            .swap_xy = false,
            .invert_x = true,
            .invert_y = false,
        },
        .als = .{
            .lux_scalar_permille = 1450,
            .dark_offset_milli_lux = -250,
        },
        .accel = .{
            .map_x = .neg_y,
            .map_y = .pos_x,
            .map_z = .neg_z,
            .bias_x_mg = 15,
            .bias_y_mg = -22,
            .bias_z_mg = 8,
        },
    };

    var blob = try cal.toBytes();
    try std.testing.expectEqualStrings("SCAL", blob[0..4]);
    const decoded = try SensorCalibration.fromBytes(blob);
    try std.testing.expectEqual(cal.touch.offset_x, decoded.touch.offset_x);
    try std.testing.expectEqual(cal.touch.invert_x, decoded.touch.invert_x);
    try std.testing.expectEqual(cal.als.lux_scalar_permille, decoded.als.lux_scalar_permille);
    try std.testing.expectEqual(cal.accel.map_x, decoded.accel.map_x);
    try std.testing.expectEqual(cal.accel.bias_y_mg, decoded.accel.bias_y_mg);

    // Flip 1 bit -> CRC mismatch rejected, loadOrDefault falls back safely.
    blob[17] ^= 0x04;
    try std.testing.expectError(Error.CorruptCalibration, SensorCalibration.fromBytes(blob));
    const fallback = SensorCalibration.loadOrDefault(blob);
    try std.testing.expectEqual(@as(u16, 1000), fallback.als.lux_scalar_permille);

    // Non-orthogonal axis matrix rejected.
    var bad = cal;
    bad.accel.map_y = .pos_y;
    try std.testing.expectError(Error.InvalidAxisMatrix, bad.toBytes());
}

test "calibration transforms touch bezel, ALS glass scalar, and accel mount remap accurately" {
    const tcal: TouchCalibration = .{
        .offset_x = 10,
        .offset_y = -20,
        .scale_x_permille = 1000,
        .scale_y_permille = 1000,
        .invert_x = true,
    };
    const pt = tcal.apply(100, 10, 1072, 1448);
    // invert_x: 1071 - 100 = 971, +10 = 981; y: 10 - 20 -> clamped to 0.
    try std.testing.expectEqual(@as(u16, 981), pt.x);
    try std.testing.expectEqual(@as(u16, 0), pt.y);

    const acal: AlsCalibration = .{ .lux_scalar_permille = 1500, .dark_offset_milli_lux = -1000 };
    try std.testing.expectEqual(@as(u32, 14_000), acal.apply(10_000));
    try std.testing.expectEqual(@as(u32, 0), acal.apply(500));

    const gcal: AccelCalibration = .{
        .map_x = .neg_y,
        .map_y = .pos_x,
        .map_z = .pos_z,
        .bias_x_mg = 10,
        .bias_y_mg = -20,
        .bias_z_mg = 5,
    };
    const remapped = gcal.apply(.{ .x_mg = 510, .y_mg = -220, .z_mg = 1005 });
    // Unbiased: x=500, y=-200, z=1000 -> remapped: x=-y=+200, y=+x=+500, z=+1000.
    try std.testing.expectEqual(@as(i32, 200), remapped.x_mg);
    try std.testing.expectEqual(@as(i32, 500), remapped.y_mg);
    try std.testing.expectEqual(@as(i32, 1000), remapped.z_mg);

    const bias = try AccelCalibration.estimateZeroGBias(.{ .x_mg = 14, .y_mg = -18, .z_mg = 1022 }, 1000);
    try std.testing.expectEqual(@as(i16, 14), bias.bx);
    try std.testing.expectEqual(@as(i16, -18), bias.by);
    try std.testing.expectEqual(@as(i16, 22), bias.bz);
}

test "TouchCalibration, AxisSource, and AlsCalibration handle extreme boundary values safely" {
    const max_u16 = std.math.maxInt(u16);
    const tcal = TouchCalibration{
        .scale_x_permille = max_u16,
        .scale_y_permille = max_u16,
        .offset_x = 200,
        .offset_y = -200,
    };
    const pt = tcal.apply(max_u16, max_u16, 1024, 768);
    try std.testing.expectEqual(@as(u16, 1023), pt.x);
    try std.testing.expectEqual(@as(u16, 767), pt.y);
    const zero_panel = tcal.apply(10, 10, 0, 0);
    try std.testing.expectEqual(@as(u16, 0), zero_panel.x);
    try std.testing.expectEqual(@as(u16, 0), zero_panel.y);

    const min_i32 = std.math.minInt(i32);
    const s = accel.SampleMg{ .x_mg = min_i32, .y_mg = min_i32, .z_mg = min_i32 };
    try std.testing.expectEqual(std.math.maxInt(i32), AxisSource.neg_x.extract(s));
    try std.testing.expectEqual(std.math.maxInt(i32), AxisSource.neg_y.extract(s));
    try std.testing.expectEqual(std.math.maxInt(i32), AxisSource.neg_z.extract(s));
    try std.testing.expectError(Error.InvalidAxisMatrix, AxisSource.fromByte(99));

    const acal = AlsCalibration{ .lux_scalar_permille = 5000, .dark_offset_milli_lux = 50_000 };
    try std.testing.expectEqual(std.math.maxInt(u32), acal.apply(std.math.maxInt(u32)));
}

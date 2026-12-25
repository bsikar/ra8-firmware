//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Per-panel gray-level tone curve for `fw_gfx`: the measured gray8
//! each of the panel's sixteen levels renders, and the prepared per-sample
//! map the dither quantises against. Pure integer arithmetic over caller
//! memory, no binding and no logging, so the same input produces the same
//! bytes on host, emulator and silicon.

const std = @import("std");
/// The library core, re-exported so a consumer of this module reaches the
/// same error codes without importing the file twice.
pub const core = @import("root.zig");

/// `fw_gfx_tone_const_t`.
pub const tone = struct {
    pub const knots: u16 = 16;
    pub const last_knot: u16 = 15;
    pub const domain: u16 = 256;
    pub const white: u8 = 255;
    pub const scale: u32 = 256;
};

/// `fw_gfx_tone_lut_t`: the gray8 tone each panel level renders, in level
/// order. This is the shape a bench measurement produces.
pub const Lut = extern struct {
    level_gray8: [tone.knots]u8,
};

/// `fw_gfx_tone_map_t`: one prepared entry per gray8 sample. `level` is the
/// knot at or below the sample and `up_threshold` is the exclusive blue-noise
/// threshold above which it takes the next level.
pub const Map = extern struct {
    level: [tone.domain]u8,
    up_threshold: [tone.domain]u16,
};

comptime {
    std.debug.assert(@sizeOf(Lut) == tone.knots);
    std.debug.assert(@offsetOf(Map, "level") == 0);
    std.debug.assert(@offsetOf(Map, "up_threshold") == tone.domain);
    std.debug.assert(tone.last_knot == tone.knots - 1);
}

/// The committed uncalibrated curve: level n renders `n * 17`, the `(n << 4) | n`
/// expansion the rest of the reader uses. A default, never a measurement.
pub const nominal = Lut{
    .level_gray8 = .{
        0,   17,  34,  51,  68,  85,  102, 119,
        136, 153, 170, 187, 204, 221, 238, 255,
    },
};

/// The knot at or below `gray8`: walks down from the white knot and floors at
/// black, so a curve whose first knot sits above the sample still brackets.
fn bracket(lut: *const Lut, gray8: u8) u8 {
    var n: u8 = @intCast(tone.last_knot);
    while (n > 0 and lut.level_gray8[n] > gray8) {
        n -= 1;
    }
    return n;
}

/// The curve contract: black knot 0, white knot 255, strictly increasing.
/// Strict monotonicity keeps every level distinguishable and every interval
/// width non-zero; the pinned endpoints keep the curve a map of the whole
/// 0..255 source domain.
pub fn validateLut(lut: *const Lut) u16 {
    if (lut.level_gray8[0] != 0) {
        return core.err.range_check_failed;
    }
    if (lut.level_gray8[tone.last_knot] != tone.white) {
        return core.err.range_check_failed;
    }
    var n: usize = 1;
    while (n < tone.knots) : (n += 1) {
        if (lut.level_gray8[n] <= lut.level_gray8[n - 1]) {
            return core.err.range_check_failed;
        }
    }
    return core.err.ok;
}

/// `ceil(rem * 256 / span)`, the exact integer form of the unbiased test
/// `thr * span < rem * 256`, so `thr < up_threshold` is that comparison and
/// the round-up probability over a uniform mask is exactly `rem / span`.
fn upThreshold(rem: u32, span: u32) u16 {
    return @intCast(((rem * tone.scale) + span - 1) / span);
}

/// Turn a validated curve into the per-sample map. The white knot has no
/// interval above it, so it never rounds up and no seventeenth level can be
/// produced.
pub fn prepareMap(lut: *const Lut, out: *Map) void {
    var v: u32 = 0;
    while (v < tone.domain) : (v += 1) {
        const n = bracket(lut, @intCast(v));
        out.level[v] = n;
        if (n == tone.last_knot) {
            out.up_threshold[v] = 0;
            continue;
        }
        const lo: u32 = lut.level_gray8[n];
        const hi: u32 = lut.level_gray8[n + 1];
        if (hi <= lo or v <= lo) {
            out.up_threshold[v] = 0;
        } else if (v >= hi) {
            out.up_threshold[v] = @intCast(tone.scale);
        } else {
            out.up_threshold[v] = upThreshold(v - lo, hi - lo);
        }
    }
}

/// The prepared quantise rule: the sample's knot, plus one when the pixel's
/// blue-noise threshold falls below the sample's exclusive round-up threshold.
pub fn quantise(map: *const Map, gray8: u8, thr: u8) u8 {
    const level = map.level[gray8];
    return if (@as(u16, thr) < map.up_threshold[gray8]) level + 1 else level;
}

const impl = @This();

const gfx = impl.core;

test "tone constants match the C fw_gfx_tone_const_t" {
    try std.testing.expectEqual(@as(u16, 16), impl.tone.knots);
    try std.testing.expectEqual(@as(u16, 15), impl.tone.last_knot);
    try std.testing.expectEqual(@as(u16, 256), impl.tone.domain);
    try std.testing.expectEqual(@as(u8, 255), impl.tone.white);
    try std.testing.expectEqual(@as(u32, 256), impl.tone.scale);
}

test "tone lut and map layouts match the C structs" {
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(impl.Lut));
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(impl.Map, "level"));
    try std.testing.expectEqual(@as(usize, 256), @offsetOf(impl.Map, "up_threshold"));
    try std.testing.expectEqual(@as(usize, 768), @sizeOf(impl.Map));
}

test "the nominal curve is the (n << 4) | n expansion" {
    for (impl.nominal.level_gray8, 0..) |value, n| {
        const level: u8 = @intCast(n);
        try std.testing.expectEqual(@as(u8, (level << 4) | level), value);
    }
    try std.testing.expectEqual(gfx.err.ok, impl.validateLut(&impl.nominal));
}

test "bracket finds the knot at or below the sample" {
    try std.testing.expectEqual(@as(u8, 0), impl.bracket(&impl.nominal, 0));
    try std.testing.expectEqual(@as(u8, 0), impl.bracket(&impl.nominal, 16));
    try std.testing.expectEqual(@as(u8, 1), impl.bracket(&impl.nominal, 17));
    try std.testing.expectEqual(@as(u8, 1), impl.bracket(&impl.nominal, 33));
    try std.testing.expectEqual(@as(u8, 15), impl.bracket(&impl.nominal, 255));
}

test "bracket floors at black when no knot sits below the sample" {
    var lut = impl.nominal;
    lut.level_gray8[0] = 4;
    try std.testing.expectEqual(@as(u8, 0), impl.bracket(&lut, 0));
    try std.testing.expectEqual(@as(u8, 0), impl.bracket(&lut, 3));
}

test "validate rejects the endpoints the contract pins" {
    var lut = impl.nominal;
    lut.level_gray8[0] = 1;
    try std.testing.expectEqual(gfx.err.range_check_failed, impl.validateLut(&lut));

    lut = impl.nominal;
    lut.level_gray8[impl.tone.last_knot] = 254;
    try std.testing.expectEqual(gfx.err.range_check_failed, impl.validateLut(&lut));
}

test "validate rejects a curve that is not strictly increasing" {
    var flat = impl.nominal;
    flat.level_gray8[5] = flat.level_gray8[4];
    try std.testing.expectEqual(gfx.err.range_check_failed, impl.validateLut(&flat));

    var backwards = impl.nominal;
    backwards.level_gray8[9] = backwards.level_gray8[8] - 1;
    try std.testing.expectEqual(gfx.err.range_check_failed, impl.validateLut(&backwards));
}

test "upThreshold is the ceiling of rem * 256 / span" {
    try std.testing.expectEqual(@as(u16, 0), impl.upThreshold(0, 17));
    try std.testing.expectEqual(@as(u16, 16), impl.upThreshold(1, 17));
    try std.testing.expectEqual(@as(u16, 256), impl.upThreshold(17, 17));
    try std.testing.expectEqual(@as(u16, 128), impl.upThreshold(8, 16));
}

test "prepare maps every sample to its knot and round-up threshold" {
    var map: impl.Map = undefined;
    impl.prepareMap(&impl.nominal, &map);

    try std.testing.expectEqual(@as(u8, 0), map.level[0]);
    try std.testing.expectEqual(@as(u16, 0), map.up_threshold[0]);
    try std.testing.expectEqual(@as(u8, 1), map.level[17]);
    try std.testing.expectEqual(@as(u8, 0), map.level[16]);
    try std.testing.expectEqual(@as(u16, impl.upThreshold(16, 17)), map.up_threshold[16]);
    try std.testing.expectEqual(@as(u8, 15), map.level[255]);
}

test "the white knot never rounds up" {
    var map: impl.Map = undefined;
    impl.prepareMap(&impl.nominal, &map);
    try std.testing.expectEqual(@as(u16, 0), map.up_threshold[255]);
    try std.testing.expectEqual(@as(u8, 15), impl.quantise(&map, 255, 0));
}

test "quantise takes the next level exactly while thr is below the threshold" {
    var map: impl.Map = undefined;
    impl.prepareMap(&impl.nominal, &map);

    const sample: u8 = 25;
    const threshold = map.up_threshold[sample];
    const base = map.level[sample];
    try std.testing.expectEqual(base + 1, impl.quantise(&map, sample, 0));
    try std.testing.expectEqual(base + 1, impl.quantise(&map, sample, @intCast(threshold - 1)));
    try std.testing.expectEqual(base, impl.quantise(&map, sample, @intCast(threshold)));
    try std.testing.expectEqual(base, impl.quantise(&map, sample, 255));
}

test "a knot sample never rounds up under any threshold" {
    var map: impl.Map = undefined;
    impl.prepareMap(&impl.nominal, &map);
    for (impl.nominal.level_gray8, 0..) |sample, n| {
        try std.testing.expectEqual(@as(u8, @intCast(n)), impl.quantise(&map, sample, 0));
        try std.testing.expectEqual(@as(u8, @intCast(n)), impl.quantise(&map, sample, 255));
    }
}

test "a measured curve quantises against its own uneven intervals" {
    var lut = impl.Lut{ .level_gray8 = .{ 0, 4, 9, 20, 40, 62, 85, 104, 130, 151, 170, 190, 208, 228, 243, 255 } };
    try std.testing.expectEqual(gfx.err.ok, impl.validateLut(&lut));

    var map: impl.Map = undefined;
    impl.prepareMap(&lut, &map);
    try std.testing.expectEqual(@as(u8, 3), map.level[30]);
    try std.testing.expectEqual(@as(u16, impl.upThreshold(10, 20)), map.up_threshold[30]);
    try std.testing.expectEqual(@as(u8, 4), impl.quantise(&map, 30, 127));
    try std.testing.expectEqual(@as(u8, 3), impl.quantise(&map, 30, 128));
}

test "every prepared sample stays inside the panel's level range" {
    var map: impl.Map = undefined;
    impl.prepareMap(&impl.nominal, &map);
    var v: u32 = 0;
    while (v < impl.tone.domain) : (v += 1) {
        try std.testing.expect(map.level[v] <= impl.tone.last_knot);
        try std.testing.expect(map.up_threshold[v] <= impl.tone.scale);
        const high = impl.quantise(&map, @intCast(v), 0);
        try std.testing.expect(high <= impl.tone.last_knot);
    }
}

test "prepareMap guards non-monotonic LUT intervals against divide-by-zero" {
    var flat = impl.nominal;
    flat.level_gray8[0] = 10;
    flat.level_gray8[5] = flat.level_gray8[4];
    var map: impl.Map = undefined;
    impl.prepareMap(&flat, &map);
    try std.testing.expectEqual(@as(u16, 0), map.up_threshold[0]);
    try std.testing.expectEqual(@as(u16, 0), map.up_threshold[flat.level_gray8[4]]);
}

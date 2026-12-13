// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_jpeg_sw.c`.

const std = @import("std");
const c = @import("c");

const k_byte_mask: u32 = 0xFF;
const k_jpeg_poison_out: u32 = 0xFFFF;
const k_jt_w: u16 = 16;
const k_jt_h: u16 = 16;
const k_jt_rgb_bytes: usize = 16 * 16 * 3;
const k_jt_jpeg_cap: usize = 4096;
const k_jt_mse_psnr30_max: u32 = 65;
const k_mcdc_jpeg_q_below: u8 = 0;
const k_mcdc_jpeg_q_above: u8 = 101;

const s_test_jpeg = [_]u8{
    // SOI
    0xFF, 0xD8,
    // SOF0: 16x16, 1 component, precision 8. Length = 11.
    0xFF, 0xC0,
    0x00, 0x0B,
    0x08, 0x00,
    0x10, 0x00,
    0x10, 0x01,
    0x01, 0x11,
    0x00,
    // EOI
    0xFF,
    0xD9,
};

fn internalFillGradient(rgb: []u8, w: u16, h: u16) void {
    for (0..h) |y| {
        for (0..w) |x| {
            const i = ((y * w) + x) * 3;
            rgb[i + 0] = @intCast((x * 16) & k_byte_mask);
            rgb[i + 1] = @intCast((y * 16) & k_byte_mask);
            rgb[i + 2] = @intCast(((x + y) * 8) & k_byte_mask);
        }
    }
}

fn internalRgbMse(a: []const u8, b: []const u8, n: usize) u32 {
    var sse: u64 = 0;
    for (0..n) |i| {
        const d: i32 = @as(i32, a[i]) - @as(i32, b[i]);
        sse += @as(u64, @intCast(d * d));
    }
    return @intCast(sse / @as(u64, n));
}

test "jpeg_sw get_dimensions parses SOF0" {
    c.ra8_fake_mmap_reset();
    var w: u16 = 0;
    var h: u16 = 0;
    const e = c.ra8_jpeg_sw_get_dimensions(&s_test_jpeg, s_test_jpeg.len, &w, &h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), e);
    try std.testing.expectEqual(k_jt_w, w);
    try std.testing.expectEqual(k_jt_h, h);
}

test "jpeg_sw get_dimensions NULL args" {
    c.ra8_fake_mmap_reset();
    var w: u16 = 0;
    var h: u16 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_jpeg_sw_get_dimensions(null, 4, &w, &h));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_jpeg_sw_get_dimensions(&s_test_jpeg, 4, null, &h));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_jpeg_sw_get_dimensions(&s_test_jpeg, 4, &w, null));
}

test "jpeg_sw get_dimensions rejects garbage" {
    c.ra8_fake_mmap_reset();
    const garbage = [_]u8{ 0x00, 0x01, 0x02, 0x03, 0x04 };
    var w: u16 = 0;
    var h: u16 = 0;
    const e = c.ra8_jpeg_sw_get_dimensions(&garbage, garbage.len, &w, &h);
    try std.testing.expect(e != c.k_ra8_ok);
}

test "jpeg_sw encode + decode roundtrip" {
    c.ra8_fake_mmap_reset();
    var rgb_in: [k_jt_rgb_bytes]u8 = @splat(0);
    var rgb_out: [k_jt_rgb_bytes]u8 = @splat(0);
    var jpeg: [k_jt_jpeg_cap]u8 = @splat(0);
    internalFillGradient(&rgb_in, k_jt_w, k_jt_h);

    var produced: u32 = 0;
    var e = c.ra8_jpeg_sw_encode(&rgb_in, k_jt_w, k_jt_h, @intCast(c.k_ra8_jpeg_sw_quality_high), &jpeg, k_jt_jpeg_cap, &produced);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), e);
    try std.testing.expect(produced > 4);
    try std.testing.expectEqual(@as(u8, 0xFF), jpeg[0]);
    try std.testing.expectEqual(@as(u8, 0xD8), jpeg[1]);
    try std.testing.expectEqual(@as(u8, 0xFF), jpeg[produced - 2]);
    try std.testing.expectEqual(@as(u8, 0xD9), jpeg[produced - 1]);

    var dw: u16 = 0;
    var dh: u16 = 0;
    e = c.ra8_jpeg_sw_decode(&jpeg, produced, &rgb_out, k_jt_rgb_bytes, &dw, &dh);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), e);
    try std.testing.expectEqual(k_jt_w, dw);
    try std.testing.expectEqual(k_jt_h, dh);

    const mse = internalRgbMse(&rgb_in, &rgb_out, k_jt_rgb_bytes);
    try std.testing.expect(mse < k_jt_mse_psnr30_max);
}

test "jpeg_sw decode rejects invalid stream" {
    c.ra8_fake_mmap_reset();
    const bogus = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0x00 };
    var out: [16]u8 = @splat(0);
    var w: u16 = 0;
    var h: u16 = 0;
    const e = c.ra8_jpeg_sw_decode(&bogus, bogus.len, &out, out.len, &w, &h);
    try std.testing.expect(e != c.k_ra8_ok);
}

test "jpeg_sw encode NULL args" {
    c.ra8_fake_mmap_reset();
    const rgb = [_]u8{ 0, 0, 0 };
    var out: [8]u8 = @splat(0);
    var n: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_jpeg_sw_encode(null, 1, 1, 75, &out, 8, &n));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_jpeg_sw_encode(&rgb, 1, 1, 75, null, 8, &n));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_jpeg_sw_encode(&rgb, 1, 1, 75, &out, 8, null));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_jpeg_sw_encode(&rgb, 0, 1, 75, &out, 8, &n));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_jpeg_sw_encode(&rgb, 1, 1, 0, &out, 8, &n));
}

test "jpeg_sw encode rejects undersized out_buf" {
    c.ra8_fake_mmap_reset();
    var rgb_in: [k_jt_rgb_bytes]u8 = @splat(0);
    var tiny: [8]u8 = @splat(0);
    var produced: u32 = k_jpeg_poison_out;
    internalFillGradient(&rgb_in, k_jt_w, k_jt_h);
    const e = c.ra8_jpeg_sw_encode(&rgb_in, k_jt_w, k_jt_h, @intCast(c.k_ra8_jpeg_sw_quality_high), &tiny, tiny.len, &produced);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), e);
    try std.testing.expectEqual(@as(u32, 0), produced);
}

// MC/DC: `width == 0 || height == 0` (2 conditions).
test "jpeg_sw MC/DC encode: w==0 || h==0" {
    c.ra8_fake_mmap_reset();
    var rgb: [k_jt_rgb_bytes]u8 = @splat(0);
    var out: [k_jt_jpeg_cap]u8 = @splat(0);
    var n: u32 = 0;
    internalFillGradient(&rgb, k_jt_w, k_jt_h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_jpeg_sw_encode(&rgb, k_jt_w, k_jt_h, @intCast(c.k_ra8_jpeg_sw_quality_high), &out, k_jt_jpeg_cap, &n));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_jpeg_sw_encode(&rgb, 0, k_jt_h, @intCast(c.k_ra8_jpeg_sw_quality_high), &out, k_jt_jpeg_cap, &n));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_jpeg_sw_encode(&rgb, k_jt_w, 0, @intCast(c.k_ra8_jpeg_sw_quality_high), &out, k_jt_jpeg_cap, &n));
}

// MC/DC: `quality < min || quality > max` (2 conditions).
test "jpeg_sw MC/DC encode: quality<min || quality>max" {
    c.ra8_fake_mmap_reset();
    var rgb: [k_jt_rgb_bytes]u8 = @splat(0);
    var out: [k_jt_jpeg_cap]u8 = @splat(0);
    var n: u32 = 0;
    internalFillGradient(&rgb, k_jt_w, k_jt_h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_jpeg_sw_encode(&rgb, k_jt_w, k_jt_h, @intCast(c.k_ra8_jpeg_sw_quality_high), &out, k_jt_jpeg_cap, &n));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_jpeg_sw_encode(&rgb, k_jt_w, k_jt_h, k_mcdc_jpeg_q_below, &out, k_jt_jpeg_cap, &n));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_jpeg_sw_encode(&rgb, k_jt_w, k_jt_h, k_mcdc_jpeg_q_above, &out, k_jt_jpeg_cap, &n));
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_jpeg_imgdec.c`.

const std = @import("std");
const c = @import("c");

const k_t_w: u32 = 16;
const k_t_h: u32 = 16;
const k_t_bpp: u32 = 3;
const k_t_stride: u32 = k_t_w * k_t_bpp;
const k_t_rgb_bytes: u32 = k_t_w * k_t_h * k_t_bpp;
const k_t_jpeg_cap: usize = 4096;
const k_t_mse_max: u32 = 65;
const k_t_pad_stride: u32 = (k_t_w * k_t_bpp) + 4;
const k_t_short_stride: u32 = 8;
const k_t_byte_mask: u32 = 0xFF;

var s_jpeg: [k_t_jpeg_cap]u8 = @splat(0);
var s_jpeg_len: u32 = 0;
var s_rgb_in: [k_t_rgb_bytes]u8 = @splat(0);
var s_rgb_out: [k_t_rgb_bytes]u8 = @splat(0);
var s_fixture_ready: bool = false;

fn internalFillGradient(rgb: []u8, w: u32, h: u32) void {
    for (0..h) |y| {
        for (0..w) |x| {
            const i = ((y * w) + x) * k_t_bpp;
            rgb[i + 0] = @intCast((x * 16) & k_t_byte_mask);
            rgb[i + 1] = @intCast((y * 16) & k_t_byte_mask);
            rgb[i + 2] = @intCast(((x + y) * 8) & k_t_byte_mask);
        }
    }
}

fn ensureFixture() !void {
    if (s_fixture_ready) return;
    internalFillGradient(&s_rgb_in, k_t_w, k_t_h);
    const enc = c.ra8_jpeg_sw_encode(
        &s_rgb_in,
        @intCast(k_t_w),
        @intCast(k_t_h),
        @intCast(c.k_ra8_jpeg_sw_quality_high),
        &s_jpeg,
        @intCast(k_t_jpeg_cap),
        &s_jpeg_len,
    );
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), enc);
    s_fixture_ready = true;
}

fn internalMse(a: []const u8, b: []const u8, n: u32) u32 {
    var acc: u64 = 0;
    for (0..n) |i| {
        const d: i32 = @as(i32, a[i]) - @as(i32, b[i]);
        acc += @as(u64, @intCast(d * d));
    }
    return @intCast(acc / @as(u64, n));
}

fn internalReq(dst_bytes: u32, dst_stride: u32, want: c.ra8_imgdec_pixel_t) c.ra8_imgdec_req_t {
    return .{
        .bytes = &s_jpeg,
        .byte_count = s_jpeg_len,
        .arena = null,
        .dst = &s_rgb_out,
        .dst_bytes = dst_bytes,
        .dst_stride = dst_stride,
        .format = c.k_ra8_imgdec_format_none,
        .want = want,
    };
}

test "jpeg backend advertises baseline JPEG into packed RGB888 only" {
    try ensureFixture();
    var dec: c.ra8_imgdec_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_jpeg_imgdec_bind(&dec));

    var caps: c.ra8_imgdec_caps_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_get_caps(&dec, &caps));
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_format_jpeg), caps.formats);
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_pixel_rgb888), caps.pixels);
    try std.testing.expectEqual(@as(u32, 0), caps.scratch_bytes);
    try std.testing.expectEqual(@as(u32, 0), caps.scratch_align);
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_dim_max), caps.dim_max);
    try std.testing.expect(!caps.streams);
}

test "jpeg backend opens exactly one format/layout pair" {
    try ensureFixture();
    var dec: c.ra8_imgdec_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_jpeg_imgdec_bind(&dec));

    var ok: bool = false;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_supports(&dec, c.k_ra8_imgdec_format_jpeg, c.k_ra8_imgdec_pixel_rgb888, &ok));
    try std.testing.expect(ok);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_supports(&dec, c.k_ra8_imgdec_format_jpeg, c.k_ra8_imgdec_pixel_rgba8888, &ok));
    try std.testing.expect(!ok);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_supports(&dec, c.k_ra8_imgdec_format_png, c.k_ra8_imgdec_pixel_rgb888, &ok));
    try std.testing.expect(!ok);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_supports(&dec, c.k_ra8_imgdec_format_webp, c.k_ra8_imgdec_pixel_rgb888, &ok));
    try std.testing.expect(!ok);
}

test "a sniffed JPEG decodes and the result describes what was written" {
    try ensureFixture();
    var dec: c.ra8_imgdec_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_jpeg_imgdec_bind(&dec));

    s_rgb_out = @splat(0);
    const req = internalReq(k_t_rgb_bytes, 0, c.k_ra8_imgdec_pixel_rgb888);
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_decode(&dec, &req, &img));

    try std.testing.expectEqual(k_t_w, img.width_px);
    try std.testing.expectEqual(k_t_h, img.height_px);
    try std.testing.expectEqual(k_t_stride, img.stride);
    try std.testing.expectEqual(k_t_rgb_bytes, img.used_bytes);
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_format_jpeg), @as(u32, img.format));
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_pixel_rgb888), @as(u32, img.pixel));
    try std.testing.expect(!img.had_alpha);

    const mse = internalMse(&s_rgb_in, &s_rgb_out, k_t_rgb_bytes);
    try std.testing.expect(mse < k_t_mse_max);
}

test "declaring JPEG reaches the same surface as sniffing it" {
    try ensureFixture();
    var dec: c.ra8_imgdec_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_jpeg_imgdec_bind(&dec));

    s_rgb_out = @splat(0);
    var req = internalReq(k_t_rgb_bytes, 0, c.k_ra8_imgdec_pixel_rgb888);
    req.format = c.k_ra8_imgdec_format_jpeg;
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_decode(&dec, &req, &img));
    try std.testing.expectEqual(k_t_w, img.width_px);
    try std.testing.expectEqual(k_t_rgb_bytes, img.used_bytes);
}

// MC/DC: `(dst_stride != 0) && (dst_stride > stride)` in `libs/ra8_jpeg/src/ra8_jpeg_imgdec.c`.
test "a padded destination stride is refused, not silently ignored" {
    try ensureFixture();
    var dec: c.ra8_imgdec_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_jpeg_imgdec_bind(&dec));
    var img: c.ra8_imgdec_image_t = .{};

    const packed_req = internalReq(k_t_rgb_bytes, 0, c.k_ra8_imgdec_pixel_rgb888);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_decode(&dec, &packed_req, &img));

    const padded = internalReq(k_t_rgb_bytes, k_t_pad_stride, c.k_ra8_imgdec_pixel_rgb888);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.ra8_imgdec_decode(&dec, &padded, &img));
    try std.testing.expectEqual(@as(u32, 0), img.width_px);

    const narrow = internalReq(k_t_rgb_bytes, k_t_short_stride, c.k_ra8_imgdec_pixel_rgb888);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_imgdec_decode(&dec, &narrow, &img));
    try std.testing.expectEqual(@as(u32, 0), img.used_bytes);
}

test "a destination one byte short of the surface is refused" {
    try ensureFixture();
    var dec: c.ra8_imgdec_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_jpeg_imgdec_bind(&dec));

    const req = internalReq(k_t_rgb_bytes - 1, 0, c.k_ra8_imgdec_pixel_rgb888);
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_imgdec_decode(&dec, &req, &img));
    try std.testing.expectEqual(@as(u32, 0), img.used_bytes);
}

test "an RGBA destination is refused before the codec runs" {
    try ensureFixture();
    var dec: c.ra8_imgdec_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_jpeg_imgdec_bind(&dec));

    s_rgb_out = @splat(0);
    const req = internalReq(k_t_rgb_bytes, 0, c.k_ra8_imgdec_pixel_rgba8888);
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.ra8_imgdec_decode(&dec, &req, &img));
    try std.testing.expectEqual(@as(u8, 0), s_rgb_out[0]);
}

test "a PNG declared as JPEG is refused by the codec, not accepted" {
    var dec: c.ra8_imgdec_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_jpeg_imgdec_bind(&dec));

    const png = [_]u8{ 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D };
    const req = c.ra8_imgdec_req_t{
        .bytes = &png,
        .byte_count = png.len,
        .arena = null,
        .dst = &s_rgb_out,
        .dst_bytes = k_t_rgb_bytes,
        .dst_stride = 0,
        .format = c.k_ra8_imgdec_format_jpeg,
        .want = c.k_ra8_imgdec_pixel_rgb888,
    };
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expect(c.ra8_imgdec_decode(&dec, &req, &img) != c.k_ra8_ok);
    try std.testing.expectEqual(@as(u32, 0), img.width_px);
}

test "bind refuses a null handle and binds a stateless one" {
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_jpeg_imgdec_bind(null));

    var dec: c.ra8_imgdec_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_jpeg_imgdec_bind(&dec));
    try std.testing.expect(dec.iface != null);
    try std.testing.expect(dec.ctx == null);

    var again: c.ra8_imgdec_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_jpeg_imgdec_bind(&again));
    try std.testing.expect(again.iface == dec.iface);
}

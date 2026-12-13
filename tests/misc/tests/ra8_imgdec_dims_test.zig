// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_imgdec_dims.c`.

const std = @import("std");
const c = @import("c");

const k_buf_bytes: usize = 64;
const k_png_bytes: u32 = 24;
const k_gif_bytes: u32 = 10;
const k_bmp_bytes: u32 = 26;
const k_webp_bytes: u32 = 30;

const k_png_sig = [8]u8{ 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A };

fn internalMakePng(buf: []u8, chunk_type: *const [4]u8, width: u32, hgt: u32) void {
    @memset(buf[0..k_png_bytes], 0);
    @memcpy(buf[0..8], &k_png_sig);
    buf[11] = 13;
    @memcpy(buf[12..16], chunk_type);
    buf[16] = @truncate(width >> 24);
    buf[17] = @truncate(width >> 16);
    buf[18] = @truncate(width >> 8);
    buf[19] = @truncate(width);
    buf[20] = @truncate(hgt >> 24);
    buf[21] = @truncate(hgt >> 16);
    buf[22] = @truncate(hgt >> 8);
    buf[23] = @truncate(hgt);
}

fn internalMakeWebp(buf: []u8, chunk: *const [4]u8) void {
    @memset(buf[0..k_buf_bytes], 0);
    @memcpy(buf[0..4], "RIFF");
    @memcpy(buf[8..12], "WEBP");
    @memcpy(buf[12..16], chunk);
}

test "PNG geometry comes from a checked IHDR" {
    var buf: [k_buf_bytes]u8 = @splat(0);
    var got: c.ra8_imgdec_geom_t = .{};

    internalMakePng(&buf, "IHDR", 1280, 800);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_dims(&buf, k_png_bytes, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_png, got.format);
    try std.testing.expectEqual(@as(u32, 1280), got.width_px);
    try std.testing.expectEqual(@as(u32, 800), got.height_px);

    // A first chunk that is not IHDR is refused, not read as a size.
    internalMakePng(&buf, "sRGB", 1280, 800);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_imgdec_dims(&buf, k_png_bytes, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, got.format);
    try std.testing.expectEqual(@as(u32, 0), got.width_px);

    // One byte short of the height field.
    internalMakePng(&buf, "IHDR", 4, 4);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_imgdec_dims(&buf, k_png_bytes - 1, &got));
}

test "GIF and BMP geometry" {
    var buf: [k_buf_bytes]u8 = @splat(0);
    var got: c.ra8_imgdec_geom_t = .{};

    @memcpy(buf[0..6], "GIF89a");
    buf[6] = 0x40;
    buf[7] = 0x01;
    buf[8] = 0xF0;
    buf[9] = 0x00;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_dims(&buf, k_gif_bytes, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_gif, got.format);
    try std.testing.expectEqual(@as(u32, 320), got.width_px);
    try std.testing.expectEqual(@as(u32, 240), got.height_px);

    // BITMAPINFOHEADER, height negative: top-down row order, same geometry.
    @memset(&buf, 0);
    @memcpy(buf[0..2], "BM");
    buf[14] = 40;
    buf[18] = 100;
    buf[22] = 0x9C;
    buf[23] = 0xFF;
    buf[24] = 0xFF;
    buf[25] = 0xFF;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_dims(&buf, k_bmp_bytes, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_bmp, got.format);
    try std.testing.expectEqual(@as(u32, 100), got.width_px);
    try std.testing.expectEqual(@as(u32, 100), got.height_px);

    // BITMAPCOREHEADER: the same fields are 16 bits wide.
    @memset(&buf, 0);
    @memcpy(buf[0..2], "BM");
    buf[14] = 12;
    buf[18] = 0x20;
    buf[19] = 0x00;
    buf[20] = 0x10;
    buf[21] = 0x00;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_dims(&buf, 22, &got));
    try std.testing.expectEqual(@as(u32, 32), got.width_px);
    try std.testing.expectEqual(@as(u32, 16), got.height_px);
}

test "WebP geometry from VP8, VP8L and VP8X" {
    var buf: [k_buf_bytes]u8 = @splat(0);
    var got: c.ra8_imgdec_geom_t = .{};

    // Lossy VP8.
    internalMakeWebp(&buf, "VP8 ");
    buf[23] = 0x9D;
    buf[24] = 0x01;
    buf[25] = 0x2A;
    buf[26] = 0x40;
    buf[27] = 0x01;
    buf[28] = 0xF0;
    buf[29] = 0x00;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_dims(&buf, k_webp_bytes, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_webp, got.format);
    try std.testing.expectEqual(@as(u32, 320), got.width_px);
    try std.testing.expectEqual(@as(u32, 240), got.height_px);

    // High two scale bits are not part of the size.
    buf[27] = 0x01 | 0xC0;
    buf[29] = 0x00 | 0xC0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_dims(&buf, k_webp_bytes, &got));
    try std.testing.expectEqual(@as(u32, 320), got.width_px);
    try std.testing.expectEqual(@as(u32, 240), got.height_px);

    // Lossless VP8L: 0x2F, then width-1 and height-1 packed 14 bits each.
    internalMakeWebp(&buf, "VP8L");
    buf[20] = 0x2F;
    const packed_dims: u32 = (319 & 0x3FFF) | ((239 & 0x3FFF) << 14);
    buf[21] = @truncate(packed_dims);
    buf[22] = @truncate(packed_dims >> 8);
    buf[23] = @truncate(packed_dims >> 16);
    buf[24] = @truncate(packed_dims >> 24);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_dims(&buf, 25, &got));
    try std.testing.expectEqual(@as(u32, 320), got.width_px);
    try std.testing.expectEqual(@as(u32, 240), got.height_px);

    // A VP8L payload whose signature byte is wrong is refused.
    buf[20] = 0x2E;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_imgdec_dims(&buf, 25, &got));

    // Extended VP8X: 24-bit canvas minus one, width then height.
    internalMakeWebp(&buf, "VP8X");
    buf[24] = 0x3F;
    buf[25] = 0x01;
    buf[26] = 0x00;
    buf[27] = 0xEF;
    buf[28] = 0x00;
    buf[29] = 0x00;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_dims(&buf, k_webp_bytes, &got));
    try std.testing.expectEqual(@as(u32, 320), got.width_px);
    try std.testing.expectEqual(@as(u32, 240), got.height_px);
}

test "a recognised WebP with an unreadable first chunk is refused" {
    var buf: [k_buf_bytes]u8 = @splat(0);
    var got: c.ra8_imgdec_geom_t = .{};

    internalMakeWebp(&buf, "ALPH");
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_imgdec_dims(&buf, k_webp_bytes, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, got.format);

    var fmt: c.ra8_imgdec_format_t = c.k_ra8_imgdec_format_none;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_sniff(&buf, k_webp_bytes, &fmt));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_webp, fmt);
}

test "JPEG geometry comes from the first real SOF" {
    var buf: [k_buf_bytes]u8 = @splat(0);
    var got: c.ra8_imgdec_geom_t = .{};
    var at: u32 = 0;

    buf[at] = 0xFF;
    at += 1;
    buf[at] = 0xD8;
    at += 1;
    buf[at] = 0xFF;
    at += 1;
    buf[at] = 0xE0;
    at += 1;
    buf[at] = 0x00;
    at += 1;
    buf[at] = 0x08;
    at += 1;
    at += 6;
    buf[at] = 0xFF;
    at += 1;
    buf[at] = 0xC4;
    at += 1;
    buf[at] = 0x00;
    at += 1;
    buf[at] = 0x09;
    at += 1;
    at += 7;
    buf[at] = 0xFF;
    at += 1;
    buf[at] = 0xC0;
    at += 1;
    buf[at] = 0x00;
    at += 1;
    buf[at] = 0x11;
    at += 1;
    buf[at] = 0x08;
    at += 1;
    buf[at] = 0x01;
    at += 1;
    buf[at] = 0xE0;
    at += 1;
    buf[at] = 0x02;
    at += 1;
    buf[at] = 0x80;
    at += 1;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_dims(&buf, at, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_jpeg, got.format);
    try std.testing.expectEqual(@as(u32, 640), got.width_px);
    try std.testing.expectEqual(@as(u32, 480), got.height_px);
}

test "a JPEG whose scan starts before any SOF is refused" {
    var buf: [k_buf_bytes]u8 = @splat(0);
    var got: c.ra8_imgdec_geom_t = .{};

    buf[0] = 0xFF;
    buf[1] = 0xD8;
    buf[2] = 0xFF;
    buf[3] = 0xDA;
    buf[4] = 0x00;
    buf[5] = 0x08;

    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_imgdec_dims(&buf, 12, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, got.format);
    try std.testing.expectEqual(@as(u32, 0), got.width_px);
}

test "null, empty and unrecognised inputs" {
    var buf: [k_buf_bytes]u8 = @splat(0);
    var got: c.ra8_imgdec_geom_t = .{
        .format = c.k_ra8_imgdec_format_png,
        .width_px = 7,
        .height_px = 7,
    };

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_dims(null, 8, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, got.format);
    try std.testing.expectEqual(@as(u32, 0), got.width_px);
    try std.testing.expectEqual(@as(u32, 0), got.height_px);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_dims(&buf, 8, null));

    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_imgdec_dims(&buf, 0, &got));
    @memcpy(buf[0..12], "not an image");
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_imgdec_dims(&buf, 12, &got));
}

test "a declared dimension outside the fabric's bounds is refused" {
    var buf: [k_buf_bytes]u8 = @splat(0);
    var got: c.ra8_imgdec_geom_t = .{};

    internalMakePng(&buf, "IHDR", 0, 480);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_imgdec_dims(&buf, k_png_bytes, &got));

    internalMakePng(&buf, "IHDR", 640, 0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_imgdec_dims(&buf, k_png_bytes, &got));

    internalMakePng(&buf, "IHDR", c.k_ra8_imgdec_dim_max + 1, 480);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_imgdec_dims(&buf, k_png_bytes, &got));
    try std.testing.expectEqual(@as(u32, 0), got.width_px);

    internalMakePng(&buf, "IHDR", c.k_ra8_imgdec_dim_max, 1);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_dims(&buf, k_png_bytes, &got));
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_dim_max), got.width_px);
}

test "the published read window covers every fixed-offset container" {
    try std.testing.expectEqual(@as(u32, 30), c.k_ra8_imgdec_dims_bytes);

    var buf: [c.k_ra8_imgdec_dims_bytes]u8 = @splat(0);
    var got: c.ra8_imgdec_geom_t = .{};

    @memcpy(buf[0..4], "RIFF");
    @memcpy(buf[8..12], "WEBP");
    @memcpy(buf[12..16], "VP8 ");
    buf[23] = 0x9D;
    buf[24] = 0x01;
    buf[25] = 0x2A;
    buf[26] = 0x01;
    buf[28] = 0x01;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_dims(&buf, c.k_ra8_imgdec_dims_bytes, &got));
    try std.testing.expectEqual(@as(u32, 1), got.width_px);
    try std.testing.expectEqual(@as(u32, 1), got.height_px);
}

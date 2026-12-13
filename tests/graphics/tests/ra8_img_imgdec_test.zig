// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_img_imgdec.c`.

const std = @import("std");
const c = @import("c");

const k_t_w: u32 = 2;
const k_t_h: u32 = 2;
const k_t_rgb: u32 = 3;
const k_t_grey: u32 = 1;
const k_t_pool: usize = 65536;
const k_t_dst: usize = 256;
const k_t_pad_stride: u32 = 10;
const k_t_thin_pool: u32 = 8;

const s_bmp = [_]u8{
    0x42, 0x4D, 0x46, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x36, 0x00,
    0x00, 0x00, 0x28, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x02, 0x00,
    0x00, 0x00, 0x01, 0x00, 0x18, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00,
    0x00, 0x00, 0x13, 0x0B, 0x00, 0x00, 0x13, 0x0B, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0x00, 0x00, 0x00, 0xFF, 0x00,
    0x00, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x00,
};

const s_gif = [_]u8{
    0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x02, 0x00, 0x02, 0x00, 0x81, 0x00,
    0x00, 0xFF, 0x00, 0x00, 0x00, 0xFF, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF,
    0xFF, 0x2C, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x02, 0x00, 0x00, 0x02,
    0x03, 0x44, 0x34, 0x05, 0x00,
};

const s_png = [_]u8{
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x02,
    0x08, 0x02, 0x00, 0x00, 0x00, 0xFD, 0xD4, 0x9A, 0x73, 0x00, 0x00, 0x00,
    0x19, 0x49, 0x44, 0x41, 0x54, 0x78, 0x01, 0x01, 0x0E, 0x00, 0xF1, 0xFF,
    0x00, 0xFF, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0xFF, 0x00,
    0xFF, 0x00, 0x2D, 0xE0, 0x05, 0xFB, 0xDF, 0xA2, 0xE5, 0x83, 0x00, 0x00,
    0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
};

var s_pool: [k_t_pool]u8 = @splat(0);
var s_dst: [k_t_dst]u8 = @splat(0);
var s_arena: c.ra8_img_arena_t = .{};

fn internalBind(dec: *c.ra8_imgdec_t) !void {
    s_arena = .{
        .base = &s_pool,
        .cap = k_t_pool,
        .offset = 0,
        .live = 0,
        .high_water = 0,
    };
    s_dst = @splat(0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_img_imgdec_bind(dec, &s_arena));
}

fn internalReq(
    bytes: []const u8,
    format: c.ra8_imgdec_format_t,
    want: c.ra8_imgdec_pixel_t,
) c.ra8_imgdec_req_t {
    return .{
        .bytes = bytes.ptr,
        .byte_count = @intCast(bytes.len),
        .arena = null,
        .dst = &s_dst,
        .dst_bytes = k_t_dst,
        .dst_stride = 0,
        .format = format,
        .want = want,
    };
}

test "caps advertise what stb really decodes, never TGA or JPEG" {
    var dec: c.ra8_imgdec_t = .{};
    try internalBind(&dec);

    var caps: c.ra8_imgdec_caps_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_get_caps(&dec, &caps));

    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_format_gif), caps.formats & c.k_ra8_imgdec_format_gif);
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_format_bmp), caps.formats & c.k_ra8_imgdec_format_bmp);
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_format_png), caps.formats & c.k_ra8_imgdec_format_png);
    try std.testing.expectEqual(@as(u32, 0), caps.formats & c.k_ra8_imgdec_format_jpeg);
    try std.testing.expectEqual(@as(u32, 0), caps.formats & c.k_ra8_imgdec_format_tga);
    try std.testing.expectEqual(@as(u32, 0), caps.formats & c.k_ra8_imgdec_format_webp);

    try std.testing.expectEqual(@as(u32, 0), caps.scratch_bytes);
    try std.testing.expect(!caps.streams);
}

test "a BMP decodes to RGB888 and reports its surface" {
    var dec: c.ra8_imgdec_t = .{};
    try internalBind(&dec);

    const req = internalReq(&s_bmp, c.k_ra8_imgdec_format_bmp, c.k_ra8_imgdec_pixel_rgb888);
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_decode(&dec, &req, &img));

    try std.testing.expectEqual(k_t_w, img.width_px);
    try std.testing.expectEqual(k_t_h, img.height_px);
    try std.testing.expectEqual(k_t_w * k_t_rgb, img.stride);
    try std.testing.expectEqual(k_t_w * k_t_h * k_t_rgb, img.used_bytes);
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_format_bmp), @as(u32, img.format));
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_pixel_rgb888), @as(u32, img.pixel));
    try std.testing.expect(!img.had_alpha);

    try std.testing.expectEqual(@as(u8, 0xFF), s_dst[0]);
    try std.testing.expectEqual(@as(u8, 0x00), s_dst[1]);
    try std.testing.expectEqual(@as(u8, 0x00), s_dst[2]);
    try std.testing.expectEqual(@as(u8, 0xFF), s_dst[3]);
    try std.testing.expectEqual(@as(u8, 0xFF), s_dst[4]);
    try std.testing.expectEqual(@as(u8, 0xFF), s_dst[5]);
    try std.testing.expectEqual(@as(u8, 0x00), s_dst[6]);
    try std.testing.expectEqual(@as(u8, 0x00), s_dst[7]);
    try std.testing.expectEqual(@as(u8, 0xFF), s_dst[8]);

    try std.testing.expectEqual(@as(usize, 0), s_arena.offset);
    try std.testing.expectEqual(@as(u32, 0), s_arena.live);
}

test "a GIF decodes through the shared header probe" {
    var dec: c.ra8_imgdec_t = .{};
    try internalBind(&dec);

    const req = internalReq(&s_gif, c.k_ra8_imgdec_format_gif, c.k_ra8_imgdec_pixel_rgba8888);
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_decode(&dec, &req, &img));

    try std.testing.expectEqual(k_t_w, img.width_px);
    try std.testing.expectEqual(k_t_h, img.height_px);
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_format_gif), @as(u32, img.format));
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_pixel_rgba8888), @as(u32, img.pixel));
    try std.testing.expect(img.had_alpha);

    try std.testing.expectEqual(@as(u8, 0xFF), s_dst[0]);
    try std.testing.expectEqual(@as(u8, 0x00), s_dst[1]);
    try std.testing.expectEqual(@as(u8, 0x00), s_dst[2]);
    try std.testing.expectEqual(@as(u8, 0xFF), s_dst[3]);
    try std.testing.expectEqual(@as(u8, 0x00), s_dst[4]);
    try std.testing.expectEqual(@as(u8, 0xFF), s_dst[5]);
}

test "a PNG decodes through the advertised backend" {
    var dec: c.ra8_imgdec_t = .{};
    try internalBind(&dec);

    const req = internalReq(&s_png, c.k_ra8_imgdec_format_png, c.k_ra8_imgdec_pixel_rgb888);
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_decode(&dec, &req, &img));

    try std.testing.expectEqual(k_t_w, img.width_px);
    try std.testing.expectEqual(k_t_h, img.height_px);
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_format_png), @as(u32, img.format));
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_pixel_rgb888), @as(u32, img.pixel));
    try std.testing.expect(!img.had_alpha);

    try std.testing.expectEqual(@as(u8, 0xFF), s_dst[0]);
    try std.testing.expectEqual(@as(u8, 0x00), s_dst[1]);
    try std.testing.expectEqual(@as(u8, 0x00), s_dst[2]);
    try std.testing.expectEqual(@as(u8, 0xFF), s_dst[3]);
    try std.testing.expectEqual(@as(u8, 0xFF), s_dst[4]);
    try std.testing.expectEqual(@as(u8, 0xFF), s_dst[5]);

    const row1: usize = k_t_w * k_t_rgb;
    try std.testing.expectEqual(@as(u8, 0x00), s_dst[row1 + 0]);
    try std.testing.expectEqual(@as(u8, 0x00), s_dst[row1 + 1]);
    try std.testing.expectEqual(@as(u8, 0xFF), s_dst[row1 + 2]);
    try std.testing.expectEqual(@as(u8, 0x00), s_dst[row1 + 3]);
    try std.testing.expectEqual(@as(u8, 0xFF), s_dst[row1 + 4]);
    try std.testing.expectEqual(@as(u8, 0x00), s_dst[row1 + 5]);

    try std.testing.expectEqual(@as(usize, 0), s_arena.offset);
    try std.testing.expectEqual(@as(u32, 0), s_arena.live);
}

test "a PNG declared as a BMP is refused, not decoded" {
    var dec: c.ra8_imgdec_t = .{};
    try internalBind(&dec);

    const as_bmp = internalReq(&s_png, c.k_ra8_imgdec_format_bmp, c.k_ra8_imgdec_pixel_rgb888);
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.ra8_imgdec_decode(&dec, &as_bmp, &img));

    const swapped = internalReq(&s_gif, c.k_ra8_imgdec_format_bmp, c.k_ra8_imgdec_pixel_rgb888);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.ra8_imgdec_decode(&dec, &swapped, &img));
}

test "a padded stride is honoured and a short one refused" {
    var dec: c.ra8_imgdec_t = .{};
    try internalBind(&dec);

    var padded = internalReq(&s_bmp, c.k_ra8_imgdec_format_bmp, c.k_ra8_imgdec_pixel_rgb888);
    padded.dst_stride = k_t_pad_stride;
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_decode(&dec, &padded, &img));
    try std.testing.expectEqual(k_t_pad_stride, img.stride);
    try std.testing.expectEqual(@as(u8, 0x00), s_dst[k_t_pad_stride + 0]);
    try std.testing.expectEqual(@as(u8, 0x00), s_dst[k_t_pad_stride + 1]);
    try std.testing.expectEqual(@as(u8, 0xFF), s_dst[k_t_pad_stride + 2]);

    var thin = padded;
    thin.dst_stride = 1;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_imgdec_decode(&dec, &thin, &img));
}

test "a destination too small is refused and the arena stays empty" {
    var dec: c.ra8_imgdec_t = .{};
    try internalBind(&dec);

    var req = internalReq(&s_bmp, c.k_ra8_imgdec_format_bmp, c.k_ra8_imgdec_pixel_rgb888);
    req.dst_bytes = (k_t_w * k_t_h * k_t_rgb) - 1;
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_imgdec_decode(&dec, &req, &img));

    try std.testing.expectEqual(@as(usize, 0), s_arena.offset);
    try std.testing.expectEqual(@as(u32, 0), s_arena.live);

    req.dst_bytes = k_t_w * k_t_h * k_t_rgb;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_decode(&dec, &req, &img));
}

test "an arena too small reports a shortage and drains" {
    var dec: c.ra8_imgdec_t = .{};
    try internalBind(&dec);
    s_arena.cap = k_t_thin_pool;

    const req = internalReq(&s_bmp, c.k_ra8_imgdec_format_bmp, c.k_ra8_imgdec_pixel_rgb888);
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.ra8_imgdec_decode(&dec, &req, &img));
    try std.testing.expectEqual(@as(usize, 0), s_arena.offset);
    try std.testing.expectEqual(@as(u32, 0), s_arena.live);
}

test "grey8 is advertised and really decodes" {
    var dec: c.ra8_imgdec_t = .{};
    try internalBind(&dec);

    var ok: bool = false;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_supports(&dec, c.k_ra8_imgdec_format_bmp, c.k_ra8_imgdec_pixel_grey8, &ok));
    try std.testing.expect(ok);

    const req = internalReq(&s_bmp, c.k_ra8_imgdec_format_bmp, c.k_ra8_imgdec_pixel_grey8);
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_decode(&dec, &req, &img));
    try std.testing.expectEqual(k_t_w * k_t_grey, img.stride);
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_pixel_grey8), @as(u32, img.pixel));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_supports(&dec, c.k_ra8_imgdec_format_jpeg, c.k_ra8_imgdec_pixel_rgb888, &ok));
    try std.testing.expect(!ok);
}

test "bind refuses a null handle and a null arena" {
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_img_imgdec_bind(null, &s_arena));

    var dec: c.ra8_imgdec_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_img_imgdec_bind(&dec, null));
    try std.testing.expect(dec.iface == null);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_img_imgdec_bind(&dec, &s_arena));
    try std.testing.expect(dec.iface != null);
    try std.testing.expect(dec.ctx == @as(?*anyopaque, @ptrCast(&s_arena)));

    var again: c.ra8_imgdec_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_img_imgdec_bind(&again, &s_arena));
    try std.testing.expect(again.iface == dec.iface);
}

test "decoding into a caller prefix in the arena preserves it" {
    var dec: c.ra8_imgdec_t = .{};
    try internalBind(&dec);

    const need: u32 = k_t_w * k_t_h * k_t_rgb;
    const prefix_keep: u32 = 8;
    const prefix_dst = &s_pool[prefix_keep];
    @memset(s_pool[0 .. prefix_keep + need + 16], 0x5A);
    s_arena.offset = prefix_keep + need;
    s_arena.live = 1;
    s_arena.high_water = s_arena.offset;

    var req = internalReq(&s_png, c.k_ra8_imgdec_format_png, c.k_ra8_imgdec_pixel_rgb888);
    req.dst = prefix_dst;
    req.dst_bytes = need;
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_imgdec_decode(&dec, &req, &img));

    for (0..prefix_keep) |i| {
        try std.testing.expectEqual(@as(u8, 0x5A), s_pool[i]);
    }
    const dst_slice = s_pool[prefix_keep .. prefix_keep + need];
    try std.testing.expectEqual(@as(u8, 0xFF), dst_slice[0]);
    try std.testing.expectEqual(@as(u8, 0x00), dst_slice[1]);
    try std.testing.expectEqual(@as(u8, 0x00), dst_slice[2]);
    try std.testing.expectEqual(@as(u8, 0xFF), dst_slice[3]);
    try std.testing.expectEqual(@as(u8, 0xFF), dst_slice[4]);
    try std.testing.expectEqual(@as(u8, 0xFF), dst_slice[5]);
    try std.testing.expectEqual(@as(usize, prefix_keep + need), s_arena.offset);
    try std.testing.expectEqual(@as(u32, 1), s_arena.live);
    try std.testing.expect(s_arena.high_water > s_arena.offset);
}

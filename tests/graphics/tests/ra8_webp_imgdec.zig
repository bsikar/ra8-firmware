// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_webp_imgdec`.

const std = @import("std");
const c = @import("graphics_api");

const t_scratch_log2: u5 = 20;
const t_dim: u32 = 8;
const t_bpp: u32 = 4;
const t_stride: u32 = t_dim * t_bpp;
const t_fb: u32 = t_dim * t_stride;
const t_pad: u32 = 16;
const t_pad_stride: u32 = t_stride + t_pad;
const t_pad_fb: u32 = t_dim * t_pad_stride;
const t_wide_dim: u32 = 8200;
const t_opaque: u8 = 255;

const webp_lossless = [_]u8{
    0x52, 0x49, 0x46, 0x46, 0x2C, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56,
    0x50, 0x38, 0x4C, 0x1F, 0x00, 0x00, 0x00, 0x2F, 0x07, 0xC0, 0x01, 0x00, 0xCD,
    0x65, 0x44, 0xFF, 0x63, 0x17, 0x85, 0x28, 0x78, 0xFF, 0x03, 0x42, 0x02, 0xC2,
    0x14, 0xFF, 0x77, 0x6A, 0x0E, 0x0C, 0x48, 0xC4, 0x04, 0x80, 0xAD, 0x0D, 0x00,
};

const webp_lossy = [_]u8{
    0x52, 0x49, 0x46, 0x46, 0x4C, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56, 0x50,
    0x38, 0x20, 0x40, 0x00, 0x00, 0x00, 0xD0, 0x01, 0x00, 0x9D, 0x01, 0x2A, 0x08, 0x00,
    0x08, 0x00, 0x01, 0x40, 0x26, 0x25, 0xA8, 0x02, 0x74, 0x01, 0x0F, 0x0C, 0x06, 0xC5,
    0xE0, 0x00, 0xFE, 0xFC, 0xD2, 0xFE, 0x92, 0x7B, 0xB2, 0xF7, 0x72, 0xC7, 0x79, 0xA0,
    0xF3, 0x66, 0x26, 0x95, 0xF3, 0x4F, 0xFF, 0xF5, 0x1F, 0xCD, 0x05, 0xC9, 0x25, 0xFE,
    0xFF, 0x9F, 0xB4, 0x46, 0x43, 0xFF, 0x80, 0xFF, 0xA2, 0x97, 0x0C, 0x00, 0x00, 0x00,
};

const webp_wide = [_]u8{
    0x52, 0x49, 0x46, 0x46, 0x18, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56, 0x50, 0x38, 0x4C,
    0x0C, 0x00, 0x00, 0x00, 0x2F, 0x07, 0x60, 0x00, 0x00, 0x28, 0x45, 0x15, 0xEA, 0xD1, 0xFF, 0x00,
};

const png_head = [_]u8{
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0x00, 0x08, 0x08, 0x06, 0x00, 0x00, 0x00, 0x00,
};

var scratch: [1 << t_scratch_log2]u8 align(16) = @splat(0);
var state_dst: [t_pad_fb]u8 = @splat(0);

fn freshArena() c.Ra8WebpArena {
    return .{
        .base = &scratch,
        .cap = scratch.len,
        .offset = 0,
        .live = 0,
    };
}

fn reqHelper(bytes: []const u8, stride: u32, cap: u32) c.FwImgdecReq {
    return .{
        .bytes = bytes.ptr,
        .byte_count = @intCast(bytes.len),
        .arena = null,
        .dst = &state_dst,
        .dst_bytes = cap,
        .dst_stride = stride,
        .format = c.k_ra8_imgdec_format_webp,
        .want = c.k_ra8_imgdec_pixel_rgba8888,
    };
}

test "bind refuses a null handle and a null scratch" {
    var arena = freshArena();
    var dec: c.FwImgdec = .{};

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_webp_imgdec_bind(null, &arena));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_webp_imgdec_bind(&dec, null));
    try std.testing.expect(dec.iface == null);
    try std.testing.expect(dec.ctx == null);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_webp_imgdec_bind(&dec, &arena));
    try std.testing.expect(dec.iface != null);
    try std.testing.expectEqual(@intFromPtr(&arena), @intFromPtr(dec.ctx));
}

test "the advertised matrix is WebP into RGBA8888 alone" {
    var arena = freshArena();
    var dec: c.FwImgdec = .{};
    var caps: c.FwImgdecCaps = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_webp_imgdec_bind(&dec, &arena));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_get_caps(&dec, &caps));

    try std.testing.expectEqual(c.k_ra8_imgdec_format_webp, caps.formats);
    try std.testing.expectEqual(c.k_ra8_imgdec_pixel_rgba8888, caps.pixels);
    try std.testing.expectEqual(@as(u32, 0), caps.scratch_bytes);
    try std.testing.expectEqual(@as(u32, 0), caps.scratch_align);
    try std.testing.expectEqual(c.k_ra8_webp_max_dim, caps.dim_max);
    try std.testing.expect(!caps.streams);
}

test "the seam answers only the pair this backend opens" {
    var arena = freshArena();
    var dec: c.FwImgdec = .{};
    var ok: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_webp_imgdec_bind(&dec, &arena));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_imgdec_supports(&dec, c.k_ra8_imgdec_format_webp, c.k_ra8_imgdec_pixel_rgba8888, &ok),
    );
    try std.testing.expect(ok);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_imgdec_supports(&dec, c.k_ra8_imgdec_format_webp, c.k_ra8_imgdec_pixel_rgb888, &ok),
    );
    try std.testing.expect(!ok);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_imgdec_supports(&dec, c.k_ra8_imgdec_format_jpeg, c.k_ra8_imgdec_pixel_rgba8888, &ok),
    );
    try std.testing.expect(!ok);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_imgdec_supports(&dec, c.k_ra8_imgdec_format_gif, c.k_ra8_imgdec_pixel_rgba8888, &ok),
    );
    try std.testing.expect(!ok);
}

test "a lossless WebP decodes bit-exact through the seam" {
    var arena = freshArena();
    var dec: c.FwImgdec = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_webp_imgdec_bind(&dec, &arena));

    const req = reqHelper(&webp_lossless, 0, t_fb);
    var out: c.FwImgdecImage = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_decode(&dec, &req, &out));

    try std.testing.expectEqual(t_dim, out.width_px);
    try std.testing.expectEqual(t_dim, out.height_px);
    try std.testing.expectEqual(t_stride, out.stride);
    try std.testing.expectEqual(t_fb, out.used_bytes);
    try std.testing.expectEqual(c.k_ra8_imgdec_format_webp, out.format);
    try std.testing.expectEqual(c.k_ra8_imgdec_pixel_rgba8888, out.pixel);

    for (0..t_dim) |y| {
        for (0..t_dim) |x| {
            const px = state_dst[y * t_stride + x * t_bpp ..][0..t_bpp];
            try std.testing.expectEqual(@as(u8, @intCast((x * 32) & 255)), px[0]);
            try std.testing.expectEqual(@as(u8, @intCast((y * 32) & 255)), px[1]);
            try std.testing.expectEqual(@as(u8, @intCast(((x + y) * 16) & 255)), px[2]);
            try std.testing.expectEqual(t_opaque, px[3]);
        }
    }
    try std.testing.expectEqual(@as(usize, 0), arena.live);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
}

test "the lossy bitstream decodes through the same seam" {
    var arena = freshArena();
    var dec: c.FwImgdec = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_webp_imgdec_bind(&dec, &arena));

    const req = reqHelper(&webp_lossy, 0, t_fb);
    var out: c.FwImgdecImage = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_decode(&dec, &req, &out));
    try std.testing.expectEqual(t_dim, out.width_px);
    try std.testing.expectEqual(t_dim, out.height_px);
    try std.testing.expect(!out.had_alpha);
    try std.testing.expectEqual(@as(usize, 0), arena.live);
}

test "a padded stride is honoured and its pad excluded" {
    var arena = freshArena();
    var dec: c.FwImgdec = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_webp_imgdec_bind(&dec, &arena));

    const req = reqHelper(&webp_lossless, t_pad_stride, t_pad_fb);
    var out: c.FwImgdecImage = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_decode(&dec, &req, &out));

    try std.testing.expectEqual(t_pad_stride, out.stride);
    try std.testing.expectEqual((t_dim - 1) * t_pad_stride + t_stride, out.used_bytes);
    for (0..t_dim) |y| {
        const row = state_dst[y * t_pad_stride ..][0..t_pad_stride];
        try std.testing.expectEqual(@as(u8, 0), row[0]);
        try std.testing.expectEqual(@as(u8, @intCast((y * 32) & 255)), row[1]);
    }
}

test "a PNG declared as WebP is refused" {
    var arena = freshArena();
    var dec: c.FwImgdec = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_webp_imgdec_bind(&dec, &arena));

    const req = reqHelper(&png_head, 0, t_fb);
    var out: c.FwImgdecImage = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.fw_imgdec_decode(&dec, &req, &out));
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
}

test "a frame past the per-axis cap is refused on the header" {
    var arena = freshArena();
    var dec: c.FwImgdec = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_webp_imgdec_bind(&dec, &arena));

    comptime {
        std.debug.assert(t_wide_dim > c.k_ra8_webp_max_dim);
    }
    const req = reqHelper(&webp_wide, 0, t_fb);
    var out: c.FwImgdecImage = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_imgdec_decode(&dec, &req, &out));
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
}

test "a short destination and a thin stride are refused" {
    var arena = freshArena();
    var dec: c.FwImgdec = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_webp_imgdec_bind(&dec, &arena));
    var out: c.FwImgdecImage = .{};

    const short_dst = reqHelper(&webp_lossless, 0, t_fb - 1);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_imgdec_decode(&dec, &short_dst, &out));

    const thin_stride = reqHelper(&webp_lossless, t_stride - 1, t_fb);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_imgdec_decode(&dec, &thin_stride, &out));
}

test "the pre-decode query answers without touching the arena" {
    var arena = freshArena();
    var dec: c.FwImgdec = .{};
    var geom: c.FwImgdecGeom = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_webp_imgdec_bind(&dec, &arena));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_imgdec_probe(&dec, &webp_lossless, webp_lossless.len, &geom),
    );
    try std.testing.expectEqual(c.k_ra8_imgdec_format_webp, geom.format);
    try std.testing.expectEqual(t_dim, geom.width_px);
    try std.testing.expectEqual(t_dim, geom.height_px);

    try std.testing.expect(c.k_ra8_ok != c.fw_imgdec_probe(&dec, &png_head, png_head.len, &geom));
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
}

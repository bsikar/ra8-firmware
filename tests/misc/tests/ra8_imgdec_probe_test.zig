// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_imgdec_probe.c`.

const std = @import("std");
const c = @import("c");

const k_src_bytes: u32 = 32;
const k_wide_dim: u32 = 4096;
const k_tight_dim: u32 = 32;
const k_png_w: u32 = 64;
const k_png_h: u32 = 48;
const k_short_len: u32 = 8;

const FakeBackend = struct {
    formats: u32 = 0,
    pixels: u32 = 0,
    dim_max: u32 = 0,
    caps_calls: u32 = 0,
    decode_calls: u32 = 0,
};

fn internalFakeCaps(ctx: ?*anyopaque, out: [*c]c.ra8_imgdec_caps_t) callconv(.c) c.ra8_err_t {
    const be: *FakeBackend = @ptrCast(@alignCast(ctx.?));
    be.caps_calls += 1;
    out.*.formats = be.formats;
    out.*.pixels = be.pixels;
    out.*.scratch_bytes = 0;
    out.*.scratch_align = 0;
    out.*.dim_max = be.dim_max;
    out.*.streams = false;
    return c.k_ra8_ok;
}

fn internalFakeDecode(
    ctx: ?*anyopaque,
    req: [*c]const c.ra8_imgdec_req_t,
    out: [*c]c.ra8_imgdec_image_t,
) callconv(.c) c.ra8_err_t {
    const be: *FakeBackend = @ptrCast(@alignCast(ctx.?));
    be.decode_calls += 1;
    _ = req;
    _ = out;
    return c.k_ra8_err_not_supported;
}

const s_fake_iface: c.ra8_imgdec_iface_t = .{
    .get_caps = internalFakeCaps,
    .decode = internalFakeDecode,
};

fn internalBrokenCaps(ctx: ?*anyopaque, out: [*c]c.ra8_imgdec_caps_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    out.*.formats = 0;
    out.*.pixels = c.k_ra8_imgdec_pixel_rgba8888;
    out.*.scratch_bytes = 0;
    out.*.scratch_align = 0;
    out.*.dim_max = k_wide_dim;
    out.*.streams = false;
    return c.k_ra8_ok;
}

const s_broken_iface: c.ra8_imgdec_iface_t = .{
    .get_caps = internalBrokenCaps,
    .decode = internalFakeDecode,
};

const s_png = [k_src_bytes]u8{
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00, 0x30,
    0x08, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
};

fn pad32(prefix: []const u8) [k_src_bytes]u8 {
    var out: [k_src_bytes]u8 = @splat(0);
    @memcpy(out[0..prefix.len], prefix);
    return out;
}

const s_gif = pad32(&.{
    0x47, 0x49, 0x46, 0x38, 0x39, 0x61,
    0x40, 0x00, 0x30, 0x00,
});

const s_junk = pad32(&.{
    0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88,
    0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x00,
});

const s_riff_wave = pad32(&.{
    0x52, 0x49, 0x46, 0x46,
    0x10, 0x00, 0x00, 0x00,
    0x57, 0x41, 0x56, 0x45,
    0x66, 0x6D, 0x74, 0x20,
});

fn internalBind(be: *FakeBackend, formats: u32, dim_max: u32) c.ra8_imgdec_t {
    be.formats = formats;
    be.pixels = c.k_ra8_imgdec_pixel_rgb888;
    be.dim_max = dim_max;
    be.caps_calls = 0;
    be.decode_calls = 0;
    return .{ .iface = &s_fake_iface, .ctx = be };
}

test "a probe answers the container and its declared size" {
    var be: FakeBackend = .{};
    const dec = internalBind(&be, c.k_ra8_imgdec_format_png, k_wide_dim);

    var geom: c.ra8_imgdec_geom_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_probe(&dec, &s_png, k_src_bytes, &geom));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_png, geom.format);
    try std.testing.expectEqual(k_png_w, geom.width_px);
    try std.testing.expectEqual(k_png_h, geom.height_px);
    try std.testing.expectEqual(@as(u32, 0), be.decode_calls);
}

test "a container the backend does not open is refused, not described" {
    var be: FakeBackend = .{};
    const dec = internalBind(&be, c.k_ra8_imgdec_format_png, k_wide_dim);

    var geom: c.ra8_imgdec_geom_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_imgdec_probe(&dec, &s_gif, k_src_bytes, &geom),
    );
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, geom.format);
    try std.testing.expectEqual(@as(u32, 0), geom.width_px);
    try std.testing.expectEqual(@as(u32, 0), geom.height_px);

    var gif_be: FakeBackend = .{};
    const gif_dec = internalBind(&gif_be, c.k_ra8_imgdec_format_gif, k_wide_dim);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_probe(&gif_dec, &s_gif, k_src_bytes, &geom));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_gif, geom.format);
    try std.testing.expectEqual(k_png_w, geom.width_px);
}

test "a size past this backend's own dim_max is refused" {
    var tight: FakeBackend = .{};
    const narrow = internalBind(&tight, c.k_ra8_imgdec_format_png, k_tight_dim);

    var geom: c.ra8_imgdec_geom_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_imgdec_probe(&narrow, &s_png, k_src_bytes, &geom),
    );
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, geom.format);

    var only_wide: [k_src_bytes]u8 = s_png;
    only_wide[23] = 0x10;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_imgdec_probe(&narrow, &only_wide, k_src_bytes, &geom),
    );

    var only_tall: [k_src_bytes]u8 = s_png;
    only_tall[19] = 0x10;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_imgdec_probe(&narrow, &only_tall, k_src_bytes, &geom),
    );

    var small: [k_src_bytes]u8 = s_png;
    small[19] = 0x10;
    small[23] = 0x10;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_probe(&narrow, &small, k_src_bytes, &geom));
    try std.testing.expectEqual(@as(u32, 16), geom.width_px);
    try std.testing.expectEqual(@as(u32, 16), geom.height_px);
}

test "bytes the seam cannot open are not_supported, as a decode says" {
    var be: FakeBackend = .{};
    const dec = internalBind(
        &be,
        c.k_ra8_imgdec_format_png | c.k_ra8_imgdec_format_webp,
        k_wide_dim,
    );

    var geom: c.ra8_imgdec_geom_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_imgdec_probe(&dec, &s_junk, k_src_bytes, &geom),
    );
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, geom.format);

    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_imgdec_probe(&dec, &s_riff_wave, k_src_bytes, &geom),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_imgdec_probe(&dec, &s_png, k_short_len, &geom),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        c.ra8_imgdec_dims(&s_junk, k_src_bytes, &geom),
    );

    try std.testing.expectEqual(@as(u32, 0), be.decode_calls);
}

test "an unbound or unusable backend is caught before the bytes are read" {
    var geom: c.ra8_imgdec_geom_t = .{};

    const unbound: c.ra8_imgdec_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_imgdec_probe(&unbound, &s_png, k_src_bytes, &geom),
    );
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, geom.format);

    var broken_ctx: FakeBackend = .{};
    const broken: c.ra8_imgdec_t = .{ .iface = &s_broken_iface, .ctx = &broken_ctx };
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.ra8_imgdec_probe(&broken, &s_png, k_src_bytes, &geom),
    );

    const s_caps_only: c.ra8_imgdec_iface_t = .{ .get_caps = internalFakeCaps };
    var caps_ctx: FakeBackend = .{};
    _ = internalBind(&caps_ctx, c.k_ra8_imgdec_format_png, k_wide_dim);
    const caps_only: c.ra8_imgdec_t = .{ .iface = &s_caps_only, .ctx = &caps_ctx };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_probe(&caps_only, &s_png, k_src_bytes, &geom));
    try std.testing.expectEqual(k_png_w, geom.width_px);
}

test "every pointer and an empty buffer are refused, and out is cleared" {
    var be: FakeBackend = .{};
    const dec = internalBind(&be, c.k_ra8_imgdec_format_png, k_wide_dim);

    var geom: c.ra8_imgdec_geom_t = .{
        .format = c.k_ra8_imgdec_format_webp,
        .width_px = 7,
        .height_px = 9,
    };

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_probe(null, &s_png, k_src_bytes, &geom));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_probe(&dec, null, k_src_bytes, &geom));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_probe(&dec, &s_png, k_src_bytes, null));

    try std.testing.expectEqual(@as(u32, 7), geom.width_px);

    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_imgdec_probe(&dec, &s_png, 0, &geom));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, geom.format);
    try std.testing.expectEqual(@as(u32, 0), geom.width_px);
    try std.testing.expectEqual(@as(u32, 0), geom.height_px);
    try std.testing.expectEqual(@as(u32, 0), be.decode_calls);
}

test "the probe answers about the image, ra8_imgdec_supports about the layout" {
    var be: FakeBackend = .{};
    const dec = internalBind(&be, c.k_ra8_imgdec_format_png, k_wide_dim);

    var geom: c.ra8_imgdec_geom_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_probe(&dec, &s_png, k_src_bytes, &geom));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_png, geom.format);

    var ok: bool = true;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_supports(&dec, c.k_ra8_imgdec_format_png, c.k_ra8_imgdec_pixel_rgba8888, &ok),
    );
    try std.testing.expect(!ok);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_supports(&dec, c.k_ra8_imgdec_format_png, c.k_ra8_imgdec_pixel_rgb888, &ok),
    );
    try std.testing.expect(ok);
}

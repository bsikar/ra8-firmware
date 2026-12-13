// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_imgdec_mux_probe.c`.

const std = @import("std");
const c = @import("c");

const k_png_bytes: usize = 33;
const k_png_ihdr_w: usize = 16;
const k_png_ihdr_h: usize = 20;
const k_png_truncate: u32 = 14;
const k_gif_bytes: usize = 13;
const k_gif_w: usize = 6;
const k_gif_h: usize = 8;
const k_img_w: u32 = 640;
const k_img_h: u32 = 480;
const k_big_dim: u32 = 4096;
const k_small_dim: u32 = 64;

const FakeBackend = struct {
    formats: u32 = 0,
    pixels: u32 = 0,
    dim_max: u32 = 0,
};

fn internalFakeCaps(ctx: ?*anyopaque, out: [*c]c.ra8_imgdec_caps_t) callconv(.c) c.ra8_err_t {
    const be: *const FakeBackend = @ptrCast(@alignCast(ctx.?));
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
    _ = ctx;
    _ = req;
    _ = out;
    return c.k_ra8_err_not_supported;
}

const s_fake_iface: c.ra8_imgdec_iface_t = .{
    .get_caps = internalFakeCaps,
    .decode = internalFakeDecode,
};

var g_png: [k_png_bytes]u8 = @splat(0);
var g_gif: [k_gif_bytes]u8 = @splat(0);

fn internalMakePng(w: u32, h: u32) void {
    const k_sig = [8]u8{ 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A };
    const k_len = [4]u8{ 0x00, 0x00, 0x00, 0x0D };
    const k_typ = [4]u8{ 0x49, 0x48, 0x44, 0x52 };

    @memset(&g_png, 0);
    @memcpy(g_png[0..8], &k_sig);
    @memcpy(g_png[8..12], &k_len);
    @memcpy(g_png[12..16], &k_typ);

    g_png[k_png_ihdr_w + 0] = @truncate(w >> 24);
    g_png[k_png_ihdr_w + 1] = @truncate(w >> 16);
    g_png[k_png_ihdr_w + 2] = @truncate(w >> 8);
    g_png[k_png_ihdr_w + 3] = @truncate(w);
    g_png[k_png_ihdr_h + 0] = @truncate(h >> 24);
    g_png[k_png_ihdr_h + 1] = @truncate(h >> 16);
    g_png[k_png_ihdr_h + 2] = @truncate(h >> 8);
    g_png[k_png_ihdr_h + 3] = @truncate(h);
}

fn internalMakeGif(w: u32, h: u32) void {
    const k_hdr = [6]u8{ 0x47, 0x49, 0x46, 0x38, 0x39, 0x61 };
    @memset(&g_gif, 0);
    @memcpy(g_gif[0..6], &k_hdr);
    g_gif[k_gif_w + 0] = @truncate(w);
    g_gif[k_gif_w + 1] = @truncate(w >> 8);
    g_gif[k_gif_h + 0] = @truncate(h);
    g_gif[k_gif_h + 1] = @truncate(h >> 8);
}

fn internalBuild(mux: *c.ra8_imgdec_mux_t, a: ?*FakeBackend, b: ?*FakeBackend) !void {
    mux.* = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_init(mux));
    if (a) |pa| {
        const dec: c.ra8_imgdec_t = .{ .iface = &s_fake_iface, .ctx = pa };
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_add(mux, &dec));
    }
    if (b) |pb| {
        const dec: c.ra8_imgdec_t = .{ .iface = &s_fake_iface, .ctx = pb };
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_add(mux, &dec));
    }
}

test "a probe names the container, its size, and who would decode it" {
    internalMakePng(k_img_w, k_img_h);

    var gif_only: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_gif,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .dim_max = k_big_dim,
    };
    var png_only: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_png,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .dim_max = k_big_dim,
    };

    var mux: c.ra8_imgdec_mux_t = .{};
    try internalBuild(&mux, &gif_only, &png_only);

    var geom: c.ra8_imgdec_geom_t = .{};
    var member: [*c]const c.ra8_imgdec_t = null;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_mux_probe(
            &mux,
            &g_png,
            @intCast(g_png.len),
            c.k_ra8_imgdec_pixel_rgba8888,
            &geom,
            &member,
        ),
    );

    try std.testing.expectEqual(c.k_ra8_imgdec_format_png, geom.format);
    try std.testing.expectEqual(k_img_w, geom.width_px);
    try std.testing.expectEqual(k_img_h, geom.height_px);
    try std.testing.expect(member != null);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&png_only)), member[0].ctx);
}

test "a caller wanting only the geometry passes no member out" {
    internalMakeGif(k_img_w, k_img_h);

    var gif: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_gif,
        .pixels = c.k_ra8_imgdec_pixel_grey8,
        .dim_max = k_big_dim,
    };

    var mux: c.ra8_imgdec_mux_t = .{};
    try internalBuild(&mux, &gif, null);

    var geom: c.ra8_imgdec_geom_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_mux_probe(
            &mux,
            &g_gif,
            @intCast(g_gif.len),
            c.k_ra8_imgdec_pixel_grey8,
            &geom,
            null,
        ),
    );
    try std.testing.expectEqual(c.k_ra8_imgdec_format_gif, geom.format);
    try std.testing.expectEqual(k_img_w, geom.width_px);
    try std.testing.expectEqual(k_img_h, geom.height_px);
}

test "a member opening the container but not the layout does not serve it" {
    internalMakePng(k_img_w, k_img_h);

    var png_grey: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_png,
        .pixels = c.k_ra8_imgdec_pixel_grey8,
        .dim_max = k_big_dim,
    };

    var mux: c.ra8_imgdec_mux_t = .{};
    try internalBuild(&mux, &png_grey, null);

    var geom: c.ra8_imgdec_geom_t = .{};
    var member: [*c]const c.ra8_imgdec_t = null;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_imgdec_mux_probe(
            &mux,
            &g_png,
            @intCast(g_png.len),
            c.k_ra8_imgdec_pixel_rgba8888,
            &geom,
            &member,
        ),
    );
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, geom.format);
    try std.testing.expectEqual(@as(u32, 0), geom.width_px);
    try std.testing.expect(member == null);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_mux_probe(
            &mux,
            &g_png,
            @intCast(g_png.len),
            c.k_ra8_imgdec_pixel_grey8,
            &geom,
            &member,
        ),
    );
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&png_grey)), member[0].ctx);
}

test "a routed member too small for the image refuses, it does not fall through" {
    internalMakePng(k_img_w, k_img_h);

    var small: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_png,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .dim_max = k_small_dim,
    };
    var big: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_png,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .dim_max = k_big_dim,
    };

    var mux: c.ra8_imgdec_mux_t = .{};
    try internalBuild(&mux, &small, &big);

    var geom: c.ra8_imgdec_geom_t = .{};
    var member: [*c]const c.ra8_imgdec_t = null;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_imgdec_mux_probe(
            &mux,
            &g_png,
            @intCast(g_png.len),
            c.k_ra8_imgdec_pixel_rgba8888,
            &geom,
            &member,
        ),
    );
    try std.testing.expect(member == null);

    try internalBuild(&mux, &big, &small);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_mux_probe(
            &mux,
            &g_png,
            @intCast(g_png.len),
            c.k_ra8_imgdec_pixel_rgba8888,
            &geom,
            &member,
        ),
    );
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&big)), member[0].ctx);
}

test "bytes carrying no signature are refused the way a decode refuses them" {
    const k_junk = [16]u8{
        0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07,
        0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F,
    };

    var any: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_mask,
        .pixels = c.k_ra8_imgdec_pixel_mask,
        .dim_max = k_big_dim,
    };

    var mux: c.ra8_imgdec_mux_t = .{};
    try internalBuild(&mux, &any, null);

    var geom: c.ra8_imgdec_geom_t = .{};
    var member: [*c]const c.ra8_imgdec_t = null;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_imgdec_mux_probe(
            &mux,
            &k_junk,
            @intCast(k_junk.len),
            c.k_ra8_imgdec_pixel_rgba8888,
            &geom,
            &member,
        ),
    );
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, geom.format);
    try std.testing.expect(member == null);
}

test "a signature the geometry reader cannot finish is not an ok probe" {
    internalMakePng(k_img_w, k_img_h);

    var any: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_mask,
        .pixels = c.k_ra8_imgdec_pixel_mask,
        .dim_max = k_big_dim,
    };

    var mux: c.ra8_imgdec_mux_t = .{};
    try internalBuild(&mux, &any, null);

    var geom: c.ra8_imgdec_geom_t = .{};
    var member: [*c]const c.ra8_imgdec_t = null;
    const err = c.ra8_imgdec_mux_probe(
        &mux,
        &g_png,
        k_png_truncate,
        c.k_ra8_imgdec_pixel_rgba8888,
        &geom,
        &member,
    );
    try std.testing.expect(err != c.k_ra8_ok);
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, geom.format);
    try std.testing.expectEqual(@as(u32, 0), geom.width_px);
    try std.testing.expect(member == null);
}

test "every guard refuses before a member is consulted" {
    internalMakePng(k_img_w, k_img_h);

    var any: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_mask,
        .pixels = c.k_ra8_imgdec_pixel_mask,
        .dim_max = k_big_dim,
    };

    var mux: c.ra8_imgdec_mux_t = .{};
    try internalBuild(&mux, &any, null);

    var geom: c.ra8_imgdec_geom_t = .{};
    var member: [*c]const c.ra8_imgdec_t = null;
    const len: u32 = @intCast(g_png.len);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_imgdec_mux_probe(&mux, null, len, c.k_ra8_imgdec_pixel_rgba8888, &geom, &member),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_imgdec_mux_probe(&mux, &g_png, len, c.k_ra8_imgdec_pixel_rgba8888, null, &member),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_imgdec_mux_probe(null, &g_png, len, c.k_ra8_imgdec_pixel_rgba8888, &geom, &member),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_imgdec_mux_probe(&mux, &g_png, len, c.k_ra8_imgdec_pixel_none, &geom, &member),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_imgdec_mux_probe(
            &mux,
            &g_png,
            len,
            c.k_ra8_imgdec_pixel_grey8 | c.k_ra8_imgdec_pixel_rgb888,
            &geom,
            &member,
        ),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_imgdec_mux_probe(&mux, &g_png, 0, c.k_ra8_imgdec_pixel_rgba8888, &geom, &member),
    );

    var empty: c.ra8_imgdec_mux_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_init(&empty));
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_imgdec_mux_probe(&empty, &g_png, len, c.k_ra8_imgdec_pixel_rgba8888, &geom, &member),
    );

    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, geom.format);
    try std.testing.expect(member == null);
}

test "a one-member set answers exactly what probing that backend answers" {
    internalMakePng(k_img_w, k_img_h);

    var png: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_png,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .dim_max = k_big_dim,
    };

    var mux: c.ra8_imgdec_mux_t = .{};
    try internalBuild(&mux, &png, null);

    const dec: c.ra8_imgdec_t = .{ .iface = &s_fake_iface, .ctx = &png };
    var direct: c.ra8_imgdec_geom_t = .{};
    var through: c.ra8_imgdec_geom_t = .{};
    const len: u32 = @intCast(g_png.len);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_probe(&dec, &g_png, len, &direct));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_mux_probe(&mux, &g_png, len, c.k_ra8_imgdec_pixel_rgba8888, &through, null),
    );

    try std.testing.expectEqual(direct.format, through.format);
    try std.testing.expectEqual(direct.width_px, through.width_px);
    try std.testing.expectEqual(direct.height_px, through.height_px);
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `fw_imgdec` mux geometry probing.

const std = @import("std");
const c = @import("misc_flash_img_api");
const imgdec = @import("fw_imgdec");

const png_bytes: usize = 33;
const png_ihdr_w: usize = 16;
const png_ihdr_h: usize = 20;
const png_truncate: u32 = 14;
const gif_bytes: usize = 13;
const gif_w: usize = 6;
const gif_h: usize = 8;
const img_w: u32 = 640;
const img_h: u32 = 480;
const big_dim: u32 = 4096;
const small_dim: u32 = 64;

const FakeBackend = struct {
    formats: u32 = 0,
    pixels: u32 = 0,
    dim_max: u32 = 0,
};

fn internalFakeCaps(ctx: ?*anyopaque, out: *imgdec.Caps) c.Ra8Err {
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
    req: *const imgdec.Req,
    out: *imgdec.Image,
) c.Ra8Err {
    _ = ctx;
    _ = req;
    _ = out;
    return c.k_ra8_err_not_supported;
}

const fake_iface: imgdec.Iface = .{
    .get_caps = internalFakeCaps,
    .decode = internalFakeDecode,
};

var png_fixture: [png_bytes]u8 = @splat(0);
var gif_fixture: [gif_bytes]u8 = @splat(0);

fn internalMakePng(w: u32, h: u32) void {
    const png_sig = [8]u8{ 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A };
    const ihdr_len_bytes = [4]u8{ 0x00, 0x00, 0x00, 0x0D };
    const ihdr_type_bytes = [4]u8{ 0x49, 0x48, 0x44, 0x52 };

    @memset(&png_fixture, 0);
    @memcpy(png_fixture[0..8], &png_sig);
    @memcpy(png_fixture[8..12], &ihdr_len_bytes);
    @memcpy(png_fixture[12..16], &ihdr_type_bytes);

    png_fixture[png_ihdr_w + 0] = @truncate(w >> 24);
    png_fixture[png_ihdr_w + 1] = @truncate(w >> 16);
    png_fixture[png_ihdr_w + 2] = @truncate(w >> 8);
    png_fixture[png_ihdr_w + 3] = @truncate(w);
    png_fixture[png_ihdr_h + 0] = @truncate(h >> 24);
    png_fixture[png_ihdr_h + 1] = @truncate(h >> 16);
    png_fixture[png_ihdr_h + 2] = @truncate(h >> 8);
    png_fixture[png_ihdr_h + 3] = @truncate(h);
}

fn internalMakeGif(w: u32, h: u32) void {
    const gif_hdr_bytes = [6]u8{ 0x47, 0x49, 0x46, 0x38, 0x39, 0x61 };
    @memset(&gif_fixture, 0);
    @memcpy(gif_fixture[0..6], &gif_hdr_bytes);
    gif_fixture[gif_w + 0] = @truncate(w);
    gif_fixture[gif_w + 1] = @truncate(w >> 8);
    gif_fixture[gif_h + 0] = @truncate(h);
    gif_fixture[gif_h + 1] = @truncate(h >> 8);
}

fn internalBuild(mux: *imgdec.Mux, a: ?*FakeBackend, b: ?*FakeBackend) !void {
    mux.* = .{};
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.fw_imgdec_mux_init(mux));
    if (a) |pa| {
        const dec: imgdec.Handle = .{ .iface = &fake_iface, .ctx = pa };
        try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.fw_imgdec_mux_add(mux, &dec));
    }
    if (b) |pb| {
        const dec: imgdec.Handle = .{ .iface = &fake_iface, .ctx = pb };
        try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.fw_imgdec_mux_add(mux, &dec));
    }
}

test "a probe names the container, its size, and who would decode it" {
    internalMakePng(img_w, img_h);

    var gif_only: FakeBackend = .{
        .formats = imgdec.Format.gif,
        .pixels = imgdec.Pixel.rgba8888,
        .dim_max = big_dim,
    };
    var png_only: FakeBackend = .{
        .formats = imgdec.Format.png,
        .pixels = imgdec.Pixel.rgba8888,
        .dim_max = big_dim,
    };

    var mux: imgdec.Mux = .{};
    try internalBuild(&mux, &gif_only, &png_only);

    var geom: imgdec.Geom = .{};
    var member: ?*const imgdec.Handle = null;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        imgdec.c_abi.fw_imgdec_mux_probe(
            &mux,
            &png_fixture,
            @intCast(png_fixture.len),
            imgdec.Pixel.rgba8888,
            &geom,
            @ptrCast(&member),
        ),
    );

    try std.testing.expectEqual(imgdec.Format.png, geom.format);
    try std.testing.expectEqual(img_w, geom.width_px);
    try std.testing.expectEqual(img_h, geom.height_px);
    try std.testing.expect(member != null);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&png_only)), member.?.ctx);
}

test "a caller wanting only the geometry passes no member out" {
    internalMakeGif(img_w, img_h);

    var gif: FakeBackend = .{
        .formats = imgdec.Format.gif,
        .pixels = imgdec.Pixel.grey8,
        .dim_max = big_dim,
    };

    var mux: imgdec.Mux = .{};
    try internalBuild(&mux, &gif, null);

    var geom: imgdec.Geom = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        imgdec.c_abi.fw_imgdec_mux_probe(
            &mux,
            &gif_fixture,
            @intCast(gif_fixture.len),
            imgdec.Pixel.grey8,
            &geom,
            null,
        ),
    );
    try std.testing.expectEqual(imgdec.Format.gif, geom.format);
    try std.testing.expectEqual(img_w, geom.width_px);
    try std.testing.expectEqual(img_h, geom.height_px);
}

test "a member opening the container but not the layout does not serve it" {
    internalMakePng(img_w, img_h);

    var png_grey: FakeBackend = .{
        .formats = imgdec.Format.png,
        .pixels = imgdec.Pixel.grey8,
        .dim_max = big_dim,
    };

    var mux: imgdec.Mux = .{};
    try internalBuild(&mux, &png_grey, null);

    var geom: imgdec.Geom = .{};
    var member: ?*const imgdec.Handle = null;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        imgdec.c_abi.fw_imgdec_mux_probe(
            &mux,
            &png_fixture,
            @intCast(png_fixture.len),
            imgdec.Pixel.rgba8888,
            &geom,
            @ptrCast(&member),
        ),
    );
    try std.testing.expectEqual(imgdec.Format.none, geom.format);
    try std.testing.expectEqual(@as(u32, 0), geom.width_px);
    try std.testing.expect(member == null);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        imgdec.c_abi.fw_imgdec_mux_probe(
            &mux,
            &png_fixture,
            @intCast(png_fixture.len),
            imgdec.Pixel.grey8,
            &geom,
            @ptrCast(&member),
        ),
    );
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&png_grey)), member.?.ctx);
}

test "a routed member too small for the image refuses, it does not fall through" {
    internalMakePng(img_w, img_h);

    var small: FakeBackend = .{
        .formats = imgdec.Format.png,
        .pixels = imgdec.Pixel.rgba8888,
        .dim_max = small_dim,
    };
    var big: FakeBackend = .{
        .formats = imgdec.Format.png,
        .pixels = imgdec.Pixel.rgba8888,
        .dim_max = big_dim,
    };

    var mux: imgdec.Mux = .{};
    try internalBuild(&mux, &small, &big);

    var geom: imgdec.Geom = .{};
    var member: ?*const imgdec.Handle = null;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        imgdec.c_abi.fw_imgdec_mux_probe(
            &mux,
            &png_fixture,
            @intCast(png_fixture.len),
            imgdec.Pixel.rgba8888,
            &geom,
            @ptrCast(&member),
        ),
    );
    try std.testing.expect(member == null);

    try internalBuild(&mux, &big, &small);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        imgdec.c_abi.fw_imgdec_mux_probe(
            &mux,
            &png_fixture,
            @intCast(png_fixture.len),
            imgdec.Pixel.rgba8888,
            &geom,
            @ptrCast(&member),
        ),
    );
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&big)), member.?.ctx);
}

test "bytes carrying no signature are refused the way a decode refuses them" {
    const junk_bytes = [16]u8{
        0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07,
        0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F,
    };

    var any: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_mask,
        .pixels = c.k_ra8_imgdec_pixel_mask,
        .dim_max = big_dim,
    };

    var mux: imgdec.Mux = .{};
    try internalBuild(&mux, &any, null);

    var geom: imgdec.Geom = .{};
    var member: ?*const imgdec.Handle = null;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        imgdec.c_abi.fw_imgdec_mux_probe(
            &mux,
            &junk_bytes,
            @intCast(junk_bytes.len),
            imgdec.Pixel.rgba8888,
            &geom,
            @ptrCast(&member),
        ),
    );
    try std.testing.expectEqual(imgdec.Format.none, geom.format);
    try std.testing.expect(member == null);
}

test "a signature the geometry reader cannot finish is not an ok probe" {
    internalMakePng(img_w, img_h);

    var any: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_mask,
        .pixels = c.k_ra8_imgdec_pixel_mask,
        .dim_max = big_dim,
    };

    var mux: imgdec.Mux = .{};
    try internalBuild(&mux, &any, null);

    var geom: imgdec.Geom = .{};
    var member: ?*const imgdec.Handle = null;
    const err = imgdec.c_abi.fw_imgdec_mux_probe(
        &mux,
        &png_fixture,
        png_truncate,
        imgdec.Pixel.rgba8888,
        &geom,
        @ptrCast(&member),
    );
    try std.testing.expect(err != c.k_ra8_ok);
    try std.testing.expectEqual(imgdec.Format.none, geom.format);
    try std.testing.expectEqual(@as(u32, 0), geom.width_px);
    try std.testing.expect(member == null);
}

test "every guard refuses before a member is consulted" {
    internalMakePng(img_w, img_h);

    var any: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_mask,
        .pixels = c.k_ra8_imgdec_pixel_mask,
        .dim_max = big_dim,
    };

    var mux: imgdec.Mux = .{};
    try internalBuild(&mux, &any, null);

    var geom: imgdec.Geom = .{};
    var member: ?*const imgdec.Handle = null;
    const len: u32 = @intCast(png_fixture.len);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        imgdec.c_abi.fw_imgdec_mux_probe(&mux, null, len, imgdec.Pixel.rgba8888, &geom, @ptrCast(&member)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        imgdec.c_abi.fw_imgdec_mux_probe(&mux, &png_fixture, len, imgdec.Pixel.rgba8888, null, @ptrCast(&member)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        imgdec.c_abi.fw_imgdec_mux_probe(null, &png_fixture, len, imgdec.Pixel.rgba8888, &geom, @ptrCast(&member)),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        imgdec.c_abi.fw_imgdec_mux_probe(&mux, &png_fixture, len, imgdec.Pixel.none, &geom, @ptrCast(&member)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        imgdec.c_abi.fw_imgdec_mux_probe(
            &mux,
            &png_fixture,
            len,
            imgdec.Pixel.grey8 | imgdec.Pixel.rgb888,
            &geom,
            @ptrCast(&member),
        ),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        imgdec.c_abi.fw_imgdec_mux_probe(&mux, &png_fixture, 0, imgdec.Pixel.rgba8888, &geom, @ptrCast(&member)),
    );

    var empty: imgdec.Mux = .{};
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.fw_imgdec_mux_init(&empty));
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        imgdec.c_abi.fw_imgdec_mux_probe(&empty, &png_fixture, len, imgdec.Pixel.rgba8888, &geom, @ptrCast(&member)),
    );

    try std.testing.expectEqual(imgdec.Format.none, geom.format);
    try std.testing.expect(member == null);
}

test "a one-member set answers exactly what probing that backend answers" {
    internalMakePng(img_w, img_h);

    var png: FakeBackend = .{
        .formats = imgdec.Format.png,
        .pixels = imgdec.Pixel.rgba8888,
        .dim_max = big_dim,
    };

    var mux: imgdec.Mux = .{};
    try internalBuild(&mux, &png, null);

    const dec: imgdec.Handle = .{ .iface = &fake_iface, .ctx = &png };
    var direct: imgdec.Geom = .{};
    var through: imgdec.Geom = .{};
    const len: u32 = @intCast(png_fixture.len);

    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.fw_imgdec_probe(&dec, &png_fixture, len, &direct));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        imgdec.c_abi.fw_imgdec_mux_probe(&mux, &png_fixture, len, imgdec.Pixel.rgba8888, &through, null),
    );

    try std.testing.expectEqual(direct.format, through.format);
    try std.testing.expectEqual(direct.width_px, through.width_px);
    try std.testing.expectEqual(direct.height_px, through.height_px);
}

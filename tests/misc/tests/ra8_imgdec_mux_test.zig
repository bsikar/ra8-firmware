// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_imgdec_mux.c`.

const std = @import("std");
const c = @import("c");
const imgdec = @import("ra8_imgdec");

const k_dst_bytes: usize = 64;
const k_src_bytes: u32 = 16;
const k_fake_dim: u32 = 4096;
const k_fake_w: u32 = 2;
const k_fake_h: u32 = 1;

const FakeBackend = struct {
    formats: u32 = 0,
    pixels: u32 = 0,
    scratch: u32 = 0,
    decode_calls: u32 = 0,
    seen: u32 = imgdec.Format.none,
};

fn internalFakeCaps(ctx: ?*anyopaque, out: *imgdec.Caps) callconv(.c) c.ra8_err_t {
    const be: *const FakeBackend = @ptrCast(@alignCast(ctx.?));
    out.*.formats = be.formats;
    out.*.pixels = be.pixels;
    out.*.scratch_bytes = be.scratch;
    out.*.scratch_align = 0;
    out.*.dim_max = k_fake_dim;
    out.*.streams = false;
    return c.k_ra8_ok;
}

fn internalFakeDecode(
    ctx: ?*anyopaque,
    req: *const imgdec.Req,
    out: *imgdec.Image,
) callconv(.c) c.ra8_err_t {
    const be: *FakeBackend = @ptrCast(@alignCast(ctx.?));
    be.decode_calls += 1;
    be.seen = req.*.format;

    out.*.width_px = k_fake_w;
    out.*.height_px = k_fake_h;
    out.*.stride = k_fake_w * imgdec.c_abi.ra8_imgdec_pixel_bytes(req.*.want);
    out.*.used_bytes = out.*.stride * k_fake_h;
    out.*.format = req.*.format;
    out.*.pixel = req.*.want;
    out.*.had_alpha = false;
    return c.k_ra8_ok;
}

const s_fake_iface: imgdec.Iface = .{
    .get_caps = internalFakeCaps,
    .decode = internalFakeDecode,
};

fn internalBrokenCaps(ctx: ?*anyopaque, out: *imgdec.Caps) callconv(.c) c.ra8_err_t {
    _ = ctx;
    out.*.formats = 0;
    out.*.pixels = imgdec.Pixel.rgba8888;
    out.*.scratch_bytes = 0;
    out.*.scratch_align = 0;
    out.*.dim_max = k_fake_dim;
    out.*.streams = false;
    return c.k_ra8_ok;
}

const s_broken_iface: imgdec.Iface = .{
    .get_caps = internalBrokenCaps,
    .decode = internalFakeDecode,
};

var g_dst: [k_dst_bytes]u8 = @splat(0);

const s_png = [k_src_bytes]u8{
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
};

const s_junk = [k_src_bytes]u8{
    0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88,
    0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x00,
};

fn internalReq(
    bytes: ?[*]const u8,
    format: u32,
    want: u32,
) imgdec.Req {
    @memset(&g_dst, 0);
    return .{
        .bytes = bytes,
        .byte_count = k_src_bytes,
        .arena = null,
        .dst = &g_dst,
        .dst_bytes = @intCast(g_dst.len),
        .dst_stride = 0,
        .format = format,
        .want = want,
    };
}

test "an empty mux is uninitialised, not a set that supports nothing" {
    var mux: imgdec.Mux = .{};
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_init(&mux));

    var ok: bool = true;
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        imgdec.c_abi.ra8_imgdec_mux_supports(&mux, imgdec.Format.png, imgdec.Pixel.rgba8888, &ok),
    );
    try std.testing.expect(!ok);

    var formats: u32 = 0xFFFF;
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        imgdec.c_abi.ra8_imgdec_mux_formats(&mux, imgdec.Pixel.rgba8888, &formats),
    );
    try std.testing.expectEqual(@as(u32, imgdec.Format.none), formats);

    const req = internalReq(&s_png, imgdec.Format.none, imgdec.Pixel.rgba8888);
    var img: imgdec.Image = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, imgdec.c_abi.ra8_imgdec_mux_decode(&mux, &req, &img));
}

test "a member is checked when it is added, not at the first decode" {
    var mux: imgdec.Mux = .{};
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_init(&mux));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, imgdec.c_abi.ra8_imgdec_mux_add(&mux, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, imgdec.c_abi.ra8_imgdec_mux_add(null, null));

    const unbound: imgdec.Handle = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, imgdec.c_abi.ra8_imgdec_mux_add(&mux, &unbound));

    var broken_ctx: FakeBackend = .{};
    const broken: imgdec.Handle = .{ .iface = &s_broken_iface, .ctx = &broken_ctx };
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, imgdec.c_abi.ra8_imgdec_mux_add(&mux, &broken));

    var formats: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        imgdec.c_abi.ra8_imgdec_mux_formats(&mux, imgdec.Pixel.rgba8888, &formats),
    );
}

test "the member set is bounded and a full mux refuses rather than drops" {
    var mux: imgdec.Mux = .{};
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_init(&mux));

    var be: FakeBackend = .{
        .formats = imgdec.Format.png,
        .pixels = imgdec.Pixel.rgba8888,
    };
    const dec: imgdec.Handle = .{ .iface = &s_fake_iface, .ctx = &be };

    for (0..imgdec.mux_max) |_| {
        try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_add(&mux, &dec));
    }
    try std.testing.expectEqual(c.k_ra8_err_no_mem, imgdec.c_abi.ra8_imgdec_mux_add(&mux, &dec));
}

test "the openable set is unioned per layout, never across layouts" {
    var webp: FakeBackend = .{
        .formats = imgdec.Format.webp,
        .pixels = imgdec.Pixel.rgba8888,
    };
    var gif: FakeBackend = .{
        .formats = imgdec.Format.gif,
        .pixels = imgdec.Pixel.grey8,
    };

    const webp_dec: imgdec.Handle = .{ .iface = &s_fake_iface, .ctx = &webp };
    const gif_dec: imgdec.Handle = .{ .iface = &s_fake_iface, .ctx = &gif };

    var mux: imgdec.Mux = .{};
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_init(&mux));
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_add(&mux, &webp_dec));
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_add(&mux, &gif_dec));

    var rgba: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_formats(&mux, imgdec.Pixel.rgba8888, &rgba));
    try std.testing.expectEqual(@as(u32, imgdec.Format.webp), rgba);

    var grey: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_formats(&mux, imgdec.Pixel.grey8, &grey));
    try std.testing.expectEqual(@as(u32, imgdec.Format.gif), grey);

    var ok: bool = true;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        imgdec.c_abi.ra8_imgdec_mux_supports(&mux, imgdec.Format.webp, imgdec.Pixel.grey8, &ok),
    );
    try std.testing.expect(!ok);

    ok = true;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        imgdec.c_abi.ra8_imgdec_mux_supports(&mux, imgdec.Format.gif, imgdec.Pixel.rgba8888, &ok),
    );
    try std.testing.expect(!ok);

    ok = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        imgdec.c_abi.ra8_imgdec_mux_supports(&mux, imgdec.Format.webp, imgdec.Pixel.rgba8888, &ok),
    );
    try std.testing.expect(ok);
}

test "overlap is resolved by the order members were added" {
    var first: FakeBackend = .{
        .formats = imgdec.Format.jpeg,
        .pixels = imgdec.Pixel.rgba8888,
    };
    var second: FakeBackend = .{
        .formats = imgdec.Format.jpeg | imgdec.Format.bmp,
        .pixels = imgdec.Pixel.rgba8888,
    };

    const first_dec: imgdec.Handle = .{ .iface = &s_fake_iface, .ctx = &first };
    const second_dec: imgdec.Handle = .{ .iface = &s_fake_iface, .ctx = &second };

    var mux: imgdec.Mux = .{};
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_init(&mux));
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_add(&mux, &first_dec));
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_add(&mux, &second_dec));

    var routed: ?*const imgdec.Handle = null;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        imgdec.c_abi.ra8_imgdec_mux_route(&mux, imgdec.Format.jpeg, imgdec.Pixel.rgba8888, &routed),
    );
    try std.testing.expect(routed != null);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&first)), routed.?.ctx);

    routed = null;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        imgdec.c_abi.ra8_imgdec_mux_route(&mux, imgdec.Format.bmp, imgdec.Pixel.rgba8888, &routed),
    );
    try std.testing.expect(routed != null);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&second)), routed.?.ctx);
}

test "an unstated container is sniffed once, then routed" {
    var png: FakeBackend = .{
        .formats = imgdec.Format.png,
        .pixels = imgdec.Pixel.rgba8888,
    };
    var webp: FakeBackend = .{
        .formats = imgdec.Format.webp,
        .pixels = imgdec.Pixel.rgba8888,
    };

    const png_dec: imgdec.Handle = .{ .iface = &s_fake_iface, .ctx = &png };
    const webp_dec: imgdec.Handle = .{ .iface = &s_fake_iface, .ctx = &webp };

    var mux: imgdec.Mux = .{};
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_init(&mux));
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_add(&mux, &webp_dec));
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_add(&mux, &png_dec));

    const req = internalReq(&s_png, imgdec.Format.none, imgdec.Pixel.rgba8888);
    var img: imgdec.Image = .{};
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_decode(&mux, &req, &img));

    try std.testing.expectEqual(@as(u32, 1), png.decode_calls);
    try std.testing.expectEqual(@as(u32, 0), webp.decode_calls);
    try std.testing.expectEqual(imgdec.Format.png, png.seen);
    try std.testing.expectEqual(imgdec.Format.png, img.format);
    try std.testing.expectEqual(imgdec.Pixel.rgba8888, img.pixel);
}

test "nothing is dispatched when no member can serve the pair" {
    var png: FakeBackend = .{
        .formats = imgdec.Format.png,
        .pixels = imgdec.Pixel.rgba8888,
    };
    const png_dec: imgdec.Handle = .{ .iface = &s_fake_iface, .ctx = &png };

    var mux: imgdec.Mux = .{};
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_init(&mux));
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_add(&mux, &png_dec));

    var req = internalReq(&s_png, imgdec.Format.bmp, imgdec.Pixel.rgba8888);
    var img: imgdec.Image = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_supported, imgdec.c_abi.ra8_imgdec_mux_decode(&mux, &req, &img));
    try std.testing.expectEqual(@as(u32, 0), png.decode_calls);

    req = internalReq(&s_png, imgdec.Format.png, imgdec.Pixel.grey8);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, imgdec.c_abi.ra8_imgdec_mux_decode(&mux, &req, &img));
    try std.testing.expectEqual(@as(u32, 0), png.decode_calls);

    req = internalReq(&s_junk, imgdec.Format.none, imgdec.Pixel.rgba8888);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, imgdec.c_abi.ra8_imgdec_mux_decode(&mux, &req, &img));
    try std.testing.expectEqual(@as(u32, 0), png.decode_calls);
}

test "a query naming more than one bit is refused, outputs cleared" {
    var png: FakeBackend = .{
        .formats = imgdec.Format.png,
        .pixels = imgdec.Pixel.rgba8888,
    };
    const png_dec: imgdec.Handle = .{ .iface = &s_fake_iface, .ctx = &png };

    var mux: imgdec.Mux = .{};
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_init(&mux));
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_add(&mux, &png_dec));

    const two_formats: u32 = imgdec.Format.png | imgdec.Format.gif;

    var ok: bool = true;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        imgdec.c_abi.ra8_imgdec_mux_supports(&mux, two_formats, imgdec.Pixel.rgba8888, &ok),
    );
    try std.testing.expect(!ok);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        imgdec.c_abi.ra8_imgdec_mux_supports(&mux, imgdec.Format.png, imgdec.Pixel.none, &ok),
    );
    try std.testing.expect(!ok);

    var routed: ?*const imgdec.Handle = &png_dec;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        imgdec.c_abi.ra8_imgdec_mux_route(&mux, imgdec.Format.none, imgdec.Pixel.rgba8888, &routed),
    );
    try std.testing.expect(routed == null);

    var formats: u32 = 0xFFFF;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        imgdec.c_abi.ra8_imgdec_mux_formats(&mux, imgdec.Pixel.none, &formats),
    );
    try std.testing.expectEqual(@as(u32, imgdec.Format.none), formats);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        imgdec.c_abi.ra8_imgdec_mux_supports(&mux, imgdec.Format.png, imgdec.Pixel.rgba8888, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        imgdec.c_abi.ra8_imgdec_mux_formats(null, imgdec.Pixel.rgba8888, &formats),
    );
}

test "a malformed decode is refused before any member is chosen" {
    var png: FakeBackend = .{
        .formats = imgdec.Format.png,
        .pixels = imgdec.Pixel.rgba8888,
    };
    const png_dec: imgdec.Handle = .{ .iface = &s_fake_iface, .ctx = &png };

    var mux: imgdec.Mux = .{};
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_init(&mux));
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_add(&mux, &png_dec));

    var img: imgdec.Image = .{};
    var req = internalReq(&s_png, imgdec.Format.png, imgdec.Pixel.rgba8888);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, imgdec.c_abi.ra8_imgdec_mux_decode(&mux, null, &img));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, imgdec.c_abi.ra8_imgdec_mux_decode(&mux, &req, null));

    req.bytes = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, imgdec.c_abi.ra8_imgdec_mux_decode(&mux, &req, &img));

    req = internalReq(&s_png, imgdec.Format.png, imgdec.Pixel.rgba8888);
    req.dst = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, imgdec.c_abi.ra8_imgdec_mux_decode(&mux, &req, &img));

    req = internalReq(&s_png, imgdec.Format.png, imgdec.Pixel.rgba8888);
    req.byte_count = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, imgdec.c_abi.ra8_imgdec_mux_decode(&mux, &req, &img));

    req = internalReq(&s_png, imgdec.Format.png, imgdec.Pixel.rgba8888);
    req.want = imgdec.Pixel.none;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, imgdec.c_abi.ra8_imgdec_mux_decode(&mux, &req, &img));

    try std.testing.expectEqual(@as(u32, 0), png.decode_calls);
}

test "routing does not bypass the chosen member's own gate" {
    var hungry: FakeBackend = .{
        .formats = imgdec.Format.png,
        .pixels = imgdec.Pixel.rgba8888,
        .scratch = 128,
    };
    const hungry_dec: imgdec.Handle = .{ .iface = &s_fake_iface, .ctx = &hungry };

    var mux: imgdec.Mux = .{};
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_init(&mux));
    try std.testing.expectEqual(c.k_ra8_ok, imgdec.c_abi.ra8_imgdec_mux_add(&mux, &hungry_dec));

    var routed: ?*const imgdec.Handle = null;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        imgdec.c_abi.ra8_imgdec_mux_route(&mux, imgdec.Format.png, imgdec.Pixel.rgba8888, &routed),
    );
    try std.testing.expect(routed != null);

    const req = internalReq(&s_png, imgdec.Format.none, imgdec.Pixel.rgba8888);
    var img: imgdec.Image = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, imgdec.c_abi.ra8_imgdec_mux_decode(&mux, &req, &img));
    try std.testing.expectEqual(@as(u32, 0), hungry.decode_calls);
    try std.testing.expectEqual(@as(u32, 0), img.width_px);
}

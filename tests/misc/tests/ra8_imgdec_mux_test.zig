// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_imgdec_mux.c`.

const std = @import("std");
const c = @import("c");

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
    seen: c.ra8_imgdec_format_t = c.k_ra8_imgdec_format_none,
};

fn internalFakeCaps(ctx: ?*anyopaque, out: [*c]c.ra8_imgdec_caps_t) callconv(.c) c.ra8_err_t {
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
    req: [*c]const c.ra8_imgdec_req_t,
    out: [*c]c.ra8_imgdec_image_t,
) callconv(.c) c.ra8_err_t {
    const be: *FakeBackend = @ptrCast(@alignCast(ctx.?));
    be.decode_calls += 1;
    be.seen = req.*.format;

    out.*.width_px = k_fake_w;
    out.*.height_px = k_fake_h;
    out.*.stride = k_fake_w * c.ra8_imgdec_pixel_bytes(req.*.want);
    out.*.used_bytes = out.*.stride * k_fake_h;
    out.*.format = req.*.format;
    out.*.pixel = req.*.want;
    out.*.had_alpha = false;
    return c.k_ra8_ok;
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
    out.*.dim_max = k_fake_dim;
    out.*.streams = false;
    return c.k_ra8_ok;
}

const s_broken_iface: c.ra8_imgdec_iface_t = .{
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
    format: c.ra8_imgdec_format_t,
    want: c.ra8_imgdec_pixel_t,
) c.ra8_imgdec_req_t {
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
    var mux: c.ra8_imgdec_mux_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_init(&mux));

    var ok: bool = true;
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_imgdec_mux_supports(&mux, c.k_ra8_imgdec_format_png, c.k_ra8_imgdec_pixel_rgba8888, &ok),
    );
    try std.testing.expect(!ok);

    var formats: u32 = 0xFFFF;
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_imgdec_mux_formats(&mux, c.k_ra8_imgdec_pixel_rgba8888, &formats),
    );
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_format_none), formats);

    const req = internalReq(&s_png, c.k_ra8_imgdec_format_none, c.k_ra8_imgdec_pixel_rgba8888);
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_imgdec_mux_decode(&mux, &req, &img));
}

test "a member is checked when it is added, not at the first decode" {
    var mux: c.ra8_imgdec_mux_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_init(&mux));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_mux_add(&mux, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_mux_add(null, null));

    const unbound: c.ra8_imgdec_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_imgdec_mux_add(&mux, &unbound));

    var broken_ctx: FakeBackend = .{};
    const broken: c.ra8_imgdec_t = .{ .iface = &s_broken_iface, .ctx = &broken_ctx };
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_imgdec_mux_add(&mux, &broken));

    var formats: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_imgdec_mux_formats(&mux, c.k_ra8_imgdec_pixel_rgba8888, &formats),
    );
}

test "the member set is bounded and a full mux refuses rather than drops" {
    var mux: c.ra8_imgdec_mux_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_init(&mux));

    var be: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_png,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
    };
    const dec: c.ra8_imgdec_t = .{ .iface = &s_fake_iface, .ctx = &be };

    for (0..c.k_ra8_imgdec_mux_max) |_| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_add(&mux, &dec));
    }
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_imgdec_mux_add(&mux, &dec));
}

test "the openable set is unioned per layout, never across layouts" {
    var webp: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_webp,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
    };
    var gif: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_gif,
        .pixels = c.k_ra8_imgdec_pixel_grey8,
    };

    const webp_dec: c.ra8_imgdec_t = .{ .iface = &s_fake_iface, .ctx = &webp };
    const gif_dec: c.ra8_imgdec_t = .{ .iface = &s_fake_iface, .ctx = &gif };

    var mux: c.ra8_imgdec_mux_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_init(&mux));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_add(&mux, &webp_dec));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_add(&mux, &gif_dec));

    var rgba: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_formats(&mux, c.k_ra8_imgdec_pixel_rgba8888, &rgba));
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_format_webp), rgba);

    var grey: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_formats(&mux, c.k_ra8_imgdec_pixel_grey8, &grey));
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_format_gif), grey);

    var ok: bool = true;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_mux_supports(&mux, c.k_ra8_imgdec_format_webp, c.k_ra8_imgdec_pixel_grey8, &ok),
    );
    try std.testing.expect(!ok);

    ok = true;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_mux_supports(&mux, c.k_ra8_imgdec_format_gif, c.k_ra8_imgdec_pixel_rgba8888, &ok),
    );
    try std.testing.expect(!ok);

    ok = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_mux_supports(&mux, c.k_ra8_imgdec_format_webp, c.k_ra8_imgdec_pixel_rgba8888, &ok),
    );
    try std.testing.expect(ok);
}

test "overlap is resolved by the order members were added" {
    var first: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_jpeg,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
    };
    var second: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_jpeg | c.k_ra8_imgdec_format_bmp,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
    };

    const first_dec: c.ra8_imgdec_t = .{ .iface = &s_fake_iface, .ctx = &first };
    const second_dec: c.ra8_imgdec_t = .{ .iface = &s_fake_iface, .ctx = &second };

    var mux: c.ra8_imgdec_mux_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_init(&mux));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_add(&mux, &first_dec));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_add(&mux, &second_dec));

    var routed: [*c]const c.ra8_imgdec_t = null;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_mux_route(&mux, c.k_ra8_imgdec_format_jpeg, c.k_ra8_imgdec_pixel_rgba8888, &routed),
    );
    try std.testing.expect(routed != null);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&first)), routed[0].ctx);

    routed = null;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_mux_route(&mux, c.k_ra8_imgdec_format_bmp, c.k_ra8_imgdec_pixel_rgba8888, &routed),
    );
    try std.testing.expect(routed != null);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&second)), routed[0].ctx);
}

test "an unstated container is sniffed once, then routed" {
    var png: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_png,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
    };
    var webp: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_webp,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
    };

    const png_dec: c.ra8_imgdec_t = .{ .iface = &s_fake_iface, .ctx = &png };
    const webp_dec: c.ra8_imgdec_t = .{ .iface = &s_fake_iface, .ctx = &webp };

    var mux: c.ra8_imgdec_mux_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_init(&mux));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_add(&mux, &webp_dec));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_add(&mux, &png_dec));

    const req = internalReq(&s_png, c.k_ra8_imgdec_format_none, c.k_ra8_imgdec_pixel_rgba8888);
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_decode(&mux, &req, &img));

    try std.testing.expectEqual(@as(u32, 1), png.decode_calls);
    try std.testing.expectEqual(@as(u32, 0), webp.decode_calls);
    try std.testing.expectEqual(c.k_ra8_imgdec_format_png, png.seen);
    try std.testing.expectEqual(c.k_ra8_imgdec_format_png, img.format);
    try std.testing.expectEqual(c.k_ra8_imgdec_pixel_rgba8888, img.pixel);
}

test "nothing is dispatched when no member can serve the pair" {
    var png: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_png,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
    };
    const png_dec: c.ra8_imgdec_t = .{ .iface = &s_fake_iface, .ctx = &png };

    var mux: c.ra8_imgdec_mux_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_init(&mux));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_add(&mux, &png_dec));

    var req = internalReq(&s_png, c.k_ra8_imgdec_format_bmp, c.k_ra8_imgdec_pixel_rgba8888);
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_imgdec_mux_decode(&mux, &req, &img));
    try std.testing.expectEqual(@as(u32, 0), png.decode_calls);

    req = internalReq(&s_png, c.k_ra8_imgdec_format_png, c.k_ra8_imgdec_pixel_grey8);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_imgdec_mux_decode(&mux, &req, &img));
    try std.testing.expectEqual(@as(u32, 0), png.decode_calls);

    req = internalReq(&s_junk, c.k_ra8_imgdec_format_none, c.k_ra8_imgdec_pixel_rgba8888);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_imgdec_mux_decode(&mux, &req, &img));
    try std.testing.expectEqual(@as(u32, 0), png.decode_calls);
}

test "a query naming more than one bit is refused, outputs cleared" {
    var png: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_png,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
    };
    const png_dec: c.ra8_imgdec_t = .{ .iface = &s_fake_iface, .ctx = &png };

    var mux: c.ra8_imgdec_mux_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_init(&mux));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_add(&mux, &png_dec));

    const two_formats: c.ra8_imgdec_format_t = c.k_ra8_imgdec_format_png | c.k_ra8_imgdec_format_gif;

    var ok: bool = true;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_imgdec_mux_supports(&mux, two_formats, c.k_ra8_imgdec_pixel_rgba8888, &ok),
    );
    try std.testing.expect(!ok);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_imgdec_mux_supports(&mux, c.k_ra8_imgdec_format_png, c.k_ra8_imgdec_pixel_none, &ok),
    );
    try std.testing.expect(!ok);

    var routed: [*c]const c.ra8_imgdec_t = &png_dec;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_imgdec_mux_route(&mux, c.k_ra8_imgdec_format_none, c.k_ra8_imgdec_pixel_rgba8888, &routed),
    );
    try std.testing.expect(routed == null);

    var formats: u32 = 0xFFFF;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_imgdec_mux_formats(&mux, c.k_ra8_imgdec_pixel_none, &formats),
    );
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_format_none), formats);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_imgdec_mux_supports(&mux, c.k_ra8_imgdec_format_png, c.k_ra8_imgdec_pixel_rgba8888, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_imgdec_mux_formats(null, c.k_ra8_imgdec_pixel_rgba8888, &formats),
    );
}

test "a malformed decode is refused before any member is chosen" {
    var png: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_png,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
    };
    const png_dec: c.ra8_imgdec_t = .{ .iface = &s_fake_iface, .ctx = &png };

    var mux: c.ra8_imgdec_mux_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_init(&mux));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_add(&mux, &png_dec));

    var img: c.ra8_imgdec_image_t = .{};
    var req = internalReq(&s_png, c.k_ra8_imgdec_format_png, c.k_ra8_imgdec_pixel_rgba8888);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_mux_decode(&mux, null, &img));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_mux_decode(&mux, &req, null));

    req.bytes = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_mux_decode(&mux, &req, &img));

    req = internalReq(&s_png, c.k_ra8_imgdec_format_png, c.k_ra8_imgdec_pixel_rgba8888);
    req.dst = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_mux_decode(&mux, &req, &img));

    req = internalReq(&s_png, c.k_ra8_imgdec_format_png, c.k_ra8_imgdec_pixel_rgba8888);
    req.byte_count = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_imgdec_mux_decode(&mux, &req, &img));

    req = internalReq(&s_png, c.k_ra8_imgdec_format_png, c.k_ra8_imgdec_pixel_rgba8888);
    req.want = c.k_ra8_imgdec_pixel_none;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_imgdec_mux_decode(&mux, &req, &img));

    try std.testing.expectEqual(@as(u32, 0), png.decode_calls);
}

test "routing does not bypass the chosen member's own gate" {
    var hungry: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_png,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .scratch = 128,
    };
    const hungry_dec: c.ra8_imgdec_t = .{ .iface = &s_fake_iface, .ctx = &hungry };

    var mux: c.ra8_imgdec_mux_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_init(&mux));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_add(&mux, &hungry_dec));

    var routed: [*c]const c.ra8_imgdec_t = null;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_mux_route(&mux, c.k_ra8_imgdec_format_png, c.k_ra8_imgdec_pixel_rgba8888, &routed),
    );
    try std.testing.expect(routed != null);

    const req = internalReq(&s_png, c.k_ra8_imgdec_format_none, c.k_ra8_imgdec_pixel_rgba8888);
    var img: c.ra8_imgdec_image_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_imgdec_mux_decode(&mux, &req, &img));
    try std.testing.expectEqual(@as(u32, 0), hungry.decode_calls);
    try std.testing.expectEqual(@as(u32, 0), img.width_px);
}

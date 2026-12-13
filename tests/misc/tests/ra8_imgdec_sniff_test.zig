// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_imgdec_sniff.c`.

const std = @import("std");
const c = @import("c");

const k_fixture_bytes: usize = 32;
const k_dst_bytes: u32 = 64;
const k_dim_max: u32 = 4096;

const SniffSpy = struct {
    calls: u32 = 0,
    seen: c.ra8_imgdec_format_t = c.k_ra8_imgdec_format_none,
    caps_fmt: u32 = 0,
};

fn spyCaps(ctx: ?*anyopaque, out: [*c]c.ra8_imgdec_caps_t) callconv(.c) c.ra8_err_t {
    const spy: *const SniffSpy = @ptrCast(@alignCast(ctx.?));
    out.*.formats = spy.caps_fmt;
    out.*.pixels = c.k_ra8_imgdec_pixel_rgba8888;
    out.*.scratch_bytes = 0;
    out.*.scratch_align = 0;
    out.*.dim_max = k_dim_max;
    out.*.streams = false;
    return c.k_ra8_ok;
}

fn spyDecode(
    ctx: ?*anyopaque,
    req: [*c]const c.ra8_imgdec_req_t,
    out: [*c]c.ra8_imgdec_image_t,
) callconv(.c) c.ra8_err_t {
    const spy: *SniffSpy = @ptrCast(@alignCast(ctx.?));
    spy.calls += 1;
    spy.seen = req.*.format;

    out.*.width_px = 1;
    out.*.height_px = 1;
    out.*.stride = c.ra8_imgdec_pixel_bytes(req.*.want);
    out.*.used_bytes = out.*.stride;
    out.*.format = req.*.format;
    out.*.pixel = req.*.want;
    out.*.had_alpha = false;
    return c.k_ra8_ok;
}

const k_spy_iface: c.ra8_imgdec_iface_t = .{
    .get_caps = spyCaps,
    .decode = spyDecode,
};

fn makeReq(bytes: [*]const u8, count: u32, dst: [*]u8) c.ra8_imgdec_req_t {
    return .{
        .bytes = bytes,
        .byte_count = count,
        .arena = null,
        .dst = dst,
        .dst_bytes = k_dst_bytes,
        .dst_stride = 0,
        .format = c.k_ra8_imgdec_format_none,
        .want = c.k_ra8_imgdec_pixel_rgba8888,
    };
}

test "sniff png and jpeg" {
    const png = [_]u8{ 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00 };
    const jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10 };

    var got: c.ra8_imgdec_format_t = c.k_ra8_imgdec_format_none;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_sniff(&png, png.len, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_png, got);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_sniff(&jpeg, jpeg.len, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_jpeg, got);

    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_imgdec_sniff(&png, 7, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, got);
}

test "sniff webp needs both fourccs" {
    var buf: [k_fixture_bytes]u8 = @splat(0);
    @memcpy(buf[0..4], "RIFF");
    @memcpy(buf[4..8], "\x20\x00\x00\x00");
    @memcpy(buf[8..12], "WEBP");

    var got: c.ra8_imgdec_format_t = c.k_ra8_imgdec_format_none;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_sniff(&buf, buf.len, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_webp, got);

    @memcpy(buf[8..12], "WAVE");
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_imgdec_sniff(&buf, buf.len, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, got);

    @memcpy(buf[8..12], "WEBP");
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_imgdec_sniff(&buf, 11, &got));
}

test "sniff gif and bmp" {
    const gif87 = [_]u8{ 'G', 'I', 'F', '8', '7', 'a', 0x00 };
    const gif89 = [_]u8{ 'G', 'I', 'F', '8', '9', 'a', 0x00 };
    const gif_bad = [_]u8{ 'G', 'I', 'F', '9', '9', 'z', 0x00 };
    const bmp = [_]u8{ 'B', 'M', 0x36, 0x00 };

    var got: c.ra8_imgdec_format_t = c.k_ra8_imgdec_format_none;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_sniff(&gif87, gif87.len, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_gif, got);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_sniff(&gif89, gif89.len, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_gif, got);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_imgdec_sniff(&gif_bad, gif_bad.len, &got));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_sniff(&bmp, bmp.len, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_bmp, got);
}

test "sniff refusals" {
    const bytes = [_]u8{ 0x00, 0x01, 0x02, 0x03 };
    var got: c.ra8_imgdec_format_t = c.k_ra8_imgdec_format_png;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_sniff(null, 4, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, got);

    got = c.k_ra8_imgdec_format_png;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_sniff(&bytes, 4, null));

    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_imgdec_sniff(&bytes, 0, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, got);

    const tga = [_]u8{ 0x00, 0x00, 0x02, 0x00, 0x00, 0x00 };
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_imgdec_sniff(&tga, tga.len, &got));
}

test "fabric resolves an unstated format" {
    var spy: SniffSpy = .{
        .calls = 0,
        .seen = c.k_ra8_imgdec_format_none,
        .caps_fmt = c.k_ra8_imgdec_format_png,
    };
    const dec: c.ra8_imgdec_t = .{ .iface = &k_spy_iface, .ctx = &spy };

    const png = [_]u8{ 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00 };
    var dst: [k_dst_bytes]u8 = @splat(0);

    const req = makeReq(&png, png.len, &dst);
    var out: c.ra8_imgdec_image_t = .{};

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_decode(&dec, &req, &out));
    try std.testing.expectEqual(@as(u32, 1), spy.calls);
    try std.testing.expectEqual(c.k_ra8_imgdec_format_png, spy.seen);
    try std.testing.expectEqual(c.k_ra8_imgdec_format_png, out.format);
}

test "fabric gates a sniffed format" {
    var spy: SniffSpy = .{
        .calls = 0,
        .seen = c.k_ra8_imgdec_format_none,
        .caps_fmt = c.k_ra8_imgdec_format_webp,
    };
    const dec: c.ra8_imgdec_t = .{ .iface = &k_spy_iface, .ctx = &spy };

    const png = [_]u8{ 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00 };
    var dst: [k_dst_bytes]u8 = @splat(0);

    const req = makeReq(&png, png.len, &dst);
    var out: c.ra8_imgdec_image_t = .{};

    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_imgdec_decode(&dec, &req, &out));
    try std.testing.expectEqual(@as(u32, 0), spy.calls);
    try std.testing.expectEqual(@as(u32, 0), out.width_px);
}

test "fabric refuses unrecognised bytes" {
    var spy: SniffSpy = .{
        .calls = 0,
        .seen = c.k_ra8_imgdec_format_none,
        .caps_fmt = c.k_ra8_imgdec_format_mask,
    };
    const dec: c.ra8_imgdec_t = .{ .iface = &k_spy_iface, .ctx = &spy };

    const junk = [_]u8{ 0x12, 0x34, 0x56, 0x78 };
    var dst: [k_dst_bytes]u8 = @splat(0);

    const req = makeReq(&junk, junk.len, &dst);
    var out: c.ra8_imgdec_image_t = .{};

    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_imgdec_decode(&dec, &req, &out));
    try std.testing.expectEqual(@as(u32, 0), spy.calls);
}

test "a declared format is taken as given" {
    var spy: SniffSpy = .{
        .calls = 0,
        .seen = c.k_ra8_imgdec_format_none,
        .caps_fmt = c.k_ra8_imgdec_format_tga,
    };
    const dec: c.ra8_imgdec_t = .{ .iface = &k_spy_iface, .ctx = &spy };

    const tga = [_]u8{ 0x00, 0x00, 0x02, 0x00, 0x00, 0x00 };
    var dst: [k_dst_bytes]u8 = @splat(0);

    var req = makeReq(&tga, tga.len, &dst);
    req.format = c.k_ra8_imgdec_format_tga;
    var out: c.ra8_imgdec_image_t = .{};

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_decode(&dec, &req, &out));
    try std.testing.expectEqual(@as(u32, 1), spy.calls);
    try std.testing.expectEqual(c.k_ra8_imgdec_format_tga, spy.seen);
}

test "sniff reads no more than its published window" {
    try std.testing.expectEqual(@as(u32, 12), c.k_ra8_imgdec_sniff_bytes);

    var buf: [c.k_ra8_imgdec_sniff_bytes]u8 = @splat(0);
    @memcpy(buf[0..4], "RIFF");
    @memcpy(buf[8..12], "WEBP");

    var got: c.ra8_imgdec_format_t = c.k_ra8_imgdec_format_none;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_sniff(&buf, c.k_ra8_imgdec_sniff_bytes, &got));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_webp, got);
}

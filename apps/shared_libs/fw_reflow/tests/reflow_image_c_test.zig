// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests + MC/DC for `apps/shared_libs/fw_reflow/src/reflow_image.zig`
//! (`test_reflow_image.c` port).

const std = @import("std");
const c = @import("fw_reflow");
extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: u8) callconv(.c) u16;
const k_ra8_gfx_format_rgb888: u8 = 3;
const k_ra8_gfx_format_argb8888: u8 = 4;
const k_ra8_ok_u16: u16 = 0;
extern fn fw_jpeg_sw_encode(rgb_buf: ?[*]const u8, width: u16, height: u16, quality: u8, out_buf: ?[*]u8, out_buf_len: u32, out_len: ?*u32) callconv(.c) u16;

const k_t_kib: usize = 1024;
const k_t_scratch_kib: usize = 64;
const k_t_tiny_dst_cap: usize = 48;

const s_png_2x2 = [_]u8{
    137, 80,  78,  71, 13,  10,  26,  10,  0,   0,   0,   13,  73,  72,  68,  82,  0,   0,  0,   2,
    0,   0,   0,   2,  8,   2,   0,   0,   0,   253, 212, 154, 115, 0,   0,   0,   22,  73, 68,  65,
    84,  120, 156, 99, 248, 207, 192, 192, 240, 159, 129, 145, 129, 225, 255, 255, 255, 12, 0,   30,
    246, 4,   253, 9,  237, 52,  62,  0,   0,   0,   0,   73,  69,  78,  68,  174, 66,  96, 130,
};

const s_junk = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };

const s_webp_lossless_8x8 = [_]u8{
    0x52, 0x49, 0x46, 0x46, 0x2C, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56,
    0x50, 0x38, 0x4C, 0x1F, 0x00, 0x00, 0x00, 0x2F, 0x07, 0xC0, 0x01, 0x00, 0xCD,
    0x65, 0x44, 0xFF, 0x63, 0x17, 0x85, 0x28, 0x78, 0xFF, 0x03, 0x42, 0x02, 0xC2,
    0x14, 0xFF, 0x77, 0x6A, 0x0E, 0x0C, 0x48, 0xC4, 0x04, 0x80, 0xAD, 0x0D, 0x00,
};

const s_riff_not_webp = [_]u8{
    0x52, 0x49, 0x46, 0x46, 0x08, 0x00, 0x00, 0x00,
    0x57, 0x41, 0x56, 0x45, 0x00, 0x00, 0x00, 0x00,
};

const k_t_webp_dim: u32 = 8;
const k_t_webp_r_step: u32 = 32;
const k_t_webp_g_step: u32 = 32;
const k_t_webp_b_step: u32 = 16;
const k_t_webp_byte_max: u32 = 255;

const k_red: u32 = 0xFF0000;
const k_green: u32 = 0x00FF00;
const k_blue: u32 = 0x0000FF;
const k_white: u32 = 0xFFFFFF;

var s_scratch: [k_t_scratch_kib * k_t_kib]u8 = @splat(0);
var s_tiny: [k_t_tiny_dst_cap]u8 = @splat(0);

fn fbPx(fb: [*]const u8, w: i32, x: i32, y: i32) u32 {
    const i: usize = @intCast(((y * w) + x) * 3);
    return (@as(u32, fb[i]) << 16) | (@as(u32, fb[i + 1]) << 8) | @as(u32, fb[i + 2]);
}

test "ra8_img_probe_size: 2x2 PNG + null guards" {
    var w: i32 = 0;
    var h: i32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_img_probe_size(&s_png_2x2, s_png_2x2.len, &w, &h));
    try std.testing.expectEqual(@as(i32, 2), w);
    try std.testing.expectEqual(@as(i32, 2), h);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_img_probe_size(null, 1, &w, &h));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_img_probe_size(&s_png_2x2, s_png_2x2.len, null, &h));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_img_probe_size(&s_junk, s_junk.len, &w, &h));
}

test "ra8_img_decode_blit: exact pixels 1:1 and 2x" {
    var arena = c.ra8_img_arena_t{ .base = &s_scratch, .cap = s_scratch.len, .offset = 0, .live = 0 };
    var fb: [4 * 4 * 3]u8 = @splat(0);
    try std.testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&fb, 4, 4, k_ra8_gfx_format_rgb888));

    var ow: i32 = 0;
    var oh: i32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_img_decode_blit(&arena, &s_png_2x2, s_png_2x2.len, 0, 0, 2, 2, &ow, &oh),
    );
    try std.testing.expectEqual(@as(i32, 2), ow);
    try std.testing.expectEqual(@as(i32, 2), oh);
    try std.testing.expectEqual(k_red, fbPx(&fb, 4, 0, 0));
    try std.testing.expectEqual(k_green, fbPx(&fb, 4, 1, 0));
    try std.testing.expectEqual(k_blue, fbPx(&fb, 4, 0, 1));
    try std.testing.expectEqual(k_white, fbPx(&fb, 4, 1, 1));
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
    try std.testing.expectEqual(@as(usize, 0), arena.live);

    @memset(&fb, 0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_img_decode_blit(&arena, &s_png_2x2, s_png_2x2.len, 0, 0, 4, 4, &ow, &oh),
    );
    try std.testing.expectEqual(@as(i32, 4), ow);
    try std.testing.expectEqual(@as(i32, 4), oh);
    try std.testing.expectEqual(k_red, fbPx(&fb, 4, 0, 0));
    try std.testing.expectEqual(k_green, fbPx(&fb, 4, 3, 0));
    try std.testing.expectEqual(k_blue, fbPx(&fb, 4, 0, 3));
    try std.testing.expectEqual(k_white, fbPx(&fb, 4, 3, 3));
}

test "ra8_img_decode_blit precondition MC/DC: len==0||box_w<1||box_h<1" {
    var arena = c.ra8_img_arena_t{ .base = &s_scratch, .cap = s_scratch.len, .offset = 0, .live = 0 };
    var fb: [4 * 4 * 3]u8 = @splat(0);
    try std.testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&fb, 4, 4, k_ra8_gfx_format_rgb888));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_img_decode_blit(&arena, &s_png_2x2, s_png_2x2.len, 0, 0, 2, 2, null, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_img_decode_blit(&arena, &s_png_2x2, 0, 0, 0, 2, 2, null, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_img_decode_blit(&arena, &s_png_2x2, s_png_2x2.len, 0, 0, 0, 2, null, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_img_decode_blit(&arena, &s_png_2x2, s_png_2x2.len, 0, 0, 2, 0, null, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_img_decode_blit(null, &s_png_2x2, s_png_2x2.len, 0, 0, 2, 2, null, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_img_decode_blit(&arena, null, s_png_2x2.len, 0, 0, 2, 2, null, null));
}

fn mirrorFitWidthLimited(box_w: i32, src_h: i32, box_h: i32, src_w: i32) u8 {
    if ((@as(i64, box_w) * @as(i64, src_h)) <= (@as(i64, box_h) * @as(i64, src_w))) {
        return 1;
    }
    return 0;
}

test "internal_fit_box branch MC/DC: box_w*src_h <= box_h*src_w" {
    try std.testing.expectEqual(@as(u8, 1), mirrorFitWidthLimited(2, 2, 4, 2));
    try std.testing.expectEqual(@as(u8, 0), mirrorFitWidthLimited(4, 2, 2, 2));

    var arena = c.ra8_img_arena_t{ .base = &s_scratch, .cap = s_scratch.len, .offset = 0, .live = 0 };
    var fb: [8 * 8 * 3]u8 = @splat(0);
    try std.testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&fb, 8, 8, k_ra8_gfx_format_rgb888));
    var ow: i32 = 0;
    var oh: i32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_img_decode_blit(&arena, &s_png_2x2, s_png_2x2.len, 0, 0, 2, 8, &ow, &oh));
    try std.testing.expectEqual(@as(i32, 2), ow);
    try std.testing.expectEqual(@as(i32, 2), oh);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_img_decode_blit(&arena, &s_png_2x2, s_png_2x2.len, 0, 0, 8, 2, &ow, &oh));
    try std.testing.expectEqual(@as(i32, 2), ow);
    try std.testing.expectEqual(@as(i32, 2), oh);
}

fn mirrorDecodeIsOom(reason: ?[]const u8) u8 {
    if (reason) |r| {
        if (std.mem.indexOf(u8, r, "outofmem") != null) return 1;
    }
    return 0;
}

test "internal_decode_fail MC/DC: reason!=NULL && strstr(outofmem)" {
    try std.testing.expectEqual(@as(u8, 1), mirrorDecodeIsOom("outofmem"));
    try std.testing.expectEqual(@as(u8, 0), mirrorDecodeIsOom(null));
    try std.testing.expectEqual(@as(u8, 0), mirrorDecodeIsOom("bad png sig"));
}

test "ra8_img_decode_blit decode-fail MC/DC: no_mem vs not_supported" {
    var fb: [4 * 4 * 3]u8 = @splat(0);
    try std.testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&fb, 4, 4, k_ra8_gfx_format_rgb888));

    var small = c.ra8_img_arena_t{ .base = &s_tiny, .cap = s_tiny.len, .offset = 0, .live = 0 };
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_img_decode_blit(&small, &s_png_2x2, s_png_2x2.len, 0, 0, 4, 4, null, null),
    );
    try std.testing.expectEqual(@as(usize, 0), small.offset);
    try std.testing.expectEqual(@as(usize, 0), small.live);

    var big = c.ra8_img_arena_t{ .base = &s_scratch, .cap = s_scratch.len, .offset = 0, .live = 0 };
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_img_decode_blit(&big, &s_junk, s_junk.len, 0, 0, 4, 4, null, null),
    );
    try std.testing.expectEqual(@as(usize, 0), big.offset);
    try std.testing.expectEqual(@as(usize, 0), big.live);
}

test "ra8_img_decode_blit: arena drain on failure + s_tiny-arena no_mem" {
    var arena = c.ra8_img_arena_t{ .base = &s_scratch, .cap = s_scratch.len, .offset = 0, .live = 0 };
    var fb: [4 * 4 * 3]u8 = @splat(0);
    try std.testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&fb, 4, 4, k_ra8_gfx_format_rgb888));

    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_img_decode_blit(&arena, &s_junk, s_junk.len, 0, 0, 4, 4, null, null),
    );
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
    try std.testing.expectEqual(@as(usize, 0), arena.live);

    var small = c.ra8_img_arena_t{ .base = &s_tiny, .cap = s_tiny.len, .offset = 0, .live = 0 };
    const e = c.ra8_img_decode_blit(&small, &s_png_2x2, s_png_2x2.len, 0, 0, 4, 4, null, null);
    try std.testing.expect((e == c.k_ra8_err_no_mem) or (e == c.k_ra8_err_not_supported));
    try std.testing.expectEqual(@as(usize, 0), small.offset);
    try std.testing.expectEqual(@as(usize, 0), small.live);
}

test "ra8_img_probe_size reads a WebP header" {
    var w: i32 = 0;
    var h: i32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_img_probe_size(&s_webp_lossless_8x8, s_webp_lossless_8x8.len, &w, &h),
    );
    try std.testing.expectEqual(@as(i32, @intCast(k_t_webp_dim)), w);
    try std.testing.expectEqual(@as(i32, @intCast(k_t_webp_dim)), h);
}

test "ra8_img_decode_blit blits a WebP bit-exact" {
    var fb: [k_t_webp_dim * k_t_webp_dim * 3]u8 = @splat(0);
    try std.testing.expectEqual(
        k_ra8_ok_u16,
        fw_gfx_init(&fb, @intCast(k_t_webp_dim), @intCast(k_t_webp_dim), k_ra8_gfx_format_rgb888),
    );

    var arena = c.ra8_img_arena_t{ .base = &s_scratch, .cap = s_scratch.len, .offset = 0, .live = 0 };
    var out_w: i32 = 0;
    var out_h: i32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_img_decode_blit(
            &arena,
            &s_webp_lossless_8x8,
            s_webp_lossless_8x8.len,
            0,
            0,
            @intCast(k_t_webp_dim),
            @intCast(k_t_webp_dim),
            &out_w,
            &out_h,
        ),
    );
    try std.testing.expectEqual(@as(i32, @intCast(k_t_webp_dim)), out_w);
    try std.testing.expectEqual(@as(i32, @intCast(k_t_webp_dim)), out_h);

    for (0..k_t_webp_dim) |y| {
        for (0..k_t_webp_dim) |x| {
            const yu: u32 = @intCast(y);
            const xu: u32 = @intCast(x);
            const er = (xu * k_t_webp_r_step) & k_t_webp_byte_max;
            const eg = (yu * k_t_webp_g_step) & k_t_webp_byte_max;
            const eb = ((xu + yu) * k_t_webp_b_step) & k_t_webp_byte_max;
            const want = (er << 16) | (eg << 8) | eb;
            try std.testing.expectEqual(want, fbPx(&fb, @intCast(k_t_webp_dim), @intCast(x), @intCast(y)));
        }
    }
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
    try std.testing.expectEqual(@as(usize, 0), arena.live);
}

test "WebP signature: non-WebP bytes fall through to stb_image" {
    var w: i32 = 0;
    var h: i32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_img_probe_size(&s_junk, s_junk.len, &w, &h));
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_img_probe_size(&s_riff_not_webp, s_riff_not_webp.len, &w, &h),
    );

    var fb: [4 * 4 * 3]u8 = @splat(0);
    try std.testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&fb, 4, 4, k_ra8_gfx_format_rgb888));
    var arena = c.ra8_img_arena_t{ .base = &s_scratch, .cap = s_scratch.len, .offset = 0, .live = 0 };
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_img_decode_blit(&arena, &s_riff_not_webp, s_riff_not_webp.len, 0, 0, 4, 4, null, null),
    );
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
    try std.testing.expectEqual(@as(usize, 0), arena.live);
}

test "ra8_img_decode_blit: WebP canvas larger than the arena -> no_mem" {
    var fb: [k_t_webp_dim * k_t_webp_dim * 3]u8 = @splat(0);
    try std.testing.expectEqual(
        k_ra8_ok_u16,
        fw_gfx_init(&fb, @intCast(k_t_webp_dim), @intCast(k_t_webp_dim), k_ra8_gfx_format_rgb888),
    );

    var arena = c.ra8_img_arena_t{ .base = &s_tiny, .cap = s_tiny.len, .offset = 0, .live = 0 };
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_img_decode_blit(
            &arena,
            &s_webp_lossless_8x8,
            s_webp_lossless_8x8.len,
            0,
            0,
            @intCast(k_t_webp_dim),
            @intCast(k_t_webp_dim),
            null,
            null,
        ),
    );
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
    try std.testing.expectEqual(@as(usize, 0), arena.live);
}

test "ra8_img_decode_gray8: PNG + WebP gray8 output & drained arena" {
    var gray: [k_t_webp_dim * k_t_webp_dim]u8 = @splat(0);
    var arena = c.ra8_img_arena_t{ .base = &s_scratch, .cap = s_scratch.len, .offset = 0, .live = 0 };
    var ow: u32 = 0;
    var oh: u32 = 0;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_img_decode_gray8(&arena, &s_png_2x2, s_png_2x2.len, &gray, gray.len, &ow, &oh),
    );
    try std.testing.expectEqual(@as(u32, 2), ow);
    try std.testing.expectEqual(@as(u32, 2), oh);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
    try std.testing.expectEqual(@as(usize, 0), arena.live);
    try std.testing.expectEqual(@as(u8, 76), gray[0]);
    try std.testing.expectEqual(@as(u8, 149), gray[1]);
    try std.testing.expectEqual(@as(u8, 28), gray[2]);
    try std.testing.expectEqual(@as(u8, 255), gray[3]);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_img_decode_gray8(
            &arena,
            &s_webp_lossless_8x8,
            s_webp_lossless_8x8.len,
            &gray,
            gray.len,
            &ow,
            &oh,
        ),
    );
    try std.testing.expectEqual(k_t_webp_dim, ow);
    try std.testing.expectEqual(k_t_webp_dim, oh);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
    try std.testing.expectEqual(@as(usize, 0), arena.live);
    for (0..k_t_webp_dim) |y| {
        for (0..k_t_webp_dim) |x| {
            const yu: u32 = @intCast(y);
            const xu: u32 = @intCast(x);
            const er = (xu * k_t_webp_r_step) & k_t_webp_byte_max;
            const eg = (yu * k_t_webp_g_step) & k_t_webp_byte_max;
            const eb = ((xu + yu) * k_t_webp_b_step) & k_t_webp_byte_max;
            const want: u8 = @intCast(((er * 77) + (eg * 150) + (eb * 29)) >> 8);
            try std.testing.expectEqual(want, gray[(y * k_t_webp_dim) + x]);
        }
    }
}

test "ra8_img_decode_gray8: guards, SVG reject, dst/arena no_mem" {
    var gray: [k_t_webp_dim * k_t_webp_dim]u8 = @splat(0);
    const k_svg = "<svg xmlns='http://www.w3.org/2000/svg' width='8' height='8'/>";
    var arena = c.ra8_img_arena_t{ .base = &s_scratch, .cap = s_scratch.len, .offset = 0, .live = 0 };
    var ow: u32 = 0;
    var oh: u32 = 0;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_img_decode_gray8(null, &s_png_2x2, s_png_2x2.len, &gray, gray.len, &ow, &oh));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_img_decode_gray8(&arena, null, 1, &gray, gray.len, &ow, &oh));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_img_decode_gray8(&arena, &s_png_2x2, s_png_2x2.len, null, gray.len, &ow, &oh));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_img_decode_gray8(&arena, &s_png_2x2, s_png_2x2.len, &gray, gray.len, null, &oh));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_img_decode_gray8(&arena, &s_png_2x2, s_png_2x2.len, &gray, gray.len, &ow, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_img_decode_gray8(&arena, &s_png_2x2, 0, &gray, gray.len, &ow, &oh));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_img_decode_gray8(&arena, &s_png_2x2, s_png_2x2.len, &gray, 0, &ow, &oh));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_img_decode_gray8(&arena, k_svg, k_svg.len, &gray, gray.len, &ow, &oh));
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_img_decode_gray8(&arena, &s_png_2x2, s_png_2x2.len, &gray, 3, &ow, &oh));
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_img_decode_gray8(&arena, &s_webp_lossless_8x8, s_webp_lossless_8x8.len, &gray, 63, &ow, &oh),
    );
    var small_arena = c.ra8_img_arena_t{ .base = &s_tiny, .cap = s_tiny.len, .offset = 0, .live = 0 };
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_img_decode_gray8(&small_arena, &s_webp_lossless_8x8, s_webp_lossless_8x8.len, &gray, gray.len, &ow, &oh),
    );
    try std.testing.expectEqual(@as(usize, 0), small_arena.offset);
    try std.testing.expectEqual(@as(usize, 0), small_arena.live);
}

test "fw_imgdec_mux routing: BMP, GIF, and JPEG probe/blit/gray8" {
    const s_bmp = [_]u8{
        0x42, 0x4D, 0x46, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x36, 0x00,
        0x00, 0x00, 0x28, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x02, 0x00,
        0x00, 0x00, 0x01, 0x00, 0x18, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00,
        0x00, 0x00, 0x13, 0x0B, 0x00, 0x00, 0x13, 0x0B, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0x00, 0x00, 0x00, 0xFF, 0x00,
        0x00, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x00,
    };
    const s_gif = [_]u8{
        0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x02, 0x00, 0x02,
        0x00, 0x81, 0x00, 0x00, 0xFF, 0x00, 0x00, 0x00, 0xFF,
        0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0x2C, 0x00,
        0x00, 0x00, 0x00, 0x02, 0x00, 0x02, 0x00, 0x00, 0x02,
        0x03, 0x44, 0x34, 0x05, 0x00,
    };
    const k_jpg_w: u32 = 16;
    const k_jpg_h: u32 = 16;
    const k_jpg_rgb: u32 = 3;
    const k_jpg_px: u32 = k_jpg_w * k_jpg_h;
    const k_jpg_cap: usize = 4096;
    const k_jpg_q: u8 = 95;
    const k_mse_max: u64 = 65;
    const k_bmp_dim: u32 = 2;
    const k_gray_cap: usize = 4;
    const k_luma_r: u8 = 76;
    const k_luma_g: u8 = 149;
    const k_luma_b: u8 = 28;
    const k_luma_w: u8 = 255;
    const k_jpg_step: u32 = 16;
    const k_jpg_step_b: u32 = 8;

    var fb: [k_jpg_px * k_jpg_rgb]u8 = @splat(0);
    var arena = c.ra8_img_arena_t{ .base = &s_scratch, .cap = s_scratch.len, .offset = 0, .live = 0 };
    var pw: i32 = 0;
    var ph: i32 = 0;
    var gw: u32 = 0;
    var gh: u32 = 0;

    const FmtCase = struct {
        data: []const u8,
        px: [4]u32,
        gray: [4]u8,
    };
    const cases = [_]FmtCase{
        .{ .data = &s_bmp, .px = .{ k_red, k_white, k_blue, k_green }, .gray = .{ k_luma_r, k_luma_w, k_luma_b, k_luma_g } },
        .{ .data = &s_gif, .px = .{ k_red, k_green, k_blue, k_white }, .gray = .{ k_luma_r, k_luma_g, k_luma_b, k_luma_w } },
    };
    const dim2: i32 = @intCast(k_bmp_dim);
    try std.testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&fb, dim2, dim2, k_ra8_gfx_format_rgb888));
    for (cases) |tc| {
        var gray: [k_gray_cap]u8 = @splat(0);
        @memset(&fb, 0);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_img_probe_size(tc.data.ptr, tc.data.len, &pw, &ph));
        try std.testing.expect((pw == dim2) and (ph == dim2));
        const brc = c.ra8_img_decode_blit(&arena, tc.data.ptr, tc.data.len, 0, 0, dim2, dim2, &pw, &ph);
        try std.testing.expect((brc == c.k_ra8_ok) and (arena.offset == 0) and (arena.live == 0));
        try std.testing.expectEqual(tc.px[0], fbPx(&fb, dim2, 0, 0));
        try std.testing.expectEqual(tc.px[1], fbPx(&fb, dim2, 1, 0));
        try std.testing.expectEqual(tc.px[2], fbPx(&fb, dim2, 0, 1));
        try std.testing.expectEqual(tc.px[3], fbPx(&fb, dim2, 1, 1));
        const grc = c.ra8_img_decode_gray8(&arena, tc.data.ptr, tc.data.len, &gray, gray.len, &gw, &gh);
        try std.testing.expect((grc == c.k_ra8_ok) and (gw == k_bmp_dim) and (gh == k_bmp_dim));
        try std.testing.expectEqualSlices(u8, &tc.gray, &gray);
    }

    // Baseline JPEG through fw_jpeg backend.
    var rgb_in: [k_jpg_px * k_jpg_rgb]u8 = @splat(0);
    var jpg: [k_jpg_cap]u8 = @splat(0);
    var gray_jpg: [k_jpg_px]u8 = @splat(0);
    for (0..k_jpg_h) |y| {
        for (0..k_jpg_w) |x| {
            const yu: u32 = @intCast(y);
            const xu: u32 = @intCast(x);
            const i: usize = ((y * k_jpg_w) + x) * k_jpg_rgb;
            rgb_in[i + 0] = @intCast((xu * k_jpg_step) & 0xFF);
            rgb_in[i + 1] = @intCast((yu * k_jpg_step) & 0xFF);
            rgb_in[i + 2] = @intCast(((xu + yu) * k_jpg_step_b) & 0xFF);
        }
    }
    var jlen: u32 = 0;
    const jw: i32 = @intCast(k_jpg_w);
    const jh: i32 = @intCast(k_jpg_h);
    try std.testing.expectEqual(
        k_ra8_ok_u16,
        fw_jpeg_sw_encode(&rgb_in, @intCast(k_jpg_w), @intCast(k_jpg_h), k_jpg_q, &jpg, jpg.len, &jlen),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_img_probe_size(&jpg, jlen, &pw, &ph));
    try std.testing.expect((pw == jw) and (ph == jh));
    try std.testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&fb, @intCast(jw), @intCast(jh), k_ra8_gfx_format_rgb888));
    @memset(&fb, 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_img_decode_blit(&arena, &jpg, jlen, 0, 0, jw, jh, &pw, &ph));
    try std.testing.expect((arena.offset == 0) and (arena.live == 0));

    var mse_acc: u64 = 0;
    for (0..(k_jpg_px * k_jpg_rgb)) |i| {
        const d: i32 = @as(i32, fb[i]) - @as(i32, rgb_in[i]);
        mse_acc += @intCast(d * d);
    }
    try std.testing.expect((mse_acc / (k_jpg_px * k_jpg_rgb)) <= k_mse_max);

    const jgrc = c.ra8_img_decode_gray8(&arena, &jpg, jlen, &gray_jpg, gray_jpg.len, &gw, &gh);
    try std.testing.expect((jgrc == c.k_ra8_ok) and (gw == k_jpg_w) and (gh == k_jpg_h));
    try std.testing.expect((arena.offset == 0) and (arena.live == 0));

    var small_arena = c.ra8_img_arena_t{ .base = &s_tiny, .cap = s_tiny.len, .offset = 0, .live = 0 };
    const nrc = c.ra8_img_decode_blit(&small_arena, &jpg, jlen, 0, 0, jw, jh, null, null);
    try std.testing.expect((nrc == c.k_ra8_err_no_mem) and (small_arena.offset == 0) and (small_arena.live == 0));
}

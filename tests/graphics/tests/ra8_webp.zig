// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_imgdec = @import("fw_imgdec");
const fw_webp = @import("fw_webp");
const fw_err = fw_core.err;

fn webpGetInfo(data: ?[*]const u8, size: usize, out_w: ?*u32, out_h: ?*u32) fw_err.Err {
    const raw = data orelse return fw_err.null_ptr;
    const w = out_w orelse return fw_err.null_ptr;
    const h = out_h orelse return fw_err.null_ptr;
    return fw_webp.getInfoCode(raw[0..size], w, h);
}

fn webpDecodeRgba(
    data: ?[*]const u8,
    size: usize,
    arena: ?*fw_webp.Scratch,
    out_rgba: ?[*]u8,
    out_stride: usize,
    out_capacity: usize,
    out_w: ?*u32,
    out_h: ?*u32,
) fw_err.Err {
    const raw = data orelse return fw_err.null_ptr;
    const scratch = arena orelse return fw_err.null_ptr;
    const dst = out_rgba orelse return fw_err.null_ptr;
    return fw_webp.decodeRgbaCode(raw[0..size], scratch, dst[0..out_capacity], out_stride, out_w, out_h);
}

const t_scratch_log2: u5 = 20;
const t_tiny_cap: usize = 64;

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

const webp_tall = [_]u8{
    0x52, 0x49, 0x46, 0x46, 0x18, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56, 0x50, 0x38, 0x4C,
    0x0C, 0x00, 0x00, 0x00, 0x2F, 0x01, 0xC0, 0x01, 0x08, 0x28, 0x45, 0x15, 0xEA, 0xD1, 0xFF, 0x00,
};

const dim: u32 = 8;
const bpp: u32 = 4;
const stride: usize = dim * bpp;
const fb_bytes: usize = dim * stride;
const alpha_opq: u8 = 255;

var test_scratch: [1 << t_scratch_log2]u8 align(16) = @splat(0);

fn internalFreshArena() fw_webp.Scratch {
    return .{
        .base = &test_scratch,
        .cap = test_scratch.len,
        .offset = 0,
        .live = 0,
    };
}

test "fw_webp_decode_rgba: lossless golden + arena drain" {
    var arena = internalFreshArena();
    var fb: [fb_bytes]u8 = @splat(0);
    var w: u32 = 0;
    var h: u32 = 0;

    const e = webpDecodeRgba(
        &webp_lossless,
        webp_lossless.len,
        &arena,
        &fb,
        stride,
        fb.len,
        &w,
        &h,
    );
    try std.testing.expectEqual(fw_err.ok, e);
    try std.testing.expectEqual(dim, w);
    try std.testing.expectEqual(dim, h);

    for (0..dim) |y| {
        for (0..dim) |x| {
            const p = fb[y * stride + x * bpp ..][0..bpp];
            const er: u8 = @intCast((x * 32) & 0xFF);
            const eg: u8 = @intCast((y * 32) & 0xFF);
            const eb: u8 = @intCast(((x + y) * 16) & 0xFF);
            try std.testing.expectEqual(er, p[0]);
            try std.testing.expectEqual(eg, p[1]);
            try std.testing.expectEqual(eb, p[2]);
            try std.testing.expectEqual(alpha_opq, p[3]);
        }
    }

    try std.testing.expectEqual(@as(usize, 0), arena.live);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
}

test "fw_webp_decode_rgba: lossy path runs" {
    var arena = internalFreshArena();
    var fb: [fb_bytes]u8 = @splat(0);
    var w: u32 = 0;
    var h: u32 = 0;

    const e = webpDecodeRgba(
        &webp_lossy,
        webp_lossy.len,
        &arena,
        &fb,
        stride,
        fb.len,
        &w,
        &h,
    );
    try std.testing.expectEqual(fw_err.ok, e);
    try std.testing.expectEqual(dim, w);
    try std.testing.expectEqual(dim, h);
    try std.testing.expectEqual(@as(usize, 0), arena.live);
}

test "fw_webp_get_info: ok + null/empty guards" {
    var w: u32 = 0;
    var h: u32 = 0;

    try std.testing.expectEqual(fw_err.ok, webpGetInfo(&webp_lossless, webp_lossless.len, &w, &h));
    try std.testing.expectEqual(dim, w);
    try std.testing.expectEqual(dim, h);

    try std.testing.expectEqual(fw_err.null_ptr, webpGetInfo(null, 4, &w, &h));
    try std.testing.expectEqual(fw_err.null_ptr, webpGetInfo(&webp_lossless, webp_lossless.len, null, &h));
    try std.testing.expectEqual(fw_err.null_ptr, webpGetInfo(&webp_lossless, webp_lossless.len, &w, null));
    try std.testing.expectEqual(fw_err.invalid_arg, webpGetInfo(&webp_lossless, 0, &w, &h));
}

test "fw_webp_get_info: garbage rejected" {
    const garbage = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0x11, 0x22, 0x33 };
    var w: u32 = 0;
    var h: u32 = 0;
    try std.testing.expectEqual(
        fw_err.validation_failed,
        webpGetInfo(&garbage, garbage.len, &w, &h),
    );
}

test "fw_webp_get_info: dimension cap MC/DC" {
    var w: u32 = 0;
    var h: u32 = 0;

    try std.testing.expectEqual(fw_err.ok, webpGetInfo(&webp_lossless, webp_lossless.len, &w, &h));
    try std.testing.expectEqual(fw_err.not_supported, webpGetInfo(&webp_wide, webp_wide.len, &w, &h));
    try std.testing.expectEqual(fw_err.not_supported, webpGetInfo(&webp_tall, webp_tall.len, &w, &h));
}

test "fw_webp_decode_rgba: null guards" {
    var arena = internalFreshArena();
    var fb: [fb_bytes]u8 = @splat(0);

    try std.testing.expectEqual(
        fw_err.null_ptr,
        webpDecodeRgba(null, 4, &arena, &fb, stride, fb.len, null, null),
    );
    try std.testing.expectEqual(
        fw_err.null_ptr,
        webpDecodeRgba(&webp_lossless, webp_lossless.len, null, &fb, stride, fb.len, null, null),
    );
    try std.testing.expectEqual(
        fw_err.null_ptr,
        webpDecodeRgba(&webp_lossless, webp_lossless.len, &arena, null, stride, fb.len, null, null),
    );
}

test "fw_webp_decode_rgba: header error propagates" {
    var arena = internalFreshArena();
    var fb: [fb_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_err.not_supported,
        webpDecodeRgba(&webp_wide, webp_wide.len, &arena, &fb, stride, fb.len, null, null),
    );
}

test "fw_webp_decode_rgba: output-size MC/DC" {
    var fb: [fb_bytes]u8 = @splat(0);

    var a1 = internalFreshArena();
    try std.testing.expectEqual(
        fw_err.ok,
        webpDecodeRgba(&webp_lossless, webp_lossless.len, &a1, &fb, stride, fb.len, null, null),
    );

    var a2 = internalFreshArena();
    try std.testing.expectEqual(
        fw_err.range_check_failed,
        webpDecodeRgba(&webp_lossless, webp_lossless.len, &a2, &fb, bpp * 4, fb.len, null, null),
    );

    var a3 = internalFreshArena();
    try std.testing.expectEqual(
        fw_err.range_check_failed,
        webpDecodeRgba(&webp_lossless, webp_lossless.len, &a3, &fb, stride, 100, null, null),
    );
}

test "fw_webp_decode_rgba: stride > INT_MAX rejected" {
    var arena = internalFreshArena();
    var fb: [fb_bytes]u8 = @splat(0);
    const huge_stride: usize = @as(usize, @intCast(std.math.maxInt(c_int))) + 1;
    const huge_cap: usize = @as(usize, 1) << 40;
    try std.testing.expectEqual(
        fw_err.range_check_failed,
        webpDecodeRgba(&webp_lossless, webp_lossless.len, &arena, &fb, huge_stride, huge_cap, null, null),
    );
}

test "fw_webp_decode_rgba: arena OOM -> clean failure" {
    var tiny: [t_tiny_cap]u8 = @splat(0);
    var arena: fw_webp.Scratch = .{ .base = &tiny, .cap = tiny.len, .offset = 0, .live = 0 };
    var fb: [fb_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_err.validation_failed,
        webpDecodeRgba(&webp_lossless, webp_lossless.len, &arena, &fb, stride, fb.len, null, null),
    );
    try std.testing.expectEqual(@as(usize, 0), arena.live);
}

test "fw_webp scratch arena: alloc, calloc overflow, and free guards" {
    const scratch = fw_imgdec.scratch;
    var buf: [32]u8 = @splat(0);
    var a: fw_webp.Scratch = .{ .base = &buf, .cap = buf.len };

    try std.testing.expect(scratch.alloc(&a, 33) == null);
    const p1 = scratch.alloc(&a, 16);
    try std.testing.expect(p1 != null);
    try std.testing.expectEqual(@as(usize, 16), a.offset);

    const p2 = scratch.alloc(&a, 16);
    try std.testing.expect(p2 != null);
    try std.testing.expectEqual(@as(usize, 2), a.live);
    try std.testing.expect(scratch.alloc(&a, 16) == null);

    scratch.free(&a, p1);
    try std.testing.expectEqual(@as(usize, 1), a.live);
    try std.testing.expectEqual(@as(usize, 32), a.offset);
    scratch.free(&a, p2);
    try std.testing.expectEqual(@as(usize, 0), a.live);
    try std.testing.expectEqual(@as(usize, 0), a.offset);
    scratch.free(&a, p2);
    try std.testing.expectEqual(@as(usize, 0), a.live);

    var buf2: [t_tiny_cap]u8 = @splat(0);
    var b: fw_webp.Scratch = .{ .base = &buf2, .cap = buf2.len };
    try std.testing.expect(scratch.calloc(&b, std.math.maxInt(usize), 2) == null);
    const z = scratch.calloc(&b, 4, 4);
    try std.testing.expect(z != null);
    for (0..16) |i| try std.testing.expectEqual(@as(u8, 0), z.?[i]);
    const before = b.offset;
    try std.testing.expect(scratch.calloc(&b, 8, 0) == null);
    try std.testing.expectEqual(before, b.offset);
    scratch.free(&b, null);
    try std.testing.expectEqual(@as(usize, 1), b.live);
    scratch.free(&b, z);
    try std.testing.expectEqual(@as(usize, 0), b.live);
}

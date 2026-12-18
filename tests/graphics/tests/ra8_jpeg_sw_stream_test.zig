// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_jpeg_sw_stream.c`.

const std = @import("std");
const c = @import("graphics_test_compat");

const k_jpeg_quant_entries: usize = 64;
const k_jpeg_quant_all_ones: u8 = 1;
const k_jpeg_pattern_c_mul: u32 = 77;
const k_jpeg_marker_eoi: u8 = 0xD9;
const k_jpeg_marker_prefix: u8 = 0xFF;
const k_jpeg_chunk_bytes: u32 = 64;
const k_jpeg_pattern_x_mul: u32 = 5;

const k_t_w: u32 = 200;
const k_t_h: u32 = 90;
const k_t_big_w: u32 = 512;
const k_t_big_h: u32 = 512;
const k_t_win_cap: usize = 131072;
const k_t_src_cap: usize = 2 * 1024 * 1024;
const k_t_frame_cap: usize = 3 * 1024 * 1024;

var s_src: [k_t_src_cap]u8 = @splat(0);
var s_src_len: u32 = 0;
var s_rgb: [k_t_big_w * k_t_big_h * 3]u8 = @splat(0);
var s_ref: [k_t_frame_cap]u8 = @splat(0);
var s_got: [k_t_frame_cap]u8 = @splat(0);
var s_win: [k_t_win_cap]u8 = @splat(0);
var s_stripe: [k_t_big_w * 16 * 3]u8 = @splat(0);

const TSrc = struct {
    pos: usize = 0,
    chunk: usize = 0,
};

const TSink = struct {
    w: u16 = 0,
    h: u16 = 0,
    ch: u8 = 0,
    next_y: u32 = 0,
    abort_at: c.ra8_err_t = 0,
    abort_y: u16 = 0,
    failed: bool = false,
};

fn internalTPull(ctx: ?*anyopaque, buf: [*c]u8, cap: usize, got: [*c]usize) callconv(.c) c.ra8_err_t {
    const p: *TSrc = @ptrCast(@alignCast(ctx.?));
    const left: usize = @as(usize, s_src_len) - p.pos;
    var take: usize = @min(cap, left);
    if (p.chunk != 0 and take > p.chunk) {
        take = p.chunk;
    }
    @memcpy(buf[0..take], s_src[p.pos..][0..take]);
    p.pos += take;
    got.* = take;
    return c.k_ra8_ok;
}

fn internalTGeom(
    ctx: ?*anyopaque,
    width: u16,
    height: u16,
    channels: u8,
    stripe_rows: u16,
    out_stripe: [*c][*c]u8,
    out_stripe_cap: [*c]u32,
) callconv(.c) c.ra8_err_t {
    const s: *TSink = @ptrCast(@alignCast(ctx.?));
    if (s.w != width or s.h != height or s.ch != channels or stripe_rows > c.k_ra8_jpeg_sw_stream_mcu_rows_max) {
        s.failed = true;
        return c.k_ra8_err_invalid_arg;
    }
    out_stripe.* = &s_stripe;
    out_stripe_cap.* = @intCast(s_stripe.len);
    return c.k_ra8_ok;
}

fn internalTGeomAbort(
    ctx: ?*anyopaque,
    width: u16,
    height: u16,
    channels: u8,
    stripe_rows: u16,
    out_stripe: [*c][*c]u8,
    out_stripe_cap: [*c]u32,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = width;
    _ = height;
    _ = channels;
    _ = stripe_rows;
    _ = out_stripe;
    _ = out_stripe_cap;
    return c.k_ra8_err_no_mem;
}

fn internalTGeomTiny(
    ctx: ?*anyopaque,
    width: u16,
    height: u16,
    channels: u8,
    stripe_rows: u16,
    out_stripe: [*c][*c]u8,
    out_stripe_cap: [*c]u32,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = width;
    _ = height;
    _ = channels;
    _ = stripe_rows;
    out_stripe.* = &s_stripe;
    out_stripe_cap.* = 8;
    return c.k_ra8_ok;
}

fn internalTRows(
    ctx: ?*anyopaque,
    px: [*c]const u8,
    width: u16,
    y0: u16,
    nrows: u16,
    channels: u8,
) callconv(.c) c.ra8_err_t {
    const s: *TSink = @ptrCast(@alignCast(ctx.?));
    if (s.w != width or s.ch != channels or s.next_y != y0 or nrows < 1) {
        s.failed = true;
        return c.k_ra8_err_invalid_arg;
    }
    if (s.abort_at != c.k_ra8_ok and y0 >= s.abort_y) {
        return s.abort_at;
    }
    const dst_off: usize = @as(usize, y0) * width * channels;
    const nbytes: usize = @as(usize, nrows) * width * channels;
    @memcpy(s_got[dst_off..][0..nbytes], px[0..nbytes]);
    s.next_y += nrows;
    return c.k_ra8_ok;
}

fn internalEncodePattern(w: u32, h: u32, quality: u8) !void {
    for (0..h) |y| {
        for (0..w) |x| {
            for (0..3) |ch| {
                s_rgb[((y * w + x) * 3) + ch] = @intCast(
                    ((x * k_jpeg_pattern_x_mul) ^ (y * 3) ^ (ch * k_jpeg_pattern_c_mul)) & 0xFF,
                );
            }
        }
    }
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_jpeg_sw_encode(&s_rgb, @intCast(w), @intCast(h), quality, &s_src, s_src.len, &s_src_len),
    );
}

fn internalStreamDecode(w: u32, h: u32, chunk: usize, sink: *TSink) c.ra8_err_t {
    var pull_src: TSrc = .{ .pos = 0, .chunk = chunk };
    sink.w = @intCast(w);
    sink.h = @intCast(h);
    sink.ch = 3;
    sink.next_y = 0;
    return c.fw_jpeg_sw_decode_stripes(
        internalTPull,
        &pull_src,
        &s_win,
        s_win.len,
        internalTGeom,
        internalTRows,
        sink,
    );
}

test "jpeg stream: stripes == whole decode (odd dims + dribble)" {
    try internalEncodePattern(k_t_w, k_t_h, c.k_ra8_jpeg_sw_quality_default);
    var rw: u16 = 0;
    var rh: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_jpeg_sw_decode(&s_src, s_src_len, &s_ref, s_ref.len, &rw, &rh),
    );
    try std.testing.expectEqual(@as(u16, k_t_w), rw);
    try std.testing.expectEqual(@as(u16, k_t_h), rh);

    const frame_bytes: usize = k_t_w * k_t_h * 3;
    const chunks = [_]usize{ 0, 1, 13 };
    for (chunks) |chunk| {
        var sink: TSink = .{};
        @memset(s_got[0..frame_bytes], 0);
        try std.testing.expectEqual(c.k_ra8_ok, internalStreamDecode(k_t_w, k_t_h, chunk, &sink));
        try std.testing.expect(!sink.failed);
        try std.testing.expectEqual(k_t_h, sink.next_y);
        try std.testing.expectEqualSlices(u8, s_ref[0..frame_bytes], s_got[0..frame_bytes]);
    }
}

test "jpeg stream: window slides on a source larger than the window" {
    try internalEncodePattern(k_t_big_w, k_t_big_h, c.k_ra8_jpeg_sw_quality_max);
    try std.testing.expect(s_src_len > k_t_win_cap);
    var rw: u16 = 0;
    var rh: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_jpeg_sw_decode(&s_src, s_src_len, &s_ref, s_ref.len, &rw, &rh),
    );
    const frame_bytes: usize = k_t_big_w * k_t_big_h * 3;
    var sink: TSink = .{};
    @memset(s_got[0..frame_bytes], 0);
    try std.testing.expectEqual(c.k_ra8_ok, internalStreamDecode(k_t_big_w, k_t_big_h, 4096, &sink));
    try std.testing.expect(!sink.failed);
    try std.testing.expectEqualSlices(u8, s_ref[0..frame_bytes], s_got[0..frame_bytes]);
}

test "jpeg stream: null and sizing guards" {
    try internalEncodePattern(k_t_w, k_t_h, c.k_ra8_jpeg_sw_quality_default);
    var sink: TSink = .{};
    var pull_src: TSrc = .{};

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.fw_jpeg_sw_decode_stripes(null, &pull_src, &s_win, k_t_win_cap, internalTGeom, internalTRows, &sink),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.fw_jpeg_sw_decode_stripes(internalTPull, &pull_src, null, k_t_win_cap, internalTGeom, internalTRows, &sink),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.fw_jpeg_sw_decode_stripes(internalTPull, &pull_src, &s_win, 1024, internalTGeom, internalTRows, &sink),
    );
}

test "jpeg stream: malformed bitstreams fail closed" {
    try internalEncodePattern(k_t_w, k_t_h, c.k_ra8_jpeg_sw_quality_default);
    const full_len = s_src_len;
    var sink: TSink = .{ .w = k_t_w, .h = k_t_h, .ch = 3 };
    var pull_src: TSrc = .{};

    s_src[0] = 0x00;
    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.fw_jpeg_sw_decode_stripes(internalTPull, &pull_src, &s_win, k_t_win_cap, internalTGeom, internalTRows, &sink),
    );
    s_src[0] = k_jpeg_marker_prefix;

    s_src_len = 4;
    s_src[2] = k_jpeg_marker_prefix;
    s_src[3] = k_jpeg_marker_eoi;
    pull_src = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.fw_jpeg_sw_decode_stripes(internalTPull, &pull_src, &s_win, k_t_win_cap, internalTGeom, internalTRows, &sink),
    );

    try internalEncodePattern(k_t_w, k_t_h, c.k_ra8_jpeg_sw_quality_default);
    s_src_len = (full_len * 3) / k_jpeg_pattern_x_mul;
    sink = .{};
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, internalStreamDecode(k_t_w, k_t_h, 0, &sink));
}

test "jpeg stream: geometry hook refusals" {
    try internalEncodePattern(k_t_w, k_t_h, c.k_ra8_jpeg_sw_quality_default);
    var sink: TSink = .{};
    var pull_src: TSrc = .{};

    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.fw_jpeg_sw_decode_stripes(internalTPull, &pull_src, &s_win, k_t_win_cap, internalTGeomAbort, internalTRows, &sink),
    );

    pull_src = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.fw_jpeg_sw_decode_stripes(internalTPull, &pull_src, &s_win, k_t_win_cap, internalTGeomTiny, internalTRows, &sink),
    );
}

test "jpeg stream: sink abort propagates verbatim" {
    try internalEncodePattern(k_t_w, k_t_h, c.k_ra8_jpeg_sw_quality_default);
    var sink: TSink = .{ .abort_at = c.k_ra8_err_busy, .abort_y = 32 };
    const err = internalStreamDecode(k_t_w, k_t_h, 0, &sink);
    try std.testing.expect(!sink.failed);
    try std.testing.expectEqual(c.k_ra8_err_busy, err);
}

const s_jpeg_gray_hdr = [_]u8{
    0xFF, 0xD8,
    0xFF, 0xDB,
    0x00, 0x43,
    0x00,
};

const s_jpeg_gray_body = [_]u8{
    0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x08, 0x00, 0x08, 0x01, 0x01, 0x11, 0x00,
    0xFF, 0xC4, 0x00, 0x14, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xC4, 0x00, 0x14,
    0x10, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xDA, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00,
    0x3F, 0x00, 0x0F, 0xFF, 0xD9,
};

test "jpeg stream: grayscale stripes (1 channel)" {
    s_src_len = 0;
    @memcpy(s_src[0..s_jpeg_gray_hdr.len], &s_jpeg_gray_hdr);
    s_src_len = s_jpeg_gray_hdr.len;
    @memset(s_src[s_src_len..][0..k_jpeg_quant_entries], k_jpeg_quant_all_ones);
    s_src_len += k_jpeg_chunk_bytes;
    @memcpy(s_src[s_src_len..][0..s_jpeg_gray_body.len], &s_jpeg_gray_body);
    s_src_len += s_jpeg_gray_body.len;

    var pull_src: TSrc = .{};
    var sink: TSink = .{ .w = 8, .h = 8, .ch = 1 };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_jpeg_sw_decode_stripes(internalTPull, &pull_src, &s_win, k_t_win_cap, internalTGeom, internalTRows, &sink),
    );
    try std.testing.expect(!sink.failed);
    try std.testing.expectEqual(@as(u32, 8), sink.next_y);

    var rw: u16 = 0;
    var rh: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_jpeg_sw_decode(&s_src, s_src_len, &s_ref, s_ref.len, &rw, &rh),
    );
    for (0..k_jpeg_chunk_bytes) |i| {
        try std.testing.expectEqual(s_ref[i * 3], s_got[i]);
    }
}

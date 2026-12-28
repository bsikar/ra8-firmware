// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_jpeg = @import("fw_jpeg");
const fw_err = fw_core.err;
const jpeg_quality_default: u8 = 75;
const jpeg_quality_max: u8 = 100;
const jpeg_stream_mcu_rows_max: u8 = 16;

const jpeg_quant_entries: usize = 64;
const jpeg_quant_all_ones: u8 = 1;
const jpeg_pattern_c_mul: u32 = 77;
const jpeg_marker_eoi: u8 = 0xD9;
const jpeg_marker_prefix: u8 = 0xFF;
const jpeg_chunk_bytes: u32 = 64;
const jpeg_pattern_x_mul: u32 = 5;

const t_w: u32 = 200;
const t_h: u32 = 90;
const t_big_w: u32 = 512;
const t_big_h: u32 = 512;
const t_win_cap: usize = 131072;
const t_src_cap: usize = 2 * 1024 * 1024;
const t_frame_cap: usize = 3 * 1024 * 1024;

var src: [t_src_cap]u8 = @splat(0);
var src_len: u32 = 0;
var rgb: [t_big_w * t_big_h * 3]u8 = @splat(0);
var ref: [t_frame_cap]u8 = @splat(0);
var test_got: [t_frame_cap]u8 = @splat(0);
var win: [t_win_cap]u8 = @splat(0);
var stripe: [t_big_w * 16 * 3]u8 = @splat(0);

const TSrc = struct {
    pos: usize = 0,
    chunk: usize = 0,
};

const TSink = struct {
    w: u16 = 0,
    h: u16 = 0,
    ch: u8 = 0,
    next_y: u32 = 0,
    abort_at: fw_err.Err = 0,
    abort_y: u16 = 0,
    failed: bool = false,
};

fn internalTPull(ctx: ?*anyopaque, buf: [*]u8, cap: usize, got: *usize) fw_err.Err {
    const p: *TSrc = @ptrCast(@alignCast(ctx.?));
    const left: usize = @as(usize, src_len) - p.pos;
    var take: usize = @min(cap, left);
    if (p.chunk != 0 and take > p.chunk) {
        take = p.chunk;
    }
    @memcpy(buf[0..take], src[p.pos..][0..take]);
    p.pos += take;
    got.* = take;
    return fw_err.ok;
}

fn internalTGeom(
    ctx: ?*anyopaque,
    width: u16,
    height: u16,
    channels: u8,
    stripe_rows: u16,
    out_stripe: *?[*]u8,
    out_stripe_cap: *u32,
) fw_err.Err {
    const s: *TSink = @ptrCast(@alignCast(ctx.?));
    if (s.w != width or s.h != height or s.ch != channels or stripe_rows > jpeg_stream_mcu_rows_max) {
        s.failed = true;
        return fw_err.invalid_arg;
    }
    out_stripe.* = &stripe;
    out_stripe_cap.* = @intCast(stripe.len);
    return fw_err.ok;
}

fn internalTGeomAbort(
    ctx: ?*anyopaque,
    width: u16,
    height: u16,
    channels: u8,
    stripe_rows: u16,
    out_stripe: *?[*]u8,
    out_stripe_cap: *u32,
) fw_err.Err {
    _ = ctx;
    _ = width;
    _ = height;
    _ = channels;
    _ = stripe_rows;
    _ = out_stripe;
    _ = out_stripe_cap;
    return fw_err.no_mem;
}

fn internalTGeomTiny(
    ctx: ?*anyopaque,
    width: u16,
    height: u16,
    channels: u8,
    stripe_rows: u16,
    out_stripe: *?[*]u8,
    out_stripe_cap: *u32,
) fw_err.Err {
    _ = ctx;
    _ = width;
    _ = height;
    _ = channels;
    _ = stripe_rows;
    out_stripe.* = &stripe;
    out_stripe_cap.* = 8;
    return fw_err.ok;
}

fn internalTRows(
    ctx: ?*anyopaque,
    px: [*]const u8,
    width: u16,
    y0: u16,
    nrows: u16,
    channels: u8,
) fw_err.Err {
    const s: *TSink = @ptrCast(@alignCast(ctx.?));
    if (s.w != width or s.ch != channels or s.next_y != y0 or nrows < 1) {
        s.failed = true;
        return fw_err.invalid_arg;
    }
    if (s.abort_at != fw_err.ok and y0 >= s.abort_y) {
        return s.abort_at;
    }
    const dst_off: usize = @as(usize, y0) * width * channels;
    const nbytes: usize = @as(usize, nrows) * width * channels;
    @memcpy(test_got[dst_off..][0..nbytes], px[0..nbytes]);
    s.next_y += nrows;
    return fw_err.ok;
}

fn internalEncodePattern(w: u32, h: u32, quality: u8) !void {
    for (0..h) |y| {
        for (0..w) |x| {
            for (0..3) |ch| {
                rgb[((y * w + x) * 3) + ch] = @intCast(
                    ((x * jpeg_pattern_x_mul) ^ (y * 3) ^ (ch * jpeg_pattern_c_mul)) & 0xFF,
                );
            }
        }
    }
    try std.testing.expectEqual(
        fw_err.ok,
        fw_jpeg.encodeCode(&rgb, @intCast(w), @intCast(h), quality, &src, src.len, &src_len),
    );
}

fn internalStreamDecode(w: u32, h: u32, chunk: usize, sink: *TSink) fw_err.Err {
    var pull_src: TSrc = .{ .pos = 0, .chunk = chunk };
    sink.w = @intCast(w);
    sink.h = @intCast(h);
    sink.ch = 3;
    sink.next_y = 0;
    return fw_jpeg.decodeStripesCode(
        internalTPull,
        &pull_src,
        &win,
        win.len,
        internalTGeom,
        internalTRows,
        sink,
    );
}

test "jpeg stream: stripes == whole decode (odd dims + dribble)" {
    try internalEncodePattern(t_w, t_h, jpeg_quality_default);
    var rw: u16 = 0;
    var rh: u16 = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        fw_jpeg.decodeCode(&src, src_len, &ref, ref.len, &rw, &rh),
    );
    try std.testing.expectEqual(@as(u16, t_w), rw);
    try std.testing.expectEqual(@as(u16, t_h), rh);

    const frame_bytes: usize = t_w * t_h * 3;
    const chunks = [_]usize{ 0, 1, 13 };
    for (chunks) |chunk| {
        var sink: TSink = .{};
        @memset(test_got[0..frame_bytes], 0);
        try std.testing.expectEqual(fw_err.ok, internalStreamDecode(t_w, t_h, chunk, &sink));
        try std.testing.expect(!sink.failed);
        try std.testing.expectEqual(t_h, sink.next_y);
        try std.testing.expectEqualSlices(u8, ref[0..frame_bytes], test_got[0..frame_bytes]);
    }
}

test "jpeg stream: window slides on a source larger than the window" {
    try internalEncodePattern(t_big_w, t_big_h, jpeg_quality_max);
    try std.testing.expect(src_len > t_win_cap);
    var rw: u16 = 0;
    var rh: u16 = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        fw_jpeg.decodeCode(&src, src_len, &ref, ref.len, &rw, &rh),
    );
    const frame_bytes: usize = t_big_w * t_big_h * 3;
    var sink: TSink = .{};
    @memset(test_got[0..frame_bytes], 0);
    try std.testing.expectEqual(fw_err.ok, internalStreamDecode(t_big_w, t_big_h, 4096, &sink));
    try std.testing.expect(!sink.failed);
    try std.testing.expectEqualSlices(u8, ref[0..frame_bytes], test_got[0..frame_bytes]);
}

test "jpeg stream: null and sizing guards" {
    try internalEncodePattern(t_w, t_h, jpeg_quality_default);
    var sink: TSink = .{};
    var pull_src: TSrc = .{};

    try std.testing.expectEqual(
        fw_err.null_ptr,
        fw_jpeg.decodeStripesCode(null, &pull_src, &win, t_win_cap, internalTGeom, internalTRows, &sink),
    );
    try std.testing.expectEqual(
        fw_err.null_ptr,
        fw_jpeg.decodeStripesCode(internalTPull, &pull_src, null, t_win_cap, internalTGeom, internalTRows, &sink),
    );
    try std.testing.expectEqual(
        fw_err.invalid_size,
        fw_jpeg.decodeStripesCode(internalTPull, &pull_src, &win, 1024, internalTGeom, internalTRows, &sink),
    );
}

test "jpeg stream: malformed bitstreams fail closed" {
    try internalEncodePattern(t_w, t_h, jpeg_quality_default);
    const full_len = src_len;
    var sink: TSink = .{ .w = t_w, .h = t_h, .ch = 3 };
    var pull_src: TSrc = .{};

    src[0] = 0x00;
    try std.testing.expectEqual(
        fw_err.protocol_error,
        fw_jpeg.decodeStripesCode(internalTPull, &pull_src, &win, t_win_cap, internalTGeom, internalTRows, &sink),
    );
    src[0] = jpeg_marker_prefix;

    src_len = 4;
    src[2] = jpeg_marker_prefix;
    src[3] = jpeg_marker_eoi;
    pull_src = .{};
    try std.testing.expectEqual(
        fw_err.protocol_error,
        fw_jpeg.decodeStripesCode(internalTPull, &pull_src, &win, t_win_cap, internalTGeom, internalTRows, &sink),
    );

    try internalEncodePattern(t_w, t_h, jpeg_quality_default);
    src_len = (full_len * 3) / jpeg_pattern_x_mul;
    sink = .{};
    try std.testing.expectEqual(fw_err.protocol_error, internalStreamDecode(t_w, t_h, 0, &sink));
}

test "jpeg stream: geometry hook refusals" {
    try internalEncodePattern(t_w, t_h, jpeg_quality_default);
    var sink: TSink = .{};
    var pull_src: TSrc = .{};

    try std.testing.expectEqual(
        fw_err.no_mem,
        fw_jpeg.decodeStripesCode(internalTPull, &pull_src, &win, t_win_cap, internalTGeomAbort, internalTRows, &sink),
    );

    pull_src = .{};
    try std.testing.expectEqual(
        fw_err.invalid_size,
        fw_jpeg.decodeStripesCode(internalTPull, &pull_src, &win, t_win_cap, internalTGeomTiny, internalTRows, &sink),
    );
}

test "jpeg stream: sink abort propagates verbatim" {
    try internalEncodePattern(t_w, t_h, jpeg_quality_default);
    var sink: TSink = .{ .abort_at = fw_err.busy, .abort_y = 32 };
    const err = internalStreamDecode(t_w, t_h, 0, &sink);
    try std.testing.expect(!sink.failed);
    try std.testing.expectEqual(fw_err.busy, err);
}

const jpeg_gray_hdr = [_]u8{
    0xFF, 0xD8,
    0xFF, 0xDB,
    0x00, 0x43,
    0x00,
};

const jpeg_gray_body = [_]u8{
    0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x08, 0x00, 0x08, 0x01, 0x01, 0x11, 0x00,
    0xFF, 0xC4, 0x00, 0x14, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xC4, 0x00, 0x14,
    0x10, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xDA, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00,
    0x3F, 0x00, 0x0F, 0xFF, 0xD9,
};

test "jpeg stream: grayscale stripes (1 channel)" {
    src_len = 0;
    @memcpy(src[0..jpeg_gray_hdr.len], &jpeg_gray_hdr);
    src_len = jpeg_gray_hdr.len;
    @memset(src[src_len..][0..jpeg_quant_entries], jpeg_quant_all_ones);
    src_len += jpeg_chunk_bytes;
    @memcpy(src[src_len..][0..jpeg_gray_body.len], &jpeg_gray_body);
    src_len += jpeg_gray_body.len;

    var pull_src: TSrc = .{};
    var sink: TSink = .{ .w = 8, .h = 8, .ch = 1 };
    try std.testing.expectEqual(
        fw_err.ok,
        fw_jpeg.decodeStripesCode(internalTPull, &pull_src, &win, t_win_cap, internalTGeom, internalTRows, &sink),
    );
    try std.testing.expect(!sink.failed);
    try std.testing.expectEqual(@as(u32, 8), sink.next_y);

    var rw: u16 = 0;
    var rh: u16 = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        fw_jpeg.decodeCode(&src, src_len, &ref, ref.len, &rw, &rh),
    );
    for (0..jpeg_chunk_bytes) |i| {
        try std.testing.expectEqual(ref[i * 3], test_got[i]);
    }
}

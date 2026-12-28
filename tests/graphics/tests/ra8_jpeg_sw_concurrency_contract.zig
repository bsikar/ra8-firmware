// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_jpeg = @import("fw_jpeg");
const fw_err = fw_core.err;

const cc_a_w: u16 = 64;
const cc_a_h: u16 = 48;
const cc_b_w: u16 = 32;
const cc_b_h: u16 = 32;
const cc_rgb_cap: usize = 64 * 48 * 3;
const cc_jpeg_cap: usize = 32768;
const cc_window_cap: usize = 131072;
const cc_stripe_cap: usize = 16 * 64 * 3;
const cc_fnv_offset: u32 = 2166136261;
const cc_fnv_prime: u32 = 16777619;
const cc_quality: u8 = 80;
const cc_repeat: usize = 3;

const cc_gr_rx: u32 = 7;
const cc_gr_gy: u32 = 5;
const cc_gr_b: u32 = 3;
const cc_byte: u32 = 0xFF;

var cc_rgb_a: [cc_rgb_cap]u8 = @splat(0);
var cc_rgb_b: [cc_rgb_cap]u8 = @splat(0);
var cc_jpeg_a: [cc_jpeg_cap]u8 = @splat(0);
var cc_jpeg_b: [cc_jpeg_cap]u8 = @splat(0);
var cc_dec: [cc_rgb_cap]u8 = @splat(0);
var cc_window: [cc_window_cap]u8 = @splat(0);
var cc_stripe: [cc_stripe_cap]u8 = @splat(0);
var cc_len_a: u32 = 0;
var cc_len_b: u32 = 0;
var fixtures_ready: bool = false;

fn internalCcFnv(buf: []const u8) u32 {
    var h: u32 = cc_fnv_offset;
    for (buf) |byte| {
        h ^= @as(u32, byte);
        h *%= cc_fnv_prime;
    }
    return h;
}

fn internalCcGradient(dst: []u8, w: u16, h: u16, seed: u8) void {
    var i: usize = 0;
    for (0..h) |y| {
        for (0..w) |x| {
            dst[i] = @intCast(((@as(u32, @intCast(x)) * cc_gr_rx) + seed) & cc_byte);
            dst[i + 1] = @intCast(((@as(u32, @intCast(y)) * cc_gr_gy) + seed) & cc_byte);
            dst[i + 2] = @intCast((((@as(u32, @intCast(x)) ^ @as(u32, @intCast(y))) * cc_gr_b)) & cc_byte);
            i += 3;
        }
    }
}

fn internalCcEncode(rgb: []const u8, w: u16, h: u16, dst: []u8, out_len: *u32) !u32 {
    var produced: u32 = 0;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_jpeg.encodeCode(rgb.ptr, w, h, cc_quality, dst.ptr, @intCast(dst.len), &produced));
    out_len.* = produced;
    return internalCcFnv(dst[0..produced]);
}

fn internalCcDecode(jpeg: []const u8, len: u32) !u32 {
    var dw: u16 = 0;
    var dh: u16 = 0;
    cc_dec = @splat(0);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_jpeg.decodeCode(jpeg.ptr, len, &cc_dec, cc_dec.len, &dw, &dh));
    return internalCcFnv(cc_dec[0 .. @as(usize, dw) * @as(usize, dh) * 3]);
}

fn ensureFixtures() !void {
    if (fixtures_ready) return;
    internalCcGradient(&cc_rgb_a, cc_a_w, cc_a_h, 0);
    internalCcGradient(&cc_rgb_b, cc_b_w, cc_b_h, 129);
    _ = try internalCcEncode(&cc_rgb_a, cc_a_w, cc_a_h, &cc_jpeg_a, &cc_len_a);
    _ = try internalCcEncode(&cc_rgb_b, cc_b_w, cc_b_h, &cc_jpeg_b, &cc_len_b);
    fixtures_ready = true;
}

const CcPullCtx = struct {
    len: u32,
    pos: u32 = 0,
    probes: u32 = 0,
    probe_fail: u32 = 0,
};

const CcSink = struct {
    hash: u32 = cc_fnv_offset,
    rows: u32 = 0,
};

fn internalCcPull(ctx: ?*anyopaque, out_buf: [*]u8, want: usize, out_got: *usize) fw_err.Err {
    const pc: *CcPullCtx = @ptrCast(@alignCast(ctx.?));

    var pw: u16 = 0;
    var ph: u16 = 0;
    const pe = fw_jpeg.getDimensionsCode(&cc_jpeg_b, cc_len_b, &pw, &ph);
    pc.probes += 1;
    if (pe != fw_err.ok or pw != cc_b_w or ph != cc_b_h) {
        pc.probe_fail += 1;
    }

    const left: usize = pc.len - pc.pos;
    const give: usize = @min(want, left);
    if (give > 0) {
        @memcpy(out_buf[0..give], cc_jpeg_a[pc.pos .. pc.pos + give]);
        pc.pos += @intCast(give);
    }
    out_got.* = give;
    return fw_err.ok;
}

fn internalCcOnGeom(
    ctx: ?*anyopaque,
    width: u16,
    height: u16,
    channels: u8,
    stripe_rows: u16,
    out_stripe: *?[*]u8,
    out_stripe_cap: *u32,
) fw_err.Err {
    _ = ctx;
    _ = height;
    const need: u32 = @as(u32, stripe_rows) * @as(u32, width) * @as(u32, channels);
    if (need > cc_stripe.len) return fw_err.invalid_size;
    out_stripe.* = &cc_stripe;
    out_stripe_cap.* = cc_stripe.len;
    return fw_err.ok;
}

fn internalCcOnRows(
    ctx: ?*anyopaque,
    px: [*]const u8,
    width: u16,
    y0: u16,
    nrows: u16,
    channels: u8,
) fw_err.Err {
    _ = y0;
    const sk: *CcSink = @ptrCast(@alignCast(ctx.?));
    const nbytes: usize = @as(usize, nrows) * @as(usize, width) * @as(usize, channels);
    var h: u32 = sk.hash;
    for (0..nbytes) |i| {
        h ^= @as(u32, px[i]);
        h *%= cc_fnv_prime;
    }
    sk.hash = h;
    sk.rows += nrows;
    return fw_err.ok;
}

test "jpeg_sw contract: sequential reuse leaks no state between calls" {
    try ensureFixtures();
    const enc_a = try internalCcEncode(&cc_rgb_a, cc_a_w, cc_a_h, &cc_jpeg_a, &cc_len_a);
    const enc_b = try internalCcEncode(&cc_rgb_b, cc_b_w, cc_b_h, &cc_jpeg_b, &cc_len_b);
    const dec_a = try internalCcDecode(&cc_jpeg_a, cc_len_a);
    const dec_b = try internalCcDecode(&cc_jpeg_b, cc_len_b);

    for (0..cc_repeat) |_| {
        var len: u32 = 0;
        try std.testing.expectEqual(enc_b, try internalCcEncode(&cc_rgb_b, cc_b_w, cc_b_h, &cc_jpeg_b, &len));
        try std.testing.expectEqual(cc_len_b, len);
        try std.testing.expectEqual(enc_a, try internalCcEncode(&cc_rgb_a, cc_a_w, cc_a_h, &cc_jpeg_a, &len));
        try std.testing.expectEqual(cc_len_a, len);

        try std.testing.expectEqual(dec_b, try internalCcDecode(&cc_jpeg_b, cc_len_b));
        try std.testing.expectEqual(dec_a, try internalCcDecode(&cc_jpeg_a, cc_len_a));
    }
}

test "jpeg_sw contract: get_dimensions is re-entrant inside a live stream" {
    try ensureFixtures();
    const want_hash = try internalCcDecode(&cc_jpeg_a, cc_len_a);

    var pc = CcPullCtx{ .len = cc_len_a };
    var sk = CcSink{};

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_jpeg.decodeStripesCode(
        internalCcPull,
        &pc,
        &cc_window,
        cc_window.len,
        internalCcOnGeom,
        internalCcOnRows,
        &sk,
    ));

    try std.testing.expect(pc.probes > 0);
    try std.testing.expectEqual(@as(u32, 0), pc.probe_fail);
    try std.testing.expectEqual(@as(u32, cc_a_h), sk.rows);
    try std.testing.expectEqual(want_hash, sk.hash);

    try std.testing.expectEqual(want_hash, try internalCcDecode(&cc_jpeg_a, cc_len_a));
}

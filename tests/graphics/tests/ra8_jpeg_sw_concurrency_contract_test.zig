// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_jpeg_sw_concurrency_contract.c`.

const std = @import("std");
const c = @import("graphics_test_compat");

const k_cc_a_w: u16 = 64;
const k_cc_a_h: u16 = 48;
const k_cc_b_w: u16 = 32;
const k_cc_b_h: u16 = 32;
const k_cc_rgb_cap: usize = 64 * 48 * 3;
const k_cc_jpeg_cap: usize = 32768;
const k_cc_window_cap: usize = 131072;
const k_cc_stripe_cap: usize = 16 * 64 * 3;
const k_cc_fnv_offset: u32 = 2166136261;
const k_cc_fnv_prime: u32 = 16777619;
const k_cc_quality: u8 = 80;
const k_cc_repeat: usize = 3;

const k_cc_gr_rx: u32 = 7;
const k_cc_gr_gy: u32 = 5;
const k_cc_gr_b: u32 = 3;
const k_cc_byte: u32 = 0xFF;

var s_cc_rgb_a: [k_cc_rgb_cap]u8 = @splat(0);
var s_cc_rgb_b: [k_cc_rgb_cap]u8 = @splat(0);
var s_cc_jpeg_a: [k_cc_jpeg_cap]u8 = @splat(0);
var s_cc_jpeg_b: [k_cc_jpeg_cap]u8 = @splat(0);
var s_cc_dec: [k_cc_rgb_cap]u8 = @splat(0);
var s_cc_window: [k_cc_window_cap]u8 = @splat(0);
var s_cc_stripe: [k_cc_stripe_cap]u8 = @splat(0);
var s_cc_len_a: u32 = 0;
var s_cc_len_b: u32 = 0;
var s_fixtures_ready: bool = false;

fn internalCcFnv(buf: []const u8) u32 {
    var h: u32 = k_cc_fnv_offset;
    for (buf) |byte| {
        h ^= @as(u32, byte);
        h *%= k_cc_fnv_prime;
    }
    return h;
}

fn internalCcGradient(dst: []u8, w: u16, h: u16, seed: u8) void {
    var i: usize = 0;
    for (0..h) |y| {
        for (0..w) |x| {
            dst[i] = @intCast(((@as(u32, @intCast(x)) * k_cc_gr_rx) + seed) & k_cc_byte);
            dst[i + 1] = @intCast(((@as(u32, @intCast(y)) * k_cc_gr_gy) + seed) & k_cc_byte);
            dst[i + 2] = @intCast((((@as(u32, @intCast(x)) ^ @as(u32, @intCast(y))) * k_cc_gr_b)) & k_cc_byte);
            i += 3;
        }
    }
}

fn internalCcEncode(rgb: []const u8, w: u16, h: u16, dst: []u8, out_len: *u32) !u32 {
    var produced: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_jpeg_sw_encode(rgb.ptr, w, h, k_cc_quality, dst.ptr, @intCast(dst.len), &produced));
    out_len.* = produced;
    return internalCcFnv(dst[0..produced]);
}

fn internalCcDecode(jpeg: []const u8, len: u32) !u32 {
    var dw: u16 = 0;
    var dh: u16 = 0;
    s_cc_dec = @splat(0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_jpeg_sw_decode(jpeg.ptr, len, &s_cc_dec, s_cc_dec.len, &dw, &dh));
    return internalCcFnv(s_cc_dec[0 .. @as(usize, dw) * @as(usize, dh) * 3]);
}

fn ensureFixtures() !void {
    if (s_fixtures_ready) return;
    c.ra8_fake_mmap_reset();
    internalCcGradient(&s_cc_rgb_a, k_cc_a_w, k_cc_a_h, 0);
    internalCcGradient(&s_cc_rgb_b, k_cc_b_w, k_cc_b_h, 129);
    _ = try internalCcEncode(&s_cc_rgb_a, k_cc_a_w, k_cc_a_h, &s_cc_jpeg_a, &s_cc_len_a);
    _ = try internalCcEncode(&s_cc_rgb_b, k_cc_b_w, k_cc_b_h, &s_cc_jpeg_b, &s_cc_len_b);
    s_fixtures_ready = true;
}

const CcPullCtx = struct {
    len: u32,
    pos: u32 = 0,
    probes: u32 = 0,
    probe_fail: u32 = 0,
};

const CcSink = struct {
    hash: u32 = k_cc_fnv_offset,
    rows: u32 = 0,
};

fn internalCcPull(ctx: ?*anyopaque, out_buf: [*c]u8, want: usize, out_got: [*c]usize) callconv(.c) c.ra8_err_t {
    const pc: *CcPullCtx = @ptrCast(@alignCast(ctx.?));

    var pw: u16 = 0;
    var ph: u16 = 0;
    const pe = c.fw_jpeg_sw_get_dimensions(&s_cc_jpeg_b, s_cc_len_b, &pw, &ph);
    pc.probes += 1;
    if (pe != c.k_ra8_ok or pw != k_cc_b_w or ph != k_cc_b_h) {
        pc.probe_fail += 1;
    }

    const left: usize = pc.len - pc.pos;
    const give: usize = @min(want, left);
    if (give > 0) {
        @memcpy(out_buf[0..give], s_cc_jpeg_a[pc.pos .. pc.pos + give]);
        pc.pos += @intCast(give);
    }
    out_got.* = give;
    return c.k_ra8_ok;
}

fn internalCcOnGeom(
    ctx: ?*anyopaque,
    width: u16,
    height: u16,
    channels: u8,
    stripe_rows: u16,
    out_stripe: [*c][*c]u8,
    out_stripe_cap: [*c]u32,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = height;
    const need: u32 = @as(u32, stripe_rows) * @as(u32, width) * @as(u32, channels);
    if (need > s_cc_stripe.len) return c.k_ra8_err_invalid_size;
    out_stripe.* = &s_cc_stripe;
    out_stripe_cap.* = s_cc_stripe.len;
    return c.k_ra8_ok;
}

fn internalCcOnRows(
    ctx: ?*anyopaque,
    px: [*c]const u8,
    width: u16,
    y0: u16,
    nrows: u16,
    channels: u8,
) callconv(.c) c.ra8_err_t {
    _ = y0;
    const sk: *CcSink = @ptrCast(@alignCast(ctx.?));
    const nbytes: usize = @as(usize, nrows) * @as(usize, width) * @as(usize, channels);
    var h: u32 = sk.hash;
    for (0..nbytes) |i| {
        h ^= @as(u32, px[i]);
        h *%= k_cc_fnv_prime;
    }
    sk.hash = h;
    sk.rows += nrows;
    return c.k_ra8_ok;
}

test "jpeg_sw contract: sequential reuse leaks no state between calls" {
    try ensureFixtures();
    const enc_a = try internalCcEncode(&s_cc_rgb_a, k_cc_a_w, k_cc_a_h, &s_cc_jpeg_a, &s_cc_len_a);
    const enc_b = try internalCcEncode(&s_cc_rgb_b, k_cc_b_w, k_cc_b_h, &s_cc_jpeg_b, &s_cc_len_b);
    const dec_a = try internalCcDecode(&s_cc_jpeg_a, s_cc_len_a);
    const dec_b = try internalCcDecode(&s_cc_jpeg_b, s_cc_len_b);

    for (0..k_cc_repeat) |_| {
        var len: u32 = 0;
        try std.testing.expectEqual(enc_b, try internalCcEncode(&s_cc_rgb_b, k_cc_b_w, k_cc_b_h, &s_cc_jpeg_b, &len));
        try std.testing.expectEqual(s_cc_len_b, len);
        try std.testing.expectEqual(enc_a, try internalCcEncode(&s_cc_rgb_a, k_cc_a_w, k_cc_a_h, &s_cc_jpeg_a, &len));
        try std.testing.expectEqual(s_cc_len_a, len);

        try std.testing.expectEqual(dec_b, try internalCcDecode(&s_cc_jpeg_b, s_cc_len_b));
        try std.testing.expectEqual(dec_a, try internalCcDecode(&s_cc_jpeg_a, s_cc_len_a));
    }
}

test "jpeg_sw contract: get_dimensions is re-entrant inside a live stream" {
    try ensureFixtures();
    const want_hash = try internalCcDecode(&s_cc_jpeg_a, s_cc_len_a);

    var pc = CcPullCtx{ .len = s_cc_len_a };
    var sk = CcSink{};

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_jpeg_sw_decode_stripes(
        internalCcPull,
        &pc,
        &s_cc_window,
        s_cc_window.len,
        internalCcOnGeom,
        internalCcOnRows,
        &sk,
    ));

    try std.testing.expect(pc.probes > 0);
    try std.testing.expectEqual(@as(u32, 0), pc.probe_fail);
    try std.testing.expectEqual(@as(u32, k_cc_a_h), sk.rows);
    try std.testing.expectEqual(want_hash, sk.hash);

    try std.testing.expectEqual(want_hash, try internalCcDecode(&s_cc_jpeg_a, s_cc_len_a));
}

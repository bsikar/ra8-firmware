// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_jpeg_sw_parity.c`.

const std = @import("std");
const c = @import("graphics_test_compat");

const k_byte_mask: u32 = 0xFF;

const k_pt_max_w: u32 = 160;
const k_pt_max_h: u32 = 120;
const k_pt_rgb_cap: usize = k_pt_max_w * k_pt_max_h * 3;
const k_pt_jpeg_cap: usize = 32768;
const k_pt_fnv_offset: u32 = 2166136261;
const k_pt_fnv_prime: u32 = 16777619;
const k_pt_window_cap: usize = 131072;

const k_pt_gr_rx: u32 = 7;
const k_pt_gr_gy: u32 = 5;
const k_pt_gr_b: u32 = 3;

const PtGolden = struct {
    w: u16,
    h: u16,
    quality: u8,
    enc_len: u32,
    enc_fnv: u32,
    dec_fnv: u32,
};

const s_pt_goldens = [_]PtGolden{
    .{ .w = 16, .h = 16, .quality = 1, .enc_len = 626, .enc_fnv = 0x81B00954, .dec_fnv = 0xEDE5FA05 },
    .{ .w = 16, .h = 16, .quality = 10, .enc_len = 632, .enc_fnv = 0xBB0CBA32, .dec_fnv = 0x19D7D1FB },
    .{ .w = 16, .h = 16, .quality = 50, .enc_len = 640, .enc_fnv = 0x59E04B54, .dec_fnv = 0x607F851D },
    .{ .w = 16, .h = 16, .quality = 75, .enc_len = 651, .enc_fnv = 0x7091960C, .dec_fnv = 0xA56A5396 },
    .{ .w = 16, .h = 16, .quality = 90, .enc_len = 674, .enc_fnv = 0x44977EA0, .dec_fnv = 0x572AAE73 },
    .{ .w = 16, .h = 16, .quality = 100, .enc_len = 779, .enc_fnv = 0x309D6043, .dec_fnv = 0x3E5A6F09 },
    .{ .w = 24, .h = 17, .quality = 1, .enc_len = 641, .enc_fnv = 0xDA4A7B50, .dec_fnv = 0x6F6199AD },
    .{ .w = 24, .h = 17, .quality = 10, .enc_len = 655, .enc_fnv = 0x8992A77C, .dec_fnv = 0x9C11C5A2 },
    .{ .w = 24, .h = 17, .quality = 50, .enc_len = 681, .enc_fnv = 0x4878102B, .dec_fnv = 0x065FB9CB },
    .{ .w = 24, .h = 17, .quality = 75, .enc_len = 712, .enc_fnv = 0xECD39F51, .dec_fnv = 0x86D59225 },
    .{ .w = 24, .h = 17, .quality = 90, .enc_len = 765, .enc_fnv = 0x8BD4BF0F, .dec_fnv = 0x6494E059 },
    .{ .w = 24, .h = 17, .quality = 100, .enc_len = 1017, .enc_fnv = 0x11E92C93, .dec_fnv = 0xC3EFC60F },
    .{ .w = 33, .h = 21, .quality = 1, .enc_len = 650, .enc_fnv = 0x290C5C06, .dec_fnv = 0x99E82AD2 },
    .{ .w = 33, .h = 21, .quality = 10, .enc_len = 674, .enc_fnv = 0x4C65DB0F, .dec_fnv = 0x655A9967 },
    .{ .w = 33, .h = 21, .quality = 50, .enc_len = 723, .enc_fnv = 0xB40FB441, .dec_fnv = 0x94AF8297 },
    .{ .w = 33, .h = 21, .quality = 75, .enc_len = 762, .enc_fnv = 0xD5BFCBBB, .dec_fnv = 0x97D01565 },
    .{ .w = 33, .h = 21, .quality = 90, .enc_len = 865, .enc_fnv = 0x3E9A8BC5, .dec_fnv = 0xA97C673E },
    .{ .w = 33, .h = 21, .quality = 100, .enc_len = 1318, .enc_fnv = 0x5B6D106A, .dec_fnv = 0x28FB6286 },
    .{ .w = 64, .h = 48, .quality = 1, .enc_len = 698, .enc_fnv = 0x6B8A0A94, .dec_fnv = 0x7F6E8492 },
    .{ .w = 64, .h = 48, .quality = 10, .enc_len = 793, .enc_fnv = 0x360CA4CE, .dec_fnv = 0x22D19309 },
    .{ .w = 64, .h = 48, .quality = 50, .enc_len = 1043, .enc_fnv = 0x1ED6E914, .dec_fnv = 0x57F6B8DC },
    .{ .w = 64, .h = 48, .quality = 75, .enc_len = 1293, .enc_fnv = 0xEB409B20, .dec_fnv = 0xC0EEBF52 },
    .{ .w = 64, .h = 48, .quality = 90, .enc_len = 1706, .enc_fnv = 0x3A643C49, .dec_fnv = 0xABC8A28F },
    .{ .w = 64, .h = 48, .quality = 100, .enc_len = 3459, .enc_fnv = 0xD4BB2A79, .dec_fnv = 0xF89642B6 },
    .{ .w = 160, .h = 120, .quality = 1, .enc_len = 1205, .enc_fnv = 0x98156E13, .dec_fnv = 0x09F98FA9 },
    .{ .w = 160, .h = 120, .quality = 10, .enc_len = 1886, .enc_fnv = 0x05B3E6CC, .dec_fnv = 0x0874B58A },
    .{ .w = 160, .h = 120, .quality = 50, .enc_len = 3884, .enc_fnv = 0x440CE10A, .dec_fnv = 0x45CB3C9D },
    .{ .w = 160, .h = 120, .quality = 75, .enc_len = 5728, .enc_fnv = 0x72956370, .dec_fnv = 0x4DA980B0 },
    .{ .w = 160, .h = 120, .quality = 90, .enc_len = 8785, .enc_fnv = 0x9902E0C9, .dec_fnv = 0x10D4681B },
    .{ .w = 160, .h = 120, .quality = 100, .enc_len = 21141, .enc_fnv = 0x6276E54F, .dec_fnv = 0xC7D07ACF },
};

var s_pt_rgb: [k_pt_rgb_cap]u8 = @splat(0);
var s_pt_jpeg: [k_pt_jpeg_cap]u8 = @splat(0);
var s_pt_dec: [k_pt_rgb_cap]u8 = @splat(0);
var s_pt_window: [k_pt_window_cap]u8 = @splat(0);
var s_pt_stripe: [k_pt_max_w * 16 * 3]u8 = @splat(0);

fn internalPtFnv1a32(init_h: u32, p: []const u8) u32 {
    var h = init_h;
    for (p) |byte| {
        h ^= byte;
        h *%= k_pt_fnv_prime;
    }
    return h;
}

fn internalPtFillGradient(w: u16, h: u16) void {
    for (0..h) |y| {
        for (0..w) |x| {
            const i = (y * w + x) * 3;
            s_pt_rgb[i] = @intCast(((x * k_pt_gr_rx) + y) & k_byte_mask);
            s_pt_rgb[i + 1] = @intCast(((y * k_pt_gr_gy) + (2 * x)) & k_byte_mask);
            s_pt_rgb[i + 2] = @intCast(((x ^ y) * k_pt_gr_b) & k_byte_mask);
        }
    }
}

fn internalPtEncode(g: PtGolden) !u32 {
    internalPtFillGradient(g.w, g.h);
    var len: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_jpeg_sw_encode(&s_pt_rgb, g.w, g.h, g.quality, &s_pt_jpeg, s_pt_jpeg.len, &len),
    );
    return len;
}

const PtPullCtx = struct {
    len: u32,
    pos: u32 = 0,
};

const PtSink = struct {
    hash: u32 = k_pt_fnv_offset,
    rows: u32 = 0,
};

fn internalPtPull(ctx: ?*anyopaque, buf: [*c]u8, cap: usize, got: [*c]usize) callconv(.c) c.ra8_err_t {
    const p: *PtPullCtx = @ptrCast(@alignCast(ctx.?));
    const left: usize = @intCast(p.len - p.pos);
    const n: usize = @min(left, cap);
    @memcpy(buf[0..n], s_pt_jpeg[p.pos..][0..n]);
    p.pos += @intCast(n);
    got.* = n;
    return c.k_ra8_ok;
}

fn internalPtOnGeom(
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
    out_stripe.* = &s_pt_stripe;
    out_stripe_cap.* = @intCast(s_pt_stripe.len);
    return c.k_ra8_ok;
}

fn internalPtOnRows(
    ctx: ?*anyopaque,
    px: [*c]const u8,
    width: u16,
    y0: u16,
    nrows: u16,
    channels: u8,
) callconv(.c) c.ra8_err_t {
    _ = y0;
    const s: *PtSink = @ptrCast(@alignCast(ctx.?));
    const nbytes: usize = @as(usize, width) * nrows * channels;
    s.hash = internalPtFnv1a32(s.hash, px[0..nbytes]);
    s.rows += nrows;
    return c.k_ra8_ok;
}

test "jpeg_sw parity: encoder byte stream matches goldens" {
    c.ra8_fake_mmap_reset();
    for (s_pt_goldens) |g| {
        const len = try internalPtEncode(g);
        try std.testing.expectEqual(g.enc_len, len);
        try std.testing.expectEqual(g.enc_fnv, internalPtFnv1a32(k_pt_fnv_offset, s_pt_jpeg[0..len]));
    }
}

test "jpeg_sw parity: decoder RGB output matches goldens" {
    c.ra8_fake_mmap_reset();
    for (s_pt_goldens) |g| {
        const len = try internalPtEncode(g);
        var dw: u16 = 0;
        var dh: u16 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_jpeg_sw_get_dimensions(&s_pt_jpeg, len, &dw, &dh));
        try std.testing.expectEqual(g.w, dw);
        try std.testing.expectEqual(g.h, dh);

        @memset(&s_pt_dec, 0);
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.fw_jpeg_sw_decode(&s_pt_jpeg, len, &s_pt_dec, s_pt_dec.len, &dw, &dh),
        );
        const nbytes: usize = @as(usize, dw) * dh * 3;
        try std.testing.expectEqual(g.dec_fnv, internalPtFnv1a32(k_pt_fnv_offset, s_pt_dec[0..nbytes]));
    }
}

test "jpeg_sw parity: streaming decode matches whole-buffer goldens" {
    c.ra8_fake_mmap_reset();
    for (s_pt_goldens) |g| {
        const len = try internalPtEncode(g);
        var pc: PtPullCtx = .{ .len = len };
        var sk: PtSink = .{};
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.fw_jpeg_sw_decode_stripes(
                internalPtPull,
                &pc,
                &s_pt_window,
                s_pt_window.len,
                internalPtOnGeom,
                internalPtOnRows,
                &sk,
            ),
        );
        try std.testing.expectEqual(@as(u32, g.h), sk.rows);
        try std.testing.expectEqual(g.dec_fnv, sk.hash);
    }
}

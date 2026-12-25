//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Grayscale image transcode: Q16.16 bilinear downscale and 4-bpp/8-bpp packing.

const std = @import("std");
const t = @import("rabook_types");

const s_tag: [*:0]const u8 = "fw_rabook_gray4";

const k_fp_shift: u6 = 16;
const k_fp_unit: u64 = 0x10000;
const k_fp_mask: u64 = 0xFFFF;
const k_fp_norm_shift: u6 = 32;

const k_gray4_quant_div: u8 = 17;
const k_gray4_round_half: u8 = 8;
const k_gray4_nib_max: u8 = 15;
const k_gray4_nib_per_byte: u32 = 2;
const k_nib_shift: u3 = 4;

fn bilinearSample(src: [*]const u8, src_w: u16, src_h: u16, sx_fp: u64, sy_fp: u64) u8 {
    std.debug.assert(src_w > 0 and src_h > 0);
    const sx0: u16 = @intCast(sx_fp >> k_fp_shift);
    const sy0: u16 = @intCast(sy_fp >> k_fp_shift);
    const sx1: u16 = if (@as(u32, sx0) + 1 < src_w) sx0 + 1 else src_w - 1;
    const sy1: u16 = if (@as(u32, sy0) + 1 < src_h) sy0 + 1 else src_h - 1;
    const fx = sx_fp & k_fp_mask;
    const fy = sy_fp & k_fp_mask;
    const ifx = k_fp_unit - fx;
    const ify = k_fp_unit - fy;

    const p00: u64 = src[(@as(u32, sy0) * src_w) + sx0];
    const p10: u64 = src[(@as(u32, sy0) * src_w) + sx1];
    const p01: u64 = src[(@as(u32, sy1) * src_w) + sx0];
    const p11: u64 = src[(@as(u32, sy1) * src_w) + sx1];

    const val = (p00 * ifx * ify) + (p10 * fx * ify) + (p01 * ifx * fy) + (p11 * fx * fy);
    return @intCast(val >> k_fp_norm_shift);
}

fn packNibbles(gray_pixels: [*]const u8, n_pixels: u32, out: [*]u8) void {
    for (0..n_pixels) |i_usize| {
        const i: u32 = @intCast(i_usize);
        var nib: u8 = @intCast((@as(u16, gray_pixels[i]) + k_gray4_round_half) / k_gray4_quant_div);
        if (nib > k_gray4_nib_max) nib = k_gray4_nib_max;

        const byte_idx = i / k_gray4_nib_per_byte;
        if ((i & 1) == 0) {
            out[byte_idx] = nib << k_nib_shift;
        } else {
            out[byte_idx] |= nib;
        }
    }
}

/// Compute aspect-preserving dimensions clamped to `max_edge`.
pub fn fw_rabook_gray4_output_dims(
    src_w: u16,
    src_h: u16,
    max_edge: u16,
    out_w_opt: ?*u16,
    out_h_opt: ?*u16,
) callconv(.c) void {
    const out_w = out_w_opt orelse return;
    const out_h = out_h_opt orelse return;
    if (src_w == 0 or src_h == 0 or max_edge == 0) {
        out_w.* = 0;
        out_h.* = 0;
        return;
    }

    const longer: u16 = @max(src_w, src_h);
    if (longer <= max_edge) {
        out_w.* = src_w;
        out_h.* = src_h;
        return;
    }

    const half_longer: u32 = @as(u32, longer) / 2;
    var w: u16 = @intCast(((@as(u32, src_w) * max_edge) + half_longer) / longer);
    var h: u16 = @intCast(((@as(u32, src_h) * max_edge) + half_longer) / longer);
    if (w == 0) w = 1;
    if (h == 0) h = 1;
    out_w.* = w;
    out_h.* = h;
}

/// Bilinearly downscale 8-bit grayscale pixels from `src` into `dst`.
pub fn fw_rabook_gray4_downscale(
    src_opt: ?[*]const u8,
    src_w: u16,
    src_h: u16,
    dst_opt: ?[*]u8,
    dst_w: u16,
    dst_h: u16,
) callconv(.c) t.ra8_err_t {
    const src = src_opt orelse {
        t.logError(s_tag, "src is NULL");
        return t.k_ra8_err_null_ptr;
    };
    const dst = dst_opt orelse {
        t.logError(s_tag, "dst is NULL");
        return t.k_ra8_err_null_ptr;
    };
    if (dst_w == 0 or dst_h == 0) {
        t.logError(s_tag, "dst_w or dst_h is zero");
        return t.k_ra8_err_invalid_arg;
    }
    if (src_w == 0 or src_h == 0) {
        @memset(dst[0 .. @as(usize, dst_w) * dst_h], 0);
        return t.k_ra8_ok;
    }

    const x_step = (@as(u64, src_w) << k_fp_shift) / dst_w;
    const y_step = (@as(u64, src_h) << k_fp_shift) / dst_h;
    for (0..dst_h) |dy| {
        const sy_fp = @as(u64, dy) * y_step;
        const row = @as(u32, @intCast(dy)) * dst_w;
        for (0..dst_w) |dx| {
            const sx_fp = @as(u64, dx) * x_step;
            dst[row + @as(u32, @intCast(dx))] = bilinearSample(src, src_w, src_h, sx_fp, sy_fp);
        }
    }
    return t.k_ra8_ok;
}

/// Quantise and nibble-pack 8-bit grayscale pixels into 4-bpp output.
pub fn fw_rabook_gray4_encode(
    gray_opt: ?[*]const u8,
    w: u16,
    h: u16,
    out_opt: ?[*]u8,
    out_cap: u32,
    out_size_opt: ?*u32,
) callconv(.c) t.ra8_err_t {
    const gray = gray_opt orelse {
        t.logError(s_tag, "gray_pixels is NULL");
        return t.k_ra8_err_null_ptr;
    };
    const out = out_opt orelse {
        t.logError(s_tag, "out is NULL");
        return t.k_ra8_err_null_ptr;
    };
    const out_size = out_size_opt orelse {
        t.logError(s_tag, "out_size is NULL");
        return t.k_ra8_err_null_ptr;
    };

    const n_pixels: u32 = @as(u32, w) * h;
    if (n_pixels == 0) {
        out_size.* = 0;
        return t.k_ra8_ok;
    }
    const n_bytes = (n_pixels + 1) / k_gray4_nib_per_byte;
    if (out_cap < n_bytes) {
        t.logError(s_tag, "output buffer too small");
        return t.k_ra8_err_no_mem;
    }
    @memset(out[0..n_bytes], 0);
    packNibbles(gray, n_pixels, out);
    out_size.* = n_bytes;
    return t.k_ra8_ok;
}

/// Copy 8-bit grayscale pixels verbatim for `k_book_pixfmt_gray8` targets.
pub fn fw_rabook_gray8_encode(
    gray_opt: ?[*]const u8,
    w: u16,
    h: u16,
    out_opt: ?[*]u8,
    out_cap: u32,
    out_size_opt: ?*u32,
) callconv(.c) t.ra8_err_t {
    const gray = gray_opt orelse {
        t.logError(s_tag, "gray_pixels is NULL");
        return t.k_ra8_err_null_ptr;
    };
    const out = out_opt orelse {
        t.logError(s_tag, "out is NULL");
        return t.k_ra8_err_null_ptr;
    };
    const out_size = out_size_opt orelse {
        t.logError(s_tag, "out_size is NULL");
        return t.k_ra8_err_null_ptr;
    };

    const n_bytes: u32 = @as(u32, w) * h;
    if (n_bytes == 0) {
        out_size.* = 0;
        return t.k_ra8_ok;
    }
    if (out_cap < n_bytes) {
        t.logError(s_tag, "output buffer too small");
        return t.k_ra8_err_no_mem;
    }
    @memcpy(out[0..n_bytes], gray[0..n_bytes]);
    out_size.* = n_bytes;
    return t.k_ra8_ok;
}

test "fw_rabook_gray4: output_dims preserves aspect ratio and handles zero inputs" {
    const testing = std.testing;
    var w: u16 = 99;
    var h: u16 = 99;
    fw_rabook_gray4_output_dims(0, 100, 50, &w, &h);
    try testing.expectEqual(@as(u16, 0), w);
    try testing.expectEqual(@as(u16, 0), h);

    fw_rabook_gray4_output_dims(40, 20, 100, &w, &h);
    try testing.expectEqual(@as(u16, 40), w);
    try testing.expectEqual(@as(u16, 20), h);

    fw_rabook_gray4_output_dims(200, 100, 50, &w, &h);
    try testing.expectEqual(@as(u16, 50), w);
    try testing.expectEqual(@as(u16, 25), h);
}

test "fw_rabook_gray4: downscale, gray4 nibble packing, and gray8 encode enforce buffer caps" {
    const testing = std.testing;
    const src = [_]u8{ 0, 17, 238, 255 };
    var down: [1]u8 = .{0};
    try testing.expectEqual(t.k_ra8_ok, fw_rabook_gray4_downscale(&src, 2, 2, &down, 1, 1));
    try testing.expectEqual(@as(u8, 0), down[0]);
    try testing.expectEqual(t.k_ra8_err_invalid_arg, fw_rabook_gray4_downscale(&src, 2, 2, &down, 0, 1));

    var out4: [2]u8 = @splat(0);
    var out_sz: u32 = 0;
    try testing.expectEqual(t.k_ra8_ok, fw_rabook_gray4_encode(&src, 4, 1, &out4, out4.len, &out_sz));
    try testing.expectEqual(@as(u32, 2), out_sz);
    try testing.expectEqual(@as(u8, 0x01), out4[0]);
    try testing.expectEqual(@as(u8, 0xEF), out4[1]);
    try testing.expectEqual(t.k_ra8_err_no_mem, fw_rabook_gray4_encode(&src, 4, 1, &out4, 1, &out_sz));

    var out8: [4]u8 = @splat(0);
    try testing.expectEqual(t.k_ra8_ok, fw_rabook_gray8_encode(&src, 4, 1, &out8, out8.len, &out_sz));
    try testing.expectEqualSlices(u8, &src, &out8);
}

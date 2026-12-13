//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bit-exact ITU-R BT.601 YUV420 -> RGB/RGBA conversion with fancy chroma
//! upsampling matching libwebp, supporting arbitrary crop regions and
//! optional ALPH plane compositing.

const std = @import("std");

const yuv_fix2: u5 = 6;
const yuv_mask2: i32 = (256 << yuv_fix2) - 1;

inline fn multHi(v: i32, coeff: i32) i32 {
    return (v * coeff) >> 8;
}

inline fn clip8(v: i32) u8 {
    if ((v & ~yuv_mask2) == 0) return @intCast(v >> yuv_fix2);
    return if (v < 0) 0 else 255;
}

pub inline fn yuvToR(y: u8, v: u8) u8 {
    return clip8(multHi(y, 19077) + multHi(v, 26149) - 14234);
}

pub inline fn yuvToG(y: u8, u: u8, v: u8) u8 {
    return clip8(multHi(y, 19077) - multHi(u, 6419) - multHi(v, 13320) + 8708);
}

pub inline fn yuvToB(y: u8, u: u8) u8 {
    return clip8(multHi(y, 19077) + multHi(u, 33050) - 17685);
}

/// Compute the fancy-upsampled chroma sample `(u, v)` for pixel `(x, y)` inside
/// a `width x height` frame, matching libwebp's `UPSAMPLE_FUNC` bit-for-bit.
fn sampleFancyChroma(
    u_plane: [*]const u8,
    v_plane: [*]const u8,
    uv_stride: usize,
    width: u32,
    height: u32,
    x: u32,
    y: u32,
) struct { u: u8, v: u8 } {
    const uv_w: usize = (width + 1) >> 1;
    const uv_h: usize = (height + 1) >> 1;

    // Determine the pair of chroma rows (top_row, cur_row) and whether this
    // pixel is on the upper (weight 3/4 top) or lower (weight 3/4 cur) row.
    // Row 0 uses (row 0, row 0). Rows (2k+1, 2k+2) pair chroma rows (k, min(k+1, uv_h-1)).
    var r_top: usize = 0;
    var r_bot: usize = 0;
    var is_bottom_half: bool = false;
    if (y == 0) {
        r_top = 0;
        r_bot = 0;
        is_bottom_half = false;
    } else {
        const pair: usize = (y - 1) >> 1;
        r_top = @min(pair, uv_h - 1);
        r_bot = @min(pair + 1, uv_h - 1);
        is_bottom_half = ((y - 1) & 1) == 1;
    }

    const tu_row = u_plane + r_top * uv_stride;
    const tv_row = v_plane + r_top * uv_stride;
    const bu_row = u_plane + r_bot * uv_stride;
    const bv_row = v_plane + r_bot * uv_stride;

    // Horizontal endpoints: x == 0 uses column 0; even last pixel uses last column.
    if (x == 0) {
        const tl_u: u32 = tu_row[0];
        const tl_v: u32 = tv_row[0];
        const l_u: u32 = bu_row[0];
        const l_v: u32 = bv_row[0];
        if (!is_bottom_half) {
            return .{
                .u = @intCast((3 * tl_u + l_u + 2) >> 2),
                .v = @intCast((3 * tl_v + l_v + 2) >> 2),
            };
        } else {
            return .{
                .u = @intCast((3 * l_u + tl_u + 2) >> 2),
                .v = @intCast((3 * l_v + tl_v + 2) >> 2),
            };
        }
    }

    // Check trailing right-edge single pixel when width is even (x == width - 1).
    const c_right_idx: usize = (x + 1) >> 1;
    if (c_right_idx >= uv_w) {
        const c_last = uv_w - 1;
        const tl_u: u32 = tu_row[c_last];
        const tl_v: u32 = tv_row[c_last];
        const l_u: u32 = bu_row[c_last];
        const l_v: u32 = bv_row[c_last];
        if (!is_bottom_half) {
            return .{
                .u = @intCast((3 * tl_u + l_u + 2) >> 2),
                .v = @intCast((3 * tl_v + l_v + 2) >> 2),
            };
        } else {
            return .{
                .u = @intCast((3 * l_u + tl_u + 2) >> 2),
                .v = @intCast((3 * l_v + tl_v + 2) >> 2),
            };
        }
    }

    // Interior pixel pair (2*cx - 1, 2*cx): left chroma col = cx - 1, right = cx.
    const c_left_idx = c_right_idx - 1;
    const is_right_half = (x & 1) == 0;

    const tl_u: u32 = tu_row[c_left_idx];
    const t_u: u32 = tu_row[c_right_idx];
    const l_u: u32 = bu_row[c_left_idx];
    const u: u32 = bu_row[c_right_idx];

    const tl_v: u32 = tv_row[c_left_idx];
    const t_v: u32 = tv_row[c_right_idx];
    const l_v: u32 = bv_row[c_left_idx];
    const v: u32 = bv_row[c_right_idx];

    const avg_u = tl_u + t_u + l_u + u + 8;
    const avg_v = tl_v + t_v + l_v + v + 8;
    const diag12_u = (avg_u + 2 * (t_u + l_u)) >> 3;
    const diag03_u = (avg_u + 2 * (tl_u + u)) >> 3;
    const diag12_v = (avg_v + 2 * (t_v + l_v)) >> 3;
    const diag03_v = (avg_v + 2 * (tl_v + v)) >> 3;

    if (!is_bottom_half) {
        if (!is_right_half) {
            return .{ .u = @intCast((diag12_u + tl_u) >> 1), .v = @intCast((diag12_v + tl_v) >> 1) };
        } else {
            return .{ .u = @intCast((diag03_u + t_u) >> 1), .v = @intCast((diag03_v + t_v) >> 1) };
        }
    } else {
        if (!is_right_half) {
            return .{ .u = @intCast((diag03_u + l_u) >> 1), .v = @intCast((diag03_v + l_v) >> 1) };
        } else {
            return .{ .u = @intCast((diag12_u + u) >> 1), .v = @intCast((diag12_v + v) >> 1) };
        }
    }
}

pub fn writeYuvRegion(
    y_plane: [*]const u8,
    u_plane: [*]const u8,
    v_plane: [*]const u8,
    y_stride: usize,
    uv_stride: usize,
    alpha_plane: ?[]const u8,
    full_w: u32,
    full_h: u32,
    reg_x: u32,
    reg_y: u32,
    reg_w: u32,
    reg_h: u32,
    out: []u8,
    out_stride: usize,
    is_rgba: bool,
) void {
    const fw: usize = full_w;
    for (0..reg_h) |dy| {
        const sy: u32 = reg_y + @as(u32, @intCast(dy));
        const y_row = y_plane + @as(usize, sy) * y_stride;
        const dst_row = out[dy * out_stride ..];
        for (0..reg_w) |dx| {
            const sx: u32 = reg_x + @as(u32, @intCast(dx));
            const yv = y_row[sx];
            const uv = sampleFancyChroma(u_plane, v_plane, uv_stride, full_w, full_h, sx, sy);
            const r = yuvToR(yv, uv.v);
            const g = yuvToG(yv, uv.u, uv.v);
            const b = yuvToB(yv, uv.u);
            if (is_rgba) {
                const o = dx * 4;
                dst_row[o + 0] = r;
                dst_row[o + 1] = g;
                dst_row[o + 2] = b;
                dst_row[o + 3] = if (alpha_plane) |ap| ap[@as(usize, sy) * fw + @as(usize, sx)] else 255;
            } else {
                const o = dx * 3;
                dst_row[o + 0] = r;
                dst_row[o + 1] = g;
                dst_row[o + 2] = b;
            }
        }
    }
}

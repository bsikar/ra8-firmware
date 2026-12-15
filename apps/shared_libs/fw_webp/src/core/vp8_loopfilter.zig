//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 6386 Section 15 VP8 in-loop deblocking filters (simple and normal).

const std = @import("std");

inline fn clipU8(v: i32) u8 {
    if (v < 0) return 0;
    if (v > 255) return 255;
    return @intCast(v);
}

inline fn sclip1(v: i32) i32 {
    if (v < -128) return -128;
    if (v > 127) return 127;
    return v;
}

inline fn sclip2(v: i32) i32 {
    if (v < -16) return -16;
    if (v > 15) return 15;
    return v;
}

inline fn absDiff(a: i32, b: i32) i32 {
    const d = a - b;
    return if (d < 0) -d else d;
}

inline fn needsSimpleFilter(p: [*]u8, step: usize, thresh2: i32) bool {
    const p1: i32 = (p - 2 * step)[0];
    const p0: i32 = (p - step)[0];
    const q0: i32 = p[0];
    const q1: i32 = (p + step)[0];
    return (4 * absDiff(p0, q0) + absDiff(p1, q1)) <= thresh2;
}

inline fn needsNormalFilter(p: [*]u8, step: usize, thresh: i32, ilevel: i32) bool {
    const p3: i32 = (p - 4 * step)[0];
    const p2: i32 = (p - 3 * step)[0];
    const p1: i32 = (p - 2 * step)[0];
    const p0: i32 = (p - step)[0];
    const q0: i32 = p[0];
    const q1: i32 = (p + step)[0];
    const q2: i32 = (p + 2 * step)[0];
    const q3: i32 = (p + 3 * step)[0];
    if (2 * absDiff(p0, q0) + (absDiff(p1, q1) >> 1) > thresh) return false;
    return absDiff(p3, p2) <= ilevel and
        absDiff(p2, p1) <= ilevel and
        absDiff(p1, p0) <= ilevel and
        absDiff(q3, q2) <= ilevel and
        absDiff(q2, q1) <= ilevel and
        absDiff(q1, q0) <= ilevel;
}

inline fn isHev(p: [*]u8, step: usize, hev_thresh: i32) bool {
    const p1: i32 = (p - 2 * step)[0];
    const p0: i32 = (p - step)[0];
    const q0: i32 = p[0];
    const q1: i32 = (p + step)[0];
    return absDiff(p1, p0) > hev_thresh or absDiff(q1, q0) > hev_thresh;
}

inline fn doFilter2(p: [*]u8, step: usize) void {
    const p1: i32 = (p - 2 * step)[0];
    const p0: i32 = (p - step)[0];
    const q0: i32 = p[0];
    const q1: i32 = (p + step)[0];
    const a = 3 * (q0 - p0) + sclip1(p1 - q1);
    const a1 = sclip2((a + 4) >> 3);
    const a2 = sclip2((a + 3) >> 3);
    (p - step)[0] = clipU8(p0 + a2);
    p[0] = clipU8(q0 - a1);
}

inline fn doFilter4(p: [*]u8, step: usize) void {
    const p1: i32 = (p - 2 * step)[0];
    const p0: i32 = (p - step)[0];
    const q0: i32 = p[0];
    const q1: i32 = (p + step)[0];
    const a = 3 * (q0 - p0);
    const a1 = sclip2((a + 4) >> 3);
    const a2 = sclip2((a + 3) >> 3);
    const a3 = (a1 + 1) >> 1;
    (p - 2 * step)[0] = clipU8(p1 + a3);
    (p - step)[0] = clipU8(p0 + a2);
    p[0] = clipU8(q0 - a1);
    (p + step)[0] = clipU8(q1 - a3);
}

inline fn doFilter6(p: [*]u8, step: usize) void {
    const p2: i32 = (p - 3 * step)[0];
    const p1: i32 = (p - 2 * step)[0];
    const p0: i32 = (p - step)[0];
    const q0: i32 = p[0];
    const q1: i32 = (p + step)[0];
    const q2: i32 = (p + 2 * step)[0];
    const a = sclip1(3 * (q0 - p0) + sclip1(p1 - q1));
    const a1 = (27 * a + 63) >> 7;
    const a2 = (18 * a + 63) >> 7;
    const a3 = (9 * a + 63) >> 7;
    (p - 3 * step)[0] = clipU8(p2 + a3);
    (p - 2 * step)[0] = clipU8(p1 + a2);
    (p - step)[0] = clipU8(p0 + a1);
    p[0] = clipU8(q0 - a1);
    (p + step)[0] = clipU8(q1 - a2);
    (p + 2 * step)[0] = clipU8(q2 - a3);
}

fn filterSimpleEdge(base: [*]u8, stride: usize, size: usize, comptime vertical_edge: bool, thresh: i32) void {
    const step: usize = if (vertical_edge) 1 else stride;
    const advance: usize = if (vertical_edge) stride else 1;
    const thresh2 = 2 * thresh + 1;
    for (0..size) |i| {
        const p = base + i * advance;
        if (needsSimpleFilter(p, step, thresh2)) {
            doFilter2(p, step);
        }
    }
}

fn filterNormalEdge(
    base: [*]u8,
    stride: usize,
    size: usize,
    comptime vertical_edge: bool,
    comptime is_mb_edge: bool,
    thresh: i32,
    ilevel: i32,
    hev_thresh: i32,
) void {
    const step: usize = if (vertical_edge) 1 else stride;
    const advance: usize = if (vertical_edge) stride else 1;
    for (0..size) |i| {
        const p = base + i * advance;
        if (needsNormalFilter(p, step, thresh, ilevel)) {
            if (isHev(p, step, hev_thresh)) {
                doFilter2(p, step);
            } else if (is_mb_edge) {
                doFilter6(p, step);
            } else {
                doFilter4(p, step);
            }
        }
    }
}

pub const FilterParams = struct {
    limit: i32 = 0,
    ilevel: i32 = 0,
    hev_thresh: i32 = 0,
};

pub fn computeFilterParams(level_in: i32, sharpness: u3) FilterParams {
    const level = std.math.clamp(level_in, 0, 63);
    if (level == 0) return .{};
    var ilevel = level;
    if (sharpness > 0) {
        ilevel >>= if (sharpness > 4) 2 else 1;
        const cap: i32 = 9 - @as(i32, sharpness);
        if (ilevel > cap) ilevel = cap;
    }
    if (ilevel < 1) ilevel = 1;
    const hev_thresh: i32 = if (level >= 40) 2 else if (level >= 15) 1 else 0;
    return .{
        .limit = 2 * level + ilevel,
        .ilevel = ilevel,
        .hev_thresh = hev_thresh,
    };
}

/// Apply simple or normal loop filter to a single decoded macroblock at `(mb_x, mb_y)`.
pub fn filterMacroblock(
    y_ptr: [*]u8,
    u_ptr: [*]u8,
    v_ptr: [*]u8,
    y_stride: usize,
    uv_stride: usize,
    mb_x: usize,
    mb_y: usize,
    simple: bool,
    do_inner: bool,
    params: FilterParams,
) void {
    if (params.limit == 0) return;
    const mb_limit = params.limit + 4;

    if (simple) {
        if (mb_x > 0) {
            filterSimpleEdge(y_ptr, y_stride, 16, true, mb_limit);
        }
        if (do_inner) {
            filterSimpleEdge(y_ptr + 4, y_stride, 16, true, params.limit);
            filterSimpleEdge(y_ptr + 8, y_stride, 16, true, params.limit);
            filterSimpleEdge(y_ptr + 12, y_stride, 16, true, params.limit);
        }
        if (mb_y > 0) {
            filterSimpleEdge(y_ptr, y_stride, 16, false, mb_limit);
        }
        if (do_inner) {
            filterSimpleEdge(y_ptr + 4 * y_stride, y_stride, 16, false, params.limit);
            filterSimpleEdge(y_ptr + 8 * y_stride, y_stride, 16, false, params.limit);
            filterSimpleEdge(y_ptr + 12 * y_stride, y_stride, 16, false, params.limit);
        }
        return;
    }

    // Normal (complex) loop filter on Y, U, and V.
    if (mb_x > 0) {
        filterNormalEdge(y_ptr, y_stride, 16, true, true, mb_limit, params.ilevel, params.hev_thresh);
        filterNormalEdge(u_ptr, uv_stride, 8, true, true, mb_limit, params.ilevel, params.hev_thresh);
        filterNormalEdge(v_ptr, uv_stride, 8, true, true, mb_limit, params.ilevel, params.hev_thresh);
    }
    if (do_inner) {
        filterNormalEdge(y_ptr + 4, y_stride, 16, true, false, params.limit, params.ilevel, params.hev_thresh);
        filterNormalEdge(y_ptr + 8, y_stride, 16, true, false, params.limit, params.ilevel, params.hev_thresh);
        filterNormalEdge(y_ptr + 12, y_stride, 16, true, false, params.limit, params.ilevel, params.hev_thresh);
        filterNormalEdge(u_ptr + 4, uv_stride, 8, true, false, params.limit, params.ilevel, params.hev_thresh);
        filterNormalEdge(v_ptr + 4, uv_stride, 8, true, false, params.limit, params.ilevel, params.hev_thresh);
    }
    if (mb_y > 0) {
        filterNormalEdge(y_ptr, y_stride, 16, false, true, mb_limit, params.ilevel, params.hev_thresh);
        filterNormalEdge(u_ptr, uv_stride, 8, false, true, mb_limit, params.ilevel, params.hev_thresh);
        filterNormalEdge(v_ptr, uv_stride, 8, false, true, mb_limit, params.ilevel, params.hev_thresh);
    }
    if (do_inner) {
        filterNormalEdge(y_ptr + 4 * y_stride, y_stride, 16, false, false, params.limit, params.ilevel, params.hev_thresh);
        filterNormalEdge(y_ptr + 8 * y_stride, y_stride, 16, false, false, params.limit, params.ilevel, params.hev_thresh);
        filterNormalEdge(y_ptr + 12 * y_stride, y_stride, 16, false, false, params.limit, params.ilevel, params.hev_thresh);
        filterNormalEdge(u_ptr + 4 * uv_stride, uv_stride, 8, false, false, params.limit, params.ilevel, params.hev_thresh);
        filterNormalEdge(v_ptr + 4 * uv_stride, uv_stride, 8, false, false, params.limit, params.ilevel, params.hev_thresh);
    }
}

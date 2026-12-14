//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 6386 VP8 intra prediction (16x16 luma, 8x8 chroma, all 10 4x4 modes)
//! and exact fixed-point inverse WHT (Y2) and 4x4 IDCT transforms.

const std = @import("std");
const tables = @import("vp8_tables.zig");
const Intra16Mode = tables.Intra16Mode;
const Intra4Mode = tables.Intra4Mode;

pub inline fn clipU8(v: i32) u8 {
    if (v < 0) return 0;
    if (v > 255) return 255;
    return @intCast(v);
}

inline fn mul1(a: i32) i32 {
    return @intCast(((@as(i64, a) * 20091) >> 16) + @as(i64, a));
}

inline fn mul2(a: i32) i32 {
    return @intCast((@as(i64, a) * 35468) >> 16);
}

/// Inverse 4x4 Walsh-Hadamard Transform for the Y2 DC subblock (RFC 6386 Section 14.3).
pub fn transformWht(in: *const [16]i16, out: *[16]i16) void {
    var tmp: [16]i32 = undefined;
    for (0..4) |i| {
        const a0: i32 = @as(i32, in[0 + i]) + @as(i32, in[12 + i]);
        const a1: i32 = @as(i32, in[4 + i]) + @as(i32, in[8 + i]);
        const a2: i32 = @as(i32, in[4 + i]) - @as(i32, in[8 + i]);
        const a3: i32 = @as(i32, in[0 + i]) - @as(i32, in[12 + i]);
        tmp[0 + i] = a0 + a1;
        tmp[8 + i] = a0 - a1;
        tmp[4 + i] = a3 + a2;
        tmp[12 + i] = a3 - a2;
    }
    for (0..4) |i| {
        const dc = tmp[0 + i * 4] + 3;
        const a0 = dc + tmp[3 + i * 4];
        const a1 = tmp[1 + i * 4] + tmp[2 + i * 4];
        const a2 = tmp[1 + i * 4] - tmp[2 + i * 4];
        const a3 = dc - tmp[3 + i * 4];
        out[i * 4 + 0] = @intCast(std.math.clamp((a0 + a1) >> 3, std.math.minInt(i16), std.math.maxInt(i16)));
        out[i * 4 + 1] = @intCast(std.math.clamp((a3 + a2) >> 3, std.math.minInt(i16), std.math.maxInt(i16)));
        out[i * 4 + 2] = @intCast(std.math.clamp((a0 - a1) >> 3, std.math.minInt(i16), std.math.maxInt(i16)));
        out[i * 4 + 3] = @intCast(std.math.clamp((a3 - a2) >> 3, std.math.minInt(i16), std.math.maxInt(i16)));
    }
}

/// Inverse 4x4 DCT added onto predicted pixels in `dst` (RFC 6386 Section 14.3).
pub fn transformIdctAdd(in: *const [16]i16, dst: [*]u8, stride: usize) void {
    var tmp: [16]i32 = undefined;
    for (0..4) |i| {
        const in0: i32 = in[0 + i];
        const in4: i32 = in[4 + i];
        const in8: i32 = in[8 + i];
        const in12: i32 = in[12 + i];
        const a = in0 + in8;
        const b = in0 - in8;
        const c = mul2(in4) - mul1(in12);
        const d = mul1(in4) + mul2(in12);
        tmp[i * 4 + 0] = a + d;
        tmp[i * 4 + 1] = b + c;
        tmp[i * 4 + 2] = b - c;
        tmp[i * 4 + 3] = a - d;
    }

    for (0..4) |y| {
        const dc = tmp[0 + y] + 4;
        const a = dc + tmp[8 + y];
        const b = dc - tmp[8 + y];
        const c = mul2(tmp[4 + y]) - mul1(tmp[12 + y]);
        const d = mul1(tmp[4 + y]) + mul2(tmp[12 + y]);
        const row = dst + y * stride;
        row[0] = clipU8(@as(i32, row[0]) + ((a + d) >> 3));
        row[1] = clipU8(@as(i32, row[1]) + ((b + c) >> 3));
        row[2] = clipU8(@as(i32, row[2]) + ((b - c) >> 3));
        row[3] = clipU8(@as(i32, row[3]) + ((a - d) >> 3));
    }
}

/// Fast DC-only inverse 4x4 DCT when only in[0] is non-zero.
pub fn transformDcAdd(dc_val: i16, dst: [*]u8, stride: usize) void {
    const dc: i32 = (@as(i32, dc_val) + 4) >> 3;
    for (0..4) |y| {
        const row = dst + y * stride;
        for (0..4) |x| {
            row[x] = clipU8(@as(i32, row[x]) + dc);
        }
    }
}

/// Intra 16x16 luma or 8x8 chroma prediction.
/// `dst` points to the top-left of the block inside a padded plane that has
/// valid top border at `dst - stride` and left border at `dst[y * stride - 1]`.
pub fn predictSquare(
    comptime size: usize,
    mode: Intra16Mode,
    dst: [*]u8,
    stride: usize,
    has_top: bool,
    has_left: bool,
) void {
    switch (mode) {
        .dc => {
            var sum: u32 = 0;
            var shift: u5 = 0;
            if (has_top and has_left) {
                const top = dst - stride;
                for (0..size) |i| {
                    sum += top[i];
                    sum += (dst + i * stride - 1)[0];
                }
                shift = if (size == 16) 5 else 4;
            } else if (has_top) {
                const top = dst - stride;
                for (0..size) |i| sum += top[i];
                shift = if (size == 16) 4 else 3;
            } else if (has_left) {
                for (0..size) |i| sum += (dst + i * stride - 1)[0];
                shift = if (size == 16) 4 else 3;
            } else {
                const dc: u8 = 128;
                for (0..size) |y| {
                    @memset((dst + y * stride)[0..size], dc);
                }
                return;
            }
            const dc: u8 = @intCast((sum + (@as(u32, 1) << (shift - 1))) >> shift);
            for (0..size) |y| {
                @memset((dst + y * stride)[0..size], dc);
            }
        },
        .v => {
            const top = dst - stride;
            for (0..size) |y| {
                @memcpy((dst + y * stride)[0..size], top[0..size]);
            }
        },
        .h => {
            for (0..size) |y| {
                const row = dst + y * stride;
                const left_val = (row - 1)[0];
                @memset(row[0..size], left_val);
            }
        },
        .tm => {
            const top = dst - stride;
            const tl: i32 = (top - 1)[0];
            for (0..size) |y| {
                const row = dst + y * stride;
                const l: i32 = (row - 1)[0];
                for (0..size) |x| {
                    row[x] = clipU8(l + @as(i32, top[x]) - tl);
                }
            }
        },
    }
}

inline fn avg2(a: u8, b: u8) u8 {
    return @intCast((@as(u32, a) + @as(u32, b) + 1) >> 1);
}

inline fn avg3(a: u8, b: u8, c: u8) u8 {
    return @intCast((@as(u32, a) + 2 * @as(u32, b) + @as(u32, c) + 2) >> 2);
}

/// Intra 4x4 subblock prediction (all 10 RFC 6386 Section 12.3 modes).
/// Caller provides the 9 top/top-left/top-right border pixels (`top_row[0] = TL`,
/// `top_row[1..5] = T[0..4]`, `top_row[5..9] = TR[0..4]`) and 4 left border pixels `left[0..4]`.
pub fn predict4x4(
    mode: Intra4Mode,
    dst: [*]u8,
    stride: usize,
    top_row: *const [9]u8,
    left: *const [4]u8,
) void {
    const tl = top_row[0];
    const t0 = top_row[1];
    const t1 = top_row[2];
    const t2 = top_row[3];
    const t3 = top_row[4];
    const t4 = top_row[5];
    const t5 = top_row[6];
    const t6 = top_row[7];
    const t7 = top_row[8];
    const l0 = left[0];
    const l1 = left[1];
    const l2 = left[2];
    const l3 = left[3];

    const r0 = dst;
    const r1 = dst + stride;
    const r2 = dst + 2 * stride;
    const r3 = dst + 3 * stride;

    switch (mode) {
        .dc => {
            const sum: u32 = @as(u32, t0) + t1 + t2 + t3 + l0 + l1 + l2 + l3;
            const dc: u8 = @intCast((sum + 4) >> 3);
            @memset(r0[0..4], dc);
            @memset(r1[0..4], dc);
            @memset(r2[0..4], dc);
            @memset(r3[0..4], dc);
        },
        .tm => {
            const tl_i: i32 = tl;
            for (0..4) |y| {
                const row = dst + y * stride;
                const l_i: i32 = left[y];
                for (0..4) |x| {
                    row[x] = clipU8(l_i + @as(i32, top_row[1 + x]) - tl_i);
                }
            }
        },
        .ve => {
            const v0 = avg3(tl, t0, t1);
            const v1 = avg3(t0, t1, t2);
            const v2 = avg3(t1, t2, t3);
            const v3 = avg3(t2, t3, t4);
            const vals = [4]u8{ v0, v1, v2, v3 };
            @memcpy(r0[0..4], &vals);
            @memcpy(r1[0..4], &vals);
            @memcpy(r2[0..4], &vals);
            @memcpy(r3[0..4], &vals);
        },
        .he => {
            @memset(r0[0..4], avg3(tl, l0, l1));
            @memset(r1[0..4], avg3(l0, l1, l2));
            @memset(r2[0..4], avg3(l1, l2, l3));
            @memset(r3[0..4], avg3(l2, l3, l3));
        },
        .rd => {
            const e = avg3(l3, l2, l1);
            const d = avg3(l2, l1, l0);
            const c = avg3(l1, l0, tl);
            const b = avg3(l0, tl, t0);
            const a = avg3(tl, t0, t1);
            const f = avg3(t0, t1, t2);
            const g = avg3(t1, t2, t3);
            r0[0] = b;
            r0[1] = a;
            r0[2] = f;
            r0[3] = g;
            r1[0] = c;
            r1[1] = b;
            r1[2] = a;
            r1[3] = f;
            r2[0] = d;
            r2[1] = c;
            r2[2] = b;
            r2[3] = a;
            r3[0] = e;
            r3[1] = d;
            r3[2] = c;
            r3[3] = b;
        },
        .vr => {
            const v0 = avg2(tl, t0);
            const v1 = avg2(t0, t1);
            const v2 = avg2(t1, t2);
            const v3 = avg2(t2, t3);
            const a = avg3(l0, tl, t0);
            const b = avg3(tl, t0, t1);
            const c = avg3(t0, t1, t2);
            const d = avg3(t1, t2, t3);
            const e = avg3(l1, l0, tl);
            const f = avg3(l2, l1, l0);
            r0[0] = v0;
            r0[1] = v1;
            r0[2] = v2;
            r0[3] = v3;
            r1[0] = a;
            r1[1] = b;
            r1[2] = c;
            r1[3] = d;
            r2[0] = e;
            r2[1] = v0;
            r2[2] = v1;
            r2[3] = v2;
            r3[0] = f;
            r3[1] = a;
            r3[2] = b;
            r3[3] = c;
        },
        .ld => {
            const a = avg3(t0, t1, t2);
            const b = avg3(t1, t2, t3);
            const c = avg3(t2, t3, t4);
            const d = avg3(t3, t4, t5);
            const e = avg3(t4, t5, t6);
            const f = avg3(t5, t6, t7);
            const g = avg3(t6, t7, t7);
            r0[0] = a;
            r0[1] = b;
            r0[2] = c;
            r0[3] = d;
            r1[0] = b;
            r1[1] = c;
            r1[2] = d;
            r1[3] = e;
            r2[0] = c;
            r2[1] = d;
            r2[2] = e;
            r2[3] = f;
            r3[0] = d;
            r3[1] = e;
            r3[2] = f;
            r3[3] = g;
        },
        .vl => {
            const a = avg2(t0, t1);
            const b = avg2(t1, t2);
            const c = avg2(t2, t3);
            const d = avg2(t3, t4);
            const e = avg3(t0, t1, t2);
            const f = avg3(t1, t2, t3);
            const g = avg3(t2, t3, t4);
            const h = avg3(t3, t4, t5);
            const i = avg3(t4, t5, t6);
            const j = avg3(t5, t6, t7);
            r0[0] = a;
            r0[1] = b;
            r0[2] = c;
            r0[3] = d;
            r1[0] = e;
            r1[1] = f;
            r1[2] = g;
            r1[3] = h;
            r2[0] = b;
            r2[1] = c;
            r2[2] = d;
            r2[3] = i;
            r3[0] = f;
            r3[1] = g;
            r3[2] = h;
            r3[3] = j;
        },
        .hd => {
            const a = avg2(tl, l0);
            const b = avg3(l0, tl, t0);
            const c = avg3(tl, t0, t1);
            const d = avg3(t0, t1, t2);
            const e = avg2(l0, l1);
            const f = avg3(l1, l0, tl);
            const g = avg2(l1, l2);
            const h = avg3(l2, l1, l0);
            const i = avg2(l2, l3);
            const j = avg3(l3, l2, l1);
            r0[0] = a;
            r0[1] = b;
            r0[2] = c;
            r0[3] = d;
            r1[0] = e;
            r1[1] = f;
            r1[2] = a;
            r1[3] = b;
            r2[0] = g;
            r2[1] = h;
            r2[2] = e;
            r2[3] = f;
            r3[0] = i;
            r3[1] = j;
            r3[2] = g;
            r3[3] = h;
        },
        .hu => {
            const a = avg2(l0, l1);
            const b = avg3(l0, l1, l2);
            const c = avg2(l1, l2);
            const d = avg3(l1, l2, l3);
            const e = avg2(l2, l3);
            const f = avg3(l2, l3, l3);
            r0[0] = a;
            r0[1] = b;
            r0[2] = c;
            r0[3] = d;
            r1[0] = c;
            r1[1] = d;
            r1[2] = e;
            r1[3] = f;
            r2[0] = e;
            r2[1] = f;
            r2[2] = l3;
            r2[3] = l3;
            r3[0] = l3;
            r3[1] = l3;
            r3[2] = l3;
            r3[3] = l3;
        },
    }
}

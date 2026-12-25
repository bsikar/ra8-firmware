//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! JPEG entropy block decoders (Baseline, Progressive DC/AC first & refinement)
//! and triangle (3:1 bilinear) chroma upsampling matching IJG libjpeg / stb_image.

const std = @import("std");
const types = @import("types.zig");
const huff = @import("jpeg_huff.zig");

const DecodeError = types.DecodeError;

const max_point_transform: u8 = 13;

pub inline fn clampI16(v: i32) i16 {
    if (v < std.math.minInt(i16)) return std.math.minInt(i16);
    if (v > std.math.maxInt(i16)) return std.math.maxInt(i16);
    return @intCast(v);
}

inline fn clampI64ToI16(v: i64) i16 {
    if (v < std.math.minInt(i16)) return std.math.minInt(i16);
    if (v > std.math.maxInt(i16)) return std.math.maxInt(i16);
    return @intCast(v);
}

pub fn decodeBaselineBlock(
    br: *huff.BitReader,
    dc_tbl: *const huff.HuffTable,
    ac_tbl: *const huff.HuffTable,
    dc_pred: *i32,
    qtable: *const [64]u16,
    out_block: *[64]i32,
) DecodeError!void {
    @memset(out_block, 0);

    const dc_cat = try br.decodeSymbol(dc_tbl);
    if (dc_cat > 11) return error.CorruptData;
    const diff = if (dc_cat > 0) try br.receiveExtend(@intCast(dc_cat)) else 0;
    dc_pred.* = std.math.add(i32, dc_pred.*, diff) catch return error.CorruptData;
    out_block[0] = std.math.mul(i32, dc_pred.*, @as(i32, qtable[0])) catch return error.CorruptData;

    var k: usize = 1;
    while (k < 64) {
        const sym = try br.decodeSymbol(ac_tbl);
        const run: usize = sym >> 4;
        const size: u4 = @truncate(sym & 0x0F);
        if (size == 0) {
            if (run == 15) {
                k += 16;
                continue;
            }
            break;
        }
        k += run;
        if (k >= 64 or size > 10) return error.CorruptData;
        const coeff = try br.receiveExtend(@intCast(size));
        const zi = huff.zigzag[k];
        out_block[zi] = std.math.mul(i32, coeff, @as(i32, qtable[zi])) catch return error.CorruptData;
        k += 1;
    }
}

pub fn decodeBaselineBlockRaw(
    br: *huff.BitReader,
    dc_tbl: *const huff.HuffTable,
    ac_tbl: *const huff.HuffTable,
    dc_pred: *i32,
    coeff_out: *[64]i16,
) DecodeError!void {
    @memset(coeff_out, 0);
    const dc_cat = try br.decodeSymbol(dc_tbl);
    if (dc_cat > 11) return error.CorruptData;
    const diff = if (dc_cat > 0) try br.receiveExtend(@intCast(dc_cat)) else 0;
    dc_pred.* +%= diff;
    coeff_out[0] = clampI16(dc_pred.*);

    var k: usize = 1;
    while (k < 64) {
        const sym = try br.decodeSymbol(ac_tbl);
        const run: usize = sym >> 4;
        const size: u4 = @truncate(sym & 0x0F);
        if (size == 0) {
            if (run == 15) {
                k += 16;
                continue;
            }
            break;
        }
        k += run;
        if (k >= 64 or size > 10) return error.CorruptData;
        const coeff = try br.receiveExtend(@intCast(size));
        coeff_out[huff.zigzag[k]] = clampI16(coeff);
        k += 1;
    }
}

pub fn decodeProgDcFirst(
    br: *huff.BitReader,
    dc_tbl: *const huff.HuffTable,
    dc_pred: *i32,
    al: u8,
    block: *[64]i16,
) DecodeError!void {
    if (al > max_point_transform) return error.CorruptData;
    const dc_cat = try br.decodeSymbol(dc_tbl);
    if (dc_cat > 11) return error.CorruptData;
    const diff = if (dc_cat > 0) try br.receiveExtend(@intCast(dc_cat)) else 0;
    dc_pred.* +%= diff;
    block[0] = clampI64ToI16(@as(i64, dc_pred.*) << @as(u6, @intCast(al)));
}

pub fn decodeProgDcRefine(br: *huff.BitReader, al: u8, block: *[64]i16) DecodeError!void {
    if (al > max_point_transform) return error.CorruptData;
    const bit = try br.readBit();
    if (bit != 0) {
        const p1: i32 = @as(i32, 1) << @as(u5, @intCast(al));
        block[0] = clampI16(@as(i32, block[0]) | p1);
    }
}

pub fn decodeProgAcFirst(
    br: *huff.BitReader,
    ac_tbl: *const huff.HuffTable,
    ss: u8,
    se: u8,
    al: u8,
    eobrun: *u32,
    block: *[64]i16,
) DecodeError!void {
    if (al > max_point_transform or ss == 0 or ss > se or se >= 64) return error.CorruptData;
    if (eobrun.* > 0) {
        eobrun.* -= 1;
        return;
    }
    var k: usize = ss;
    while (k <= se) {
        const sym = try br.decodeSymbol(ac_tbl);
        const r: u32 = sym >> 4;
        const s: u4 = @truncate(sym & 0x0F);
        if (s == 0) {
            if (r == 15) {
                k += 16;
                continue;
            }
            eobrun.* = (@as(u32, 1) << @as(u5, @intCast(r)));
            if (r > 0) eobrun.* += try br.readBits(@intCast(r));
            eobrun.* -= 1;
            return;
        }
        k += r;
        if (k > se or s > 10) return error.CorruptData;
        const val = try br.receiveExtend(@intCast(s));
        block[huff.zigzag[k]] = clampI64ToI16(@as(i64, val) << @as(u6, @intCast(al)));
        k += 1;
    }
}

pub fn decodeProgAcRefine(
    br: *huff.BitReader,
    ac_tbl: *const huff.HuffTable,
    ss: u8,
    se: u8,
    al: u8,
    eobrun: *u32,
    block: *[64]i16,
) DecodeError!void {
    if (al > max_point_transform or ss == 0 or ss > se or se >= 64) return error.CorruptData;
    const p1: i32 = @as(i32, 1) << @as(u5, @intCast(al));
    const m1: i32 = -p1;
    const p1_u: u32 = @intCast(p1);
    var k: usize = ss;

    if (eobrun.* == 0) {
        while (k <= se) : (k += 1) {
            const sym = try br.decodeSymbol(ac_tbl);
            var r: u32 = sym >> 4;
            const s: u4 = @truncate(sym & 0x0F);
            var new_val: i32 = 0;
            if (s != 0) {
                if (s != 1) return error.CorruptData;
                const sign_bit = try br.readBit();
                new_val = if (sign_bit != 0) p1 else m1;
            } else if (r != 15) {
                eobrun.* = (@as(u32, 1) << @intCast(r));
                if (r > 0) eobrun.* += try br.readBits(@intCast(r));
                break;
            }

            while (k <= se) : (k += 1) {
                const zi = huff.zigzag[k];
                const cur: i32 = block[zi];
                if (cur != 0) {
                    if ((try br.readBit()) != 0) {
                        if ((@abs(cur) & p1_u) == 0) {
                            block[zi] = clampI16(if (cur >= 0) cur + p1 else cur + m1);
                        }
                    }
                } else {
                    if (r == 0) break;
                    r -= 1;
                }
            }

            if (new_val != 0) {
                if (k > se) return error.CorruptData;
                block[huff.zigzag[k]] = clampI16(new_val);
            }
            if (k > se) break;
        }
    }

    if (eobrun.* > 0) {
        while (k <= se) : (k += 1) {
            const zi = huff.zigzag[k];
            const cur: i32 = block[zi];
            if (cur != 0) {
                if ((try br.readBit()) != 0) {
                    if ((@abs(cur) & p1_u) == 0) {
                        block[zi] = clampI16(if (cur >= 0) cur + p1 else cur + m1);
                    }
                }
            }
        }
        eobrun.* -= 1;
    }
}

/// Resample one horizontal scanline of a component into `out[0..width]` using
/// triangle (3:1 bilinear) upsampling for 2x1, 1x2, and 2x2 subsampling, or
/// nearest-neighbor for arbitrary ratios.
pub fn resampleRow(
    row_near: []const u8,
    row_far: []const u8,
    width: usize,
    comp_w: usize,
    h_samp: u8,
    max_h: u8,
    v_interp: bool,
    out: []u8,
) void {
    if (width == 0 or max_h == 0 or comp_w == 0 or out.len < width) return;
    const eff_comp_w = @min(comp_w, if (v_interp) @min(row_near.len, row_far.len) else row_near.len);
    if (eff_comp_w == 0) return;
    const h2 = (@as(u16, h_samp) * 2 == @as(u16, max_h));
    if (!h2 and !v_interp) {
        if (h_samp == max_h and row_near.len >= width) {
            @memcpy(out[0..width], row_near[0..width]);
        } else {
            for (0..width) |x| {
                const cx = @min((x * h_samp) / max_h, eff_comp_w - 1);
                out[x] = row_near[cx];
            }
        }
        return;
    }

    if (h2 and !v_interp) {
        for (0..width) |x| {
            const cx = @min(x >> 1, eff_comp_w - 1);
            const cn = if ((x & 1) == 0)
                (if (cx > 0) cx - 1 else 0)
            else
                (if (cx + 1 < eff_comp_w) cx + 1 else cx);
            const acc: u32 = @as(u32, row_near[cx]) * 3 + row_near[cn] + 2;
            out[x] = @intCast(acc >> 2);
        }
        return;
    }

    if (!h2 and v_interp) {
        for (0..width) |x| {
            const raw_cx = if (h_samp == max_h) x else (x * h_samp) / max_h;
            const cx = @min(raw_cx, eff_comp_w - 1);
            const acc: u32 = @as(u32, row_near[cx]) * 3 + row_far[cx] + 2;
            out[x] = @intCast(acc >> 2);
        }
        return;
    }

    // 2x2 triangle (9:3:3:1) upsampling matching libjpeg / stb_image.
    for (0..width) |x| {
        const cx = @min(x >> 1, eff_comp_w - 1);
        const cn = if ((x & 1) == 0)
            (if (cx > 0) cx - 1 else 0)
        else
            (if (cx + 1 < eff_comp_w) cx + 1 else cx);
        const ha: u32 = @as(u32, row_near[cx]) * 3 + row_near[cn];
        const hb: u32 = @as(u32, row_far[cx]) * 3 + row_far[cn];
        out[x] = @intCast((ha * 3 + hb + 8) >> 4);
    }
}

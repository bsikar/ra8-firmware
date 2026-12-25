//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Full RFC 6386 VP8 lossy keyframe decoder using bounded ScratchArena:
//! - Uncompressed header + boolean arithmetic first-partition header
//! - Segment quantization & loop-filter delta tables
//! - Multi-partition token streams (1, 2, 4, or 8 partitions)
//! - Intra 16x16/4x4/chroma mode decoding + prediction + WHT + 4x4 IDCT
//! - Simple and normal in-loop deblocking filters
//! - YUV420 -> RGB/RGBA output with optional ALPH plane composition.

const std = @import("std");
const arena_mod = @import("arena.zig");
const bit_mod = @import("bit_reader.zig");
const container_mod = @import("container.zig");
const tables = @import("vp8_tables.zig");
const pred = @import("vp8_predict.zig");
const lf = @import("vp8_loopfilter.zig");
const yuv = @import("vp8_yuv.zig");

const ScratchArena = arena_mod.ScratchArena;
const BoolDecoder = bit_mod.BoolDecoder;
const Intra16Mode = tables.Intra16Mode;
const Intra4Mode = tables.Intra4Mode;

pub const Vp8Error = error{
    InvalidHeader,
    UnsupportedVersion,
    UnsupportedFrame,
    DimensionZero,
    Truncated,
    UnexpectedEof,
    ScratchExhausted,
};

const SegmentHeader = struct {
    use_segment: bool = false,
    update_map: bool = false,
    absolute_delta: bool = false,
    quantizer: [tables.num_segments]i32 = @splat(0),
    filter_strength: [tables.num_segments]i32 = @splat(0),
    probs: [3]u8 = .{ 255, 255, 255 },
};

const FilterHeader = struct {
    simple: bool = false,
    level: i32 = 0,
    sharpness: u3 = 0,
    use_lf_delta: bool = false,
    ref_lf_delta: [4]i32 = @splat(0),
    mode_lf_delta: [4]i32 = @splat(0),
};

const QuantMatrix = struct {
    y1: [2]i16 = .{ 0, 0 },
    y2: [2]i16 = .{ 0, 0 },
    uv: [2]i16 = .{ 0, 0 },
};

const MbMode = struct {
    segment: u2 = 0,
    skip: bool = false,
    is_i4x4: bool = false,
    y_mode: Intra16Mode = .dc,
    uv_mode: Intra16Mode = .dc,
    b_modes: [16]Intra4Mode = @splat(.dc),
};

const border_pad: usize = 4;

fn clipIdx(v: i32, max_v: i32) usize {
    return @intCast(std.math.clamp(v, 0, max_v));
}

fn parseSegmentHeader(bd: *BoolDecoder) SegmentHeader {
    var seg = SegmentHeader{};
    seg.use_segment = bd.readFlag();
    if (!seg.use_segment) return seg;

    seg.update_map = bd.readFlag();
    if (bd.readFlag()) {
        seg.absolute_delta = bd.readFlag();
        for (0..tables.num_segments) |s| {
            seg.quantizer[s] = if (bd.readFlag()) bd.readSigned(7) else 0;
        }
        for (0..tables.num_segments) |s| {
            seg.filter_strength[s] = if (bd.readFlag()) bd.readSigned(6) else 0;
        }
    }
    if (seg.update_map) {
        for (0..3) |s| {
            seg.probs[s] = if (bd.readFlag()) @intCast(bd.readLit(8)) else 255;
        }
    }
    return seg;
}

fn parseFilterHeader(bd: *BoolDecoder) FilterHeader {
    var fh = FilterHeader{};
    fh.simple = bd.readFlag();
    fh.level = @intCast(bd.readLit(6));
    fh.sharpness = @intCast(bd.readLit(3));
    fh.use_lf_delta = bd.readFlag();
    if (fh.use_lf_delta and bd.readFlag()) {
        for (0..4) |i| {
            if (bd.readFlag()) fh.ref_lf_delta[i] = bd.readSigned(6);
        }
        for (0..4) |i| {
            if (bd.readFlag()) fh.mode_lf_delta[i] = bd.readSigned(6);
        }
    }
    return fh;
}

fn parseQuantMatrices(bd: *BoolDecoder, seg: *const SegmentHeader) [tables.num_segments]QuantMatrix {
    const base_q0: i32 = @intCast(bd.readLit(7));
    const dqy1_dc: i32 = if (bd.readFlag()) bd.readSigned(4) else 0;
    const dqy2_dc: i32 = if (bd.readFlag()) bd.readSigned(4) else 0;
    const dqy2_ac: i32 = if (bd.readFlag()) bd.readSigned(4) else 0;
    const dquv_dc: i32 = if (bd.readFlag()) bd.readSigned(4) else 0;
    const dquv_ac: i32 = if (bd.readFlag()) bd.readSigned(4) else 0;

    var mats: [tables.num_segments]QuantMatrix = undefined;
    for (0..tables.num_segments) |s| {
        const q: i32 = if (seg.use_segment)
            (if (seg.absolute_delta) seg.quantizer[s] else base_q0 + seg.quantizer[s])
        else
            base_q0;

        const y2_ac_raw: i32 = (@as(i32, tables.ac_q_lookup[clipIdx(q + dqy2_ac, 127)]) * 101581) >> 16;
        mats[s] = .{
            .y1 = .{
                tables.dc_q_lookup[clipIdx(q + dqy1_dc, 127)],
                tables.ac_q_lookup[clipIdx(q, 127)],
            },
            .y2 = .{
                tables.dc_q_lookup[clipIdx(q + dqy2_dc, 127)] * 2,
                @intCast(@max(y2_ac_raw, 8)),
            },
            .uv = .{
                tables.dc_q_lookup[clipIdx(q + dquv_dc, 117)],
                tables.ac_q_lookup[clipIdx(q + dquv_ac, 127)],
            },
        };
    }
    return mats;
}

const CoeffProbs = [tables.num_types][tables.num_bands][tables.num_ctx][tables.num_probs]u8;

fn parseCoeffProbs(bd: *BoolDecoder, probs: *CoeffProbs) void {
    probs.* = tables.coeffs_proba0;
    for (0..tables.num_types) |t| {
        for (0..tables.num_bands) |b| {
            for (0..tables.num_ctx) |c| {
                for (0..tables.num_probs) |p| {
                    if (bd.readBool(tables.coeffs_update_proba[t][b][c][p]) != 0) {
                        probs[t][b][c][p] = @intCast(bd.readLit(8));
                    }
                }
            }
        }
    }
}

fn decodeIntra4Mode(bd: *BoolDecoder, p: *const [9]u8) Intra4Mode {
    if (bd.readBool(p[0]) == 0) return .dc;
    if (bd.readBool(p[1]) == 0) return .tm;
    if (bd.readBool(p[2]) == 0) return .ve;
    if (bd.readBool(p[3]) == 0) {
        if (bd.readBool(p[4]) == 0) return .he;
        return if (bd.readBool(p[5]) == 0) .rd else .vr;
    }
    if (bd.readBool(p[6]) == 0) return .ld;
    if (bd.readBool(p[7]) == 0) return .vl;
    return if (bd.readBool(p[8]) == 0) .hd else .hu;
}

fn parseMbMode(
    bd: *BoolDecoder,
    seg: *const SegmentHeader,
    use_skip_proba: bool,
    skip_prob: u8,
    top_modes: []u8,
    left_modes: *[4]u8,
) MbMode {
    var mb = MbMode{};
    if (seg.update_map) {
        if (bd.readBool(seg.probs[0]) == 0) {
            mb.segment = @intCast(bd.readBool(seg.probs[1]));
        } else {
            mb.segment = @intCast(2 + @as(u2, bd.readBool(seg.probs[2])));
        }
    }
    if (use_skip_proba) {
        mb.skip = bd.readBool(skip_prob) != 0;
    }

    mb.is_i4x4 = bd.readBool(145) == 0;
    if (!mb.is_i4x4) {
        mb.y_mode = if (bd.readBool(156) != 0)
            (if (bd.readBool(128) != 0) .tm else .h)
        else
            (if (bd.readBool(163) != 0) .v else .dc);
        const mapped = tables.intra16_to_intra4[@backingInt(mb.y_mode)];
        @memset(top_modes[0..4], mapped);
        @memset(left_modes, mapped);
    } else {
        for (0..4) |y| {
            var left_m = left_modes[y];
            for (0..4) |x| {
                const p = &tables.bmodes_proba[top_modes[x]][left_m];
                const m = decodeIntra4Mode(bd, p);
                const m_u8 = @backingInt(m);
                mb.b_modes[y * 4 + x] = m;
                top_modes[x] = m_u8;
                left_m = m_u8;
            }
            left_modes[y] = left_m;
        }
    }

    mb.uv_mode = if (bd.readBool(142) == 0)
        .dc
    else if (bd.readBool(114) == 0)
        .v
    else if (bd.readBool(183) != 0)
        .tm
    else
        .h;

    return mb;
}

fn getLargeCoeff(bd: *BoolDecoder, p: *const [tables.num_probs]u8) i32 {
    if (bd.readBool(p[3]) == 0) {
        if (bd.readBool(p[4]) == 0) return 2;
        return 3 + @as(i32, bd.readBool(p[5]));
    }
    if (bd.readBool(p[6]) == 0) {
        if (bd.readBool(p[7]) == 0) {
            return 5 + @as(i32, bd.readBool(159));
        }
        return 7 + 2 * @as(i32, bd.readBool(165)) + @as(i32, bd.readBool(145));
    }
    const bit1: usize = bd.readBool(p[8]);
    const bit0: usize = bd.readBool(p[9 + bit1]);
    const cat: usize = (bit1 << 1) | bit0;
    var v: i32 = 0;
    for (tables.cat3456_probs[cat]) |prob| {
        v = (v << 1) | @as(i32, bd.readBool(prob));
    }
    return v + 3 + (@as(i32, 8) << @intCast(cat));
}

/// Decode up to 16 dequantized DCT coefficients into `out`, starting at zigzag index `start_n`.
/// Returns `last_nz_plus_one` (0 if all zero).
fn decodeBlockCoeffs(
    bd: *BoolDecoder,
    probs: *const [tables.num_bands][tables.num_ctx][tables.num_probs]u8,
    init_ctx: u8,
    dq: [2]i16,
    start_n: usize,
    out: *[16]i16,
) usize {
    var n = start_n;
    var p: *const [tables.num_probs]u8 = &probs[tables.coeff_bands[n]][init_ctx];
    var last_nz: usize = 0;

    while (n < 16) : (n += 1) {
        if (bd.readBool(p[0]) == 0) {
            return last_nz;
        }
        while (bd.readBool(p[1]) == 0) {
            n += 1;
            if (n >= 16) return last_nz;
            p = &probs[tables.coeff_bands[n]][0];
        }
        var mag: i32 = undefined;
        var next_ctx: usize = undefined;
        if (bd.readBool(p[2]) == 0) {
            mag = 1;
            next_ctx = 1;
        } else {
            mag = getLargeCoeff(bd, p);
            next_ctx = 2;
        }
        if (bd.readFlag()) mag = -mag;
        const q: i32 = if (n > 0) dq[1] else dq[0];
        out[tables.zigzag[n]] = @intCast(std.math.clamp(mag * q, std.math.minInt(i16), std.math.maxInt(i16)));
        last_nz = n + 1;
        if (n + 1 < 16) {
            p = &probs[tables.coeff_bands[n + 1]][next_ctx];
        }
    }
    return last_nz;
}

fn initPlaneBorders(plane: []u8, stride: usize, rows: usize) void {
    // Left border = 129 for every row, then top border = 127 across full width
    // so top-left corner (-1, -1) is 127 per RFC 6386 Section 12.1.
    for (0..rows) |y| {
        @memset(plane[y * stride .. y * stride + border_pad], 129);
    }
    for (0..border_pad) |y| {
        @memset(plane[y * stride .. y * stride + stride], 127);
    }
}

/// Decode a VP8 keyframe payload and write the requested `reg` directly into `out`
/// (RGBA8888 when `is_rgba`, else RGB888), optionally compositing `alpha_plane`.
pub fn decodeToRegion(
    payload: []const u8,
    alpha_plane: ?[]const u8,
    reg_x: u32,
    reg_y: u32,
    reg_w: u32,
    reg_h: u32,
    out: []u8,
    out_stride: usize,
    is_rgba: bool,
    arena: *ScratchArena,
) Vp8Error!void {
    const hdr = container_mod.parseVp8Header(payload) catch |e| switch (e) {
        error.Truncated => return error.Truncated,
        error.UnsupportedVersion => return error.UnsupportedVersion,
        error.UnsupportedFrame => return error.UnsupportedFrame,
        error.DimensionZero => return error.DimensionZero,
        else => return error.InvalidHeader,
    };

    const part0_end = std.math.add(usize, 10, @as(usize, hdr.first_part_size)) catch return error.Truncated;
    if (part0_end > payload.len) return error.Truncated;
    var part0 = try BoolDecoder.init(payload[10..part0_end]);

    // Color space (1 bit) & clamping type (1 bit) — keyframe always 0, 0 in WebP.
    _ = part0.readLit(1);
    _ = part0.readLit(1);

    const seg = parseSegmentHeader(&part0);
    const fh = parseFilterHeader(&part0);

    const log2_parts: u5 = @intCast(part0.readLit(2));
    const num_parts: usize = @as(usize, 1) << log2_parts;
    const quant_mats = parseQuantMatrices(&part0, &seg);
    _ = part0.readFlag(); // refresh_entropy_probs (keyframe)

    const work_mark = arena.mark();
    defer arena.rewind(work_mark);

    const coeff_probs = try arena.create(CoeffProbs);
    parseCoeffProbs(&part0, coeff_probs);

    const use_skip_proba = part0.readFlag();
    const skip_prob: u8 = if (use_skip_proba) @intCast(part0.readLit(8)) else 0;
    try part0.checkOverflow();

    // Parse token partition slices.
    var part_decoders: [8]BoolDecoder = undefined;
    const rem = payload[part0_end..];
    const size_table_bytes = (num_parts - 1) * 3;
    if (rem.len < size_table_bytes) return error.Truncated;

    var cur_off = size_table_bytes;
    for (0..num_parts - 1) |p| {
        const sz_off = p * 3;
        const psize: usize = @as(usize, rem[sz_off]) |
            (@as(usize, rem[sz_off + 1]) << 8) |
            (@as(usize, rem[sz_off + 2]) << 16);
        if (psize > rem.len - cur_off) return error.Truncated;
        part_decoders[p] = try BoolDecoder.init(rem[cur_off .. cur_off + psize]);
        cur_off += psize;
    }
    part_decoders[num_parts - 1] = try BoolDecoder.init(rem[cur_off..]);

    // Allocate padded Y, U, V frame planes in ScratchArena.
    const mb_w: usize = (hdr.width + 15) >> 4;
    const mb_h: usize = (hdr.height + 15) >> 4;

    const y_stride: usize = mb_w * 16 + border_pad * 2 + 8;
    const y_rows: usize = mb_h * 16 + border_pad;
    const uv_stride: usize = mb_w * 8 + border_pad * 2 + 8;
    const uv_rows: usize = mb_h * 8 + border_pad;

    const y_total = std.math.mul(usize, y_stride, y_rows) catch return error.ScratchExhausted;
    const uv_total = std.math.mul(usize, uv_stride, uv_rows) catch return error.ScratchExhausted;

    const y_buf = try arena.alloc(u8, y_total);
    const u_buf = try arena.alloc(u8, uv_total);
    const v_buf = try arena.alloc(u8, uv_total);
    initPlaneBorders(y_buf, y_stride, y_rows);
    initPlaneBorders(u_buf, uv_stride, uv_rows);
    initPlaneBorders(v_buf, uv_stride, uv_rows);

    const y_origin: [*]u8 = y_buf.ptr + border_pad * y_stride + border_pad;
    const u_origin: [*]u8 = u_buf.ptr + border_pad * uv_stride + border_pad;
    const v_origin: [*]u8 = v_buf.ptr + border_pad * uv_stride + border_pad;

    // Context arrays across macroblock columns.
    const top_modes = try arena.allocZeroed(u8, mb_w * 4);
    const top_nz = try arena.allocZeroed(u16, mb_w);

    // Precompute per-(segment, is_i4x4) loop filter parameters.
    var lf_table: [tables.num_segments][2]lf.FilterParams = undefined;
    for (0..tables.num_segments) |s| {
        const base_lv: i32 = if (seg.use_segment)
            (if (seg.absolute_delta) seg.filter_strength[s] else fh.level + seg.filter_strength[s])
        else
            fh.level;
        for (0..2) |is_i4| {
            var lv = base_lv;
            if (fh.use_lf_delta) {
                lv += fh.ref_lf_delta[0];
                if (is_i4 == 1) lv += fh.mode_lf_delta[0];
            }
            lf_table[s][is_i4] = if (fh.level == 0) .{} else lf.computeFilterParams(lv, fh.sharpness);
        }
    }

    // Store per-MB filter info for post-frame loop filtering (RFC 6386 Section 15:
    // intra prediction of row mb_y must use UNFILTERED pixels from row mb_y - 1).
    const MbLfInfo = packed struct(u8) {
        segment: u2,
        is_i4x4: bool,
        has_nz: bool,
        _pad: u4 = 0,
    };
    const total_mbs = std.math.mul(usize, mb_w, mb_h) catch return error.ScratchExhausted;
    const all_lf = try arena.alloc(MbLfInfo, total_mbs);

    // Decode macroblock rows.
    for (0..mb_h) |mb_y| {
        var left_modes: [4]u8 = @splat(0);
        var left_nz: u16 = 0;
        const tok_bd = &part_decoders[mb_y & (num_parts - 1)];

        for (0..mb_w) |mb_x| {
            const mb = parseMbMode(
                &part0,
                &seg,
                use_skip_proba,
                skip_prob,
                top_modes[mb_x * 4 .. mb_x * 4 + 4],
                &left_modes,
            );
            try part0.checkOverflow();

            const qm = &quant_mats[mb.segment];
            const y_dst = y_origin + mb_y * 16 * y_stride + mb_x * 16;
            const u_dst = u_origin + mb_y * 8 * uv_stride + mb_x * 8;
            const v_dst = v_origin + mb_y * 8 * uv_stride + mb_x * 8;

            var t_nz = top_nz[mb_x];
            var l_nz = left_nz;
            var mb_has_nz = false;

            // Bit layout of nz masks (9 bits):
            // bits 0..3: Y1[0..3], bits 4..5: U[0..1], bits 6..7: V[0..1], bit 8: Y2.
            var y2_dc: [16]i16 = @splat(0);
            if (!mb.is_i4x4) {
                // 16x16 luma prediction first.
                pred.predictSquare(16, mb.y_mode, y_dst, y_stride, mb_y > 0, mb_x > 0);
                if (!mb.skip) {
                    var y2_raw: [16]i16 = @splat(0);
                    const ctx: u8 = @intCast(((t_nz >> 8) & 1) + ((l_nz >> 8) & 1));
                    const nz = decodeBlockCoeffs(tok_bd, &coeff_probs[1], ctx, qm.y2, 0, &y2_raw);
                    const bit: u16 = if (nz > 0) 1 else 0;
                    t_nz = (t_nz & ~@as(u16, 1 << 8)) | (bit << 8);
                    l_nz = (l_nz & ~@as(u16, 1 << 8)) | (bit << 8);
                    if (nz > 0) {
                        mb_has_nz = true;
                        pred.transformWht(&y2_raw, &y2_dc);
                    }
                } else {
                    t_nz &= ~@as(u16, 1 << 8);
                    l_nz &= ~@as(u16, 1 << 8);
                }
            }

            // Save macroblock top-right 4 pixels for B_PRED rightmost column (bx == 3).
            var mb_tr: [4]u8 = undefined;
            if (mb_y == 0) {
                mb_tr = @splat(127);
            } else if (mb_x + 1 < mb_w) {
                const tr_ptr = y_dst - y_stride + 16;
                @memcpy(&mb_tr, tr_ptr[0..4]);
            } else {
                const last_top = (y_dst - y_stride)[15];
                mb_tr = @splat(last_top);
            }

            // Decode and reconstruct 16 4x4 luma subblocks.
            for (0..4) |by| {
                for (0..4) |bx| {
                    const sub_dst = y_dst + by * 4 * y_stride + bx * 4;
                    if (mb.is_i4x4) {
                        var top_row: [9]u8 = undefined;
                        const top_ptr = sub_dst - y_stride;
                        top_row[0] = (top_ptr - 1)[0];
                        @memcpy(top_row[1..5], top_ptr[0..4]);
                        if (bx < 3) {
                            if (by == 0 and mb_y == 0) {
                                @memset(top_row[5..9], 127);
                            } else {
                                @memcpy(top_row[5..9], (top_ptr + 4)[0..4]);
                            }
                        } else {
                            @memcpy(top_row[5..9], &mb_tr);
                        }
                        const left_col = [4]u8{
                            (sub_dst - 1)[0],
                            (sub_dst + y_stride - 1)[0],
                            (sub_dst + 2 * y_stride - 1)[0],
                            (sub_dst + 3 * y_stride - 1)[0],
                        };
                        pred.predict4x4(mb.b_modes[by * 4 + bx], sub_dst, y_stride, &top_row, &left_col);
                    }

                    const t_mask: u16 = @as(u16, 1) << @intCast(bx);
                    const l_mask: u16 = @as(u16, 1) << @intCast(by);
                    var coeffs: [16]i16 = @splat(0);
                    var nz: usize = 0;

                    if (!mb.skip) {
                        const ctx: u8 = @intCast(((t_nz >> @intCast(bx)) & 1) + ((l_nz >> @intCast(by)) & 1));
                        if (mb.is_i4x4) {
                            nz = decodeBlockCoeffs(tok_bd, &coeff_probs[3], ctx, qm.y1, 0, &coeffs);
                        } else {
                            nz = decodeBlockCoeffs(tok_bd, &coeff_probs[0], ctx, qm.y1, 1, &coeffs);
                            coeffs[0] = y2_dc[by * 4 + bx];
                        }
                        if (nz > 0) {
                            mb_has_nz = true;
                            t_nz |= t_mask;
                            l_nz |= l_mask;
                        } else {
                            t_nz &= ~t_mask;
                            l_nz &= ~l_mask;
                        }
                    } else {
                        t_nz &= ~t_mask;
                        l_nz &= ~l_mask;
                        if (!mb.is_i4x4) coeffs[0] = y2_dc[by * 4 + bx];
                    }

                    if (nz > 1) {
                        pred.transformIdctAdd(&coeffs, sub_dst, y_stride);
                    } else if (coeffs[0] != 0) {
                        pred.transformDcAdd(coeffs[0], sub_dst, y_stride);
                    }
                }
            }

            // Chroma U and V (8x8 prediction + four 4x4 subblocks each).
            pred.predictSquare(8, mb.uv_mode, u_dst, uv_stride, mb_y > 0, mb_x > 0);
            pred.predictSquare(8, mb.uv_mode, v_dst, uv_stride, mb_y > 0, mb_x > 0);

            for (0..2) |plane_idx| {
                const base_dst = if (plane_idx == 0) u_dst else v_dst;
                const bit_base: u4 = if (plane_idx == 0) 4 else 6;
                for (0..2) |by| {
                    for (0..2) |bx| {
                        const sub_dst = base_dst + by * 4 * uv_stride + bx * 4;
                        const t_shift: u4 = bit_base + @as(u4, @intCast(bx));
                        const l_shift: u4 = bit_base + @as(u4, @intCast(by));
                        const t_mask: u16 = @as(u16, 1) << t_shift;
                        const l_mask: u16 = @as(u16, 1) << l_shift;

                        if (!mb.skip) {
                            var coeffs: [16]i16 = @splat(0);
                            const ctx: u8 = @intCast(((t_nz >> t_shift) & 1) + ((l_nz >> l_shift) & 1));
                            const nz = decodeBlockCoeffs(tok_bd, &coeff_probs[2], ctx, qm.uv, 0, &coeffs);
                            if (nz > 0) {
                                mb_has_nz = true;
                                t_nz |= t_mask;
                                l_nz |= l_mask;
                                if (nz > 1) {
                                    pred.transformIdctAdd(&coeffs, sub_dst, uv_stride);
                                } else if (coeffs[0] != 0) {
                                    pred.transformDcAdd(coeffs[0], sub_dst, uv_stride);
                                }
                            } else {
                                t_nz &= ~t_mask;
                                l_nz &= ~l_mask;
                            }
                        } else {
                            t_nz &= ~t_mask;
                            l_nz &= ~l_mask;
                        }
                    }
                }
            }

            try tok_bd.checkOverflow();
            top_nz[mb_x] = t_nz;
            left_nz = l_nz;
            all_lf[mb_y * mb_w + mb_x] = .{
                .segment = mb.segment,
                .is_i4x4 = mb.is_i4x4,
                .has_nz = mb_has_nz,
            };
        }
    }

    // Apply in-loop deblocking filter across the completed frame in raster order.
    if (fh.level > 0) {
        for (0..mb_h) |mb_y| {
            for (0..mb_w) |mb_x| {
                const info = all_lf[mb_y * mb_w + mb_x];
                const params = lf_table[info.segment][@intFromBool(info.is_i4x4)];
                const do_inner = info.is_i4x4 or info.has_nz;
                lf.filterMacroblock(
                    y_origin + mb_y * 16 * y_stride + mb_x * 16,
                    u_origin + mb_y * 8 * uv_stride + mb_x * 8,
                    v_origin + mb_y * 8 * uv_stride + mb_x * 8,
                    y_stride,
                    uv_stride,
                    mb_x,
                    mb_y,
                    fh.simple,
                    do_inner,
                    params,
                );
            }
        }
    }

    // Convert YUV420 (+ optional alpha plane) directly into caller's output region.
    yuv.writeYuvRegion(
        y_origin,
        u_origin,
        v_origin,
        y_stride,
        uv_stride,
        alpha_plane,
        hdr.width,
        hdr.height,
        reg_x,
        reg_y,
        reg_w,
        reg_h,
        out,
        out_stride,
        is_rgba,
    );
}

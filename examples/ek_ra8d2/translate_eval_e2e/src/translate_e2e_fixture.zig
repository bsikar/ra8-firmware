// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Deterministic binary fixture and mini-TPAK builders for `translate_eval_e2e`.

const std = @import("std");
const t = @import("translate_e2e_types.zig");

const k_fix_crc_init: u32 = 0xFFFFFFFF;
const k_fix_crc_poly: u32 = 0xEDB88320;
const k_fix_tvoc_magic: u32 = 0x434F5654;
const k_fix_tvoc_version: u16 = 1;
const k_fix_tvoc_header: usize = 56;
const k_fix_tvoc_rec_bytes: usize = 12;
const k_fix_tmnt_d_model: u32 = 16;
const k_fix_tmnt_d_ff: u32 = 16;
const k_fix_tmnt_max_seq: u32 = 16;
const k_fix_tmnt_slots: usize = 50;
const k_fix_tmnt_dir_bytes: usize = 84 + (50 * 24);
const k_fix_max_vocab_pieces: usize = 48;
const k_fix_max_tgt_tokens: usize = 16;
const k_fix_max_glyphs: usize = 48;
const k_fix_max_ctc_seq: usize = 96;
const k_fix_max_piece_bytes: usize = 96;

const VocabPiece = struct {
    text: [k_fix_max_piece_bytes]u8 = @splat(0),
    len: usize = 0,
    score: f32 = 0,
    kind: u8 = 0,
};

const TensorSpec = struct {
    dtype: u8 = 0,
    rows: u32 = 0,
    cols: u32 = 0,
    scale: f32 = 0,
    i8_vals: ?[*]const i8 = null,
    f32_vals: ?[*]const f32 = null,
};

const k_fix_det_scale: f32 = 0.013;
const k_fix_det_zp: i8 = -128;
const k_fix_ocr_scale: f32 = 0.030;
const k_fix_lm_scale: f32 = 0.080;

var s_embed: [k_fix_max_vocab_pieces * k_fix_tmnt_d_model]i8 = @splat(0);
var s_lm_w_i8: [k_fix_max_vocab_pieces * k_fix_tmnt_d_model]i8 = @splat(0);
var s_lm_w_f32: [k_fix_max_vocab_pieces * k_fix_tmnt_d_model]f32 = @splat(0);
var s_lm_b: [k_fix_max_vocab_pieces]f32 = @splat(0);
var s_pos: [k_fix_tmnt_max_seq * k_fix_tmnt_d_model]f32 = @splat(0);
var s_zero_i8: [k_fix_tmnt_d_model * k_fix_tmnt_d_model]i8 = @splat(0);
var s_one_ln: [k_fix_tmnt_d_model]f32 = @splat(0);
var s_zero_ln: [k_fix_tmnt_d_model]f32 = @splat(0);

fn fixWriteU16(dst: [*]u8, off: usize, val: u16) void {
    dst[off + 0] = @truncate(val);
    dst[off + 1] = @truncate(val >> 8);
}

fn fixWriteU32(dst: [*]u8, off: usize, val: u32) void {
    dst[off + 0] = @truncate(val);
    dst[off + 1] = @truncate(val >> 8);
    dst[off + 2] = @truncate(val >> 16);
    dst[off + 3] = @truncate(val >> 24);
}

fn fixWriteF32(dst: [*]u8, off: usize, val: f32) void {
    fixWriteU32(dst, off, @bitCast(val));
}

fn fixQuantizeI8(val: f32, scale: f32, zp: i8) i8 {
    if (scale == 0.0 or !std.math.isFinite(val) or !std.math.isFinite(scale)) return zp;
    const ratio_raw: f32 = val / scale;
    if (!std.math.isFinite(ratio_raw)) return if (ratio_raw > 0.0) 127 else -128;
    const ratio: f32 = std.math.clamp(ratio_raw, -256.0, 256.0);
    const rnd: i32 = if (ratio >= 0.0) @intFromFloat(ratio + 0.5) else @intFromFloat(ratio - 0.5);
    const clamped: i32 = std.math.clamp(rnd + @as(i32, zp), -128, 127);
    return @intCast(clamped);
}

pub fn translate_e2e_crc32_zero_win(
    bytes: ?[*]const u8,
    len: usize,
    zero_start: usize,
    zero_len: usize,
) callconv(.c) u32 {
    const src = bytes orelse return ~k_fix_crc_init;
    var crc: u32 = k_fix_crc_init;
    const zero_end = zero_start +| zero_len;
    for (0..len) |i| {
        const b: u8 = if (zero_len > 0 and i >= zero_start and i < zero_end) 0 else src[i];
        crc ^= @as(u32, b);
        for (0..8) |_| {
            const mask: u32 = if ((crc & 1) != 0) k_fix_crc_poly else 0;
            crc = (crc >> 1) ^ mask;
        }
    }
    return ~crc;
}

pub fn translate_e2e_crc32(bytes: ?[*]const u8, len: usize) callconv(.c) u32 {
    return translate_e2e_crc32_zero_win(bytes, len, 0, 0);
}

fn fixUtf8CharLen(lead: u8) usize {
    if ((lead & 0x80) == 0) return 1;
    if ((lead & 0xE0) == 0xC0) return 2;
    if ((lead & 0xF0) == 0xE0) return 3;
    return 4;
}

fn fixFindOrAddGlyph(
    glyphs: *[k_fix_max_glyphs][8]u8,
    glyph_lens: *[k_fix_max_glyphs]usize,
    glyph_count: *u32,
    g: []const u8,
) u32 {
    for (0..glyph_count.*) |i| {
        if (glyph_lens[i] == g.len and std.mem.eql(u8, glyphs[i][0..glyph_lens[i]], g)) {
            return @intCast(i);
        }
    }
    if (glyph_count.* >= k_fix_max_glyphs or g.len > 8) return 0xFFFFFFFF;
    const id = glyph_count.*;
    if (g.len > 0) @memcpy(glyphs[id][0..g.len], g);
    glyph_lens[id] = g.len;
    glyph_count.* = id + 1;
    return id;
}

fn fixWriteTchrHeader(
    tchr_buf: *[t.k_te2e_tchr_cap]u8,
    glyphs: *const [k_fix_max_glyphs][8]u8,
    glyph_lens: *const [k_fix_max_glyphs]usize,
    class_count: u32,
    pool_bytes: usize,
    out_tchr_len: *usize,
) t.ra8_err_t {
    if (class_count > k_fix_max_glyphs) return t.k_ra8_err_invalid_size;
    const slots = std.math.add(usize, @as(usize, class_count), 1) catch return t.k_ra8_err_invalid_size;
    const offsets_bytes = std.math.mul(usize, slots, 4) catch return t.k_ra8_err_invalid_size;
    const pool_off = std.math.add(usize, t.k_ra8_translate_ctc_header_bytes, offsets_bytes) catch return t.k_ra8_err_invalid_size;
    const total = std.math.add(usize, pool_off, pool_bytes) catch return t.k_ra8_err_invalid_size;
    if (total > t.k_te2e_tchr_cap) return t.k_ra8_err_invalid_size;

    @memset(tchr_buf[0..total], 0);
    var cursor: usize = 0;
    for (0..class_count) |gi| {
        if (glyph_lens[gi] > 0) {
            @memcpy(tchr_buf[pool_off + cursor ..][0..glyph_lens[gi]], glyphs[gi][0..glyph_lens[gi]]);
        }
        cursor += glyph_lens[gi];
        fixWriteU32(tchr_buf, t.k_ra8_translate_ctc_header_bytes + ((gi + 1) * 4), @intCast(cursor));
    }
    fixWriteU32(tchr_buf, 0, t.k_ra8_translate_ctc_magic);
    fixWriteU16(tchr_buf, 4, t.k_ra8_translate_ctc_version);
    fixWriteU32(tchr_buf, 8, @intCast(total));
    tchr_buf[16] = t.k_ra8_translate_ocr_japanese;
    fixWriteU32(tchr_buf, 20, class_count);
    fixWriteU32(tchr_buf, 28, t.k_ra8_translate_ctc_index_none);
    fixWriteU32(tchr_buf, 32, @intCast(pool_bytes));
    fixWriteU32(tchr_buf, 12, translate_e2e_crc32(tchr_buf, total));
    out_tchr_len.* = total;
    return t.k_ra8_ok;
}

fn fixBuildOcr(src_utf8: []const u8, out_b: *t.translate_e2e_bubble_pack_t) t.ra8_err_t {
    var glyphs: [k_fix_max_glyphs][8]u8 = @splat(@splat(0));
    var glyph_lens: [k_fix_max_glyphs]usize = @splat(0);
    var class_count: u32 = 1;
    var seq: [k_fix_max_ctc_seq]u32 = @splat(0);
    var seq_len: usize = 0;
    var pos: usize = 0;
    var prev_cls: u32 = 0xFFFFFFFF;

    while (pos < src_utf8.len) {
        const clen = @min(fixUtf8CharLen(src_utf8[pos]), src_utf8.len - pos);
        const cls = fixFindOrAddGlyph(&glyphs, &glyph_lens, &class_count, src_utf8[pos .. pos + clen]);
        if (cls == 0xFFFFFFFF or seq_len + 2 > k_fix_max_ctc_seq) return t.k_ra8_err_invalid_size;
        if (seq_len > 0 and cls == prev_cls) {
            seq[seq_len] = 0;
            seq_len += 1;
        }
        seq[seq_len] = cls;
        seq_len += 1;
        prev_cls = cls;
        pos += clen;
    }

    var pool_bytes: usize = 0;
    for (0..class_count) |gi| pool_bytes += glyph_lens[gi];

    const err = fixWriteTchrHeader(&out_b.tchr_buf, &glyphs, &glyph_lens, class_count, pool_bytes, &out_b.tchr_len);
    if (err != t.k_ra8_ok) return err;

    const total_logits = seq_len * @as(usize, class_count);
    if (total_logits > t.k_te2e_logits_cap) return t.k_ra8_err_invalid_size;

    const lo_q = fixQuantizeI8(-1.0, k_fix_ocr_scale, 0);
    const hi_q = fixQuantizeI8(0.504, k_fix_ocr_scale, 0);
    @memset(out_b.logits_i8[0..total_logits], lo_q);
    for (0..seq_len) |ti| {
        out_b.logits_i8[(ti * @as(usize, class_count)) + seq[ti]] = hi_q;
    }
    out_b.logits_len = total_logits;
    out_b.time_steps = @intCast(seq_len);
    out_b.ocr_scale = k_fix_ocr_scale;
    out_b.ocr_zp = 0;
    return t.k_ra8_ok;
}

fn fixAppendSpEscaped(buf: *[k_fix_max_piece_bytes]u8, io_len: *usize, raw: []const u8) bool {
    const k_sp_space = "\xE2\x96\x81";
    var pos = io_len.*;
    for (raw) |ch| {
        if (ch == ' ') {
            if (pos + 3 >= k_fix_max_piece_bytes) return false;
            @memcpy(buf[pos .. pos + 3], k_sp_space);
            pos += 3;
        } else {
            if (pos + 1 >= k_fix_max_piece_bytes) return false;
            buf[pos] = ch;
            pos += 1;
        }
    }
    buf[pos] = 0;
    io_len.* = pos;
    return true;
}

fn fixAddPiece(pieces: *[k_fix_max_vocab_pieces]VocabPiece, count: *u32, text: []const u8, score: f32, kind: u8) u32 {
    for (0..count.*) |i| {
        if (pieces[i].len == text.len and std.mem.eql(u8, pieces[i].text[0..pieces[i].len], text)) {
            return @intCast(i);
        }
    }
    if (count.* >= k_fix_max_vocab_pieces or text.len >= k_fix_max_piece_bytes) return 0xFFFFFFFF;
    const id = count.*;
    @memcpy(pieces[id].text[0..text.len], text);
    pieces[id].text[text.len] = 0;
    pieces[id].len = text.len;
    pieces[id].score = score;
    pieces[id].kind = kind;
    count.* = id + 1;
    return id;
}

fn fixAddPrefixedPiece(pieces: *[k_fix_max_vocab_pieces]VocabPiece, count: *u32, raw: []const u8, score: f32) u32 {
    var buf: [k_fix_max_piece_bytes]u8 = @splat(0);
    @memcpy(buf[0..3], "\xE2\x96\x81");
    var blen: usize = 3;
    if (!fixAppendSpEscaped(&buf, &blen, raw)) return 0xFFFFFFFF;
    return fixAddPiece(pieces, count, buf[0..blen], score, t.k_ra8_translate_tok_piece_normal);
}

fn fixPieceLessThan(a: *const VocabPiece, ia: u32, b: *const VocabPiece, ib: u32) bool {
    const order = std.mem.order(u8, a.text[0..a.len], b.text[0..b.len]);
    if (order != .eq) return order == .lt;
    return ia < ib;
}

fn fixSerializeTvoc(
    pieces: *const [k_fix_max_vocab_pieces]VocabPiece,
    count: u32,
    out: *[t.k_te2e_tvoc_cap]u8,
    out_len: *usize,
) t.ra8_err_t {
    if (count > k_fix_max_vocab_pieces) return t.k_ra8_err_invalid_size;
    const table_off = k_fix_tvoc_header;
    const table_bytes = std.math.mul(usize, @as(usize, count), k_fix_tvoc_rec_bytes) catch return t.k_ra8_err_invalid_size;
    const sorted_off = std.math.add(usize, table_off, table_bytes) catch return t.k_ra8_err_invalid_size;
    const sorted_bytes = std.math.mul(usize, @as(usize, count), 4) catch return t.k_ra8_err_invalid_size;
    const pool_off = std.math.add(usize, sorted_off, sorted_bytes) catch return t.k_ra8_err_invalid_size;
    var pool_len: usize = 0;
    for (0..count) |i| {
        pool_len = std.math.add(usize, pool_len, pieces[i].len) catch return t.k_ra8_err_invalid_size;
    }
    const total = std.math.add(usize, pool_off, pool_len) catch return t.k_ra8_err_invalid_size;
    if (total > t.k_te2e_tvoc_cap) return t.k_ra8_err_invalid_size;

    @memset(out[0..total], 0);
    var min_score: f32 = -10.0;
    var saw = false;
    var cursor: usize = 0;
    for (0..count) |i| {
        if (pieces[i].kind == t.k_ra8_translate_tok_piece_normal and (!saw or pieces[i].score < min_score)) {
            min_score = pieces[i].score;
            saw = true;
        }
        const rec = table_off + (i * k_fix_tvoc_rec_bytes);
        fixWriteU32(out, rec + 0, @intCast(cursor));
        fixWriteU16(out, rec + 4, @intCast(pieces[i].len));
        out[rec + 6] = pieces[i].kind;
        fixWriteF32(out, rec + 8, pieces[i].score);
        @memcpy(out[pool_off + cursor ..][0..pieces[i].len], pieces[i].text[0..pieces[i].len]);
        cursor += pieces[i].len;
    }

    var sorted: [k_fix_max_vocab_pieces]u32 = @splat(0);
    for (0..count) |i| sorted[i] = @intCast(i);
    for (1..count) |i| {
        const key = sorted[i];
        var j = i;
        while (j > 0 and fixPieceLessThan(&pieces[key], key, &pieces[sorted[j - 1]], sorted[j - 1])) : (j -= 1) {
            sorted[j] = sorted[j - 1];
        }
        sorted[j] = key;
    }
    for (0..count) |i| fixWriteU32(out, sorted_off + (i * 4), sorted[i]);

    const flags: u8 = t.k_ra8_translate_tok_flag_add_dummy_prefix |
        t.k_ra8_translate_tok_flag_remove_extra_ws |
        t.k_ra8_translate_tok_flag_escape_ws;
    fixWriteU32(out, 0, k_fix_tvoc_magic);
    fixWriteU16(out, 4, k_fix_tvoc_version);
    out[6] = t.k_ra8_translate_tok_unigram;
    out[7] = flags;
    fixWriteU32(out, 8, @intCast(total));
    fixWriteU32(out, 16, count);
    fixWriteU32(out, 24, 1);
    fixWriteU32(out, 28, 2);
    fixWriteU32(out, 32, t.k_ra8_translate_tok_id_none);
    fixWriteF32(out, 36, min_score);
    fixWriteU32(out, 40, @intCast(table_off));
    fixWriteU32(out, 44, @intCast(sorted_off));
    fixWriteU32(out, 48, @intCast(pool_off));
    fixWriteU32(out, 12, translate_e2e_crc32(out, total));
    out_len.* = total;
    return t.k_ra8_ok;
}

fn fixWalshSign(row: u32, col: u32) f32 {
    return if ((@popCount(row & col) & 1) == 0) 1.0 else -1.0;
}

fn fixInitTmntSlots(
    specs: *[k_fix_tmnt_slots]TensorSpec,
    vocab_size: u32,
    embed_i8: [*]const i8,
    pos_f32: [*]const f32,
    lm_w_i8: [*]const i8,
    lm_b_f32: [*]const f32,
    zero_i8: [*]const i8,
    one_ln: [*]const f32,
    zero_ln: [*]const f32,
) void {
    specs.* = @splat(.{});
    specs[0] = .{ .dtype = t.k_ra8_translate_marian_dtype_i8, .rows = vocab_size, .cols = k_fix_tmnt_d_model, .scale = 0.05, .i8_vals = embed_i8 };
    specs[1] = .{ .dtype = t.k_ra8_translate_marian_dtype_f32, .rows = k_fix_tmnt_max_seq, .cols = k_fix_tmnt_d_model, .scale = 1.0, .f32_vals = pos_f32 };
    specs[2] = .{ .dtype = t.k_ra8_translate_marian_dtype_i8, .rows = vocab_size, .cols = k_fix_tmnt_d_model, .scale = k_fix_lm_scale, .i8_vals = lm_w_i8 };
    specs[3] = .{ .dtype = t.k_ra8_translate_marian_dtype_f32, .rows = vocab_size, .cols = 1, .scale = 1.0, .f32_vals = lm_b_f32 };
    for (0..4) |p| {
        specs[8 + (p * 2)] = .{ .dtype = t.k_ra8_translate_marian_dtype_i8, .rows = k_fix_tmnt_d_model, .cols = k_fix_tmnt_d_model, .scale = 0.02, .i8_vals = zero_i8 };
    }
    specs[16] = .{ .dtype = t.k_ra8_translate_marian_dtype_f32, .rows = k_fix_tmnt_d_model, .cols = 1, .scale = 1.0, .f32_vals = one_ln };
    specs[17] = .{ .dtype = t.k_ra8_translate_marian_dtype_f32, .rows = k_fix_tmnt_d_model, .cols = 1, .scale = 1.0, .f32_vals = zero_ln };
    specs[18] = .{ .dtype = t.k_ra8_translate_marian_dtype_i8, .rows = k_fix_tmnt_d_ff, .cols = k_fix_tmnt_d_model, .scale = 0.02, .i8_vals = zero_i8 };
    specs[20] = .{ .dtype = t.k_ra8_translate_marian_dtype_i8, .rows = k_fix_tmnt_d_model, .cols = k_fix_tmnt_d_ff, .scale = 0.02, .i8_vals = zero_i8 };
    specs[22] = specs[16];
    specs[23] = specs[17];
    for (0..2) |blk| {
        const base_slot = 24 + (blk * 10);
        for (0..4) |p| specs[base_slot + (p * 2)] = specs[8];
        specs[base_slot + 8] = specs[16];
        specs[base_slot + 9] = specs[17];
    }
    specs[44] = specs[18];
    specs[46] = specs[20];
    specs[48] = specs[16];
    specs[49] = specs[17];
}

fn fixSerializeTmnt(
    specs: *const [k_fix_tmnt_slots]TensorSpec,
    vocab_size: u32,
    out: *[t.k_te2e_tmnt_cap]u8,
    out_len: *usize,
) t.ra8_err_t {
    const weights_at = (k_fix_tmnt_dir_bytes + 3) & ~@as(usize, 3);
    var total = weights_at;
    for (specs) |sp| {
        if (sp.dtype == t.k_ra8_translate_marian_dtype_none) continue;
        total = (std.math.add(usize, total, 3) catch return t.k_ra8_err_invalid_size) & ~@as(usize, 3);
        const eb: usize = if (sp.dtype == t.k_ra8_translate_marian_dtype_i8) 1 else 4;
        const elems = std.math.mul(usize, @as(usize, sp.rows), @as(usize, sp.cols)) catch return t.k_ra8_err_invalid_size;
        const nbytes = std.math.mul(usize, elems, eb) catch return t.k_ra8_err_invalid_size;
        total = std.math.add(usize, total, nbytes) catch return t.k_ra8_err_invalid_size;
    }
    total = (std.math.add(usize, total, 3) catch return t.k_ra8_err_invalid_size) & ~@as(usize, 3);
    if (total > t.k_te2e_tmnt_cap) return t.k_ra8_err_invalid_size;

    @memset(out[0..total], 0);
    var cursor = weights_at;
    for (specs, 0..) |sp, s| {
        const doff = t.k_ra8_translate_marian_header_bytes + (s * t.k_ra8_translate_marian_tensor_desc_bytes);
        if (sp.dtype == t.k_ra8_translate_marian_dtype_none) {
            fixWriteF32(out, doff + 16, 1.0);
            continue;
        }
        cursor = (cursor + 3) & ~@as(usize, 3);
        const elems = @as(usize, sp.rows) * @as(usize, sp.cols);
        const eb: usize = if (sp.dtype == t.k_ra8_translate_marian_dtype_i8) 1 else 4;
        const nbytes = elems * eb;
        if (cursor > total or nbytes > total - cursor) return t.k_ra8_err_invalid_size;
        if (sp.dtype == t.k_ra8_translate_marian_dtype_i8) {
            const vals = sp.i8_vals orelse return t.k_ra8_err_null_ptr;
            for (0..elems) |k| out[cursor + k] = @bitCast(vals[k]);
        } else {
            const vals = sp.f32_vals orelse return t.k_ra8_err_null_ptr;
            for (0..elems) |k| fixWriteF32(out, cursor + (k * 4), vals[k]);
        }
        fixWriteU32(out, doff + 0, @intCast(cursor));
        fixWriteU32(out, doff + 4, @intCast(nbytes));
        fixWriteU32(out, doff + 8, sp.rows);
        fixWriteU32(out, doff + 12, sp.cols);
        fixWriteF32(out, doff + 16, sp.scale);
        out[doff + 20] = sp.dtype;
        cursor += nbytes;
    }
    fixWriteU32(out, 0, t.k_ra8_translate_marian_magic);
    fixWriteU16(out, 4, t.k_ra8_translate_marian_version);
    fixWriteU16(out, 6, t.k_ra8_translate_marian_flag_pre_norm);
    fixWriteU32(out, 8, @intCast(total));
    out[20] = t.k_ra8_translate_nmt_ja_en;
    out[21] = 2;
    out[22] = 1;
    out[23] = 1;
    fixWriteU16(out, 24, @intCast(k_fix_tmnt_d_model));
    fixWriteU16(out, 26, @intCast(k_fix_tmnt_d_ff));
    fixWriteU16(out, 28, @intCast(k_fix_tmnt_max_seq));
    fixWriteU32(out, 32, vocab_size);
    fixWriteU32(out, 40, 1);
    fixWriteU32(out, 44, 2);
    fixWriteU32(out, 48, 3);
    fixWriteF32(out, 52, 1e-5);
    fixWriteU32(out, 72, @intCast(k_fix_tmnt_slots));
    fixWriteU32(out, 76, @intCast(weights_at));
    fixWriteU32(out, 80, @intCast(total - weights_at));
    fixWriteU32(out, 16, translate_e2e_crc32(out[weights_at..].ptr, total - weights_at));
    fixWriteU32(out, 12, translate_e2e_crc32_zero_win(out, k_fix_tmnt_dir_bytes, 12, 4));
    out_len.* = total;
    return t.k_ra8_ok;
}

fn fixBuildNmt(src_for_nmt: []const u8, eng_utf8: []const u8, out_b: *t.translate_e2e_bubble_pack_t) t.ra8_err_t {
    var pieces: [k_fix_max_vocab_pieces]VocabPiece = @splat(.{});
    var vcount: u32 = 0;
    _ = fixAddPiece(&pieces, &vcount, "<unk>", 0.0, t.k_ra8_translate_tok_piece_unknown);
    _ = fixAddPiece(&pieces, &vcount, "<s>", 0.0, t.k_ra8_translate_tok_piece_control);
    _ = fixAddPiece(&pieces, &vcount, "</s>", 0.0, t.k_ra8_translate_tok_piece_control);
    _ = fixAddPiece(&pieces, &vcount, "\xE2\x96\x81", -2.0, t.k_ra8_translate_tok_piece_normal);
    if (fixAddPrefixedPiece(&pieces, &vcount, src_for_nmt, -0.1) == 0xFFFFFFFF) {
        return t.k_ra8_err_invalid_size;
    }

    var tgt_ids: [k_fix_max_tgt_tokens]u32 = @splat(0);
    var tgt_n: usize = 0;
    var p: usize = 0;
    while (p < eng_utf8.len) {
        while (p < eng_utf8.len and eng_utf8[p] == ' ') p += 1;
        const start = p;
        while (p < eng_utf8.len and eng_utf8[p] != ' ') p += 1;
        if (p > start and tgt_n + 1 < k_fix_max_tgt_tokens) {
            const tid = fixAddPrefixedPiece(&pieces, &vcount, eng_utf8[start..p], -0.5);
            if (tid == 0xFFFFFFFF) return t.k_ra8_err_invalid_size;
            tgt_ids[tgt_n] = tid;
            tgt_n += 1;
        }
    }
    tgt_ids[tgt_n] = 2;
    tgt_n += 1;

    const err = fixSerializeTvoc(&pieces, vcount, &out_b.tvoc_buf, &out_b.tvoc_len);
    if (err != t.k_ra8_ok) return err;

    @memset(&s_embed, 0);
    @memset(&s_lm_w_f32, 0);
    @memset(&s_zero_i8, 0);
    for (0..vcount) |i| s_lm_b[i] = -2.0;
    for (0..k_fix_tmnt_max_seq) |pos| {
        for (0..k_fix_tmnt_d_model) |col| {
            s_pos[(pos * k_fix_tmnt_d_model) + col] = if (pos < 15) 0.25 * fixWalshSign(@intCast(pos + 1), @intCast(col)) else 0.0;
        }
    }
    for (0..k_fix_tmnt_d_model) |col| {
        s_one_ln[col] = 1.0;
        s_zero_ln[col] = 0.0;
    }
    for (0..tgt_n) |step| {
        const tok = tgt_ids[step];
        for (0..k_fix_tmnt_d_model) |col| {
            s_lm_w_f32[(tok * k_fix_tmnt_d_model) + col] += 0.25 * fixWalshSign(@intCast(step + 1), @intCast(col));
        }
        s_lm_b[tok] = 0.0;
    }
    for (0..(@as(usize, vcount) * k_fix_tmnt_d_model)) |i| {
        s_lm_w_i8[i] = fixQuantizeI8(s_lm_w_f32[i], k_fix_lm_scale, 0);
    }

    var specs: [k_fix_tmnt_slots]TensorSpec = undefined;
    fixInitTmntSlots(&specs, vcount, &s_embed, &s_pos, &s_lm_w_i8, &s_lm_b, &s_zero_i8, &s_one_ln, &s_zero_ln);
    return fixSerializeTmnt(&specs, vcount, &out_b.tmnt_buf, &out_b.tmnt_len);
}

fn fixFillDetRect(
    map: *[t.k_te2e_det_map_cap]i8,
    mw: u16,
    mh: u16,
    rx: u16,
    ry: u16,
    rw: u16,
    rh: u16,
    prob: f32,
) void {
    const qv = fixQuantizeI8(prob, k_fix_det_scale, k_fix_det_zp);
    const x_end: u16 = @intCast(@min(@as(u32, rx) + rw, @as(u32, mw)));
    const y_end: u16 = @intCast(@min(@as(u32, ry) + rh, @as(u32, mh)));
    for (ry..y_end) |y| {
        for (rx..x_end) |x| {
            map[(y * @as(usize, mw)) + x] = qv;
        }
    }
}

fn fixInitDetPage(
    pg: *t.translate_e2e_page_pack_t,
    mw: u16,
    mh: u16,
    pw: u16,
    ph: u16,
    first: u8,
    bcnt: u8,
) void {
    pg.page_w = pw;
    pg.page_h = ph;
    pg.map_w = mw;
    pg.map_h = mh;
    pg.det_elems = @as(usize, mw) * @as(usize, mh);
    pg.det_scale = k_fix_det_scale;
    pg.det_zp = k_fix_det_zp;
    pg.first_bubble = first;
    pg.bubble_count = bcnt;
    const bg = fixQuantizeI8(0.01, k_fix_det_scale, k_fix_det_zp);
    @memset(pg.det_map[0..pg.det_elems], bg);
}

const k_fix_src: [t.k_te2e_fixture_bubbles][:0]const u8 = .{
    "\xE3\x82\xBF\xE3\x83\x8A\xE3\x82\xAB\xE3\x81\x95\xE3\x82\x93 \xE5\xBE\x85\xE3\x81\xA3\xE3\x81\xA6!",
    "\xE8\xB5\xB0\xE3\x82\x8D\xE3\x81\x86!",
    "\xE3\x82\xBF\xE3\x83\x8A\xE3\x82\xAB\xE3\x81\x95\xE3\x82\x93",
};
const k_fix_masked: [t.k_te2e_fixture_bubbles][:0]const u8 = .{
    "__G00__ \xE5\xBE\x85\xE3\x81\xA3\xE3\x81\xA6!",
    "\xE8\xB5\xB0\xE3\x82\x8D\xE3\x81\x86!",
    "__G00__",
};
const k_fix_eng: [t.k_te2e_fixture_bubbles][:0]const u8 = .{
    "__G00__, wait for me!",
    "Run now!",
    "__G00__!",
};

pub fn translate_e2e_populate_chapter_fixtures(arena_opt: ?*t.translate_e2e_arena_t) callconv(.c) t.ra8_err_t {
    const arena = arena_opt orelse return t.k_ra8_err_null_ptr;
    fixInitDetPage(&arena.pages[0], 64, 96, 640, 960, 0, 2);
    fixFillDetRect(&arena.pages[0].det_map, 64, 96, 44, 8, 6, 24, 0.92);
    fixFillDetRect(&arena.pages[0].det_map, 64, 96, 51, 10, 2, 12, 0.89);
    fixFillDetRect(&arena.pages[0].det_map, 64, 96, 8, 48, 18, 14, 0.88);
    fixInitDetPage(&arena.pages[1], 64, 96, 640, 960, 2, 1);
    fixFillDetRect(&arena.pages[1].det_map, 64, 96, 20, 20, 20, 12, 0.91);
    for (0..t.k_te2e_fixture_bubbles) |i| {
        arena.bubbles[i].src_utf8 = k_fix_src[i].ptr;
        arena.bubbles[i].masked_src_utf8 = k_fix_masked[i].ptr;
        arena.bubbles[i].eng_utf8 = k_fix_eng[i].ptr;
        var err = fixBuildOcr(k_fix_src[i], &arena.bubbles[i]);
        if (err != t.k_ra8_ok) return err;
        err = fixBuildNmt(k_fix_masked[i], k_fix_eng[i], &arena.bubbles[i]);
        if (err != t.k_ra8_ok) return err;
    }
    return t.k_ra8_ok;
}

pub export fn translate_e2e_build_mini_tpak(
    pg_opt: ?*t.translate_e2e_page_pack_t,
    bp_opt: ?*t.translate_e2e_bubble_pack_t,
    out_opt: ?[*]u8,
    out_cap: usize,
    out_len_opt: ?*usize,
) callconv(.c) t.ra8_err_t {
    const pg = pg_opt orelse return t.k_ra8_err_null_ptr;
    const bp = bp_opt orelse return t.k_ra8_err_null_ptr;
    const out_buf = out_opt orelse return t.k_ra8_err_null_ptr;
    const out_len = out_len_opt orelse return t.k_ra8_err_null_ptr;

    const k_pid = "ja_mini_01";
    const k_src = "\xE4\xBB\x8A\xE6\x97\xA5\xE3\x81\xAF\xE9\x9B\xA8\xE3\x81\xA7\xE3\x81\x99";
    const k_eng = "Today it is raining.";

    pg.* = .{};
    bp.* = .{};
    fixInitDetPage(pg, 64, 96, 640, 960, 0, 1);
    fixFillDetRect(&pg.det_map, 64, 96, 44, 8, 6, 24, 0.92);
    fixFillDetRect(&pg.det_map, 64, 96, 51, 10, 2, 12, 0.89);

    var err = fixBuildOcr(k_src, bp);
    if (err != t.k_ra8_ok) return err;
    err = fixBuildNmt(k_src, k_eng, bp);
    if (err != t.k_ra8_ok) return err;

    const poff = t.k_te2e_tpak_header_bytes;
    const boff = poff + t.k_te2e_tpak_page_bytes;
    var cursor = (boff + t.k_te2e_tpak_bubble_bytes + 3) & ~@as(usize, 3);
    const det_off = cursor;
    cursor = (cursor + pg.det_elems + 3) & ~@as(usize, 3);
    const tchr_off = cursor;
    cursor = (cursor + bp.tchr_len + 3) & ~@as(usize, 3);
    const log_off = cursor;
    cursor = (cursor + bp.logits_len + 3) & ~@as(usize, 3);
    const tvoc_off = cursor;
    cursor = (cursor + bp.tvoc_len + 3) & ~@as(usize, 3);
    const tmnt_off = cursor;
    cursor = (cursor + bp.tmnt_len + 3) & ~@as(usize, 3);
    if (cursor > out_cap) return t.k_ra8_err_invalid_size;

    @memset(out_buf[0..cursor], 0);
    fixWriteU32(out_buf, 0, t.k_te2e_tpak_magic);
    fixWriteU32(out_buf, 4, t.k_te2e_tpak_version);
    fixWriteU32(out_buf, 8, 1);
    fixWriteU32(out_buf, 12, @intCast(cursor));
    fixWriteU32(out_buf, poff + 0, @intCast(k_pid.len));
    @memcpy(out_buf[poff + 4 ..][0..k_pid.len], k_pid);
    fixWriteU16(out_buf, poff + 36, pg.page_w);
    fixWriteU16(out_buf, poff + 38, pg.page_h);
    fixWriteU16(out_buf, poff + 40, pg.map_w);
    fixWriteU16(out_buf, poff + 42, pg.map_h);
    out_buf[poff + 44] = t.k_ra8_translate_lang_japanese;
    out_buf[poff + 45] = t.k_ra8_translate_det_order_manga_rtl;
    out_buf[poff + 46] = @bitCast(pg.det_zp);
    fixWriteU16(out_buf, poff + 48, 1);
    fixWriteU32(out_buf, poff + 52, @intCast(det_off));
    fixWriteF32(out_buf, poff + 56, pg.det_scale);

    fixWriteU32(out_buf, boff + 0, @intCast(tchr_off));
    fixWriteU32(out_buf, boff + 4, @intCast(bp.tchr_len));
    fixWriteU32(out_buf, boff + 8, @intCast(log_off));
    fixWriteU32(out_buf, boff + 12, @intCast(bp.logits_len));
    fixWriteU32(out_buf, boff + 16, bp.time_steps);
    fixWriteF32(out_buf, boff + 20, bp.ocr_scale);
    fixWriteU32(out_buf, boff + 24, @intCast(tvoc_off));
    fixWriteU32(out_buf, boff + 28, @intCast(bp.tvoc_len));
    fixWriteU32(out_buf, boff + 32, @intCast(tmnt_off));
    fixWriteU32(out_buf, boff + 36, @intCast(bp.tmnt_len));
    out_buf[boff + 40] = @bitCast(bp.ocr_zp);
    out_buf[boff + 41] = t.k_ra8_translate_ocr_japanese;

    for (0..pg.det_elems) |i| out_buf[det_off + i] = @bitCast(pg.det_map[i]);
    @memcpy(out_buf[tchr_off..][0..bp.tchr_len], bp.tchr_buf[0..bp.tchr_len]);
    for (0..bp.logits_len) |i| out_buf[log_off + i] = @bitCast(bp.logits_i8[i]);
    @memcpy(out_buf[tvoc_off..][0..bp.tvoc_len], bp.tvoc_buf[0..bp.tvoc_len]);
    @memcpy(out_buf[tmnt_off..][0..bp.tmnt_len], bp.tmnt_buf[0..bp.tmnt_len]);
    fixWriteU32(out_buf, 16, translate_e2e_crc32_zero_win(out_buf, cursor, 16, 4));
    out_len.* = cursor;
    return t.k_ra8_ok;
}

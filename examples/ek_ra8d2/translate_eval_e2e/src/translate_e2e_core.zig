// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Freestanding core E2E runner for `fw_translate` chapter jobs and `TPAK` packs.

const std = @import("std");
const t = @import("translate_e2e_types.zig");
const fixture = @import("translate_e2e_fixture.zig");
const gfx = @import("fw_gfx");
const translate = @import("fw_translate");

const k_core_max_marian_seq: usize = 16;
const k_core_max_enc_ids: usize = 32;
const k_core_max_text_bytes: usize = 512;
const k_core_max_steps: u32 = 32;

const GfxFont = opaque {};
extern const fw_gfx_font_8x16: GfxFont;
const fw_gfx_text_size = gfx.abi.fw_gfx_text_size;
extern fn fw_translate_det_work_bytes(map_width: u16, max_components: u16, out_work_bytes: *usize) callconv(.c) t.ra8_err_t;
extern fn fw_translate_det_post_i8(
    text_map: [*]const i8,
    text_elem_count: usize,
    text_scale: f32,
    text_zp: i8,
    bubble_map: ?[*]const i8,
    bubble_elem_count: usize,
    bubble_scale: f32,
    bubble_zp: i8,
    cfg: *const t.fw_translate_det_cfg_t,
    work_buf: [*]u8,
    work_cap: usize,
    out_lines: [*]t.fw_translate_det_line_t,
    line_cap: usize,
    out_bubbles: [*]t.fw_translate_det_bubble_t,
    bubble_cap: usize,
    out_summary: *t.fw_translate_det_summary_t,
) callconv(.c) t.ra8_err_t;
extern fn fw_translate_ctc_charset_open(tchr_buf: [*]const u8, tchr_len: usize, out_header: *t.fw_translate_ctc_charset_header_t) callconv(.c) t.ra8_err_t;
extern fn fw_translate_ctc_decode_i8(
    tchr_buf: [*]const u8,
    tchr_len: usize,
    logits_i8: [*]const i8,
    logit_elem_count: usize,
    quant_scale: f32,
    zero_point: i8,
    cfg: *const t.fw_translate_ctc_decode_cfg_t,
    out_utf8: [*]u8,
    out_cap: usize,
    out_result: *t.fw_translate_ctc_result_t,
) callconv(.c) t.ra8_err_t;
extern fn fw_translate_tok_open(tvoc_buf: [*]const u8, tvoc_len: usize, out_header: *t.fw_translate_vocab_header_t) callconv(.c) t.ra8_err_t;
extern fn fw_translate_tok_work_bytes(text_len: usize, model_type: u8, out_work_bytes: *usize) callconv(.c) t.ra8_err_t;
extern fn fw_translate_tok_encode(
    tvoc_buf: [*]const u8,
    tvoc_len: usize,
    text_utf8: [*]const u8,
    text_len: usize,
    enc_flags: u8,
    work_buf: [*]u8,
    work_cap: usize,
    out_ids: [*]u32,
    id_cap: usize,
    out_id_count: *usize,
) callconv(.c) t.ra8_err_t;
extern fn fw_translate_tok_decode(
    tvoc_buf: [*]const u8,
    tvoc_len: usize,
    ids: [*]const u32,
    id_count: usize,
    out_utf8: [*]u8,
    out_cap: usize,
    out_len: *usize,
) callconv(.c) t.ra8_err_t;
extern fn fw_translate_marian_open(tmnt_buf: [*]const u8, tmnt_len: usize, open_flags: u8, out_header: *t.fw_translate_marian_header_t) callconv(.c) t.ra8_err_t;
extern fn fw_translate_marian_work_bytes(tmnt_buf: [*]const u8, tmnt_len: usize, max_src_len: u16, max_tgt_len: u16, out_work_bytes: *usize) callconv(.c) t.ra8_err_t;
extern fn fw_translate_marian_greedy_decode(
    tmnt_buf: [*]const u8,
    tmnt_len: usize,
    src_ids: [*]const u32,
    src_len: usize,
    max_tgt_len: u16,
    work_buf: [*]u8,
    work_cap: usize,
    out_tgt_ids: [*]u32,
    tgt_cap: usize,
    out_stats: *t.fw_translate_marian_stats_t,
) callconv(.c) t.ra8_err_t;
extern fn fw_translate_sidecar_open(bytes: [*]const u8, len: usize, out_header: *t.fw_translate_sidecar_header_t) callconv(.c) t.ra8_err_t;
extern fn fw_translate_sidecar_english_text(bytes: [*]const u8, len: usize, bubble_index: u32, out_ptr: *?[*]const u8, out_len: *u32) callconv(.c) t.ra8_err_t;
const fw_translate_job_work_bytes = translate.abi.fw_translate_job_work_bytes;
extern fn fw_translate_job_init(work_buf: [*]u8, work_cap: usize, policy: *const t.fw_translate_job_policy_t) callconv(.c) t.ra8_err_t;
extern fn fw_translate_job_enqueue(work_buf: [*]u8, work_cap: usize, chapter: *const t.fw_translate_job_chapter_t) callconv(.c) t.ra8_err_t;
extern fn fw_translate_job_restore_checkpoint(work_buf: [*]u8, work_cap: usize, ckpt_bytes: [*]const u8, ckpt_len: usize) callconv(.c) t.ra8_err_t;
extern fn fw_translate_job_step(work_buf: [*]u8, work_cap: usize, env: *const t.fw_translate_job_env_t, hooks: *const t.fw_translate_job_hooks_t, out_status: *t.fw_translate_job_status_t) callconv(.c) t.ra8_err_t;

fn coreReadU16(src: [*]const u8, off: usize) u16 {
    return @as(u16, src[off]) | (@as(u16, src[off + 1]) << 8);
}

fn coreReadU32(src: [*]const u8, off: usize) u32 {
    return @as(u32, src[off]) |
        (@as(u32, src[off + 1]) << 8) |
        (@as(u32, src[off + 2]) << 16) |
        (@as(u32, src[off + 3]) << 24);
}

fn coreReadF32(src: [*]const u8, off: usize) f32 {
    return @bitCast(coreReadU32(src, off));
}

fn coreSpanOk(off: usize, len: usize, total: usize) bool {
    return off <= total and len <= (total - off);
}

fn coreEmitStr(emit_fn: *const fn (?*anyopaque, ?[*]const u8, usize) callconv(.c) void, ctx: ?*anyopaque, s: []const u8) void {
    emit_fn(ctx, s.ptr, s.len);
}

fn coreEmitU64(emit_fn: *const fn (?*anyopaque, ?[*]const u8, usize) callconv(.c) void, ctx: ?*anyopaque, val_in: u64) void {
    var buf: [24]u8 = undefined;
    var pos: usize = buf.len;
    var val = val_in;
    if (val == 0) {
        emit_fn(ctx, "0", 1);
        return;
    }
    while (val > 0) {
        pos -= 1;
        buf[pos] = '0' + @as(u8, @intCast(val % 10));
        val /= 10;
    }
    emit_fn(ctx, buf[pos..].ptr, buf.len - pos);
}

fn coreEmitJsonStr(emit_fn: *const fn (?*anyopaque, ?[*]const u8, usize) callconv(.c) void, ctx: ?*anyopaque, bytes: []const u8) void {
    const k_hex = "0123456789abcdef";
    emit_fn(ctx, "\"", 1);
    for (bytes) |c| {
        if (c == '"' or c == '\\') {
            const esc = [2]u8{ '\\', c };
            emit_fn(ctx, &esc, 2);
        } else if (c < 0x20) {
            const esc = [6]u8{ '\\', 'u', '0', '0', k_hex[(c >> 4) & 0x0F], k_hex[c & 0x0F] };
            emit_fn(ctx, &esc, 6);
        } else {
            const one = [1]u8{c};
            emit_fn(ctx, &one, 1);
        }
    }
    emit_fn(ctx, "\"", 1);
}

fn coreGfxTextSize(_: ?*anyopaque, str_opt: ?[*:0]const u8, out_w_opt: ?*i32, out_h_opt: ?*i32) callconv(.c) void {
    const str = str_opt orelse return;
    const out_w = out_w_opt orelse return;
    const out_h = out_h_opt orelse return;
    var w: u32 = 0;
    var h: u32 = 0;
    if (fw_gfx_text_size(str, &fw_gfx_font_8x16, &w, &h) == t.k_ra8_ok) {
        out_w.* = if (w > std.math.maxInt(i32)) std.math.maxInt(i32) else @intCast(w);
        out_h.* = if (h > std.math.maxInt(i32)) std.math.maxInt(i32) else @intCast(h);
    }
}

fn coreFillNoop(_: ?*anyopaque, _: i32, _: i32, _: i32, _: i32, _: u32) callconv(.c) void {}
fn coreDrawNoop(_: ?*anyopaque, _: i32, _: i32, _: ?[*:0]const u8, _: u32, _: u32) callconv(.c) void {}

const k_core_paint = t.fw_widget_paint_t{
    .fill_rect = coreFillNoop,
    .draw_text = coreDrawNoop,
    .text_size = coreGfxTextSize,
};

fn coreRunDetI8(
    map: [*]const i8,
    mw: u16,
    mh: u16,
    pw: u16,
    ph: u16,
    scale: f32,
    zp: i8,
    order: u8,
    work: [*]u8,
    work_cap: usize,
    out_bubbles: *[t.k_te2e_max_det_comps]t.fw_translate_det_bubble_t,
    out_sum: *t.fw_translate_det_summary_t,
) t.ra8_err_t {
    var need: usize = 0;
    const err = fw_translate_det_work_bytes(mw, @intCast(t.k_te2e_max_det_comps), &need);
    if (err != t.k_ra8_ok) return err;
    if (need > work_cap) return t.k_ra8_err_invalid_size;
    const cfg = t.fw_translate_det_cfg_t{
        .map_width = mw,
        .map_height = mh,
        .page_width = pw,
        .page_height = ph,
        .text_thresh_bps = t.k_ra8_translate_det_def_txt_bps,
        .bubble_thresh_bps = t.k_ra8_translate_det_def_bub_bps,
        .min_comp_area = 2,
        .group_gap_pct = t.k_ra8_translate_det_def_gap_pct,
        .furigana_max_ratio_pct = t.k_ra8_translate_det_def_furi_pct,
        .furigana_max_gap_pct = t.k_ra8_translate_det_def_fgap_pct,
        .reading_order = order,
        .flags = t.k_ra8_translate_det_flag_drop_furigana,
        .max_components = @intCast(t.k_te2e_max_det_comps),
    };
    var lines: [t.k_te2e_max_det_comps]t.fw_translate_det_line_t = undefined;
    return fw_translate_det_post_i8(
        map,
        @as(usize, mw) * @as(usize, mh),
        scale,
        zp,
        null,
        0,
        1.0,
        0,
        &cfg,
        work,
        need,
        &lines,
        t.k_te2e_max_det_comps,
        out_bubbles,
        t.k_te2e_max_det_comps,
        out_sum,
    );
}

fn coreRunOcrI8(
    tchr: [*]const u8,
    tchr_len: usize,
    logits: [*]const i8,
    logits_len: usize,
    time_steps: u32,
    scale: f32,
    zp: i8,
    ocr_model: u8,
    out_utf8: [*]u8,
    out_cap: usize,
    out_res: *t.fw_translate_ctc_result_t,
) t.ra8_err_t {
    var hdr = t.fw_translate_ctc_charset_header_t{};
    const err = fw_translate_ctc_charset_open(tchr, tchr_len, &hdr);
    if (err != t.k_ra8_ok) return err;
    const cfg = t.fw_translate_ctc_decode_cfg_t{
        .time_steps = time_steps,
        .score_mode = t.k_ra8_translate_ctc_score_logits,
        .low_confidence_thresh_bps = t.k_ra8_translate_ctc_default_low_conf_bps,
        .expected_ocr_model = ocr_model,
    };
    return fw_translate_ctc_decode_i8(tchr, tchr_len, logits, logits_len, scale, zp, &cfg, out_utf8, out_cap, out_res);
}

fn coreRunBubbleNmt(
    tvoc: [*]const u8,
    tvoc_len: usize,
    tmnt: [*]const u8,
    tmnt_len: usize,
    src_utf8: [*]const u8,
    src_len: usize,
    work: [*]u8,
    work_cap: usize,
    out_eng: [*]u8,
    out_cap: usize,
    out_len: *usize,
    out_weight_bytes: *u64,
) t.ra8_err_t {
    var tok_hdr = t.fw_translate_vocab_header_t{};
    var err = fw_translate_tok_open(tvoc, tvoc_len, &tok_hdr);
    if (err != t.k_ra8_ok) return err;
    var tok_need: usize = 0;
    err = fw_translate_tok_work_bytes(src_len, t.k_ra8_translate_tok_unigram, &tok_need);
    if (err != t.k_ra8_ok) return err;
    const use_tok = @max(tok_need, 64);
    if (use_tok > work_cap) return t.k_ra8_err_invalid_size;

    var enc_ids: [k_core_max_enc_ids]u32 = @splat(0);
    var enc_n: usize = 0;
    err = fw_translate_tok_encode(tvoc, tvoc_len, src_utf8, src_len, t.k_ra8_translate_tok_enc_add_eos, work, use_tok, &enc_ids, k_core_max_enc_ids, &enc_n);
    if (err != t.k_ra8_ok or enc_n == 0) return if (err != t.k_ra8_ok) err else t.k_ra8_err_invalid_arg;

    var m_hdr = t.fw_translate_marian_header_t{};
    err = fw_translate_marian_open(tmnt, tmnt_len, t.k_ra8_translate_marian_open_verify_payload, &m_hdr);
    if (err != t.k_ra8_ok) return err;

    const max_seq: u16 = @min(m_hdr.max_seq_len, @as(u16, k_core_max_marian_seq));
    const max_src: u16 = if (enc_n <= max_seq) @intCast(enc_n) else max_seq;
    var m_need: usize = 0;
    err = fw_translate_marian_work_bytes(tmnt, tmnt_len, max_src, max_seq, &m_need);
    if (err != t.k_ra8_ok or m_need > work_cap) return if (err != t.k_ra8_ok) err else t.k_ra8_err_invalid_size;

    var out_ids: [k_core_max_marian_seq]u32 = @splat(0);
    var m_stats = t.fw_translate_marian_stats_t{};
    err = fw_translate_marian_greedy_decode(tmnt, tmnt_len, &enc_ids, max_src, max_seq, work, m_need, &out_ids, k_core_max_marian_seq, &m_stats);
    if (err != t.k_ra8_ok) return err;

    out_weight_bytes.* += m_stats.weight_bytes_read;
    return fw_translate_tok_decode(tvoc, tvoc_len, &out_ids, m_stats.generated_tokens, out_eng, out_cap, out_len);
}

fn coreHookOcrPage(
    user: ?*anyopaque,
    _: ?*const t.fw_translate_job_chapter_t,
    page_index: u16,
    max_bubbles: u16,
    out_page_w_opt: ?*u16,
    out_page_h_opt: ?*u16,
    out_bubbles_opt: ?[*]t.fw_translate_job_ocr_bubble_t,
    out_bubble_count_opt: ?*u16,
    out_text_buf_opt: ?[*]u8,
    text_cap: usize,
    out_text_len_opt: ?*usize,
) callconv(.c) t.ra8_err_t {
    const arena: *t.translate_e2e_arena_t = @ptrCast(@alignCast(user orelse return t.k_ra8_err_invalid_arg));
    if (page_index >= t.k_te2e_fixture_pages) return t.k_ra8_err_invalid_arg;
    const out_page_w = out_page_w_opt orelse return t.k_ra8_err_null_ptr;
    const out_page_h = out_page_h_opt orelse return t.k_ra8_err_null_ptr;
    const out_bubbles = out_bubbles_opt orelse return t.k_ra8_err_null_ptr;
    const out_bubble_count = out_bubble_count_opt orelse return t.k_ra8_err_null_ptr;
    const out_text_buf = out_text_buf_opt orelse return t.k_ra8_err_null_ptr;
    const out_text_len = out_text_len_opt orelse return t.k_ra8_err_null_ptr;

    const pg = &arena.pages[page_index];
    var det_b: [t.k_te2e_max_det_comps]t.fw_translate_det_bubble_t = undefined;
    var det_sum = t.fw_translate_det_summary_t{};
    var err = coreRunDetI8(&pg.det_map, pg.map_w, pg.map_h, pg.page_w, pg.page_h, pg.det_scale, pg.det_zp, t.k_ra8_translate_det_order_manga_rtl, &arena.model_work, arena.model_work.len, &det_b, &det_sum);
    if (err != t.k_ra8_ok) return err;

    arena.furigana_dropped_total += det_sum.dropped_furigana;
    if (det_sum.bubble_count != pg.bubble_count or det_sum.bubble_count > max_bubbles) {
        return t.k_ra8_err_validation_failed;
    }
    var cursor: usize = 0;
    for (0..det_sum.bubble_count) |bi| {
        if (pg.first_bubble > arena.bubbles.len or bi >= arena.bubbles.len - pg.first_bubble) {
            return t.k_ra8_err_invalid_size;
        }
        const bp = &arena.bubbles[pg.first_bubble + bi];
        var ctc_res = t.fw_translate_ctc_result_t{};
        err = coreRunOcrI8(&bp.tchr_buf, bp.tchr_len, &bp.logits_i8, bp.logits_len, bp.time_steps, bp.ocr_scale, bp.ocr_zp, t.k_ra8_translate_ocr_japanese, out_text_buf + cursor, text_cap - cursor, &ctc_res);
        if (err != t.k_ra8_ok) return err;
        if (ctc_res.text_bytes > text_cap - cursor) return t.k_ra8_err_invalid_size;
        out_bubbles[bi] = .{
            .x = det_b[bi].x,
            .y = det_b[bi].y,
            .w = det_b[bi].w,
            .h = det_b[bi].h,
            .shape = det_b[bi].shape,
            .text_orientation = det_b[bi].text_orientation,
            .corner_radius = if (det_b[bi].shape == t.k_ra8_translate_shape_rounded_rect) 8 else 0,
            .reading_order = det_b[bi].reading_order,
            .ocr_confidence_bps = ctc_res.confidence_bps,
            .source_off = @intCast(cursor),
            .source_len = ctc_res.text_bytes,
        };
        cursor += ctc_res.text_bytes;
    }
    out_page_w.* = pg.page_w;
    out_page_h.* = pg.page_h;
    out_bubble_count.* = @intCast(det_sum.bubble_count);
    out_text_len.* = cursor;
    return t.k_ra8_ok;
}

fn coreHookTranslateTerm(
    user: ?*anyopaque,
    _: u8,
    src_utf8_opt: ?[*]const u8,
    src_len: usize,
    out_eng_opt: ?[*]u8,
    out_eng_cap: usize,
    out_eng_len_opt: ?*usize,
) callconv(.c) t.ra8_err_t {
    const k_stem = "\xE3\x82\xBF\xE3\x83\x8A\xE3\x82\xAB";
    const arena: *t.translate_e2e_arena_t = @ptrCast(@alignCast(user orelse return t.k_ra8_err_null_ptr));
    const src_utf8 = src_utf8_opt orelse return t.k_ra8_err_null_ptr;
    const out_eng = out_eng_opt orelse return t.k_ra8_err_null_ptr;
    const out_eng_len = out_eng_len_opt orelse return t.k_ra8_err_null_ptr;

    arena.term_calls += 1;
    const eng: []const u8 = if (src_len == k_stem.len and std.mem.eql(u8, src_utf8[0..src_len], k_stem)) "Tanaka" else "Ally";
    if (eng.len > out_eng_cap) return t.k_ra8_err_invalid_size;
    @memcpy(out_eng[0..eng.len], eng);
    out_eng_len.* = eng.len;
    return t.k_ra8_ok;
}

fn coreHookTranslateBatch(
    user: ?*anyopaque,
    _: u8,
    src_buf_opt: ?[*]const u8,
    src_bytes: usize,
    src_spans_opt: ?[*]const t.fw_translate_job_span_t,
    item_count: u16,
    out_eng_buf_opt: ?[*]u8,
    out_eng_cap: usize,
    out_eng_spans_opt: ?[*]t.fw_translate_job_span_t,
) callconv(.c) t.ra8_err_t {
    const arena: *t.translate_e2e_arena_t = @ptrCast(@alignCast(user orelse return t.k_ra8_err_null_ptr));
    const src_buf = src_buf_opt orelse return t.k_ra8_err_null_ptr;
    const src_spans = src_spans_opt orelse return t.k_ra8_err_null_ptr;
    const out_eng_buf = out_eng_buf_opt orelse return t.k_ra8_err_null_ptr;
    const out_eng_spans = out_eng_spans_opt orelse return t.k_ra8_err_null_ptr;

    arena.batch_calls += 1;
    var cursor: usize = 0;
    for (0..item_count) |i| {
        const off = src_spans[i].off;
        const len = src_spans[i].len;
        if (!coreSpanOk(off, len, src_bytes)) return t.k_ra8_err_invalid_arg;
        var matched: ?*const t.translate_e2e_bubble_pack_t = null;
        for (&arena.bubbles) |*bp| {
            const ms_ptr = bp.masked_src_utf8 orelse continue;
            const ms = std.mem.span(ms_ptr);
            if (ms.len == len and std.mem.eql(u8, src_buf[off..][0..len], ms)) {
                matched = bp;
                break;
            }
        }
        const m = matched orelse return t.k_ra8_err_not_found;
        var eng_len: usize = 0;
        const err = coreRunBubbleNmt(&m.tvoc_buf, m.tvoc_len, &m.tmnt_buf, m.tmnt_len, src_buf + off, len, &arena.model_work, arena.model_work.len, out_eng_buf + cursor, out_eng_cap - cursor, &eng_len, &arena.weight_bytes_read);
        if (err != t.k_ra8_ok) return err;
        if (eng_len > out_eng_cap - cursor) return t.k_ra8_err_invalid_size;
        out_eng_spans[i] = .{ .off = @intCast(cursor), .len = @intCast(eng_len) };
        cursor += eng_len;
    }
    return t.k_ra8_ok;
}

fn coreHookSaveCkpt(user: ?*anyopaque, ckpt_opt: ?[*]const u8, ckpt_len: usize) callconv(.c) t.ra8_err_t {
    if (ckpt_len == 0) return t.k_ra8_ok;
    const arena: *t.translate_e2e_arena_t = @ptrCast(@alignCast(user orelse return t.k_ra8_err_null_ptr));
    const ckpt_bytes = ckpt_opt orelse return t.k_ra8_err_null_ptr;
    if (ckpt_len > arena.ckpt_snap.len) return t.k_ra8_err_invalid_size;
    @memcpy(arena.ckpt_snap[0..ckpt_len], ckpt_bytes[0..ckpt_len]);
    arena.ckpt_snap_len = ckpt_len;
    return t.k_ra8_ok;
}

fn coreHookCommitClean(
    user: ?*anyopaque,
    _: ?*const t.fw_translate_job_chapter_t,
    trn1_opt: ?[*]const u8,
    trn1_len: usize,
    tgl1_opt: ?[*]const u8,
    tgl1_len: usize,
) callconv(.c) t.ra8_err_t {
    const arena: *t.translate_e2e_arena_t = @ptrCast(@alignCast(user orelse return t.k_ra8_err_null_ptr));
    const trn1_bytes = trn1_opt orelse return t.k_ra8_err_null_ptr;
    if (trn1_len > arena.trn1_clean.len or tgl1_len > arena.tgl1_out.len) return t.k_ra8_err_invalid_size;
    @memcpy(arena.trn1_clean[0..trn1_len], trn1_bytes[0..trn1_len]);
    arena.trn1_clean_len = trn1_len;
    if (tgl1_len > 0) {
        const tgl1_bytes = tgl1_opt orelse return t.k_ra8_err_null_ptr;
        @memcpy(arena.tgl1_out[0..tgl1_len], tgl1_bytes[0..tgl1_len]);
    }
    arena.tgl1_out_len = tgl1_len;
    return t.k_ra8_ok;
}

fn coreHookCommitResume(
    user: ?*anyopaque,
    _: ?*const t.fw_translate_job_chapter_t,
    trn1_opt: ?[*]const u8,
    trn1_len: usize,
    _: ?[*]const u8,
    _: usize,
) callconv(.c) t.ra8_err_t {
    const arena: *t.translate_e2e_arena_t = @ptrCast(@alignCast(user orelse return t.k_ra8_err_null_ptr));
    const trn1_bytes = trn1_opt orelse return t.k_ra8_err_null_ptr;
    if (trn1_len > arena.trn1_resume.len) return t.k_ra8_err_invalid_size;
    @memcpy(arena.trn1_resume[0..trn1_len], trn1_bytes[0..trn1_len]);
    arena.trn1_resume_len = trn1_len;
    return t.k_ra8_ok;
}

fn coreMakeChapter(title: u32, order: u32, unread: u8, pages: u16) t.fw_translate_job_chapter_t {
    var ch = t.fw_translate_job_chapter_t{
        .sidecar_key = .{
            .detector_model_version = 1,
            .ocr_model_version = 2,
            .nmt_model_version = 3,
            .glossary_revision = 1,
            .source_lang = t.k_ra8_translate_lang_unknown,
        },
        .title_id = title,
        .chapter_order = order,
        .page_count = pages,
        .lang_hint = t.k_ra8_translate_lang_unknown,
        .unread = unread,
        .trigger = t.k_ra8_translate_job_trigger_mdl_download,
    };
    @memset(&ch.sidecar_key.chapter_hash, @truncate(order + 1));
    return ch;
}

fn coreDefaultPolicy() t.fw_translate_job_policy_t {
    return .{
        .battery_min_pct = t.k_ra8_translate_job_default_batt_pct,
        .battery_hysteresis_pct = 5,
        .nmt_batch_max = t.k_ra8_translate_job_default_batch,
        .yield_to_reader = 1,
        .yield_to_display = 1,
        .overlay_style = .{
            .fg_color = t.k_ra8_translate_overlay_default_fg,
            .bg_color = t.k_ra8_translate_overlay_default_bg,
            .border_color = t.k_ra8_translate_overlay_default_border,
            .pad = 4,
            .border_w = 1,
            .line_gap = 2,
            .@"align" = t.k_ra8_widget_align_center,
            .face = t.k_ra8_widget_text_face_sans,
            .weight = t.k_ra8_widget_text_weight_regular,
        },
    };
}

fn coreVerifyPolicy(arena: *t.translate_e2e_arena_t, hooks: *const t.fw_translate_job_hooks_t) bool {
    const pol = coreDefaultPolicy();
    if (fw_translate_job_init(&arena.job_work, arena.job_work.len, &pol) != t.k_ra8_ok) return false;
    const c2 = coreMakeChapter(77, 2, 0, 2);
    const c3 = coreMakeChapter(77, 3, 1, 2);
    const c1 = coreMakeChapter(77, 1, 1, 2);
    if (fw_translate_job_enqueue(&arena.job_work, arena.job_work.len, &c2) != t.k_ra8_ok or
        fw_translate_job_enqueue(&arena.job_work, arena.job_work.len, &c3) != t.k_ra8_ok or
        fw_translate_job_enqueue(&arena.job_work, arena.job_work.len, &c1) != t.k_ra8_ok)
    {
        return false;
    }
    var st = t.fw_translate_job_status_t{};
    const low_batt = t.fw_translate_job_env_t{ .battery_pct = 20 };
    if (fw_translate_job_step(&arena.job_work, arena.job_work.len, &low_batt, hooks, &st) != t.k_ra8_ok or
        st.state != t.k_ra8_translate_job_state_paused_battery)
    {
        return false;
    }
    const busy_rdr = t.fw_translate_job_env_t{ .battery_pct = 20, .charging = 1, .reader_active = 1 };
    if (fw_translate_job_step(&arena.job_work, arena.job_work.len, &busy_rdr, hooks, &st) != t.k_ra8_ok or
        st.state != t.k_ra8_translate_job_state_yielded)
    {
        return false;
    }
    const chg_ok = t.fw_translate_job_env_t{ .battery_pct = 20, .charging = 1 };
    if (fw_translate_job_step(&arena.job_work, arena.job_work.len, &chg_ok, hooks, &st) != t.k_ra8_ok or
        st.active_chapter_order != 1)
    {
        return false;
    }
    return true;
}

fn coreVerifyTrn1(trn1: [*]const u8, len: usize, out_bubbles: *u32) t.ra8_err_t {
    const k_expected = [t.k_te2e_fixture_bubbles][]const u8{
        "Tanaka-san, wait for me!",
        "Run now!",
        "Tanaka-san!",
    };
    var hdr = t.fw_translate_sidecar_header_t{};
    var err = fw_translate_sidecar_open(trn1, len, &hdr);
    if (err != t.k_ra8_ok) return err;
    if (hdr.page_count != t.k_te2e_fixture_pages or
        hdr.bubble_count != t.k_te2e_fixture_bubbles or
        hdr.key.source_lang != t.k_ra8_translate_lang_japanese)
    {
        return t.k_ra8_err_validation_failed;
    }
    for (0..t.k_te2e_fixture_bubbles) |i| {
        var eng_ptr: ?[*]const u8 = null;
        var eng_len: u32 = 0;
        err = fw_translate_sidecar_english_text(trn1, len, @intCast(i), &eng_ptr, &eng_len);
        if (err != t.k_ra8_ok) return err;
        const p = eng_ptr orelse return t.k_ra8_err_validation_failed;
        if (eng_len != k_expected[i].len or !std.mem.eql(u8, p[0..eng_len], k_expected[i])) {
            return t.k_ra8_err_validation_failed;
        }
    }
    out_bubbles.* = hdr.bubble_count;
    return t.k_ra8_ok;
}

fn coreRunStepLoop(
    arena: *t.translate_e2e_arena_t,
    hooks: *const t.fw_translate_job_hooks_t,
    stop_mid_chapter: bool,
    out_status: *t.fw_translate_job_status_t,
) t.ra8_err_t {
    const env = t.fw_translate_job_env_t{ .battery_pct = 85 };
    for (0..k_core_max_steps) |_| {
        const err = fw_translate_job_step(&arena.job_work, arena.job_work.len, &env, hooks, out_status);
        if (err != t.k_ra8_ok) return err;
        if (stop_mid_chapter and out_status.stage == t.k_ra8_translate_job_stage_translate_fit) return t.k_ra8_ok;
        if (out_status.state == t.k_ra8_translate_job_state_completed) return t.k_ra8_ok;
    }
    return t.k_ra8_err_timeout;
}

pub export fn translate_e2e_run_chapter_suite(
    arena_opt: ?*t.translate_e2e_arena_t,
    out_report_opt: ?*t.translate_e2e_chapter_report_t,
) callconv(.c) t.ra8_err_t {
    const arena = arena_opt orelse return t.k_ra8_err_null_ptr;
    const out_report = out_report_opt orelse return t.k_ra8_err_null_ptr;
    out_report.* = .{};
    arena.furigana_dropped_total = 0;
    arena.weight_bytes_read = 0;
    arena.term_calls = 0;
    arena.batch_calls = 0;
    arena.ckpt_snap_len = 0;
    arena.trn1_clean_len = 0;
    arena.trn1_resume_len = 0;

    var job_need: usize = 0;
    var err = fw_translate_job_work_bytes(&job_need);
    if (err != t.k_ra8_ok or job_need > arena.job_work.len) {
        return if (err != t.k_ra8_ok) err else t.k_ra8_err_invalid_size;
    }
    err = fixture.translate_e2e_populate_chapter_fixtures(arena);
    if (err != t.k_ra8_ok) return err;

    var hooks = t.fw_translate_job_hooks_t{
        .user = arena,
        .paint = &k_core_paint,
        .ocr_page = coreHookOcrPage,
        .translate_term = coreHookTranslateTerm,
        .translate_batch = coreHookTranslateBatch,
        .save_checkpoint = coreHookSaveCkpt,
        .commit_chapter = coreHookCommitClean,
    };
    if (!coreVerifyPolicy(arena, &hooks)) return t.k_ra8_err_validation_failed;
    out_report.policy_verified = 1;

    const pol = coreDefaultPolicy();
    const ch = coreMakeChapter(42, 1, 1, @intCast(t.k_te2e_fixture_pages));
    if (fw_translate_job_init(&arena.job_work, arena.job_work.len, &pol) != t.k_ra8_ok or
        fw_translate_job_enqueue(&arena.job_work, arena.job_work.len, &ch) != t.k_ra8_ok)
    {
        return t.k_ra8_err_invalid_state;
    }
    var st = t.fw_translate_job_status_t{};
    arena.furigana_dropped_total = 0;
    err = coreRunStepLoop(arena, &hooks, false, &st);
    if (err != t.k_ra8_ok or st.state != t.k_ra8_translate_job_state_completed) {
        return if (err != t.k_ra8_ok) err else t.k_ra8_err_invalid_state;
    }
    out_report.furigana_dropped = arena.furigana_dropped_total;
    out_report.weight_bytes_read = arena.weight_bytes_read;

    arena.ckpt_snap_len = 0;
    if (fw_translate_job_init(&arena.job_work, arena.job_work.len, &pol) != t.k_ra8_ok or
        fw_translate_job_enqueue(&arena.job_work, arena.job_work.len, &ch) != t.k_ra8_ok)
    {
        return t.k_ra8_err_invalid_state;
    }
    hooks.commit_chapter = coreHookCommitResume;
    err = coreRunStepLoop(arena, &hooks, true, &st);
    if (err != t.k_ra8_ok or arena.ckpt_snap_len == 0) {
        return if (err != t.k_ra8_ok) err else t.k_ra8_err_invalid_state;
    }
    @memset(&arena.job_work, 0);
    if (fw_translate_job_init(&arena.job_work, arena.job_work.len, &pol) != t.k_ra8_ok or
        fw_translate_job_restore_checkpoint(&arena.job_work, arena.job_work.len, &arena.ckpt_snap, arena.ckpt_snap_len) != t.k_ra8_ok)
    {
        return t.k_ra8_err_validation_failed;
    }
    err = coreRunStepLoop(arena, &hooks, false, &st);
    if (err != t.k_ra8_ok or st.state != t.k_ra8_translate_job_state_completed) {
        return if (err != t.k_ra8_ok) err else t.k_ra8_err_invalid_state;
    }
    if (arena.trn1_clean_len == 0 or
        arena.trn1_clean_len != arena.trn1_resume_len or
        !std.mem.eql(u8, arena.trn1_clean[0..arena.trn1_clean_len], arena.trn1_resume[0..arena.trn1_resume_len]))
    {
        return t.k_ra8_err_validation_failed;
    }
    out_report.checkpoint_bit_exact = 1;
    err = coreVerifyTrn1(&arena.trn1_clean, arena.trn1_clean_len, &out_report.bubble_count);
    if (err != t.k_ra8_ok) return err;
    out_report.trn1_bytes = @intCast(arena.trn1_clean_len);
    out_report.trn1_crc32 = fixture.translate_e2e_crc32(&arena.trn1_clean, arena.trn1_clean_len);
    return t.k_ra8_ok;
}

fn coreValidateTpak(tpak_buf: [*]const u8, tpak_len: usize, out_pages: *u32) t.ra8_err_t {
    if (tpak_len < t.k_te2e_tpak_header_bytes) return t.k_ra8_err_invalid_size;
    const magic = coreReadU32(tpak_buf, 0);
    const version = coreReadU32(tpak_buf, 4);
    const pcount = coreReadU32(tpak_buf, 8);
    const total = coreReadU32(tpak_buf, 12);
    const crc = coreReadU32(tpak_buf, 16);
    if (magic != t.k_te2e_tpak_magic or version != t.k_te2e_tpak_version) return t.k_ra8_err_not_supported;
    if (pcount == 0 or total != tpak_len) return t.k_ra8_err_invalid_size;
    if (crc != fixture.translate_e2e_crc32_zero_win(tpak_buf, tpak_len, 16, 4)) return t.k_ra8_err_crc_mismatch;

    const pages_off = t.k_te2e_tpak_header_bytes;
    if (@as(u64, pcount) * @as(u64, t.k_te2e_tpak_page_bytes) > (tpak_len - pages_off)) return t.k_ra8_err_invalid_size;
    const bubbles_off = pages_off + (@as(usize, pcount) * t.k_te2e_tpak_page_bytes);
    const max_bubbles: u64 = (tpak_len - bubbles_off) / t.k_te2e_tpak_bubble_bytes;
    var total_bubbles: u64 = 0;

    for (0..pcount) |pi| {
        const pe = tpak_buf + pages_off + (pi * t.k_te2e_tpak_page_bytes);
        const id_len = coreReadU32(pe, 0);
        const pw = coreReadU16(pe, 36);
        const ph = coreReadU16(pe, 38);
        const mw = coreReadU16(pe, 40);
        const mh = coreReadU16(pe, 42);
        const bcnt = coreReadU16(pe, 48);
        const det_off = coreReadU32(pe, 52);
        const det_sc = coreReadF32(pe, 56);
        const first_b = coreReadU32(pe, 60);
        if (id_len == 0 or id_len >= t.k_te2e_tpak_page_id_cap or pw == 0 or ph == 0 or mw == 0 or mh == 0 or
            !std.math.isFinite(det_sc) or det_sc <= 0.0 or
            !coreSpanOk(det_off, @as(usize, mw) * @as(usize, mh), tpak_len) or
            @as(u64, first_b) != total_bubbles)
        {
            return t.k_ra8_err_invalid_arg;
        }
        total_bubbles += bcnt;
        if (total_bubbles > max_bubbles) return t.k_ra8_err_invalid_size;
    }
    const bubble_count: usize = @intCast(total_bubbles);
    for (0..bubble_count) |bi| {
        const be = tpak_buf + bubbles_off + (bi * t.k_te2e_tpak_bubble_bytes);
        const ocr_sc = coreReadF32(be, 20);
        if (!std.math.isFinite(ocr_sc) or ocr_sc <= 0.0 or coreReadU32(be, 16) == 0 or
            !coreSpanOk(coreReadU32(be, 0), coreReadU32(be, 4), tpak_len) or
            !coreSpanOk(coreReadU32(be, 8), coreReadU32(be, 12), tpak_len) or
            !coreSpanOk(coreReadU32(be, 24), coreReadU32(be, 28), tpak_len) or
            !coreSpanOk(coreReadU32(be, 32), coreReadU32(be, 36), tpak_len))
        {
            return t.k_ra8_err_invalid_arg;
        }
    }
    out_pages.* = pcount;
    return t.k_ra8_ok;
}

fn coreEmitTpakPage(
    tpak_buf: [*]const u8,
    pages_off: usize,
    bubbles_off: usize,
    pi: u32,
    work: [*]u8,
    work_cap: usize,
    emit_fn: *const fn (?*anyopaque, ?[*]const u8, usize) callconv(.c) void,
    emit_ctx: ?*anyopaque,
    stats: *t.translate_e2e_tpak_stats_t,
) t.ra8_err_t {
    const pe = tpak_buf + pages_off + (@as(usize, pi) * t.k_te2e_tpak_page_bytes);
    const id_len = coreReadU32(pe, 0);
    const pw = coreReadU16(pe, 36);
    const ph = coreReadU16(pe, 38);
    const mw = coreReadU16(pe, 40);
    const mh = coreReadU16(pe, 42);
    const order = pe[45];
    const det_zp: i8 = @bitCast(pe[46]);
    const bcnt = coreReadU16(pe, 48);
    const det_off = coreReadU32(pe, 52);
    const det_sc = coreReadF32(pe, 56);
    const first_b = coreReadU32(pe, 60);

    var det_b: [t.k_te2e_max_det_comps]t.fw_translate_det_bubble_t = undefined;
    var det_sum = t.fw_translate_det_summary_t{};
    const det_ptr: [*]const i8 = @ptrCast(tpak_buf + det_off);
    var err = coreRunDetI8(det_ptr, mw, mh, pw, ph, det_sc, det_zp, order, work, work_cap, &det_b, &det_sum);
    if (err != t.k_ra8_ok) return err;
    if (det_sum.bubble_count > det_b.len) return t.k_ra8_err_invalid_size;

    coreEmitStr(emit_fn, emit_ctx, if (pi > 0) ",{\"page_id\":" else "{\"page_id\":");
    coreEmitJsonStr(emit_fn, emit_ctx, pe[4..][0..id_len]);
    coreEmitStr(emit_fn, emit_ctx, "\r\n,\"boxes\":[");
    for (0..det_sum.bubble_count) |i| {
        coreEmitStr(emit_fn, emit_ctx, if (i > 0) "\r\n,{\"x\":" else "{\"x\":");
        coreEmitU64(emit_fn, emit_ctx, det_b[i].x);
        coreEmitStr(emit_fn, emit_ctx, ",\"y\":");
        coreEmitU64(emit_fn, emit_ctx, det_b[i].y);
        coreEmitStr(emit_fn, emit_ctx, ",\"w\":");
        coreEmitU64(emit_fn, emit_ctx, det_b[i].w);
        coreEmitStr(emit_fn, emit_ctx, ",\"h\":");
        coreEmitU64(emit_fn, emit_ctx, det_b[i].h);
        coreEmitStr(emit_fn, emit_ctx, "}");
    }
    coreEmitStr(emit_fn, emit_ctx, "]\r\n,\"bubbles\":[");
    var page_weights: u64 = 0;
    for (0..bcnt) |j| {
        const be = tpak_buf + bubbles_off + ((@as(usize, first_b) + j) * t.k_te2e_tpak_bubble_bytes);
        var ocr_txt: [k_core_max_text_bytes]u8 = undefined;
        var eng_txt: [k_core_max_text_bytes]u8 = undefined;
        var ctc_res = t.fw_translate_ctc_result_t{};
        const log_ptr: [*]const i8 = @ptrCast(tpak_buf + coreReadU32(be, 8));
        err = coreRunOcrI8(tpak_buf + coreReadU32(be, 0), coreReadU32(be, 4), log_ptr, coreReadU32(be, 12), coreReadU32(be, 16), coreReadF32(be, 20), @bitCast(be[40]), be[41], &ocr_txt, ocr_txt.len, &ctc_res);
        if (err != t.k_ra8_ok) return err;
        if (ctc_res.text_bytes > ocr_txt.len) return t.k_ra8_err_invalid_size;

        var eng_len: usize = 0;
        err = coreRunBubbleNmt(tpak_buf + coreReadU32(be, 24), coreReadU32(be, 28), tpak_buf + coreReadU32(be, 32), coreReadU32(be, 36), &ocr_txt, ctc_res.text_bytes, work, work_cap, &eng_txt, eng_txt.len, &eng_len, &page_weights);
        if (err != t.k_ra8_ok) return err;
        if (eng_len > eng_txt.len) return t.k_ra8_err_invalid_size;

        coreEmitStr(emit_fn, emit_ctx, if (j > 0) "\r\n,{\"source_text\":" else "{\"source_text\":");
        coreEmitJsonStr(emit_fn, emit_ctx, ocr_txt[0..ctc_res.text_bytes]);
        coreEmitStr(emit_fn, emit_ctx, "\r\n,\"english_text\":");
        coreEmitJsonStr(emit_fn, emit_ctx, eng_txt[0..eng_len]);
        coreEmitStr(emit_fn, emit_ctx, "}");
        stats.bubble_count += 1;
    }
    coreEmitStr(emit_fn, emit_ctx, "]\r\n,\"furigana_dropped\":");
    coreEmitU64(emit_fn, emit_ctx, det_sum.dropped_furigana);
    coreEmitStr(emit_fn, emit_ctx, ",\"weight_bytes\":");
    coreEmitU64(emit_fn, emit_ctx, page_weights);
    coreEmitStr(emit_fn, emit_ctx, "}\r\n");
    stats.furigana_dropped += det_sum.dropped_furigana;
    stats.weight_bytes_read += page_weights;
    return t.k_ra8_ok;
}

pub export fn translate_e2e_run_tpak(
    tpak_opt: ?[*]const u8,
    tpak_len: usize,
    model_work_opt: ?[*]u8,
    model_work_cap: usize,
    emit_fn_opt: t.translate_e2e_emit_fn,
    emit_ctx: ?*anyopaque,
    out_stats_opt: ?*t.translate_e2e_tpak_stats_t,
) callconv(.c) t.ra8_err_t {
    const tpak_buf = tpak_opt orelse return t.k_ra8_err_null_ptr;
    const model_work = model_work_opt orelse return t.k_ra8_err_null_ptr;
    const emit_fn = emit_fn_opt orelse return t.k_ra8_err_null_ptr;
    const out_stats = out_stats_opt orelse return t.k_ra8_err_null_ptr;
    out_stats.* = .{};

    var page_count: u32 = 0;
    var err = coreValidateTpak(tpak_buf, tpak_len, &page_count);
    if (err != t.k_ra8_ok) return err;

    const pages_off = t.k_te2e_tpak_header_bytes;
    const bubbles_off = pages_off + (@as(usize, page_count) * t.k_te2e_tpak_page_bytes);
    coreEmitStr(emit_fn, emit_ctx, "EMU_TRACE_BEGIN\r\n{\"schema\":1,\"pages\":[\r\n");
    for (0..page_count) |pi| {
        err = coreEmitTpakPage(tpak_buf, pages_off, bubbles_off, @intCast(pi), model_work, model_work_cap, emit_fn, emit_ctx, out_stats);
        if (err != t.k_ra8_ok) return err;
    }
    coreEmitStr(emit_fn, emit_ctx, "]}\r\nEMU_TRACE_END\r\n");
    out_stats.page_count = page_count;
    return t.k_ra8_ok;
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Golden chapter sidecar + queued/translating fixture for ereader_manga.

const std = @import("std");
const gfx = @import("fw_gfx");
const translate = @import("fw_translate");
const Ra8UiRect = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
};

const Ra8TranslateSidecarKey = extern struct {
    chapter_hash: [32]u8 = @splat(0),
    detector_model_version: u32 = 0,
    ocr_model_version: u32 = 0,
    nmt_model_version: u32 = 0,
    glossary_revision: u32 = 0,
    source_lang: u8 = 0,
    reserved: [3]u8 = @splat(0),
};

const Ra8TranslateSidecarPage = extern struct {
    page_index: u16 = 0,
    bubble_count: u16 = 0,
    first_bubble: u32 = 0,
    page_width: u16 = 0,
    page_height: u16 = 0,
};

const Ra8TranslateSidecarBubble = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
    shape: u8 = 0,
    text_orientation: u8 = 0,
    corner_radius: u16 = 0,
    reading_order: u16 = 0,
    ocr_confidence_bps: u16 = 0,
    font_size_px: u16 = 0,
    line_count: u16 = 0,
    first_line_break: u32 = 0,
    source_text_off: u32 = 0,
    source_text_len: u32 = 0,
    english_text_off: u32 = 0,
    english_text_len: u32 = 0,
    bubble_flags: u8 = 0,
    reserved: [3]u8 = @splat(0),
};

const Ra8TranslateOverlayStyle = extern struct {
    fg_color: u32 = 0x000000,
    bg_color: u32 = 0xFFFFFF,
    border_color: u32 = 0x000000,
    pad: i16 = 4,
    border_w: i16 = 2,
    line_gap: i16 = 2,
    @"align": u8 = 1,
    face: u8 = 0,
    weight: u8 = 0,
    flags: u8 = 0,
    reserved: [2]u8 = @splat(0),
};

const Ra8WidgetPaint = extern struct {
    user: ?*anyopaque = null,
    fill_rect: ?*const fn (?*anyopaque, i32, i32, i32, i32, u32) callconv(.c) void = null,
    draw_text: ?*const fn (?*anyopaque, i32, i32, [*:0]const u8, u32, u32) callconv(.c) void = null,
    text_size: ?*const fn (?*anyopaque, [*:0]const u8, *i32, *i32) callconv(.c) void = null,
    draw_text_face: ?*const anyopaque = null,
    text_size_face: ?*const anyopaque = null,
    draw_text_style: ?*const anyopaque = null,
    text_size_style: ?*const anyopaque = null,
    draw_line: ?*const anyopaque = null,
    blit: ?*const anyopaque = null,
    push_clip: ?*const anyopaque = null,
    pop_clip: ?*const anyopaque = null,
    fill_rect_alpha: ?*const anyopaque = null,
    caps: ?*const anyopaque = null,
};

const MgTrnChapter = extern struct {
    chapter_order: u32 = 0,
    expected_key: Ra8TranslateSidecarKey = .{},
    sidecar_buf: ?[*]const u8 = null,
    sidecar_len: usize = 0,
    page_index: u16 = 0,
    static_marker: u8 = 0,
};

const MgTrnTitlePref = extern struct {
    title_id: u32 = 0,
    show_translated: bool = false,
    occupied: bool = false,
};

const MgTranslatePopup = extern struct {
    open: bool = false,
    bubble_index: u32 = 0,
    reading_order: u16 = 0,
    ocr_confidence_bps: u16 = 0,
    source_utf8: [160]u8 = @splat(0),
    source_len: u32 = 0,
};

const MgTranslateCtx = extern struct {
    title_id: u32 = 0,
    chapter_count: usize = 0,
    active_chapter: usize = 0,
    chapters: [8]MgTrnChapter = @splat(.{}),
    prefs: [16]MgTrnTitlePref = @splat(.{}),
    lru_next: usize = 0,
    job_work: ?[*]const u8 = null,
    job_work_bytes: usize = 0,
    active_sidecar_state: u8 = 0,
    popup: MgTranslatePopup = .{},
    overlay_style: Ra8TranslateOverlayStyle = .{},
    last_damage: [64]Ra8UiRect = @splat(.{}),
    last_damage_count: usize = 0,
};

extern fn mg_reader_set_translate(r: ?*anyopaque, trn: ?*anyopaque) callconv(.c) void;
extern fn mg_translate_init(ctx: ?*MgTranslateCtx) callconv(.c) c_int;
extern fn mg_translate_bind_job(ctx: ?*MgTranslateCtx, job_work: ?*const anyopaque, job_work_bytes: usize) callconv(.c) c_int;
extern fn mg_translate_open_title(ctx: ?*MgTranslateCtx, title_id: u32, chapters: ?[*]const MgTrnChapter, count: usize, initial_chapter: usize) callconv(.c) c_int;

const k_mg_fix_work_cap: usize = 131_072;
const k_mg_fix_trn1_cap: usize = 4096;
const k_mg_fix_pool_cap: usize = 512;
const k_mg_fix_breaks_cap: usize = 64;
const k_mg_fix_bubbles: usize = 2;
const k_mg_fix_page_w: u16 = 1536;
const k_mg_fix_page_h: u16 = 2048;
const k_mg_fix_b0_x: u16 = 80;
const k_mg_fix_b0_y: u16 = 90;
const k_mg_fix_b0_w: u16 = 260;
const k_mg_fix_b0_h: u16 = 140;
const k_mg_fix_b1_x: u16 = 420;
const k_mg_fix_b1_y: u16 = 180;
const k_mg_fix_b1_w: u16 = 280;
const k_mg_fix_b1_h: u16 = 140;
const k_mg_fix_model_ver: u32 = 1;
const k_mg_fix_batt_pct: u8 = 90;
const k_mg_fix_ch_queued: u32 = 2;
const k_mg_fix_ch_active: u32 = 3;
const k_mg_fix_ch_stale: u32 = 4;
const k_mg_fix_hash_seed1: u8 = 0x41;
const k_mg_fix_hash_seed4: u8 = 0x99;
const k_mg_fix_radius: u16 = 12;

pub const k_mg_trn_fix_title_id: u32 = 101;
pub const k_mg_trn_fix_chapter_count: usize = 4;
pub const k_mg_trn_fix_b0_conf_bps: u16 = 9650;
pub const k_mg_trn_fix_b1_conf_bps: u16 = 8840;
const k_ra8_translate_lang_japanese: u8 = 2;
const k_ra8_translate_shape_rect: u8 = 0;
const k_ra8_translate_shape_rounded_rect: u8 = 2;
const k_ra8_translate_job_trigger_mdl_download: u8 = 1;
const k_ra8_translate_job_trigger_user_request: u8 = 2;
const k_ra8_ok: c_int = 0;
const k_ra8_err_invalid_size: c_int = 0x105;

const Ra8OverlayBubbleSpec = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
    shape: u8 = 0,
    text_orientation: u8 = 0,
    corner_radius: u16 = 0,
    reserved: u32 = 0,
};

const Ra8OverlayFit = extern struct {
    font_size_px: u16 = 0,
    line_count: u16 = 0,
    max_line_width: u16 = 0,
    total_height: u16 = 0,
    size_enum: u8 = 0,
    fit_flags: u8 = 0,
    reserved: [2]u8 = @splat(0),
};

const Ra8JobPolicy = extern struct {
    battery_min_pct: u8 = 0,
    battery_hysteresis_pct: u8 = 0,
    nmt_batch_max: u8 = 0,
    yield_to_reader: u8 = 0,
    yield_to_display: u8 = 0,
    reserved0: [3]u8 = @splat(0),
    overlay_style: Ra8TranslateOverlayStyle = .{},
};

const Ra8JobChapter = extern struct {
    sidecar_key: Ra8TranslateSidecarKey = .{},
    title_id: u32 = 0,
    chapter_order: u32 = 0,
    page_count: u16 = 0,
    lang_hint: u8 = 0,
    unread: u8 = 0,
    trigger: u8 = 0,
    reserved0: [3]u8 = @splat(0),
};

const Ra8JobEnv = extern struct {
    battery_pct: u8 = 0,
    charging: u8 = 0,
    reader_active: u8 = 0,
    display_busy: u8 = 0,
};

const Ra8JobOcrBubble = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
    shape: u8 = 0,
    text_orientation: u8 = 0,
    corner_radius: u16 = 0,
    reading_order: u16 = 0,
    ocr_confidence_bps: u16 = 0,
    source_off: u32 = 0,
    source_len: u32 = 0,
};

const Ra8JobSpan = extern struct {
    off: u32 = 0,
    len: u32 = 0,
};

const Ra8JobStatus = extern struct {
    raw: [32]u8 align(4) = @splat(0),
};

const Ra8JobHooks = extern struct {
    user: ?*anyopaque = null,
    paint: ?*const Ra8WidgetPaint = null,
    ocr_page: ?*const anyopaque = null,
    translate_term: ?*const anyopaque = null,
    translate_batch: ?*const anyopaque = null,
    load_glossary: ?*const anyopaque = null,
    save_checkpoint: ?*const anyopaque = null,
    commit_chapter: ?*const anyopaque = null,
};

extern const fw_gfx_font_8x16: u8;

inline fn fw_gfx_text_size(str: [*:0]const u8, font: *const anyopaque, out_w: *u32, out_h: *u32) u16 {
    return gfx.abi.fw_gfx_text_size(str, @ptrCast(@alignCast(font)), out_w, out_h);
}
extern fn fw_translate_overlay_fit_text(
    paint: *const Ra8WidgetPaint,
    bubble: *const Ra8OverlayBubbleSpec,
    style: *const Ra8TranslateOverlayStyle,
    english_utf8: [*]const u8,
    english_len: usize,
    out_line_breaks: [*]u16,
    line_break_cap: usize,
    out_fit: *Ra8OverlayFit,
) c_int;
extern fn fw_translate_sidecar_write(
    key: *const Ra8TranslateSidecarKey,
    pages: [*]const Ra8TranslateSidecarPage,
    page_count: u16,
    bubbles: [*]const Ra8TranslateSidecarBubble,
    bubble_count: u32,
    line_breaks: [*]const u16,
    line_break_count: u32,
    text_pool: [*]const u8,
    text_pool_bytes: u32,
    out_buf: [*]u8,
    out_cap: usize,
    out_written: *usize,
) c_int;
const fw_translate_job_work_bytes = translate.abi.fw_translate_job_work_bytes;
extern fn fw_translate_job_init(work_buf: [*]u8, work_cap: usize, policy: *const Ra8JobPolicy) callconv(.c) u16;
extern fn fw_translate_job_enqueue(work_buf: [*]u8, work_cap: usize, chapter: *const Ra8JobChapter) callconv(.c) u16;
extern fn fw_translate_job_step(work_buf: [*]u8, work_cap: usize, env: *const Ra8JobEnv, hooks: *const Ra8JobHooks, out_status: *Ra8JobStatus) callconv(.c) u16;

var s_job_work: [k_mg_fix_work_cap]u8 align(8) linksection(".sdram_data") = undefined;
var s_trn1_ch1: [k_mg_fix_trn1_cap]u8 linksection(".sdram_data") = undefined;
var s_trn1_ch4: [k_mg_fix_trn1_cap]u8 linksection(".sdram_data") = undefined;
var s_trn1_ch1_len: usize = 0;
var s_trn1_ch4_len: usize = 0;
var s_job_need: usize = 0;
var s_ctx: MgTranslateCtx = .{};
var s_attached: bool = false;

fn mgFixTextSize(user: ?*anyopaque, str: [*:0]const u8, out_w: *i32, out_h: *i32) callconv(.c) void {
    _ = user;
    var w: u32 = 0;
    var h: u32 = 0;
    if (fw_gfx_text_size(str, &fw_gfx_font_8x16, &w, &h) == k_ra8_ok) {
        out_w.* = if (w > std.math.maxInt(i32)) std.math.maxInt(i32) else @intCast(w);
        out_h.* = if (h > std.math.maxInt(i32)) std.math.maxInt(i32) else @intCast(h);
    }
}

fn mgFixFillNoop(user: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) callconv(.c) void {
    _ = .{ user, x, y, w, h, color };
}

fn mgFixDrawNoop(user: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, fg: u32, bg: u32) callconv(.c) void {
    _ = .{ user, x, y, str, fg, bg };
}

const k_mg_fix_paint = Ra8WidgetPaint{
    .fill_rect = mgFixFillNoop,
    .draw_text = mgFixDrawNoop,
    .text_size = mgFixTextSize,
};

fn mgFixMakeKey(hash_seed: u8) Ra8TranslateSidecarKey {
    return .{
        .chapter_hash = @splat(hash_seed),
        .detector_model_version = k_mg_fix_model_ver,
        .ocr_model_version = k_mg_fix_model_ver,
        .nmt_model_version = k_mg_fix_model_ver,
        .glossary_revision = k_mg_fix_model_ver,
        .source_lang = k_ra8_translate_lang_japanese,
    };
}

fn mgFixAppendPool(pool: *[k_mg_fix_pool_cap]u8, pool_pos: *usize, text: []const u8, out_off: *u32) bool {
    if (pool_pos.* + text.len > k_mg_fix_pool_cap) return false;
    out_off.* = @intCast(pool_pos.*);
    @memcpy(pool[pool_pos.* .. pool_pos.* + text.len], text);
    pool_pos.* += text.len;
    return true;
}

fn mgFixBuildBubble(
    spec: *const Ra8OverlayBubbleSpec,
    style: *const Ra8TranslateOverlayStyle,
    src_utf8: []const u8,
    eng_utf8: []const u8,
    order: u16,
    conf_bps: u16,
    breaks: *[k_mg_fix_breaks_cap]u16,
    break_pos: *usize,
    pool: *[k_mg_fix_pool_cap]u8,
    pool_pos: *usize,
    out_b: *Ra8TranslateSidecarBubble,
) bool {
    var fit = Ra8OverlayFit{};
    if (fw_translate_overlay_fit_text(&k_mg_fix_paint, spec, style, eng_utf8.ptr, eng_utf8.len, @ptrCast(&breaks[break_pos.*]), k_mg_fix_breaks_cap - break_pos.*, &fit) != k_ra8_ok) {
        return false;
    }
    var src_off: u32 = 0;
    var eng_off: u32 = 0;
    if (!mgFixAppendPool(pool, pool_pos, src_utf8, &src_off) or !mgFixAppendPool(pool, pool_pos, eng_utf8, &eng_off)) {
        return false;
    }
    out_b.* = .{
        .x = spec.x,
        .y = spec.y,
        .w = spec.w,
        .h = spec.h,
        .shape = spec.shape,
        .text_orientation = spec.text_orientation,
        .corner_radius = spec.corner_radius,
        .reading_order = order,
        .ocr_confidence_bps = conf_bps,
        .font_size_px = fit.font_size_px,
        .line_count = fit.line_count,
        .first_line_break = @intCast(break_pos.*),
        .source_text_off = src_off,
        .source_text_len = @intCast(src_utf8.len),
        .english_text_off = eng_off,
        .english_text_len = @intCast(eng_utf8.len),
    };
    break_pos.* += fit.line_count;
    return true;
}

fn mgFixBuildTrn1(hash_seed: u8, out_buf: [*]u8, out_len: *usize) bool {
    const key = mgFixMakeKey(hash_seed);
    const pages = [_]Ra8TranslateSidecarPage{.{
        .page_index = 0,
        .bubble_count = k_mg_fix_bubbles,
        .first_bubble = 0,
        .page_width = k_mg_fix_page_w,
        .page_height = k_mg_fix_page_h,
    }};
    const s0 = Ra8OverlayBubbleSpec{ .x = k_mg_fix_b0_x, .y = k_mg_fix_b0_y, .w = k_mg_fix_b0_w, .h = k_mg_fix_b0_h, .shape = k_ra8_translate_shape_rounded_rect, .corner_radius = k_mg_fix_radius };
    const s1 = Ra8OverlayBubbleSpec{ .x = k_mg_fix_b1_x, .y = k_mg_fix_b1_y, .w = k_mg_fix_b1_w, .h = k_mg_fix_b1_h, .shape = k_ra8_translate_shape_rect };
    const k_src0 = "\xE3\x81\x8A\xE3\x81\xAF\xE3\x82\x88\xE3\x81\x86!";
    const k_src1 = "\xE5\x85\x88\xE8\xBC\xA9";
    var breaks: [k_mg_fix_breaks_cap]u16 = @splat(0);
    var pool: [k_mg_fix_pool_cap]u8 = @splat(0);
    var bpos: usize = 0;
    var ppos: usize = 0;
    var bubbles: [k_mg_fix_bubbles]Ra8TranslateSidecarBubble = @splat(.{});
    if (!mgFixBuildBubble(&s0, &s_ctx.overlay_style, k_src0, "Good morning!", 0, k_mg_trn_fix_b0_conf_bps, &breaks, &bpos, &pool, &ppos, &bubbles[0]) or
        !mgFixBuildBubble(&s1, &s_ctx.overlay_style, k_src1, "Let us head out!", 1, k_mg_trn_fix_b1_conf_bps, &breaks, &bpos, &pool, &ppos, &bubbles[1]))
    {
        return false;
    }
    return fw_translate_sidecar_write(&key, &pages, 1, &bubbles, k_mg_fix_bubbles, &breaks, @intCast(bpos), &pool, @intCast(ppos), out_buf, k_mg_fix_trn1_cap, out_len) == k_ra8_ok;
}

fn mgFixOcrStub(
    user: ?*anyopaque,
    chapter: ?*const Ra8JobChapter,
    page_index: u16,
    max_bubbles: u16,
    out_page_w: *u16,
    out_page_h: *u16,
    out_bubbles: [*]Ra8JobOcrBubble,
    out_bubble_count: *u16,
    out_text_buf: [*]u8,
    text_cap: usize,
    out_text_len: *usize,
) callconv(.c) c_int {
    _ = .{ user, chapter, page_index };
    if (max_bubbles < 1 or text_cap < 4) return k_ra8_err_invalid_size;
    out_page_w.* = k_mg_fix_page_w;
    out_page_h.* = k_mg_fix_page_h;
    out_bubble_count.* = 1;
    out_bubbles[0] = .{ .x = k_mg_fix_b0_x, .y = k_mg_fix_b0_y, .w = k_mg_fix_b0_w, .h = k_mg_fix_b0_h, .ocr_confidence_bps = k_mg_trn_fix_b0_conf_bps, .source_off = 0, .source_len = 3 };
    @memcpy(out_text_buf[0..3], "\xE3\x81\x8A");
    out_text_len.* = 3;
    return k_ra8_ok;
}

fn mgFixBatchStub(
    user: ?*anyopaque,
    nmt_model: u8,
    src_buf: ?*const anyopaque,
    src_bytes: usize,
    src_spans: ?*const Ra8JobSpan,
    item_count: u16,
    out_eng_buf: [*]u8,
    out_eng_cap: usize,
    out_eng_spans: [*]Ra8JobSpan,
) callconv(.c) c_int {
    _ = .{ user, nmt_model, src_buf, src_bytes, src_spans };
    if (item_count != 1 or out_eng_cap < 2) return k_ra8_err_invalid_size;
    @memcpy(out_eng_buf[0..2], "Hi");
    out_eng_spans[0] = .{ .off = 0, .len = 2 };
    return k_ra8_ok;
}

fn mgFixCommitStub(user: ?*anyopaque, chapter: ?*const Ra8JobChapter, trn1: ?*const anyopaque, trn1_len: usize, tgl1: ?*const anyopaque, tgl1_len: usize) callconv(.c) c_int {
    _ = .{ user, chapter, trn1, trn1_len, tgl1, tgl1_len };
    return k_ra8_ok;
}

fn mgFixSetupJobs() bool {
    if (fw_translate_job_work_bytes(&s_job_need) != k_ra8_ok or s_job_need > k_mg_fix_work_cap) return false;
    const pol = Ra8JobPolicy{ .battery_min_pct = 25, .nmt_batch_max = 8, .yield_to_reader = 1, .yield_to_display = 1, .overlay_style = s_ctx.overlay_style };
    if (fw_translate_job_init(&s_job_work, s_job_need, &pol) != k_ra8_ok) return false;
    const ch3 = Ra8JobChapter{ .sidecar_key = mgFixMakeKey(3), .title_id = k_mg_trn_fix_title_id, .chapter_order = k_mg_fix_ch_active, .page_count = 2, .lang_hint = k_ra8_translate_lang_japanese, .unread = 1, .trigger = k_ra8_translate_job_trigger_user_request };
    const ch2 = Ra8JobChapter{ .sidecar_key = mgFixMakeKey(2), .title_id = k_mg_trn_fix_title_id, .chapter_order = k_mg_fix_ch_queued, .page_count = 2, .lang_hint = k_ra8_translate_lang_japanese, .unread = 1, .trigger = k_ra8_translate_job_trigger_mdl_download };
    const hooks = Ra8JobHooks{
        .paint = &k_mg_fix_paint,
        .ocr_page = &mgFixOcrStub,
        .translate_batch = &mgFixBatchStub,
        .commit_chapter = &mgFixCommitStub,
    };
    const env = Ra8JobEnv{ .battery_pct = k_mg_fix_batt_pct };
    var st = Ra8JobStatus{};
    if (fw_translate_job_enqueue(&s_job_work, s_job_need, &ch3) != k_ra8_ok or
        fw_translate_job_step(&s_job_work, s_job_need, &env, &hooks, &st) != k_ra8_ok or
        fw_translate_job_enqueue(&s_job_work, s_job_need, &ch2) != k_ra8_ok)
    {
        return false;
    }
    return mg_translate_bind_job(&s_ctx, &s_job_work, s_job_need) == k_ra8_ok;
}

pub export fn mg_translate_fixture_attach(r_opt: ?*anyopaque) callconv(.c) bool {
    const r = r_opt orelse return false;
    if (mg_translate_init(&s_ctx) != k_ra8_ok) return false;
    if (!mgFixBuildTrn1(k_mg_fix_hash_seed1, &s_trn1_ch1, &s_trn1_ch1_len) or
        !mgFixBuildTrn1(k_mg_fix_hash_seed4, &s_trn1_ch4, &s_trn1_ch4_len) or
        !mgFixSetupJobs())
    {
        return false;
    }
    const chapters = [_]MgTrnChapter{
        .{ .chapter_order = 1, .expected_key = mgFixMakeKey(k_mg_fix_hash_seed1), .sidecar_buf = &s_trn1_ch1, .sidecar_len = s_trn1_ch1_len, .page_index = 0 },
        .{ .chapter_order = k_mg_fix_ch_queued, .expected_key = mgFixMakeKey(2) },
        .{ .chapter_order = k_mg_fix_ch_active, .expected_key = mgFixMakeKey(3) },
        .{ .chapter_order = k_mg_fix_ch_stale, .expected_key = mgFixMakeKey(k_mg_fix_hash_seed4 + 1), .sidecar_buf = &s_trn1_ch4, .sidecar_len = s_trn1_ch4_len, .page_index = 0 },
    };
    if (mg_translate_open_title(&s_ctx, k_mg_trn_fix_title_id, &chapters, k_mg_trn_fix_chapter_count, 0) != k_ra8_ok) {
        return false;
    }
    mg_reader_set_translate(r, &s_ctx);
    s_attached = true;
    return true;
}

pub export fn mg_translate_fixture_ctx() callconv(.c) ?*const MgTranslateCtx {
    return if (s_attached) &s_ctx else null;
}

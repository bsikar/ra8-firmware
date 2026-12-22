//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Translation sidecar, bubble popup, and bar chrome controller for ereader_manga.

const std = @import("std");
const gfx = @import("fw_gfx");
pub const MgTrnView = extern struct {
    fb_w: i32 = 0,
    fb_h: i32 = 0,
    content_y0: i32 = 0,
    view_x: i32 = 0,
    view_y: i32 = 0,
    scale: i32 = 0,
    ox: i32 = 0,
    oy: i32 = 0,
};

pub const k_mg_trn_max_titles: usize = 16;
pub const k_mg_trn_max_chapters: usize = 8;
pub const k_mg_trn_damage_cap: usize = 64;
pub const k_mg_trn_src_cap: usize = 160;
pub const k_mg_trn_preview_cap: usize = 96;
pub const k_mg_trn_label_cap: usize = 32;

const k_mg_trn_pill_h: i32 = 32;
const k_mg_trn_pill_y: i32 = 8;
const k_mg_trn_pill_pad: i32 = 12;
const k_mg_trn_pill_gap: i32 = 8;
const k_mg_trn_mode_pill_w: i32 = 112;
const k_mg_trn_chap_pill_w: i32 = 168;
const k_mg_trn_min_chrome_w: i32 = 520;
const k_mg_trn_popup_x: i32 = 12;
const k_mg_trn_popup_bottom: i32 = 14;
const k_mg_trn_popup_h: i32 = 60;
const k_mg_trn_popup_pad: i32 = 10;
const k_mg_trn_popup_line_gap: i32 = 22;
const k_mg_trn_popup_right_m: i32 = 136;

const k_mg_trn_col_border: u32 = 0xFFFFFF;
const k_mg_trn_col_orig_bg: u32 = 0x303038;
const k_mg_trn_col_trn_bg: u32 = 0xF4F4F4;
const k_mg_trn_col_trn_fg: u32 = 0x101010;
const k_mg_trn_col_warn_bg: u32 = 0x9C2C2C;
const k_mg_trn_col_busy_bg: u32 = 0xC68A18;
const k_mg_trn_col_ready_bg: u32 = 0x286440;
const k_mg_trn_col_popup_bg: u32 = 0x18181C;
const k_mg_trn_col_popup_fg: u32 = 0xFFFFFF;
const k_mg_trn_col_popup_sub: u32 = 0xD8D8E0;

pub const k_mg_trn_sidecar_none: u8 = 0;
pub const k_mg_trn_sidecar_corrupt: u8 = 1;
pub const k_mg_trn_sidecar_stale: u8 = 2;
pub const k_mg_trn_sidecar_ready: u8 = 3;

pub const k_mg_trn_job_none: u8 = 0;
pub const k_mg_trn_job_queued: u8 = 1;
pub const k_mg_trn_job_translating: u8 = 2;
pub const k_mg_trn_job_paused: u8 = 3;

pub const k_mg_trn_bar_none: u8 = 0;
pub const k_mg_trn_bar_toggle_mode: u8 = 1;
pub const k_mg_trn_bar_next_chapter: u8 = 2;

const k_ra8_ok: c_int = 0;
const k_ra8_err_invalid_arg: c_int = 0x103;
const k_ra8_err_invalid_size: c_int = 0x105;
const k_ra8_err_range_check_failed: c_int = 0x503;
const k_ra8_err_null_ptr: c_int = 0x504;

pub const Ra8UiRect = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
};

pub const Ra8TranslateSidecarKey = extern struct {
    chapter_hash: [32]u8 = @splat(0),
    detector_model_version: u32 = 0,
    ocr_model_version: u32 = 0,
    nmt_model_version: u32 = 0,
    glossary_revision: u32 = 0,
    source_lang: u8 = 0,
    reserved: [3]u8 = @splat(0),
};

pub const Ra8TranslateSidecarHeader = extern struct {
    total_bytes: u32 = 0,
    file_crc32: u32 = 0,
    key: Ra8TranslateSidecarKey = .{},
    page_count: u16 = 0,
    reserved: u16 = 0,
    bubble_count: u32 = 0,
    line_break_count: u32 = 0,
    text_pool_bytes: u32 = 0,
};

pub const Ra8TranslateSidecarPage = extern struct {
    page_index: u16 = 0,
    bubble_count: u16 = 0,
    first_bubble: u32 = 0,
    page_width: u16 = 0,
    page_height: u16 = 0,
};

pub const Ra8TranslateSidecarBubble = extern struct {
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

pub const Ra8TranslateOverlayStyle = extern struct {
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

pub const Ra8WidgetPaint = extern struct {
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

pub const MgTrnChapter = extern struct {
    chapter_order: u32 = 0,
    expected_key: Ra8TranslateSidecarKey = .{},
    sidecar_buf: ?[*]const u8 = null,
    sidecar_len: usize = 0,
    page_index: u16 = 0,
    static_marker: u8 = 0,
};

pub const MgTrnTitlePref = extern struct {
    title_id: u32 = 0,
    show_translated: bool = false,
    occupied: bool = false,
};

pub const MgTranslatePopup = extern struct {
    open: bool = false,
    bubble_index: u32 = 0,
    reading_order: u16 = 0,
    ocr_confidence_bps: u16 = 0,
    source_utf8: [k_mg_trn_src_cap]u8 = @splat(0),
    source_len: u32 = 0,
};

pub const MgTranslateCtx = extern struct {
    title_id: u32 = 0,
    chapter_count: usize = 0,
    active_chapter: usize = 0,
    chapters: [k_mg_trn_max_chapters]MgTrnChapter = @splat(.{}),
    prefs: [k_mg_trn_max_titles]MgTrnTitlePref = @splat(.{}),
    lru_next: usize = 0,
    job_work: ?[*]const u8 = null,
    job_work_bytes: usize = 0,
    active_sidecar_state: u8 = 0,
    popup: MgTranslatePopup = .{},
    overlay_style: Ra8TranslateOverlayStyle = .{},
    last_damage: [k_mg_trn_damage_cap]Ra8UiRect = @splat(.{}),
    last_damage_count: usize = 0,
};

extern const fw_gfx_font_8x16: u8;

const fw_gfx_rect = gfx.abi.fw_gfx_rect;
inline fn fw_gfx_text_out(x: i32, y: i32, str: [*:0]const u8, font: *const anyopaque, fg: u32, bg: u32) u16 {
    return gfx.abi.fw_gfx_text_out(x, y, str, @ptrCast(@alignCast(font)), fg, bg);
}
inline fn fw_gfx_text_size(str: [*:0]const u8, font: *const anyopaque, out_w: *u32, out_h: *u32) u16 {
    return gfx.abi.fw_gfx_text_size(str, @ptrCast(@alignCast(font)), out_w, out_h);
}
const fw_gfx_set_clip = gfx.abi.fw_gfx_set_clip;
const fw_gfx_reset_clip = gfx.abi.fw_gfx_reset_clip;

extern fn fw_translate_sidecar_open(bytes: [*]const u8, len: usize, out_header: *Ra8TranslateSidecarHeader) callconv(.c) u16;
extern fn fw_translate_sidecar_key_matches(header: *const Ra8TranslateSidecarHeader, expected: *const Ra8TranslateSidecarKey, out_matches: *bool) callconv(.c) u16;
extern fn fw_translate_sidecar_page_at(bytes: [*]const u8, len: usize, page_index: u16, out_page: *Ra8TranslateSidecarPage) callconv(.c) u16;
extern fn fw_translate_sidecar_bubble_at(bytes: [*]const u8, len: usize, bubble_index: u32, out_bubble: *Ra8TranslateSidecarBubble) callconv(.c) u16;
extern fn fw_translate_sidecar_source_text(bytes: [*]const u8, len: usize, bubble_index: u32, out_ptr: *?[*]const u8, out_len: *u32) callconv(.c) u16;
extern fn fw_translate_overlay_render_page(
    paint: *const Ra8WidgetPaint,
    trn1_buf: ?[*]const u8,
    trn1_len: usize,
    page_index: u16,
    style: *const Ra8TranslateOverlayStyle,
    out_damage_rects: [*]Ra8UiRect,
    damage_cap: usize,
    out_damage_count: *usize,
) callconv(.c) u16;
extern fn fw_translate_job_query_chapter(
    work_buf: [*]const u8,
    work_cap: usize,
    title_id: u32,
    chapter_order: u32,
    out_state: *u8,
) callconv(.c) u16;

fn mgTrnStrCat(buf_opt: ?[*]u8, cap: u32, pos_in: u32, s: []const u8) u32 {
    const buf = buf_opt orelse return pos_in;
    if (cap == 0) return pos_in;
    var pos = pos_in;
    for (s) |c| {
        if (pos >= cap - 1) break;
        buf[pos] = c;
        pos += 1;
    }
    buf[pos] = 0;
    return pos;
}

fn mgTrnUintCat(buf_opt: ?[*]u8, cap: u32, pos_in: u32, val_in: u32) u32 {
    const buf = buf_opt orelse return pos_in;
    if (cap == 0) return pos_in;
    var tmp: [12]u8 = @splat(0);
    var n: usize = 0;
    var val = val_in;
    if (val == 0) {
        tmp[0] = '0';
        n = 1;
    }
    while (val > 0 and n < tmp.len) {
        tmp[n] = @intCast('0' + (val % 10));
        val /= 10;
        n += 1;
    }
    var pos = pos_in;
    var i: usize = 0;
    while (i < n and pos < cap - 1) : (i += 1) {
        buf[pos] = tmp[n - 1 - i];
        pos += 1;
    }
    buf[pos] = 0;
    return pos;
}

fn mgTrnCpHexCat(buf: [*]u8, cap: u32, pos_in: u32, cp: u32) u32 {
    var pos = mgTrnStrCat(buf, cap, pos_in, "[U+");
    var digits: u32 = 4;
    var threshold: u32 = 1 << 16;
    while (digits < 6 and cp >= threshold) {
        digits += 1;
        threshold <<= 4;
    }
    var i: u32 = 0;
    while (i < digits and pos < cap - 1) : (i += 1) {
        const shift: u5 = @intCast((digits - 1 - i) * 4);
        const nib: u8 = @intCast((cp >> shift) & 0xF);
        buf[pos] = if (nib < 10) ('0' + nib) else ('A' + (nib - 10));
        pos += 1;
    }
    return mgTrnStrCat(buf, cap, pos, "]");
}

fn mgTrnFloorDiv(a: i32, b: i32) i32 {
    return @divFloor(a, if (b > 0) b else 1);
}

fn mgTrnFindTitle(ctx: *const MgTranslateCtx, title_id: u32) ?usize {
    if (title_id == 0) return null;
    for (&ctx.prefs, 0..) |*p, i| {
        if (p.occupied and p.title_id == title_id) return i;
    }
    return null;
}

fn mgTrnAllocTitleSlot(ctx: *MgTranslateCtx, title_id: u32) usize {
    if (mgTrnFindTitle(ctx, title_id)) |hit| return hit;
    for (&ctx.prefs, 0..) |*p, i| {
        if (!p.occupied) return i;
    }
    const victim = ctx.lru_next % k_mg_trn_max_titles;
    ctx.lru_next = (victim + 1) % k_mg_trn_max_titles;
    return victim;
}

fn mgTrnEvalChapter(ch: *const MgTrnChapter) u8 {
    const buf = ch.sidecar_buf orelse return k_mg_trn_sidecar_none;
    if (ch.sidecar_len == 0) return k_mg_trn_sidecar_none;
    var hdr = Ra8TranslateSidecarHeader{};
    if (fw_translate_sidecar_open(buf, ch.sidecar_len, &hdr) != k_ra8_ok) return k_mg_trn_sidecar_corrupt;
    var matches = false;
    if (fw_translate_sidecar_key_matches(&hdr, &ch.expected_key, &matches) != k_ra8_ok or !matches) {
        return k_mg_trn_sidecar_stale;
    }
    if (ch.page_index >= hdr.page_count) return k_mg_trn_sidecar_stale;
    return k_mg_trn_sidecar_ready;
}

fn mgTrnRefreshActiveSidecar(ctx: *MgTranslateCtx) void {
    ctx.popup = .{};
    ctx.last_damage_count = 0;
    if (ctx.title_id == 0 or ctx.active_chapter >= ctx.chapter_count) {
        ctx.active_sidecar_state = k_mg_trn_sidecar_none;
        return;
    }
    ctx.active_sidecar_state = mgTrnEvalChapter(&ctx.chapters[ctx.active_chapter]);
}

pub export fn mg_translate_init(ctx_opt: ?*MgTranslateCtx) callconv(.c) c_int {
    const ctx = ctx_opt orelse return k_ra8_err_null_ptr;
    ctx.* = .{};
    ctx.overlay_style = .{};
    return k_ra8_ok;
}

pub export fn mg_translate_bind_job(ctx_opt: ?*MgTranslateCtx, work: ?[*]const u8, work_bytes: usize) callconv(.c) c_int {
    const ctx = ctx_opt orelse return k_ra8_err_null_ptr;
    if (work == null and work_bytes != 0) return k_ra8_err_null_ptr;
    if (work != null and work_bytes == 0) return k_ra8_err_invalid_size;
    ctx.job_work = work;
    ctx.job_work_bytes = work_bytes;
    return k_ra8_ok;
}

pub export fn mg_translate_open_title(
    ctx_opt: ?*MgTranslateCtx,
    title_id: u32,
    chapters_opt: ?[*]const MgTrnChapter,
    chapter_count: usize,
    initial_chapter: usize,
) callconv(.c) c_int {
    const ctx = ctx_opt orelse return k_ra8_err_null_ptr;
    const chapters = chapters_opt orelse return k_ra8_err_null_ptr;
    if (title_id == 0 or chapter_count == 0 or chapter_count > k_mg_trn_max_chapters or initial_chapter >= chapter_count) {
        return k_ra8_err_invalid_arg;
    }
    ctx.title_id = title_id;
    ctx.chapter_count = chapter_count;
    ctx.active_chapter = initial_chapter;
    for (0..chapter_count) |i| {
        ctx.chapters[i] = chapters[i];
    }
    if (mgTrnFindTitle(ctx, title_id) == null) {
        const slot = mgTrnAllocTitleSlot(ctx, title_id);
        ctx.prefs[slot] = .{ .title_id = title_id, .show_translated = false, .occupied = true };
    }
    mgTrnRefreshActiveSidecar(ctx);
    return k_ra8_ok;
}

pub export fn mg_translate_select_chapter(ctx_opt: ?*MgTranslateCtx, chapter_index: usize) callconv(.c) c_int {
    const ctx = ctx_opt orelse return k_ra8_err_null_ptr;
    if (ctx.title_id == 0 or chapter_index >= ctx.chapter_count) return k_ra8_err_range_check_failed;
    ctx.active_chapter = chapter_index;
    mgTrnRefreshActiveSidecar(ctx);
    return k_ra8_ok;
}

pub export fn mg_translate_next_chapter(ctx_opt: ?*MgTranslateCtx) callconv(.c) bool {
    const ctx = ctx_opt orelse return false;
    if (ctx.title_id == 0 or ctx.chapter_count <= 1) return false;
    const next = (ctx.active_chapter + 1) % ctx.chapter_count;
    return mg_translate_select_chapter(ctx, next) == k_ra8_ok;
}

pub export fn mg_translate_get_title_mode(ctx_opt: ?*const MgTranslateCtx, title_id: u32) callconv(.c) bool {
    const ctx = ctx_opt orelse return false;
    if (mgTrnFindTitle(ctx, title_id)) |idx| return ctx.prefs[idx].show_translated;
    return false;
}

pub export fn mg_translate_set_title_mode(ctx_opt: ?*MgTranslateCtx, title_id: u32, show_translated: bool) callconv(.c) c_int {
    const ctx = ctx_opt orelse return k_ra8_err_null_ptr;
    if (title_id == 0) return k_ra8_err_invalid_arg;
    const slot = mgTrnAllocTitleSlot(ctx, title_id);
    ctx.prefs[slot] = .{ .title_id = title_id, .show_translated = show_translated, .occupied = true };
    if (ctx.title_id == title_id) ctx.popup = .{};
    return k_ra8_ok;
}

pub export fn mg_translate_toggle_mode(ctx_opt: ?*MgTranslateCtx) callconv(.c) bool {
    const ctx = ctx_opt orelse return false;
    if (ctx.title_id == 0) return false;
    const next = !mg_translate_get_title_mode(ctx, ctx.title_id);
    return mg_translate_set_title_mode(ctx, ctx.title_id, next) == k_ra8_ok;
}

pub export fn mg_translate_sidecar_state(ctx_opt: ?*const MgTranslateCtx) callconv(.c) u8 {
    const ctx = ctx_opt orelse return k_mg_trn_sidecar_none;
    return ctx.active_sidecar_state;
}

pub export fn mg_translate_is_fallback_active(ctx_opt: ?*const MgTranslateCtx) callconv(.c) bool {
    const ctx = ctx_opt orelse return false;
    if (ctx.title_id == 0) return false;
    return mg_translate_get_title_mode(ctx, ctx.title_id) and ctx.active_sidecar_state != k_mg_trn_sidecar_ready;
}

pub export fn mg_translate_overlays_active(ctx_opt: ?*const MgTranslateCtx) callconv(.c) bool {
    const ctx = ctx_opt orelse return false;
    if (ctx.title_id == 0) return false;
    return mg_translate_get_title_mode(ctx, ctx.title_id) and ctx.active_sidecar_state == k_mg_trn_sidecar_ready;
}

pub export fn mg_translate_query_chapter_marker(ctx_opt: ?*const MgTranslateCtx, chapter_index: usize) callconv(.c) u8 {
    const ctx = ctx_opt orelse return k_mg_trn_job_none;
    if (ctx.title_id == 0 or chapter_index >= ctx.chapter_count) return k_mg_trn_job_none;
    const ch = &ctx.chapters[chapter_index];
    if (ctx.job_work) |jw| {
        if (ctx.job_work_bytes > 0) {
            var st: u8 = k_mg_trn_job_none;
            if (fw_translate_job_query_chapter(jw, ctx.job_work_bytes, ctx.title_id, ch.chapter_order, &st) == k_ra8_ok) {
                return st;
            }
        }
    }
    return ch.static_marker;
}

pub export fn mg_translate_format_mode_pill(ctx_opt: ?*const MgTranslateCtx, buf_opt: ?[*]u8, cap: u32) callconv(.c) c_int {
    const ctx = ctx_opt orelse return k_ra8_err_null_ptr;
    const buf = buf_opt orelse return k_ra8_err_null_ptr;
    if (cap == 0) return k_ra8_err_invalid_size;
    buf[0] = 0;
    const label = if (mg_translate_overlays_active(ctx)) "TRN" else if (mg_translate_is_fallback_active(ctx)) "ORIG!" else "ORIG";
    _ = mgTrnStrCat(buf, cap, 0, label);
    return k_ra8_ok;
}

pub export fn mg_translate_format_chapter_pill(ctx_opt: ?*const MgTranslateCtx, buf_opt: ?[*]u8, cap: u32) callconv(.c) c_int {
    const ctx = ctx_opt orelse return k_ra8_err_null_ptr;
    const buf = buf_opt orelse return k_ra8_err_null_ptr;
    if (cap == 0) return k_ra8_err_invalid_size;
    buf[0] = 0;
    if (ctx.title_id == 0 or ctx.active_chapter >= ctx.chapter_count) return k_ra8_ok;
    var pos = mgTrnStrCat(buf, cap, 0, "CH");
    pos = mgTrnUintCat(buf, cap, pos, ctx.chapters[ctx.active_chapter].chapter_order);
    pos = mgTrnStrCat(buf, cap, pos, ":");
    const mk = mg_translate_query_chapter_marker(ctx, ctx.active_chapter);
    const suffix = switch (mk) {
        k_mg_trn_job_queued => "QUEUED",
        k_mg_trn_job_translating => "TRANS..",
        k_mg_trn_job_paused => "PAUSED",
        else => switch (ctx.active_sidecar_state) {
            k_mg_trn_sidecar_ready => "READY",
            k_mg_trn_sidecar_stale => "STALE",
            k_mg_trn_sidecar_corrupt => "BAD",
            else => "MISS",
        },
    };
    _ = mgTrnStrCat(buf, cap, pos, suffix);
    return k_ra8_ok;
}

pub export fn mg_translate_format_popup_header(popup_opt: ?*const MgTranslatePopup, buf_opt: ?[*]u8, cap: u32) callconv(.c) c_int {
    const popup = popup_opt orelse return k_ra8_err_null_ptr;
    const buf = buf_opt orelse return k_ra8_err_null_ptr;
    if (cap == 0) return k_ra8_err_invalid_size;
    buf[0] = 0;
    const pct: u32 = @as(u32, popup.ocr_confidence_bps) / 100;
    const frac: u32 = (@as(u32, popup.ocr_confidence_bps) % 100) / 10;
    var pos = mgTrnStrCat(buf, cap, 0, "ORIG ");
    pos = mgTrnUintCat(buf, cap, pos, pct);
    pos = mgTrnStrCat(buf, cap, pos, ".");
    pos = mgTrnUintCat(buf, cap, pos, frac);
    pos = mgTrnStrCat(buf, cap, pos, "% (#");
    pos = mgTrnUintCat(buf, cap, pos, @as(u32, popup.reading_order) + 1);
    _ = mgTrnStrCat(buf, cap, pos, ")");
    return k_ra8_ok;
}

fn mgTrnDecodeUtf8(src: [*]const u8, len: usize, off: usize, out_cp: *u32) usize {
    const b0 = src[off];
    if (b0 >= 0xC2 and b0 <= 0xDF and off + 1 < len and (src[off + 1] & 0xC0) == 0x80) {
        out_cp.* = (@as(u32, b0 & 0x1F) << 6) | @as(u32, src[off + 1] & 0x3F);
        return 2;
    }
    if (b0 >= 0xE0 and b0 <= 0xEF and off + 2 < len and (src[off + 1] & 0xC0) == 0x80 and (src[off + 2] & 0xC0) == 0x80) {
        out_cp.* = (@as(u32, b0 & 0x0F) << 12) | (@as(u32, src[off + 1] & 0x3F) << 6) | @as(u32, src[off + 2] & 0x3F);
        return 3;
    }
    if (b0 >= 0xF0 and b0 <= 0xF4 and off + 3 < len and (src[off + 1] & 0xC0) == 0x80 and (src[off + 2] & 0xC0) == 0x80 and (src[off + 3] & 0xC0) == 0x80) {
        out_cp.* = (@as(u32, b0 & 0x07) << 18) | (@as(u32, src[off + 1] & 0x3F) << 12) | (@as(u32, src[off + 2] & 0x3F) << 6) | @as(u32, src[off + 3] & 0x3F);
        return 4;
    }
    return 0;
}

pub export fn mg_translate_format_popup_body(popup_opt: ?*const MgTranslatePopup, buf_opt: ?[*]u8, cap: u32) callconv(.c) c_int {
    const popup = popup_opt orelse return k_ra8_err_null_ptr;
    const buf = buf_opt orelse return k_ra8_err_null_ptr;
    if (cap == 0) return k_ra8_err_invalid_size;
    buf[0] = 0;
    const src: [*]const u8 = &popup.source_utf8;
    const len = @min(@as(usize, popup.source_len), k_mg_trn_src_cap - 1);
    var pos: u32 = 0;
    var off: usize = 0;
    while (off < len and pos < cap - 1) {
        const b = src[off];
        if (b >= 0x20 and b <= 0x7E) {
            buf[pos] = b;
            pos += 1;
            off += 1;
            continue;
        }
        var cp: u32 = 0;
        const adv = mgTrnDecodeUtf8(src, len, off, &cp);
        if (adv > 0) {
            pos = mgTrnCpHexCat(buf, cap, pos, cp);
            off += adv;
        } else {
            buf[pos] = '?';
            pos += 1;
            off += 1;
        }
    }
    buf[pos] = 0;
    return k_ra8_ok;
}

pub export fn mg_translate_hit_bar(ctx_opt: ?*const MgTranslateCtx, fb_w: i32, statusbar_h: i32, x: i32, y: i32) callconv(.c) u8 {
    const ctx = ctx_opt orelse return k_mg_trn_bar_none;
    if (ctx.title_id == 0 or fb_w < k_mg_trn_min_chrome_w) return k_mg_trn_bar_none;
    if (y < k_mg_trn_pill_y or y >= k_mg_trn_pill_y + k_mg_trn_pill_h or y >= statusbar_h) return k_mg_trn_bar_none;
    const mode_x = fb_w - k_mg_trn_pill_pad - k_mg_trn_mode_pill_w;
    if (x >= mode_x and x < mode_x + k_mg_trn_mode_pill_w) return k_mg_trn_bar_toggle_mode;
    const chap_x = mode_x - k_mg_trn_pill_gap - k_mg_trn_chap_pill_w;
    if (x >= chap_x and x < chap_x + k_mg_trn_chap_pill_w) return k_mg_trn_bar_next_chapter;
    return k_mg_trn_bar_none;
}

fn mgTrnStorePopup(ctx: *MgTranslateCtx, bubble_idx: u32, b: *const Ra8TranslateSidecarBubble) void {
    const ch = &ctx.chapters[ctx.active_chapter];
    const buf = ch.sidecar_buf orelse return;
    var ptr: ?[*]const u8 = null;
    var len: u32 = 0;
    _ = fw_translate_sidecar_source_text(buf, ch.sidecar_len, bubble_idx, &ptr, &len);
    const copy_len = @min(@as(usize, len), k_mg_trn_src_cap - 1);
    ctx.popup = .{
        .open = true,
        .bubble_index = bubble_idx,
        .reading_order = b.reading_order,
        .ocr_confidence_bps = b.ocr_confidence_bps,
        .source_len = @intCast(copy_len),
    };
    if (ptr) |p| {
        if (copy_len > 0) @memcpy(ctx.popup.source_utf8[0..copy_len], p[0..copy_len]);
    }
    ctx.popup.source_utf8[copy_len] = 0;
}

fn mgTrnFindBubbleAt(ch: *const MgTrnChapter, px: i32, py: i32, out_idx: *u32, out_b: *Ra8TranslateSidecarBubble) bool {
    const buf = ch.sidecar_buf orelse return false;
    var page = Ra8TranslateSidecarPage{};
    if (fw_translate_sidecar_page_at(buf, ch.sidecar_len, ch.page_index, &page) != k_ra8_ok) return false;
    var found = false;
    var best_ord: u32 = 0;
    for (0..page.bubble_count) |i| {
        const gidx = page.first_bubble + @as(u32, @intCast(i));
        var b = Ra8TranslateSidecarBubble{};
        if (fw_translate_sidecar_bubble_at(buf, ch.sidecar_len, gidx, &b) != k_ra8_ok) continue;
        const hx = px >= b.x and px < @as(i32, b.x) + @as(i32, b.w);
        const hy = py >= b.y and py < @as(i32, b.y) + @as(i32, b.h);
        if (hx and hy and (!found or b.reading_order >= best_ord)) {
            found = true;
            best_ord = b.reading_order;
            out_idx.* = gidx;
            out_b.* = b;
        }
    }
    return found;
}

pub export fn mg_translate_tap_page(ctx_opt: ?*MgTranslateCtx, view_opt: ?*const MgTrnView, x: i32, y: i32) callconv(.c) bool {
    const ctx = ctx_opt orelse return false;
    const view = view_opt orelse return false;
    if (!mg_translate_overlays_active(ctx)) return false;
    if (x < view.ox or y < view.content_y0 + view.oy or x >= view.fb_w or y >= view.fb_h) return false;
    const s = if (view.scale > 0) view.scale else 1;
    const px = view.view_x + ((x - view.ox) * s);
    const py = view.view_y + ((y - (view.content_y0 + view.oy)) * s);
    const ch = &ctx.chapters[ctx.active_chapter];
    var bidx: u32 = 0;
    var b = Ra8TranslateSidecarBubble{};
    if (mgTrnFindBubbleAt(ch, px, py, &bidx, &b)) {
        if (ctx.popup.open and ctx.popup.bubble_index == bidx) {
            ctx.popup = .{};
        } else {
            mgTrnStorePopup(ctx, bidx, &b);
        }
        return true;
    }
    if (ctx.popup.open) {
        ctx.popup = .{};
        return true;
    }
    return false;
}

fn mgTrnPaintFillRect(user: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) callconv(.c) void {
    const v: *const MgTrnView = @ptrCast(@alignCast(user orelse return));
    if (w <= 0 or h <= 0) return;
    const s = if (v.scale > 0) v.scale else 1;
    const x0 = v.ox + mgTrnFloorDiv(x - v.view_x, s);
    const y0 = v.content_y0 + v.oy + mgTrnFloorDiv(y - v.view_y, s);
    const x1 = v.ox + mgTrnFloorDiv((x + w) - v.view_x, s);
    const y1 = v.content_y0 + v.oy + mgTrnFloorDiv((y + h) - v.view_y, s);
    var rx = x0;
    var ry = y0;
    var rw = if (x1 > x0) x1 - x0 else 1;
    var rh = if (y1 > y0) y1 - y0 else 1;
    if (rx < 0) {
        rw += rx;
        rx = 0;
    }
    if (ry < v.content_y0) {
        rh -= v.content_y0 - ry;
        ry = v.content_y0;
    }
    if (rx + rw > v.fb_w) rw = v.fb_w - rx;
    if (ry + rh > v.fb_h) rh = v.fb_h - ry;
    if (rw > 0 and rh > 0) _ = fw_gfx_rect(rx, ry, rw, rh, color, true);
}

fn mgTrnPaintDrawText(user: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, fg: u32, bg: u32) callconv(.c) void {
    const v: *const MgTrnView = @ptrCast(@alignCast(user orelse return));
    const s = if (v.scale > 0) v.scale else 1;
    const dx = v.ox + mgTrnFloorDiv(x - v.view_x, s);
    const dy = v.content_y0 + v.oy + mgTrnFloorDiv(y - v.view_y, s);
    if (dx >= v.fb_w or dy >= v.fb_h or dy + 16 <= v.content_y0) return;
    _ = fw_gfx_text_out(dx, dy, str, &fw_gfx_font_8x16, fg, bg);
}

fn mgTrnPaintTextSize(user: ?*anyopaque, str: [*:0]const u8, out_w: *i32, out_h: *i32) callconv(.c) void {
    _ = user;
    var w: u32 = 0;
    var h: u32 = 0;
    if (fw_gfx_text_size(str, &fw_gfx_font_8x16, &w, &h) == k_ra8_ok) {
        out_w.* = if (w > std.math.maxInt(i32)) std.math.maxInt(i32) else @intCast(w);
        out_h.* = if (h > std.math.maxInt(i32)) std.math.maxInt(i32) else @intCast(h);
    } else {
        out_w.* = 0;
        out_h.* = 0;
    }
}

pub export fn mg_translate_render_overlays(ctx_opt: ?*MgTranslateCtx, view_opt: ?*const MgTrnView) callconv(.c) c_int {
    const ctx = ctx_opt orelse return k_ra8_err_null_ptr;
    const view = view_opt orelse return k_ra8_err_null_ptr;
    ctx.last_damage_count = 0;
    if (!mg_translate_overlays_active(ctx)) return k_ra8_ok;
    const ch = &ctx.chapters[ctx.active_chapter];
    const paint = Ra8WidgetPaint{
        .user = @constCast(view),
        .fill_rect = mgTrnPaintFillRect,
        .draw_text = mgTrnPaintDrawText,
        .text_size = mgTrnPaintTextSize,
    };
    _ = fw_gfx_set_clip(0, view.content_y0, view.fb_w, view.fb_h - view.content_y0);
    const rc = fw_translate_overlay_render_page(&paint, ch.sidecar_buf, ch.sidecar_len, ch.page_index, &ctx.overlay_style, &ctx.last_damage, k_mg_trn_damage_cap, &ctx.last_damage_count);
    _ = fw_gfx_reset_clip();
    return @intCast(rc);
}

fn mgTrnDrawPill(x: i32, y: i32, w: i32, h: i32, text: [*:0]const u8, fg: u32, bg: u32) c_int {
    _ = fw_gfx_rect(x, y, w, h, bg, true);
    _ = fw_gfx_rect(x, y, w, h, k_mg_trn_col_border, false);
    var tw: u32 = 0;
    var th: u32 = 0;
    _ = fw_gfx_text_size(text, &fw_gfx_font_8x16, &tw, &th);
    const tx = x + @divTrunc(w - @as(i32, @intCast(tw)), 2);
    const ty = y + @divTrunc(h - @as(i32, @intCast(th)), 2);
    _ = fw_gfx_set_clip(x + 2, y + 2, w - 4, h - 4);
    const rc = fw_gfx_text_out(tx, ty, text, &fw_gfx_font_8x16, fg, bg);
    _ = fw_gfx_reset_clip();
    return @intCast(rc);
}

fn mgTrnRenderPopup(ctx: *const MgTranslateCtx, fb_w: i32, fb_h: i32) c_int {
    if (!ctx.popup.open) return k_ra8_ok;
    const px = k_mg_trn_popup_x;
    const pw = fb_w - px - k_mg_trn_popup_right_m;
    const ph = k_mg_trn_popup_h;
    const py = fb_h - ph - k_mg_trn_popup_bottom;
    if (pw <= k_mg_trn_popup_pad * 2 or py <= 0) return k_ra8_ok;
    _ = fw_gfx_rect(px, py, pw, ph, k_mg_trn_col_popup_bg, true);
    _ = fw_gfx_rect(px, py, pw, ph, k_mg_trn_col_border, false);
    var hdr: [k_mg_trn_label_cap]u8 = @splat(0);
    var body: [k_mg_trn_preview_cap]u8 = @splat(0);
    _ = mg_translate_format_popup_header(&ctx.popup, &hdr, hdr.len);
    _ = mg_translate_format_popup_body(&ctx.popup, &body, body.len);
    _ = fw_gfx_set_clip(px + k_mg_trn_popup_pad, py + 2, pw - k_mg_trn_popup_pad * 2, ph - 4);
    _ = fw_gfx_text_out(px + k_mg_trn_popup_pad, py + k_mg_trn_popup_pad, @ptrCast(&hdr), &fw_gfx_font_8x16, k_mg_trn_col_popup_fg, k_mg_trn_col_popup_bg);
    _ = fw_gfx_text_out(px + k_mg_trn_popup_pad, py + k_mg_trn_popup_pad + k_mg_trn_popup_line_gap, @ptrCast(&body), &fw_gfx_font_8x16, k_mg_trn_col_popup_sub, k_mg_trn_col_popup_bg);
    _ = fw_gfx_reset_clip();
    return k_ra8_ok;
}

pub export fn mg_translate_render_chrome(ctx_opt: ?*const MgTranslateCtx, fb_w: i32, fb_h: i32) callconv(.c) c_int {
    const ctx = ctx_opt orelse return k_ra8_err_null_ptr;
    if (ctx.title_id == 0 or fb_w < k_mg_trn_min_chrome_w) return mgTrnRenderPopup(ctx, fb_w, fb_h);
    var mode_lbl: [k_mg_trn_label_cap]u8 = @splat(0);
    var chap_lbl: [k_mg_trn_label_cap]u8 = @splat(0);
    _ = mg_translate_format_mode_pill(ctx, &mode_lbl, mode_lbl.len);
    _ = mg_translate_format_chapter_pill(ctx, &chap_lbl, chap_lbl.len);
    var mode_bg = k_mg_trn_col_orig_bg;
    var mode_fg = k_mg_trn_col_popup_fg;
    if (mg_translate_overlays_active(ctx)) {
        mode_bg = k_mg_trn_col_trn_bg;
        mode_fg = k_mg_trn_col_trn_fg;
    } else if (mg_translate_is_fallback_active(ctx)) {
        mode_bg = k_mg_trn_col_warn_bg;
    }
    const mk = mg_translate_query_chapter_marker(ctx, ctx.active_chapter);
    var chap_bg: u32 = k_mg_trn_col_orig_bg;
    var chap_fg: u32 = k_mg_trn_col_popup_fg;
    if (mk != k_mg_trn_job_none) {
        chap_bg = k_mg_trn_col_busy_bg;
        chap_fg = k_mg_trn_col_trn_fg;
    } else if (ctx.active_sidecar_state == k_mg_trn_sidecar_ready) {
        chap_bg = k_mg_trn_col_ready_bg;
    } else if (ctx.active_sidecar_state == k_mg_trn_sidecar_stale or ctx.active_sidecar_state == k_mg_trn_sidecar_corrupt) {
        chap_bg = k_mg_trn_col_warn_bg;
    }
    const mode_x = fb_w - k_mg_trn_pill_pad - k_mg_trn_mode_pill_w;
    const chap_x = mode_x - k_mg_trn_pill_gap - k_mg_trn_chap_pill_w;
    const r1 = mgTrnDrawPill(mode_x, k_mg_trn_pill_y, k_mg_trn_mode_pill_w, k_mg_trn_pill_h, @ptrCast(&mode_lbl), mode_fg, mode_bg);
    if (r1 != k_ra8_ok) return r1;
    const r2 = mgTrnDrawPill(chap_x, k_mg_trn_pill_y, k_mg_trn_chap_pill_w, k_mg_trn_pill_h, @ptrCast(&chap_lbl), chap_fg, chap_bg);
    if (r2 != k_ra8_ok) return r2;
    return mgTrnRenderPopup(ctx, fb_w, fb_h);
}

pub const mg_translate_ctx_t = MgTranslateCtx;
pub const mg_trn_chapter_t = MgTrnChapter;

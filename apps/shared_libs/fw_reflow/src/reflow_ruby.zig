// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! HTML `<ruby>/<rt>` furigana annotation parser and layout engine (RA8FW-1776).
//!
//! Pure freestanding Zig, zero heap allocation.
//! - Parses HTML `<ruby>`, `<rb>`, `<rt>`, and strips fallback `<rp>` elements
//!   into flat `RubyRun` slices (mixed plain text and annotated ruby pairs).
//! - Lays out furigana in BOTH:
//!   1. Horizontal writing mode (`horizontal-tb`): `<rt>` centered/distributed
//!      above base text, expanding ruby box width when annotation is wider than
//!      base so adjacent annotations never collide, and reporting upward clearance.
//!   2. Vertical writing mode (`vertical-rl` / `vertical-lr`): `<rt>` aligned to
//!      the right of the vertical base column (`x_rt = x_base + base_px + gap`),
//!      centered along the vertical span of the base kanji with kinsoku-aware
//!      column wrapping.

const std = @import("std");
const vert = @import("reflow_vertical.zig");

/// Single segment extracted from HTML markup containing `<ruby>` elements.
pub const RubyRun = struct {
    base: []const u8,
    rt: []const u8,
    is_ruby: bool,
};

/// Positioned glyph emitted by horizontal or vertical ruby layout.
pub const RubyGlyph = struct {
    x: i32,
    y: i32,
    font_px: i32,
    codepoint: u21,
    vert_glyph_id: u16 = 0,
    is_rt: bool = false,
    orientation: vert.GlyphOrientation = .upright,
    line_or_col: u16 = 0,
    page_index: u16 = 0,
};

pub const RubyConfig = struct {
    writing_mode: vert.WritingMode = .horizontal_tb,
    page_w: i32 = 480,
    page_h: i32 = 640,
    margin_top: i32 = 24,
    margin_bottom: i32 = 24,
    margin_left: i32 = 24,
    margin_right: i32 = 24,
    base_font_px: i32 = 24,
    ruby_scale_pct: i32 = 50,
    ruby_gap_px: i32 = 2,
    line_gap_px: i32 = 8,
    enable_burasage: bool = true,
    vert_subst: ?vert.VertSubstFn = null,
    vert_subst_ctx: ?*anyopaque = null,

    pub inline fn rtFontPx(self: RubyConfig) i32 {
        return @max(@divTrunc(self.base_font_px * self.ruby_scale_pct, 100), 6);
    }

    pub inline fn horizontalLineAdvance(self: RubyConfig, has_ruby: bool) i32 {
        const extra: i32 = if (has_ruby) self.rtFontPx() + self.ruby_gap_px else 0;
        return self.base_font_px + extra + self.line_gap_px;
    }

    pub inline fn verticalColumnAdvance(self: RubyConfig) i32 {
        return self.base_font_px + self.ruby_gap_px + self.rtFontPx() + self.line_gap_px;
    }
};

pub const RubyLayoutResult = struct {
    glyph_count: usize = 0,
    base_glyph_count: usize = 0,
    rt_glyph_count: usize = 0,
    line_or_col_count: usize = 0,
    page_count: usize = 0,
    upward_clearance_px: i32 = 0,
};

/// Parse HTML fragment containing plain text and `<ruby>...</ruby>` elements
/// (supporting `<rb>`, `<rt>`, and stripping `<rp>...</rp>` fallback parens).
/// Zero heap allocation; all slices alias `html`.
pub fn parseRubyHtml(html: []const u8, out_runs: []RubyRun) usize {
    var count: usize = 0;
    var i: usize = 0;

    while (i < html.len and count < out_runs.len) {
        const r_tag = findTagOpen(html, i, "ruby") orelse {
            const tail = stripOuterTags(html[i..]);
            if (tail.len > 0) {
                out_runs[count] = .{ .base = tail, .rt = &.{}, .is_ruby = false };
                count += 1;
            }
            break;
        };
        if (r_tag.start > i) {
            const pre = stripOuterTags(html[i..r_tag.start]);
            if (pre.len > 0 and count < out_runs.len) {
                out_runs[count] = .{ .base = pre, .rt = &.{}, .is_ruby = false };
                count += 1;
            }
        }

        const close_ruby = findTagClose(html, r_tag.end, "ruby") orelse {
            i = r_tag.end;
            continue;
        };
        const inner = html[r_tag.end..close_ruby.start];
        count += parseRubyInner(inner, out_runs[count..]);
        i = close_ruby.end;
    }
    return count;
}

/// Lay out parsed ruby runs in horizontal writing mode (`horizontal-tb`).
pub fn layoutRubyHorizontal(
    runs: []const RubyRun,
    cfg: RubyConfig,
    out_glyphs: []RubyGlyph,
) RubyLayoutResult {
    var res = RubyLayoutResult{};
    if (runs.len == 0 or out_glyphs.len == 0 or cfg.base_font_px <= 0) return res;

    var has_any_ruby = false;
    for (runs) |run| {
        if (run.is_ruby and run.rt.len > 0) {
            has_any_ruby = true;
            break;
        }
    }
    const rt_px = cfg.rtFontPx();
    const rt_clearance: i32 = if (has_any_ruby) rt_px + cfg.ruby_gap_px else 0;
    res.upward_clearance_px = rt_clearance;

    const line_left = cfg.margin_left;
    const line_right = cfg.page_w - cfg.margin_right;
    const line_adv = cfg.horizontalLineAdvance(has_any_ruby);
    const page_bottom = cfg.page_h - cfg.margin_bottom;

    var x = line_left;
    var y = cfg.margin_top + rt_clearance;
    var line_idx: u16 = 0;
    var page_idx: u16 = 0;

    for (runs) |run| {
        if (run.is_ruby) {
            const base_w = measureTextSpan(run.base, cfg.base_font_px);
            const rt_w = measureTextSpan(run.rt, rt_px);
            const box_w = @max(base_w, rt_w);

            if (x > line_left and x + box_w > line_right) {
                x = line_left;
                y += line_adv;
                line_idx += 1;
                if (y + cfg.base_font_px > page_bottom) {
                    page_idx += 1;
                    line_idx = 0;
                    y = cfg.margin_top + rt_clearance;
                }
            }

            const base_x0 = x + @divTrunc(box_w - base_w, 2);
            emitHorizontalSpan(run.base, base_x0, y, cfg.base_font_px, false, line_idx, page_idx, out_glyphs, &res);

            if (run.rt.len > 0) {
                const rt_y = y - rt_px - cfg.ruby_gap_px;
                emitHorizontalDistributed(run.rt, x, box_w, rt_y, rt_px, true, line_idx, page_idx, out_glyphs, &res);
            }
            x += box_w;
        } else {
            var pos: usize = 0;
            while (pos < run.base.len) {
                const d = decodeUtf8At(run.base, pos);
                pos += d.len;
                if (d.cp == '\n') {
                    x = line_left;
                    y += line_adv;
                    line_idx += 1;
                    if (y + cfg.base_font_px > page_bottom) {
                        page_idx += 1;
                        line_idx = 0;
                        y = cfg.margin_top + rt_clearance;
                    }
                    continue;
                }
                const adv = charAdvance(d.cp, cfg.base_font_px);
                if (x > line_left and x + adv > line_right) {
                    x = line_left;
                    y += line_adv;
                    line_idx += 1;
                    if (y + cfg.base_font_px > page_bottom) {
                        page_idx += 1;
                        line_idx = 0;
                        y = cfg.margin_top + rt_clearance;
                    }
                }
                pushRubyGlyph(out_glyphs, &res, .{
                    .x = x,
                    .y = y,
                    .font_px = cfg.base_font_px,
                    .codepoint = d.cp,
                    .is_rt = false,
                    .orientation = .upright,
                    .line_or_col = line_idx,
                    .page_index = page_idx,
                });
                x += adv;
            }
        }
    }

    if (res.glyph_count > 0) {
        res.line_or_col_count = @as(usize, line_idx) + 1;
        res.page_count = @as(usize, page_idx) + 1;
    }
    return res;
}

/// Lay out parsed ruby runs in vertical writing mode (`vertical-rl` or `vertical-lr`).
pub fn layoutRubyVertical(
    runs: []const RubyRun,
    cfg: RubyConfig,
    out_glyphs: []RubyGlyph,
) RubyLayoutResult {
    var res = RubyLayoutResult{};
    if (runs.len == 0 or out_glyphs.len == 0 or cfg.base_font_px <= 0) return res;

    const rt_px = cfg.rtFontPx();
    const col_adv = cfg.verticalColumnAdvance();
    if (col_adv <= 0) return res;
    const col_top = cfg.margin_top;
    const col_bottom = cfg.page_h - cfg.margin_bottom;
    const avail_w = cfg.page_w - cfg.margin_left - cfg.margin_right;
    const cols_per_page: usize = if (avail_w >= col_adv) @intCast(@divTrunc(avail_w, col_adv)) else 1;

    var page_idx: u16 = 0;
    var col_idx: usize = 0;
    var y = col_top;
    var last_cp: u21 = 0;

    for (runs) |run| {
        if (run.is_ruby) {
            const base_h = measureVerticalSpan(run.base, cfg.base_font_px);
            const rt_h = measureVerticalSpan(run.rt, rt_px);
            const box_h = @max(base_h, rt_h);

            if (y > col_top and y + box_h > col_bottom) {
                advanceRubyCol(cols_per_page, &page_idx, &col_idx, &y, col_top);
                last_cp = 0;
            }

            const base_x = verticalRubyColumnX(cfg, col_idx);
            const rt_x = base_x + cfg.base_font_px + cfg.ruby_gap_px;

            const base_y0 = y + @divTrunc(box_h - base_h, 2);
            emitVerticalSpan(run.base, base_x, base_y0, cfg.base_font_px, false, cfg, col_idx, page_idx, out_glyphs, &res);

            if (run.rt.len > 0) {
                emitVerticalDistributed(run.rt, rt_x, y, box_h, rt_px, cfg, col_idx, page_idx, out_glyphs, &res);
            }

            y += box_h;
            last_cp = lastCodepoint(run.base);
        } else {
            var pos: usize = 0;
            while (pos < run.base.len) {
                const d = decodeUtf8At(run.base, pos);
                pos += d.len;
                if (d.cp == '\n') {
                    advanceRubyCol(cols_per_page, &page_idx, &col_idx, &y, col_top);
                    last_cp = 0;
                    continue;
                }
                const orient = vert.verticalOrientation(d.cp);
                const adv = if (orient == .upright) cfg.base_font_px else @max(@divTrunc(cfg.base_font_px * 6, 10), 1);

                if (y > col_top and y + adv > col_bottom) {
                    const action = vert.evaluateKinsokuBreak(last_cp, d.cp, cfg.enable_burasage);
                    if (action == .hang_punct) {
                        const bx = verticalRubyColumnX(cfg, col_idx);
                        const vgid = resolveVertSubst(cfg, d.cp);
                        pushRubyGlyph(out_glyphs, &res, .{
                            .x = bx,
                            .y = y,
                            .font_px = cfg.base_font_px,
                            .codepoint = d.cp,
                            .vert_glyph_id = vgid,
                            .is_rt = false,
                            .orientation = orient,
                            .line_or_col = @intCast(col_idx),
                            .page_index = page_idx,
                        });
                        advanceRubyCol(cols_per_page, &page_idx, &col_idx, &y, col_top);
                        last_cp = 0;
                        continue;
                    }
                    advanceRubyCol(cols_per_page, &page_idx, &col_idx, &y, col_top);
                    last_cp = 0;
                }

                if (vert.isLineEndProhibited(d.cp) and y > col_top and y + adv + cfg.base_font_px > col_bottom) {
                    advanceRubyCol(cols_per_page, &page_idx, &col_idx, &y, col_top);
                    last_cp = 0;
                }

                const bx = verticalRubyColumnX(cfg, col_idx);
                const vgid = resolveVertSubst(cfg, d.cp);
                pushRubyGlyph(out_glyphs, &res, .{
                    .x = bx,
                    .y = y,
                    .font_px = cfg.base_font_px,
                    .codepoint = d.cp,
                    .vert_glyph_id = vgid,
                    .is_rt = false,
                    .orientation = orient,
                    .line_or_col = @intCast(col_idx),
                    .page_index = page_idx,
                });
                y += adv;
                last_cp = d.cp;
            }
        }
    }

    if (res.glyph_count > 0) {
        res.page_count = @as(usize, page_idx) + 1;
        res.line_or_col_count = @as(usize, page_idx) * cols_per_page + col_idx + 1;
    }
    return res;
}

/// Convenience dispatcher selecting horizontal or vertical ruby layout from `cfg.writing_mode`.
pub fn layoutRubyHtml(
    html: []const u8,
    cfg: RubyConfig,
    out_glyphs: []RubyGlyph,
) RubyLayoutResult {
    var runs: [512]RubyRun = undefined;
    const n_runs = parseRubyHtml(html, &runs);
    return switch (cfg.writing_mode) {
        .horizontal_tb => layoutRubyHorizontal(runs[0..n_runs], cfg, out_glyphs),
        .vertical_rl, .vertical_lr => layoutRubyVertical(runs[0..n_runs], cfg, out_glyphs),
    };
}

// Internal helpers

fn verticalRubyColumnX(cfg: RubyConfig, col_idx: usize) i32 {
    const col_adv = cfg.verticalColumnAdvance();
    const rt_px = cfg.rtFontPx();
    const track_w = cfg.base_font_px + cfg.ruby_gap_px + rt_px;
    return switch (cfg.writing_mode) {
        .vertical_rl => cfg.page_w - cfg.margin_right - track_w - @as(i32, @intCast(col_idx)) * col_adv,
        .vertical_lr, .horizontal_tb => cfg.margin_left + @as(i32, @intCast(col_idx)) * col_adv,
    };
}

fn advanceRubyCol(cols_per_page: usize, page_idx: *u16, col_idx: *usize, y: *i32, col_top: i32) void {
    col_idx.* += 1;
    if (col_idx.* >= cols_per_page) {
        col_idx.* = 0;
        page_idx.* +|= 1;
    }
    y.* = col_top;
}

fn resolveVertSubst(cfg: RubyConfig, cp: u21) u16 {
    if (!vert.needsVerticalGlyphForm(cp)) return 0;
    if (cfg.vert_subst) |f| return f(cfg.vert_subst_ctx, cp);
    return 0;
}

fn pushRubyGlyph(out: []RubyGlyph, res: *RubyLayoutResult, g: RubyGlyph) void {
    if (res.glyph_count >= out.len) return;
    out[res.glyph_count] = g;
    res.glyph_count += 1;
    if (g.is_rt) res.rt_glyph_count += 1 else res.base_glyph_count += 1;
}

fn emitHorizontalSpan(
    s: []const u8,
    x0: i32,
    y: i32,
    font_px: i32,
    is_rt: bool,
    line_idx: u16,
    page_idx: u16,
    out: []RubyGlyph,
    res: *RubyLayoutResult,
) void {
    var x = x0;
    var pos: usize = 0;
    while (pos < s.len) {
        const d = decodeUtf8At(s, pos);
        pos += d.len;
        pushRubyGlyph(out, res, .{
            .x = x,
            .y = y,
            .font_px = font_px,
            .codepoint = d.cp,
            .is_rt = is_rt,
            .orientation = .upright,
            .line_or_col = line_idx,
            .page_index = page_idx,
        });
        x += charAdvance(d.cp, font_px);
    }
}

fn emitHorizontalDistributed(
    s: []const u8,
    box_x: i32,
    box_w: i32,
    y: i32,
    font_px: i32,
    is_rt: bool,
    line_idx: u16,
    page_idx: u16,
    out: []RubyGlyph,
    res: *RubyLayoutResult,
) void {
    const n_chars = countCodepoints(s);
    const total_w = measureTextSpan(s, font_px);
    if (n_chars == 0) return;
    if (total_w >= box_w or n_chars == 1) {
        const x0 = box_x + @divTrunc(box_w - total_w, 2);
        emitHorizontalSpan(s, x0, y, font_px, is_rt, line_idx, page_idx, out, res);
        return;
    }
    const slack = box_w - total_w;
    const lead = @divTrunc(slack, @as(i32, @intCast(n_chars)) * 2);
    const gap = @divTrunc(slack - 2 * lead, @as(i32, @intCast(n_chars - 1)));
    var x = box_x + lead;
    var pos: usize = 0;
    while (pos < s.len) {
        const d = decodeUtf8At(s, pos);
        pos += d.len;
        pushRubyGlyph(out, res, .{
            .x = x,
            .y = y,
            .font_px = font_px,
            .codepoint = d.cp,
            .is_rt = is_rt,
            .orientation = .upright,
            .line_or_col = line_idx,
            .page_index = page_idx,
        });
        x += charAdvance(d.cp, font_px) + gap;
    }
}

fn emitVerticalSpan(
    s: []const u8,
    x: i32,
    y0: i32,
    font_px: i32,
    is_rt: bool,
    cfg: RubyConfig,
    col_idx: usize,
    page_idx: u16,
    out: []RubyGlyph,
    res: *RubyLayoutResult,
) void {
    var y = y0;
    var pos: usize = 0;
    while (pos < s.len) {
        const d = decodeUtf8At(s, pos);
        pos += d.len;
        const orient = vert.verticalOrientation(d.cp);
        const adv = if (orient == .upright) font_px else @max(@divTrunc(font_px * 6, 10), 1);
        pushRubyGlyph(out, res, .{
            .x = x,
            .y = y,
            .font_px = font_px,
            .codepoint = d.cp,
            .vert_glyph_id = resolveVertSubst(cfg, d.cp),
            .is_rt = is_rt,
            .orientation = orient,
            .line_or_col = @intCast(col_idx),
            .page_index = page_idx,
        });
        y += adv;
    }
}

fn emitVerticalDistributed(
    s: []const u8,
    x: i32,
    box_y: i32,
    box_h: i32,
    font_px: i32,
    cfg: RubyConfig,
    col_idx: usize,
    page_idx: u16,
    out: []RubyGlyph,
    res: *RubyLayoutResult,
) void {
    const n_chars = countCodepoints(s);
    const total_h = measureVerticalSpan(s, font_px);
    if (n_chars == 0) return;
    if (total_h >= box_h or n_chars == 1) {
        const y0 = box_y + @divTrunc(box_h - total_h, 2);
        emitVerticalSpan(s, x, y0, font_px, true, cfg, col_idx, page_idx, out, res);
        return;
    }
    const slack = box_h - total_h;
    const lead = @divTrunc(slack, @as(i32, @intCast(n_chars)) * 2);
    const gap = @divTrunc(slack - 2 * lead, @as(i32, @intCast(n_chars - 1)));
    var y = box_y + lead;
    var pos: usize = 0;
    while (pos < s.len) {
        const d = decodeUtf8At(s, pos);
        pos += d.len;
        const orient = vert.verticalOrientation(d.cp);
        const adv = if (orient == .upright) font_px else @max(@divTrunc(font_px * 6, 10), 1);
        pushRubyGlyph(out, res, .{
            .x = x,
            .y = y,
            .font_px = font_px,
            .codepoint = d.cp,
            .vert_glyph_id = resolveVertSubst(cfg, d.cp),
            .is_rt = true,
            .orientation = orient,
            .line_or_col = @intCast(col_idx),
            .page_index = page_idx,
        });
        y += adv + gap;
    }
}

fn parseRubyInner(inner: []const u8, out_runs: []RubyRun) usize {
    var count: usize = 0;
    var i: usize = 0;
    var pending_base: []const u8 = &.{};

    while (i < inner.len and count < out_runs.len) {
        if (inner[i] == '<') {
            const gt = std.mem.indexOfScalarPos(u8, inner, i, '>') orelse break;
            const tag_body = inner[i + 1 .. gt];
            if (isTagNamed(tag_body, "rp")) {
                if (findTagClose(inner, gt + 1, "rp")) |c| {
                    i = c.end;
                    continue;
                }
                i = gt + 1;
                continue;
            }
            if (isTagNamed(tag_body, "rb")) {
                if (findTagClose(inner, gt + 1, "rb")) |c| {
                    pending_base = trimWs(inner[gt + 1 .. c.start]);
                    i = c.end;
                    continue;
                }
                i = gt + 1;
                continue;
            }
            if (isTagNamed(tag_body, "rt")) {
                if (findTagClose(inner, gt + 1, "rt")) |c| {
                    const rt_text = trimWs(inner[gt + 1 .. c.start]);
                    if (pending_base.len > 0 or rt_text.len > 0) {
                        out_runs[count] = .{ .base = pending_base, .rt = rt_text, .is_ruby = true };
                        count += 1;
                        pending_base = &.{};
                    }
                    i = c.end;
                    continue;
                }
                i = gt + 1;
                continue;
            }
            i = gt + 1;
            continue;
        }
        const next_lt = std.mem.indexOfScalarPos(u8, inner, i, '<') orelse inner.len;
        const seg = trimWs(inner[i..next_lt]);
        if (seg.len > 0) {
            if (pending_base.len > 0 and count < out_runs.len) {
                out_runs[count] = .{ .base = pending_base, .rt = &.{}, .is_ruby = false };
                count += 1;
            }
            pending_base = seg;
        }
        i = next_lt;
    }

    if (pending_base.len > 0 and count < out_runs.len) {
        out_runs[count] = .{ .base = pending_base, .rt = &.{}, .is_ruby = false };
        count += 1;
    }
    return count;
}

const TagSpan = struct { start: usize, end: usize };

fn findTagOpen(html: []const u8, from: usize, name: []const u8) ?TagSpan {
    var i = from;
    while (i < html.len) {
        const lt = std.mem.indexOfScalarPos(u8, html, i, '<') orelse return null;
        const gt = std.mem.indexOfScalarPos(u8, html, lt + 1, '>') orelse return null;
        if (isTagNamed(html[lt + 1 .. gt], name)) {
            return .{ .start = lt, .end = gt + 1 };
        }
        i = gt + 1;
    }
    return null;
}

fn findTagClose(html: []const u8, from: usize, name: []const u8) ?TagSpan {
    var i = from;
    while (i < html.len) {
        const lt = std.mem.indexOfScalarPos(u8, html, i, '<') orelse return null;
        const gt = std.mem.indexOfScalarPos(u8, html, lt + 1, '>') orelse return null;
        const body = trimWs(html[lt + 1 .. gt]);
        if (body.len > 0 and body[0] == '/' and isTagNamed(body[1..], name)) {
            return .{ .start = lt, .end = gt + 1 };
        }
        i = gt + 1;
    }
    return null;
}

fn isTagNamed(body: []const u8, name: []const u8) bool {
    const trimmed = trimWs(body);
    if (trimmed.len < name.len) return false;
    for (0..name.len) |k| {
        const c = trimmed[k];
        const lc = if (c >= 'A' and c <= 'Z') c + 32 else c;
        if (lc != name[k]) return false;
    }
    if (trimmed.len == name.len) return true;
    const next = trimmed[name.len];
    return next == ' ' or next == '\t' or next == '\n' or next == '\r' or next == '/';
}

fn stripOuterTags(s: []const u8) []const u8 {
    var out = s;
    while (out.len > 0 and out[0] == '<') {
        const gt = std.mem.indexOfScalar(u8, out, '>') orelse break;
        out = out[gt + 1 ..];
    }
    while (out.len > 0 and out[out.len - 1] == '>') {
        const lt = std.mem.lastIndexOfScalar(u8, out, '<') orelse break;
        out = out[0..lt];
    }
    return out;
}

fn trimWs(s: []const u8) []const u8 {
    var a: usize = 0;
    var b: usize = s.len;
    while (a < b and (s[a] == ' ' or s[a] == '\t' or s[a] == '\n' or s[a] == '\r')) : (a += 1) {}
    while (b > a and (s[b - 1] == ' ' or s[b - 1] == '\t' or s[b - 1] == '\n' or s[b - 1] == '\r')) : (b -= 1) {}
    return s[a..b];
}

fn decodeUtf8At(s: []const u8, pos: usize) struct { cp: u21, len: usize } {
    if (pos >= s.len) return .{ .cp = 0, .len = 0 };
    const seq = std.unicode.utf8ByteSequenceLength(s[pos]) catch return .{ .cp = s[pos], .len = 1 };
    if (seq > s.len - pos) return .{ .cp = s[pos], .len = 1 };
    const cp = std.unicode.utf8Decode(s[pos .. pos + seq]) catch return .{ .cp = s[pos], .len = 1 };
    return .{ .cp = cp, .len = seq };
}

fn charAdvance(cp: u21, font_px: i32) i32 {
    if (vert.verticalOrientation(cp) == .upright) return font_px;
    return @max(@divTrunc(font_px * 6, 10), 1);
}

fn measureTextSpan(s: []const u8, font_px: i32) i32 {
    var total: i32 = 0;
    var pos: usize = 0;
    while (pos < s.len) {
        const d = decodeUtf8At(s, pos);
        pos += d.len;
        total += charAdvance(d.cp, font_px);
    }
    return total;
}

fn measureVerticalSpan(s: []const u8, font_px: i32) i32 {
    var total: i32 = 0;
    var pos: usize = 0;
    while (pos < s.len) {
        const d = decodeUtf8At(s, pos);
        pos += d.len;
        const orient = vert.verticalOrientation(d.cp);
        total += if (orient == .upright) font_px else @max(@divTrunc(font_px * 6, 10), 1);
    }
    return total;
}

fn countCodepoints(s: []const u8) usize {
    var n: usize = 0;
    var pos: usize = 0;
    while (pos < s.len) {
        const d = decodeUtf8At(s, pos);
        pos += d.len;
        n += 1;
    }
    return n;
}

fn lastCodepoint(s: []const u8) u21 {
    var last: u21 = 0;
    var pos: usize = 0;
    while (pos < s.len) {
        const d = decodeUtf8At(s, pos);
        pos += d.len;
        last = d.cp;
    }
    return last;
}

test "reflow_ruby guards truncated utf8, unclosed tags and non-positive column advance" {
    const testing = std.testing;
    const trunc = [_]u8{ 0xE6, 0x97 };
    const d = decodeUtf8At(&trunc, 0);
    try testing.expectEqual(@as(usize, 1), d.len);
    try testing.expectEqual(@as(u21, 0xE6), d.cp);

    var runs: [8]RubyRun = undefined;
    const n = parseRubyHtml("plain<ruby>unclosed", &runs);
    try testing.expectEqual(@as(usize, 2), n);
    try testing.expectEqualStrings("plain", runs[0].base);
    try testing.expectEqualStrings("unclosed", runs[1].base);
    try testing.expect(!runs[1].is_ruby);

    var glyphs: [16]RubyGlyph = undefined;
    const res = layoutRubyVertical(runs[0..n], .{
        .writing_mode = .vertical_rl,
        .base_font_px = 12,
        .ruby_gap_px = -10,
        .line_gap_px = -10,
    }, &glyphs);
    try testing.expectEqual(@as(usize, 0), res.glyph_count);
}

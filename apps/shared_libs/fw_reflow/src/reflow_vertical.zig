// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Japanese/CJK vertical writing mode (`vertical-rl`), JIS X 4051 kinsoku shori
//! line-break rules, and tate-chu-yoko (`縦中横`) numeral layout (RA8FW-1775).
//!
//! Pure freestanding Zig, zero heap allocation.
//! - Columns progress right-to-left for `vertical-rl` (or left-to-right for `vertical-lr`)
//! - Glyphs flow top-to-bottom inside each column
//! - Supports JIS X 4051 gyoto kinsoku (line-start prohibited), gyomatsu kinsoku
//!   (line-end prohibited), bunri kinshi (inseparable pairs), and burasage
//!   (hanging punctuation for `、` / `。`)
//! - Detects automatic 2-digit (or configured `digits N`) numerals and explicit
//!   tate-chu-yoko runs (`text-combine-upright`), setting them side-by-side in a 1-em cell
//! - Optional `VertSubstFn` hook maps punctuation/brackets through OpenType `vert`/`vrt2`.

const std = @import("std");

pub const WritingMode = enum(u2) {
    horizontal_tb = 0,
    vertical_rl = 1,
    vertical_lr = 2,
};

pub const TextCombineUpright = enum(u3) {
    none = 0,
    all = 1,
    digits_2 = 2,
    digits_3 = 3,
    digits_4 = 4,

    pub fn maxDigits(self: TextCombineUpright) usize {
        return switch (self) {
            .none => 0,
            .all => 4,
            .digits_2 => 2,
            .digits_3 => 3,
            .digits_4 => 4,
        };
    }
};

pub const GlyphOrientation = enum(u2) {
    upright = 0,
    rotated_90_cw = 1,
    tate_chu_yoko = 2,
};

pub const KinsokuAction = enum(u2) {
    normal = 0,
    hang_punct = 1,
    push_out_prev = 2,
    push_cur_to_next = 3,
};

/// Optional callback resolving a Unicode codepoint to its OpenType vertical
/// substituted glyph ID (`vrt2` / `vert`). Return `0` if unchanged / unmapped.
pub const VertSubstFn = *const fn (ctx: ?*anyopaque, cp: u21) u16;

/// Configuration for vertical column-flow layout.
pub const VerticalConfig = struct {
    writing_mode: WritingMode = .vertical_rl,
    page_w: i32 = 480,
    page_h: i32 = 640,
    margin_top: i32 = 24,
    margin_bottom: i32 = 24,
    margin_left: i32 = 24,
    margin_right: i32 = 24,
    font_px: i32 = 24,
    column_gap_px: i32 = 12,
    char_gap_px: i32 = 0,
    enable_burasage: bool = true,
    tate_chu_yoko: TextCombineUpright = .digits_2,
    vert_subst: ?VertSubstFn = null,
    vert_subst_ctx: ?*anyopaque = null,

    pub inline fn columnAdvance(self: VerticalConfig) i32 {
        return self.font_px + self.column_gap_px;
    }

    pub inline fn columnTop(self: VerticalConfig) i32 {
        return self.margin_top;
    }

    pub inline fn columnBottom(self: VerticalConfig) i32 {
        return self.page_h - self.margin_bottom;
    }
};

/// Single positioned glyph emitted by vertical CJK layout.
pub const VerticalGlyph = struct {
    x: i32,
    y: i32,
    width: i32,
    height: i32,
    codepoint: u21,
    vert_glyph_id: u16,
    orientation: GlyphOrientation,
    col_index: u16,
    page_index: u16,
    tcy_index: u8,
    tcy_count: u8,
    hanging: bool,
    uses_vert_form: bool,
};

/// Summary returned by `layoutVerticalText`.
pub const VerticalLayoutResult = struct {
    glyph_count: usize = 0,
    column_count: usize = 0,
    page_count: usize = 0,
    kinsoku_adjustments: usize = 0,
    tcy_clusters: usize = 0,
};

/// Parse CSS `writing-mode` property value (case-insensitive, trimmed).
pub fn parseWritingMode(raw: []const u8) ?WritingMode {
    const val = trimAscii(raw);
    if (eqlIgnoreCase(val, "horizontal-tb")) return .horizontal_tb;
    if (eqlIgnoreCase(val, "vertical-rl") or eqlIgnoreCase(val, "tb-rl")) return .vertical_rl;
    if (eqlIgnoreCase(val, "vertical-lr") or eqlIgnoreCase(val, "tb-lr")) return .vertical_lr;
    return null;
}

/// Parse CSS `text-combine-upright` property value.
pub fn parseTextCombineUpright(raw: []const u8) TextCombineUpright {
    const val = trimAscii(raw);
    if (eqlIgnoreCase(val, "all")) return .all;
    if (eqlIgnoreCase(val, "digits") or eqlIgnoreCase(val, "digits 2")) return .digits_2;
    if (eqlIgnoreCase(val, "digits 3")) return .digits_3;
    if (eqlIgnoreCase(val, "digits 4")) return .digits_4;
    return .none;
}

/// JIS X 4051 gyoto kinsoku (行頭禁則文字): prohibited at start of a line/column.
pub fn isLineStartProhibited(cp: u21) bool {
    return switch (cp) {
        ')', ']', '}', 0x3009, 0x300B, 0x300D, 0x300F, 0x3011, 0x3015, 0x3017, 0x3019, 0x301B, 0x301E, 0x301F, 0xFF09, 0xFF3D, 0xFF5D, 0xFF60 => true,
        ',', '.', ':', ';', '!', '?', 0x3001, 0x3002, 0xFF0C, 0xFF0E, 0xFF1A, 0xFF1B, 0xFF01, 0xFF1F, 0x30FB, 0x2026, 0x2025, 0x301C, 0xFF5E => true,
        0x30FC, 0x3005, 0x303B, 0x309D, 0x309E, 0x30FD, 0x30FE => true,
        0x3041, 0x3043, 0x3045, 0x3047, 0x3049, 0x3063, 0x3083, 0x3085, 0x3087, 0x308E, 0x3095, 0x3096 => true,
        0x30A1, 0x30A3, 0x30A5, 0x30A7, 0x30A9, 0x30C3, 0x30E3, 0x30E5, 0x30E7, 0x30EE, 0x30F5, 0x30F6 => true,
        else => false,
    };
}

/// JIS X 4051 gyomatsu kinsoku (行末禁則文字): prohibited at end of a line/column.
pub fn isLineEndProhibited(cp: u21) bool {
    return switch (cp) {
        '(', '[', '{', 0x3008, 0x300A, 0x300C, 0x300E, 0x3010, 0x3014, 0x3016, 0x3018, 0x301A, 0x301D, 0xFF08, 0xFF3B, 0xFF5B, 0xFF5F => true,
        '$', 0x00A3, 0x00A5, 0x20AC, 0xFFE5 => true,
        else => false,
    };
}

/// JIS X 4051 bunri kinshi (分離禁止文字): must not be split across lines.
pub fn isInseparable(cp: u21) bool {
    return switch (cp) {
        0x2014, 0x2015, 0x2025, 0x2026 => true,
        else => false,
    };
}

/// JIS X 4051 burasage (ぶら下げ組): punctuation allowed to hang past column end.
pub fn isBurasagePunct(cp: u21) bool {
    return switch (cp) {
        0x3001, 0x3002, 0xFF0C, 0xFF0E => true,
        else => false,
    };
}

/// True if `cp` should request OpenType `vert` / `vrt2` alternate glyph in vertical mode.
pub fn needsVerticalGlyphForm(cp: u21) bool {
    return switch (cp) {
        0x3001, 0x3002, 0x3008...0x3011, 0x3014...0x301C, 0x30FC => true,
        0x2014, 0x2015, 0x2025, 0x2026, 0xFF08, 0xFF09, 0xFF3B, 0xFF3D, 0xFF5B, 0xFF5D, 0xFF5E => true,
        else => false,
    };
}

/// UAX #50 vertical glyph orientation for `cp`.
pub fn verticalOrientation(cp: u21) GlyphOrientation {
    if ((cp >= 0x3000 and cp <= 0x30FF) or
        (cp >= 0x31F0 and cp <= 0x31FF) or
        (cp >= 0x3400 and cp <= 0x4DBF) or
        (cp >= 0x4E00 and cp <= 0x9FFF) or
        (cp >= 0xF900 and cp <= 0xFAFF) or
        (cp >= 0xFF01 and cp <= 0xFF60) or
        (cp >= 0x20000 and cp <= 0x2A6DF))
    {
        return .upright;
    }
    if (cp == 0x2014 or cp == 0x2025 or cp == 0x2026) return .upright;
    return .rotated_90_cw;
}

/// Decide JIS X 4051 kinsoku action when breaking before `next_cp`, given the
/// previous character `prev_cp` at the end of the current line/column.
pub fn evaluateKinsokuBreak(prev_cp: u21, next_cp: u21, enable_burasage: bool) KinsokuAction {
    if (isLineStartProhibited(next_cp)) {
        if (enable_burasage and isBurasagePunct(next_cp)) {
            return .hang_punct;
        }
        return .push_out_prev;
    }
    if (isLineEndProhibited(prev_cp)) {
        return .push_out_prev;
    }
    if (isInseparable(prev_cp) and prev_cp == next_cp) {
        return .push_out_prev;
    }
    return .normal;
}

/// Compute column X coordinate for `col_index` on a page.
pub fn columnX(cfg: VerticalConfig, col_index: usize) i32 {
    const col_adv = cfg.columnAdvance();
    return switch (cfg.writing_mode) {
        .vertical_rl => cfg.page_w - cfg.margin_right - cfg.font_px - @as(i32, @intCast(col_index)) * col_adv,
        .vertical_lr => cfg.margin_left + @as(i32, @intCast(col_index)) * col_adv,
        .horizontal_tb => cfg.margin_left + @as(i32, @intCast(col_index)) * col_adv,
    };
}

/// Compute maximum columns fitting horizontally across one page.
pub fn maxColumnsPerPage(cfg: VerticalConfig) usize {
    if (cfg.font_px <= 0) return 1;
    const avail: i64 = @as(i64, cfg.page_w) - @as(i64, cfg.margin_left) - @as(i64, cfg.margin_right);
    if (avail < cfg.font_px) return 1;
    const step: i64 = @max(@as(i64, cfg.columnAdvance()), 1);
    const cols: i64 = @divTrunc(avail - @as(i64, cfg.font_px), step) + 1;
    return @intCast(@max(cols, 1));
}

const TokenUnit = struct {
    cps: [4]u21 = @splat(0),
    len: u8 = 0,
    is_tcy: bool = false,
    is_newline: bool = false,
};

/// Lay out UTF-8 text in `vertical-rl` (or `vertical-lr`) mode with JIS X 4051
/// kinsoku shori and automatic tate-chu-yoko numeral combination. Zero heap.
pub fn layoutVerticalText(
    text: []const u8,
    cfg: VerticalConfig,
    out_glyphs: []VerticalGlyph,
) VerticalLayoutResult {
    var result = VerticalLayoutResult{};
    if (text.len == 0 or out_glyphs.len == 0 or cfg.font_px <= 0) return result;

    var units: [2048]TokenUnit = undefined;
    const unit_count = decodeVerticalUnits(text, cfg.tate_chu_yoko, &units);
    if (unit_count == 0) return result;

    const col_top = cfg.columnTop();
    const col_bottom = cfg.columnBottom();
    const cols_per_page = maxColumnsPerPage(cfg);

    var page_idx: u16 = 0;
    var col_idx: usize = 0;
    var y: i32 = col_top;
    var col_start_glyph: usize = 0;
    var last_emitted_unit_cp: u21 = 0;
    var has_col_content = false;

    var ui: usize = 0;
    while (ui < unit_count) {
        const unit = units[ui];
        if (unit.is_newline) {
            advanceColumn(cfg, cols_per_page, &page_idx, &col_idx, &y, &col_start_glyph, result.glyph_count, &has_col_content);
            last_emitted_unit_cp = 0;
            ui += 1;
            continue;
        }

        const primary_cp = unit.cps[0];
        const cell_h = unitAdvance(unit, cfg);

        if (has_col_content and y + cell_h > col_bottom) {
            const action = if (!unit.is_tcy)
                evaluateKinsokuBreak(last_emitted_unit_cp, primary_cp, cfg.enable_burasage)
            else
                .normal;

            if (action == .hang_punct) {
                emitUnit(unit, cfg, page_idx, col_idx, y, true, out_glyphs, &result);
                result.kinsoku_adjustments += 1;
                advanceColumn(cfg, cols_per_page, &page_idx, &col_idx, &y, &col_start_glyph, result.glyph_count, &has_col_content);
                last_emitted_unit_cp = 0;
                ui += 1;
                continue;
            }

            if (action == .push_out_prev and result.glyph_count > col_start_glyph) {
                const prev_count = trailingClusterCount(out_glyphs[col_start_glyph..result.glyph_count]);
                if (prev_count <= 4 and result.glyph_count - col_start_glyph > prev_count) {
                    const saved_start = result.glyph_count - prev_count;
                    var saved: [4]VerticalGlyph = undefined;
                    for (0..prev_count) |k| saved[k] = out_glyphs[saved_start + k];
                    result.glyph_count = saved_start;
                    result.kinsoku_adjustments += 1;

                    advanceColumn(cfg, cols_per_page, &page_idx, &col_idx, &y, &col_start_glyph, result.glyph_count, &has_col_content);

                    const cx = columnX(cfg, col_idx);
                    for (0..prev_count) |k| {
                        if (result.glyph_count < out_glyphs.len) {
                            var g = saved[k];
                            const tcy_w = if (g.tcy_count > 1) @max(@divTrunc(cfg.font_px, @as(i32, g.tcy_count)), 1) else cfg.font_px;
                            g.x = if (g.tcy_count > 1) cx + @as(i32, g.tcy_index) * tcy_w else cx;
                            g.y = y;
                            g.col_index = @intCast(col_idx);
                            g.page_index = page_idx;
                            out_glyphs[result.glyph_count] = g;
                            result.glyph_count += 1;
                        }
                    }
                    y += saved[0].height + cfg.char_gap_px;
                    has_col_content = true;
                    last_emitted_unit_cp = saved[0].codepoint;
                    continue;
                }
            }

            advanceColumn(cfg, cols_per_page, &page_idx, &col_idx, &y, &col_start_glyph, result.glyph_count, &has_col_content);
            last_emitted_unit_cp = 0;
        }

        if (!unit.is_tcy and isLineEndProhibited(primary_cp) and has_col_content and y + cell_h + cfg.font_px > col_bottom) {
            result.kinsoku_adjustments += 1;
            advanceColumn(cfg, cols_per_page, &page_idx, &col_idx, &y, &col_start_glyph, result.glyph_count, &has_col_content);
            last_emitted_unit_cp = 0;
        }

        emitUnit(unit, cfg, page_idx, col_idx, y, false, out_glyphs, &result);
        y += cell_h + cfg.char_gap_px;
        has_col_content = true;
        last_emitted_unit_cp = primary_cp;
        ui += 1;
    }

    if (result.glyph_count > 0) {
        result.page_count = @as(usize, page_idx) + 1;
        result.column_count = @as(usize, page_idx) * cols_per_page + col_idx + 1;
    }
    return result;
}

fn advanceColumn(
    cfg: VerticalConfig,
    cols_per_page: usize,
    page_idx: *u16,
    col_idx: *usize,
    y: *i32,
    col_start_glyph: *usize,
    cur_glyph_count: usize,
    has_col_content: *bool,
) void {
    col_idx.* += 1;
    if (col_idx.* >= cols_per_page) {
        col_idx.* = 0;
        page_idx.* +|= 1;
    }
    y.* = cfg.columnTop();
    col_start_glyph.* = cur_glyph_count;
    has_col_content.* = false;
}

fn unitAdvance(unit: TokenUnit, cfg: VerticalConfig) i32 {
    if (unit.is_tcy) return cfg.font_px;
    const orient = verticalOrientation(unit.cps[0]);
    return switch (orient) {
        .upright, .tate_chu_yoko => cfg.font_px,
        .rotated_90_cw => @max(@divTrunc(cfg.font_px * 6, 10), 1),
    };
}

fn trailingClusterCount(slice: []const VerticalGlyph) usize {
    if (slice.len == 0) return 0;
    const last = slice[slice.len - 1];
    if (last.orientation == .tate_chu_yoko and last.tcy_count > 1 and slice.len >= last.tcy_count) {
        return last.tcy_count;
    }
    return 1;
}

fn emitUnit(
    unit: TokenUnit,
    cfg: VerticalConfig,
    page_idx: u16,
    col_idx: usize,
    y: i32,
    hanging: bool,
    out_glyphs: []VerticalGlyph,
    result: *VerticalLayoutResult,
) void {
    const cx = columnX(cfg, col_idx);
    if (unit.is_tcy and unit.len > 0) {
        const cnt: i32 = @intCast(unit.len);
        const sub_w = @max(@divTrunc(cfg.font_px, cnt), 1);
        const total_w = sub_w * cnt;
        const x_off = @divTrunc(cfg.font_px - total_w, 2);
        result.tcy_clusters += 1;
        for (0..unit.len) |k| {
            if (result.glyph_count >= out_glyphs.len) break;
            out_glyphs[result.glyph_count] = .{
                .x = cx + x_off + @as(i32, @intCast(k)) * sub_w,
                .y = y,
                .width = sub_w,
                .height = cfg.font_px,
                .codepoint = unit.cps[k],
                .vert_glyph_id = 0,
                .orientation = .tate_chu_yoko,
                .col_index = @intCast(col_idx),
                .page_index = page_idx,
                .tcy_index = @intCast(k),
                .tcy_count = unit.len,
                .hanging = false,
                .uses_vert_form = false,
            };
            result.glyph_count += 1;
        }
        return;
    }

    if (result.glyph_count >= out_glyphs.len) return;
    const cp = unit.cps[0];
    const orient = verticalOrientation(cp);
    const wants_vert = needsVerticalGlyphForm(cp);
    const v_gid: u16 = if (wants_vert) blk: {
        if (cfg.vert_subst) |f| break :blk f(cfg.vert_subst_ctx, cp);
        break :blk 0;
    } else 0;
    const adv_h = unitAdvance(unit, cfg);

    out_glyphs[result.glyph_count] = .{
        .x = cx,
        .y = y,
        .width = cfg.font_px,
        .height = adv_h,
        .codepoint = cp,
        .vert_glyph_id = v_gid,
        .orientation = orient,
        .col_index = @intCast(col_idx),
        .page_index = page_idx,
        .tcy_index = 0,
        .tcy_count = 1,
        .hanging = hanging,
        .uses_vert_form = wants_vert,
    };
    result.glyph_count += 1;
}

fn decodeVerticalUnits(text: []const u8, tcy_mode: TextCombineUpright, out: []TokenUnit) usize {
    const max_tcy = tcy_mode.maxDigits();
    var count: usize = 0;
    var i: usize = 0;

    while (i < text.len and count < out.len) {
        if (text[i] == '\r') {
            i += 1;
            continue;
        }
        if (text[i] == '\n') {
            out[count] = .{ .is_newline = true };
            count += 1;
            i += 1;
            continue;
        }

        if (max_tcy >= 2 and isAsciiDigit(text[i])) {
            var end = i;
            while (end < text.len and isAsciiDigit(text[end])) : (end += 1) {}
            const run_len = end - i;
            if (run_len >= 2 and run_len <= max_tcy) {
                var u = TokenUnit{ .len = @intCast(run_len), .is_tcy = true };
                for (0..run_len) |k| u.cps[k] = text[i + k];
                out[count] = u;
                count += 1;
                i = end;
                continue;
            }
            while (i < end and count < out.len) : (i += 1) {
                out[count] = .{ .cps = .{ text[i], 0, 0, 0 }, .len = 1 };
                count += 1;
            }
            continue;
        }

        if (max_tcy >= 2 and (text[i] == '!' or text[i] == '?') and text.len - i >= 2 and (text[i + 1] == '!' or text[i + 1] == '?')) {
            out[count] = .{ .cps = .{ text[i], text[i + 1], 0, 0 }, .len = 2, .is_tcy = true };
            count += 1;
            i += 2;
            continue;
        }

        const seq_len = std.unicode.utf8ByteSequenceLength(text[i]) catch 1;
        const cp: u21 = if (seq_len <= text.len - i)
            (std.unicode.utf8Decode(text[i .. i + seq_len]) catch text[i])
        else
            text[i];
        i += @min(seq_len, text.len - i);

        out[count] = .{ .cps = .{ cp, 0, 0, 0 }, .len = 1 };
        count += 1;
    }
    return count;
}

inline fn isAsciiDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

fn trimAscii(s: []const u8) []const u8 {
    var a: usize = 0;
    var b: usize = s.len;
    while (a < b and (s[a] == ' ' or s[a] == '\t' or s[a] == '\n' or s[a] == '\r')) : (a += 1) {}
    while (b > a and (s[b - 1] == ' ' or s[b - 1] == '\t' or s[b - 1] == '\n' or s[b - 1] == '\r')) : (b -= 1) {}
    return s[a..b];
}

fn eqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        const la = if (ca >= 'A' and ca <= 'Z') ca + 32 else ca;
        const lb = if (cb >= 'A' and cb <= 'Z') cb + 32 else cb;
        if (la != lb) return false;
    }
    return true;
}

test "reflow_vertical guards truncated utf8 and extreme margins" {
    const testing = std.testing;
    try testing.expectEqual(@as(usize, 1), maxColumnsPerPage(.{
        .page_w = 100,
        .margin_left = std.math.maxInt(i32),
        .margin_right = std.math.maxInt(i32),
        .font_px = 24,
    }));
    var glyphs: [16]VerticalGlyph = undefined;
    const trunc = [_]u8{ '!', '!', 0xE3, 0x81 };
    const res = layoutVerticalText(&trunc, .{}, &glyphs);
    try testing.expectEqual(@as(usize, 3), res.glyph_count);
    try testing.expectEqual(@as(usize, 1), res.tcy_clusters);
}

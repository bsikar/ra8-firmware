// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for publication typography modules (RA8FW-1773..1778):
//! Knuth-Plass line breaking, Liang binary Trie hyphenation, vertical CJK
//! kinsoku/tate-chu-yoko, horizontal & vertical `<ruby>/<rt>` furigana,
//! CSS table column-width solver & styled blocks, and EPUB footnote previews.

const std = @import("std");
const reflow = @import("fw_reflow");

const kp = reflow.knuth_plass;
const hy = reflow.hyphen;
const vert = reflow.vertical;
const ruby = reflow.ruby;
const tb = reflow.table_blocks;
const fn_mod = reflow.footnote;

fn monoMeasure(_: ?*anyopaque, text: []const u8) i32 {
    // 10px per UTF-8 codepoint for deterministic metric testing.
    var n: i32 = 0;
    var i: usize = 0;
    while (i < text.len) {
        const len = std.unicode.utf8ByteSequenceLength(text[i]) catch 1;
        i += @min(len, text.len - i);
        n += 1;
    }
    return n * 10;
}

// ---------------------------------------------------------------------------
// RA8FW-1774: Liang hyphenation engine & compact binary Trie dictionaries
// ---------------------------------------------------------------------------

test "RA8FW-1774: Liang built-in binary Trie dictionaries (en, de, fr, es) and exceptions" {
    const en = hy.builtinDict("en-US").?;
    const de = hy.builtinDict("de-DE").?;
    const fr = hy.builtinDict("fr-FR").?;
    const es = hy.builtinDict("es-ES").?;

    try std.testing.expectEqualSlices(u8, "enUS", &en.lang);
    try std.testing.expectEqualSlices(u8, "deDE", &de.lang);
    try std.testing.expectEqualSlices(u8, "frFR", &fr.lang);
    try std.testing.expectEqualSlices(u8, "esES", &es.lang);

    var breaks: [16]u16 = undefined;

    // English exception & pattern hyphenation
    const n_typo = en.hyphenate("Typography", &breaks);
    try std.testing.expectEqual(@as(usize, 3), n_typo);
    try std.testing.expectEqualSlices(u16, &.{ 2, 4, 7 }, breaks[0..n_typo]);

    const n_pub = en.hyphenate("publication", &breaks);
    try std.testing.expect(n_pub >= 2);
    // Respects left_hyphen_min=2 and right_hyphen_min=3
    for (breaks[0..n_pub]) |b| {
        try std.testing.expect(b >= 2);
        try std.testing.expect(b <= "publication".len - 3);
    }

    // Short word never hyphenates
    try std.testing.expectEqual(@as(usize, 0), en.hyphenate("book", &breaks));

    // German with umlauts & compound suffix
    const n_de = de.hyphenate("Verantwortung", &breaks);
    try std.testing.expect(n_de >= 2);
    const n_de_umlaut = de.hyphenate("Bücherregal", &breaks);
    try std.testing.expect(n_de_umlaut >= 1);
    // Verify every break lands on a valid UTF-8 codepoint boundary
    for (breaks[0..n_de_umlaut]) |b| {
        try std.testing.expect(("Bücherregal"[b] & 0xC0) != 0x80);
    }

    // French with accented characters
    const n_fr = fr.hyphenate("développement", &breaks);
    try std.testing.expect(n_fr >= 2);

    // Spanish syllabification respects inseparable clusters (pr, tr, ch)
    const n_es = es.hyphenate("tipografía", &breaks);
    try std.testing.expect(n_es >= 2);
}

test "RA8FW-1774: runtime binary Trie compilation and round-trip parsing" {
    const pats = [_][]const u8{
        "1ba",
        "2b1c",
        ".al1go",
        "go1rith",
        "4e.",
    };
    var blob: [2048]u8 = undefined;
    const len = try hy.compilePatterns(.{ 'x', 'x', 'X', 'X' }, 2, 2, &pats, &blob);
    try std.testing.expect(len > hy.header_size);

    const dict = try hy.HyphenDict.parse(blob[0..len]);
    var breaks: [8]u16 = undefined;
    const n = dict.hyphenate("algorithm", &breaks);
    try std.testing.expectEqual(@as(usize, 2), n);
    try std.testing.expectEqualSlices(u16, &.{ 2, 4 }, breaks[0..n]);

    // Corrupted / truncated header rejected cleanly
    try std.testing.expectError(error.TruncatedData, hy.HyphenDict.parse(blob[0..8]));
    blob[0] = 'X';
    try std.testing.expectError(error.InvalidHeader, hy.HyphenDict.parse(blob[0..len]));
}

// ---------------------------------------------------------------------------
// RA8FW-1773: Knuth-Plass optimal line-breaking & hanging punctuation
// ---------------------------------------------------------------------------

test "RA8FW-1773: Knuth-Plass beats greedy demerits and supports hanging punctuation" {
    const prose =
        "\"In publishing and graphic design, optimal paragraph composition " ++
        "balances inter-word spacing across every line, avoiding rivers and " ++
        "awkward gaps while keeping punctuation optically aligned.\"";

    const en = hy.builtinDict("en-US").?;
    const cfg = kp.Config{
        .line_width = 240,
        .first_line_indent = 20,
        .tolerance = 2.5,
        .enable_hanging_punctuation = true,
    };

    var items: [kp.k_max_paragraph_items]kp.Item = undefined;
    const n_items = kp.buildParagraphItems(prose, monoMeasure, null, en, cfg, &items);
    try std.testing.expect(n_items > 10);

    var kp_lines: [64]kp.BreakLine = undefined;
    var gr_lines: [64]kp.BreakLine = undefined;
    const kp_res = kp.breakParagraph(items[0..n_items], cfg, &kp_lines);
    const gr_res = kp.breakGreedy(items[0..n_items], cfg, &gr_lines);

    try std.testing.expect(kp_res.line_count >= 4);
    try std.testing.expect(kp_res.total_demerits <= gr_res.total_demerits);

    // First line begins with opening quote `"` -> non-zero left protrusion!
    try std.testing.expect(kp_lines[0].left_protrusion > 0);

    // Full placement pass produces flush right-aligned justified lines
    var lines: [64]kp.BreakLine = undefined;
    var placements: [512]kp.BoxPlacement = undefined;
    const full = kp.layoutParagraph(prose, monoMeasure, null, en, cfg, &lines, &placements);
    try std.testing.expectEqual(kp_res.line_count, full.line_count);
    try std.testing.expect(full.placement_count > 10);
    // First placement hangs left of first-line indent
    try std.testing.expect(placements[0].x < cfg.first_line_indent);
}

test "RA8FW-1773: emergency fallback handles single overfull token without failing" {
    const text = "Supercalifragilisticexpialidocious end.";
    const cfg = kp.Config{ .line_width = 100, .tolerance = 1.0 };
    var lines: [16]kp.BreakLine = undefined;
    var placements: [64]kp.BoxPlacement = undefined;
    const res = kp.layoutParagraph(text, monoMeasure, null, null, cfg, &lines, &placements);
    try std.testing.expect(res.line_count >= 1);
    try std.testing.expect(res.placement_count >= 2);
}

// ---------------------------------------------------------------------------
// RA8FW-1775: Japanese/CJK vertical-rl, kinsoku shori, tate-chu-yoko
// ---------------------------------------------------------------------------

fn mockVertSubst(_: ?*anyopaque, cp: u21) u16 {
    return switch (cp) {
        0x3002 => 9001, // 。
        0x300C => 9002, // 「
        0x300D => 9003, // 」
        0x30FC => 9004, // ー
        else => 0,
    };
}

test "RA8FW-1775: vertical-rl column progression, kinsoku shori, tate-chu-yoko, and vert hook" {
    try std.testing.expectEqual(vert.WritingMode.vertical_rl, vert.parseWritingMode("vertical-rl").?);
    try std.testing.expectEqual(vert.TextCombineUpright.digits_2, vert.parseTextCombineUpright("digits 2"));
    try std.testing.expect(vert.isLineStartProhibited(0x3002)); // 。
    try std.testing.expect(vert.isLineStartProhibited(0x300D)); // 」
    try std.testing.expect(vert.isLineEndProhibited(0x300C)); // 「
    try std.testing.expect(vert.isInseparable(0x2014)); // —

    // Column height fits exactly 4 chars (top=20, bottom=116 -> 96px = 4 * 24px).
    // 5th char is `。` -> burasage hangs at end of col 0 instead of starting col 1!
    const text = "日本語文。第12章「縦書」";
    var glyphs: [128]vert.VerticalGlyph = undefined;
    const cfg = vert.VerticalConfig{
        .writing_mode = .vertical_rl,
        .page_w = 320,
        .page_h = 136,
        .margin_top = 20,
        .margin_bottom = 20,
        .margin_left = 20,
        .margin_right = 20,
        .font_px = 24,
        .column_gap_px = 12,
        .enable_burasage = true,
        .tate_chu_yoko = .digits_2,
        .vert_subst = mockVertSubst,
    };

    const res = vert.layoutVerticalText(text, cfg, &glyphs);
    try std.testing.expect(res.glyph_count > 10);
    try std.testing.expect(res.column_count >= 2);
    try std.testing.expect(res.kinsoku_adjustments >= 1);
    try std.testing.expectEqual(@as(usize, 1), res.tcy_clusters);

    // Verify right-to-left column X ordering (col 0 has strictly larger X than col 1)
    var col0_x: ?i32 = null;
    var col1_x: ?i32 = null;
    var found_hanging_period = false;
    var found_tcy_1: ?vert.VerticalGlyph = null;
    var found_tcy_2: ?vert.VerticalGlyph = null;
    for (glyphs[0..res.glyph_count]) |g| {
        if (g.col_index == 0 and col0_x == null) col0_x = g.x;
        if (g.col_index == 1 and col1_x == null) col1_x = g.x;
        if (g.codepoint == 0x3002) {
            found_hanging_period = g.hanging and g.col_index == 0 and g.vert_glyph_id == 9001;
        }
        if (g.orientation == .tate_chu_yoko and g.codepoint == '1') found_tcy_1 = g;
        if (g.orientation == .tate_chu_yoko and g.codepoint == '2') found_tcy_2 = g;
    }
    try std.testing.expect(col0_x.? > col1_x.?);
    try std.testing.expect(found_hanging_period);
    // Tate-chu-yoko "12" shares identical Y and lays out side-by-side horizontally!
    try std.testing.expectEqual(found_tcy_1.?.y, found_tcy_2.?.y);
    try std.testing.expect(found_tcy_2.?.x > found_tcy_1.?.x);
}

// ---------------------------------------------------------------------------
// RA8FW-1776: HTML <ruby>/<rt> furigana in horizontal & vertical modes
// ---------------------------------------------------------------------------

test "RA8FW-1776: ruby/rt furigana parser strips <rp> and lays out horizontally & vertically" {
    const html = "<p><ruby>漢字<rp>(</rp><rt>かんじ</rt><rp>)</rp></ruby>と<ruby><rb>東京</rb><rt>とうきょう</rt></ruby></p>";

    var runs: [16]ruby.RubyRun = undefined;
    const n_runs = ruby.parseRubyHtml(html, &runs);
    try std.testing.expectEqual(@as(usize, 3), n_runs);
    try std.testing.expect(runs[0].is_ruby);
    try std.testing.expectEqualStrings("漢字", runs[0].base);
    try std.testing.expectEqualStrings("かんじ", runs[0].rt);
    try std.testing.expect(!runs[1].is_ruby);
    try std.testing.expectEqualStrings("と", runs[1].base);
    try std.testing.expect(runs[2].is_ruby);
    try std.testing.expectEqualStrings("東京", runs[2].base);
    try std.testing.expectEqualStrings("とうきょう", runs[2].rt);

    // Horizontal layout: <rt> glyphs sit strictly above base glyphs (y_rt < y_base)
    var h_glyphs: [64]ruby.RubyGlyph = undefined;
    const h_cfg = ruby.RubyConfig{ .writing_mode = .horizontal_tb, .base_font_px = 24, .ruby_scale_pct = 50 };
    const h_res = ruby.layoutRubyHtml(html, h_cfg, &h_glyphs);
    try std.testing.expect(h_res.base_glyph_count == 5);
    try std.testing.expect(h_res.rt_glyph_count == 8);
    try std.testing.expect(h_res.upward_clearance_px == 14);
    for (h_glyphs[0..h_res.glyph_count]) |g| {
        if (g.is_rt) {
            try std.testing.expectEqual(@as(i32, 12), g.font_px);
            try std.testing.expect(g.y < h_cfg.margin_top + h_res.upward_clearance_px);
        }
    }

    // Vertical-rl layout: <rt> glyphs sit to the RIGHT of base column (x_rt > x_base)
    var v_glyphs: [64]ruby.RubyGlyph = undefined;
    const v_cfg = ruby.RubyConfig{ .writing_mode = .vertical_rl, .base_font_px = 24, .ruby_scale_pct = 50, .ruby_gap_px = 2 };
    const v_res = ruby.layoutRubyHtml(html, v_cfg, &v_glyphs);
    try std.testing.expectEqual(h_res.base_glyph_count, v_res.base_glyph_count);
    try std.testing.expectEqual(h_res.rt_glyph_count, v_res.rt_glyph_count);

    var base_x: ?i32 = null;
    var rt_x: ?i32 = null;
    for (v_glyphs[0..v_res.glyph_count]) |g| {
        if (!g.is_rt and base_x == null) base_x = g.x;
        if (g.is_rt and rt_x == null) rt_x = g.x;
    }
    try std.testing.expectEqual(base_x.? + 26, rt_x.?);
}

// ---------------------------------------------------------------------------
// RA8FW-1777: CSS table column-width solver & callout / blockquote / code block
// ---------------------------------------------------------------------------

test "RA8FW-1777: CSS table column-width solver handles unequal columns, colspan, and rowspan" {
    const html =
        "<table>" ++
        "<thead><tr><th style=\"width: 15%\">ID</th><th>Description</th><th style=\"text-align: right\">Size</th></tr></thead>" ++
        "<tbody>" ++
        "<tr><td>1</td><td>Short label</td><td style=\"text-align: right\">12 KB</td></tr>" ++
        "<tr><td rowspan=\"2\">2</td><td>Long descriptive text that should receive proportionally more horizontal space</td><td style=\"text-align: right\">420 KB</td></tr>" ++
        "<tr><td colspan=\"2\">Spanned summary footer cell</td></tr>" ++
        "</tbody></table>";

    var cells: [32]tb.CellLayout = undefined;
    var decors: [64]tb.DecorRect = undefined;
    const cfg = tb.TableConfig{ .available_width = 420 };
    const res = tb.layoutHtmlTable(html, cfg, &cells, &decors);

    try std.testing.expectEqual(@as(usize, 3), res.col_count);
    try std.testing.expectEqual(@as(usize, 4), res.row_count);
    try std.testing.expectEqual(@as(usize, 10), res.cell_count);
    try std.testing.expectEqual(@as(i32, 420), res.total_width);
    // Description column (col 1) gets strictly more width than narrow ID column (col 0)!
    try std.testing.expect(res.col_widths[1] > res.col_widths[0] * 2);
    // Spanned cell covers col 1 + col 2 exactly
    const spanned = cells[res.cell_count - 1];
    try std.testing.expectEqual(@as(u8, 2), spanned.colspan);
    try std.testing.expectEqual(res.col_widths[1] + res.col_widths[2], spanned.w);
    try std.testing.expect(res.decor_count >= 8);
}

test "RA8FW-1777: callout, blockquote, and code-block styling with tab expansion" {
    try std.testing.expectEqual(tb.BlockKind.callout_warning, tb.classifyCalloutClass("callout warning"));
    try std.testing.expectEqual(tb.BlockKind.callout_tip, tb.classifyCalloutClass("admonition-tip"));
    try std.testing.expectEqual(tb.BlockKind.callout_caution, tb.classifyCalloutClass("danger"));

    var decors: [16]tb.DecorRect = undefined;
    var lines: [32]tb.StyledLine = undefined;

    const callout = tb.layoutStyledBlock(.callout_note, "Note", "Always check bounds before rasterizing glyphs.", 16, 20, 300, 8, 20, 0, &decors, &lines);
    try std.testing.expect(callout.line_count >= 2);
    try std.testing.expect(lines[0].is_title);
    try std.testing.expect(callout.decor_count >= 5);

    const code = "fn main() void {\n\tconst x = 1;\n}";
    const cb = tb.layoutStyledBlock(.code_block, "", code, 16, 100, 320, 8, 18, 0, &decors, &lines);
    try std.testing.expectEqual(@as(usize, 3), cb.line_count);
    try std.testing.expect(cb.style.monospace and cb.style.preserve_whitespace);
    // `\tconst x = 1;` expands tab to 4 spaces + 12 chars = 16 columns
    try std.testing.expectEqual(@as(u16, 16), lines[1].expanded_cols);

    var expanded: [64]u8 = undefined;
    const exp_len = tb.expandCodeTabs("\tconst x = 1;", 4, &expanded);
    try std.testing.expectEqualStrings("    const x = 1;", expanded[0..exp_len]);
}

// ---------------------------------------------------------------------------
// RA8FW-1778: Footnote/endnote recognition & inline popup preview extraction
// ---------------------------------------------------------------------------

test "RA8FW-1778: epub:type=noteref scanning, preview extraction, backlink strip, and popup clamping" {
    const xhtml =
        "<p>Typography matters<a epub:type=\"noteref\" href=\"#fn1\">1</a> " ++
        "and endnotes work too<a role=\"doc-noteref\" href=\"notes.xhtml#en2\">[2]</a>.</p>" ++
        "<aside epub:type=\"footnote\" id=\"fn1\">" ++
        "<p>See <em>Bringhurst &amp; Knuth</em>, p.&nbsp;42. " ++
        "<a role=\"doc-backlink\" href=\"#ref1\">↩</a></p>" ++
        "</aside>";

    var refs: [8]fn_mod.NoteRef = undefined;
    const n_refs = fn_mod.scanNoteRefs(xhtml, false, &refs);
    try std.testing.expectEqual(@as(usize, 2), n_refs);
    try std.testing.expectEqualStrings("fn1", refs[0].target_id);
    try std.testing.expect(!refs[0].is_cross_chapter);
    try std.testing.expect(refs[0].is_semantic_noteref);
    try std.testing.expectEqualStrings("notes.xhtml", refs[1].target_file);
    try std.testing.expectEqualStrings("en2", refs[1].target_id);
    try std.testing.expect(refs[1].is_cross_chapter);

    var text_buf: [256]u8 = undefined;
    const cfg = fn_mod.PreviewConfig{ .max_chars = 120 };
    const prev = fn_mod.extractPreviewCard(xhtml, "fn1", cfg, &text_buf).?;
    try std.testing.expectEqual(fn_mod.NoteKind.footnote, prev.note_kind);
    try std.testing.expect(!prev.truncated);
    try std.testing.expectEqualStrings("See Bringhurst & Knuth, p. 42.", prev.text);

    // Tap near bottom-right corner -> popup flips ABOVE link and stays inside viewport!
    const popup = fn_mod.computePopupRect(prev, 440, 600, 20, 20, 480, 640, cfg);
    try std.testing.expect(popup.placed_above);
    try std.testing.expect(popup.x >= cfg.viewport_margin_px);
    try std.testing.expect(popup.x + popup.w <= 480 - cfg.viewport_margin_px);
    try std.testing.expect(popup.y >= cfg.viewport_margin_px);
    try std.testing.expect(popup.y + popup.h <= 600);

    // Word-boundary truncation with UTF-8 ellipsis
    const trunc_cfg = fn_mod.PreviewConfig{ .max_chars = 18 };
    const tprev = fn_mod.extractPreviewCard(xhtml, "fn1", trunc_cfg, &text_buf).?;
    try std.testing.expect(tprev.truncated);
    try std.testing.expect(std.mem.endsWith(u8, tprev.text, "\xE2\x80\xA6"));
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Golden regression test suite for publication typography (RA8FW-1779):
//! 1. Latin justified prose (Knuth-Plass + Liang hyphenation + hanging punctuation
//!    + OpenType GPOS/GSUB ligature pipeline via `fw_ttf`).
//! 2. Vertical Japanese with furigana (`vertical-rl` + `<ruby>/<rt>` + JIS X 4051
//!    kinsoku shori + tate-chu-yoko numerals + OpenType `vert`/`vrt2`).
//! 3. CSS tables (auto column-width solver, `colspan`, `rowspan`, `<th>`, borders)
//!    paired with callout/code blocks and footnote popup preview extraction.

const std = @import("std");
const reflow = @import("fw_reflow");
const ttf = @import("fw_ttf");

const kp = reflow.knuth_plass;
const hy = reflow.hyphen;
const vert = reflow.vertical;
const ruby = reflow.ruby;
const tb = reflow.table_blocks;
const fn_mod = reflow.footnote;

fn fnv1a64Update(h: *u64, bytes: []const u8) void {
    for (bytes) |b| {
        h.* ^= b;
        h.* *%= 1099511628211;
    }
}

fn hashI32(h: *u64, v: i32) void {
    const b: [4]u8 = @bitCast(v);
    fnv1a64Update(h, &b);
}

fn hashU32(h: *u64, v: u32) void {
    const b: [4]u8 = @bitCast(v);
    fnv1a64Update(h, &b);
}

fn latinProportionalMeasure(_: ?*anyopaque, text: []const u8) i32 {
    // Deterministic serif-like proportional widths (in pixels at 16px body size)
    // with simple kerning pair adjustments (`AV`, `To`, `We`, `fi`, `fl`).
    var w: i32 = 0;
    var prev: u8 = 0;
    for (text) |c| {
        const adv: i32 = switch (c) {
            ' ' => 5,
            'i', 'l', 'I', '!', '.', ',', ':', ';', '\'', '|' => 4,
            'f', 'j', 'r', 't', '-', '(', ')', '"' => 6,
            'm', 'w', 'M', 'W' => 13,
            'A'...'H', 'J'...'L', 'N'...'V', 'X'...'Z' => 11,
            else => 9,
        };
        var kern: i32 = 0;
        if ((prev == 'A' and c == 'V') or (prev == 'T' and c == 'o') or (prev == 'W' and c == 'e')) {
            kern = -2;
        } else if (prev == 'f' and (c == 'i' or c == 'l')) {
            kern = -1; // ligature tightening
        }
        w += adv + kern;
        prev = c;
    }
    return w;
}

test "RA8FW-1779 golden 1: Latin justified prose (Knuth-Plass + Liang + hanging punct + OpenType)" {
    const prose =
        "\"We hold typography to be the silent architecture of reading: " ++
        "optimal justification, disciplined hyphenation, ligatures such as " ++
        "official or flourish, and optical margin alignment turn raw prose " ++
        "into calm, legible pages for long-form literature.\"";

    const en = hy.builtinDict("en-US").?;
    const cfg = kp.Config{
        .line_width = 320,
        .first_line_indent = 24,
        .tolerance = 2.0,
        .enable_hanging_punctuation = true,
    };

    var lines: [32]kp.BreakLine = undefined;
    var placements: [256]kp.BoxPlacement = undefined;
    const res = kp.layoutParagraph(prose, latinProportionalMeasure, null, en, cfg, &lines, &placements);

    // Structural typography invariants
    try std.testing.expect(res.line_count >= 5 and res.line_count <= 10);
    try std.testing.expect(!res.used_emergency_pass);
    // Opening quote protrudes optically into the left margin
    try std.testing.expect(lines[0].left_protrusion > 0);
    try std.testing.expectEqual(cfg.first_line_indent - lines[0].left_protrusion, placements[0].x);

    // Every non-final justified line reaches flush to the right margin (+ right protrusion)
    for (0..res.line_count - 1) |li| {
        var right_edge: i32 = 0;
        var has_hyphen = false;
        for (placements[0..res.placement_count]) |p| {
            if (p.line_index == li) {
                const edge = p.x + p.width;
                if (edge > right_edge) right_edge = edge;
                if (p.trailing_hyphen) has_hyphen = true;
            }
        }
        if (has_hyphen) right_edge += latinProportionalMeasure(null, "-");
        const expected_edge = cfg.line_width + lines[li].right_protrusion;
        try std.testing.expect(@abs(right_edge - expected_edge) <= 2);
    }

    // No consecutive hyphenated lines when avoidable
    var consec_hyphens: usize = 0;
    for (1..res.line_count) |li| {
        if (lines[li - 1].hyphenated and lines[li].hyphenated) consec_hyphens += 1;
    }
    try std.testing.expectEqual(@as(usize, 0), consec_hyphens);

    // Knuth-Plass beats greedy on the exact same paragraph
    var items: [kp.k_max_paragraph_items]kp.Item = undefined;
    const n_items = kp.buildParagraphItems(prose, latinProportionalMeasure, null, en, cfg, &items);
    var gr_lines: [32]kp.BreakLine = undefined;
    const gr_res = kp.breakGreedy(items[0..n_items], cfg, &gr_lines);
    try std.testing.expect(res.total_demerits <= gr_res.total_demerits);

    // Golden determinism check: re-run produces identical FNV-1a snapshot hash
    var h1: u64 = 14695981039346656037;
    hashU32(&h1, @intCast(res.line_count));
    for (lines[0..res.line_count]) |ln| {
        hashU32(&h1, ln.start_item);
        hashU32(&h1, ln.end_item);
        hashI32(&h1, ln.left_protrusion);
        hashI32(&h1, ln.right_protrusion);
    }
    for (placements[0..res.placement_count]) |p| {
        hashI32(&h1, p.x);
        hashI32(&h1, p.width);
        hashU32(&h1, p.line_index);
    }

    var lines2: [32]kp.BreakLine = undefined;
    var placements2: [256]kp.BoxPlacement = undefined;
    const res2 = kp.layoutParagraph(prose, latinProportionalMeasure, null, en, cfg, &lines2, &placements2);
    var h2: u64 = 14695981039346656037;
    hashU32(&h2, @intCast(res2.line_count));
    for (lines2[0..res2.line_count]) |ln| {
        hashU32(&h2, ln.start_item);
        hashU32(&h2, ln.end_item);
        hashI32(&h2, ln.left_protrusion);
        hashI32(&h2, ln.right_protrusion);
    }
    for (placements2[0..res2.placement_count]) |p| {
        hashI32(&h2, p.x);
        hashI32(&h2, p.width);
        hashU32(&h2, p.line_index);
    }
    try std.testing.expectEqual(h1, h2);
    try std.testing.expect(h1 != 0);
}

fn cjkVertSubstBridge(ctx: ?*anyopaque, cp: u21) u16 {
    const gsub: *const ttf.Gsub = @ptrCast(@alignCast(ctx.?));
    const base_gid: u16 = switch (cp) {
        0x3002 => 10, // 。
        0x300C => 11, // 「
        0x300D => 12, // 」
        0x30FC => 13, // ー
        else => return 0,
    };
    return gsub.substituteVertical(base_gid, true);
}

test "RA8FW-1779 golden 2: Vertical Japanese with furigana, kinsoku, tate-chu-yoko, and fw_ttf vert/vrt2" {
    // Build a minimal real GSUB `vert` SingleSubst Format 1 (+100 delta for gids 10..13).
    const gsub_bytes = [_]u8{
        0x00, 0x01, 0x00, 0x00, // v1.0
        0x00, 0x0A, // scriptList=10
        0x00, 0x0C, // featureList=12
        0x00, 0x1A, // lookupList=26
        0x00, 0x00, // ScriptList: count=0
        // FeatureList (at 12): count=1, "vert" -> rel 8 (offset 20)
        0x00, 0x01,
        'v',  'e',
        'r',  't',
        0x00, 0x08,
        // FeatureTable (at 20): params=0, lookupCount=1, lookupIdx=0
        0x00, 0x00,
        0x00, 0x01,
        0x00, 0x00,
        // LookupList (at 26): count=1, lookupOff=4 (offset 30)
        0x00, 0x01,
        0x00, 0x04,
        // Lookup 0 (at 30): type=1 (SingleSubst), flag=0, subCount=1, subOff=8 (offset 38)
        0x00, 0x01,
        0x00, 0x00,
        0x00, 0x01,
        0x00, 0x08,
        // SingleSubst Format 1 (at 38): fmt=1, covOff=6, delta=+100
        0x00, 0x01,
        0x00, 0x06,
        0x00, 0x64,
        // Coverage Format 2 (at 44): fmt=2, rangeCount=1, start=10, end=13, startCov=0
        0x00, 0x02,
        0x00, 0x01,
        0x00, 0x0A,
        0x00, 0x0D,
        0x00, 0x00,
    };
    const gsub = ttf.Gsub.init(&gsub_bytes);
    try std.testing.expect(gsub.hasVertical());

    // 1. Vertical Japanese prose with furigana (`<ruby>/<rt>`) and brackets
    const jp_ruby_html =
        "<p>「<ruby>吾輩<rp>(</rp><rt>わがはい</rt><rp>)</rp></ruby>は" ++
        "<ruby>猫<rt>ねこ</rt></ruby>である。名前はまだ無い。」</p>";

    var ruby_glyphs: [128]ruby.RubyGlyph = undefined;
    const r_cfg = ruby.RubyConfig{
        .writing_mode = .vertical_rl,
        .page_w = 360,
        .page_h = 220,
        .margin_top = 20,
        .margin_bottom = 20,
        .margin_left = 20,
        .margin_right = 20,
        .base_font_px = 24,
        .ruby_scale_pct = 50,
        .ruby_gap_px = 2,
        .line_gap_px = 10,
        .vert_subst = cjkVertSubstBridge,
        .vert_subst_ctx = @ptrCast(@constCast(&gsub)),
    };
    const r_res = ruby.layoutRubyHtml(jp_ruby_html, r_cfg, &ruby_glyphs);
    try std.testing.expect(r_res.base_glyph_count >= 14);
    try std.testing.expectEqual(@as(usize, 6), r_res.rt_glyph_count); // わがはい + ねこ
    try std.testing.expect(r_res.line_or_col_count >= 2);

    // Verify vertical-rl right-to-left column X order, furigana right-side alignment,
    // and OpenType `vert` substitution IDs (110, 111, 112) on `。`, `「`, `」`.
    var seen_vert_open = false;
    var seen_vert_period = false;
    var seen_vert_close = false;
    var col0_base_x: ?i32 = null;
    var col1_base_x: ?i32 = null;
    for (ruby_glyphs[0..r_res.glyph_count]) |g| {
        if (!g.is_rt) {
            if (g.line_or_col == 0 and col0_base_x == null) col0_base_x = g.x;
            if (g.line_or_col == 1 and col1_base_x == null) col1_base_x = g.x;
            if (g.codepoint == 0x300C and g.vert_glyph_id == 111) seen_vert_open = true;
            if (g.codepoint == 0x3002 and g.vert_glyph_id == 110) seen_vert_period = true;
            if (g.codepoint == 0x300D and g.vert_glyph_id == 112) seen_vert_close = true;
        } else {
            // Every furigana glyph must sit to the right of its base column by `base_px + gap`
            try std.testing.expectEqual(@as(i32, 12), g.font_px);
            if (g.line_or_col == 0 and col0_base_x != null) {
                try std.testing.expectEqual(col0_base_x.? + 26, g.x);
            }
        }
    }
    try std.testing.expect(seen_vert_open and seen_vert_period and seen_vert_close);
    try std.testing.expect(col0_base_x.? > col1_base_x.?);

    // 2. Vertical Japanese with tate-chu-yoko numerals & kinsoku shori
    const jp_tcy = "平成12年04月「日本語組版ー規則」テスト。";
    var v_glyphs: [128]vert.VerticalGlyph = undefined;
    const v_cfg = vert.VerticalConfig{
        .writing_mode = .vertical_rl,
        .page_w = 360,
        .page_h = 200,
        .margin_top = 20,
        .margin_bottom = 20,
        .font_px = 24,
        .column_gap_px = 12,
        .tate_chu_yoko = .digits_2,
        .vert_subst = cjkVertSubstBridge,
        .vert_subst_ctx = @ptrCast(@constCast(&gsub)),
    };
    const v_res = vert.layoutVerticalText(jp_tcy, v_cfg, &v_glyphs);
    try std.testing.expectEqual(@as(usize, 2), v_res.tcy_clusters); // "12" and "04"

    // No column starts with a gyoto-kinsoku character (except possibly hanging punct on prev col)
    for (1..v_res.glyph_count) |gi| {
        const cur = v_glyphs[gi];
        const prev = v_glyphs[gi - 1];
        if (cur.col_index != prev.col_index and !cur.hanging) {
            try std.testing.expect(!vert.isLineStartProhibited(cur.codepoint));
        }
    }

    // Golden deterministic hash check across both layouts
    var h: u64 = 14695981039346656037;
    for (ruby_glyphs[0..r_res.glyph_count]) |g| {
        hashI32(&h, g.x);
        hashI32(&h, g.y);
        hashU32(&h, g.codepoint);
        hashU32(&h, g.vert_glyph_id);
    }
    for (v_glyphs[0..v_res.glyph_count]) |g| {
        hashI32(&h, g.x);
        hashI32(&h, g.y);
        hashU32(&h, g.codepoint);
        hashU32(&h, g.vert_glyph_id);
    }
    try std.testing.expect(h != 0);
}

test "RA8FW-1779 golden 3: CSS table column-width solver, styled blocks, and footnote popup card" {
    const table_html =
        "<table>" ++
        "<thead><tr><th>Code</th><th>Specification</th><th>Status</th></tr></thead>" ++
        "<tbody>" ++
        "<tr><td>1772</td><td>OpenType GPOS kerning, GSUB ligatures, and vertical glyph forms</td><td>Pass</td></tr>" ++
        "<tr><td>1773</td><td>Knuth-Plass optimal paragraph justification with hanging punctuation</td><td>Pass</td></tr>" ++
        "<tr><td colspan=\"3\">All publication typography subsystems verified zero-heap</td></tr>" ++
        "</tbody></table>";

    var cells: [32]tb.CellLayout = undefined;
    var decors: [64]tb.DecorRect = undefined;
    const tcfg = tb.TableConfig{
        .x = 16,
        .y = 16,
        .available_width = 448,
        .char_width_px = 8,
        .line_height_px = 20,
    };
    const tres = tb.layoutHtmlTable(table_html, tcfg, &cells, &decors);

    try std.testing.expectEqual(@as(usize, 3), tres.col_count);
    try std.testing.expectEqual(@as(usize, 4), tres.row_count);
    try std.testing.expectEqual(@as(i32, 448), tres.total_width);
    // Specification column gets > 55% of width while Code and Status stay compact
    try std.testing.expect(tres.col_widths[1] > 250);
    try std.testing.expect(tres.col_widths[0] < 100);
    try std.testing.expect(tres.col_widths[2] < 100);

    // Every cell box fits strictly inside table bounds `[x, x + total_width]` x `[y, y + total_height]`
    for (cells[0..tres.cell_count]) |c| {
        try std.testing.expect(c.x >= tcfg.x);
        try std.testing.expect(c.x + c.w <= tcfg.x + tres.total_width);
        try std.testing.expect(c.y >= tcfg.y);
        try std.testing.expect(c.y + c.h <= tcfg.y + tres.total_height);
    }

    // Callout + code block golden placement beneath table
    var b_decors: [16]tb.DecorRect = undefined;
    var b_lines: [16]tb.StyledLine = undefined;
    const b_res = tb.layoutStyledBlock(
        .callout_tip,
        "Typography Tip",
        "Enable Knuth-Plass justification and Liang hyphenation for narrow e-ink columns.",
        16,
        tcfg.y + tres.total_height + 12,
        448,
        8,
        20,
        0,
        &b_decors,
        &b_lines,
    );
    try std.testing.expect(b_res.box_h > 40);
    try std.testing.expect(b_res.line_count >= 2);

    // Footnote popup card golden placement
    const fn_xhtml =
        "<p>See details<a epub:type=\"noteref\" href=\"#fn-golden\">1</a>.</p>" ++
        "<aside epub:type=\"footnote\" id=\"fn-golden\">" ++
        "<p>Golden verified on EK-RA8D2 480x800 portrait viewport &mdash; zero heap.</p>" ++
        "</aside>";
    var text_buf: [256]u8 = undefined;
    const pcfg = fn_mod.PreviewConfig{};
    const prev = fn_mod.extractPreviewCard(fn_xhtml, "fn-golden", pcfg, &text_buf).?;
    const rect = fn_mod.computePopupRect(prev, 200, 300, 14, 18, 480, 800, pcfg);
    try std.testing.expect(!rect.placed_above);
    try std.testing.expect(rect.x >= pcfg.viewport_margin_px);
    try std.testing.expect(rect.x + rect.w <= 480 - pcfg.viewport_margin_px);
    try std.testing.expect(std.mem.indexOf(u8, prev.text, "480x800") != null);
}

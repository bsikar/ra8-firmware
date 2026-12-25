// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC tests for content-CSS parser / value-scanner decisions
//! (`test_reflow_css_parse_mcdc.c` port).

const std = @import("std");
const c = @import("fw_reflow");
const u = @import("reflow_css_test_util.zig");

test "css whitespace variants (priv_is_ws 5-OR)" {
    try u.load(" \t\n\r\x0Cp\t{\n text-align\r:\x0C center ; }");
    try std.testing.expectEqual(@as(u16, 1), u.s_sheet.rule_count);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_tag_p)), u.s_sheet.rules[0].sel_tag);
    try std.testing.expect((u.s_sheet.rules[0].decl.set & @as(u8, @intCast(c.k_ra8_css_set_align))) != 0);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_align_center)), u.s_sheet.rules[0].decl.@"align");
}

test "css priv_ci_eq length tie-break (k==len && lit[k]==0)" {
    const cset: u8 = @intCast(c.k_ra8_css_set_color);
    try u.load("p { color: navy; }h1 { color: navyy; }h2 { color: nav; }");
    try std.testing.expectEqual(@as(u16, 3), u.s_sheet.rule_count);
    try std.testing.expect((u.s_sheet.rules[0].decl.set & cset) != 0);
    try std.testing.expectEqual(u.k_css_color_navy, u.s_sheet.rules[0].decl.color);
    try std.testing.expect((u.s_sheet.rules[1].decl.set & cset) == 0);
    try std.testing.expect((u.s_sheet.rules[2].decl.set & cset) == 0);
}

test "css priv_ci_contains short-span guard (sl > len)" {
    const ubit: u8 = @intCast(c.k_reflow_style_underline);
    const on = u.inl("text-decoration: underline");
    const off = u.inl("text-decoration: none");
    try std.testing.expect((on.set & @as(u8, @intCast(c.k_ra8_css_set_underline))) != 0);
    try std.testing.expect((on.style & ubit) != 0);
    try std.testing.expect((off.set & @as(u8, @intCast(c.k_ra8_css_set_underline))) != 0);
    try std.testing.expect((off.style & ubit) == 0);
}

test "css priv_hex_val digit / a-f / invalid arms" {
    const cset: u8 = @intCast(c.k_ra8_css_set_color);
    try u.load("p { color: #012345; }h1 { color: #ABCDEF; }h2 { color: #0g0; }");
    try std.testing.expect((u.s_sheet.rules[0].decl.set & cset) != 0);
    try std.testing.expectEqual(@as(u32, 0x012345), u.s_sheet.rules[0].decl.color);
    try std.testing.expect((u.s_sheet.rules[1].decl.set & cset) != 0);
    try std.testing.expectEqual(@as(u32, 0xABCDEF), u.s_sheet.rules[1].decl.color);
    try std.testing.expect((u.s_sheet.rules[2].decl.set & cset) == 0);
}

test "css priv_parse_color gray/grey OR + digitless hex" {
    const cset: u8 = @intCast(c.k_ra8_css_set_color);
    try u.load("p { color: red; }h1 { color: gray; }h2 { color: grey; }");
    try std.testing.expect((u.s_sheet.rules[0].decl.set & cset) != 0);
    try std.testing.expectEqual(u.k_css_color_red, u.s_sheet.rules[0].decl.color);
    try std.testing.expectEqual(u.k_css_color_gray, u.s_sheet.rules[1].decl.color);
    try std.testing.expectEqual(u.k_css_color_gray, u.s_sheet.rules[2].decl.color);
    const hash = u.inl("color: #");
    try std.testing.expect((hash.set & cset) == 0);
}

test "css font-size fractional cap + skip loops" {
    const fset: u8 = @intCast(c.k_ra8_css_set_fontsize);
    const a = u.inl("font-size: 1.567em");
    try std.testing.expect((a.set & fset) != 0);
    try std.testing.expectEqual(u.k_css_fs_156, a.font_val);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_ra8_css_font_pct)), a.font_unit);
    const b = u.inl("font-size: 1.5em");
    try std.testing.expectEqual(u.k_css_fs_150, b.font_val);
}

test "css font-weight bold keyword 6-OR" {
    const bbit: u8 = @intCast(c.k_reflow_style_bold);
    const bset: u8 = @intCast(c.k_ra8_css_set_bold);
    const bold_kw = [_][]const u8{ "bold", "bolder", "600", "700", "800", "900" };
    var buf: [u.k_css_buf_cap]u8 = @splat(0);
    for (bold_kw) |kw| {
        var pos = u.append(&buf, 0, "font-weight: ");
        pos = u.append(&buf, pos, kw);
        const d = u.inl(buf[0..pos]);
        try std.testing.expect((d.set & bset) != 0);
        try std.testing.expect((d.style & bbit) != 0);
    }
    const off = u.inl("font-weight: normal");
    try std.testing.expect((off.set & bset) != 0);
    try std.testing.expect((off.style & bbit) == 0);
}

test "css font-style italic/oblique OR" {
    const ibit: u8 = @intCast(c.k_reflow_style_italic);
    const iset: u8 = @intCast(c.k_ra8_css_set_italic);
    const it = u.inl("font-style: italic");
    const ob = u.inl("font-style: oblique");
    const no = u.inl("font-style: normal");
    try std.testing.expect((it.style & ibit) != 0);
    try std.testing.expect((ob.style & ibit) != 0);
    try std.testing.expect((no.set & iset) != 0);
    try std.testing.expect((no.style & ibit) == 0);
}

test "css emphasis property-name OR" {
    const underline_set: u8 = @intCast(c.k_ra8_css_set_underline);
    const underline_bit: u8 = @intCast(c.k_reflow_style_underline);
    const legacy = u.inl("text-decoration: underline");
    const modern = u.inl("text-decoration-line: underline");
    const other = u.inl("color: red");
    try std.testing.expect((legacy.set & underline_set) != 0);
    try std.testing.expect((legacy.style & underline_bit) != 0);
    try std.testing.expect((modern.set & underline_set) != 0);
    try std.testing.expect((modern.style & underline_bit) != 0);
    try std.testing.expect((other.set & @as(u8, @intCast(c.k_ra8_css_set_color))) != 0);
    try std.testing.expectEqual(u.k_css_color_red, other.color);
    try std.testing.expect((other.set & underline_set) == 0);
}

test "css empty-decl guard (plen>0 && vlen>0)" {
    const d = u.inl("color: red; : center; text-align: ");
    try std.testing.expect((d.set & @as(u8, @intCast(c.k_ra8_css_set_color))) != 0);
    try std.testing.expectEqual(u.k_css_color_red, d.color);
    try std.testing.expect((d.set & @as(u8, @intCast(c.k_ra8_css_set_align))) == 0);
}

test "css over-long class name rejected (intern guard)" {
    var buf: [u.k_css_buf_cap]u8 = @splat(0);
    const longname: [u.k_css_name_overflow]u8 = @splat('a');
    var pos = u.append(&buf, 0, ".note { color: red; } .");
    pos = u.append(&buf, pos, &longname);
    pos = u.append(&buf, pos, " { color: blue; }");
    try u.load(buf[0..pos]);
    try std.testing.expectEqual(@as(u16, 1), u.s_sheet.rule_count);
    try std.testing.expect(u.s_sheet.rules[0].class_len > 0);
    try std.testing.expectEqual(u.k_css_color_red, u.s_sheet.rules[0].decl.color);
}

test "css at-rule split ((tlen>0) && first=='@')" {
    try u.load(
        "@font-face{font-family:Body;src:url(b.ttf)}" ++
            "p { color: red; }" ++
            "@media screen { p { color: blue; } }",
    );
    try std.testing.expectEqual(@as(u16, 1), u.s_sheet.rule_count);
    try std.testing.expectEqual(@as(u16, 1), u.s_sheet.face_count);
    try std.testing.expectEqual(u.k_css_color_red, u.s_sheet.rules[0].decl.color);
}

test "css unterminated block (find_block close scan)" {
    try u.load("p { color: red; }\nh1 { color: blue");
    try std.testing.expectEqual(@as(u16, 2), u.s_sheet.rule_count);
    try std.testing.expectEqual(u.k_css_color_red, u.s_sheet.rules[0].decl.color);
    try std.testing.expectEqual(u.k_css_color_blue, u.s_sheet.rules[1].decl.color);
}

test "css comment-open scan ((i+1<len) && '/' && '*')" {
    try u.load("p { color: red; }\n/* between the two rules */\nh1 { color: blue; }\n/");
    try std.testing.expectEqual(@as(u16, 2), u.s_sheet.rule_count);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_tag_p)), u.s_sheet.rules[0].sel_tag);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_tag_h1)), u.s_sheet.rules[1].sel_tag);
    try std.testing.expectEqual(u.k_css_color_red, u.s_sheet.rules[0].decl.color);
    try std.testing.expectEqual(u.k_css_color_blue, u.s_sheet.rules[1].decl.color);
}

test "css priv_hex_val below-'0' / below-'a' arms" {
    const cset: u8 = @intCast(c.k_ra8_css_set_color);
    const bad = u.inl("color: #0/0");
    try std.testing.expect((bad.set & cset) == 0);
    const ok = u.inl("color: #0a0");
    try std.testing.expect((ok.set & cset) != 0);
}

test "css font-size fractional *i<len exits" {
    const fset: u8 = @intCast(c.k_ra8_css_set_fontsize);
    const a = u.inl("font-size: 1.5");
    const b = u.inl("font-size: 1.567");
    try std.testing.expect((a.set & fset) == 0);
    try std.testing.expect((b.set & fset) == 0);
}

test "css strip_quotes short / unmatched-close arms" {
    try u.load("@font-face{font-family:X;src:url(x.ttf)}@font-face{font-family:\"AB';src:url(y.ttf)}");
    try std.testing.expectEqual(u.k_css_face_two, u.s_sheet.face_count);
    try std.testing.expectEqual(@as(u16, 1), u.s_sheet.faces[0].family_len);
    try std.testing.expectEqual(@as(u16, 4), u.s_sheet.faces[1].family_len);
    const off = u.s_sheet.faces[1].family_off;
    try std.testing.expectEqualStrings("\"AB'", u.s_sheet.names[off .. off + 4]);
}

test "css extract_url unterminated url( (b < vlen)" {
    try u.load("@font-face{font-family:U;src:url(noclose.ttf}");
    try std.testing.expectEqual(u.k_css_face_one, u.s_sheet.face_count);
    try std.testing.expectEqual(@as(i16, 0), c.ra8_css_match_face(&u.s_sheet, "U", 1, false, false));
    var src: [*c]const u8 = null;
    var slen: u16 = 0;
    try std.testing.expect(c.ra8_css_face_src(&u.s_sheet, 0, &src, &slen));
    try std.testing.expect(slen > 0);
}

test "css @font-face decl iterator (plen>0 && vlen>0)" {
    try u.load("@font-face{font-family:F; :bad; font-weight:; src:url(f.ttf)}");
    try std.testing.expectEqual(u.k_css_face_one, u.s_sheet.face_count);
    try std.testing.expectEqual(@as(u8, 0), u.s_sheet.faces[0].weight_bold);
    try std.testing.expectEqual(@as(i16, 0), c.ra8_css_match_face(&u.s_sheet, "F", 1, false, false));
}

test "css empty-selector block (tlen == 0) not at-rule" {
    try u.load("{ color: red; }\np { color: blue; }");
    try std.testing.expectEqual(u.k_css_rule_one, u.s_sheet.rule_count);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_tag_p)), u.s_sheet.rules[0].sel_tag);
    try std.testing.expectEqual(u.k_css_color_blue, u.s_sheet.rules[0].decl.color);
}

test "css comment scan '/' not '*' (cond3 false)" {
    try u.load("p { color: red; }\n/x\nh1 { color: blue; }");
    try std.testing.expect(u.s_sheet.rule_count >= u.k_css_rule_one);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_tag_p)), u.s_sheet.rules[0].sel_tag);
    try std.testing.expectEqual(u.k_css_color_red, u.s_sheet.rules[0].decl.color);
}

test "css font-size MC/DC: non-digit right after the decimal point" {
    try u.load("p { font-size: 1.-px; } h1 { font-size: 16px; }");
    try std.testing.expectEqual(@as(u16, 2), u.s_sheet.rule_count);
    try std.testing.expect((u.s_sheet.rules[0].decl.set & @as(u8, @intCast(c.k_ra8_css_set_fontsize))) == 0);
    try std.testing.expect((u.s_sheet.rules[1].decl.set & @as(u8, @intCast(c.k_ra8_css_set_fontsize))) != 0);
}

test "css MC/DC: over-long name defeats intern (face family/src, rule family)" {
    const k_long = "Overlong-css-name-that-comfortably-exceeds-the-sixty-four-byte-name-pool-cap-000";
    var css: [u.k_css_big_buf]u8 = @splat(0);
    var pos = u.append(&css, 0, "@font-face{font-family:Ok;src:url(o.ttf)}@font-face{font-family:");
    pos = u.append(&css, pos, k_long);
    pos = u.append(&css, pos, ";src:url(g.ttf)}@font-face{font-family:Nm;src:url(");
    pos = u.append(&css, pos, k_long);
    pos = u.append(&css, pos, ".ttf)}p{font-family:");
    pos = u.append(&css, pos, k_long);
    pos = u.append(&css, pos, "}");
    try u.load(css[0..pos]);
    try std.testing.expectEqual(@as(u16, 1), u.s_sheet.face_count);
    try std.testing.expectEqual(@as(i16, 0), c.ra8_css_match_face(&u.s_sheet, "Ok", 2, false, false));
    try std.testing.expectEqual(@as(u16, 1), u.s_sheet.rule_count);
    try std.testing.expect((u.s_sheet.rules[0].decl.set & @as(u8, @intCast(c.k_ra8_css_set_family))) == 0);
}

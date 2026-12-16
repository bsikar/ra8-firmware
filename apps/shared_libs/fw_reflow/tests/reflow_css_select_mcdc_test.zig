// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC tests for content-CSS selector / cascade / `@font-face` arms
//! (`test_reflow_css_select_mcdc.c` port).

const std = @import("std");
const c = @import("fw_reflow");
const u = @import("reflow_css_test_util.zig");

test "css selector part loop OR (combinator / dup-class drop)" {
    try u.load("p.note { color: red; }p>span { color: blue; }p.a.b { color: navy; }");
    try std.testing.expectEqual(@as(u16, 1), u.s_sheet.rule_count);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_tag_p)), u.s_sheet.rules[0].sel_tag);
    try std.testing.expect(u.s_sheet.rules[0].class_len > 0);
    try std.testing.expectEqual(u.k_css_color_red, u.s_sheet.rules[0].decl.color);
}

test "css @font-face quote strip (\" / ' / bare)" {
    try u.load(
        "@font-face{font-family:\"Body\";src:url(a.ttf)}" ++
            "@font-face{font-family:'Body';src:url(b.ttf)}" ++
            "@font-face{font-family:Body;src:url(c.ttf)}",
    );
    try std.testing.expectEqual(@as(u16, 3), u.s_sheet.face_count);
    for (0..u.s_sheet.face_count) |i| {
        try std.testing.expectEqual(@as(u16, 4), u.s_sheet.faces[i].family_len);
        const off = u.s_sheet.faces[i].family_off;
        try std.testing.expectEqualStrings("Body", u.s_sheet.names[off .. off + 4]);
    }
}

test "css @font-face weight/style keyword ORs" {
    try u.load(
        "@font-face{font-family:F;font-weight:900;src:url(w9.ttf)}" ++
            "@font-face{font-family:G;font-weight:bolder;src:url(wb.ttf)}" ++
            "@font-face{font-family:H;font-style:oblique;src:url(ho.ttf)}" ++
            "@font-face{font-family:N;font-weight:normal;src:url(nn.ttf)}",
    );
    try std.testing.expectEqual(@as(u16, 4), u.s_sheet.face_count);
    try std.testing.expectEqual(@as(u8, 1), u.s_sheet.faces[0].weight_bold);
    try std.testing.expectEqual(@as(u8, 1), u.s_sheet.faces[1].weight_bold);
    try std.testing.expectEqual(@as(u8, 1), u.s_sheet.faces[2].style_italic);
    try std.testing.expectEqual(@as(u8, 0), u.s_sheet.faces[3].weight_bold);
    try std.testing.expectEqual(@as(i16, 0), c.ra8_css_match_face(&u.s_sheet, "F", 1, true, false));
    try std.testing.expectEqual(@as(i16, 2), c.ra8_css_match_face(&u.s_sheet, "H", 1, false, true));
    try std.testing.expectEqual(@as(i16, 3), c.ra8_css_match_face(&u.s_sheet, "N", 1, false, false));
}

test "css @font-face accept guard (family && src)" {
    try u.load(
        "@font-face{font-family:Keep;src:url(k.ttf)}" ++
            "@font-face{font-family:NoSrc}" ++
            "@font-face{src:url(nofam.ttf)}",
    );
    try std.testing.expectEqual(@as(u16, 1), u.s_sheet.face_count);
    try std.testing.expectEqual(@as(i16, 0), c.ra8_css_match_face(&u.s_sheet, "Keep", 4, false, false));
    try std.testing.expectEqual(c.k_ra8_css_no_face, c.ra8_css_match_face(&u.s_sheet, "NoSrc", 5, false, false));
}

test "css descendant ancestor tag/class/id arms" {
    const inh = u.noInline();
    const p = u.elem(c.k_reflow_tag_p, null, null);
    const bset: u8 = @intCast(c.k_ra8_css_set_bold);

    try u.load("blockquote p { font-weight: bold; }");
    const a_bq = [_]c.ra8_css_element_t{u.elem(c.k_reflow_tag_blockquote, null, null)};
    const a_h1 = [_]c.ra8_css_element_t{u.elem(c.k_reflow_tag_h1, null, null)};
    const t_ok = c.ra8_css_cascade_ctx(&u.s_sheet, &p, inh, u.noInline(), &a_bq, 1);
    const t_no = c.ra8_css_cascade_ctx(&u.s_sheet, &p, inh, u.noInline(), &a_h1, 1);
    try std.testing.expect((t_ok.set & bset) != 0);
    try std.testing.expect((t_no.set & bset) == 0);

    try u.load(".box p { font-weight: bold; }");
    const a_box = [_]c.ra8_css_element_t{u.elem(c.k_reflow_tag_blockquote, null, "box")};
    const a_other = [_]c.ra8_css_element_t{u.elem(c.k_reflow_tag_blockquote, null, "other")};
    const c_ok = c.ra8_css_cascade_ctx(&u.s_sheet, &p, inh, u.noInline(), &a_box, 1);
    const c_no = c.ra8_css_cascade_ctx(&u.s_sheet, &p, inh, u.noInline(), &a_other, 1);
    try std.testing.expect((c_ok.set & bset) != 0);
    try std.testing.expect((c_no.set & bset) == 0);

    try u.load("blockquote#main p { font-weight: bold; }");
    const a_main = [_]c.ra8_css_element_t{u.elem(c.k_reflow_tag_blockquote, "main", null)};
    const a_side = [_]c.ra8_css_element_t{u.elem(c.k_reflow_tag_blockquote, "side", null)};
    const i_ok = c.ra8_css_cascade_ctx(&u.s_sheet, &p, inh, u.noInline(), &a_main, 1);
    const i_no = c.ra8_css_cascade_ctx(&u.s_sheet, &p, inh, u.noInline(), &a_side, 1);
    try std.testing.expect((i_ok.set & bset) != 0);
    try std.testing.expect((i_no.set & bset) == 0);
}

test "css resolve order tie-break (rank==best && order>=best)" {
    try u.load("p { color: red; } p { color: blue; }");
    const p = u.elem(c.k_reflow_tag_p, null, null);
    const r = c.ra8_css_cascade(&u.s_sheet, &p, u.noInline(), u.noInline());
    try std.testing.expect((r.set & @as(u8, @intCast(c.k_ra8_css_set_color))) != 0);
    try std.testing.expectEqual(u.k_css_color_blue, r.color);
}

test "css match_face regular fallback (3-AND record)" {
    try u.load("@font-face{font-family:Reg;src:url(r.ttf)}@font-face{font-family:BoldOnly;font-weight:bold;src:url(b.ttf)}");
    try std.testing.expectEqual(@as(i16, 0), c.ra8_css_match_face(&u.s_sheet, "Reg", 3, true, true));
    try std.testing.expectEqual(c.k_ra8_css_no_face, c.ra8_css_match_face(&u.s_sheet, "BoldOnly", 8, false, true));
}

test "css rule_matches null guard 3-OR" {
    try u.load("p { color: red; }");
    const r = &u.s_sheet.rules[0];
    const el = u.elem(c.k_reflow_tag_p, null, null);
    try std.testing.expect(c.ra8_css_rule_matches(r, &el, &u.s_sheet));
    try std.testing.expect(!c.ra8_css_rule_matches(null, &el, &u.s_sheet));
    try std.testing.expect(!c.ra8_css_rule_matches(r, null, &u.s_sheet));
    try std.testing.expect(!c.ra8_css_rule_matches(r, &el, null));
}

test "css selector empty .#-part (nlen == 0) drop" {
    try u.load("p { color: red; }em# { color: blue; }");
    try std.testing.expectEqual(u.k_css_rule_one, u.s_sheet.rule_count);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_tag_p)), u.s_sheet.rules[0].sel_tag);
    try std.testing.expectEqual(u.k_css_color_red, u.s_sheet.rules[0].decl.color);
}

test "css match_face family length mismatch (alen != blen)" {
    try u.load("@font-face{font-family:Body;src:url(b.ttf)}");
    try std.testing.expectEqual(@as(i16, 0), c.ra8_css_match_face(&u.s_sheet, "Body", 4, false, false));
    try std.testing.expectEqual(c.k_ra8_css_no_face, c.ra8_css_match_face(&u.s_sheet, "Bod", 3, false, false));
}

test "css @font-face bold-kw OR conds 1/3/4/5 + italic cond1" {
    try u.load(
        "@font-face{font-family:A;font-weight:bold;src:url(a.ttf)}" ++
            "@font-face{font-family:B;font-weight:600;src:url(b.ttf)}" ++
            "@font-face{font-family:C;font-weight:700;src:url(c.ttf)}" ++
            "@font-face{font-family:D;font-weight:800;src:url(d.ttf)}" ++
            "@font-face{font-family:E;font-style:italic;src:url(e.ttf)}",
    );
    try std.testing.expectEqual(@as(u16, 5), u.s_sheet.face_count);
    try std.testing.expectEqual(@as(u8, 1), u.s_sheet.faces[0].weight_bold);
    try std.testing.expectEqual(@as(u8, 1), u.s_sheet.faces[1].weight_bold);
    try std.testing.expectEqual(@as(u8, 1), u.s_sheet.faces[2].weight_bold);
    try std.testing.expectEqual(@as(u8, 1), u.s_sheet.faces[3].weight_bold);
    try std.testing.expectEqual(@as(u8, 1), u.s_sheet.faces[4].style_italic);
}

test "css face_apply empty-family / no-url-src rejects" {
    try u.load(
        "@font-face{font-family:Good;src:url(g.ttf)}" ++
            "@font-face{font-family:\"\";src:none}" ++
            "@font-face{font-family:NoUrl;src:none}",
    );
    try std.testing.expectEqual(u.k_css_face_one, u.s_sheet.face_count);
    try std.testing.expectEqual(@as(i16, 0), c.ra8_css_match_face(&u.s_sheet, "Good", 4, false, false));
    try std.testing.expectEqual(c.k_ra8_css_no_face, c.ra8_css_match_face(&u.s_sheet, "NoUrl", 5, false, false));
}

test "css rule font-family empty (n == 0) guard" {
    const famset: u8 = @intCast(c.k_ra8_css_set_family);
    try u.load("p { font-family: Serif; }h1 { font-family: \"\"; }");
    const pe = u.elem(c.k_reflow_tag_p, null, null);
    const he = u.elem(c.k_reflow_tag_h1, null, null);
    const ps = c.ra8_css_cascade(&u.s_sheet, &pe, u.noInline(), u.noInline());
    const hs = c.ra8_css_cascade(&u.s_sheet, &he, u.noInline(), u.noInline());
    try std.testing.expect((ps.set & famset) != 0);
    try std.testing.expect((hs.set & famset) == 0);
}

test "css class-list multi-token whitespace scan" {
    const bset: u8 = @intCast(c.k_ra8_css_set_bold);
    const inh = u.noInline();
    const p = u.elem(c.k_reflow_tag_p, null, null);
    try u.load(".box p { font-weight: bold; }");
    const a_has = [_]c.ra8_css_element_t{u.elem(c.k_reflow_tag_blockquote, null, " lead box ")};
    const a_no = [_]c.ra8_css_element_t{u.elem(c.k_reflow_tag_blockquote, null, "lead only")};
    const hit = c.ra8_css_cascade_ctx(&u.s_sheet, &p, inh, u.noInline(), &a_has, 1);
    const miss = c.ra8_css_cascade_ctx(&u.s_sheet, &p, inh, u.noInline(), &a_no, 1);
    try std.testing.expect((hit.set & bset) != 0);
    try std.testing.expect((miss.set & bset) == 0);
}

test "css anc NULL-class / NULL-id / id-len-mismatch arms" {
    const bset: u8 = @intCast(c.k_ra8_css_set_bold);
    const inh = u.noInline();
    const p = u.elem(c.k_reflow_tag_p, null, null);

    try u.load(".box p { font-weight: bold; }");
    const a_noc = [_]c.ra8_css_element_t{u.elem(c.k_reflow_tag_blockquote, null, null)};
    const noc = c.ra8_css_cascade_ctx(&u.s_sheet, &p, inh, u.noInline(), &a_noc, 1);
    try std.testing.expect((noc.set & bset) == 0);

    try u.load("blockquote#main p { font-weight: bold; }");
    const a_noid = [_]c.ra8_css_element_t{u.elem(c.k_reflow_tag_blockquote, null, null)};
    const a_len = [_]c.ra8_css_element_t{u.elem(c.k_reflow_tag_blockquote, "mains", null)};
    const noid = c.ra8_css_cascade_ctx(&u.s_sheet, &p, inh, u.noInline(), &a_noid, 1);
    const len_res = c.ra8_css_cascade_ctx(&u.s_sheet, &p, inh, u.noInline(), &a_len, 1);
    try std.testing.expect((noid.set & bset) == 0);
    try std.testing.expect((len_res.set & bset) == 0);
}

test "css resolve specificity override (rank > best_rank)" {
    try u.load("p { color: red; } p.note { color: blue; }");
    const e = u.elem(c.k_reflow_tag_p, null, "note");
    const r = c.ra8_css_cascade(&u.s_sheet, &e, u.noInline(), u.noInline());
    try std.testing.expect((r.set & @as(u8, @intCast(c.k_ra8_css_set_color))) != 0);
    try std.testing.expectEqual(u.k_css_color_blue, r.color);
}

test "css match_face fallback conds 2 (italic) / 3 (2nd regular)" {
    try u.load("@font-face{font-family:Ital;font-style:italic;src:url(i.ttf)}");
    try std.testing.expectEqual(c.k_ra8_css_no_face, c.ra8_css_match_face(&u.s_sheet, "Ital", 4, true, false));

    try u.load("@font-face{font-family:Two;src:url(r1.ttf)}@font-face{font-family:Two;src:url(r2.ttf)}");
    try std.testing.expectEqual(u.k_css_face_two, u.s_sheet.face_count);
    try std.testing.expectEqual(@as(i16, 0), c.ra8_css_match_face(&u.s_sheet, "Two", 3, true, false));
}

test "css face_src guard 4-OR" {
    try u.load("@font-face{font-family:Body;src:url(body.ttf)}");
    var src: [*c]const u8 = null;
    var slen: u16 = 0;
    const bad_idx: u16 = 99;
    try std.testing.expect(c.ra8_css_face_src(&u.s_sheet, 0, &src, &slen));
    try std.testing.expect(slen > 0);
    try std.testing.expect(!c.ra8_css_face_src(null, 0, &src, &slen));
    try std.testing.expect(!c.ra8_css_face_src(&u.s_sheet, 0, null, &slen));
    try std.testing.expect(!c.ra8_css_face_src(&u.s_sheet, 0, &src, null));
    try std.testing.expect(!c.ra8_css_face_src(&u.s_sheet, bad_idx, &src, &slen));
}

test "css @font-face MC/DC: font-style normal (is_italic_kw both-false)" {
    try u.load("@font-face{font-family:Reg;src:url(r.ttf);font-style:normal}");
    try std.testing.expectEqual(@as(u16, 1), u.s_sheet.face_count);
    try std.testing.expectEqual(@as(i16, 0), c.ra8_css_match_face(&u.s_sheet, "Reg", 3, false, false));
}

test "css class-list MC/DC: trailing-ws end + same-length mismatch" {
    const bset: u8 = @intCast(c.k_ra8_css_set_bold);
    const inh = u.noInline();
    const p = u.elem(c.k_reflow_tag_p, null, null);
    try u.load(".box p { font-weight: bold; }");
    const a_trail = [_]c.ra8_css_element_t{u.elem(c.k_reflow_tag_blockquote, null, "lead only ")};
    const a_samelen = [_]c.ra8_css_element_t{u.elem(c.k_reflow_tag_blockquote, null, "cat")};
    const miss_trail = c.ra8_css_cascade_ctx(&u.s_sheet, &p, inh, u.noInline(), &a_trail, 1);
    const miss_samelen = c.ra8_css_cascade_ctx(&u.s_sheet, &p, inh, u.noInline(), &a_samelen, 1);
    try std.testing.expect((miss_trail.set & bset) == 0);
    try std.testing.expect((miss_samelen.set & bset) == 0);
}

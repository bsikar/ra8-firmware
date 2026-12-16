// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests + MC/DC for the minimal content-CSS cascade
//! (`test_css.c` port).

const std = @import("std");
const c = @import("fw_reflow");

const k_css_decl_cap: usize = 80;
const k_css_parent_color: u32 = 0x123456;

var s_sheet: c.ra8_css_sheet_t = std.mem.zeroes(c.ra8_css_sheet_t);

fn load(css: []const u8) !void {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_css_sheet_reset(&s_sheet));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_css_parse(&s_sheet, css.ptr, @intCast(css.len)));
}

fn elem(tag: c.reflow_html_tag_t, id: ?[:0]const u8, cls: ?[:0]const u8) c.ra8_css_element_t {
    var e = std.mem.zeroes(c.ra8_css_element_t);
    e.tag = @intCast(tag);
    e.id = if (id) |s| s.ptr else null;
    e.id_len = if (id) |s| @intCast(s.len) else 0;
    e.class_str = if (cls) |s| s.ptr else null;
    e.class_len = if (cls) |s| @intCast(s.len) else 0;
    return e;
}

fn noInline() c.ra8_css_style_t {
    return std.mem.zeroes(c.ra8_css_style_t);
}

fn fs(value: []const u8) c.ra8_css_style_t {
    var buf: [k_css_decl_cap]u8 = @splat(0);
    const prefix = "font-size:";
    var pos: usize = 0;
    while ((pos + 1 < buf.len) and (pos < prefix.len)) : (pos += 1) {
        buf[pos] = prefix[pos];
    }
    var i: usize = 0;
    while ((pos + i + 1 < buf.len) and (i < value.len)) : (i += 1) {
        buf[pos + i] = value[i];
    }
    const total = pos + i;
    buf[total] = 0;
    var d = std.mem.zeroes(c.ra8_css_style_t);
    _ = c.ra8_css_parse_inline(&buf, @intCast(total), &d);
    return d;
}

test "css parse properties" {
    try load("p { font-weight: bold; font-style: italic; text-decoration: underline; text-align: justify; }");
    try std.testing.expectEqual(@as(u16, 1), s_sheet.rule_count);
    const d = s_sheet.rules[0].decl;
    try std.testing.expect((d.set & @as(u8, @intCast(c.k_ra8_css_set_bold))) != 0);
    try std.testing.expect((d.set & @as(u8, @intCast(c.k_ra8_css_set_italic))) != 0);
    try std.testing.expect((d.set & @as(u8, @intCast(c.k_ra8_css_set_underline))) != 0);
    try std.testing.expect((d.set & @as(u8, @intCast(c.k_ra8_css_set_align))) != 0);
    try std.testing.expect((d.style & @as(u8, @intCast(c.k_reflow_style_bold))) != 0);
    try std.testing.expect((d.style & @as(u8, @intCast(c.k_reflow_style_italic))) != 0);
    try std.testing.expect((d.style & @as(u8, @intCast(c.k_reflow_style_underline))) != 0);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_align_justify)), d.@"align");
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_tag_p)), s_sheet.rules[0].sel_tag);
    try std.testing.expectEqual(@as(u16, 0), s_sheet.rules[0].class_len);
    try std.testing.expectEqual(@as(u16, 0), s_sheet.rules[0].id_len);
}

test "css parse normal/none resets" {
    try load("em { font-weight: normal; font-style: normal; text-decoration: none; }");
    const d = s_sheet.rules[0].decl;
    try std.testing.expect((d.set & @as(u8, @intCast(c.k_ra8_css_set_bold))) != 0);
    try std.testing.expect((d.style & @as(u8, @intCast(c.k_reflow_style_bold))) == 0);
    try std.testing.expect((d.set & @as(u8, @intCast(c.k_ra8_css_set_italic))) != 0);
    try std.testing.expect((d.style & @as(u8, @intCast(c.k_reflow_style_italic))) == 0);
    try std.testing.expect((d.style & @as(u8, @intCast(c.k_reflow_style_underline))) == 0);
}

test "css parse selectors" {
    try load("/* hello */ * { font-style: italic; }\n.note , #lead { font-weight: bold; }");
    try std.testing.expectEqual(@as(u16, 3), s_sheet.rule_count);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_tag_unknown)), s_sheet.rules[0].sel_tag);
    try std.testing.expectEqual(@as(u16, 0), s_sheet.rules[0].class_len);
    try std.testing.expectEqual(@as(u16, 0), s_sheet.rules[0].id_len);
    try std.testing.expect(s_sheet.rules[1].class_len > 0);
    try std.testing.expectEqual(@as(u16, 0), s_sheet.rules[1].id_len);
    try std.testing.expect(s_sheet.rules[2].id_len > 0);
    try std.testing.expectEqual(@as(u16, 0), s_sheet.rules[2].class_len);
}

test "css unsupported selectors skipped" {
    try load(".a.b { color: red; }div { text-align: center; }h1 { text-align: right; }");
    try std.testing.expectEqual(@as(u16, 1), s_sheet.rule_count);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_tag_h1)), s_sheet.rules[0].sel_tag);
}

test "css inline declaration" {
    var d = std.mem.zeroes(c.ra8_css_style_t);
    const decl = "font-weight:bold;text-align:center";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_css_parse_inline(decl, decl.len, &d));
    try std.testing.expect((d.set & @as(u8, @intCast(c.k_ra8_css_set_bold))) != 0);
    try std.testing.expect((d.style & @as(u8, @intCast(c.k_reflow_style_bold))) != 0);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_align_center)), d.@"align");
}

test "css match (id 3-AND MC/DC)" {
    try load("#lead { font-weight: bold; }");
    const r = &s_sheet.rules[0];
    const v1 = elem(c.k_reflow_tag_p, "lead", null);
    const v2 = elem(c.k_reflow_tag_p, null, null);
    const v3 = elem(c.k_reflow_tag_p, "leadX", null);
    const v4 = elem(c.k_reflow_tag_p, "xxxx", null);
    var v5 = v2;
    v5.id_len = r.id_len;
    try std.testing.expect(c.ra8_css_rule_matches(r, &v1, &s_sheet));
    try std.testing.expect(!c.ra8_css_rule_matches(r, &v2, &s_sheet));
    try std.testing.expect(!c.ra8_css_rule_matches(r, &v3, &s_sheet));
    try std.testing.expect(!c.ra8_css_rule_matches(r, &v4, &s_sheet));
    try std.testing.expect(!c.ra8_css_rule_matches(r, &v5, &s_sheet));
}

test "css match class/universal/type" {
    try load(".note { font-weight: bold; } * { font-style: italic; } h2 { text-align: center; }");
    const rc = &s_sheet.rules[0];
    const ru = &s_sheet.rules[1];
    const rt = &s_sheet.rules[2];
    const a = elem(c.k_reflow_tag_p, null, "intro note last");
    const b = elem(c.k_reflow_tag_p, null, "introduction");
    const h2 = elem(c.k_reflow_tag_h2, null, null);
    try std.testing.expect(c.ra8_css_rule_matches(rc, &a, &s_sheet));
    try std.testing.expect(!c.ra8_css_rule_matches(rc, &b, &s_sheet));
    try std.testing.expect(c.ra8_css_rule_matches(ru, &b, &s_sheet));
    try std.testing.expect(c.ra8_css_rule_matches(rt, &h2, &s_sheet));
    try std.testing.expect(!c.ra8_css_rule_matches(rt, &a, &s_sheet));
}

test "css cascade specificity" {
    try load("* { text-align: left; }p { text-align: right; }.c { text-align: center; }#i { text-align: justify; }");
    const el = elem(c.k_reflow_tag_p, "i", "c");
    const r = c.ra8_css_cascade(&s_sheet, &el, noInline(), noInline());
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_align_justify)), r.@"align");

    const el2 = elem(c.k_reflow_tag_p, null, "c");
    const r2 = c.ra8_css_cascade(&s_sheet, &el2, noInline(), noInline());
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_align_center)), r2.@"align");

    var inl = noInline();
    inl.set = @intCast(c.k_ra8_css_set_align);
    inl.@"align" = @intCast(c.k_reflow_align_left);
    const r3 = c.ra8_css_cascade(&s_sheet, &el, noInline(), inl);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_align_left)), r3.@"align");
}

test "css cascade source order" {
    try load("p { text-align: right; } p { text-align: center; }");
    const el = elem(c.k_reflow_tag_p, null, null);
    const r = c.ra8_css_cascade(&s_sheet, &el, noInline(), noInline());
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_align_center)), r.@"align");
}

test "css cascade inheritance" {
    try load("em { font-weight: normal; }");
    var parent = noInline();
    parent.set = @intCast(c.k_ra8_css_set_bold | c.k_ra8_css_set_italic);
    parent.style = @intCast(c.k_reflow_style_bold | c.k_reflow_style_italic);

    const child = elem(c.k_reflow_tag_em, null, null);
    const r = c.ra8_css_cascade(&s_sheet, &child, parent, noInline());
    try std.testing.expect((r.set & @as(u8, @intCast(c.k_ra8_css_set_bold))) != 0);
    try std.testing.expect((r.style & @as(u8, @intCast(c.k_reflow_style_bold))) == 0);
    try std.testing.expect((r.style & @as(u8, @intCast(c.k_reflow_style_italic))) != 0);
}

test "css cascade null guard MC/DC" {
    try load("p { text-align: center; }");
    const el = elem(c.k_reflow_tag_p, null, null);
    var inh = noInline();
    inh.set = @intCast(c.k_ra8_css_set_align);
    inh.@"align" = @intCast(c.k_reflow_align_right);

    const r0 = c.ra8_css_cascade(&s_sheet, &el, inh, noInline());
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_align_center)), r0.@"align");
    const r1 = c.ra8_css_cascade(null, &el, inh, noInline());
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_align_right)), r1.@"align");
    const r2 = c.ra8_css_cascade(&s_sheet, null, inh, noInline());
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_align_right)), r2.@"align");
}

test "css parse color" {
    try load("p { color: #ff8800; } .a { color: #abc; } #b { color: navy; } em { color: bogus; }");
    try std.testing.expect((s_sheet.rules[0].decl.set & @as(u8, @intCast(c.k_ra8_css_set_color))) != 0);
    try std.testing.expectEqual(@as(u32, 0xFF8800), s_sheet.rules[0].decl.color);
    try std.testing.expectEqual(@as(u32, 0xAABBCC), s_sheet.rules[1].decl.color);
    try std.testing.expectEqual(@as(u32, 0x000080), s_sheet.rules[2].decl.color);
    try std.testing.expect((s_sheet.rules[3].decl.set & @as(u8, @intCast(c.k_ra8_css_set_color))) == 0);
}

test "css cascade color" {
    try load("p { color: red; } .hi { color: #00ff00; }");
    const el = elem(c.k_reflow_tag_p, null, "hi");
    const r = c.ra8_css_cascade(&s_sheet, &el, noInline(), noInline());
    try std.testing.expect((r.set & @as(u8, @intCast(c.k_ra8_css_set_color))) != 0);
    try std.testing.expectEqual(@as(u32, 0x00FF00), r.color);

    var parent = noInline();
    parent.set = @intCast(c.k_ra8_css_set_color);
    parent.color = k_css_parent_color;
    const kid = elem(c.k_reflow_tag_strong, null, null);
    const rk = c.ra8_css_cascade(&s_sheet, &kid, parent, noInline());
    try std.testing.expectEqual(@as(u32, 0x123456), rk.color);
}

test "css parse font-size" {
    const fset: u8 = @intCast(c.k_ra8_css_set_fontsize);
    var d = fs("16px");
    try std.testing.expect((d.set & fset) != 0);
    try std.testing.expectEqual(@as(u16, 16), d.font_val);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_ra8_css_font_px)), d.font_unit);
    try std.testing.expect((fs("16pt").set & fset) == 0);
    d = fs("120%");
    try std.testing.expectEqual(@as(u16, 120), d.font_val);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_ra8_css_font_pct)), d.font_unit);
    try std.testing.expect((fs("9x").set & fset) == 0);
    try std.testing.expect((fs("16").set & fset) == 0);
    d = fs("1.5em");
    try std.testing.expectEqual(@as(u16, 150), d.font_val);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_ra8_css_font_pct)), d.font_unit);
    try std.testing.expect((fs("1.5pt").set & fset) == 0);
    d = fs("1.567em");
    try std.testing.expectEqual(@as(u16, 156), d.font_val);
    d = fs("99999px");
    try std.testing.expectEqual(@as(u16, 9999), d.font_val);
    try std.testing.expect((fs("huge").set & fset) == 0);
}

test "css text-decoration-line alias MC/DC" {
    var d1 = noInline();
    const s1 = "text-decoration:underline";
    _ = c.ra8_css_parse_inline(s1, s1.len, &d1);
    try std.testing.expect((d1.style & @as(u8, @intCast(c.k_reflow_style_underline))) != 0);

    var d2 = noInline();
    const s2 = "text-decoration-line:underline";
    _ = c.ra8_css_parse_inline(s2, s2.len, &d2);
    try std.testing.expect((d2.style & @as(u8, @intCast(c.k_reflow_style_underline))) != 0);

    var d3 = noInline();
    const s3 = "text-transform:upper";
    _ = c.ra8_css_parse_inline(s3, s3.len, &d3);
    try std.testing.expectEqual(@as(u8, 0), d3.set);
}

test "css cascade font-size" {
    try load("p { font-size: 14px; } .big { font-size: 200%; }");
    const el = elem(c.k_reflow_tag_p, null, "big");
    const r = c.ra8_css_cascade(&s_sheet, &el, noInline(), noInline());
    try std.testing.expect((r.set & @as(u8, @intCast(c.k_ra8_css_set_fontsize))) != 0);
    try std.testing.expectEqual(@as(u16, 200), r.font_val);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_ra8_css_font_pct)), r.font_unit);

    const el2 = elem(c.k_reflow_tag_p, null, null);
    const r2 = c.ra8_css_cascade(&s_sheet, &el2, noInline(), noInline());
    try std.testing.expectEqual(@as(u16, 14), r2.font_val);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_ra8_css_font_px)), r2.font_unit);
}

test "css display" {
    try load(".h { display: none; } .v { display: block; } p { display: none; }");
    try std.testing.expect((s_sheet.rules[0].decl.set & @as(u8, @intCast(c.k_ra8_css_set_display))) != 0);
    try std.testing.expectEqual(@as(u8, 1), s_sheet.rules[0].decl.display);
    try std.testing.expect((s_sheet.rules[1].decl.set & @as(u8, @intCast(c.k_ra8_css_set_display))) != 0);
    try std.testing.expectEqual(@as(u8, 0), s_sheet.rules[1].decl.display);

    const p = elem(c.k_reflow_tag_p, null, null);
    const rp = c.ra8_css_cascade(&s_sheet, &p, noInline(), noInline());
    try std.testing.expect((rp.set & @as(u8, @intCast(c.k_ra8_css_set_display))) != 0);
    try std.testing.expectEqual(@as(u8, 1), rp.display);

    const h1 = elem(c.k_reflow_tag_h1, null, null);
    const rh1 = c.ra8_css_cascade(&s_sheet, &h1, noInline(), noInline());
    try std.testing.expect((rh1.set & @as(u8, @intCast(c.k_ra8_css_set_display))) == 0);
}

test "css compound selectors" {
    try load("p.note { color: #ff0000; }a#x { text-align: center; }.a.b { color: #0000ff; }p { color: #00ff00; }");
    try std.testing.expectEqual(@as(u16, 3), s_sheet.rule_count);
    const rnote = &s_sheet.rules[0];
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_tag_p)), rnote.sel_tag);
    try std.testing.expect(rnote.class_len > 0);

    const p_note = elem(c.k_reflow_tag_p, null, "intro note");
    const p_plain = elem(c.k_reflow_tag_p, null, null);
    const h1_note = elem(c.k_reflow_tag_h1, null, "note");
    try std.testing.expect(c.ra8_css_rule_matches(rnote, &p_note, &s_sheet));
    try std.testing.expect(!c.ra8_css_rule_matches(rnote, &p_plain, &s_sheet));
    try std.testing.expect(!c.ra8_css_rule_matches(rnote, &h1_note, &s_sheet));

    const r1 = c.ra8_css_cascade(&s_sheet, &p_note, noInline(), noInline());
    try std.testing.expectEqual(@as(u32, 0xFF0000), r1.color);
    const r2 = c.ra8_css_cascade(&s_sheet, &p_plain, noInline(), noInline());
    try std.testing.expectEqual(@as(u32, 0x00FF00), r2.color);
}

test "css resolve skip-guard MC/DC" {
    const p = elem(c.k_reflow_tag_p, null, null);
    try load("p { text-align: center; }");
    const r1 = c.ra8_css_cascade(&s_sheet, &p, noInline(), noInline());
    try std.testing.expect((r1.set & @as(u8, @intCast(c.k_ra8_css_set_align))) != 0);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_align_center)), r1.@"align");

    try load("h1 { text-align: center; }");
    const r2 = c.ra8_css_cascade(&s_sheet, &p, noInline(), noInline());
    try std.testing.expect((r2.set & @as(u8, @intCast(c.k_ra8_css_set_align))) == 0);

    try load("p { font-weight: bold; }");
    const r3 = c.ra8_css_cascade(&s_sheet, &p, noInline(), noInline());
    try std.testing.expect((r3.set & @as(u8, @intCast(c.k_ra8_css_set_align))) == 0);
}

test "css resolve winner-selection MC/DC" {
    const pid = elem(c.k_reflow_tag_p, "i", null);
    const p = elem(c.k_reflow_tag_p, null, null);
    try load("#i { text-align: center; } p { text-align: right; }");
    const v1 = c.ra8_css_cascade(&s_sheet, &pid, noInline(), noInline());
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_align_center)), v1.@"align");

    try load("p { text-align: right; }");
    const v2 = c.ra8_css_cascade(&s_sheet, &p, noInline(), noInline());
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_align_right)), v2.@"align");

    try load("p { text-align: right; } #i { text-align: center; }");
    const v3 = c.ra8_css_cascade(&s_sheet, &pid, noInline(), noInline());
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_align_center)), v3.@"align");

    try load("p { text-align: right; } p { text-align: center; }");
    const v4 = c.ra8_css_cascade(&s_sheet, &p, noInline(), noInline());
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_align_center)), v4.@"align");
}

test "css null guards" {
    var d = noInline();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_css_sheet_reset(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_css_parse(null, "p{}", 3));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_css_parse(&s_sheet, null, 3));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_css_parse_inline(null, 0, &d));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_css_parse_inline("x", 1, null));
    try std.testing.expect(!c.ra8_css_rule_matches(null, null, null));
}

test "css @font-face parse" {
    try load(
        "@font-face{font-family:\"Body\";src:url(fonts/Body.ttf)}" ++
            "@font-face{font-family:Body;font-weight:bold;src:url('fonts/Body-Bold.ttf')}" ++
            "@font-face{font-family:Body;font-style:italic;src:url(fonts/Body-It.ttf)}" ++
            "p{color:red}",
    );
    try std.testing.expectEqual(@as(u16, 3), s_sheet.face_count);
    try std.testing.expectEqual(@as(u16, 1), s_sheet.rule_count);
    try std.testing.expectEqual(@as(u8, 0), s_sheet.faces[0].weight_bold);
    try std.testing.expectEqual(@as(u8, 0), s_sheet.faces[0].style_italic);

    var src: [*c]const u8 = null;
    var slen: u16 = 0;
    try std.testing.expect(c.ra8_css_face_src(&s_sheet, 0, &src, &slen));
    try std.testing.expectEqualStrings("fonts/Body.ttf", src[0..slen]);
    try std.testing.expectEqual(@as(u8, 1), s_sheet.faces[1].weight_bold);
    try std.testing.expect(c.ra8_css_face_src(&s_sheet, 1, &src, &slen));
    try std.testing.expectEqualStrings("fonts/Body-Bold.ttf", src[0..slen]);
    try std.testing.expectEqual(@as(u8, 1), s_sheet.faces[2].style_italic);
}

test "css font-family cascade" {
    try load("@font-face{font-family:Body;src:url(b.ttf)}p{font-family:Body}");
    const p = elem(c.k_reflow_tag_p, null, null);
    const ps = c.ra8_css_cascade(&s_sheet, &p, noInline(), noInline());
    try std.testing.expect((ps.set & @as(u8, @intCast(c.k_ra8_css_set_family))) != 0);
    try std.testing.expectEqualStrings("Body", s_sheet.names[ps.family_off .. ps.family_off + ps.family_len]);

    const em = elem(c.k_reflow_tag_em, null, null);
    const es = c.ra8_css_cascade(&s_sheet, &em, ps, noInline());
    try std.testing.expect((es.set & @as(u8, @intCast(c.k_ra8_css_set_family))) != 0);
    try std.testing.expectEqualStrings("Body", s_sheet.names[es.family_off .. es.family_off + es.family_len]);
}

test "css @font-face match MC/DC" {
    try load("@font-face{font-family:BI;font-weight:bold;font-style:italic;src:url(bi.ttf)}");
    try std.testing.expectEqual(@as(i16, 0), c.ra8_css_match_face(&s_sheet, "BI", 2, true, true));
    try std.testing.expectEqual(c.k_ra8_css_no_face, c.ra8_css_match_face(&s_sheet, "BI", 2, false, true));
    try std.testing.expectEqual(c.k_ra8_css_no_face, c.ra8_css_match_face(&s_sheet, "BI", 2, true, false));

    try load("@font-face{font-family:Body;src:url(r.ttf)}@font-face{font-family:Body;font-weight:bold;src:url(b.ttf)}");
    try std.testing.expectEqual(@as(i16, 0), c.ra8_css_match_face(&s_sheet, "Body", 4, false, false));
    try std.testing.expectEqual(@as(i16, 1), c.ra8_css_match_face(&s_sheet, "Body", 4, true, false));
    try std.testing.expectEqual(@as(i16, 0), c.ra8_css_match_face(&s_sheet, "Body", 4, true, true));
    try std.testing.expectEqual(@as(i16, 0), c.ra8_css_match_face(&s_sheet, "body", 4, false, false));
    try std.testing.expectEqual(c.k_ra8_css_no_face, c.ra8_css_match_face(&s_sheet, "Other", 5, false, false));
}

test "css @font-face null guards" {
    try load("@font-face{font-family:Body;src:url(b.ttf)}");
    var src: [*c]const u8 = null;
    var slen: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_css_no_face, c.ra8_css_match_face(null, "Body", 4, false, false));
    try std.testing.expectEqual(c.k_ra8_css_no_face, c.ra8_css_match_face(&s_sheet, null, 4, false, false));
    try std.testing.expectEqual(c.k_ra8_css_no_face, c.ra8_css_match_face(&s_sheet, "Body", 0, false, false));
    try std.testing.expect(!c.ra8_css_face_src(null, 0, &src, &slen));
    try std.testing.expect(!c.ra8_css_face_src(&s_sheet, 99, &src, &slen));
    try std.testing.expect(!c.ra8_css_face_src(&s_sheet, 0, null, &slen));
}

test "css descendant selectors" {
    try load(".chapter p { font-weight: bold; }\np { font-style: italic; }");
    try std.testing.expectEqual(@as(u16, 2), s_sheet.rule_count);
    try std.testing.expectEqual(@as(u8, 1), s_sheet.rules[0].anc_count);
    try std.testing.expect(s_sheet.rules[0].anc[0].class_len > 0);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_reflow_tag_p)), s_sheet.rules[0].sel_tag);

    const inh = noInline();
    const inl = noInline();
    const p = elem(c.k_reflow_tag_p, null, null);
    const h1 = elem(c.k_reflow_tag_h1, null, null);
    const chap = [_]c.ra8_css_element_t{elem(c.k_reflow_tag_h1, null, "chapter")};

    const c1 = c.ra8_css_cascade_ctx(&s_sheet, &p, inh, inl, &chap, 1);
    try std.testing.expect((c1.style & @as(u8, @intCast(c.k_reflow_style_bold))) != 0);
    try std.testing.expect((c1.style & @as(u8, @intCast(c.k_reflow_style_italic))) != 0);

    const c3 = c.ra8_css_cascade_ctx(&s_sheet, &p, inh, inl, null, 0);
    try std.testing.expect((c3.style & @as(u8, @intCast(c.k_reflow_style_bold))) == 0);
    try std.testing.expect((c3.style & @as(u8, @intCast(c.k_reflow_style_italic))) != 0);

    const c2 = c.ra8_css_cascade_ctx(&s_sheet, &h1, inh, inl, &chap, 1);
    try std.testing.expect((c2.style & @as(u8, @intCast(c.k_reflow_style_bold))) == 0);

    try load(".chapter p { color: #ff0000; }\np { color: #0000ff; }");
    const cs = c.ra8_css_cascade_ctx(&s_sheet, &p, inh, inl, &chap, 1);
    try std.testing.expect((cs.set & @as(u8, @intCast(c.k_ra8_css_set_color))) != 0);
    try std.testing.expectEqual(@as(u32, 0xFF0000), cs.color);

    try load("p em { text-decoration: underline; }");
    try std.testing.expectEqual(@as(u16, 1), s_sheet.rule_count);
    try std.testing.expectEqual(@as(u8, 1), s_sheet.rules[0].anc_count);
    const em = elem(c.k_reflow_tag_em, null, null);
    const pa = [_]c.ra8_css_element_t{elem(c.k_reflow_tag_p, null, null)};
    const ce = c.ra8_css_cascade_ctx(&s_sheet, &em, inh, inl, &pa, 1);
    try std.testing.expect((ce.style & @as(u8, @intCast(c.k_reflow_style_underline))) != 0);
    const cen = c.ra8_css_cascade_ctx(&s_sheet, &em, inh, inl, null, 0);
    try std.testing.expect((cen.style & @as(u8, @intCast(c.k_reflow_style_underline))) == 0);

    try load(".a .b .c .d .e p { font-weight: bold; }");
    try std.testing.expectEqual(@as(u16, 0), s_sheet.rule_count);
}

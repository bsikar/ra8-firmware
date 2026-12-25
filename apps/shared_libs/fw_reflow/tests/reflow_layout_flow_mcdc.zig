// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC tests for the layout engine's line / anchor / page decisions
//! (`test_reflow_layout_flow_mcdc.c` port).

const std = @import("std");
const c = @import("fw_reflow");
extern const k_fixture_ahem: [1]u8;
extern const k_fixture_ahem_len: u32;
const u = @import("reflow_layout_test_util.zig");

const k_page_poison: u32 = 0xFFFFFFFF;
const k_anchor_buf_entries: u32 = 260;
const k_anchor_buf_cap: usize = (260 * 21) + 32;

var s_anchor_html: [k_anchor_buf_cap]u8 = @splat(0);

test "priv_finish_line MC/DC: (hi<=lo)||(slack<=0)" {
    // V1 control: short right-aligned line -> slack > 0 -> glyph shifts right.
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay("<html><body><p style=\"text-align:right\">Hi</p></body></html>");
    try std.testing.expect(u.s_eng.glyph_count > 0);
    try std.testing.expect(u.s_eng.glyphs[0].x > @as(i32, @intCast(c.k_reflow_margin_px)));

    // V2: single word wider than column -> slack <= 0 -> shift skipped.
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay("<html><body><p style=\"text-align:right\">WWWWWWWWWWWWWWWWWWWWWWWW</p></body></html>");
    try std.testing.expect(u.s_eng.glyph_count > 0);
    try std.testing.expect(u.s_eng.glyphs[0].x < @as(i32, u.k_vp_w_half));

    // V3: hi <= lo.
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay("<html><body><p style=\"text-align:right\">a WWWWWWWWWWWWWWWWWWWWWWWW b</p></body></html>");
    try std.testing.expect(u.s_eng.glyph_count > 0);
}

test "priv_open_block MC/DC: (text_len>0) && (anchor_count<max)" {
    // V1: block with id -> anchor recorded and resolvable.
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay("<html><body><p id=\"top\">Hello world</p></body></html>");
    try std.testing.expect(u.s_eng.anchor_count >= 1);
    var page: u32 = k_page_poison;
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_find_anchor(&u.s_eng, "top", 3, &page));
    try std.testing.expect(page < u.s_eng.page_count);

    // V2: block with no id -> no anchor captured.
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay("<html><body><p>Hello world</p></body></html>");
    try std.testing.expectEqual(@as(u32, 0), u.s_eng.anchor_count);

    // V3: multiple ided blocks -> pool guard caps anchor_count.
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay("<html><body><p id=\"a\">x</p><p id=\"b\">y</p><p id=\"c\">z</p></body></html>");
    try std.testing.expect(u.s_eng.anchor_count >= 3);
    try std.testing.expect(u.s_eng.anchor_count <= c.k_reflow_max_anchors);
}

test "priv_build_link_rects MC/DC: wrapped-link run extension" {
    // V1: long link wraps across two lines -> two rects, same target.
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay("<html><body><p><a href=\"x\">aaaa bbbb cccc dddd eeee ffff gggg</a></p></body></html>");
    try std.testing.expect(u.s_eng.link_rect_count >= 2);
    try std.testing.expectEqual(u.s_eng.link_rects[0].target, u.s_eng.link_rects[1].target);

    // V2: short link mid-paragraph -> exactly one rect.
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay("<html><body><p>go <a href=\"y\">here</a> now</p></body></html>");
    try std.testing.expectEqual(@as(u32, 1), u.s_eng.link_rect_count);
}

test "priv_layout_tokens MC/DC: trailing glyph || image flush" {
    var arena = c.ra8_img_arena_t{ .base = &u.s_img_scratch, .cap = u.s_img_scratch.len, .offset = 0, .live = 0 };

    // V1: plain paragraph -> glyphs pending -> flushed.
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    const pages_v1 = try u.lay("<html><body><p>final glyph flush</p></body></html>");
    try std.testing.expect(pages_v1 >= 1);
    try std.testing.expect(u.s_eng.glyph_count > 0);

    // V2: paragraph then tall image on short page -> image-only final page.
    u.s_loader_select = .tall;
    try u.initEngine(u.k_vp_w, u.k_vp_h_short);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    const pages_v2 = try u.lay("<html><body><p>page one text</p><p><img src=\"t.png\"></p></body></html>");
    try std.testing.expect(pages_v2 >= 2);
    try std.testing.expect(u.s_eng.image_box_count >= 1);
    const last_box = u.s_eng.image_box_count - 1;
    const last_page = u.s_eng.page_count - 1;
    try std.testing.expectEqual(last_page, u.s_eng.image_boxes[last_box].page_index);

    // V3: empty body -> 0 pages.
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    const pages_v3 = try u.lay("<html><body></body></html>");
    try std.testing.expectEqual(@as(u32, 0), pages_v3);
}

test "reflow_register_face MC/DC: offset<0 || InitFont==0" {
    // V1: valid Ahem face registers.
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    try std.testing.expectEqual(@as(u8, 0), u.s_eng.face_count);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_register_face(&u.s_eng, 0, @ptrCast(&k_fixture_ahem), k_fixture_ahem_len),
    );
    try std.testing.expectEqual(@as(u8, 1), u.s_eng.face_count);

    // V2 / V3: junk blobs rejected.
    const k_junk_face_a = [_]u8{ 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 };
    const k_junk_face_b = [_]u8{ 0xFF, 0xFF, 0xFF, 0xFF, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 };
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.reflow_register_face(&u.s_eng, 1, &k_junk_face_a, k_junk_face_a.len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.reflow_register_face(&u.s_eng, 1, &k_junk_face_b, k_junk_face_b.len),
    );
    try std.testing.expectEqual(@as(u8, 1), u.s_eng.face_count);
}

test "priv_finish_line L500 MC/DC: (hi<=lo)||(slack<=0) -- slack arm" {
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay("<html><body><p style=\"text-align:center\">Hi</p></body></html>");
    try std.testing.expect(u.s_eng.glyph_count > 0);
    try std.testing.expect(u.s_eng.glyphs[0].x > @as(i32, @intCast(c.k_reflow_margin_px)));

    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay("<html><body><p style=\"text-align:center\">WWWWWWWWWWWWWWWW</p></body></html>");
    try std.testing.expect(u.s_eng.glyph_count > 0);
    try std.testing.expect(u.s_eng.glyphs[0].x < @as(i32, u.k_vp_w_half));
}

fn emitAnchorParagraph(buf: []u8, pos: usize, k: u32) usize {
    var out = pos;
    var v = k;
    var d: [4]u8 = @splat(0);
    var ndig: u8 = 0;
    while (true) {
        d[2 - ndig] = @intCast('0' + (v % 10));
        v /= 10;
        ndig += 1;
        if (v == 0 or ndig >= 3) break;
    }
    const open = "<p id=\"id";
    const mid = "\">x</p>";
    for (open) |ch| {
        buf[out] = ch;
        out += 1;
    }
    var j: u8 = 3 - ndig;
    while (j < 3) : (j += 1) {
        buf[out] = d[j];
        out += 1;
    }
    for (mid) |ch| {
        buf[out] = ch;
        out += 1;
    }
    return out;
}

fn buildAnchorHtml(buf: []u8, n: u32) usize {
    const hdr = "<html><body>";
    const ftr = "</body></html>";
    const k_entry_max_len: usize = 21;
    const needed = hdr.len + (@as(usize, n) * k_entry_max_len) + ftr.len + 1;
    if (needed > buf.len) return 0;

    var pos: usize = 0;
    for (hdr) |ch| {
        buf[pos] = ch;
        pos += 1;
    }
    for (0..n) |k| {
        pos = emitAnchorParagraph(buf, pos, @intCast(k));
    }
    for (ftr) |ch| {
        buf[pos] = ch;
        pos += 1;
    }
    buf[pos] = 0;
    return pos;
}

test "priv_open_block L708 MC/DC: anchor pool full (C2-false arm)" {
    const len = buildAnchorHtml(&s_anchor_html, k_anchor_buf_entries);
    try std.testing.expect(len > 0);
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay(s_anchor_html[0..len]);
    try std.testing.expectEqual(c.k_reflow_max_anchors, u.s_eng.anchor_count);
}

test "priv_page_has_content L849 MC/DC: glyph-OR-image conditions" {
    var arena = c.ra8_img_arena_t{ .base = &u.s_img_scratch, .cap = u.s_img_scratch.len, .offset = 0, .live = 0 };

    // V1
    u.s_loader_select = .tall;
    try u.initEngine(u.k_vp_w, u.k_vp_h_short);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    const pages_v1 = try u.lay("<html><body><p>text first</p><p><img src=\"t.png\"></p></body></html>");
    try std.testing.expect(pages_v1 >= 2);
    try std.testing.expect(u.s_eng.image_box_count >= 1);

    // V2
    u.s_loader_select = .tall;
    try u.initEngine(u.k_vp_w, u.k_vp_h_short);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    _ = try u.lay("<html><body><p><img src=\"t.png\"></p></body></html>");
    try std.testing.expect(u.s_eng.image_box_count >= 1);
    try std.testing.expectEqual(@as(u32, 0), u.s_eng.image_boxes[0].page_index);

    // V3
    u.s_loader_select = .tall;
    try u.initEngine(u.k_vp_w, u.k_vp_h_short);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    const pages_v3 = try u.lay("<html><body><p><img src=\"a.png\"></p><p><img src=\"b.png\"></p></body></html>");
    try std.testing.expect(pages_v3 >= 2);
    try std.testing.expect(u.s_eng.image_box_count >= 2);
    _ = u.lineCount();
}

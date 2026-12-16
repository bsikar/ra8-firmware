// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC tests for the layout engine's image / table decisions
//! (`test_reflow_layout_content_mcdc.c` port).

const std = @import("std");
const c = @import("fw_reflow");
const u = @import("reflow_layout_test_util.zig");

test "priv_apply_image MC/DC: loader && arena && text_len" {
    var arena = c.ra8_img_arena_t{ .base = &u.s_img_scratch, .cap = u.s_img_scratch.len, .offset = 0, .live = 0 };

    // V1: all three true -> 2x2 image is placed as a box.
    u.s_loader_select = .png_2x2;
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    _ = try u.lay("<html><body><p>before<img src=\"f.png\">after</p></body></html>");
    try std.testing.expect(u.s_eng.image_box_count >= 1);

    // V2: no loader -> placeholder (no box).
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay("<html><body><p>before<img src=\"f.png\">after</p></body></html>");
    try std.testing.expectEqual(@as(u32, 0), u.s_eng.image_box_count);

    // V3: loader bound but arena NULL -> placeholder (no box).
    u.s_loader_select = .png_2x2;
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, null));
    _ = try u.lay("<html><body><p>before<img src=\"f.png\">after</p></body></html>");
    try std.testing.expectEqual(@as(u32, 0), u.s_eng.image_box_count);

    // V4: loader + arena bound but empty src (text_len == 0) -> placeholder.
    u.s_loader_select = .png_2x2;
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    _ = try u.lay("<html><body><p>before<img src=\"\">after</p></body></html>");
    try std.testing.expectEqual(@as(u32, 0), u.s_eng.image_box_count);
}

test "priv_image_resolve_size MC/DC: probe-fail OR + degenerate column" {
    var arena = c.ra8_img_arena_t{ .base = &u.s_img_scratch, .cap = u.s_img_scratch.len, .offset = 0, .live = 0 };

    // V1: real 2x2, normal viewport -> resolved -> box recorded.
    u.s_loader_select = .png_2x2;
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    _ = try u.lay("<html><body><p><img src=\"f.png\"></p></body></html>");
    try std.testing.expect(u.s_eng.image_box_count >= 1);

    // V2: junk bytes -> probe fails -> placeholder fallback (no box).
    u.s_loader_select = .junk;
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    _ = try u.lay("<html><body><p><img src=\"f.png\"></p></body></html>");
    try std.testing.expectEqual(@as(u32, 0), u.s_eng.image_box_count);

    // V3: real PNG but 32px viewport -> col_w == 0 -> resolve fails -> no box.
    u.s_loader_select = .png_2x2;
    try u.initEngine(u.k_vp_w_tiny, u.k_vp_h);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    _ = try u.lay("<html><body><p><img src=\"f.png\"></p></body></html>");
    try std.testing.expectEqual(@as(u32, 0), u.s_eng.image_box_count);

    // V5: probe SUCCEEDS but reports width 0 -> iw guard alone flips.
    u.s_loader_select = .bmp_zero_w;
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    _ = try u.lay("<html><body><p><img src=\"f.png\"></p></body></html>");
    try std.testing.expectEqual(@as(u32, 0), u.s_eng.image_box_count);

    // V6: probe SUCCEEDS but reports height 0 -> ih guard alone flips.
    u.s_loader_select = .bmp_zero_h;
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    _ = try u.lay("<html><body><p><img src=\"f.png\"></p></body></html>");
    try std.testing.expectEqual(@as(u32, 0), u.s_eng.image_box_count);

    u.s_loader_select = .png_2x2;
}

test "priv_place_image MC/DC: (y+bh>bottom) && page_has_content" {
    var arena = c.ra8_img_arena_t{ .base = &u.s_img_scratch, .cap = u.s_img_scratch.len, .offset = 0, .live = 0 };

    // V1: paragraph then tall image on a short page -> pre-break -> >= 2 pages.
    u.s_loader_select = .tall;
    try u.initEngine(u.k_vp_w, u.k_vp_h_short);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    const pages_v1 = try u.lay("<html><body><p>some text here</p><p><img src=\"t.png\"></p></body></html>");
    try std.testing.expect(pages_v1 >= 2);
    try std.testing.expect(u.s_eng.image_box_count >= 1);

    // V2: tall image first on an empty short page -> no pre-break (page 0).
    u.s_loader_select = .tall;
    try u.initEngine(u.k_vp_w, u.k_vp_h_short);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    _ = try u.lay("<html><body><p><img src=\"t.png\"></p></body></html>");
    try std.testing.expect(u.s_eng.image_box_count >= 1);
    try std.testing.expectEqual(@as(u32, 0), u.s_eng.image_boxes[0].page_index);

    // V3: small image after a paragraph on a tall page -> fits, no break.
    u.s_loader_select = .png_2x2;
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    const pages_v3 = try u.lay("<html><body><p>tiny</p><p><img src=\"s.png\"></p></body></html>");
    try std.testing.expectEqual(@as(u32, 1), pages_v3);
    try std.testing.expect(u.s_eng.image_box_count >= 1);
}

test "priv_layout_table MC/DC: cell/row start + in-cell wrap" {
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    const pages = try u.lay(
        "<html><body><table>" ++
            "<tr><th>Name here now</th><th>Value here now</th></tr>" ++
            "<tr><td>alpha beta gamma</td><td>delta epsilon zeta</td></tr>" ++
            "</table></body></html>",
    );
    try std.testing.expect(pages >= 1);
    try std.testing.expect(u.s_eng.glyph_count > 0);

    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay("<html><body><table><tr><td>Supercalifragilisticexpialidocious</td></tr></table></body></html>");
    try std.testing.expect(u.s_eng.glyph_count > 0);
}

test "priv_layout_row MC/DC: (y+row_h>bottom) && (y>margin)" {
    try u.initEngine(u.k_vp_w, u.k_vp_h_short);
    const pages = try u.lay(
        "<html><body><table>" ++
            "<tr><td>r1</td></tr><tr><td>r2</td></tr>" ++
            "<tr><td>r3</td></tr><tr><td>r4</td></tr>" ++
            "<tr><td>r5</td></tr><tr><td>r6</td></tr>" ++
            "<tr><td>r7</td></tr><tr><td>r8</td></tr>" ++
            "</table></body></html>",
    );
    try std.testing.expect(pages >= 2);

    try u.initEngine(u.k_vp_w, u.k_vp_h);
    const one = try u.lay("<html><body><table><tr><td>only</td></tr></table></body></html>");
    try std.testing.expectEqual(@as(u32, 1), one);
}

test "priv_image_resolve_size L926 MC/DC: avail_h<1 arm" {
    var arena = c.ra8_img_arena_t{ .base = &u.s_img_scratch, .cap = u.s_img_scratch.len, .offset = 0, .live = 0 };
    u.s_loader_select = .png_2x2;
    try u.initEngine(u.k_vp_w, u.k_vp_h_tiny);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    _ = try u.lay("<html><body><p><img src=\"f.png\"></p></body></html>");
    try std.testing.expectEqual(@as(u32, 0), u.s_eng.image_box_count);
}

test "priv_place_image L1015 MC/DC: post-record overflow check" {
    var arena = c.ra8_img_arena_t{ .base = &u.s_img_scratch, .cap = u.s_img_scratch.len, .offset = 0, .live = 0 };

    // V1: two sequential tall images on a short page.
    u.s_loader_select = .tall;
    try u.initEngine(u.k_vp_w, u.k_vp_h_short);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    const pages_v1 = try u.lay("<html><body><p><img src=\"a.png\"></p><p><img src=\"b.png\"></p></body></html>");
    try std.testing.expect(pages_v1 >= 2);
    try std.testing.expect(u.s_eng.image_box_count >= 2);

    // V2: small 2x2 image on a full-height page -> single page.
    u.s_loader_select = .png_2x2;
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&u.s_eng, u.testImageLoader, null, &arena));
    const pages_v2 = try u.lay("<html><body><p><img src=\"s.png\"></p></body></html>");
    try std.testing.expectEqual(@as(u32, 1), pages_v2);
    try std.testing.expect(u.s_eng.image_box_count >= 1);
}

test "priv_is_cell_start L1228/priv_is_row_start L1236/priv_cell_text L1325 MC/DC" {
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    const pages = try u.lay(
        "<html><body><table>" ++
            "<tr><th>Name</th><th>Val</th></tr>" ++
            "<tr><td>ab cd</td><td>ef gh</td></tr>" ++
            "<tr><td>ijkl mn</td><td>op qr</td></tr>" ++
            "</table></body></html>",
    );
    try std.testing.expect(pages >= 1);
    try std.testing.expect(u.s_eng.glyph_count > 0);

    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay("<html><body><table><tr><th>Alpha</th><th>Beta</th></tr></table></body></html>");
    try std.testing.expect(u.s_eng.glyph_count > 0);
}

test "priv_cell_text L1325 MC/DC: (*cx>cell_x) && (cx+adv<=cell_right)" {
    const k_glyphs_ab_cd: u32 = 5;
    const k_glyphs_hello: u32 = 5;

    // V1
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay("<html><body><table><tr><td>ab cd</td></tr></table></body></html>");
    try std.testing.expect(u.s_eng.glyph_count >= k_glyphs_ab_cd);

    // V2
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay("<html><body><table><tr><td>hello</td></tr></table></body></html>");
    try std.testing.expect(u.s_eng.glyph_count >= k_glyphs_hello);

    // V3
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    _ = try u.lay("<html><body><table><tr><td>aaaaaaaaa bbb</td></tr></table></body></html>");
    try std.testing.expect(u.s_eng.glyph_count > 0);
}

test "priv_layout_row L1452 MC/DC: C2-false (row at top margin)" {
    try u.initEngine(u.k_vp_w, u.k_vp_h_short);
    const pages = try u.lay("<html><body><table><tr><td>a b c d e f g h i j k l m n o p</td></tr></table></body></html>");
    try std.testing.expect(pages >= 1);
    try std.testing.expect(u.s_eng.glyph_count > 0);
}

test "priv_is_row_start MC/DC: stray text + non-tr block at table level" {
    try u.initEngine(u.k_vp_w, u.k_vp_h);
    const pages = try u.lay("<html><body><table>skip<p>stray</p><tr><td>cell</td></tr></table></body></html>");
    try std.testing.expect(pages >= 1);
    try std.testing.expect(u.s_eng.glyph_count > 0);
    _ = u.lineCount();
}

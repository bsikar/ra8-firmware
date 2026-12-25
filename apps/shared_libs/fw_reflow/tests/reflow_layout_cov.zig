// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Line-coverage tests for `apps/shared_libs/fw_reflow/src/reflow_layout.zig`
//! (`test_reflow_layout_cov.c` port).

const std = @import("std");
const c = @import("fw_reflow");
extern const k_fixture_ahem: [1]u8;
extern const k_fixture_ahem_len: u32;

const k_cov_vp_w: u16 = 200;
const k_cov_vp_h: u16 = 160;
const k_cov_vp_h_tall: u16 = 400;
const k_cov_vp_w_narrow: u16 = 80;
const k_cov_font_px: u16 = 16;

const k_cov_body_color: u32 = 0xFFFFFF;
const k_cov_link_color: u32 = 0x3060FF;

const k_cov_arena_cap: usize = 64 * 1024;
const k_cov_junk_font_n: usize = 64;

var s_eng: c.reflow_t = std.mem.zeroes(c.reflow_t);
var s_arena_buf: [k_cov_arena_cap]u8 = @splat(0);

const s_png_2x2 = [_]u8{
    137, 80,  78,  71, 13,  10,  26,  10,  0,   0,   0,   13,  73,  72,  68,  82,  0,   0,  0,   2,
    0,   0,   0,   2,  8,   2,   0,   0,   0,   253, 212, 154, 115, 0,   0,   0,   22,  73, 68,  65,
    84,  120, 156, 99, 248, 207, 192, 192, 240, 159, 129, 145, 129, 225, 255, 255, 255, 12, 0,   30,
    246, 4,   253, 9,  237, 52,  62,  0,   0,   0,   0,   73,  69,  78,  68,  174, 66,  96, 130,
};

fn pngLoader(ctx: ?*anyopaque, href: [*]const u8, href_len: c_uint, out: ?*[*]const u8, out_len: ?*usize) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = href;
    _ = href_len;
    out.?.* = &s_png_2x2;
    out_len.?.* = s_png_2x2.len;
    return c.k_ra8_ok;
}

fn failLoader(ctx: ?*anyopaque, href: [*]const u8, href_len: c_uint, out: ?*[*]const u8, out_len: ?*usize) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = href;
    _ = href_len;
    _ = out;
    _ = out_len;
    return c.k_ra8_err_not_found;
}

fn initEng(w: u16, h: u16) c.ra8_err_t {
    return c.reflow_init(
        w,
        h,
        @ptrCast(&k_fixture_ahem),
        k_fixture_ahem_len,
        k_cov_font_px,
        k_cov_body_color,
        k_cov_link_color,
        &s_eng,
    );
}

fn lay(doc: []const u8, w: u16, h: u16) !u32 {
    var pages: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, initEng(w, h));
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_eng, doc.ptr, @intCast(doc.len), &pages));
    return pages;
}

test "layout cov: heading font scales h4/h5/h6" {
    const pages = try lay("<h4>Four</h4><h5>Five</h5><h6>Six</h6>", k_cov_vp_w, k_cov_vp_h);
    try std.testing.expect(pages >= 1);
    try std.testing.expect(s_eng.glyph_count > 0);
}

test "layout cov: junk font -> run_layout validation_failed" {
    var junk_font: [k_cov_junk_font_n]u8 = @splat(0);
    @memcpy(junk_font[0..8], &[_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 });
    var pages: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(k_cov_vp_w, k_cov_vp_h, &junk_font, k_cov_junk_font_n, k_cov_font_px, k_cov_body_color, k_cov_link_color, &s_eng),
    );
    const doc = "<p>Hi</p>";
    const err = c.reflow_layout_chapter(&s_eng, doc.ptr, @intCast(doc.len), &pages);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, err);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.reflow_run_layout(&s_eng));
}

test "layout cov: multi-page finish_page" {
    const doc = "<p>aaaa</p><p>bbbb</p><p>cccc</p><p>dddd</p><p>eeee</p><p>ffff</p>" ++
        "<p>gggg</p><p>hhhh</p><p>iiii</p><p>jjjj</p><p>kkkk</p><p>llll</p>" ++
        "<p>mmmm</p><p>nnnn</p><p>oooo</p><p>pppp</p><p>qqqq</p><p>rrrr</p>";
    const pages = try lay(doc, k_cov_vp_w, k_cov_vp_h);
    try std.testing.expect(pages >= 2);
    try std.testing.expect(s_eng.glyph_count > 0);
}

test "layout cov: justify remainder + no-space early-out" {
    var pages = try lay("<p style=\"text-align:justify\">a b c d e f g h i j k l m n o p q r s t u v w x</p>", k_cov_vp_w, k_cov_vp_h_tall);
    try std.testing.expect(pages >= 1);
    try std.testing.expect(s_eng.glyph_count > 0);

    pages = try lay("<p style=\"text-align:justify\">aaaaaaaaaaaaaaaaaaaaaaaa bbbbbbbbbbbbbbbbbbbbbbbb</p>", k_cov_vp_w_narrow, k_cov_vp_h_tall);
    try std.testing.expect(pages >= 1);
    try std.testing.expect(s_eng.glyph_count > 0);
}

test "layout cov: right-align slack<=0 early-out" {
    const pages = try lay("<p style=\"text-align:right\">aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa</p>", k_cov_vp_w_narrow, k_cov_vp_h_tall);
    try std.testing.expect(pages >= 1);
    try std.testing.expect(s_eng.glyph_count > 0);
}

test "layout cov: open block + rule with dirty line" {
    const pages = try lay("<p>Lead text<blockquote>Quote body<hr>tail</blockquote></p>", k_cov_vp_w, k_cov_vp_h_tall);
    try std.testing.expect(pages >= 1);
    try std.testing.expect(s_eng.glyph_count > 0);
}

test "layout cov: image placeholder wrap (no loader)" {
    const pages = try lay("<p>aaaaaaa<img src=\"x.png\"/>tail</p>", k_cov_vp_w_narrow, k_cov_vp_h_tall);
    try std.testing.expect(pages >= 1);
    try std.testing.expect(s_eng.glyph_count > 0);
}

test "layout cov: image loader failure -> placeholder fallback" {
    try std.testing.expectEqual(c.k_ra8_ok, initEng(k_cov_vp_w, k_cov_vp_h_tall));
    var arena = c.ra8_img_arena_t{ .base = &s_arena_buf, .cap = s_arena_buf.len, .offset = 0, .live = 0 };
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&s_eng, failLoader, null, &arena));

    var pages: u32 = 0;
    const doc = "<p>Before<img src=\"broken.png\"/>After</p>";
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_eng, doc.ptr, @intCast(doc.len), &pages));
    try std.testing.expect(pages >= 1);
    try std.testing.expect(s_eng.glyph_count > 0);
    try std.testing.expectEqual(@as(u32, 0), s_eng.image_box_count);
}

test "layout cov: real image block recorded" {
    try std.testing.expectEqual(c.k_ra8_ok, initEng(k_cov_vp_w, k_cov_vp_h_tall));
    var arena = c.ra8_img_arena_t{ .base = &s_arena_buf, .cap = s_arena_buf.len, .offset = 0, .live = 0 };
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&s_eng, pngLoader, null, &arena));

    var pages: u32 = 0;
    const doc = "<p>Figure:</p><img src=\"cover.png\"/><p>After.</p>";
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_eng, doc.ptr, @intCast(doc.len), &pages));
    try std.testing.expect(pages >= 1);
    try std.testing.expect(s_eng.image_box_count >= 1);
}

test "layout cov: full table layout" {
    const doc = "<table>\n  <tr> <td>Alpha</td> <td>Beta</td> </tr>\n  <tr> <td>Gamma</td> <td>Delta</td> </tr>\n</table>";
    const pages = try lay(doc, k_cov_vp_w, k_cov_vp_h_tall);
    try std.testing.expect(pages >= 1);
    try std.testing.expect(s_eng.glyph_count > 0);
}

test "layout cov: table mid-line + empty table" {
    var pages = try lay("<p>Intro<table><tr><td>Cell</td></tr></table></p>", k_cov_vp_w, k_cov_vp_h_tall);
    try std.testing.expect(pages >= 1);
    try std.testing.expect(s_eng.glyph_count > 0);

    pages = try lay("<p>x</p><table></table><p>y</p>", k_cov_vp_w, k_cov_vp_h_tall);
    try std.testing.expect(pages >= 1);
    try std.testing.expect(s_eng.glyph_count > 0);
}

test "layout cov: nested table depth" {
    const pages = try lay("<table><tr><td><table><tr><td>Inner</td></tr></table></td></tr></table>", k_cov_vp_w, k_cov_vp_h_tall);
    try std.testing.expect(pages >= 1);
}

var s_closed_eng: c.reflow_t = std.mem.zeroes(c.reflow_t);

test "layout cov: lifecycle null / not-init guards" {
    s_closed_eng = std.mem.zeroes(c.reflow_t);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_run_layout(null));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.reflow_run_layout(&s_closed_eng));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_set_image_loader(null, pngLoader, null, null));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.reflow_set_image_loader(&s_closed_eng, pngLoader, null, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_set_css_loader(null, null, null));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.reflow_set_css_loader(&s_closed_eng, null, null));
}

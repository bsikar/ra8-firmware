// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `apps/shared_libs/fw_reflow` (`test_reflow.c` port).

const std = @import("std");
const c = @import("fw_reflow");
extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: u8) callconv(.c) u16;
const k_ra8_gfx_format_rgb888: u8 = 3;
const k_ra8_gfx_format_argb8888: u8 = 4;
const k_ra8_ok_u16: u16 = 0;
const u = @import("reflow_v1_test_util.zig");

var s_fb: [u.k_test_fb_pixels]u32 = @splat(0);
var s_closed: c.reflow_t = std.mem.zeroes(c.reflow_t);

fn bindGfx() !void {
    @memset(&s_fb, 0);
    try std.testing.expectEqual(
        k_ra8_ok_u16,
        fw_gfx_init(&s_fb, u.k_test_viewport_w, u.k_test_viewport_h, k_ra8_gfx_format_argb8888),
    );
}

fn countLitPixels(x0: i32, y0: i32, x1: i32, y1: i32) u32 {
    var lit: u32 = 0;
    var y: i32 = y0;
    while (y < y1) : (y += 1) {
        var x: i32 = x0;
        while (x < x1) : (x += 1) {
            const idx: usize = @intCast((y * @as(i32, u.k_test_viewport_w)) + x);
            if (s_fb[idx] != 0) lit += 1;
        }
    }
    return lit;
}

test "test_null_and_preinit_guards_init" {
    u.ensureFontOrStub();

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, null, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.reflow_init(0, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, 4, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_close(null));
    s_closed = std.mem.zeroes(c.reflow_t);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.reflow_close(&s_closed));
}

test "test_null_and_preinit_guards_ops" {
    u.ensureFontOrStub();
    s_closed = std.mem.zeroes(c.reflow_t);

    var pages: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.reflow_layout_chapter(null, u.s_xhtml_simple.ptr, u.s_xhtml_simple.len, &pages),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.reflow_layout_chapter(&s_closed, u.s_xhtml_simple.ptr, u.s_xhtml_simple.len, &pages),
    );

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_render_page(null, 0, null));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.reflow_render_page(&s_closed, 0, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_get_page_count(null, &pages));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_set_font_size(null, u.k_test_font_px));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.reflow_set_font_size(&s_closed, u.k_test_font_px));
}

test "test_simple_layout" {
    if (!u.loadFont()) return;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    var pages: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&u.s_engine, u.s_xhtml_simple.ptr, u.s_xhtml_simple.len, &pages),
    );
    try std.testing.expect(pages >= 1);
    try std.testing.expect(u.s_engine.glyph_count > 0);
    try std.testing.expect(u.s_engine.token_count > 0);

    var page_count: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_get_page_count(&u.s_engine, &page_count));
    try std.testing.expectEqual(pages, page_count);
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.reflow_render_page(&u.s_engine, page_count, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_close(&u.s_engine));
}

test "test_render_pixels_around_title" {
    if (!u.loadFont()) return;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    var pages: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&u.s_engine, u.s_xhtml_simple.ptr, u.s_xhtml_simple.len, &pages),
    );
    try std.testing.expect(u.s_engine.glyph_count > 0);
    try std.testing.expectEqual(@as(i32, 'T'), u.s_engine.glyphs[0].cp);

    try bindGfx();
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&u.s_engine, 0, null));
    const lit = countLitPixels(0, 0, @as(i32, u.k_test_viewport_w) / 2, @as(i32, u.k_test_viewport_h) / 2);
    try std.testing.expect(lit > 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_close(&u.s_engine));
}

test "test_render_at_origin" {
    if (!u.loadFont()) return;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    var pages: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&u.s_engine, u.s_xhtml_simple.ptr, u.s_xhtml_simple.len, &pages),
    );
    try std.testing.expect(u.s_engine.glyph_count > 0);

    const fbw: i32 = u.k_test_viewport_w;
    const fbh: i32 = u.k_test_viewport_h;
    const dx: i32 = u.k_test_origin_dx;
    const dy: i32 = u.k_test_origin_dy;

    try bindGfx();
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_render_page_at(&u.s_engine, 0, 0, 0));
    const lit_at0 = countLitPixels(0, 0, fbw, fbh);
    try std.testing.expect(lit_at0 > 0);
    try bindGfx();
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&u.s_engine, 0, null));
    try std.testing.expectEqual(lit_at0, countLitPixels(0, 0, fbw, fbh));

    try bindGfx();
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_render_page_at(&u.s_engine, 0, 0, 0));
    try std.testing.expect(countLitPixels(0, 0, dx, dy) > 0);

    try bindGfx();
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_render_page_at(&u.s_engine, 0, dx, dy));
    try std.testing.expectEqual(@as(u32, 0), countLitPixels(0, 0, dx, dy));
    try std.testing.expect(countLitPixels(dx, dy, fbw, fbh) > 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_close(&u.s_engine));
}

test "test_multi_paragraph" {
    if (!u.loadFont()) return;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    var pages: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&u.s_engine, u.s_xhtml_multi.ptr, u.s_xhtml_multi.len, &pages),
    );
    try std.testing.expect(pages >= 1);
    try std.testing.expect(u.s_engine.glyph_count > 0);

    var block_starts: u32 = 0;
    for (0..u.s_engine.token_count) |i| {
        if ((u.s_engine.tokens[i].kind == @as(u8, @intCast(c.k_reflow_tok_block_start))) and
            (u.s_engine.tokens[i].tag == @as(u8, @intCast(c.k_reflow_tag_p))))
        {
            block_starts += 1;
        }
    }
    try std.testing.expectEqual(@as(u32, 3), block_starts);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_close(&u.s_engine));
}

test "test_bold_italic_toggling" {
    if (!u.loadFont()) return;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    var pages: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&u.s_engine, u.s_xhtml_styled.ptr, u.s_xhtml_styled.len, &pages),
    );
    try std.testing.expect(u.s_engine.glyph_count > 0);

    var saw_bold = false;
    var saw_italic = false;
    var saw_plain = false;
    for (0..u.s_engine.glyph_count) |i| {
        const style = u.s_engine.glyphs[i].style;
        if ((style & @as(u8, @intCast(c.k_reflow_style_bold))) != 0) saw_bold = true;
        if ((style & @as(u8, @intCast(c.k_reflow_style_italic))) != 0) saw_italic = true;
        if (style == @as(u8, @intCast(c.k_reflow_style_normal))) saw_plain = true;
    }
    try std.testing.expect(saw_bold);
    try std.testing.expect(saw_italic);
    try std.testing.expect(saw_plain);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_close(&u.s_engine));
}

test "test_set_font_size_reflows" {
    if (!u.loadFont()) return;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    var pages_small: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&u.s_engine, u.s_xhtml_multi.ptr, u.s_xhtml_multi.len, &pages_small),
    );
    const glyphs_small = u.s_engine.glyph_count;

    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_font_size(&u.s_engine, u.k_test_font_px_large));
    var pages_large: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_get_page_count(&u.s_engine, &pages_large));
    try std.testing.expect(pages_large >= pages_small);
    try std.testing.expectEqual(glyphs_small, u.s_engine.glyph_count);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.reflow_set_font_size(&u.s_engine, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.reflow_set_font_size(&u.s_engine, c.k_reflow_max_font_px + 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_close(&u.s_engine));
}

test "test_set_font_size_without_layout" {
    if (!u.loadFont()) return;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.reflow_set_font_size(&u.s_engine, u.k_test_font_px_large));
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_close(&u.s_engine));
}

test "test_layout_rejects_empty_input" {
    if (!u.loadFont()) return;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    var pages: u32 = u.k_test_pages_poison;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.reflow_layout_chapter(&u.s_engine, u.s_xhtml_simple.ptr, 0, &pages),
    );
    const bad = "<<<not xml";
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        c.reflow_layout_chapter(&u.s_engine, bad.ptr, @intCast(bad.len), &pages),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_close(&u.s_engine));
}

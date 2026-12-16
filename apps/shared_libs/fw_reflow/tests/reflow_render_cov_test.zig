// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Line-coverage tests for `apps/shared_libs/fw_reflow/src/reflow_render.c`.
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_render_cov.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("fw_reflow");
extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: u8) callconv(.c) u16;
const k_ra8_gfx_format_rgb888: u8 = 3;
const k_ra8_gfx_format_argb8888: u8 = 4;
const k_ra8_ok_u16: u16 = 0;
const test_build_options = @import("test_build_options");

const k_rc_vp_w: u16 = 240;
const k_rc_vp_h: u16 = 180;
const k_rc_font_px: u16 = 18;
const k_rc_body_color: u32 = 0x101010FF;
const k_rc_link_color: u32 = 0x0040C0FF;
const k_rc_font_cap: usize = 2 * 1024 * 1024;
const k_rc_arena_cap: usize = 64 * 1024;
const k_rc_fb_bytes: usize = @as(usize, k_rc_vp_w) * @as(usize, k_rc_vp_h) * 3;
const k_rc_face_one_nibble: u8 = 0x10;

var s_font: [k_rc_font_cap]u8 = undefined;
var s_font_len: usize = 0;
var s_font_loaded: bool = false;
var s_engine: c.reflow_t = undefined;
var s_fb: [k_rc_fb_bytes]u8 = undefined;
var s_arena_buf: [k_rc_arena_cap]u8 = undefined;

const s_png_2x2 = [_]u8{
    137, 80,  78,  71, 13,  10,  26,  10,  0,   0,   0,   13,  73,  72,  68,  82,  0,   0,  0,   2,
    0,   0,   0,   2,  8,   2,   0,   0,   0,   253, 212, 154, 115, 0,   0,   0,   22,  73, 68,  65,
    84,  120, 156, 99, 248, 207, 192, 192, 240, 159, 129, 145, 129, 225, 255, 255, 255, 12, 0,   30,
    246, 4,   253, 9,  237, 52,  62,  0,   0,   0,   0,   73,  69,  78,  68,  174, 66,  96, 130,
};

fn pngLoader(
    ctx: ?*anyopaque,
    href: [*]const u8,
    href_len: c_uint,
    out: ?*[*]const u8,
    out_len: ?*usize,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = href;
    _ = href_len;
    out.?.* = &s_png_2x2;
    out_len.?.* = s_png_2x2.len;
    return c.k_ra8_ok;
}

const s_svg_cover =
    "<svg viewBox=\"0 0 100 100\"><image width=\"100\" height=\"100\" " ++
    "xlink:href=\"cover.png\"/></svg>";

fn svgLoader(
    ctx: ?*anyopaque,
    href: [*]const u8,
    href_len: c_uint,
    out: ?*[*]const u8,
    out_len: ?*usize,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    var is_svg = false;
    if (href_len >= 4) {
        const tail = href[href_len - 4 .. href_len];
        is_svg = std.mem.eql(u8, tail, ".svg");
    }
    if (is_svg) {
        out.?.* = s_svg_cover;
        out_len.?.* = s_svg_cover.len;
    } else {
        out.?.* = &s_png_2x2;
        out_len.?.* = s_png_2x2.len;
    }
    return c.k_ra8_ok;
}

const s_svg_shapes =
    "<svg viewBox=\"0 0 100 100\"><rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
    "fill=\"#ff0000\"/></svg>";

fn svgShapesLoader(
    ctx: ?*anyopaque,
    href: [*]const u8,
    href_len: c_uint,
    out: ?*[*]const u8,
    out_len: ?*usize,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = href;
    _ = href_len;
    out.?.* = s_svg_shapes;
    out_len.?.* = s_svg_shapes.len;
    return c.k_ra8_ok;
}

fn loadFont() bool {
    if (s_font_loaded) return s_font_len > 0;
    s_font_loaded = true;
    {
        const p = test_build_options.repo_root ++ "/libs/fw_fonts/literata_latin1.ttf";
        if (std.Io.Dir.cwd().readFile(std.testing.io, p, &s_font)) |slice| {
            s_font_len = slice.len;
            return s_font_len > 0;
        } else |_| {}
    }
    const fallbacks = [_][]const u8{
        "libs/fw_fonts/literata_latin1.ttf",
        "../libs/fw_fonts/literata_latin1.ttf",
        "../../libs/fw_fonts/literata_latin1.ttf",
        "../../../libs/fw_fonts/literata_latin1.ttf",
    };
    for (fallbacks) |p| {
        if (std.Io.Dir.cwd().readFile(std.testing.io, p, &s_font)) |slice| {
            s_font_len = slice.len;
            return s_font_len > 0;
        } else |_| {}
    }
    return false;
}

fn initEngine() c.ra8_err_t {
    s_engine = std.mem.zeroes(c.reflow_t);
    return c.reflow_init(
        k_rc_vp_w,
        k_rc_vp_h,
        &s_font,
        s_font_len,
        k_rc_font_px,
        k_rc_body_color,
        k_rc_link_color,
        &s_engine,
    );
}

fn bindClearFb() !void {
    @memset(&s_fb, 0);
    try testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&s_fb, k_rc_vp_w, k_rc_vp_h, k_ra8_gfx_format_rgb888));
}

fn fbHasDrawnPixel() bool {
    for (s_fb) |b| {
        if (b != 0) return true;
    }
    return false;
}

const s_junk_font: [64]u8 = .{ 1, 2, 3, 4, 5, 6, 7, 8 } ++ @as([56]u8, @splat(0));

test "render cov: junk default font -> validation_failed" {
    if (!loadFont()) return error.SkipZigTest;
    try testing.expectEqual(c.k_ra8_ok, initEngine());

    var pages: u32 = 0;
    const xhtml = "<p>Body text.</p>";
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_engine, xhtml, xhtml.len, &pages));
    try testing.expect(pages >= 1);

    try bindClearFb();
    s_engine.font_data = &s_junk_font;
    s_engine.font_len = s_junk_font.len;
    try testing.expectEqual(c.k_ra8_err_validation_failed, c.reflow_render_page(&s_engine, 0, null));
}

test "render cov: link underline strip" {
    if (!loadFont()) return error.SkipZigTest;
    try testing.expectEqual(c.k_ra8_ok, initEngine());

    var pages: u32 = 0;
    const xhtml = "<p>See <a href=\"next.html\">this link</a> now.</p>";
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_engine, xhtml, xhtml.len, &pages));
    try testing.expect(pages >= 1);

    try bindClearFb();
    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_engine, 0, null));
    try testing.expect(fbHasDrawnPixel());
}

test "render cov: raster image decode + blit" {
    if (!loadFont()) return error.SkipZigTest;
    try testing.expectEqual(c.k_ra8_ok, initEngine());

    var arena = c.ra8_img_arena_t{
        .base = &s_arena_buf,
        .cap = s_arena_buf.len,
        .offset = 0,
        .live = 0,
    };
    try testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&s_engine, pngLoader, null, &arena));

    var pages: u32 = 0;
    const xhtml = "<p>Figure:</p><img src=\"pic.png\"/><p>After.</p>";
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_engine, xhtml, xhtml.len, &pages));
    try testing.expect(s_engine.image_box_count >= 1);

    try bindClearFb();
    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_engine, s_engine.image_boxes[0].page_index, null));
    try testing.expect(fbHasDrawnPixel());
}

test "render cov: SVG image (cover-wrapper + shapes)" {
    if (!loadFont()) return error.SkipZigTest;

    // Route A: cover-wrapper SVG -> href unwrap -> second loader call -> raster.
    try testing.expectEqual(c.k_ra8_ok, initEngine());
    var arena = c.ra8_img_arena_t{
        .base = &s_arena_buf,
        .cap = s_arena_buf.len,
        .offset = 0,
        .live = 0,
    };
    try testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&s_engine, svgLoader, null, &arena));

    var pages: u32 = 0;
    const doc_a = "<p>Cover:</p><img src=\"cover.svg\"/><p>End.</p>";
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_engine, doc_a, doc_a.len, &pages));
    try testing.expect(s_engine.image_box_count >= 1);
    try bindClearFb();
    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_engine, s_engine.image_boxes[0].page_index, null));
    try testing.expect(fbHasDrawnPixel());

    // Route B: shapes SVG -> ra8_svg_render branch (no embedded <image> href).
    try testing.expectEqual(c.k_ra8_ok, initEngine());
    try testing.expectEqual(c.k_ra8_ok, c.reflow_set_image_loader(&s_engine, svgShapesLoader, null, &arena));
    const doc_b = "<p>Shapes:</p><img src=\"art.svg\"/><p>Done.</p>";
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_engine, doc_b, doc_b.len, &pages));
    try testing.expect(s_engine.image_box_count >= 1);
    try bindClearFb();
    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_engine, s_engine.image_boxes[0].page_index, null));
    try testing.expect(fbHasDrawnPixel());
}

test "render cov: out-of-range face index clamp" {
    if (!loadFont()) return error.SkipZigTest;
    try testing.expectEqual(c.k_ra8_ok, initEngine());

    var pages: u32 = 0;
    const xhtml = "<p>Clamp me.</p>";
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_engine, xhtml, xhtml.len, &pages));
    try testing.expect(s_engine.glyph_count > 0);

    var i: u32 = 0;
    while (i < s_engine.glyph_count) : (i += 1) {
        s_engine.glyphs[i].style = s_engine.glyphs[i].style | k_rc_face_one_nibble;
    }

    try bindClearFb();
    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page_at(&s_engine, 0, 0, 0));
    try testing.expect(fbHasDrawnPixel());
}

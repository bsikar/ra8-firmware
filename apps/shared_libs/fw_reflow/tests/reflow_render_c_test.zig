// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC vectors and end-to-end render tests for `apps/shared_libs/fw_reflow/src/reflow_render.c`.
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_render.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("fw_reflow");
extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: u8) callconv(.c) u16;
const k_ra8_gfx_format_rgb888: u8 = 3;
const k_ra8_gfx_format_argb8888: u8 = 4;
const k_ra8_ok_u16: u16 = 0;
const test_build_options = @import("test_build_options");
const fw_mem = @import("fw_mem");
extern fn fw_glyph_atlas_stats(atlas: ?*const anyopaque, out_hits: ?*u32, out_misses: ?*u32, out_evictions: ?*u32) callconv(.c) u16;

fn mirrorPrivBlitGlyphSize(w: i32, h: i32) u8 {
    if ((w > 0) and (h > 0)) {
        return 1;
    }
    return 0;
}

test "reflow_render priv_blit_glyph size MC/DC: w>0 && h>0" {
    try testing.expectEqual(@as(u8, 1), mirrorPrivBlitGlyphSize(10, 10));
    try testing.expectEqual(@as(u8, 0), mirrorPrivBlitGlyphSize(0, 10));
    try testing.expectEqual(@as(u8, 0), mirrorPrivBlitGlyphSize(10, 0));
}

const k_r_vp_w: u16 = 240;
const k_r_vp_h: u16 = 180;
const k_r_font_px: u16 = 18;
const k_r_body_color: u32 = 0x101010FF;
const k_r_link_color: u32 = 0x0040C0FF;
const k_r_font_cap: usize = 2 * 1024 * 1024;
const k_r_arena_cap: usize = 64 * 1024;
const k_r_fb_bytes: usize = @as(usize, k_r_vp_w) * @as(usize, k_r_vp_h) * 3;

const k_ra8_cell_px: u32 = 64;
const k_ra8_cell_bytes: u32 = k_ra8_cell_px * k_ra8_cell_px;
const k_ra8_cell_count: u32 = 64;
const k_ra8_buckets: u32 = 128;
const k_ra8_tiny_cell_bytes: u32 = 4;

var s_font: [k_r_font_cap]u8 = undefined;
var s_font_len: usize = 0;
var s_font_loaded: bool = false;
var s_engine: c.reflow_t = undefined;
var s_fb: [k_r_fb_bytes]u8 = undefined;
var s_fb_ref: [k_r_fb_bytes]u8 = undefined;
var s_arena_buf: [k_r_arena_cap]u8 = undefined;

var s_atlas_cells: [@as(usize, k_ra8_cell_count) * @as(usize, k_ra8_cell_bytes)]u8 = undefined;
var s_atlas_meta: [k_ra8_cell_count]fw_mem.glyph_atlas.keycache.Cell = undefined;
var s_atlas_keys: [k_ra8_cell_count]c.ra8_glyph_key_t = undefined;
var s_atlas_dims: [k_ra8_cell_count]c.ra8_glyph_dims_t = undefined;
var s_atlas_buckets: [k_ra8_buckets]i32 = undefined;
var s_atlas: fw_mem.Atlas = undefined;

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
        k_r_vp_w,
        k_r_vp_h,
        &s_font,
        s_font_len,
        k_r_font_px,
        k_r_body_color,
        k_r_link_color,
        &s_engine,
    );
}

fn fbHasDrawnPixel() bool {
    for (s_fb) |b| {
        if (b != 0) return true;
    }
    return false;
}

fn renderDrawn(page: u32) !void {
    @memset(&s_fb, 0);
    try testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&s_fb, k_r_vp_w, k_r_vp_h, k_ra8_gfx_format_rgb888));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_engine, page, null));
    try testing.expect(fbHasDrawnPixel());
}

fn atlasRenderAndCheck() !void {
    @memset(&s_fb, 0);
    try testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&s_fb, k_r_vp_w, k_r_vp_h, k_ra8_gfx_format_rgb888));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_engine, 0, null));
    try testing.expectEqualSlices(u8, &s_fb_ref, &s_fb);
}

fn bindGlyphAtlas(cell_bytes: u32) !void {
    s_atlas = std.mem.zeroes(fw_mem.Atlas);
    const storage = c.reflow_glyph_atlas_storage_t{
        .cell_mem = &s_atlas_cells,
        .cell_bytes = cell_bytes,
        .cell_count = k_ra8_cell_count,
        .meta = @ptrCast(&s_atlas_meta),
        .keys = &s_atlas_keys,
        .dims = @ptrCast(&s_atlas_dims),
        .buckets = &s_atlas_buckets,
        .bucket_count = k_ra8_buckets,
    };
    try testing.expectEqual(c.k_ra8_ok, c.reflow_set_glyph_atlas(&s_engine, &s_atlas, &storage));
}

test "reflow_render: real glyph blit (w>0 && h>0 both arms)" {
    if (!loadFont()) return error.SkipZigTest;
    try testing.expectEqual(c.k_ra8_ok, initEngine());

    var pages: u32 = 0;
    const xhtml = "<p>Hi there world, a render test.</p>";
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_engine, xhtml, xhtml.len, &pages));
    try testing.expect(pages >= 1);

    @memset(&s_fb, 0);
    try testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&s_fb, k_r_vp_w, k_r_vp_h, k_ra8_gfx_format_rgb888));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_engine, 0, null));
    try testing.expect(fbHasDrawnPixel());

    try testing.expectEqual(c.k_ra8_err_out_of_range, c.reflow_render_page(&s_engine, pages, null));
}

const s_junk_face: [64]u8 = .{ 1, 2, 3, 4, 5, 6, 7, 8 } ++ @as([56]u8, @splat(0));
const s_badsfnt_face: [64]u8 = .{ 0, 1 } ++ @as([62]u8, @splat(0));

test "reflow_render: priv_init_faces bad/good face MC/DC" {
    if (!loadFont()) return error.SkipZigTest;
    try testing.expectEqual(c.k_ra8_ok, initEngine());

    try testing.expectEqual(c.k_ra8_ok, c.reflow_register_face(&s_engine, 0, &s_font, s_font_len));
    try testing.expectEqual(c.k_ra8_err_not_supported, c.reflow_register_face(&s_engine, 1, &s_junk_face, s_junk_face.len));
    try testing.expectEqual(c.k_ra8_err_not_supported, c.reflow_register_face(&s_engine, 2, &s_badsfnt_face, s_badsfnt_face.len));

    var pages: u32 = 0;
    const xhtml = "<p>Faces under test.</p>";
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_engine, xhtml, xhtml.len, &pages));
    try testing.expect(pages >= 1);

    s_engine.faces[s_engine.face_count].blob = &s_junk_face;
    s_engine.faces[s_engine.face_count].len = s_junk_face.len;
    s_engine.faces[s_engine.face_count].css_face_idx = 1;
    s_engine.face_count += 1;
    s_engine.faces[s_engine.face_count].blob = &s_badsfnt_face;
    s_engine.faces[s_engine.face_count].len = s_badsfnt_face.len;
    s_engine.faces[s_engine.face_count].css_face_idx = 2;
    s_engine.face_count += 1;

    @memset(&s_fb, 0);
    try testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&s_fb, k_r_vp_w, k_r_vp_h, k_ra8_gfx_format_rgb888));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_engine, 0, null));
    try testing.expect(fbHasDrawnPixel());
}

test "reflow_render: priv_render_images loader/arena MC/DC" {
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
    const xhtml = "<p>Figure:</p><img src=\"cover.png\"/><p>After.</p>";
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_engine, xhtml, xhtml.len, &pages));
    try testing.expect(pages >= 1);
    try testing.expect(s_engine.image_box_count >= 1);

    try renderDrawn(s_engine.image_boxes[0].page_index);
    try testing.expectEqual(@as(usize, 0), arena.offset);
    try testing.expectEqual(@as(usize, 0), arena.live);

    // V2 -- true arm via C1: fresh engine with no image loader bound.
    try testing.expectEqual(c.k_ra8_ok, initEngine());
    const text = "<p>No images here.</p>";
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_engine, text, text.len, &pages));
    try testing.expect(pages >= 1);
    try renderDrawn(0);

    // V3 -- true arm via C2: loader bound (C1 false) but arena nulled (C2 true).
    try testing.expectEqual(c.k_ra8_ok, initEngine());
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_engine, text, text.len, &pages));
    try testing.expect(pages >= 1);
    s_engine.img_loader = pngLoader;
    s_engine.img_loader_ctx = null;
    s_engine.img_arena = null;
    try renderDrawn(0);
}

test "reflow_render: glyph atlas byte-identity + zero re-raster" {
    if (!loadFont()) return error.SkipZigTest;
    try testing.expectEqual(c.k_ra8_ok, initEngine());

    var pages: u32 = 0;
    const xhtml = "<p>The quick brown fox jumps over the lazy dog.</p>";
    try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_engine, xhtml, xhtml.len, &pages));
    try testing.expect(pages >= 1);

    @memset(&s_fb_ref, 0);
    try testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&s_fb_ref, k_r_vp_w, k_r_vp_h, k_ra8_gfx_format_rgb888));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_engine, 0, null));

    try bindGlyphAtlas(k_ra8_cell_bytes);
    try atlasRenderAndCheck();

    var hits1: u32 = 0;
    var miss1: u32 = 0;
    try testing.expectEqual(k_ra8_ok_u16, fw_glyph_atlas_stats(&s_atlas, &hits1, &miss1, null));
    try testing.expect(miss1 > 0);

    try atlasRenderAndCheck();

    var hits2: u32 = 0;
    var miss2: u32 = 0;
    try testing.expectEqual(k_ra8_ok_u16, fw_glyph_atlas_stats(&s_atlas, &hits2, &miss2, null));
    try testing.expect(hits2 > hits1);
    try testing.expectEqual(miss1, miss2);

    try bindGlyphAtlas(k_ra8_tiny_cell_bytes);
    try atlasRenderAndCheck();

    try testing.expectEqual(c.k_ra8_ok, c.reflow_set_glyph_atlas(&s_engine, null, null));
    try atlasRenderAndCheck();
}

test "reflow_set_glyph_atlas storage-zero MC/DC" {
    if (!loadFont()) return error.SkipZigTest;
    try testing.expectEqual(c.k_ra8_ok, initEngine());
    s_atlas = std.mem.zeroes(fw_mem.Atlas);

    var st = c.reflow_glyph_atlas_storage_t{
        .cell_mem = &s_atlas_cells,
        .cell_bytes = k_ra8_cell_bytes,
        .cell_count = k_ra8_cell_count,
        .meta = @ptrCast(&s_atlas_meta),
        .keys = &s_atlas_keys,
        .dims = @ptrCast(&s_atlas_dims),
        .buckets = &s_atlas_buckets,
        .bucket_count = k_ra8_buckets,
    };

    // V2 -- C1 true (cell_bytes == 0).
    st.cell_bytes = 0;
    try testing.expectEqual(c.k_ra8_err_invalid_size, c.reflow_set_glyph_atlas(&s_engine, &s_atlas, &st));
    st.cell_bytes = k_ra8_cell_bytes;

    // V3 -- C2 true (cell_count == 0, C1 false).
    st.cell_count = 0;
    try testing.expectEqual(c.k_ra8_err_invalid_size, c.reflow_set_glyph_atlas(&s_engine, &s_atlas, &st));
    st.cell_count = k_ra8_cell_count;

    // V4 -- C3 true (bucket_count == 0, C1 + C2 false).
    st.bucket_count = 0;
    try testing.expectEqual(c.k_ra8_err_invalid_size, c.reflow_set_glyph_atlas(&s_engine, &s_atlas, &st));
    st.bucket_count = k_ra8_buckets;

    // V1 -- control, decision false: all non-zero -> bind succeeds.
    try testing.expectEqual(c.k_ra8_ok, c.reflow_set_glyph_atlas(&s_engine, &s_atlas, &st));

    // Null storage with a non-null atlas is rejected.
    try testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_set_glyph_atlas(&s_engine, &s_atlas, null));

    // Detach restores the direct path.
    try testing.expectEqual(c.k_ra8_ok, c.reflow_set_glyph_atlas(&s_engine, null, null));
}

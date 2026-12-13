//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! End-to-end EPUB -> RABOOK1 compile pipeline (`rabook_compile_from_epub_to_buffer`).
//! Supports `-Dno-raster` (`rabook_build_options.no_raster`) to omit stb_image
//! linkage on text/CSS/SVG-only M33 builds.

const std = @import("std");
const build_options = @import("rabook_build_options");
const t = @import("rabook_types");

const s_tag: [*:0]const u8 = "ra8_rabook_pipeline";
const k_stbi_grey: c_int = 1;

extern fn epub_manifest_count(book: *const t.EpubBook) callconv(.c) u16;
extern fn epub_manifest_item(book: *const t.EpubBook, index: u16) callconv(.c) ?*const t.EpubManifestItem;
extern fn epub_get_resource(book: *t.EpubBook, path: [*:0]const u8, out_buf: [*]u8, max_len: usize, got_len: *usize) callconv(.c) t.ra8_err_t;
extern fn epub_get_chapter_count(book: *const t.EpubBook, out_count: *u16) callconv(.c) t.ra8_err_t;
extern fn epub_load_chapter(book: *t.EpubBook, idx: u16, out_xhtml: [*]u8, max_len: usize, got_len: *usize) callconv(.c) t.ra8_err_t;
extern fn epub_get_toc_count(book: *const t.EpubBook, out_count: *u16) callconv(.c) t.ra8_err_t;
extern fn epub_toc_entry_to_chapter(book: *const t.EpubBook, toc_idx: u16, out_chapter_idx: *u16) callconv(.c) t.ra8_err_t;
extern fn epub_get_toc_entry(book: *const t.EpubBook, idx: u16, out_entry: *t.EpubTocEntry) callconv(.c) t.ra8_err_t;
extern fn epub_get_metadata(book: *const t.EpubBook, out_meta: *t.EpubMetadata) callconv(.c) t.ra8_err_t;

extern fn rabook_compile_init(ctx: *t.Ctx, buf: *const t.Buffers) callconv(.c) t.ra8_err_t;
extern fn ra8_rabook_intern(ctx: *t.Ctx, str: [*:0]const u8) callconv(.c) u32;
extern fn ra8_rabook_add_stylesheet(ctx: *t.Ctx, source_off: u32, scope_chapter: u32) callconv(.c) u32;
extern fn ra8_rabook_add_image(ctx: *t.Ctx, id_off: u32, width: u16, height: u16, format: u8, pixel_format: u8, data: ?[*]const u8, data_size: u32) callconv(.c) u32;
extern fn ra8_rabook_set_metadata(ctx: *t.Ctx, title_off: u32, author_off: u32, language_off: u32, identifier_off: u32, cover_image_index: u32) callconv(.c) t.ra8_err_t;
extern fn ra8_rabook_finalize(ctx: *t.Ctx, out_blob: *?[*]const u8, out_len: *u32) callconv(.c) t.ra8_err_t;
extern fn ra8_rabook_xml_parse_chapter(xhtml_bytes: [*]const u8, xhtml_len: usize, ctx: *t.Ctx, chapter_href: [*:0]const u8, chapter_title: [*:0]const u8, workspace: *t.XmlShimWorkspace) callconv(.c) t.ra8_err_t;
extern fn ra8_rabook_gray4_output_dims(src_w: u16, src_h: u16, max_edge: u16, out_w: *u16, out_h: *u16) callconv(.c) void;
extern fn ra8_rabook_gray4_downscale(src: [*]const u8, src_w: u16, src_h: u16, dst: [*]u8, dst_w: u16, dst_h: u16) callconv(.c) t.ra8_err_t;
extern fn ra8_rabook_gray4_encode(gray: [*]const u8, w: u16, h: u16, out: [*]u8, out_cap: u32, out_size: *u32) callconv(.c) t.ra8_err_t;
extern fn ra8_rabook_gray8_encode(gray: [*]const u8, w: u16, h: u16, out: [*]u8, out_cap: u32, out_size: *u32) callconv(.c) t.ra8_err_t;

const RasterHooks = if (build_options.no_raster) struct {} else struct {
    extern fn ra8_img_arena_bind(arena: ?*t.ImgdecScratch) callconv(.c) void;
    extern fn ra8_img_arena_unbind() callconv(.c) void;
    extern fn stbi_load_from_memory(buffer: [*]const u8, len: c_int, x: *c_int, y: *c_int, channels_in_file: *c_int, desired_channels: c_int) callconv(.c) ?[*]u8;
    extern fn stbi_image_free(retval: ?*anyopaque) callconv(.c) void;
};

fn downscaleIfNeeded(
    scr: *const t.PipelineScratch,
    pixels: [*]const u8,
    sw: u16,
    sh: u16,
    ow: u16,
    oh: u16,
) ?[*]const u8 {
    if (ow == sw and oh == sh) return pixels;
    if ((@as(u32, ow) * oh) > scr.gray_cap) {
        t.logError(s_tag, "gray scratch too small for downscale");
        return null;
    }
    const gray = scr.gray orelse return null;
    if (ra8_rabook_gray4_downscale(pixels, sw, sh, gray, ow, oh) != t.k_ra8_ok) return null;
    return gray;
}

fn encodeGray(
    scr: *const t.PipelineScratch,
    gray_src: [*]const u8,
    ow: u16,
    oh: u16,
    out_size: *u32,
) t.ra8_err_t {
    const out = scr.image_raw orelse return t.k_ra8_err_null_ptr;
    const cap: u32 = @intCast(scr.image_cap);
    if (scr.pixel_format == t.k_book_pixfmt_gray8) {
        return ra8_rabook_gray8_encode(gray_src, ow, oh, out, cap, out_size);
    }
    return ra8_rabook_gray4_encode(gray_src, ow, oh, out, cap, out_size);
}

fn transcodeImage(
    ctx: *t.Ctx,
    scr: *const t.PipelineScratch,
    id_off: u32,
    raw_len: usize,
) u32 {
    if (comptime build_options.no_raster) return t.k_book_nil;

    var sw: c_int = 0;
    var sh: c_int = 0;
    var comp: c_int = 0;
    RasterHooks.ra8_img_arena_bind(scr.img_arena);
    const pixels = RasterHooks.stbi_load_from_memory(scr.image_raw.?, @intCast(raw_len), &sw, &sh, &comp, k_stbi_grey) orelse {
        RasterHooks.ra8_img_arena_unbind();
        t.logError(s_tag, "stb_image decode failed");
        return t.k_book_nil;
    };

    const sw16: u16 = @intCast(sw);
    const sh16: u16 = @intCast(sh);
    var ow = sw16;
    var oh = sh16;
    if (scr.max_image_edge != 0) {
        ra8_rabook_gray4_output_dims(sw16, sh16, scr.max_image_edge, &ow, &oh);
    }

    const gray_src = downscaleIfNeeded(scr, pixels, sw16, sh16, ow, oh) orelse {
        RasterHooks.stbi_image_free(pixels);
        RasterHooks.ra8_img_arena_unbind();
        return t.k_book_nil;
    };

    var encoded_size: u32 = 0;
    const enc_err = encodeGray(scr, gray_src, ow, oh, &encoded_size);
    RasterHooks.stbi_image_free(pixels);
    RasterHooks.ra8_img_arena_unbind();

    if (enc_err != t.k_ra8_ok) return t.k_book_nil;
    return ra8_rabook_add_image(ctx, id_off, ow, oh, t.k_book_image_gray4, scr.pixel_format, scr.image_raw, encoded_size);
}

fn chapterTitle(
    epub: *const t.EpubBook,
    chapter_idx: u16,
    toc_count: u16,
    entry_buf: *t.EpubTocEntry,
) [*:0]const u8 {
    for (0..toc_count) |ti_usize| {
        const ti: u16 = @intCast(ti_usize);
        var ch_idx: u16 = 0;
        if (epub_toc_entry_to_chapter(epub, ti, &ch_idx) == t.k_ra8_ok and ch_idx == chapter_idx) {
            if (epub_get_toc_entry(epub, ti, entry_buf) == t.k_ra8_ok) {
                return @ptrCast(&entry_buf.title);
            }
            break;
        }
    }
    return "";
}

fn compileStylesheets(ctx: *t.Ctx, scr: *const t.PipelineScratch, epub: *t.EpubBook) t.ra8_err_t {
    const count = epub_manifest_count(epub);
    for (0..count) |i_usize| {
        const item = epub_manifest_item(epub, @intCast(i_usize)) orelse continue;
        if (!std.mem.eql(u8, t.fixedCStr(&item.media_type), "text/css")) continue;

        var got: usize = 0;
        const max_css = if (scr.css_cap > 0) scr.css_cap - 1 else 0;
        const err = epub_get_resource(epub, @ptrCast(&item.href), scr.css.?, max_css, &got);
        if (err == t.k_ra8_err_not_found) continue;
        if (err != t.k_ra8_ok) return err;

        scr.css.?[got] = 0;
        const source_off = ra8_rabook_intern(ctx, @ptrCast(scr.css.?));
        _ = ra8_rabook_add_stylesheet(ctx, source_off, t.k_book_nil);
    }
    return t.k_ra8_ok;
}

fn addManifestImage(
    ctx: *t.Ctx,
    scr: *const t.PipelineScratch,
    epub: *t.EpubBook,
    item: *const t.EpubManifestItem,
) u32 {
    const media = t.fixedCStr(&item.media_type);
    const is_svg = std.mem.eql(u8, media, "image/svg+xml");
    if (!is_svg and !std.mem.startsWith(u8, media, "image/")) return t.k_book_nil;

    if (comptime build_options.no_raster) {
        if (!is_svg) {
            t.logError(s_tag, "raster image skipped (text/CSS/SVG-only build)");
            return t.k_book_nil;
        }
    }

    var got: usize = 0;
    const err = epub_get_resource(epub, @ptrCast(&item.href), scr.image_raw.?, scr.image_cap, &got);
    if (err != t.k_ra8_ok) return t.k_book_nil;

    const id_off = ra8_rabook_intern(ctx, @ptrCast(&item.href));
    if (is_svg) {
        return ra8_rabook_add_image(ctx, id_off, 0, 0, t.k_book_image_svg, t.k_book_pixfmt_gray4, scr.image_raw, @intCast(got));
    }
    if (comptime !build_options.no_raster) {
        return transcodeImage(ctx, scr, id_off, got);
    } else {
        return t.k_book_nil;
    }
}

fn compileImages(
    ctx: *t.Ctx,
    scr: *const t.PipelineScratch,
    epub: *t.EpubBook,
    cover_index_out: *u32,
) t.ra8_err_t {
    cover_index_out.* = t.k_book_nil;
    if (scr.skip_images) return t.k_ra8_ok;

    const count = epub_manifest_count(epub);
    for (0..count) |i_usize| {
        const item = epub_manifest_item(epub, @intCast(i_usize)) orelse continue;
        const idx = addManifestImage(ctx, scr, epub, item);
        if (idx == t.k_book_nil) continue;
        if (t.fixedCStrEq(&item.href, &epub.cover_path)) {
            cover_index_out.* = idx;
        }
    }
    return t.k_ra8_ok;
}

fn compileChapters(epub: *t.EpubBook, scr: *const t.PipelineScratch, ctx: *t.Ctx) t.ra8_err_t {
    var chapter_count: u16 = 0;
    var err = epub_get_chapter_count(epub, &chapter_count);
    if (err != t.k_ra8_ok) return err;

    var toc_count: u16 = 0;
    _ = epub_get_toc_count(epub, &toc_count);
    var toc_entry = t.EpubTocEntry{};

    for (0..chapter_count) |ci_usize| {
        const ci: u16 = @intCast(ci_usize);
        var got_len: usize = 0;
        err = epub_load_chapter(epub, ci, scr.xhtml.?, scr.xhtml_cap, &got_len);
        if (err != t.k_ra8_ok) return err;

        const ch_title = chapterTitle(epub, ci, toc_count, &toc_entry);
        const ch_href: [*:0]const u8 = @ptrCast(&epub.chapter_paths[ci]);
        err = ra8_rabook_xml_parse_chapter(scr.xhtml.?, got_len, ctx, ch_href, ch_title, scr.xml_workspace.?);
        if (err != t.k_ra8_ok) return err;
    }
    return t.k_ra8_ok;
}

fn compileMetadata(ctx: *t.Ctx, epub: *const t.EpubBook, cover_image_index: u32) t.ra8_err_t {
    var meta = t.EpubMetadata{};
    const err = epub_get_metadata(epub, &meta);
    if (err != t.k_ra8_ok) return err;

    const title_off = ra8_rabook_intern(ctx, meta.title orelse "");
    const author_off = ra8_rabook_intern(ctx, meta.author orelse "");
    const language_off = ra8_rabook_intern(ctx, meta.language orelse "");
    const identifier_off = ra8_rabook_intern(ctx, meta.identifier orelse "");
    return ra8_rabook_set_metadata(ctx, title_off, author_off, language_off, identifier_off, cover_image_index);
}

fn compileToBlob(
    epub: *t.EpubBook,
    bufs: *const t.Buffers,
    scr: *const t.PipelineScratch,
    out_blob: *?[*]const u8,
    out_len: *u32,
) t.ra8_err_t {
    var ctx = t.Ctx{};
    var err = rabook_compile_init(&ctx, bufs);
    if (err != t.k_ra8_ok) return err;

    err = compileStylesheets(&ctx, scr, epub);
    if (err != t.k_ra8_ok) return err;

    var cover_image_index: u32 = t.k_book_nil;
    err = compileImages(&ctx, scr, epub, &cover_image_index);
    if (err != t.k_ra8_ok) return err;

    err = compileChapters(epub, scr, &ctx);
    if (err != t.k_ra8_ok) return err;

    err = compileMetadata(&ctx, epub, cover_image_index);
    if (err != t.k_ra8_ok) return err;

    return ra8_rabook_finalize(&ctx, out_blob, out_len);
}

/// Shared argument validation seam for pipeline entry points.
pub export fn priv_rabook_pipeline_check_common(
    epub_opt: ?*const t.EpubBook,
    bufs_opt: ?*const t.Buffers,
    scr_opt: ?*const t.PipelineScratch,
) callconv(.c) t.ra8_err_t {
    if (epub_opt == null) {
        t.logError(s_tag, "epub is NULL");
        return t.k_ra8_err_null_ptr;
    }
    if (bufs_opt == null) {
        t.logError(s_tag, "bufs is NULL");
        return t.k_ra8_err_null_ptr;
    }
    const scr = scr_opt orelse {
        t.logError(s_tag, "scr is NULL");
        return t.k_ra8_err_null_ptr;
    };
    if (scr.xml_workspace == null) {
        t.logError(s_tag, "scr->xml_workspace is NULL");
        return t.k_ra8_err_null_ptr;
    }
    return t.k_ra8_ok;
}

/// Compile an open EPUB directly into the caller's `bufs->out` arena.
pub export fn rabook_compile_from_epub_to_buffer(
    epub_opt: ?*t.EpubBook,
    bufs_opt: ?*const t.Buffers,
    scr_opt: ?*const t.PipelineScratch,
    out_blob_opt: ?*?[*]const u8,
    out_len_opt: ?*u32,
) callconv(.c) t.ra8_err_t {
    const err = priv_rabook_pipeline_check_common(epub_opt, bufs_opt, scr_opt);
    if (err != t.k_ra8_ok) return err;
    const out_blob = out_blob_opt orelse {
        t.logError(s_tag, "out_blob is NULL");
        return t.k_ra8_err_null_ptr;
    };
    const out_len = out_len_opt orelse {
        t.logError(s_tag, "out_len is NULL");
        return t.k_ra8_err_null_ptr;
    };
    return compileToBlob(epub_opt.?, bufs_opt.?, scr_opt.?, out_blob, out_len);
}

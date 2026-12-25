//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! End-to-end EPUB -> RABOOK1 compile pipeline (`rabook_compile_from_epub_to_buffer`).
//! Supports `-Dno-raster` (`rabook_build_options.no_raster`) to omit stb_image
//! linkage on text/CSS/SVG-only M33 builds.

const std = @import("std");
const build_options = @import("rabook_build_options");
const t = @import("rabook_types");

const fw_imgdec = @import("fw_imgdec");
const s_tag: [*:0]const u8 = "fw_rabook_pipeline";

extern fn epub_manifest_count(book: *const t.EpubBook) callconv(.c) u16;
extern fn epub_manifest_item(book: *const t.EpubBook, index: u16) callconv(.c) ?*const t.EpubManifestItem;
extern fn epub_get_resource(book: *t.EpubBook, path: [*:0]const u8, out_buf: [*]u8, max_len: usize, got_len: *usize) callconv(.c) t.ra8_err_t;
extern fn epub_get_chapter_count(book: *const t.EpubBook, out_count: *u16) callconv(.c) t.ra8_err_t;
extern fn epub_load_chapter(book: *t.EpubBook, idx: u16, out_xhtml: [*]u8, max_len: usize, got_len: *usize) callconv(.c) t.ra8_err_t;
extern fn epub_get_toc_count(book: *const t.EpubBook, out_count: *u16) callconv(.c) t.ra8_err_t;
extern fn epub_toc_entry_to_chapter(book: *const t.EpubBook, toc_idx: u16, out_chapter_idx: *u16) callconv(.c) t.ra8_err_t;
extern fn epub_get_toc_entry(book: *const t.EpubBook, idx: u16, out_entry: *t.EpubTocEntry) callconv(.c) t.ra8_err_t;
extern fn epub_get_metadata(book: *const t.EpubBook, out_meta: *t.EpubMetadata) callconv(.c) t.ra8_err_t;

const compile = @import("rabook_compile.zig");
const finalize = @import("fw_rabook_finalize.zig");
const xml_shim = @import("fw_rabook_xml.zig");
const gray4 = @import("fw_rabook_gray4.zig");

const RasterHooks = if (build_options.no_raster) struct {} else struct {
    const codec = fw_imgdec.codec;

    const SinkCtx = struct {
        dst: []u8,
        stride: usize,
        height: u32,
    };

    fn onRow(raw_ctx: ?*anyopaque, row_y: u32, row: []const u8) codec.DecodeError!void {
        const raw = raw_ctx orelse return error.CorruptData;
        if (!std.mem.isAligned(@intFromPtr(raw), @alignOf(SinkCtx))) return error.CorruptData;
        const ctx: *SinkCtx = @ptrCast(@alignCast(raw));
        if (row_y >= ctx.height) return error.CorruptData;
        const off = std.math.mul(usize, @as(usize, row_y), ctx.stride) catch return error.DestinationTooSmall;
        if (row.len != ctx.stride or off > ctx.dst.len or row.len > ctx.dst.len - off) return error.DestinationTooSmall;
        @memcpy(ctx.dst[off .. off + row.len], row);
    }

    fn decodeGrayFromArena(arena: *t.ImgdecScratch, raw: []const u8) ?struct { pixels: [*]const u8, w: u16, h: u16 } {
        const base = arena.base orelse return null;
        if (arena.offset >= arena.cap) return null;
        const info = codec.probeSelected(raw, true) catch return null;
        if (info.width == 0 or info.height == 0 or info.width > std.math.maxInt(u16) or info.height > std.math.maxInt(u16)) return null;
        const px_bytes = std.math.mul(usize, info.width, info.height) catch return null;
        const avail = arena.cap - arena.offset;
        if (px_bytes >= avail) return null;
        const start = arena.offset;
        const dst = base[start .. start + px_bytes];
        const scratch_buf = base[start + px_bytes .. arena.cap];
        var scratch = codec.ScratchArena.init(scratch_buf);
        var sink_ctx = SinkCtx{ .dst = dst, .stride = info.width, .height = info.height };
        _ = codec.decodeRowsSelected(raw, &scratch, .{ .pixel_format = .gray8 }, .{ .ctx = &sink_ctx, .on_row = onRow }, true) catch return null;
        const peak = start + px_bytes + scratch.high_water;
        if (peak > arena.high_water) arena.high_water = peak;
        return .{ .pixels = dst.ptr, .w = @intCast(info.width), .h = @intCast(info.height) };
    }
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
    if (gray4.fw_rabook_gray4_downscale(pixels, sw, sh, gray, ow, oh) != t.k_ra8_ok) return null;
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
    const cap: u32 = std.math.cast(u32, scr.image_cap) orelse return t.k_ra8_err_invalid_arg;
    if (scr.pixel_format == t.k_book_pixfmt_gray8) {
        return gray4.fw_rabook_gray8_encode(gray_src, ow, oh, out, cap, out_size);
    }
    return gray4.fw_rabook_gray4_encode(gray_src, ow, oh, out, cap, out_size);
}

fn transcodeImage(
    ctx: *t.Ctx,
    scr: *const t.PipelineScratch,
    id_off: u32,
    raw_len: usize,
) u32 {
    if (comptime build_options.no_raster) return t.k_book_nil;

    const arena = scr.img_arena orelse {
        t.logError(s_tag, "missing img_arena");
        return t.k_book_nil;
    };
    const raw_buf = scr.image_raw orelse return t.k_book_nil;
    if (raw_len > scr.image_cap) return t.k_book_nil;
    const decoded = RasterHooks.decodeGrayFromArena(arena, raw_buf[0..raw_len]) orelse {
        t.logError(s_tag, "fw_imgdec decode failed");
        return t.k_book_nil;
    };

    const sw16 = decoded.w;
    const sh16 = decoded.h;
    var ow = sw16;
    var oh = sh16;
    if (scr.max_image_edge != 0) {
        gray4.fw_rabook_gray4_output_dims(sw16, sh16, scr.max_image_edge, &ow, &oh);
    }

    const gray_src = downscaleIfNeeded(scr, decoded.pixels, sw16, sh16, ow, oh) orelse {
        return t.k_book_nil;
    };

    var encoded_size: u32 = 0;
    const enc_err = encodeGray(scr, gray_src, ow, oh, &encoded_size);

    if (enc_err != t.k_ra8_ok) return t.k_book_nil;
    return compile.fw_rabook_add_image(ctx, id_off, ow, oh, t.k_book_image_gray4, scr.pixel_format, scr.image_raw, encoded_size);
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

        const css_buf = scr.css orelse return t.k_ra8_err_null_ptr;
        if (scr.css_cap == 0) return t.k_ra8_err_no_mem;
        var got: usize = 0;
        const err = epub_get_resource(epub, @ptrCast(&item.href), css_buf, scr.css_cap - 1, &got);
        if (err == t.k_ra8_err_not_found) continue;
        if (err != t.k_ra8_ok) return err;
        if (got >= scr.css_cap) return t.k_ra8_err_no_mem;

        css_buf[got] = 0;
        const source_off = compile.fw_rabook_intern(ctx, @ptrCast(css_buf));
        _ = compile.fw_rabook_add_stylesheet(ctx, source_off, t.k_book_nil);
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

    const raw_buf = scr.image_raw orelse return t.k_book_nil;
    var got: usize = 0;
    const err = epub_get_resource(epub, @ptrCast(&item.href), raw_buf, scr.image_cap, &got);
    if (err != t.k_ra8_ok) return t.k_book_nil;

    const id_off = compile.fw_rabook_intern(ctx, @ptrCast(&item.href));
    if (is_svg) {
        const got_u32 = std.math.cast(u32, got) orelse return t.k_book_nil;
        return compile.fw_rabook_add_image(ctx, id_off, 0, 0, t.k_book_image_svg, t.k_book_pixfmt_gray4, raw_buf, got_u32);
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

    if (chapter_count > t.k_epub_max_chapters) return t.k_ra8_err_validation_failed;
    const xhtml_buf = scr.xhtml orelse return t.k_ra8_err_null_ptr;
    const xml_ws = scr.xml_workspace orelse return t.k_ra8_err_null_ptr;
    for (0..chapter_count) |ci_usize| {
        const ci: u16 = @intCast(ci_usize);
        var got_len: usize = 0;
        err = epub_load_chapter(epub, ci, xhtml_buf, scr.xhtml_cap, &got_len);
        if (err != t.k_ra8_ok) return err;

        const ch_title = chapterTitle(epub, ci, toc_count, &toc_entry);
        const ch_href: [*:0]const u8 = @ptrCast(&epub.chapter_paths[ci]);
        err = xml_shim.fw_rabook_xml_parse_chapter(xhtml_buf, got_len, ctx, ch_href, ch_title, xml_ws);
        if (err != t.k_ra8_ok) return err;
    }
    return t.k_ra8_ok;
}

fn compileMetadata(ctx: *t.Ctx, epub: *const t.EpubBook, cover_image_index: u32) t.ra8_err_t {
    var meta = t.EpubMetadata{};
    const err = epub_get_metadata(epub, &meta);
    if (err != t.k_ra8_ok) return err;

    const title_off = compile.fw_rabook_intern(ctx, meta.title orelse "");
    const author_off = compile.fw_rabook_intern(ctx, meta.author orelse "");
    const language_off = compile.fw_rabook_intern(ctx, meta.language orelse "");
    const identifier_off = compile.fw_rabook_intern(ctx, meta.identifier orelse "");
    return compile.fw_rabook_set_metadata(ctx, title_off, author_off, language_off, identifier_off, cover_image_index);
}

fn compileToBlob(
    epub: *t.EpubBook,
    bufs: *const t.Buffers,
    scr: *const t.PipelineScratch,
    out_blob: *?[*]const u8,
    out_len: *u32,
) t.ra8_err_t {
    var ctx = t.Ctx{};
    var err = compile.rabook_compile_init(&ctx, bufs);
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

    return finalize.fw_rabook_finalize(&ctx, out_blob, out_len);
}

/// Shared argument validation seam for pipeline entry points.
pub fn priv_rabook_pipeline_check_common(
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
pub fn rabook_compile_from_epub_to_buffer(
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
    const epub = epub_opt orelse return t.k_ra8_err_null_ptr;
    const bufs = bufs_opt orelse return t.k_ra8_err_null_ptr;
    const scr = scr_opt orelse return t.k_ra8_err_null_ptr;
    return compileToBlob(epub, bufs, scr, out_blob, out_len);
}

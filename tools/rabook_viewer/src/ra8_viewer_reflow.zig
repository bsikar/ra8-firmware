//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EPUB and RABOOK reflow pagination engine for the host viewer.
//! Drives the shared EPUB streamer (`epub_open_streamed`) and compiled
//! `.rabook` loader (`book_open` / `book_validate`) into bounded caller-owned
//! slices, laying out every chapter with `reflow` and rasterizing requested
//! pages into RGB565 targets.

const std = @import("std");
const c = @import("c");

pub const panic = std.debug.no_panic;

const k_reflow_read_chunk_bytes: u64 = 65536;
const k_reflow_container_total: usize = 8;

fn internalEpubStreamRead(
    ctx: ?*anyopaque,
    offset: u64,
    buf: ?*anyopaque,
    len: u32,
    out_read: ?*u32,
) callconv(.c) c.ra8_err_t {
    const out = out_read orelse return c.k_ra8_err_null_ptr;
    out.* = 0;
    if (ctx == null or buf == null) return c.k_ra8_err_null_ptr;

    var got: usize = 0;
    const err = c.priv_viewer_pread(ctx, offset, @ptrCast(buf), len, &got);
    out.* = @intCast(got);
    return err;
}

fn internalInflate(
    src: ?*const anyopaque,
    src_len: usize,
    dst: ?*anyopaque,
    dst_cap: usize,
    out_len: ?*usize,
) callconv(.c) c.ra8_err_t {
    if (src == null or dst == null or out_len == null) {
        return c.k_ra8_err_null_ptr;
    }
    var decomp: c.tinfl_decompressor = std.mem.zeroes(c.tinfl_decompressor);
    var in_n: usize = src_len;
    var out_n: usize = dst_cap;
    const dst_ptr: [*c]c.mz_uint8 = @ptrCast(dst.?);
    const status = c.tinfl_decompress(
        &decomp,
        @ptrCast(src.?),
        &in_n,
        dst_ptr,
        dst_ptr,
        &out_n,
        @intCast(c.TINFL_FLAG_PARSE_ZLIB_HEADER | c.TINFL_FLAG_USING_NON_WRAPPING_OUTPUT_BUF),
    );
    if (status != c.TINFL_STATUS_DONE or in_n != src_len) {
        return c.k_ra8_err_validation_failed;
    }
    out_len.?.* = out_n;
    return c.k_ra8_ok;
}

fn internalReadFileBytes(reader: *c.ra8_viewer_reader_t) c.ra8_err_t {
    const reflow = &reader.reflow;
    const total: u64 = reader.source.size;
    if (total == 0 or total > @as(u64, reflow.file_cap)) {
        return c.k_ra8_err_invalid_size;
    }
    const file_buf: [*]u8 = @ptrCast(reflow.file_buf);
    var offset: u64 = 0;
    while (offset < total) {
        const remaining: u64 = total - offset;
        const chunk: usize = @intCast(if (remaining > k_reflow_read_chunk_bytes) k_reflow_read_chunk_bytes else remaining);
        var got: usize = 0;
        const err = c.priv_viewer_pread(&reader.source, offset, file_buf + @as(usize, @intCast(offset)), chunk, &got);
        if (err != c.k_ra8_ok) return err;
        if (got == 0) return c.k_ra8_err_invalid_size;
        offset += @intCast(got);
    }
    return c.k_ra8_ok;
}

fn internalOpenEpub(reader: *c.ra8_viewer_reader_t) c.ra8_err_t {
    const reflow = &reader.reflow;
    const media: c.epub_stream_media_t = .{
        .read = internalEpubStreamRead,
        .ctx = &reader.source,
        .size = reader.source.size,
    };
    var err = c.epub_open_streamed(&media, null, reflow.epub);
    if (err != c.k_ra8_ok) return err;

    var chapters: u16 = 0;
    err = c.epub_get_chapter_count(reflow.epub, &chapters);
    if (err == c.k_ra8_ok and chapters == 0) {
        err = c.k_ra8_err_validation_failed;
    }
    if (err == c.k_ra8_ok) {
        reflow.chapter_count = chapters;
    }
    return err;
}

fn internalOpenRabook(reader: *c.ra8_viewer_reader_t) c.ra8_err_t {
    const reflow = &reader.reflow;
    var err = internalReadFileBytes(reader);
    if (err != c.k_ra8_ok) return err;

    const file_len: usize = @intCast(reader.source.size);
    const file_buf: [*]const u8 = @ptrCast(reflow.file_buf);
    var base: ?*const anyopaque = null;
    var out_size: usize = 0;

    if (file_len >= c.k_book_container_header_len and
        std.mem.eql(u8, file_buf[0..c.k_book_container_magic_len], "RBKC"))
    {
        const declared_total = std.mem.readInt(u64, file_buf[k_reflow_container_total..][0..8], .little);
        err = c.ra8_decomp_check_declared(&reader.limits, reader.source.size, declared_total);
        if (err == c.k_ra8_ok and (declared_total == 0 or declared_total > @as(u64, reflow.book_cap))) {
            err = c.k_ra8_err_invalid_size;
        }
        if (err == c.k_ra8_ok) {
            err = c.book_open(
                reflow.file_buf,
                file_len,
                internalInflate,
                reflow.book_buf,
                reflow.book_cap,
                &base,
                &out_size,
            );
        }
    } else {
        err = c.book_validate(reflow.file_buf, file_len);
        base = reflow.file_buf;
        out_size = file_len;
    }
    if (err != c.k_ra8_ok) return err;

    const hdr = c.book_header(base);
    if (hdr.*.chapter_count == 0) {
        return c.k_ra8_err_validation_failed;
    }
    reflow.book_base = base;
    reflow.book_size = out_size;
    reflow.chapter_count = hdr.*.chapter_count;
    return c.k_ra8_ok;
}

fn internalLoadChapter(reader: *c.ra8_viewer_reader_t, chapter: u32, out_len: *usize) c.ra8_err_t {
    const reflow = &reader.reflow;
    out_len.* = 0;
    const err = if (reflow.is_epub)
        c.epub_load_chapter(reflow.epub, @intCast(chapter), reflow.xhtml, reflow.xhtml_cap, out_len)
    else
        c.book_chapter_to_xhtml(reflow.book_base, chapter, @ptrCast(reflow.xhtml), reflow.xhtml_cap, out_len);
    if (err == c.k_ra8_ok and out_len.* == 0) {
        return c.k_ra8_err_validation_failed;
    }
    return err;
}

fn internalAppendChapterPages(reader: *c.ra8_viewer_reader_t, chapter: u32, local_pages: u32) c.ra8_err_t {
    if (local_pages == 0) return c.k_ra8_err_validation_failed;

    const reflow = &reader.reflow;
    if (@as(u64, reflow.page_count) + @as(u64, local_pages) > @as(u64, reader.tile_cap)) {
        return c.k_ra8_err_no_mem;
    }
    var local: u32 = 0;
    while (local < local_pages) : (local += 1) {
        const idx = reflow.page_count;
        reflow.page_count += 1;
        reflow.pages[idx] = .{ .chapter = chapter, .local_page = local };
        reader.tile_wpx[idx] = c.k_ra8_viewer_fb_width;
        reader.tile_hpx[idx] = c.k_ra8_viewer_fb_height;
    }
    reader.tile_n = reflow.page_count;
    reflow.loaded_chapter = chapter;
    return c.k_ra8_ok;
}

fn internalPaginateBook(reader: *c.ra8_viewer_reader_t) c.ra8_err_t {
    const reflow = &reader.reflow;
    var err = c.reflow_init(
        c.k_ra8_viewer_fb_width,
        c.k_ra8_viewer_fb_height,
        c.g_ra8_font_literata_latin1,
        c.g_ra8_font_literata_latin1_len,
        c.k_viewer_reflow_font_px,
        c.k_viewer_reflow_body_color,
        c.k_viewer_reflow_link_color,
        reflow.engine,
    );
    if (err != c.k_ra8_ok) return err;

    reflow.page_count = 0;
    reflow.loaded_chapter = std.math.maxInt(u32);
    reader.tile_n = 0;

    var chapter: u32 = 0;
    while (chapter < reflow.chapter_count) : (chapter += 1) {
        var xhtml_len: usize = 0;
        err = internalLoadChapter(reader, chapter, &xhtml_len);
        if (err != c.k_ra8_ok) return err;

        var local_pages: u32 = 0;
        err = c.reflow_layout_chapter(reflow.engine, reflow.xhtml, xhtml_len, &local_pages);
        if (err != c.k_ra8_ok) return err;

        err = internalAppendChapterPages(reader, chapter, local_pages);
        if (err != c.k_ra8_ok) return err;
    }
    return if (reflow.page_count == 0) c.k_ra8_err_validation_failed else c.k_ra8_ok;
}

fn internalRenderSurface(
    reader: *c.ra8_viewer_reader_t,
    page: u32,
    pixels: ?[*]u16,
    width: u16,
    height: u16,
) c.ra8_err_t {
    const reflow = &reader.reflow;
    if (page >= reflow.page_count) {
        return c.k_ra8_err_out_of_range;
    }
    const target = reflow.pages[page];
    var err: c.ra8_err_t = c.k_ra8_ok;
    if (reflow.loaded_chapter != target.chapter) {
        reflow.loaded_chapter = std.math.maxInt(u32);
        var xhtml_len: usize = 0;
        err = internalLoadChapter(reader, target.chapter, &xhtml_len);
        if (err == c.k_ra8_ok) {
            var local_pages: u32 = 0;
            err = c.reflow_layout_chapter(reflow.engine, reflow.xhtml, xhtml_len, &local_pages);
        }
        if (err == c.k_ra8_ok) {
            reflow.loaded_chapter = target.chapter;
        }
    }
    if (err == c.k_ra8_ok) {
        err = c.ra8_gfx_init(pixels, width, height, c.k_ra8_gfx_format_rgb565);
    }
    if (err == c.k_ra8_ok) {
        err = c.ra8_gfx_clear(c.k_viewer_background);
    }
    if (err == c.k_ra8_ok) {
        err = c.reflow_render_page(reflow.engine, target.local_page, pixels);
    }
    return err;
}

pub export fn priv_viewer_open_reflow(reader_ptr: ?*c.ra8_viewer_reader_t) callconv(.c) c.ra8_err_t {
    const reader = reader_ptr.?;
    const reflow = &reader.reflow;
    if (reflow.epub != null) {
        reflow.epub.*.in_use = 0;
    }
    if (reflow.engine != null) {
        reflow.engine.*.in_use = 0;
    }
    reflow.book_base = null;
    reflow.book_size = 0;
    reflow.chapter_count = 0;
    reflow.page_count = 0;
    reflow.loaded_chapter = std.math.maxInt(u32);

    const err = if (reflow.is_epub) internalOpenEpub(reader) else internalOpenRabook(reader);
    const final_err = if (err == c.k_ra8_ok) internalPaginateBook(reader) else err;
    if (final_err != c.k_ra8_ok) {
        priv_viewer_close_reflow(reader);
    }
    return final_err;
}

pub export fn priv_viewer_close_reflow(reader_ptr: ?*c.ra8_viewer_reader_t) callconv(.c) void {
    const reader = reader_ptr orelse return;
    const reflow = &reader.reflow;
    if (reflow.engine != null and reflow.engine.*.in_use != 0) {
        _ = c.reflow_close(reflow.engine);
    }
    if (reflow.is_epub and reflow.epub != null and reflow.epub.*.in_use != 0) {
        _ = c.epub_close(reflow.epub);
    }
    reflow.book_base = null;
    reflow.book_size = 0;
    reflow.chapter_count = 0;
    reflow.page_count = 0;
    reflow.loaded_chapter = std.math.maxInt(u32);
    reader.tile_n = 0;
}

pub export fn priv_viewer_reflow_metadata(
    reader_ptr: ?*const c.ra8_viewer_reader_t,
    out_ptr: ?*c.ra8_viewer_book_metadata_t,
) callconv(.c) c.ra8_err_t {
    const reader = reader_ptr orelse return c.k_ra8_err_null_ptr;
    const out = out_ptr orelse return c.k_ra8_err_null_ptr;
    out.* = std.mem.zeroes(c.ra8_viewer_book_metadata_t);
    const reflow = &reader.reflow;
    if (reflow.is_epub) {
        var meta: c.epub_metadata_t = std.mem.zeroes(c.epub_metadata_t);
        const err = c.epub_get_metadata(reflow.epub, &meta);
        if (err != c.k_ra8_ok) return err;

        out.* = .{
            .title = if (meta.title != null) meta.title else "",
            .author = if (meta.author != null) meta.author else "",
            .language = if (meta.language != null) meta.language else "",
            .identifier = if (meta.identifier != null) meta.identifier else "",
            .chapter_count = reflow.chapter_count,
            .page_count = reflow.page_count,
            .is_rtl = false,
        };
        return c.k_ra8_ok;
    }
    if (reflow.book_base == null) {
        return c.k_ra8_err_invalid_state;
    }
    const hdr = c.book_header(reflow.book_base);
    out.* = .{
        .title = c.book_string(reflow.book_base, hdr.*.title_off),
        .author = c.book_string(reflow.book_base, hdr.*.author_off),
        .language = c.book_string(reflow.book_base, hdr.*.language_off),
        .identifier = c.book_string(reflow.book_base, hdr.*.identifier_off),
        .chapter_count = reflow.chapter_count,
        .page_count = reflow.page_count,
        .is_rtl = c.book_is_rtl(reflow.book_base),
    };
    return c.k_ra8_ok;
}

pub export fn priv_viewer_render_reflow(reader_ptr: ?*c.ra8_viewer_reader_t, page: u32) callconv(.c) c.ra8_err_t {
    const reader = reader_ptr.?;
    reader.rt565 = reader.fb;
    reader.rt_w = c.k_ra8_viewer_fb_width;
    reader.rt_h = c.k_ra8_viewer_fb_height;
    return internalRenderSurface(
        reader,
        page,
        reader.fb,
        c.k_ra8_viewer_fb_width,
        c.k_ra8_viewer_fb_height,
    );
}

pub export fn priv_viewer_tile_reflow(
    reader_ptr: ?*c.ra8_viewer_reader_t,
    index: u32,
    pixels_ptr: ?[*]u16,
    pixel_bytes: usize,
    width: ?*u32,
    height: ?*u32,
) callconv(.c) c.ra8_err_t {
    const reader = reader_ptr.?;
    const render_width: u32 = reader.tile_wpx[index];
    const render_height: u32 = reader.tile_hpx[index];
    const required: u64 = @as(u64, render_width) * @as(u64, render_height) * @sizeOf(u16);
    if (render_width == 0 or render_height == 0 or required > @as(u64, pixel_bytes) or
        render_width > std.math.maxInt(u16) or render_height > std.math.maxInt(u16))
    {
        return c.k_ra8_err_invalid_size;
    }
    var err = internalRenderSurface(
        reader,
        index,
        pixels_ptr,
        @intCast(render_width),
        @intCast(render_height),
    );
    const restored = c.ra8_gfx_init(
        reader.fb,
        c.k_ra8_viewer_fb_width,
        c.k_ra8_viewer_fb_height,
        c.k_ra8_gfx_format_rgb565,
    );
    if (err == c.k_ra8_ok and restored != c.k_ra8_ok) {
        err = restored;
    }
    if (err == c.k_ra8_ok) {
        width.?.* = render_width;
        height.?.* = render_height;
    }
    return err;
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EPUB and RABOOK reflow pagination engine for the host viewer.
//! Drives the shared EPUB streamer (`epub_open_streamed`) and compiled
//! `.rabook` loader (`book_open` / `book_validate`) into bounded caller-owned
//! slices, laying out every chapter with `reflow` and rasterizing requested
//! pages into RGB565 targets.

const std = @import("std");
const abi = @import("viewer_api.zig");

pub const panic = std.debug.no_panic;

const k_reflow_read_chunk_bytes: u64 = 65536;
const k_reflow_container_total: usize = 8;

fn internalEpubStreamRead(
    ctx: ?*anyopaque,
    offset: u64,
    buf: ?*anyopaque,
    len: u32,
    out_read: ?*u32,
) callconv(.c) abi.ra8_err_t {
    const out = out_read orelse return abi.k_ra8_err_null_ptr;
    out.* = 0;
    if (ctx == null or buf == null) return abi.k_ra8_err_null_ptr;

    var got: usize = 0;
    const err = abi.priv_viewer_pread(ctx, offset, @ptrCast(buf), len, &got);
    out.* = @intCast(got);
    return err;
}

fn internalInflate(
    src: ?*const anyopaque,
    src_len: usize,
    dst: ?*anyopaque,
    dst_cap: usize,
    out_len: ?*usize,
) callconv(.c) abi.ra8_err_t {
    const src_raw = src orelse return abi.k_ra8_err_null_ptr;
    const dst_raw = dst orelse return abi.k_ra8_err_null_ptr;
    const out = out_len orelse return abi.k_ra8_err_null_ptr;
    var decomp: abi.tinfl_decompressor = std.mem.zeroes(abi.tinfl_decompressor);
    var in_n: usize = src_len;
    var out_n: usize = dst_cap;
    const dst_ptr: [*]u8 = @ptrCast(dst_raw);
    const status = abi.fw_inflate_step(
        &decomp,
        @ptrCast(src_raw),
        &in_n,
        dst_ptr,
        dst_ptr,
        &out_n,
        @intCast(abi.TINFL_FLAG_PARSE_ZLIB_HEADER | abi.TINFL_FLAG_USING_NON_WRAPPING_OUTPUT_BUF),
    );
    if (status != abi.TINFL_STATUS_DONE or in_n != src_len) {
        return abi.k_ra8_err_validation_failed;
    }
    out.* = out_n;
    return abi.k_ra8_ok;
}

fn internalReadFileBytes(reader: *abi.ra8_viewer_reader_t) abi.ra8_err_t {
    const reflow = &reader.reflow;
    const total: u64 = reader.source.size;
    if (total == 0 or total > @as(u64, reflow.file_cap)) {
        return abi.k_ra8_err_invalid_size;
    }
    const file_buf = reflow.file_buf orelse return abi.k_ra8_err_null_ptr;
    var offset: u64 = 0;
    while (offset < total) {
        const remaining: u64 = total - offset;
        const chunk: usize = @intCast(if (remaining > k_reflow_read_chunk_bytes) k_reflow_read_chunk_bytes else remaining);
        var got: usize = 0;
        const err = abi.priv_viewer_pread(&reader.source, offset, file_buf + @as(usize, @intCast(offset)), chunk, &got);
        if (err != abi.k_ra8_ok) return err;
        if (got == 0 or got > chunk) return abi.k_ra8_err_invalid_size;
        offset += @intCast(got);
    }
    return abi.k_ra8_ok;
}

fn internalOpenEpub(reader: *abi.ra8_viewer_reader_t) abi.ra8_err_t {
    const reflow = &reader.reflow;
    const media: abi.epub_stream_media_t = .{
        .read = internalEpubStreamRead,
        .ctx = &reader.source,
        .size = reader.source.size,
    };
    var err = abi.epub_open_streamed(&media, null, reflow.epub);
    if (err != abi.k_ra8_ok) return err;

    var chapters: u16 = 0;
    err = abi.epub_get_chapter_count(reflow.epub, &chapters);
    if (err == abi.k_ra8_ok and chapters == 0) {
        err = abi.k_ra8_err_validation_failed;
    }
    if (err == abi.k_ra8_ok) {
        reflow.chapter_count = chapters;
    }
    return err;
}

fn internalOpenRabook(reader: *abi.ra8_viewer_reader_t) abi.ra8_err_t {
    const reflow = &reader.reflow;
    var err = internalReadFileBytes(reader);
    if (err != abi.k_ra8_ok) return err;

    const file_len: usize = @intCast(reader.source.size);
    const file_buf: [*]const u8 = reflow.file_buf orelse return abi.k_ra8_err_null_ptr;
    var base: ?*const anyopaque = null;
    var out_size: usize = 0;

    if (file_len >= abi.k_book_container_header_len and
        std.mem.eql(u8, file_buf[0..abi.k_book_container_magic_len], "RBKC"))
    {
        const declared_total = std.mem.readInt(u64, file_buf[k_reflow_container_total..][0..8], .little);
        err = abi.ra8_decomp_check_declared(&reader.limits, reader.source.size, declared_total);
        if (err == abi.k_ra8_ok and (declared_total == 0 or declared_total > @as(u64, reflow.book_cap))) {
            err = abi.k_ra8_err_invalid_size;
        }
        if (err == abi.k_ra8_ok) {
            err = abi.book_open(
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
        err = abi.book_validate(reflow.file_buf, file_len);
        base = reflow.file_buf;
        out_size = file_len;
    }
    if (err != abi.k_ra8_ok) return err;
    if (base == null) return abi.k_ra8_err_invalid_state;

    const hdr = abi.book_header(base);
    if (hdr.*.chapter_count == 0) {
        return abi.k_ra8_err_validation_failed;
    }
    reflow.book_base = base;
    reflow.book_size = out_size;
    reflow.chapter_count = hdr.*.chapter_count;
    return abi.k_ra8_ok;
}

fn internalLoadChapter(reader: *abi.ra8_viewer_reader_t, chapter: u32, out_len: *usize) abi.ra8_err_t {
    const reflow = &reader.reflow;
    out_len.* = 0;
    const err = if (reflow.is_epub)
        abi.epub_load_chapter(reflow.epub, @intCast(chapter), reflow.xhtml, reflow.xhtml_cap, out_len)
    else
        abi.book_chapter_to_xhtml(reflow.book_base, chapter, @ptrCast(reflow.xhtml), reflow.xhtml_cap, out_len);
    if (err == abi.k_ra8_ok and out_len.* == 0) {
        return abi.k_ra8_err_validation_failed;
    }
    return err;
}

fn internalAppendChapterPages(reader: *abi.ra8_viewer_reader_t, chapter: u32, local_pages: u32) abi.ra8_err_t {
    if (local_pages == 0) return abi.k_ra8_err_validation_failed;

    const reflow = &reader.reflow;
    const pages = reflow.pages orelse return abi.k_ra8_err_invalid_state;
    const wpx = reader.tile_wpx orelse return abi.k_ra8_err_invalid_state;
    const hpx = reader.tile_hpx orelse return abi.k_ra8_err_invalid_state;
    if (@as(u64, reflow.page_count) + @as(u64, local_pages) > @as(u64, reader.tile_cap)) {
        return abi.k_ra8_err_no_mem;
    }
    var local: u32 = 0;
    while (local < local_pages) : (local += 1) {
        const idx = reflow.page_count;
        reflow.page_count += 1;
        pages[idx] = .{ .chapter = chapter, .local_page = local };
        wpx[idx] = abi.k_ra8_viewer_fb_width;
        hpx[idx] = abi.k_ra8_viewer_fb_height;
    }
    reader.tile_n = reflow.page_count;
    reflow.loaded_chapter = chapter;
    return abi.k_ra8_ok;
}

fn internalPaginateBook(reader: *abi.ra8_viewer_reader_t) abi.ra8_err_t {
    const reflow = &reader.reflow;
    var err = abi.reflow_init(
        abi.k_ra8_viewer_fb_width,
        abi.k_ra8_viewer_fb_height,
        @ptrCast(&abi.g_ra8_font_literata_latin1),
        abi.g_ra8_font_literata_latin1_len,
        abi.k_viewer_reflow_font_px,
        abi.k_viewer_reflow_body_color,
        abi.k_viewer_reflow_link_color,
        reflow.engine,
    );
    if (err != abi.k_ra8_ok) return err;

    reflow.page_count = 0;
    reflow.loaded_chapter = std.math.maxInt(u32);
    reader.tile_n = 0;

    var chapter: u32 = 0;
    while (chapter < reflow.chapter_count) : (chapter += 1) {
        var xhtml_len: usize = 0;
        err = internalLoadChapter(reader, chapter, &xhtml_len);
        if (err != abi.k_ra8_ok) return err;

        var local_pages: u32 = 0;
        err = abi.reflow_layout_chapter(reflow.engine, reflow.xhtml, xhtml_len, &local_pages);
        if (err != abi.k_ra8_ok) return err;

        err = internalAppendChapterPages(reader, chapter, local_pages);
        if (err != abi.k_ra8_ok) return err;
    }
    return if (reflow.page_count == 0) abi.k_ra8_err_validation_failed else abi.k_ra8_ok;
}

fn internalRenderSurface(
    reader: *abi.ra8_viewer_reader_t,
    page: u32,
    pixels: ?[*]u16,
    width: u16,
    height: u16,
) abi.ra8_err_t {
    const reflow = &reader.reflow;
    if (page >= reflow.page_count) {
        return abi.k_ra8_err_out_of_range;
    }
    const pages = reflow.pages orelse return abi.k_ra8_err_invalid_state;
    const target = pages[page];
    var err: abi.ra8_err_t = abi.k_ra8_ok;
    if (reflow.loaded_chapter != target.chapter) {
        reflow.loaded_chapter = std.math.maxInt(u32);
        var xhtml_len: usize = 0;
        err = internalLoadChapter(reader, target.chapter, &xhtml_len);
        if (err == abi.k_ra8_ok) {
            var local_pages: u32 = 0;
            err = abi.reflow_layout_chapter(reflow.engine, reflow.xhtml, xhtml_len, &local_pages);
        }
        if (err == abi.k_ra8_ok) {
            reflow.loaded_chapter = target.chapter;
        }
    }
    if (err == abi.k_ra8_ok) {
        err = abi.fw_gfx_init(pixels, width, height, abi.k_ra8_gfx_format_rgb565);
    }
    if (err == abi.k_ra8_ok) {
        err = abi.fw_gfx_clear(abi.k_viewer_background);
    }
    if (err == abi.k_ra8_ok) {
        err = abi.reflow_render_page(reflow.engine, target.local_page, pixels);
    }
    return err;
}

pub fn priv_viewer_open_reflow(reader_ptr: ?*abi.ra8_viewer_reader_t) callconv(.c) abi.ra8_err_t {
    const reader = reader_ptr orelse return abi.k_ra8_err_null_ptr;
    const reflow = &reader.reflow;
    if (reflow.epub) |epub| {
        epub.in_use = 0;
    }
    if (reflow.engine) |engine| {
        engine.in_use = 0;
    }
    reflow.book_base = null;
    reflow.book_size = 0;
    reflow.chapter_count = 0;
    reflow.page_count = 0;
    reflow.loaded_chapter = std.math.maxInt(u32);

    const err = if (reflow.is_epub) internalOpenEpub(reader) else internalOpenRabook(reader);
    const final_err = if (err == abi.k_ra8_ok) internalPaginateBook(reader) else err;
    if (final_err != abi.k_ra8_ok) {
        priv_viewer_close_reflow(reader);
    }
    return final_err;
}

pub fn priv_viewer_close_reflow(reader_ptr: ?*abi.ra8_viewer_reader_t) callconv(.c) void {
    const reader = reader_ptr orelse return;
    const reflow = &reader.reflow;
    if (reflow.engine) |engine| {
        if (engine.in_use != 0) _ = abi.reflow_close(engine);
    }
    if (reflow.is_epub) {
        if (reflow.epub) |epub| {
            if (epub.in_use != 0) _ = abi.epub_close(epub);
        }
    }
    reflow.book_base = null;
    reflow.book_size = 0;
    reflow.chapter_count = 0;
    reflow.page_count = 0;
    reflow.loaded_chapter = std.math.maxInt(u32);
    reader.tile_n = 0;
}

pub fn priv_viewer_reflow_metadata(
    reader_ptr: ?*const abi.ra8_viewer_reader_t,
    out_ptr: ?*abi.ra8_viewer_book_metadata_t,
) callconv(.c) abi.ra8_err_t {
    const reader = reader_ptr orelse return abi.k_ra8_err_null_ptr;
    const out = out_ptr orelse return abi.k_ra8_err_null_ptr;
    out.* = std.mem.zeroes(abi.ra8_viewer_book_metadata_t);
    const reflow = &reader.reflow;
    if (reflow.is_epub) {
        var meta: abi.epub_metadata_t = std.mem.zeroes(abi.epub_metadata_t);
        const err = abi.epub_get_metadata(reflow.epub, &meta);
        if (err != abi.k_ra8_ok) return err;

        out.* = .{
            .title = meta.title orelse "",
            .author = meta.author orelse "",
            .language = meta.language orelse "",
            .identifier = meta.identifier orelse "",
            .chapter_count = reflow.chapter_count,
            .page_count = reflow.page_count,
            .is_rtl = false,
        };
        return abi.k_ra8_ok;
    }
    if (reflow.book_base == null) {
        return abi.k_ra8_err_invalid_state;
    }
    const hdr = abi.book_header(reflow.book_base);
    out.* = .{
        .title = abi.book_string(reflow.book_base, hdr.*.title_off),
        .author = abi.book_string(reflow.book_base, hdr.*.author_off),
        .language = abi.book_string(reflow.book_base, hdr.*.language_off),
        .identifier = abi.book_string(reflow.book_base, hdr.*.identifier_off),
        .chapter_count = reflow.chapter_count,
        .page_count = reflow.page_count,
        .is_rtl = abi.book_is_rtl(reflow.book_base),
    };
    return abi.k_ra8_ok;
}

pub fn priv_viewer_render_reflow(reader_ptr: ?*abi.ra8_viewer_reader_t, page: u32) callconv(.c) abi.ra8_err_t {
    const reader = reader_ptr orelse return abi.k_ra8_err_null_ptr;
    reader.rt565 = reader.fb;
    reader.rt_w = abi.k_ra8_viewer_fb_width;
    reader.rt_h = abi.k_ra8_viewer_fb_height;
    return internalRenderSurface(
        reader,
        page,
        reader.fb,
        abi.k_ra8_viewer_fb_width,
        abi.k_ra8_viewer_fb_height,
    );
}

pub fn priv_viewer_tile_reflow(
    reader_ptr: ?*abi.ra8_viewer_reader_t,
    index: u32,
    pixels_ptr: ?[*]u16,
    pixel_bytes: usize,
    width: ?*u32,
    height: ?*u32,
) callconv(.c) abi.ra8_err_t {
    const reader = reader_ptr orelse return abi.k_ra8_err_null_ptr;
    const out_w = width orelse return abi.k_ra8_err_null_ptr;
    const out_h = height orelse return abi.k_ra8_err_null_ptr;
    if (index >= reader.tile_n or index >= reader.reflow.page_count) {
        return abi.k_ra8_err_out_of_range;
    }
    const wpx = reader.tile_wpx orelse return abi.k_ra8_err_invalid_state;
    const hpx = reader.tile_hpx orelse return abi.k_ra8_err_invalid_state;
    const render_width: u32 = wpx[index];
    const render_height: u32 = hpx[index];
    const required: u64 = @as(u64, render_width) * @as(u64, render_height) * @sizeOf(u16);
    if (render_width == 0 or render_height == 0 or required > @as(u64, pixel_bytes) or
        render_width > std.math.maxInt(u16) or render_height > std.math.maxInt(u16))
    {
        return abi.k_ra8_err_invalid_size;
    }
    var err = internalRenderSurface(
        reader,
        index,
        pixels_ptr,
        @intCast(render_width),
        @intCast(render_height),
    );
    const restored = abi.fw_gfx_init(
        reader.fb,
        abi.k_ra8_viewer_fb_width,
        abi.k_ra8_viewer_fb_height,
        abi.k_ra8_gfx_format_rgb565,
    );
    if (err == abi.k_ra8_ok and restored != abi.k_ra8_ok) {
        err = restored;
    }
    if (err == abi.k_ra8_ok) {
        out_w.* = render_width;
        out_h.* = render_height;
    }
    return err;
}

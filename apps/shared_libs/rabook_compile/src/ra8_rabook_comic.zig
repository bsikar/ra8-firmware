//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Streaming image-sequence builder for reader-native RABOOK comics
//! (`ra8_rabook_comic_init`, `ra8_rabook_comic_add_page`,
//! `ra8_rabook_comic_finish`).

const std = @import("std");
const t = @import("rabook_types");

const k_comic_string_max: usize = 512;

pub const ComicMetadata = extern struct {
    title: ?[*:0]const u8 = null,
    author: ?[*:0]const u8 = null,
    language: ?[*:0]const u8 = null,
    identifier: ?[*:0]const u8 = null,
};

pub const ComicWorkspace = extern struct {
    builder: t.Buffers = .{},
    raster: t.RasterWorkspace = .{},
    normalized: ?[*]u8 = null,
    normalized_cap: usize = 0,
    stream_scratch: ?[*]u8 = null,
    stream_scratch_cap: u32 = 0,
};

pub const Comic = extern struct {
    builder: t.Ctx = .{},
    raster: t.RasterWorkspace = .{},
    image_read: ?t.ImageReadFn = null,
    image_write: ?t.ComicWriteAtFn = null,
    image_ctx: ?*anyopaque = null,
    normalized: ?[*]u8 = null,
    stream_scratch: ?[*]u8 = null,
    normalized_cap: usize = 0,
    stream_scratch_cap: u32 = 0,
    page_count: u32 = 0,
    max_image_edge: u16 = 0,
    pixel_format: u8 = 0,
    active: bool = false,
};

extern fn rabook_compile_init(ctx: *t.Ctx, buf: *const t.Buffers) callconv(.c) t.ra8_err_t;
extern fn ra8_rabook_intern(ctx: *t.Ctx, str: [*:0]const u8) callconv(.c) u32;
extern fn ra8_rabook_add_element(ctx: *t.Ctx, name_off: u32, attrs: ?[*]const t.BookAttr, attr_count: u16) callconv(.c) u32;
extern fn ra8_rabook_link_child(ctx: *t.Ctx, parent: u32, child: u32) callconv(.c) t.ra8_err_t;
extern fn ra8_rabook_add_chapter(ctx: *t.Ctx, title_off: u32, href_off: u32, root_node: u32) callconv(.c) u32;
extern fn ra8_rabook_add_image_external(
    ctx: *t.Ctx,
    id_off: u32,
    width: u16,
    height: u16,
    format: u8,
    pixel_format: u8,
    data_size: u32,
    out_data_off: *u32,
) callconv(.c) u32;
extern fn ra8_rabook_set_metadata(
    ctx: *t.Ctx,
    title_off: u32,
    author_off: u32,
    language_off: u32,
    identifier_off: u32,
    cover_image_index: u32,
) callconv(.c) t.ra8_err_t;
extern fn ra8_rabook_finalize_stream(
    ctx: *const t.Ctx,
    image_read: ?t.ImageReadFn,
    image_ctx: ?*anyopaque,
    write: ?t.WriteFn,
    write_ctx: ?*anyopaque,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_len: *u32,
) callconv(.c) t.ra8_err_t;
extern fn ra8_rabook_raster_encode(
    source: [*]const u8,
    source_size: usize,
    max_edge: u16,
    pixel_format: u8,
    workspace: *t.RasterWorkspace,
    encoded: [*]u8,
    encoded_cap: usize,
    result: *t.RasterResult,
) callconv(.c) t.ra8_err_t;

fn stringIsBounded(text_opt: ?[*:0]const u8) bool {
    const text = text_opt orelse return false;
    const raw: [*]const u8 = @ptrCast(text);
    for (0..k_comic_string_max) |i| {
        if (raw[i] == 0) return true;
    }
    return false;
}

fn internChecked(builder: *t.Ctx, text: [*:0]const u8, out_off: *u32) t.ra8_err_t {
    const off = ra8_rabook_intern(builder, text);
    if (off == t.k_book_nil) return t.k_ra8_err_no_mem;
    out_off.* = off;
    return t.k_ra8_ok;
}

fn appendChapter(comic: *Comic, page_id_off: u32) t.ra8_err_t {
    var body_off: u32 = 0;
    var img_off: u32 = 0;
    var src_off: u32 = 0;
    var result = internChecked(&comic.builder, "body", &body_off);
    if (result == t.k_ra8_ok) result = internChecked(&comic.builder, "img", &img_off);
    if (result == t.k_ra8_ok) result = internChecked(&comic.builder, "src", &src_off);

    const source = [_]t.BookAttr{.{ .name_off = src_off, .value_off = page_id_off }};
    const body = if (result == t.k_ra8_ok) ra8_rabook_add_element(&comic.builder, body_off, null, 0) else t.k_book_nil;
    const image = if (body != t.k_book_nil) ra8_rabook_add_element(&comic.builder, img_off, &source, 1) else t.k_book_nil;
    if (body == t.k_book_nil or image == t.k_book_nil) {
        return if (result == t.k_ra8_ok) t.k_ra8_err_no_mem else result;
    }
    result = ra8_rabook_link_child(&comic.builder, body, image);
    if (result != t.k_ra8_ok) return result;
    if (ra8_rabook_add_chapter(&comic.builder, page_id_off, page_id_off, body) == t.k_book_nil) {
        return t.k_ra8_err_no_mem;
    }
    return t.k_ra8_ok;
}

fn storeImage(comic: *Comic, page_id_off: u32, raster: *const t.RasterResult) t.ra8_err_t {
    const offset = comic.builder.image_pool_size;
    var written: u32 = 0;
    const write_fn = comic.image_write orelse return t.k_ra8_err_null_ptr;
    const result = write_fn(comic.image_ctx, offset, comic.normalized, raster.encoded_size, &written);
    if (result != t.k_ra8_ok) return result;
    if (written != raster.encoded_size) return t.k_ra8_err_invalid_size;

    var recorded_offset: u32 = 0;
    const image = ra8_rabook_add_image_external(
        &comic.builder,
        page_id_off,
        raster.width,
        raster.height,
        t.k_book_image_gray4,
        raster.pixel_format,
        raster.encoded_size,
        &recorded_offset,
    );
    if (image == t.k_book_nil) return t.k_ra8_err_no_mem;
    if (recorded_offset != offset) {
        comic.builder.failed = true;
        return t.k_ra8_err_validation_failed;
    }
    return t.k_ra8_ok;
}

fn setMetadata(comic: *Comic, meta_opt: ?*const ComicMetadata) t.ra8_err_t {
    const meta = meta_opt orelse return t.k_ra8_err_null_ptr;
    const values = [_]?[*:0]const u8{ meta.title, meta.author, meta.language, meta.identifier };
    for (values) |val| {
        if (!stringIsBounded(val)) return t.k_ra8_err_invalid_size;
    }
    var fields = [_]u32{ 0, 0, 0, 0 };
    for (values, 0..) |val, i| {
        const result = internChecked(&comic.builder, val.?, &fields[i]);
        if (result != t.k_ra8_ok) return result;
    }
    return ra8_rabook_set_metadata(&comic.builder, fields[0], fields[1], fields[2], fields[3], 0);
}

/// Initialise a streaming comic-to-RABOOK builder over caller-owned workspaces.
pub export fn ra8_rabook_comic_init(
    comic_opt: ?*Comic,
    ws_opt: ?*const ComicWorkspace,
    image_read_opt: ?t.ImageReadFn,
    image_write_opt: ?t.ComicWriteAtFn,
    image_ctx_opt: ?*anyopaque,
    max_image_edge: u16,
    pixel_format: u8,
) callconv(.c) t.ra8_err_t {
    const comic = comic_opt orelse return t.k_ra8_err_null_ptr;
    comic.* = .{};

    const ws = ws_opt orelse return t.k_ra8_err_null_ptr;
    const image_read = image_read_opt orelse return t.k_ra8_err_null_ptr;
    const image_write = image_write_opt orelse return t.k_ra8_err_null_ptr;
    const image_ctx = image_ctx_opt orelse return t.k_ra8_err_null_ptr;
    if (ws.normalized == null or ws.stream_scratch == null) return t.k_ra8_err_null_ptr;
    if (ws.normalized_cap == 0 or ws.stream_scratch_cap == 0) return t.k_ra8_err_invalid_size;
    if (pixel_format != t.k_book_pixfmt_gray4 and pixel_format != t.k_book_pixfmt_gray8) {
        return t.k_ra8_err_invalid_arg;
    }

    const result = rabook_compile_init(&comic.builder, &ws.builder);
    if (result == t.k_ra8_ok) {
        comic.raster = ws.raster;
        comic.image_read = image_read;
        comic.image_write = image_write;
        comic.image_ctx = image_ctx;
        comic.normalized = ws.normalized;
        comic.normalized_cap = ws.normalized_cap;
        comic.stream_scratch = ws.stream_scratch;
        comic.stream_scratch_cap = ws.stream_scratch_cap;
        comic.max_image_edge = max_image_edge;
        comic.pixel_format = pixel_format;
        comic.active = true;
    }
    return result;
}

/// Normalize, spool, and register one comic page in reading order.
pub export fn ra8_rabook_comic_add_page(
    comic_opt: ?*Comic,
    page_id_opt: ?[*:0]const u8,
    source_opt: ?[*]const u8,
    source_size: usize,
) callconv(.c) t.ra8_err_t {
    const comic = comic_opt orelse return t.k_ra8_err_null_ptr;
    if (!comic.active) return t.k_ra8_err_invalid_state;
    if (page_id_opt == null or source_opt == null or source_size == 0) {
        comic.active = false;
        return t.k_ra8_err_invalid_arg;
    }
    if (!stringIsBounded(page_id_opt)) {
        comic.active = false;
        return t.k_ra8_err_invalid_size;
    }

    var raster = t.RasterResult{};
    var result = ra8_rabook_raster_encode(
        source_opt.?,
        source_size,
        comic.max_image_edge,
        comic.pixel_format,
        &comic.raster,
        comic.normalized.?,
        comic.normalized_cap,
        &raster,
    );
    var page_id_off: u32 = 0;
    if (result == t.k_ra8_ok) result = internChecked(&comic.builder, page_id_opt.?, &page_id_off);
    if (result == t.k_ra8_ok) result = storeImage(comic, page_id_off, &raster);
    if (result == t.k_ra8_ok) result = appendChapter(comic, page_id_off);

    if (result == t.k_ra8_ok) {
        comic.page_count += 1;
    } else {
        comic.active = false;
    }
    return result;
}

/// Finalize metadata and stream the canonical RABOOK1 comic blob.
pub export fn ra8_rabook_comic_finish(
    comic_opt: ?*Comic,
    metadata: ?*const ComicMetadata,
    write_opt: ?t.WriteFn,
    write_ctx_opt: ?*anyopaque,
    out_len_opt: ?*u32,
) callconv(.c) t.ra8_err_t {
    const comic = comic_opt orelse return t.k_ra8_err_null_ptr;
    if (!comic.active) return t.k_ra8_err_invalid_state;
    comic.active = false;
    if (write_opt == null or write_ctx_opt == null or out_len_opt == null) {
        return t.k_ra8_err_null_ptr;
    }
    if (comic.page_count == 0) return t.k_ra8_err_empty;

    var result = setMetadata(comic, metadata);
    if (result == t.k_ra8_ok) {
        result = ra8_rabook_finalize_stream(
            &comic.builder,
            comic.image_read,
            comic.image_ctx,
            write_opt,
            write_ctx_opt,
            comic.stream_scratch,
            comic.stream_scratch_cap,
            out_len_opt.?,
        );
    }
    return result;
}

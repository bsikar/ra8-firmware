//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `apps/shared_libs/book`, matching the exact
//! ABI layouts of `book_stream_wire.zig` and `book_paged.zig`.

const ra8_core = @import("ra8_core");
pub const ra8_err_t = ra8_core.err.ra8_err_t;

pub const Book = opaque {};

pub const BookHeader = extern struct {
    magic: [8]u8 = @splat(0),
    format_version: u32 = 0,
    total_size: u32 = 0,
    flags: u32 = 0,
    title_off: u32 = 0,
    author_off: u32 = 0,
    language_off: u32 = 0,
    identifier_off: u32 = 0,
    cover_image_index: u32 = 0,
    chapter_count: u32 = 0,
    chapter_off: u32 = 0,
    node_count: u32 = 0,
    node_off: u32 = 0,
    attr_count: u32 = 0,
    attr_off: u32 = 0,
    stylesheet_count: u32 = 0,
    stylesheet_off: u32 = 0,
    image_count: u32 = 0,
    image_off: u32 = 0,
    string_off: u32 = 0,
    string_size: u32 = 0,
    image_pool_off: u32 = 0,
    image_pool_size: u32 = 0,
    crc32_val: u32 = 0,

    comptime {
        if (@sizeOf(BookHeader) != 100) @compileError("BookHeader size must be 100");
    }
};

pub const BookChapter = extern struct {
    title_off: u32 = 0,
    href_off: u32 = 0,
    root_node: u32 = 0,
};

pub const BookImage = extern struct {
    id_off: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: u8 = 0,
    pixel_format: u8 = 0,
    reserved2: u16 = 0,
    data_off: u32 = 0,
    data_size: u32 = 0,
    raw_size: u32 = 0,

    comptime {
        if (@sizeOf(BookImage) != 24) @compileError("BookImage size must be 24");
    }
};

pub const BookSrc = extern struct {
    base: ?[*]const u8 = null,
    vm: ?*anyopaque = null,
    object_id: u32 = 0,
    frame_bytes: u32 = 0,
    size: u32 = 0,
    hdr: BookHeader = .{},
};

pub extern fn book_validate(blob: ?[*]const u8, size: usize) callconv(.c) ra8_err_t;
pub extern fn book_open(blob: ?*const anyopaque, size: usize, out: ?*Book) callconv(.c) ra8_err_t;
pub extern fn book_src_resident(out: ?*BookSrc, base: ?*const anyopaque, size: u32) callconv(.c) ra8_err_t;
pub extern fn book_src_paged(out: ?*BookSrc, vm: ?*anyopaque, object_id: u32, frame_bytes: u32, size: u32) callconv(.c) ra8_err_t;
pub extern fn book_src_read(src: ?*const BookSrc, off: u32, dst: ?*anyopaque, len: u32) callconv(.c) ra8_err_t;
pub extern fn book_src_image(src: ?*const BookSrc, idx: u32, out_img: ?*BookImage) callconv(.c) ra8_err_t;
pub extern fn book_src_image_rect(src: ?*const BookSrc, img: ?*const BookImage, x: u32, y: u32, w: u32, h: u32, out: ?[*]u8, out_stride: u32) callconv(.c) ra8_err_t;
pub extern fn book_chapter_text_src(src: ?*const BookSrc, chapter_idx: u32, out: ?[*]u8, cap: usize, out_len: ?*usize) callconv(.c) ra8_err_t;
pub extern fn book_src_prefetch_chapter(src: ?*const BookSrc, chapter_idx: u32) callconv(.c) ra8_err_t;
pub extern fn book_chapter_text(base: [*]const u8, chapter_idx: u32, out: [*]u8, cap: usize, out_len: ?*usize) callconv(.c) ra8_err_t;

pub extern fn book_chunked_open(
    rd: ?*anyopaque,
    file_read: ?*const anyopaque,
    file_ctx: ?*anyopaque,
    file_len: u64,
    inflate: ?*const anyopaque,
    table_buf: ?[*]u64,
    table_cap_entries: u32,
    staging: ?[*]u8,
    staging_cap: u32,
) callconv(.c) ra8_err_t;
pub extern fn book_chunked_validate_strict(
    rd: ?*anyopaque,
    chunk: ?[*]u8,
    chunk_cap: u32,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_header: ?*anyopaque,
) callconv(.c) ra8_err_t;

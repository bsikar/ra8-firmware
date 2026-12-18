//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI export root for the Zig book archive: exposes all C symbols in
//! `libfw_book.a` while keeping the underlying Zig modules free of `export fn`.

const wire = @import("book_stream_wire.zig");
const chunked = @import("book_chunked.zig");
const chunked_validate = @import("book_chunked_validate.zig");
const stream = @import("book_stream.zig");
const paged = @import("book_paged.zig");
const xhtml = @import("book_xhtml.zig");
const book = @import("book.zig");

const ra8_err_t = u16;
const BookHeader = wire.BookHeader;
const StreamValidate = wire.StreamValidate;
const BookChunked = chunked.BookChunked;
const BookSrc = paged.BookSrc;
const BookImage = paged.BookImage;
const VsourceReadFn = *const fn (?*anyopaque, u64, [*]u8, u32) callconv(.c) ra8_err_t;
const InflateFn = *const fn (?*const anyopaque, usize, ?*anyopaque, usize, *usize) callconv(.c) ra8_err_t;

pub export fn priv_book_stream_read(ctx: *const StreamValidate, off: u64, dst: [*]u8, len: u32) callconv(.c) ra8_err_t {
    return wire.priv_book_stream_read(ctx, off, dst, len);
}

pub export fn priv_book_stream_read_validate_header(ctx: *StreamValidate) callconv(.c) ra8_err_t {
    return wire.priv_book_stream_read_validate_header(ctx);
}

pub export fn priv_book_stream_string_ref(ctx: *const StreamValidate, off: u32) callconv(.c) ra8_err_t {
    return wire.priv_book_stream_string_ref(ctx, off);
}

pub export fn priv_book_stream_nonempty_string_ref(ctx: *const StreamValidate, off: u32) callconv(.c) ra8_err_t {
    return wire.priv_book_stream_nonempty_string_ref(ctx, off);
}

pub export fn priv_book_stream_validate_string_envelope(ctx: *const StreamValidate) callconv(.c) ra8_err_t {
    return wire.priv_book_stream_validate_string_envelope(ctx);
}

pub export fn book_chunked_open(
    rd: ?*BookChunked,
    file_read: ?VsourceReadFn,
    file_ctx: ?*anyopaque,
    file_len: u64,
    inflate: ?InflateFn,
    table_buf: ?[*]u64,
    table_cap_entries: u32,
    staging: ?[*]u8,
    staging_cap: u32,
) callconv(.c) ra8_err_t {
    return chunked.book_chunked_open(rd, file_read, file_ctx, file_len, inflate, table_buf, table_cap_entries, staging, staging_cap);
}

pub export fn book_chunked_read(ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: u32) callconv(.c) ra8_err_t {
    return chunked.book_chunked_read(ctx, offset, buf, len);
}

pub export fn book_chunked_validate_strict(
    rd: ?*BookChunked,
    chunk: ?[*]u8,
    chunk_cap: u32,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_header: ?*BookHeader,
) callconv(.c) ra8_err_t {
    return chunked_validate.book_chunked_validate_strict(rd, chunk, chunk_cap, scratch, scratch_cap, out_header);
}

pub export fn book_validate_stream_strict(
    read: ?VsourceReadFn,
    read_ctx: ?*anyopaque,
    source_size: u64,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_header: ?*BookHeader,
) callconv(.c) ra8_err_t {
    return stream.book_validate_stream_strict(read, read_ctx, source_size, scratch, scratch_cap, out_header);
}

pub export fn priv_book_stream_validate_metadata(ctx: *const StreamValidate) callconv(.c) ra8_err_t {
    return stream.priv_book_stream_validate_metadata(ctx);
}

pub export fn priv_book_stream_validate_element(ctx: *const StreamValidate, rec: [*]const u8, attr_cursor: *u32) callconv(.c) ra8_err_t {
    return stream.priv_book_stream_validate_element(ctx, rec, attr_cursor);
}

pub export fn priv_book_stream_validate_text(ctx: *const StreamValidate, rec: [*]const u8) callconv(.c) ra8_err_t {
    return stream.priv_book_stream_validate_text(ctx, rec);
}

pub export fn priv_book_stream_validate_styles(ctx: *const StreamValidate) callconv(.c) ra8_err_t {
    return stream.priv_book_stream_validate_styles(ctx);
}

pub export fn book_src_resident(out: ?*BookSrc, base: ?*const anyopaque, size: u32) callconv(.c) ra8_err_t {
    return paged.book_src_resident(out, base, size);
}

pub export fn book_src_paged(out: ?*BookSrc, vm: ?*anyopaque, object_id: u32, frame_bytes: u32, size: u32) callconv(.c) ra8_err_t {
    return paged.book_src_paged(out, vm, object_id, frame_bytes, size);
}

pub export fn book_src_read(src: ?*const BookSrc, off: u32, dst: ?*anyopaque, len: u32) callconv(.c) ra8_err_t {
    return paged.book_src_read(src, off, dst, len);
}

pub export fn book_src_image(src: ?*const BookSrc, idx: u32, out_img: ?*BookImage) callconv(.c) ra8_err_t {
    return paged.book_src_image(src, idx, out_img);
}

pub export fn book_src_image_rect(src: ?*const BookSrc, img: ?*const BookImage, x: u32, y: u32, w: u32, h: u32, out: ?[*]u8, out_stride: u32) callconv(.c) ra8_err_t {
    return paged.book_src_image_rect(src, img, x, y, w, h, out, out_stride);
}

pub export fn book_chapter_text_src(src: ?*const BookSrc, chapter_idx: u32, out: ?[*]u8, cap: usize, out_len: ?*usize) callconv(.c) ra8_err_t {
    return paged.book_chapter_text_src(src, chapter_idx, out, cap, out_len);
}

pub export fn book_src_prefetch_chapter(src: ?*const BookSrc, chapter_idx: u32) callconv(.c) ra8_err_t {
    return paged.book_src_prefetch_chapter(src, chapter_idx);
}

pub export fn book_chapter_text(base: ?[*]const u8, chapter_idx: u32, out: ?[*]u8, cap: usize, out_len: ?*usize) callconv(.c) ra8_err_t {
    return xhtml.book_chapter_text(base, chapter_idx, out, cap, out_len);
}

pub export fn book_chapter_to_xhtml(base: ?[*]const u8, chapter_idx: u32, out: ?[*]u8, cap: usize, out_len: ?*usize) callconv(.c) ra8_err_t {
    return xhtml.book_chapter_to_xhtml(base, chapter_idx, out, cap, out_len);
}

pub export fn priv_book_is_block(name: [*:0]const u8) callconv(.c) bool {
    return xhtml.priv_book_is_block(name);
}

pub export fn priv_book_emit_text(out: [*]u8, cap: usize, pos: *usize, str: [*:0]const u8, at_break: *bool) callconv(.c) bool {
    return xhtml.priv_book_emit_text(out, cap, pos, str, at_break);
}

pub export fn priv_book_emit_break(out: [*]u8, cap: usize, pos: *usize, at_break: *bool) callconv(.c) bool {
    return xhtml.priv_book_emit_break(out, cap, pos, at_break);
}

pub export fn priv_book_crc32_extend(crc: u32, data: [*]const u8, len: usize) callconv(.c) u32 {
    return book.priv_book_crc32_extend(crc, data, len);
}

pub export fn book_validate(base: ?*const anyopaque, size: usize) callconv(.c) ra8_err_t {
    return book.book_validate(base, size);
}

pub export fn priv_book_container_header_fields(hdr_in: ?[*]const u8, out_chunk_bytes: ?*u32, out_total: ?*u64, out_count: ?*u32) callconv(.c) ra8_err_t {
    return book.priv_book_container_header_fields(hdr_in, out_chunk_bytes, out_total, out_count);
}

pub export fn priv_book_container_table_entry(table: [*]const u8, idx: u32) callconv(.c) u64 {
    return book.priv_book_container_table_entry(table, idx);
}

pub export fn book_open(
    file: ?*const anyopaque,
    file_len: usize,
    inflate: ?InflateFn,
    scratch: ?*anyopaque,
    scratch_cap: usize,
    out_base: ?*?*const anyopaque,
    out_size: ?*usize,
) callconv(.c) ra8_err_t {
    return book.book_open(file, file_len, inflate, scratch, scratch_cap, out_base, out_size);
}

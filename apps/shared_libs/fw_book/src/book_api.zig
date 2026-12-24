//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed pure-Zig module facade for `apps/shared_libs/fw_book`.

const std = @import("std");
const builtin = @import("builtin");
const fw_core = @import("fw_core");
pub const ra8_err_t = fw_core.err.ra8_err_t;

pub const wire = @import("book_stream_wire.zig");
pub const book = @import("book.zig");
pub const stream = @import("book_stream.zig");
pub const chunked = @import("book_chunked.zig");
pub const chunked_validate = @import("book_chunked_validate.zig");
pub const paged = @import("book_paged.zig");
pub const xhtml = @import("book_xhtml.zig");

pub const Book = opaque {};
pub const BookHeader = wire.BookHeader;
pub const StreamValidate = wire.StreamValidate;
pub const BookChapter = paged.BookChapter;
pub const BookNode = paged.BookNode;
pub const BookImage = paged.BookImage;
pub const BookSrc = paged.BookSrc;
pub const BookChunked = chunked.BookChunked;

pub const BookAttr = extern struct {
    name_off: u32 = 0,
    value_off: u32 = 0,
};

pub const BookStylesheet = extern struct {
    source_off: u32 = 0,
    scope_chapter: u32 = 0,
};

pub const VsourceReadFn = *const fn (?*anyopaque, u64, [*]u8, u32) callconv(.c) ra8_err_t;
pub const InflateFn = *const fn (?*const anyopaque, usize, ?*anyopaque, usize, *usize) callconv(.c) ra8_err_t;

pub const k_book_format_version: u32 = 1;
pub const k_book_container_magic_len: u32 = 4;
pub const k_book_container_header_len: u32 = 24;
pub const k_book_container_entry_len: u32 = 8;
pub const k_book_nil: u32 = 0xFFFFFFFF;
pub const k_book_flag_rtl: u32 = 0x00000001;
pub const k_book_flag_mask_known: u32 = 0x00000001;
pub const k_book_node_element: u8 = 0;
pub const k_book_node_text: u8 = 1;
pub const k_book_image_gray4: u8 = 0;
pub const k_book_image_svg: u8 = 1;
pub const k_book_pixfmt_gray4: u8 = 0;
pub const k_book_pixfmt_gray8: u8 = 1;
pub const k_book_sizeof_header: u32 = 100;

pub const book_validate = book.book_validate;
pub const book_open = book.book_open;
pub const book_src_resident = paged.book_src_resident;
pub const book_src_paged = paged.book_src_paged;
pub const book_src_read = paged.book_src_read;
pub const book_src_image = paged.book_src_image;
pub const book_src_image_rect = paged.book_src_image_rect;
pub const book_chapter_text_src = paged.book_chapter_text_src;
pub const book_src_prefetch_chapter = paged.book_src_prefetch_chapter;
pub const book_chapter_text = xhtml.book_chapter_text;
pub const book_chapter_to_xhtml = xhtml.book_chapter_to_xhtml;
pub const book_chunked_read = chunked.book_chunked_read;
pub const book_validate_stream_strict = stream.book_validate_stream_strict;

pub const priv_book_stream_read = wire.priv_book_stream_read;
pub const priv_book_stream_read_validate_header = wire.priv_book_stream_read_validate_header;
pub const priv_book_stream_string_ref = wire.priv_book_stream_string_ref;
pub const priv_book_stream_nonempty_string_ref = wire.priv_book_stream_nonempty_string_ref;
pub const priv_book_stream_validate_string_envelope = wire.priv_book_stream_validate_string_envelope;
pub const priv_book_stream_validate_metadata = stream.priv_book_stream_validate_metadata;
pub const priv_book_stream_validate_element = stream.priv_book_stream_validate_element;
pub const priv_book_stream_validate_text = stream.priv_book_stream_validate_text;
pub const priv_book_stream_validate_styles = stream.priv_book_stream_validate_styles;

fn checkedAlignedMut(comptime T: type, ptr: ?*anyopaque) error{Unaligned}!?*T {
    const p = ptr orelse return null;
    if (!std.mem.isAligned(@intFromPtr(p), @alignOf(T))) return error.Unaligned;
    return @ptrCast(@alignCast(p));
}

fn checkedAlignedFn(comptime FnPtr: type, ptr: ?*const anyopaque) error{Unaligned}!?FnPtr {
    const p = ptr orelse return null;
    const addr = @intFromPtr(p);
    if (builtin.cpu.arch.isThumb()) {
        // ARMv8-M Thumb function pointers carry the LSB interworking bit (bit 0 = 1);
        // clearing bit 0 leaves a 2-byte aligned instruction address.
        if ((addr & 1) == 0) return error.Unaligned;
        return @ptrCast(@alignCast(p));
    }
    const req_align = std.meta.alignment(FnPtr);
    if (!std.mem.isAligned(addr, req_align)) return error.Unaligned;
    return @ptrCast(@alignCast(p));
}

pub fn book_chunked_open(
    rd: ?*anyopaque,
    file_read: ?*const anyopaque,
    file_ctx: ?*anyopaque,
    file_len: u64,
    inflate: ?*const anyopaque,
    table_buf: ?[*]u64,
    table_cap_entries: u32,
    staging: ?[*]u8,
    staging_cap: u32,
) ra8_err_t {
    const typed_rd = checkedAlignedMut(BookChunked, rd) catch return fw_core.err.k_ra8_err_invalid_arg;
    const typed_read = checkedAlignedFn(VsourceReadFn, file_read) catch return fw_core.err.k_ra8_err_invalid_arg;
    const typed_inflate = checkedAlignedFn(InflateFn, inflate) catch return fw_core.err.k_ra8_err_invalid_arg;
    return chunked.book_chunked_open(typed_rd, typed_read, file_ctx, file_len, typed_inflate, table_buf, table_cap_entries, staging, staging_cap);
}

pub fn book_chunked_validate_strict(
    rd: ?*anyopaque,
    chunk: ?[*]u8,
    chunk_cap: u32,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_header: ?*anyopaque,
) ra8_err_t {
    const typed_rd = checkedAlignedMut(BookChunked, rd) catch return fw_core.err.k_ra8_err_invalid_arg;
    const typed_hdr = checkedAlignedMut(BookHeader, out_header) catch return fw_core.err.k_ra8_err_invalid_arg;
    return chunked_validate.book_chunked_validate_strict(typed_rd, chunk, chunk_cap, scratch, scratch_cap, typed_hdr);
}

pub inline fn book_header(base: *const anyopaque) *align(1) const BookHeader {
    return @ptrCast(base);
}

pub inline fn book_chapters(base: *const anyopaque) [*]align(1) const BookChapter {
    const raw: [*]const u8 = @ptrCast(base);
    return @ptrCast(raw + book_header(base).chapter_off);
}

pub inline fn book_nodes(base: *const anyopaque) [*]align(1) const BookNode {
    const raw: [*]const u8 = @ptrCast(base);
    return @ptrCast(raw + book_header(base).node_off);
}

pub inline fn book_attrs(base: *const anyopaque) [*]align(1) const BookAttr {
    const raw: [*]const u8 = @ptrCast(base);
    return @ptrCast(raw + book_header(base).attr_off);
}

pub inline fn book_stylesheets(base: *const anyopaque) [*]align(1) const BookStylesheet {
    const raw: [*]const u8 = @ptrCast(base);
    return @ptrCast(raw + book_header(base).stylesheet_off);
}

pub inline fn book_images(base: *const anyopaque) [*]align(1) const BookImage {
    const raw: [*]const u8 = @ptrCast(base);
    return @ptrCast(raw + book_header(base).image_off);
}

pub inline fn book_string(base: *const anyopaque, off: u32) [*:0]const u8 {
    const raw: [*]const u8 = @ptrCast(base);
    return @ptrCast(raw + book_header(base).string_off + off);
}

pub inline fn book_node_name(base: *const anyopaque, n: *align(1) const BookNode) [*:0]const u8 {
    return book_string(base, n.name_off);
}

pub inline fn book_node_text(base: *const anyopaque, n: *align(1) const BookNode) [*:0]const u8 {
    return book_string(base, n.text_off);
}

pub inline fn book_image_data(base: *const anyopaque, img: *align(1) const BookImage) [*]const u8 {
    const raw: [*]const u8 = @ptrCast(base);
    return raw + book_header(base).image_pool_off + img.data_off;
}

pub inline fn book_image_pixfmt(img: *align(1) const BookImage) u8 {
    return if (img.pixel_format == 0) k_book_pixfmt_gray4 else img.pixel_format;
}

pub inline fn book_is_rtl(base: *const anyopaque) bool {
    return (book_header(base).flags & k_book_flag_rtl) != 0;
}

/// C ABI extern declarations for callers that link against `libfw_book.a`
/// (or substitute link-time stubs, such as `libs/fw_fmt` ABI contract tests).
pub const c_abi = struct {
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
};

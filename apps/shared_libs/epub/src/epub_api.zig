//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `apps/shared_libs/epub` (no `export fn`).

const ra8_core = @import("ra8_core");
const xml = @import("xml");

pub const ra8_err_t = ra8_core.err.ra8_err_t;
pub const k_c_max_align: usize = @max(@alignOf(u64), @alignOf(c_longdouble));

pub const k_epub_max_chapters: usize = 64;
pub const k_epub_max_toc: usize = 64;
pub const k_epub_max_path_len: usize = 192;
pub const k_epub_meta_len: usize = 128;
pub const k_epub_max_fonts: usize = 8;
pub const k_epub_max_manifest: usize = 96;
pub const k_epub_id_len: usize = 64;
pub const k_epub_media_len: usize = 48;
pub const k_epub_zip_archive_bytes: usize = 256;

pub const EpubMinizArena = extern struct {
    base: ?[*]u8 = null,
    capacity: usize = 0,
    initialized: u8 = 0,
};

pub const EpubMinizWorkspace = extern struct {
    bytes: [163840]u8 align(k_c_max_align) = undefined,
};

pub const EpubXmlWorkspace = extern struct {
    reader: xml.xml_workspace_t = undefined,
    references: [k_epub_max_chapters]xml.xml_span_t = @splat(.{ .offset = 0, .length = 0 }),
    legacy_cover_id: xml.xml_span_t = .{ .offset = 0, .length = 0 },
    reference_count: u16 = 0,
};

pub const EpubStreamReadFn = *const fn (?*anyopaque, u64, ?*anyopaque, u32, ?*u32) callconv(.c) ra8_err_t;

pub const EpubStreamMedia = extern struct {
    read: ?EpubStreamReadFn = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
};

pub const EpubManifestItem = extern struct {
    id: [k_epub_id_len]u8 = @splat(0),
    href: [k_epub_max_path_len]u8 = @splat(0),
    media_type: [k_epub_media_len]u8 = @splat(0),
};

pub const EpubTocEntry = extern struct {
    title: [k_epub_meta_len]u8 = @splat(0),
    href: [k_epub_max_path_len]u8 = @splat(0),
    depth: u8 = 0,
};

pub const EpubMetadata = extern struct {
    title: ?[*:0]const u8 = null,
    author: ?[*:0]const u8 = null,
    language: ?[*:0]const u8 = null,
    identifier: ?[*:0]const u8 = null,
};

pub const EpubBook = extern struct {
    zip_bytes: ?[*]const u8 = null,
    zip_size: usize = 0,
    zip_archive_storage: [k_epub_zip_archive_bytes]u8 align(k_c_max_align) = undefined,
    zip_archive_active: u8 = 0,
    miniz_arena: EpubMinizArena = .{},
    miniz_workspace: EpubMinizWorkspace = .{},
    xml_workspace: EpubXmlWorkspace = .{},
    stream_media: EpubStreamMedia = .{},
    chapter_count: u16 = 0,
    chapter_paths: [k_epub_max_chapters][k_epub_max_path_len]u8 = undefined,
    title: [k_epub_meta_len]u8 = @splat(0),
    author: [k_epub_meta_len]u8 = @splat(0),
    language: [k_epub_meta_len]u8 = @splat(0),
    identifier: [k_epub_meta_len]u8 = @splat(0),
    cover_path: [k_epub_max_path_len]u8 = @splat(0),
    embedded_font_count: u16 = 0,
    embedded_font_paths: [k_epub_max_fonts][k_epub_max_path_len]u8 = undefined,
    manifest_count: u16 = 0,
    manifest: [k_epub_max_manifest]EpubManifestItem = undefined,
    opf_dir: [k_epub_max_path_len]u8 = @splat(0),
    toc_path: [k_epub_max_path_len]u8 = @splat(0),
    toc_kind: u8 = 0,
    toc_count: u16 = 0,
    toc: [k_epub_max_toc]EpubTocEntry = undefined,
    font_data: ?[*]const u8 = null,
    font_size: usize = 0,
    in_use: u8 = 0,
};

pub extern fn epub_open_streamed(media: ?*const EpubStreamMedia, out_book: ?*EpubBook) callconv(.c) ra8_err_t;
pub extern fn epub_open_streamed_fs(mount: ?*anyopaque, path: [*:0]const u8, io: ?*anyopaque, out_book: ?*EpubBook) callconv(.c) ra8_err_t;
pub extern fn epub_close(book: ?*EpubBook) callconv(.c) ra8_err_t;
pub extern fn epub_manifest_count(book: ?*const EpubBook) callconv(.c) u16;
pub extern fn epub_manifest_item(book: ?*const EpubBook, index: u16) callconv(.c) ?*const EpubManifestItem;
pub extern fn epub_get_resource(book: ?*EpubBook, path: [*:0]const u8, out_buf: [*]u8, max_len: usize, got_len: *usize) callconv(.c) ra8_err_t;
pub extern fn epub_get_chapter_count(book: ?*const EpubBook, out_count: *u16) callconv(.c) ra8_err_t;
pub extern fn epub_load_chapter(book: ?*EpubBook, idx: u16, out_xhtml: [*]u8, max_len: usize, got_len: *usize) callconv(.c) ra8_err_t;
pub extern fn epub_get_toc_count(book: ?*const EpubBook, out_count: *u16) callconv(.c) ra8_err_t;
pub extern fn epub_toc_entry_to_chapter(book: ?*const EpubBook, toc_idx: u16, out_chapter_idx: *u16) callconv(.c) ra8_err_t;
pub extern fn epub_get_toc_entry(book: ?*const EpubBook, idx: u16, out_entry: *EpubTocEntry) callconv(.c) ra8_err_t;
pub extern fn epub_get_metadata(book: ?*const EpubBook, out_meta: *EpubMetadata) callconv(.c) ra8_err_t;

pub const abi = struct {
    pub extern fn epub_open_streamed(media: ?*const anyopaque, path: ?[*:0]const u8, out_book: ?*anyopaque) callconv(.c) u16;
    pub extern fn epub_close(book: ?*anyopaque) callconv(.c) u16;
};

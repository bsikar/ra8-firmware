//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `apps/shared_libs/fw_epub` (no `export fn`).

const std = @import("std");
const fw_core = @import("fw_core");
const xml = @import("fw_xml");

pub const ra8_err_t = fw_core.err.ra8_err_t;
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
pub const k_epub_miniz_pool_bytes: usize = 160 * 1024;
pub const k_epub_toc_none: u8 = 0;
pub const k_epub_toc_ncx: u8 = 1;
pub const k_epub_toc_nav: u8 = 2;

pub const EpubMemMedia = extern struct {
    data: ?[*]const u8 = null,
    size: usize = 0,
};

pub const EpubContainerResult = extern struct {
    opf_path: [k_epub_max_path_len]u8 = @splat(0),
};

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

pub extern fn epub_open(media: ?*const anyopaque, path: ?[*:0]const u8, out_book: ?*EpubBook) callconv(.c) ra8_err_t;
pub extern fn epub_open_streamed(media: ?*const EpubStreamMedia, path: ?[*:0]const u8, out_book: ?*EpubBook) callconv(.c) ra8_err_t;
pub extern fn epub_get_toc_kind(book: ?*const EpubBook, out_kind: ?*u8) callconv(.c) ra8_err_t;
pub extern fn epub_get_cover_image(book: ?*EpubBook, out_buf: ?[*]u8, max_len: usize, got_len: ?*usize) callconv(.c) ra8_err_t;
pub extern fn epub_get_embedded_font_count(book: ?*const EpubBook, out_count: ?*u16) callconv(.c) ra8_err_t;
pub extern fn epub_get_embedded_font(book: ?*EpubBook, idx: u16, out_buf: ?[*]u8, max_len: usize, got_len: ?*usize) callconv(.c) ra8_err_t;
pub extern fn epub_set_font(book: ?*EpubBook, font_data: ?[*]const u8, font_size: usize) callconv(.c) ra8_err_t;
pub extern fn epub_render_glyph(book: ?*EpubBook, codepoint: i32, font_size: f32, out_bitmap: ?[*]u8, max_pixels: usize, out_w: ?*u32, out_h: ?*u32) callconv(.c) ra8_err_t;
pub extern fn epub_miniz_arena_init(arena: ?*EpubMinizArena, workspace: ?*anyopaque, workspace_bytes: usize) callconv(.c) ra8_err_t;
pub extern fn epub_miniz_arena_deinit(arena: ?*EpubMinizArena) callconv(.c) void;
pub extern fn epub_miniz_alloc(opaque_: ?*anyopaque, items: usize, size: usize) callconv(.c) ?*anyopaque;
pub extern fn epub_miniz_free(opaque_: ?*anyopaque, address: ?*anyopaque) callconv(.c) void;
pub extern fn epub_miniz_realloc(opaque_: ?*anyopaque, address: ?*anyopaque, items: usize, size: usize) callconv(.c) ?*anyopaque;
pub extern fn priv_epub_xml_parse_container(xml_bytes: ?[*]const u8, xml_len: usize, out: ?*EpubContainerResult, workspace: ?*EpubXmlWorkspace) callconv(.c) ra8_err_t;
pub extern fn priv_epub_xml_parse_opf(xml_bytes: ?[*]const u8, xml_len: usize, book: ?*EpubBook) callconv(.c) ra8_err_t;
pub extern fn priv_epub_xml_parse_ncx(xml_bytes: ?[*]const u8, xml_len: usize, book: ?*EpubBook) callconv(.c) ra8_err_t;
pub extern fn priv_epub_xml_parse_nav(xml_bytes: ?[*]const u8, xml_len: usize, book: ?*EpubBook) callconv(.c) ra8_err_t;
pub extern fn epub_open_streamed_fs(mount: ?*anyopaque, path: [*c]const u8, io: ?*anyopaque, out_book: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn epub_close(book: ?*EpubBook) callconv(.c) ra8_err_t;
pub extern fn epub_manifest_count(book: ?*const EpubBook) callconv(.c) u16;
pub extern fn epub_manifest_item(book: ?*const EpubBook, index: u16) callconv(.c) ?*const EpubManifestItem;
pub extern fn epub_get_resource(book: ?*EpubBook, path: ?[*:0]const u8, out_buf: ?[*]u8, max_len: usize, got_len: ?*usize) callconv(.c) ra8_err_t;
pub extern fn epub_get_chapter_count(book: ?*const EpubBook, out_count: ?*u16) callconv(.c) ra8_err_t;
pub extern fn epub_load_chapter(book: ?*EpubBook, idx: u16, out_xhtml: ?[*]u8, max_len: usize, got_len: ?*usize) callconv(.c) ra8_err_t;
pub extern fn epub_get_toc_count(book: ?*const EpubBook, out_count: ?*u16) callconv(.c) ra8_err_t;
pub extern fn epub_toc_entry_to_chapter(book: ?*const EpubBook, toc_idx: u16, out_chapter_idx: ?*u16) callconv(.c) ra8_err_t;
pub extern fn epub_get_toc_entry(book: ?*const EpubBook, idx: u16, out_entry: ?*EpubTocEntry) callconv(.c) ra8_err_t;
pub extern fn epub_get_metadata(book: ?*const EpubBook, out_meta: ?*EpubMetadata) callconv(.c) ra8_err_t;

pub const abi = struct {
    pub extern fn epub_open_streamed(media: ?*const anyopaque, path: ?[*:0]const u8, out_book: ?*anyopaque) callconv(.c) u16;
    pub extern fn epub_close(book: ?*anyopaque) callconv(.c) u16;
};

const fw_mem = @import("fw_mem");
const jof = @import("fw_jof");

// ---- epub_entry.h ----------------------------------------------------------
pub const k_epub_entry_reader_reserved_bytes: usize = 7;

pub const EpubEntryReader = extern struct {
    iter: ?*anyopaque = null,
    book: ?*EpubBook = null,
    total: u64 = 0,
    consumed: u64 = 0,
    done: u8 = 0,
    reserved: [k_epub_entry_reader_reserved_bytes]u8 = @splat(0),
};

pub extern fn epub_entry_open(book: ?*anyopaque, path: [*c]const u8, out_reader: ?*EpubEntryReader, out_size: [*c]u64) callconv(.c) ra8_err_t;
pub extern fn epub_entry_read(reader: ?*EpubEntryReader, buf: [*c]u8, cap: usize, got: [*c]usize) callconv(.c) ra8_err_t;
pub extern fn epub_entry_close(reader: ?*EpubEntryReader) callconv(.c) ra8_err_t;
pub extern fn epub_entry_pread(book: ?*anyopaque, path: [*c]const u8, offset: u64, buf: [*c]u8, len: usize, got: [*c]usize) callconv(.c) ra8_err_t;

// ---- epub_fs.h & epub_fs_internal.h ----------------------------------------
pub const EpubStreamFsCtx = extern struct {
    file: ?*anyopaque = null,
};

pub extern fn epub_close_streamed_fs(io: ?*EpubStreamFsCtx, book: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn priv_epub_fs_stream_read(ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: u32, out_read: [*c]u32) callconv(.c) ra8_err_t;

// ---- epub_img_tiles.h ------------------------------------------------------
pub const k_epub_tile_max_sources: u8 = 8;

pub const JofSinkFn = ?*const fn (?*anyopaque, [*c]const u8, usize) callconv(.c) ra8_err_t;
pub const JofPreadFn = ?*const fn (?*anyopaque, u64, [*c]u8, usize, [*c]usize) callconv(.c) ra8_err_t;

pub const EpubTileSource = extern struct {
    book: ?*anyopaque = null,
    path: [k_epub_max_path_len]u8 = @splat(0),
    pread: JofPreadFn = null,
    pread_ctx: ?*anyopaque = null,
    total_size: u64 = 0,
    image_id: u32 = 0,
    info: jof.Info = std.mem.zeroes(jof.Info),
};

pub const EpubTileBinder = extern struct {
    cache: fw_mem.Tiles = undefined,
    sources: [k_epub_tile_max_sources]EpubTileSource = undefined,
    source_count: u8 = 0,
    scratch: [*c]u8 = null,
    scratch_cap: u32 = 0,
};

pub const EpubImgLoader = extern struct {
    book: ?*anyopaque = null,
    scratch: [*c]u8 = null,
    scratch_cap: usize = 0,
};

pub const EpubAtlasStore = extern struct {
    sink: JofSinkFn = null,
    sink_ctx: ?*anyopaque = null,
    pread: JofPreadFn = null,
    pread_ctx: ?*anyopaque = null,
};

pub const EpubAtlasImportCfg = extern struct {
    tile_w: u16 = 0,
    tile_h: u16 = 0,
    codec: u8 = 0,
    max_width: u16 = 0,
    max_height: u16 = 0,
    work: [*c]u8 = null,
    work_cap: usize = 0,
    webp_work: [*c]u8 = null,
    webp_work_cap: usize = 0,
    store: EpubAtlasStore = .{},
};

pub extern fn epub_tile_binder_init(binder: ?*EpubTileBinder, storage: ?*const anyopaque, scratch: [*c]u8, scratch_cap: u32) callconv(.c) ra8_err_t;
pub extern fn epub_tile_binder_add(binder: ?*EpubTileBinder, book: ?*anyopaque, path: [*c]const u8, image_id: u32) callconv(.c) ra8_err_t;
pub extern fn epub_tile_binder_add_ext(binder: ?*EpubTileBinder, pread: JofPreadFn, pread_ctx: ?*anyopaque, total_size: u64, image_id: u32) callconv(.c) ra8_err_t;
pub extern fn epub_tile_binder_import(binder: ?*EpubTileBinder, book: ?*anyopaque, href: [*c]const u8, image_id: u32, cfg: ?*const EpubAtlasImportCfg) callconv(.c) ra8_err_t;
pub extern fn epub_tile_binder_info(binder: ?*const EpubTileBinder, image_id: u32, out_info: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn epub_tile_binder_get(binder: ?*EpubTileBinder, image_id: u32, tile_x: u16, tile_y: u16, out_tile: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn epub_tile_binder_put(binder: ?*EpubTileBinder, pixels: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn epub_tile_binder_prefetch_pan(binder: ?*EpubTileBinder, image_id: u32, view: ?*const anyopaque, dir: u8, max_tiles: u16, out_warmed: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn epub_reflow_img_load(ctx: ?*anyopaque, href: [*c]const u8, href_len: u32, out_bytes: [*c][*c]const u8, out_len: [*c]usize) callconv(.c) ra8_err_t;

// ---- epub_internal.h -------------------------------------------------------
pub extern fn priv_epub_mem_read(ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize;
pub extern fn priv_epub_dirname(path: [*c]const u8, dst: [*c]u8, cap: usize) callconv(.c) void;
pub extern fn priv_epub_stream_read(opaque_ctx: ?*anyopaque, file_ofs: u64, buf: ?*anyopaque, n: usize) callconv(.c) usize;
pub extern fn priv_epub_finish_open(zip: ?*anyopaque, out_book: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn priv_epub_set_miniz_alloc(zip: ?*anyopaque, book: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn priv_epub_join_path(dir: [*c]const u8, name: [*c]const u8, dst: [*c]u8, cap: usize) callconv(.c) void;
pub extern fn priv_epub_glyph_dim_invalid(w: c_int, h: c_int) callconv(.c) bool;
pub extern fn priv_epub_book_not_ready(in_use: u8, zip_archive_active: u8) callconv(.c) bool;
pub extern fn priv_epub_zip_guard_archive(zip: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn priv_epub_zip_guard_entry(st: ?*const anyopaque) callconv(.c) ra8_err_t;

pub const tiles = struct {
    pub fn init(binder: *EpubTileBinder, storage: *const anyopaque, scratch: []u8) ra8_err_t {
        return epub_tile_binder_init(binder, storage, scratch.ptr, @intCast(scratch.len));
    }

    pub fn add(binder: *EpubTileBinder, book: *anyopaque, path: [*:0]const u8, image_id: u32) ra8_err_t {
        return epub_tile_binder_add(binder, book, path, image_id);
    }

    pub fn addExt(binder: *EpubTileBinder, pread: JofPreadFn, pread_ctx: ?*anyopaque, total_size: u64, image_id: u32) ra8_err_t {
        return epub_tile_binder_add_ext(binder, pread, pread_ctx, total_size, image_id);
    }

    pub fn importImage(binder: *EpubTileBinder, book: *anyopaque, href: [*:0]const u8, image_id: u32, cfg: *const EpubAtlasImportCfg) ra8_err_t {
        return epub_tile_binder_import(binder, book, href, image_id, cfg);
    }

    pub fn info(binder: *const EpubTileBinder, image_id: u32, out_info: *anyopaque) ra8_err_t {
        return epub_tile_binder_info(binder, image_id, out_info);
    }

    pub fn get(binder: *EpubTileBinder, image_id: u32, tile_x: u16, tile_y: u16, out_tile: *anyopaque) ra8_err_t {
        return epub_tile_binder_get(binder, image_id, tile_x, tile_y, out_tile);
    }

    pub fn put(binder: *EpubTileBinder, pixels: []const u8) ra8_err_t {
        return epub_tile_binder_put(binder, pixels.ptr);
    }

    pub fn prefetchPan(binder: *EpubTileBinder, image_id: u32, view: *const anyopaque, dir: u8, max_tiles: u16, out_warmed: *u16) ra8_err_t {
        return epub_tile_binder_prefetch_pan(binder, image_id, view, dir, max_tiles, out_warmed);
    }
};

pub const reflow = struct {
    pub fn loadImage(ctx: *anyopaque, href: []const u8, out_bytes: *[*]const u8, out_len: *usize) ra8_err_t {
        return epub_reflow_img_load(ctx, href.ptr, @intCast(href.len), @ptrCast(out_bytes), @ptrCast(out_len));
    }
};

test "fw_epub facade exposes typed tile and reflow wrappers" {
    try std.testing.expect(@hasDecl(tiles, "init"));
    try std.testing.expect(@hasDecl(tiles, "get"));
    try std.testing.expect(@hasDecl(reflow, "loadImage"));
}

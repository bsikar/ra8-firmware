//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig C-ABI compatibility surface for `fw_epub/tests/*_c_test.zig`,
//! replacing C header imports without altering test behavior.

const build_options = @import("build_options");
const fw_core = @import("fw_core");
const fw_epub = @import("fw_epub");
const fw_jof = @import("fw_jof");
const fw_mem = @import("fw_mem");
const fw_fs = @import("fw_fs");

pub const RA8_TEST_REPO_ROOT = build_options.repo_root;

pub const ra8_err_t = fw_core.err.ra8_err_t;
pub const k_ra8_ok = fw_core.err.k_ra8_ok;
pub const k_ra8_err_invalid_arg = fw_core.err.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_size = fw_core.err.k_ra8_err_invalid_size;
pub const k_ra8_err_invalid_state = fw_core.err.k_ra8_err_invalid_state;
pub const k_ra8_err_no_mem = fw_core.err.k_ra8_err_no_mem;
pub const k_ra8_err_not_found = fw_core.err.k_ra8_err_not_found;
pub const k_ra8_err_not_initialized = fw_core.err.k_ra8_err_not_initialized;
pub const k_ra8_err_not_supported = fw_core.err.k_ra8_err_not_supported;
pub const k_ra8_err_null_ptr = fw_core.err.k_ra8_err_null_ptr;
pub const k_ra8_err_out_of_range = fw_core.err.k_ra8_err_out_of_range;
pub const k_ra8_err_protocol_error = fw_core.err.k_ra8_err_protocol_error;
pub const k_ra8_err_validation_failed = fw_core.err.k_ra8_err_validation_failed;
pub const k_ra8_err_hw_error = fw_core.err.k_ra8_err_hw_error;

pub const max_align_t = extern struct {
    ll: c_longlong = 0,
    ld: c_longdouble = 0,
};

// ---- fw_epub ---------------------------------------------------------------
pub const k_epub_max_chapters = fw_epub.k_epub_max_chapters;
pub const k_epub_max_fonts = fw_epub.k_epub_max_fonts;
pub const k_epub_max_path_len = fw_epub.k_epub_max_path_len;
pub const k_epub_max_toc = fw_epub.k_epub_max_toc;
pub const k_epub_meta_len = fw_epub.k_epub_meta_len;
pub const k_epub_miniz_pool_bytes = fw_epub.k_epub_miniz_pool_bytes;
pub const k_epub_toc_none = fw_epub.k_epub_toc_none;
pub const k_epub_toc_ncx = fw_epub.k_epub_toc_ncx;
pub const k_epub_toc_nav = fw_epub.k_epub_toc_nav;

pub const epub_book_t = fw_epub.EpubBook;
pub const epub_mem_media_t = fw_epub.EpubMemMedia;
pub const epub_stream_media_t = fw_epub.EpubStreamMedia;
pub const epub_toc_entry_t = fw_epub.EpubTocEntry;
pub const epub_metadata_t = fw_epub.EpubMetadata;
pub const epub_miniz_arena_t = fw_epub.EpubMinizArena;
pub const epub_miniz_workspace_t = fw_epub.EpubMinizWorkspace;
pub const epub_xml_workspace_t = fw_epub.EpubXmlWorkspace;
pub const epub_container_result_t = fw_epub.EpubContainerResult;

pub const epub_open = fw_epub.epub_open;
pub const epub_open_streamed = fw_epub.epub_open_streamed;
pub const epub_close = fw_epub.epub_close;
pub const epub_manifest_count = fw_epub.epub_manifest_count;
pub const epub_manifest_item = fw_epub.epub_manifest_item;
pub const epub_get_resource = fw_epub.epub_get_resource;
pub const epub_get_chapter_count = fw_epub.epub_get_chapter_count;
pub const epub_load_chapter = fw_epub.epub_load_chapter;
pub const epub_get_toc_kind = fw_epub.epub_get_toc_kind;
pub const epub_get_toc_count = fw_epub.epub_get_toc_count;
pub const epub_get_toc_entry = fw_epub.epub_get_toc_entry;
pub const epub_toc_entry_to_chapter = fw_epub.epub_toc_entry_to_chapter;
pub const epub_get_metadata = fw_epub.epub_get_metadata;
pub const epub_get_cover_image = fw_epub.epub_get_cover_image;
pub const epub_get_embedded_font_count = fw_epub.epub_get_embedded_font_count;
pub const epub_get_embedded_font = fw_epub.epub_get_embedded_font;
pub const epub_set_font = fw_epub.epub_set_font;
pub const epub_render_glyph = fw_epub.epub_render_glyph;
pub const epub_miniz_arena_init = fw_epub.epub_miniz_arena_init;
pub const epub_miniz_arena_deinit = fw_epub.epub_miniz_arena_deinit;
pub const epub_miniz_alloc = fw_epub.epub_miniz_alloc;
pub const epub_miniz_free = fw_epub.epub_miniz_free;
pub const epub_miniz_realloc = fw_epub.epub_miniz_realloc;
pub const priv_epub_xml_parse_container = fw_epub.priv_epub_xml_parse_container;
pub const priv_epub_xml_parse_opf = fw_epub.priv_epub_xml_parse_opf;
pub const priv_epub_xml_parse_ncx = fw_epub.priv_epub_xml_parse_ncx;
pub const priv_epub_xml_parse_nav = fw_epub.priv_epub_xml_parse_nav;

// ---- fw_jof ----------------------------------------------------------------
pub const k_jof_codec_raw = fw_jof.k_jof_codec_raw;
pub const k_jof_codec_deflate = fw_jof.k_jof_codec_deflate;
pub const jof_info_t = fw_jof.Info;
pub const jof_memstore_t = fw_jof.Memstore;
pub const jof_produce_cfg_t = fw_jof.ProduceCfg;
pub const jof_memstore_sink = fw_jof.c_abi.jof_memstore_sink;
pub const jof_memstore_pread = fw_jof.c_abi.jof_memstore_pread;
pub const jof_produce = fw_jof.c_abi.jof_produce;

// ---- fw_mem (tile_cache, keycache, vmem, vsource) --------------------------
pub const fw_keycache_cell_t = fw_mem.keycache.Cell;
pub const fw_tile_cache_cfg_t = fw_mem.tile_cache.Cfg;
pub const ra8_tile_dims_t = fw_mem.tile_cache.Dims;
pub const ra8_tile_key_t = fw_mem.tile_cache.Key;
pub const ra8_tile_rect_t = fw_mem.tile_cache.Rect;
pub const ra8_tile_t = fw_mem.tile_cache.Tile;
pub const k_ra8_tile_pan_right: u8 = @backingInt(fw_mem.tile_cache.PanDir.right);
pub extern fn fw_tile_cache_stats(tc: ?*const anyopaque, out_hits: ?*u32, out_misses: ?*u32, out_evictions: ?*u32) callconv(.c) ra8_err_t;

pub const fw_vmem_cfg_t = fw_mem.vmem.Cfg;
pub const fw_vmem_key_t = fw_mem.vmem.Key;
pub const fw_vmem_t = fw_mem.vmem.State;
pub const fw_vmem_frame_t = fw_mem.keycache.Cell;
pub const fw_vmem_stream_t = fw_mem.vmem_stream.Stream;
pub const fw_vmem_init = fw_mem.abi.fw_vmem_init;
pub const fw_vmem_stream_init = fw_mem.abi.fw_vmem_stream_init;
pub const fw_vmem_stream_read = fw_mem.abi.fw_vmem_stream_read;
pub extern fn fw_vmem_stream_read_checked(st: ?*fw_vmem_stream_t, offset: u64, buf: ?*anyopaque, len: u32, out_read: ?*u32) callconv(.c) ra8_err_t;
pub extern fn fw_vmem_stats(vm: ?*const fw_vmem_t, out_hits: ?*u32, out_misses: ?*u32, out_evictions: ?*u32) callconv(.c) ra8_err_t;

pub const ra8_vsource_obj_t = fw_mem.vsource.Obj;
pub const ra8_vsource_t = fw_mem.vsource.Registry;
pub const ra8_vsource_init = fw_mem.abi.ra8_vsource_init;
pub const ra8_vsource_add_paged = fw_mem.abi.ra8_vsource_add_paged;
pub extern fn ra8_vsource_loader(ctx: ?*anyopaque, object_id: u32, offset: u64, frame: ?[*]u8, frame_bytes: u32) callconv(.c) ra8_err_t;

// ---- fw_fs -----------------------------------------------------------------
pub const k_ra8_fs_mode_read = fw_fs.mode_read;
pub const k_ra8_fs_mode_write = fw_fs.mode_write;
pub const ra8_fs_backend_t = fw_fs.Backend;
pub const ra8_fs_mount_t = fw_fs.Mount;
pub const ra8_fs_file_t = fw_fs.File;
pub const ra8_fs_mount = fw_fs.abi.ra8_fs_mount;
pub const ra8_fs_unmount = fw_fs.abi.ra8_fs_unmount;
pub const ra8_fs_open = fw_fs.abi.ra8_fs_open;
pub const ra8_fs_close = fw_fs.abi.ra8_fs_close;
pub const ra8_fs_read = fw_fs.abi.ra8_fs_read;
pub const ra8_fs_write = fw_fs.abi.ra8_fs_write;
pub const ra8_fs_size = fw_fs.abi.ra8_fs_size;

// ---- reflow image loader fn ------------------------------------------------
pub const reflow_image_loader_fn = ?*const fn (?*anyopaque, ?[*]const u8, u32, ?*?[*]const u8, ?*usize) callconv(.c) ra8_err_t;

// ---- stb_truetype ----------------------------------------------------------
pub const stbtt_fontinfo = extern struct {
    userdata: ?*anyopaque = null,
    data: ?[*]const u8 = null,
    fontstart: c_int = 0,
    data_size: c_int = 0,
    numGlyphs: c_int = 0,
    loca: c_int = 0,
    head: c_int = 0,
    glyf: c_int = 0,
    hhea: c_int = 0,
    hmtx: c_int = 0,
    kern: c_int = 0,
    gpos: c_int = 0,
    svg: c_int = 0,
    index_map: c_int = 0,
    indexToLocFormat: c_int = 0,
    _bufs: [128]u8 = @splat(0),
};
pub extern fn stbtt_InitFont(info: ?*stbtt_fontinfo, data: ?[*]const u8, data_size: c_int, offset: c_int) callconv(.c) c_int;
pub extern fn stbtt_FindGlyphIndex(info: ?*const stbtt_fontinfo, unicode_codepoint: c_int) callconv(.c) c_int;

// ---- miniz C-ABI (fw_deflate_miniz) ----------------------------------------
pub const mz_bool = c_int;
pub const mz_uint = c_uint;
pub const mz_ulong = c_ulong;
pub const MZ_TRUE: mz_bool = 1;
pub const MZ_OK: c_int = 0;
pub const MZ_NO_COMPRESSION: mz_uint = 0;
pub const MZ_DEFAULT_COMPRESSION: mz_uint = 6;
pub const MZ_CRC32_INIT: mz_ulong = 0;

pub const mz_zip_archive = extern struct {
    m_archive_size: u64 = 0,
    m_central_directory_file_ofs: u64 = 0,
    m_total_files: u32 = 0,
    m_zip_mode: c_int = 0,
    m_zip_type: c_int = 0,
    m_last_error: c_int = 0,
    m_file_offset_alignment: u64 = 0,
    m_pAlloc: ?*anyopaque = null,
    m_pFree: ?*anyopaque = null,
    m_pRealloc: ?*anyopaque = null,
    m_pAlloc_opaque: ?*anyopaque = null,
    m_pRead: ?*anyopaque = null,
    m_pWrite: ?*anyopaque = null,
    m_pNeeds_keepalive: ?*anyopaque = null,
    m_pIO_opaque: ?*anyopaque = null,
    m_pState: ?*anyopaque = null,
};

pub const mz_zip_archive_file_stat = extern struct {
    m_file_index: u32 = 0,
    m_central_dir_ofs: u64 = 0,
    m_version_made_by: u16 = 0,
    m_version_needed: u16 = 0,
    m_bit_flag: u16 = 0,
    m_method: u16 = 0,
    m_crc32: u32 = 0,
    m_comp_size: u64 = 0,
    m_uncomp_size: u64 = 0,
    m_internal_attr: u16 = 0,
    m_external_attr: u32 = 0,
    m_local_header_ofs: u64 = 0,
    m_comment_size: u32 = 0,
    m_is_directory: mz_bool = 0,
    m_is_encrypted: mz_bool = 0,
    m_is_supported: mz_bool = 0,
    m_filename: [512]u8 = @splat(0),
    m_comment: [512]u8 = @splat(0),
    m_time: c_long = 0,
};

pub extern fn fw_deflate_free(p: ?*anyopaque) callconv(.c) void;
pub extern fn fw_deflate_crc32(crc: mz_ulong, ptr: ?[*]const u8, buf_len: usize) callconv(.c) mz_ulong;
pub extern fn fw_deflate_compress(pDest: ?[*]u8, pDest_len: ?*mz_ulong, pSource: ?[*]const u8, source_len: mz_ulong) callconv(.c) c_int;
pub extern fn fw_zip_reader_init_mem(pZip: ?*mz_zip_archive, pMem: ?*const anyopaque, size: usize, flags: mz_uint) callconv(.c) mz_bool;
pub extern fn fw_zip_reader_end(pZip: ?*mz_zip_archive) callconv(.c) mz_bool;
pub extern fn fw_zip_reader_locate_file(pZip: ?*mz_zip_archive, pName: ?[*:0]const u8, pComment: ?[*:0]const u8, flags: mz_uint) callconv(.c) c_int;
pub extern fn fw_zip_reader_file_stat(pZip: ?*mz_zip_archive, file_index: mz_uint, pStat: ?*mz_zip_archive_file_stat) callconv(.c) mz_bool;
pub extern fn fw_zip_writer_init_heap(pZip: ?*mz_zip_archive, size_to_reserve_at_beginning: usize, initial_allocation_size: usize) callconv(.c) mz_bool;
pub extern fn fw_zip_writer_add_mem(pZip: ?*mz_zip_archive, pArchive_name: ?[*:0]const u8, pBuf: ?*const anyopaque, buf_size: usize, level_and_flags: mz_uint) callconv(.c) mz_bool;
pub extern fn fw_zip_writer_add_mem_ex_v2(pZip: ?*mz_zip_archive, pArchive_name: ?[*:0]const u8, pBuf: ?*const anyopaque, buf_size: usize, pComment: ?*const anyopaque, comment_size: u16, level_and_flags: mz_uint, uncomp_size: u64, uncomp_crc32: u32, last_modified: ?*const anyopaque, user_extra_data_local: ?*const anyopaque, user_extra_data_local_len: mz_uint, user_extra_data_central: ?*const anyopaque, user_extra_data_central_len: mz_uint) callconv(.c) mz_bool;
pub extern fn fw_zip_writer_finalize_heap_archive(pZip: ?*mz_zip_archive, ppBuf: ?*?*anyopaque, pSize: ?*usize) callconv(.c) mz_bool;
pub extern fn fw_zip_writer_end(pZip: ?*mz_zip_archive) callconv(.c) mz_bool;

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared C-ABI struct layouts, constants, and extern declarations for
//! `apps/shared_libs/comic` (`comic`, `comic_tiles`, `ra8_rar`, `ra8_rar5`).

const builtin = @import("builtin");
const std = @import("std");

pub const k_c_max_align: usize = @max(@alignOf(u64), @alignOf(c_longdouble));
pub const mz_enum_t = if (builtin.target.cpu.arch.isArm() and builtin.os.tag == .freestanding) u8 else c_int;

// ---- ra8_err_t (libs/ra8_core/inc/ra8_err.h, C23 enum : uint16_t) ---------

pub const ra8_err_t = u16;
pub const k_ra8_ok: ra8_err_t = 0;
pub const k_ra8_err_no_mem: ra8_err_t = 0x102;
pub const k_ra8_err_invalid_arg: ra8_err_t = 0x103;
pub const k_ra8_err_invalid_state: ra8_err_t = 0x104;
pub const k_ra8_err_invalid_size: ra8_err_t = 0x105;
pub const k_ra8_err_not_found: ra8_err_t = 0x106;
pub const k_ra8_err_not_supported: ra8_err_t = 0x107;
pub const k_ra8_err_out_of_range: ra8_err_t = 0x208;
pub const k_ra8_err_validation_failed: ra8_err_t = 0x501;
pub const k_ra8_err_checksum_mismatch: ra8_err_t = 0x502;
pub const k_ra8_err_null_ptr: ra8_err_t = 0x504;
pub const k_ra8_err_decomp_entries: ra8_err_t = 0x507;
pub const k_ra8_err_decomp_depth: ra8_err_t = 0x508;

pub extern fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;

pub inline fn logError(tag: [:0]const u8, msg: [:0]const u8) void {
    ra8_log_emit_error(tag.ptr, msg.ptr);
}

// ---- epub_miniz_alloc.h ---------------------------------------------------

pub const k_epub_miniz_pool_bytes: usize = 163840;

pub const EpubMinizArena = extern struct {
    base: ?[*]u8 = null,
    capacity: usize = 0,
    initialized: u8 = 0,
};

pub const EpubMinizWorkspace = extern struct {
    bytes: [k_epub_miniz_pool_bytes]u8 align(k_c_max_align) = @splat(0),
};

pub extern fn epub_miniz_arena_init(
    arena: ?*EpubMinizArena,
    workspace: ?*anyopaque,
    workspace_bytes: usize,
) callconv(.c) ra8_err_t;
pub extern fn epub_miniz_arena_deinit(arena: ?*EpubMinizArena) callconv(.c) void;
pub extern fn epub_miniz_alloc(
    opaque_ctx: ?*anyopaque,
    items: usize,
    size: usize,
) callconv(.c) ?*anyopaque;
pub extern fn epub_miniz_free(opaque_ctx: ?*anyopaque, address: ?*anyopaque) callconv(.c) void;
pub extern fn epub_miniz_realloc(
    opaque_ctx: ?*anyopaque,
    address: ?*anyopaque,
    items: usize,
    size: usize,
) callconv(.c) ?*anyopaque;

// ---- miniz.h (SOUP) -------------------------------------------------------

pub const MzAllocFn = *const fn (?*anyopaque, usize, usize) callconv(.c) ?*anyopaque;
pub const MzFreeFn = *const fn (?*anyopaque, ?*anyopaque) callconv(.c) void;
pub const MzReallocFn = *const fn (?*anyopaque, ?*anyopaque, usize, usize) callconv(.c) ?*anyopaque;
pub const MzFileReadFn = *const fn (?*anyopaque, u64, ?*anyopaque, usize) callconv(.c) usize;
pub const MzFileWriteFn = *const fn (?*anyopaque, u64, ?*const anyopaque, usize) callconv(.c) usize;
pub const MzNeedsKeepaliveFn = *const fn (?*anyopaque) callconv(.c) c_int;

pub const MzZipArchive = extern struct {
    m_archive_size: u64 = 0,
    m_central_directory_file_ofs: u64 = 0,
    m_total_files: c_uint = 0,
    m_zip_mode: mz_enum_t = 0,
    m_zip_type: mz_enum_t = 0,
    m_last_error: mz_enum_t = 0,
    m_file_offset_alignment: u64 = 0,
    m_pAlloc: ?MzAllocFn = null,
    m_pFree: ?MzFreeFn = null,
    m_pRealloc: ?MzReallocFn = null,
    m_pAlloc_opaque: ?*anyopaque = null,
    m_pRead: ?MzFileReadFn = null,
    m_pWrite: ?MzFileWriteFn = null,
    m_pNeeds_keepalive: ?MzNeedsKeepaliveFn = null,
    m_pIO_opaque: ?*anyopaque = null,
    m_pState: ?*anyopaque = null,
};

pub const MzDummyTime = extern struct {
    m_dummy1: u32 = 0,
    m_dummy2: u32 = 0,
};

pub const MzZipArchiveFileStat = extern struct {
    m_file_index: c_uint = 0,
    m_central_dir_ofs: u64 = 0,
    m_version_made_by: c_ushort = 0,
    m_version_needed: c_ushort = 0,
    m_bit_flag: c_ushort = 0,
    m_method: c_ushort = 0,
    m_crc32: c_uint = 0,
    m_comp_size: u64 = 0,
    m_uncomp_size: u64 = 0,
    m_internal_attr: c_ushort = 0,
    m_external_attr: c_uint = 0,
    m_local_header_ofs: u64 = 0,
    m_comment_size: c_uint = 0,
    m_is_directory: c_int = 0,
    m_is_encrypted: c_int = 0,
    m_is_supported: c_int = 0,
    m_filename: [512]u8 = @splat(0),
    m_comment: [512]u8 = @splat(0),
    m_time: MzDummyTime = .{},
};

pub extern fn mz_zip_reader_init(pZip: ?*MzZipArchive, size: u64, flags: c_uint) callconv(.c) c_int;
pub extern fn mz_zip_reader_get_num_files(pZip: ?*MzZipArchive) callconv(.c) c_uint;
pub extern fn mz_zip_reader_is_file_a_directory(pZip: ?*MzZipArchive, file_index: c_uint) callconv(.c) c_int;
pub extern fn mz_zip_reader_get_filename(
    pZip: ?*MzZipArchive,
    file_index: c_uint,
    pFilename: ?[*]u8,
    filename_buf_size: c_uint,
) callconv(.c) c_uint;
pub extern fn mz_zip_reader_file_stat(
    pZip: ?*MzZipArchive,
    file_index: c_uint,
    pStat: ?*MzZipArchiveFileStat,
) callconv(.c) c_int;
pub extern fn mz_zip_reader_extract_to_mem(
    pZip: ?*MzZipArchive,
    file_index: c_uint,
    pBuf: ?*anyopaque,
    buf_size: usize,
    flags: c_uint,
) callconv(.c) c_int;
pub extern fn mz_zip_reader_end(pZip: ?*MzZipArchive) callconv(.c) c_int;

// ---- ra8_decomp_limits.h --------------------------------------------------

pub const Ra8DecompLimits = extern struct {
    max_output_bytes: u64 = 0,
    max_ratio: u32 = 0,
    ratio_grace_bytes: u32 = 0,
    max_entries: u32 = 0,
    max_iterations: u32 = 0,
    max_depth: u8 = 0,
};

pub const Ra8DecompBudget = extern struct {
    limits: Ra8DecompLimits = .{},
    out_bytes: u64 = 0,
    in_bytes: u64 = 0,
    entries: u32 = 0,
    iters: u32 = 0,
    depth: u8 = 0,
};

pub const Ra8DecompReadFn = *const fn (?*anyopaque, u64, ?*anyopaque, usize) callconv(.c) usize;

pub extern fn ra8_decomp_limits_default() callconv(.c) Ra8DecompLimits;
pub extern fn ra8_decomp_budget_charge_entry(b: ?*Ra8DecompBudget) callconv(.c) ra8_err_t;
pub extern fn ra8_decomp_check_declared(
    limits: ?*const Ra8DecompLimits,
    comp_size: u64,
    out_size: u64,
) callconv(.c) ra8_err_t;
pub extern fn ra8_decomp_zip_entry_preflight(
    read: ?Ra8DecompReadFn,
    ctx: ?*anyopaque,
    archive_size: u64,
) callconv(.c) ra8_err_t;

// ---- unarch_io.h / unarch_tar.h / unarch_gzip.h / unarch_xz.h -------------

pub const UnarchReadFn = *const fn (?*anyopaque, u64, ?*anyopaque, usize) callconv(.c) usize;

pub const UnarchMem = extern struct {
    base: ?[*]const u8 = null,
    len: usize = 0,
};

pub const UnarchTar = extern struct {
    read: ?UnarchReadFn = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
    budget: Ra8DecompBudget = .{},
    live: bool = false,
};

pub const UnarchTarEntry = extern struct {
    data_off: u64 = 0,
    size: u64 = 0,
    next_off: u64 = 0,
    name_len: u16 = 0,
    is_file: u8 = 0,
    is_dir: u8 = 0,
};

pub extern fn unarch_mem_read(ctx: ?*const anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize;
pub extern fn unarch_tar_open(
    t: ?*UnarchTar,
    read: ?UnarchReadFn,
    ctx: ?*anyopaque,
    size: u64,
    limits: ?*const Ra8DecompLimits,
) callconv(.c) ra8_err_t;
pub extern fn unarch_tar_next(
    t: ?*UnarchTar,
    off: u64,
    name_buf: ?[*]u8,
    name_cap: u16,
    out: ?*UnarchTarEntry,
) callconv(.c) ra8_err_t;
pub extern fn unarch_tar_read(
    t: ?*UnarchTar,
    ent: ?*const UnarchTarEntry,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) ra8_err_t;

pub extern fn unarch_gzip_magic(bytes: ?[*]const u8, len: usize) callconv(.c) bool;
pub extern fn unarch_gzip_unwrap(
    read: ?UnarchReadFn,
    ctx: ?*anyopaque,
    size: u64,
    out: ?[*]u8,
    out_cap: usize,
    limits: ?*const Ra8DecompLimits,
    out_len: ?*usize,
) callconv(.c) ra8_err_t;

pub extern fn unarch_xz_magic(bytes: ?[*]const u8, len: usize) callconv(.c) bool;
pub extern fn unarch_xz_unwrap(
    read: ?UnarchReadFn,
    ctx: ?*anyopaque,
    size: u64,
    out: ?[*]u8,
    out_cap: usize,
    scratch: ?*anyopaque,
    scratch_len: u32,
    limits: ?*const Ra8DecompLimits,
    out_len: ?*usize,
) callconv(.c) ra8_err_t;

// ---- ra8_rar.h ------------------------------------------------------------

pub const k_ra8_rar_ver_none: u8 = 0;
pub const k_ra8_rar_ver_4: u8 = 4;
pub const k_ra8_rar_ver_5: u8 = 5;

pub const k_ra8_rar_method_store: u8 = 0;
pub const k_ra8_rar_method_compressed: u8 = 1;

pub const k_ra8_rar_sig4_len: usize = 7;
pub const k_ra8_rar_sig5_len: usize = 8;
pub const k_ra8_rar_hdr_scratch: usize = 128;
pub const k_ra8_rar_vint_max: u16 = 10;

pub const Ra8RarReadFn = *const fn (?*anyopaque, u64, ?*anyopaque, usize) callconv(.c) usize;

pub const Ra8Rar = extern struct {
    read: ?Ra8RarReadFn = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
    first_off: u64 = 0,
    version: u8 = k_ra8_rar_ver_none,
};

pub const Ra8RarEntry = extern struct {
    data_off: u64 = 0,
    pack_size: u64 = 0,
    unp_size: u64 = 0,
    next_off: u64 = 0,
    name_len: u16 = 0,
    method: u8 = 0,
    is_file: u8 = 0,
    is_dir: u8 = 0,
};

// ---- ra8_rar5.h / ra8_rar5_internal.h -------------------------------------

pub const k_ra8_rar5_nc: usize = 306;
pub const k_ra8_rar5_dc: usize = 64;
pub const k_ra8_rar5_ldc: usize = 16;
pub const k_ra8_rar5_rc: usize = 44;
pub const k_ra8_rar5_bc: usize = 20;
pub const k_ra8_rar5_huff_total: usize = 430;
pub const k_ra8_rar5_max_filters: usize = 16;
pub const k_ra8_rar5_refill_bytes: usize = 512;
pub const k_ra8_rar5_delta_scratch: usize = 512;
pub const k_ra8_rar5_old_dist: usize = 4;

pub const k_ra8_rar5_filter_delta: u8 = 0;
pub const k_ra8_rar5_filter_e8: u8 = 1;
pub const k_ra8_rar5_filter_e8e9: u8 = 2;
pub const k_ra8_rar5_filter_arm: u8 = 3;

pub const Ra8Rar5Dtab = extern struct {
    len: [16]u32 = @splat(0),
    pos: [16]u32 = @splat(0),
    num: [k_ra8_rar5_nc]u16 = @splat(0),
    max: u16 = 0,
};

pub const Ra8Rar5Filter = extern struct {
    start: u64 = 0,
    len: u32 = 0,
    type: u8 = 0,
    channels: u8 = 0,
};

pub const Ra8Rar5State = extern struct {
    bd: Ra8Rar5Dtab = .{},
    ld: Ra8Rar5Dtab = .{},
    dd: Ra8Rar5Dtab = .{},
    ldd: Ra8Rar5Dtab = .{},
    rd: Ra8Rar5Dtab = .{},

    rar: ?*const Ra8Rar = null,
    base: u64 = 0,
    packlen: u64 = 0,
    fetched: u64 = 0,
    consumed: u64 = 0,
    acc: u64 = 0,
    nbits: u32 = 0,
    refill: [k_ra8_rar5_refill_bytes]u8 = @splat(0),
    refill_len: u32 = 0,
    refill_pos: u32 = 0,
    overrun: bool = false,

    old_dist: [k_ra8_rar5_old_dist]u64 = @splat(0),
    last_length: u32 = 0,
    tables_ready: bool = false,

    filters: [k_ra8_rar5_max_filters]Ra8Rar5Filter = @splat(.{}),
    filter_count: u16 = 0,
    delta: [k_ra8_rar5_delta_scratch]u8 = @splat(0),
};

pub const R5Block = extern struct {
    size: u64 = 0,
    last_bits: u32 = 0,
    tables: bool = false,
    last: bool = false,
};

// ---- comic.h --------------------------------------------------------------

pub const k_comic_kind_none: u8 = 0;
pub const k_comic_kind_cbz: u8 = 1;
pub const k_comic_kind_cbr: u8 = 2;
pub const k_comic_kind_cbt: u8 = 3;

pub const k_comic_magic_len: usize = 8;
pub const k_comic_zip_bytes: usize = 256;
pub const k_comic_wrap_align: usize = 8;

pub const ComicReadFn = *const fn (?*anyopaque, u64, ?*anyopaque, usize) callconv(.c) usize;

pub const ComicPage = extern struct {
    name_off: u32 = 0,
    name_len: u16 = 0,
    extractable: u8 = 0,
    rar_method: u8 = 0,
    zip_index: u32 = 0,
    data_off: u64 = 0,
    pack_size: u64 = 0,
    raw_size: u64 = 0,
};

pub const ComicStream = extern struct {
    read: ?ComicReadFn = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
};

pub const Comic = extern struct {
    read: ?ComicReadFn = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
    pages: ?[*]ComicPage = null,
    page_cap: u32 = 0,
    page_count: u32 = 0,
    names: ?[*]u8 = null,
    names_cap: u32 = 0,
    names_len: u32 = 0,
    stream: ComicStream = .{},
    rar: Ra8Rar = .{},
    rar5_state: Ra8Rar5State = .{},
    tar: UnarchTar = .{},
    kind: u8 = k_comic_kind_none,
    zip_active: u8 = 0,
    zip_storage: [k_comic_zip_bytes]u8 align(k_c_max_align) = @splat(0),
    miniz_arena: EpubMinizArena = .{},
    miniz_workspace: EpubMinizWorkspace = .{},
};

// ---- jof / ra8_tile_cache / ra8_imgdec / comic_tiles.h --------------------

pub const k_ra8_imgdec_format_jpeg: u32 = 1 << 0;
pub const k_ra8_imgdec_format_png: u32 = 1 << 1;
pub const k_ra8_imgdec_format_webp: u32 = 1 << 2;
pub const k_ra8_imgdec_dim_max: u32 = 4096;

pub const Ra8ImgdecGeom = extern struct {
    format: u32 = 0,
    width_px: u32 = 0,
    height_px: u32 = 0,
};

pub extern fn ra8_imgdec_dims(
    bytes: ?[*]const u8,
    byte_count: u32,
    out: ?*Ra8ImgdecGeom,
) callconv(.c) ra8_err_t;

pub const JofPreadFn = *const fn (?*anyopaque, u64, ?[*]u8, usize, ?*usize) callconv(.c) ra8_err_t;
pub const JofPullFn = *const fn (?*anyopaque, ?[*]u8, usize, ?*usize) callconv(.c) ra8_err_t;
pub const JofSinkFn = *const fn (?*anyopaque, ?[*]const u8, usize) callconv(.c) ra8_err_t;

pub const JofInfo = extern struct {
    width: u16 = 0,
    height: u16 = 0,
    tile_w: u16 = 0,
    tile_h: u16 = 0,
    tile_cols: u16 = 0,
    tile_rows: u16 = 0,
    bpp: u8 = 0,
    codec: u8 = 0,
    tile_count: u32 = 0,
    index_off: u32 = 0,
    total_size: u32 = 0,
};

pub const JofMemstore = extern struct {
    buf: ?[*]u8 = null,
    cap: usize = 0,
    len: usize = 0,
};

pub const JofProduceCfg = extern struct {
    pull: ?JofPullFn = null,
    pull_ctx: ?*anyopaque = null,
    sink: ?JofSinkFn = null,
    sink_ctx: ?*anyopaque = null,
    tile_w: u16 = 0,
    tile_h: u16 = 0,
    codec: u8 = 0,
    max_width: u16 = 0,
    max_height: u16 = 0,
    work: ?[*]u8 = null,
    work_cap: usize = 0,
    webp_work: ?[*]u8 = null,
    webp_work_cap: usize = 0,
};

pub extern fn jof_memstore_sink(ctx: ?*anyopaque, bytes: ?[*]const u8, len: usize) callconv(.c) ra8_err_t;
pub extern fn jof_memstore_pread(
    ctx: ?*anyopaque,
    offset: u64,
    buf: ?[*]u8,
    len: usize,
    got: ?*usize,
) callconv(.c) ra8_err_t;
pub extern fn jof_produce(cfg: ?*const JofProduceCfg, out_info: ?*JofInfo) callconv(.c) ra8_err_t;
pub extern fn jof_parse(
    pread: ?JofPreadFn,
    ctx: ?*anyopaque,
    total_size: u64,
    out_info: ?*JofInfo,
) callconv(.c) ra8_err_t;
pub extern fn jof_read_tile(
    pread: ?JofPreadFn,
    ctx: ?*anyopaque,
    info: ?*const JofInfo,
    tile_x: u16,
    tile_y: u16,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_px: ?[*]u8,
    out_cap: usize,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) ra8_err_t;

pub const Ra8KeycacheHashFn = *const fn (?*const anyopaque, u32, ?*anyopaque) callconv(.c) u32;
pub const Ra8KeycacheRenderFn = *const fn (?*anyopaque, ?*const anyopaque, ?[*]u8, u32, ?*anyopaque) callconv(.c) ra8_err_t;

pub const Ra8KeycacheCell = extern struct {
    prev: i32 = 0,
    next: i32 = 0,
    hash_next: i32 = 0,
    pin_count: u16 = 0,
    seg: u8 = 0,
    valid: u8 = 0,
};

pub const Ra8KeycacheCfg = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    key_mem: ?[*]u8 = null,
    key_bytes: u32 = 0,
    user_mem: ?[*]u8 = null,
    user_bytes: u32 = 0,
    meta: ?[*]Ra8KeycacheCell = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    render: ?Ra8KeycacheRenderFn = null,
    render_ctx: ?*anyopaque = null,
    evict: u8 = 0,
    protected_pct: u8 = 0,
    hash: ?Ra8KeycacheHashFn = null,
    hash_ctx: ?*anyopaque = null,
};

pub const Ra8Keycache = extern struct {
    cfg: Ra8KeycacheCfg = .{},
    pb_head: i32 = 0,
    pb_tail: i32 = 0,
    pt_head: i32 = 0,
    pt_tail: i32 = 0,
    protected_count: u32 = 0,
    protected_cap: u32 = 0,
    hits: u32 = 0,
    misses: u32 = 0,
    evictions: u32 = 0,
};

pub const Ra8TileKey = extern struct {
    image_id: u32 = 0,
    tile_x: u16 = 0,
    tile_y: u16 = 0,
    zoom: u16 = 0,
    reserved: u16 = 0,
};

pub const Ra8TileDims = extern struct {
    w: u16 = 0,
    h: u16 = 0,
};

pub const Ra8Tile = extern struct {
    pixels: ?[*]const u8 = null,
    width: u16 = 0,
    height: u16 = 0,
};

pub const Ra8TileDecodeFn = *const fn (
    ?*anyopaque,
    ?*const Ra8TileKey,
    ?[*]u8,
    u32,
    ?*u16,
    ?*u16,
) callconv(.c) ra8_err_t;

pub const Ra8TileCacheCfg = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    meta: ?[*]Ra8KeycacheCell = null,
    keys: ?[*]Ra8TileKey = null,
    dims: ?[*]Ra8TileDims = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    decode: ?Ra8TileDecodeFn = null,
    decode_ctx: ?*anyopaque = null,
};

pub const Ra8TileCache = extern struct {
    kc: Ra8Keycache = .{},
    decode: ?Ra8TileDecodeFn = null,
    decode_ctx: ?*anyopaque = null,
};

pub extern fn ra8_tile_cache_init(tc: ?*Ra8TileCache, cfg: ?*const Ra8TileCacheCfg) callconv(.c) ra8_err_t;
pub extern fn ra8_tile_cache_get(tc: ?*Ra8TileCache, key: ?*const Ra8TileKey, out: ?*Ra8Tile) callconv(.c) ra8_err_t;
pub extern fn ra8_tile_cache_put(tc: ?*Ra8TileCache, pixels: ?[*]const u8) callconv(.c) ra8_err_t;

pub const k_comic_tiles_decoded_bpp: u64 = 4;

pub const ComicTilesImportCfg = extern struct {
    tile_w: u16 = 0,
    tile_h: u16 = 0,
    codec: u8 = 0,
    max_width: u16 = 0,
    max_height: u16 = 0,
    work: ?[*]u8 = null,
    work_cap: usize = 0,
    webp_work: ?[*]u8 = null,
    webp_work_cap: usize = 0,
    atlas: ?[*]u8 = null,
    atlas_cap: usize = 0,
};

pub const ComicTileReader = extern struct {
    cache: Ra8TileCache = .{},
    store: JofMemstore = .{},
    info: JofInfo = .{},
    scratch: ?[*]u8 = null,
    scratch_cap: u32 = 0,
    epoch: u32 = 0,
    bound: bool = false,
};

// ---- Cross-TU internal/public seams ---------------------------------------

pub extern fn priv_comic_is_page_name(name: ?[*]const u8, len: u16) callconv(.c) bool;
pub extern fn priv_comic_page_add(
    c: ?*Comic,
    name: ?[*]const u8,
    name_len: u16,
    raw_size: u64,
    extractable: u8,
    method: u8,
    zip_index: u32,
    data_off: u64,
    pack_size: u64,
) callconv(.c) ra8_err_t;
pub extern fn priv_comic_cbz_open(c: ?*Comic) callconv(.c) ra8_err_t;
pub extern fn priv_comic_cbz_extract(
    c: ?*Comic,
    p: ?*const ComicPage,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) ra8_err_t;
pub extern fn priv_comic_cbz_close(c: ?*Comic) callconv(.c) ra8_err_t;
pub extern fn priv_comic_cbr_open(c: ?*Comic) callconv(.c) ra8_err_t;
pub extern fn priv_comic_cbr_extract(
    c: ?*Comic,
    p: ?*const ComicPage,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) ra8_err_t;
pub extern fn priv_comic_cbt_open(c: ?*Comic) callconv(.c) ra8_err_t;
pub extern fn priv_comic_cbt_extract(
    c: ?*Comic,
    p: ?*const ComicPage,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) ra8_err_t;

pub extern fn ra8_rar_open(
    rar: ?*Ra8Rar,
    read: ?Ra8RarReadFn,
    ctx: ?*anyopaque,
    size: u64,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rar_next(
    rar: ?*const Ra8Rar,
    off: u64,
    name_buf: ?[*]u8,
    name_cap: u16,
    out: ?*Ra8RarEntry,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rar_extract_stored(
    rar: ?*const Ra8Rar,
    ent: ?*const Ra8RarEntry,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rar_extract(
    rar: ?*const Ra8Rar,
    ent: ?*const Ra8RarEntry,
    buf: ?[*]u8,
    cap: usize,
    st: ?*Ra8Rar5State,
    got: ?*usize,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rar5_decompress(
    rar: ?*const Ra8Rar,
    data_off: u64,
    pack_size: u64,
    out: ?[*]u8,
    out_cap: usize,
    unp_size: u64,
    st: ?*Ra8Rar5State,
    got: ?*usize,
) callconv(.c) ra8_err_t;

pub extern fn priv_rar5_get(st: ?*Ra8Rar5State, n: u32) callconv(.c) u32;
pub extern fn priv_rar5_decode_num(st: ?*Ra8Rar5State, d: ?*const Ra8Rar5Dtab) callconv(.c) u32;
pub extern fn priv_rar5_read_block_header(st: ?*Ra8Rar5State, b: ?*R5Block) callconv(.c) ra8_err_t;
pub extern fn priv_rar5_read_tables(st: ?*Ra8Rar5State) callconv(.c) ra8_err_t;
pub extern fn priv_rar5_copy_match(
    out: ?[*]u8,
    out_pos: ?*usize,
    unp: usize,
    length: u32,
    dist: u64,
) callconv(.c) bool;
pub extern fn priv_rar5_filter_delta(
    st: ?*Ra8Rar5State,
    d: ?[*]u8,
    len: u32,
    channels: u32,
) callconv(.c) void;
pub extern fn priv_rar5_fill_zeros(
    out: ?[*]u8,
    start: u32,
    count: u32,
    max: u32,
) callconv(.c) u32;
pub extern fn priv_rar5_apply_run(
    st: ?*Ra8Rar5State,
    tbl: ?[*]u8,
    idx: ?*u32,
    num: u32,
) callconv(.c) ra8_err_t;

pub extern fn comic_open(
    c: ?*Comic,
    read: ?ComicReadFn,
    ctx: ?*anyopaque,
    size: u64,
    pages: ?[*]ComicPage,
    page_cap: u32,
    names: ?[*]u8,
    names_cap: u32,
) callconv(.c) ra8_err_t;
pub extern fn comic_close(c: ?*Comic) callconv(.c) ra8_err_t;

comptime {
    if (k_comic_zip_bytes < @sizeOf(MzZipArchive))
        @compileError("k_comic_zip_bytes too small for MzZipArchive");
    if (@alignOf(MzZipArchive) > k_c_max_align)
        @compileError("MzZipArchive alignment exceeds k_c_max_align");
    if (@sizeOf(EpubMinizWorkspace) != k_epub_miniz_pool_bytes)
        @compileError("EpubMinizWorkspace size mismatch");
    if (@sizeOf(Ra8TileKey) != 12)
        @compileError("Ra8TileKey must be 12 padding-free bytes");
    if (@sizeOf(ComicPage) != 40)
        @compileError("ComicPage size mismatch");
}

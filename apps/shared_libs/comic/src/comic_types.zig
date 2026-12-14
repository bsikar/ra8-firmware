//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared C-ABI struct layouts, constants, and extern declarations for
//! `apps/shared_libs/comic` (`comic`, `comic_tiles`, `ra8_rar`, `ra8_rar5`).

const builtin = @import("builtin");
const std = @import("std");
const ra8_core = @import("ra8_core");
const ra8_mem = @import("ra8_mem");
const ra8_imgdec = @import("ra8_imgdec");
const unarch = @import("unarch");
const jof = @import("jof");

pub const k_c_max_align: usize = @max(@alignOf(u64), @alignOf(c_longdouble));
pub const mz_enum_t = if (builtin.target.cpu.arch.isArm() and builtin.os.tag == .freestanding) u8 else c_int;

// ---- ra8_err_t & ra8_log (via @import("ra8_core")) ------------------------

pub const ra8_err_t = ra8_core.err.ra8_err_t;
pub const k_ra8_ok = ra8_core.err.k_ra8_ok;
pub const k_ra8_err_no_mem = ra8_core.err.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = ra8_core.err.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_state = ra8_core.err.k_ra8_err_invalid_state;
pub const k_ra8_err_invalid_size = ra8_core.err.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = ra8_core.err.k_ra8_err_not_found;
pub const k_ra8_err_not_supported = ra8_core.err.k_ra8_err_not_supported;
pub const k_ra8_err_out_of_range = ra8_core.err.k_ra8_err_out_of_range;
pub const k_ra8_err_validation_failed = ra8_core.err.k_ra8_err_validation_failed;
pub const k_ra8_err_checksum_mismatch = ra8_core.err.k_ra8_err_checksum_mismatch;
pub const k_ra8_err_null_ptr = ra8_core.err.k_ra8_err_null_ptr;
pub const k_ra8_err_decomp_entries = ra8_core.err.k_ra8_err_decomp_entries;
pub const k_ra8_err_decomp_depth = ra8_core.err.k_ra8_err_decomp_depth;

pub inline fn logError(tag: [:0]const u8, msg: [:0]const u8) void {
    ra8_core.log.emitError(tag.ptr, msg.ptr);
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

// ---- ra8_decomp & unarch (via @import("ra8_core") / @import("unarch")) ----

pub const Ra8DecompLimits = ra8_core.decomp.Limits;
pub const Ra8DecompBudget = ra8_core.decomp.Budget;
pub const Ra8DecompReadFn = ra8_core.decomp.ReadFn;

pub fn ra8_decomp_limits_default() Ra8DecompLimits {
    return ra8_core.decomp.defaultLimits();
}
pub fn ra8_decomp_budget_charge_entry(b: ?*Ra8DecompBudget) ra8_err_t {
    const tracker = b orelse return k_ra8_err_null_ptr;
    return ra8_core.decomp.budgetChargeEntry(tracker);
}
pub fn ra8_decomp_check_declared(limits: ?*const Ra8DecompLimits, comp_size: u64, out_size: u64) ra8_err_t {
    const bound = limits orelse return k_ra8_err_null_ptr;
    return ra8_core.decomp.checkDeclaredCode(bound, comp_size, out_size);
}
pub const ra8_decomp_zip_entry_preflight = ra8_core.decomp.zipEntryPreflight;

pub const UnarchReadFn = unarch.ReadFn;
pub const UnarchMem = unarch.Mem;
pub const UnarchTar = unarch.Tar;
pub const UnarchTarEntry = unarch.TarEntry;
pub const unarch_mem_read = unarch.memRead;
pub inline fn unarch_tar_open(t_ptr: ?*UnarchTar, read: ?UnarchReadFn, ctx: ?*anyopaque, size: u64, limits: ?*const Ra8DecompLimits) ra8_err_t {
    return unarch.tarOpen(t_ptr orelse return k_ra8_err_null_ptr, read orelse return k_ra8_err_null_ptr, ctx, size, limits);
}
pub inline fn unarch_tar_next(t_ptr: ?*UnarchTar, off: u64, name_buf: ?[*]u8, name_cap: u16, out: ?*UnarchTarEntry) ra8_err_t {
    const buf = if (name_buf) |p| p[0..name_cap] else return k_ra8_err_null_ptr;
    return unarch.tarNext(t_ptr orelse return k_ra8_err_null_ptr, off, buf, out orelse return k_ra8_err_null_ptr);
}
pub inline fn unarch_tar_read(t_ptr: ?*UnarchTar, ent: ?*const UnarchTarEntry, buf: ?[*]u8, cap: usize, got: ?*usize) ra8_err_t {
    const out = if (buf) |p| p[0..cap] else return k_ra8_err_null_ptr;
    return unarch.tarRead(t_ptr orelse return k_ra8_err_null_ptr, ent orelse return k_ra8_err_null_ptr, out, got orelse return k_ra8_err_null_ptr);
}
pub inline fn unarch_gzip_magic(bytes: ?[*]const u8, len: usize) bool {
    const ptr = bytes orelse return false;
    return unarch.gzipMagic(ptr[0..len]);
}
pub inline fn unarch_gzip_unwrap(read: ?UnarchReadFn, ctx: ?*anyopaque, size: u64, out: ?[*]u8, out_cap: usize, limits: ?*const Ra8DecompLimits, out_len: ?*usize) ra8_err_t {
    const dst = if (out) |p| p[0..out_cap] else return k_ra8_err_null_ptr;
    return unarch.gzipUnwrap(read orelse return k_ra8_err_null_ptr, ctx, size, dst, limits, out_len orelse return k_ra8_err_null_ptr);
}
pub inline fn unarch_xz_magic(bytes: ?[*]const u8, len: usize) bool {
    const ptr = bytes orelse return false;
    return unarch.xzMagic(ptr[0..len]);
}
pub inline fn unarch_xz_unwrap(read: ?UnarchReadFn, ctx: ?*anyopaque, size: u64, out: ?[*]u8, out_cap: usize, scratch: ?*anyopaque, scratch_len: u32, limits: ?*const Ra8DecompLimits, out_len: ?*usize) ra8_err_t {
    const dst = if (out) |p| p[0..out_cap] else return k_ra8_err_null_ptr;
    return unarch.xzUnwrap(read orelse return k_ra8_err_null_ptr, ctx, size, dst, scratch, scratch_len, limits, out_len orelse return k_ra8_err_null_ptr);
}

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

// ---- ra8_imgdec / jof / ra8_mem (direct Zig module imports) ---------------

pub const k_ra8_imgdec_format_jpeg: u32 = ra8_imgdec.Format.jpeg;
pub const k_ra8_imgdec_format_png: u32 = ra8_imgdec.Format.png;
pub const k_ra8_imgdec_format_webp: u32 = ra8_imgdec.Format.webp;
pub const k_ra8_imgdec_dim_max: u32 = ra8_imgdec.vocab.Limits.dim_max;
pub const Ra8ImgdecGeom = ra8_imgdec.Geom;
pub const ra8_imgdec_dims = ra8_imgdec.dimsCode;

pub const JofPreadFn = jof.PreadFn;
pub const JofPullFn = jof.PullFn;
pub const JofSinkFn = jof.SinkFn;
pub const JofInfo = jof.Info;
pub const JofMemstore = jof.Memstore;
pub const JofProduceCfg = jof.ProduceCfg;
pub const jof_memstore_sink = jof.memstoreSink;
pub const jof_memstore_pread = jof.memstorePread;
pub const jof_produce = jof.produce;
pub const jof_parse = jof.parse;
pub inline fn jof_read_tile(pread: ?JofPreadFn, ctx: ?*anyopaque, info: ?*const JofInfo, tile_x: u16, tile_y: u16, scratch: ?[*]u8, scratch_cap: u32, out_px: ?[*]u8, out_cap: usize, out_w: ?*u16, out_h: ?*u16) ra8_err_t {
    return jof.readTile(
        pread,
        ctx,
        info orelse return k_ra8_err_null_ptr,
        tile_x,
        tile_y,
        scratch,
        scratch_cap,
        out_px orelse return k_ra8_err_null_ptr,
        @intCast(out_cap),
        out_w orelse return k_ra8_err_null_ptr,
        out_h orelse return k_ra8_err_null_ptr,
    );
}

pub const Ra8KeycacheCell = ra8_mem.keycache.Cell;
pub const Ra8KeycacheCfg = ra8_mem.keycache.Cfg;
pub const Ra8Keycache = ra8_mem.keycache.State;
pub const Ra8TileKey = ra8_mem.tile_cache.Key;
pub const Ra8TileDims = ra8_mem.tile_cache.Dims;
pub const Ra8Tile = ra8_mem.tile_cache.Tile;
pub const Ra8TileDecodeFn = ra8_mem.tile_cache.DecodeFn;
pub const Ra8TileCacheCfg = ra8_mem.tile_cache.Cfg;
pub const Ra8TileCache = ra8_mem.Tiles;

pub fn ra8_tile_cache_init(tc: ?*Ra8TileCache, cfg: ?*const Ra8TileCacheCfg) ra8_err_t {
    const cache = tc orelse return k_ra8_err_null_ptr;
    const c = cfg orelse return k_ra8_err_null_ptr;
    return ra8_mem.Tiles.init(cache, c).code();
}
pub fn ra8_tile_cache_get(tc: ?*Ra8TileCache, key: ?*const Ra8TileKey, out: ?*Ra8Tile) ra8_err_t {
    const cache = tc orelse return k_ra8_err_null_ptr;
    const k = key orelse return k_ra8_err_null_ptr;
    const o = out orelse return k_ra8_err_null_ptr;
    switch (ra8_mem.Tiles.get(cache, k)) {
        .tile => |tile| {
            o.* = tile;
            return k_ra8_ok;
        },
        .failed => |err| return err.code(),
    }
}
pub fn ra8_tile_cache_put(tc: ?*Ra8TileCache, pixels: ?[*]const u8) ra8_err_t {
    const cache = tc orelse return k_ra8_err_null_ptr;
    const px = pixels orelse return k_ra8_err_null_ptr;
    return ra8_mem.Tiles.put(cache, px).code();
}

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
    cache: Ra8TileCache = std.mem.zeroes(Ra8TileCache),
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

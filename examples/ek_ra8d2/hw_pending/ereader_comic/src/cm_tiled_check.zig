//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Oversized CBZ -> JOF tile self-check for ereader_comic.

const std = @import("std");
const large_fixture = @import("comic_large_fixture.zig");

const k_ct_tile: u16 = 256;
const k_ct_cell_bytes: usize = 256 * 256;
const k_ct_cells: usize = 8;
const k_ct_buckets: usize = 16;
const k_ct_budget: u64 = 2 * 1024 * 1024;
const k_ct_pagebuf: usize = 64 * 1024;
const k_ct_work: usize = 2 * 1024 * 1024;
const k_ct_atlas: usize = 2 * 1024 * 1024;
const k_ct_scratch: usize = 96 * 1024;
const k_ct_page_cap: usize = 4;
const k_ct_name_cap: usize = 64;
const k_ct_fnv_offset: u32 = 2166136261;
const k_ct_fnv_prime: u32 = 16777619;
const k_comic_large_w: u16 = 1024;
const k_comic_large_h: u16 = 1400;
const k_jof_codec_deflate: u8 = 1;
const k_ra8_ok: c_int = 0;

pub const CmTiledResult = extern struct {
    w: u32 = 0,
    h: u32 = 0,
    tiles: u32 = 0,
    crc: u32 = 0,
    ok: bool = false,
};

// Verified cortex-m85 ABI sizes.
pub const ComicT = extern struct {
    raw: [169_408]u8 align(8),
};
pub const ComicPageT = extern struct {
    raw: [40]u8 align(8),
};
const ComicTileReaderT = extern struct {
    raw: [160]u8 align(4),
};
const Ra8TileKey = extern struct {
    raw: [12]u8 align(4),
};
const Ra8TileDims = extern struct {
    raw: [4]u8 align(2),
};
const Ra8KeycacheCell = extern struct {
    raw: [16]u8 align(4),
};

const Ra8Tile = extern struct {
    pixels: ?[*]const u8 = null,
    width: u16 = 0,
    height: u16 = 0,
};

const JofInfo = extern struct {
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

const Ra8TileCacheCfg = extern struct {
    cell_mem: [*]u8,
    cell_bytes: u32,
    cell_count: u32,
    meta: [*]Ra8KeycacheCell,
    keys: [*]Ra8TileKey,
    dims: [*]Ra8TileDims,
    buckets: [*]i32,
    bucket_count: u32,
    decode: ?*const anyopaque = null,
    decode_ctx: ?*anyopaque = null,
};

const ComicTilesImportCfg = extern struct {
    tile_w: u16,
    tile_h: u16,
    codec: u8,
    max_width: u16,
    max_height: u16,
    work: [*]u8,
    work_cap: usize,
    webp_work: ?[*]u8 = null,
    webp_work_cap: usize = 0,
    atlas: [*]u8,
    atlas_cap: usize,
};

const CmCtBlob = struct {
    d: [*]const u8,
    n: usize,
};

pub const ComicReadFn = *const fn (?*anyopaque, u64, [*]u8, usize) callconv(.c) usize;

extern fn comic_open(
    c: *ComicT,
    read_fn: ComicReadFn,
    ctx: ?*anyopaque,
    size: u64,
    pages: [*]ComicPageT,
    page_cap: u32,
    names: [*]u8,
    names_cap: u32,
) c_int;
inline fn comic_page_read(c: *ComicT, page: u32, buf: [*]u8, cap: usize, got: *usize) c_int {
    const Abi = struct {
        extern fn comic_page_read(c: *ComicT, page: u32, buf: [*]u8, cap: usize, got: *usize) callconv(.c) u16;
    };
    return @intCast(Abi.comic_page_read(c, page, buf, cap, got));
}
inline fn comic_close(c: *ComicT) c_int {
    const Abi = struct {
        extern fn comic_close(c: *ComicT) callconv(.c) u16;
    };
    return @intCast(Abi.comic_close(c));
}

inline fn comic_tiles_footprint(enc: [*]const u8, len: usize, out_w: *u16, out_h: *u16, out_dec: *u64) c_int {
    const Abi = struct {
        extern fn comic_tiles_footprint(enc: [*]const u8, len: usize, out_w: *u16, out_h: *u16, out_dec: *u64) callconv(.c) u16;
    };
    return @intCast(Abi.comic_tiles_footprint(enc, len, out_w, out_h, out_dec));
}
extern fn comic_tiles_over_budget(decoded_bytes: u64, budget_bytes: u64) bool;
inline fn comic_tiles_init(r: *ComicTileReaderT, storage: *const Ra8TileCacheCfg, scratch: [*]u8, scratch_cap: u32) c_int {
    const Abi = struct {
        extern fn comic_tiles_init(r: *ComicTileReaderT, storage: *const Ra8TileCacheCfg, scratch: [*]u8, scratch_cap: u32) callconv(.c) u16;
    };
    return @intCast(Abi.comic_tiles_init(r, storage, scratch, scratch_cap));
}
inline fn comic_tiles_import(r: *ComicTileReaderT, enc: [*]const u8, enc_len: usize, cfg: *const ComicTilesImportCfg) c_int {
    const Abi = struct {
        extern fn comic_tiles_import(r: *ComicTileReaderT, enc: [*]const u8, enc_len: usize, cfg: *const ComicTilesImportCfg) callconv(.c) u16;
    };
    return @intCast(Abi.comic_tiles_import(r, enc, enc_len, cfg));
}
inline fn comic_tiles_info(r: *const ComicTileReaderT, out_info: *JofInfo) c_int {
    const Abi = struct {
        extern fn comic_tiles_info(r: *const ComicTileReaderT, out_info: *JofInfo) callconv(.c) u16;
    };
    return @intCast(Abi.comic_tiles_info(r, out_info));
}
inline fn comic_tiles_tile(r: *ComicTileReaderT, tx: u16, ty: u16, out_tile: *Ra8Tile) c_int {
    const Abi = struct {
        extern fn comic_tiles_tile(r: *ComicTileReaderT, tx: u16, ty: u16, out_tile: *Ra8Tile) callconv(.c) u16;
    };
    return @intCast(Abi.comic_tiles_tile(r, tx, ty, out_tile));
}
inline fn comic_tiles_release(r: *ComicTileReaderT, pixels: ?[*]const u8) c_int {
    const Abi = struct {
        extern fn comic_tiles_release(r: *ComicTileReaderT, pixels: ?[*]const u8) callconv(.c) u16;
    };
    return @intCast(Abi.comic_tiles_release(r, pixels));
}

var s_ct_pagebuf: [k_ct_pagebuf]u8 linksection(".sdram_data") = undefined;
var s_ct_work: [k_ct_work]u8 linksection(".sdram_data") = undefined;
var s_ct_atlas: [k_ct_atlas]u8 linksection(".sdram_data") = undefined;
var s_ct_cells: [k_ct_cells * k_ct_cell_bytes]u8 linksection(".sdram_data") = undefined;
var s_ct_scratch: [k_ct_scratch]u8 linksection(".sdram_data") = undefined;
var s_ct_pages: [k_ct_page_cap]ComicPageT linksection(".sdram_data") = undefined;
var s_ct_names: [k_ct_name_cap]u8 linksection(".sdram_data") = undefined;
var s_ct_comic: ComicT linksection(".sdram_data") = undefined;
var s_ct_reader: ComicTileReaderT linksection(".sdram_data") = undefined;

var s_ct_keys: [k_ct_cells]Ra8TileKey = undefined;
var s_ct_dims: [k_ct_cells]Ra8TileDims = undefined;
var s_ct_meta: [k_ct_cells]Ra8KeycacheCell = undefined;
var s_ct_buckets: [k_ct_buckets]i32 = undefined;
var s_ct_blob: CmCtBlob = .{ .d = &large_fixture.bytes, .n = large_fixture.bytes.len };

fn cmCtRead(ctx: ?*anyopaque, off: u64, buf: [*]u8, len: usize) callconv(.c) usize {
    const s: *const CmCtBlob = @ptrCast(@alignCast(ctx orelse return 0));
    if (off >= s.n) return 0;
    const avail: usize = @intCast(s.n - off);
    const k = @min(len, avail);
    const o: usize = @intCast(off);
    @memcpy(buf[0..k], s.d[o .. o + k]);
    return k;
}

fn cmCtFnv(h_in: u32, p: [*]const u8, n: usize) u32 {
    var h = h_in;
    for (p[0..n]) |b| {
        h = (h ^ b) *% k_ct_fnv_prime;
    }
    return h;
}

fn cmCtOpen(out_got: *usize) bool {
    @memset(std.mem.asBytes(&s_ct_comic), 0);
    s_ct_blob = .{ .d = &large_fixture.bytes, .n = large_fixture.bytes.len };
    if (comic_open(&s_ct_comic, cmCtRead, &s_ct_blob, large_fixture.bytes.len, &s_ct_pages, k_ct_page_cap, &s_ct_names, k_ct_name_cap) != k_ra8_ok) {
        return false;
    }
    out_got.* = 0;
    return comic_page_read(&s_ct_comic, 0, &s_ct_pagebuf, s_ct_pagebuf.len, out_got) == k_ra8_ok;
}

fn cmCtHashTiles(info: *const JofInfo, out_crc: *u32) bool {
    var crc: u32 = k_ct_fnv_offset;
    for (0..info.tile_rows) |ty| {
        for (0..info.tile_cols) |tx| {
            var tile = Ra8Tile{};
            if (comic_tiles_tile(&s_ct_reader, @intCast(tx), @intCast(ty), &tile) != k_ra8_ok) return false;
            const px = tile.pixels orelse return false;
            const n: usize = @as(usize, tile.width) * @as(usize, tile.height) * @as(usize, info.bpp);
            crc = cmCtFnv(crc, px, n);
            if (comic_tiles_release(&s_ct_reader, tile.pixels) != k_ra8_ok) return false;
        }
    }
    out_crc.* = crc;
    return true;
}

pub fn cmComicTiledSelfcheck() CmTiledResult {
    var r = CmTiledResult{};
    var got: usize = 0;
    if (!cmCtOpen(&got)) return r;

    var w: u16 = 0;
    var h: u16 = 0;
    var dec: u64 = 0;
    if (comic_tiles_footprint(&s_ct_pagebuf, got, &w, &h, &dec) != k_ra8_ok) {
        _ = comic_close(&s_ct_comic);
        return r;
    }
    if (!comic_tiles_over_budget(dec, k_ct_budget)) {
        _ = comic_close(&s_ct_comic);
        return r;
    }
    const storage = Ra8TileCacheCfg{
        .cell_mem = &s_ct_cells,
        .cell_bytes = k_ct_cell_bytes,
        .cell_count = k_ct_cells,
        .meta = &s_ct_meta,
        .keys = &s_ct_keys,
        .dims = &s_ct_dims,
        .buckets = &s_ct_buckets,
        .bucket_count = k_ct_buckets,
    };
    @memset(std.mem.asBytes(&s_ct_reader), 0);
    if (comic_tiles_init(&s_ct_reader, &storage, &s_ct_scratch, k_ct_scratch) != k_ra8_ok) {
        _ = comic_close(&s_ct_comic);
        return r;
    }
    const cfg = ComicTilesImportCfg{
        .tile_w = k_ct_tile,
        .tile_h = k_ct_tile,
        .codec = k_jof_codec_deflate,
        .max_width = k_comic_large_w,
        .max_height = k_comic_large_h,
        .work = &s_ct_work,
        .work_cap = s_ct_work.len,
        .atlas = &s_ct_atlas,
        .atlas_cap = s_ct_atlas.len,
    };
    if (comic_tiles_import(&s_ct_reader, &s_ct_pagebuf, got, &cfg) != k_ra8_ok) {
        _ = comic_close(&s_ct_comic);
        return r;
    }
    var info = JofInfo{};
    if (comic_tiles_info(&s_ct_reader, &info) != k_ra8_ok) {
        _ = comic_close(&s_ct_comic);
        return r;
    }
    var crc: u32 = 0;
    r.ok = cmCtHashTiles(&info, &crc);
    r.w = info.width;
    r.h = info.height;
    r.tiles = info.tile_count;
    r.crc = if (r.ok) crc else 0;
    _ = comic_close(&s_ct_comic);
    return r;
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for `comic_tiles` (`inc/comic_tiles.h`).

const t = @import("comic_types");
const tiles = @import("comic_tiles.zig");

pub export fn comic_tiles_footprint(
    enc: ?[*]const u8,
    len: usize,
    out_w: ?*u16,
    out_h: ?*u16,
    out_decoded_bytes: ?*u64,
) callconv(.c) t.ra8_err_t {
    return tiles.comic_tiles_footprint(enc, len, out_w, out_h, out_decoded_bytes);
}

pub export fn comic_tiles_over_budget(decoded_bytes: u64, budget_bytes: u64) callconv(.c) bool {
    return tiles.comic_tiles_over_budget(decoded_bytes, budget_bytes);
}

pub export fn comic_tiles_init(
    r: ?*t.ComicTileReader,
    storage: ?*const t.Ra8TileCacheCfg,
    scratch: ?[*]u8,
    scratch_cap: u32,
) callconv(.c) t.ra8_err_t {
    return tiles.comic_tiles_init(r, storage, scratch, scratch_cap);
}

pub export fn comic_tiles_import(
    r: ?*t.ComicTileReader,
    enc: ?[*]const u8,
    enc_len: usize,
    cfg: ?*const t.ComicTilesImportCfg,
) callconv(.c) t.ra8_err_t {
    return tiles.comic_tiles_import(r, enc, enc_len, cfg);
}

pub export fn comic_tiles_info(r: ?*const t.ComicTileReader, out_info: ?*t.JofInfo) callconv(.c) t.ra8_err_t {
    return tiles.comic_tiles_info(r, out_info);
}

pub export fn comic_tiles_tile(
    r: ?*t.ComicTileReader,
    tile_x: u16,
    tile_y: u16,
    out_tile: ?*t.Ra8Tile,
) callconv(.c) t.ra8_err_t {
    return tiles.comic_tiles_tile(r, tile_x, tile_y, out_tile);
}

pub export fn comic_tiles_release(r: ?*t.ComicTileReader, pixels: ?[*]const u8) callconv(.c) t.ra8_err_t {
    return tiles.comic_tiles_release(r, pixels);
}

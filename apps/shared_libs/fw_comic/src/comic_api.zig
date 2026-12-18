//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig module facade for `apps/shared_libs/fw_comic` (no `export fn`).

pub const types = @import("comic_types");
pub const core = @import("comic.zig");
pub const cbz = @import("comic_cbz.zig");
pub const cbr = @import("comic_cbr.zig");
pub const cbt = @import("comic_cbt.zig");
pub const wrapped = @import("comic_wrapped.zig");
pub const tiles = @import("comic_tiles.zig");
pub const rar = @import("fw_rar.zig");
pub const rar5 = @import("fw_rar5.zig");
pub const rar5_tables = @import("fw_rar5_tables.zig");

pub const ra8_err_t = types.ra8_err_t;
pub const k_ra8_ok = types.k_ra8_ok;
pub const k_ra8_err_null_ptr = types.k_ra8_err_null_ptr;
pub const k_ra8_err_no_mem = types.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = types.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_size = types.k_ra8_err_invalid_size;
pub const k_ra8_err_invalid_state = types.k_ra8_err_invalid_state;
pub const k_ra8_err_not_found = types.k_ra8_err_not_found;
pub const k_ra8_err_not_supported = types.k_ra8_err_not_supported;
pub const k_ra8_err_out_of_range = types.k_ra8_err_out_of_range;
pub const k_ra8_err_validation_failed = types.k_ra8_err_validation_failed;
pub const k_ra8_err_decomp_depth = types.k_ra8_err_decomp_depth;

pub const Comic = types.Comic;
pub const ComicPage = types.ComicPage;
pub const ComicReadFn = types.ComicReadFn;
pub const ComicTilesImportCfg = types.ComicTilesImportCfg;
pub const ComicTileReader = types.ComicTileReader;
pub const Ra8Rar = types.Ra8Rar;
pub const Ra8RarEntry = types.Ra8RarEntry;
pub const Ra8RarReadFn = types.Ra8RarReadFn;
pub const Ra8Rar5State = types.Ra8Rar5State;
pub const Ra8Rar5Dtab = types.Ra8Rar5Dtab;
pub const Ra8Rar5Filter = types.Ra8Rar5Filter;

pub const comic_t = Comic;
pub const comic_page_t = ComicPage;
pub const comic_read_fn = ComicReadFn;
pub const comic_kind_t = u8;
pub const comic_tiles_import_cfg_t = ComicTilesImportCfg;
pub const comic_tile_reader_t = ComicTileReader;
pub const fw_rar_t = Ra8Rar;
pub const fw_rar_entry_t = Ra8RarEntry;
pub const fw_rar_read_fn = Ra8RarReadFn;
pub const fw_rar5_state_t = Ra8Rar5State;

pub const k_comic_kind_none = types.k_comic_kind_none;
pub const k_comic_kind_cbz = types.k_comic_kind_cbz;
pub const k_comic_kind_cbr = types.k_comic_kind_cbr;
pub const k_comic_kind_cbt = types.k_comic_kind_cbt;
pub const k_comic_tiles_decoded_bpp = types.k_comic_tiles_decoded_bpp;

pub const k_ra8_rar_ver_none = types.k_ra8_rar_ver_none;
pub const k_ra8_rar_ver_4 = types.k_ra8_rar_ver_4;
pub const k_ra8_rar_ver_5 = types.k_ra8_rar_ver_5;
pub const k_ra8_rar_method_store = types.k_ra8_rar_method_store;
pub const k_ra8_rar_method_compressed = types.k_ra8_rar_method_compressed;
pub const k_ra8_rar5_huff_total = types.k_ra8_rar5_huff_total;

pub inline fn comic_kind(c: ?*const Comic) u8 {
    return if (c) |ptr| ptr.kind else k_comic_kind_none;
}

pub inline fn comic_page_count(c: ?*const Comic) u32 {
    return if (c) |ptr| ptr.page_count else 0;
}

pub const comic_open = core.comic_open;
pub const comic_page_info = core.comic_page_info;
pub const comic_page_read = core.comic_page_read;
pub const comic_close = core.comic_close;
pub const comic_open_wrapped = wrapped.comic_open_wrapped;
pub const priv_comic_is_page_name = core.priv_comic_is_page_name;
pub const priv_comic_page_add = core.priv_comic_page_add;
pub const priv_comic_cbz_open = cbz.priv_comic_cbz_open;
pub const priv_comic_cbz_extract = cbz.priv_comic_cbz_extract;
pub const priv_comic_cbz_close = cbz.priv_comic_cbz_close;
pub const priv_comic_cbr_open = cbr.priv_comic_cbr_open;
pub const priv_comic_cbr_extract = cbr.priv_comic_cbr_extract;
pub const priv_comic_cbt_open = cbt.priv_comic_cbt_open;
pub const priv_comic_cbt_extract = cbt.priv_comic_cbt_extract;

pub const comic_tiles_footprint = tiles.comic_tiles_footprint;
pub const comic_tiles_over_budget = tiles.comic_tiles_over_budget;
pub const comic_tiles_init = tiles.comic_tiles_init;
pub const comic_tiles_import = tiles.comic_tiles_import;
pub const comic_tiles_info = tiles.comic_tiles_info;
pub const comic_tiles_tile = tiles.comic_tiles_tile;
pub const comic_tiles_release = tiles.comic_tiles_release;

pub const fw_rar_open = rar.fw_rar_open;
pub const fw_rar_next = rar.fw_rar_next;
pub const fw_rar_extract_stored = rar.fw_rar_extract_stored;
pub const fw_rar_extract = rar.fw_rar_extract;
pub const fw_rar5_decompress = rar5.fw_rar5_decompress;
pub const priv_rar5_get = rar5_tables.priv_rar5_get;
pub const priv_rar5_decode_num = rar5_tables.priv_rar5_decode_num;
pub const priv_rar5_read_block_header = rar5_tables.priv_rar5_read_block_header;
pub const priv_rar5_read_tables = rar5_tables.priv_rar5_read_tables;
pub const priv_rar5_copy_match = rar5.priv_rar5_copy_match;
pub const priv_rar5_filter_delta = rar5.priv_rar5_filter_delta;
pub const priv_rar5_fill_zeros = rar5_tables.priv_rar5_fill_zeros;
pub const priv_rar5_apply_run = rar5_tables.priv_rar5_apply_run;

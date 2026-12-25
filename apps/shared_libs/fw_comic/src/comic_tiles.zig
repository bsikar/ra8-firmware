//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tile an oversized comic page: encoded bytes -> JOF atlas -> tile cache.
//! Pure-Zig implementation.

const std = @import("std");
const t = @import("comic_types");

const s_tag: [:0]const u8 = "comic_tiles";

const k_comic_tiles_formats: u32 =
    t.k_ra8_imgdec_format_jpeg | t.k_ra8_imgdec_format_png | t.k_ra8_imgdec_format_webp;

comptime {
    if (t.k_ra8_imgdec_dim_max > std.math.maxInt(u16)) {
        @compileError("imgdec dimension cap must fit u16 page geometry");
    }
}

const ComicTilesPull = struct {
    d: [*]const u8,
    n: usize,
    off: usize = 0,
};

fn internalPageGeometry(enc: [*]const u8, len: usize, out_w: *u16, out_h: *u16) t.ra8_err_t {
    const n: u32 = if (len > std.math.maxInt(u32)) std.math.maxInt(u32) else @intCast(len);
    var geom: t.Ra8ImgdecGeom = std.mem.zeroes(t.Ra8ImgdecGeom);
    const rc = t.fw_imgdec_dims(enc, n, &geom);
    if (rc == t.k_ra8_err_not_found) return t.k_ra8_err_not_supported;
    if (rc != t.k_ra8_ok) return rc;
    if ((geom.format & k_comic_tiles_formats) == 0) return t.k_ra8_err_not_supported;
    if (geom.width_px > std.math.maxInt(u16) or geom.height_px > std.math.maxInt(u16)) {
        return t.k_ra8_err_invalid_size;
    }
    out_w.* = @intCast(geom.width_px);
    out_h.* = @intCast(geom.height_px);
    return t.k_ra8_ok;
}

fn internalMemPull(
    ctx: ?*anyopaque,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) t.ra8_err_t {
    const p: *ComicTilesPull = @ptrCast(@alignCast(ctx orelse return t.k_ra8_err_null_ptr));
    const dst = buf orelse return t.k_ra8_err_null_ptr;
    const out_got = got orelse return t.k_ra8_err_null_ptr;
    const remain = p.n - p.off;
    const k = @min(cap, remain);
    if (k > 0) {
        @memcpy(dst[0..k], p.d[p.off..][0..k]);
    }
    p.off += k;
    out_got.* = k;
    return t.k_ra8_ok;
}

fn internalTileDecode(
    ctx: ?*anyopaque,
    key: ?*const t.Ra8TileKey,
    cell: ?[*]u8,
    cell_bytes: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) t.ra8_err_t {
    const r: *t.ComicTileReader = @ptrCast(@alignCast(ctx orelse return t.k_ra8_err_null_ptr));
    const k = key orelse return t.k_ra8_err_null_ptr;
    const err = t.jof_read_tile(
        t.jof_memstore_pread,
        &r.store,
        &r.info,
        k.tile_x,
        k.tile_y,
        r.scratch,
        r.scratch_cap,
        cell,
        cell_bytes,
        out_w,
        out_h,
    );
    if (err == t.k_ra8_err_invalid_size) return t.k_ra8_err_no_mem;
    return err;
}

pub fn comic_tiles_footprint(
    enc: ?[*]const u8,
    len: usize,
    out_w: ?*u16,
    out_h: ?*u16,
    out_decoded_bytes: ?*u64,
) callconv(.c) t.ra8_err_t {
    const src = enc orelse {
        t.logError(s_tag, "footprint: null enc");
        return t.k_ra8_err_null_ptr;
    };
    const w_ptr = out_w orelse {
        t.logError(s_tag, "footprint: null out_w");
        return t.k_ra8_err_null_ptr;
    };
    const h_ptr = out_h orelse {
        t.logError(s_tag, "footprint: null out_h");
        return t.k_ra8_err_null_ptr;
    };
    const dec_ptr = out_decoded_bytes orelse {
        t.logError(s_tag, "footprint: null out_decoded_bytes");
        return t.k_ra8_err_null_ptr;
    };
    if (len == 0) return t.k_ra8_err_invalid_size;
    var w: u16 = 0;
    var h: u16 = 0;
    const err = internalPageGeometry(src, len, &w, &h);
    if (err != t.k_ra8_ok) return err;
    w_ptr.* = w;
    h_ptr.* = h;
    dec_ptr.* = @as(u64, w) * @as(u64, h) * t.k_comic_tiles_decoded_bpp;
    return t.k_ra8_ok;
}

pub fn comic_tiles_over_budget(decoded_bytes: u64, budget_bytes: u64) callconv(.c) bool {
    return (budget_bytes != 0) and (decoded_bytes > budget_bytes);
}

pub fn comic_tiles_init(
    r: ?*t.ComicTileReader,
    storage: ?*const t.Ra8TileCacheCfg,
    scratch: ?[*]u8,
    scratch_cap: u32,
) callconv(.c) t.ra8_err_t {
    const reader = r orelse {
        t.logError(s_tag, "init: null r");
        return t.k_ra8_err_null_ptr;
    };
    const stg = storage orelse {
        t.logError(s_tag, "init: null storage");
        return t.k_ra8_err_null_ptr;
    };
    const raw: [*]u8 = @ptrCast(reader);
    @memset(raw[0..@sizeOf(t.ComicTileReader)], 0);
    reader.scratch = scratch;
    reader.scratch_cap = if (scratch != null) scratch_cap else 0;
    var cfg = stg.*;
    cfg.decode = internalTileDecode;
    cfg.decode_ctx = reader;
    return t.fw_tile_cache_init(&reader.cache, &cfg);
}

fn internalImportArgsOk(
    r: ?*const t.ComicTileReader,
    enc: ?[*]const u8,
    cfg: ?*const t.ComicTilesImportCfg,
) ?struct { *t.ComicTileReader, [*]const u8, *const t.ComicTilesImportCfg } {
    const reader = r orelse {
        t.logError(s_tag, "import: null r");
        return null;
    };
    const src = enc orelse {
        t.logError(s_tag, "import: null enc");
        return null;
    };
    const c = cfg orelse {
        t.logError(s_tag, "import: null cfg");
        return null;
    };
    if (c.work == null) {
        t.logError(s_tag, "import: null work");
        return null;
    }
    if (c.atlas == null) {
        t.logError(s_tag, "import: null atlas");
        return null;
    }
    return .{ @constCast(reader), src, c };
}

fn internalTranscode(
    r: *t.ComicTileReader,
    enc: [*]const u8,
    enc_len: usize,
    cfg: *const t.ComicTilesImportCfg,
) t.ra8_err_t {
    r.store = .{
        .buf = cfg.atlas,
        .cap = cfg.atlas_cap,
        .len = 0,
    };
    var pull: ComicTilesPull = .{
        .d = enc,
        .n = enc_len,
        .off = 0,
    };
    const pcfg: t.JofProduceCfg = .{
        .pull = internalMemPull,
        .pull_ctx = &pull,
        .sink = t.jof_memstore_sink,
        .sink_ctx = &r.store,
        .tile_w = cfg.tile_w,
        .tile_h = cfg.tile_h,
        .codec = cfg.codec,
        .max_width = cfg.max_width,
        .max_height = cfg.max_height,
        .work = cfg.work,
        .work_cap = cfg.work_cap,
        .webp_work = cfg.webp_work,
        .webp_work_cap = cfg.webp_work_cap,
    };
    var produced: t.JofInfo = std.mem.zeroes(t.JofInfo);
    const perr = t.jof_produce(&pcfg, &produced);
    if (perr != t.k_ra8_ok) return perr;
    return t.jof_parse(t.jof_memstore_pread, &r.store, @intCast(r.store.len), &r.info);
}

pub fn comic_tiles_import(
    r: ?*t.ComicTileReader,
    enc: ?[*]const u8,
    enc_len: usize,
    cfg: ?*const t.ComicTilesImportCfg,
) callconv(.c) t.ra8_err_t {
    const args = internalImportArgsOk(r, enc, cfg) orelse return t.k_ra8_err_null_ptr;
    const reader = args[0];
    const src = args[1];
    const c = args[2];
    if (enc_len == 0) return t.k_ra8_err_invalid_size;
    reader.bound = false;
    const err = internalTranscode(reader, src, enc_len, c);
    if (err != t.k_ra8_ok) return err;
    reader.epoch +%= 1;
    reader.bound = true;
    return t.k_ra8_ok;
}

pub fn comic_tiles_info(
    r: ?*const t.ComicTileReader,
    out_info: ?*t.JofInfo,
) callconv(.c) t.ra8_err_t {
    const reader = r orelse {
        t.logError(s_tag, "info: null r");
        return t.k_ra8_err_null_ptr;
    };
    const info_ptr = out_info orelse {
        t.logError(s_tag, "info: null out_info");
        return t.k_ra8_err_null_ptr;
    };
    if (!reader.bound) return t.k_ra8_err_invalid_state;
    info_ptr.* = reader.info;
    return t.k_ra8_ok;
}

pub fn comic_tiles_tile(
    r: ?*t.ComicTileReader,
    tile_x: u16,
    tile_y: u16,
    out_tile: ?*t.Ra8Tile,
) callconv(.c) t.ra8_err_t {
    const reader = r orelse {
        t.logError(s_tag, "tile: null r");
        return t.k_ra8_err_null_ptr;
    };
    const tile_ptr = out_tile orelse {
        t.logError(s_tag, "tile: null out_tile");
        return t.k_ra8_err_null_ptr;
    };
    if (!reader.bound) return t.k_ra8_err_invalid_state;
    if (tile_x >= reader.info.tile_cols) return t.k_ra8_err_out_of_range;
    if (tile_y >= reader.info.tile_rows) return t.k_ra8_err_out_of_range;
    const key: t.Ra8TileKey = .{
        .image_id = reader.epoch,
        .tile_x = tile_x,
        .tile_y = tile_y,
        .zoom = 0,
        .reserved = 0,
    };
    return t.fw_tile_cache_get(&reader.cache, &key, tile_ptr);
}

pub fn comic_tiles_release(
    r: ?*t.ComicTileReader,
    pixels: ?[*]const u8,
) callconv(.c) t.ra8_err_t {
    const reader = r orelse {
        t.logError(s_tag, "release: null r");
        return t.k_ra8_err_null_ptr;
    };
    const px = pixels orelse {
        t.logError(s_tag, "release: null pixels");
        return t.k_ra8_err_null_ptr;
    };
    return t.fw_tile_cache_put(&reader.cache, px);
}

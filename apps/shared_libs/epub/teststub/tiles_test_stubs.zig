//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Test-only stand-ins for the extern surface of `src/epub_img_tiles_abi.zig`
//! (RA8FW-1194): entry-cursor trio, `epub_get_resource`, `jof_parse`,
//! `jof_read_tile`, and the tile-cache quartet.

const std = @import("std");

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_invalid_size: ra8_err_t = 0x105;
const k_ra8_err_not_found: ra8_err_t = 0x106;

const jof_pread_fn = ?*const fn (?*anyopaque, u64, ?[*]u8, usize, ?*usize) callconv(.c) ra8_err_t;

const jof_info_t = extern struct {
    width: u16,
    height: u16,
    tile_w: u16,
    tile_h: u16,
    tile_cols: u16,
    tile_rows: u16,
    bpp: u8,
    codec: u8,
    tile_count: u32,
    index_off: u32,
    total_size: u32,
};

const ra8_tile_key_t = extern struct {
    image_id: u32,
    tile_x: u16,
    tile_y: u16,
    zoom: u16,
    reserved: u16,
};

const ra8_tile_t = extern struct {
    pixels: ?[*]const u8,
    width: u16,
    height: u16,
};

const ra8_tile_decode_fn = *const fn (?*anyopaque, ?*const ra8_tile_key_t, ?[*]u8, u32, ?*u16, ?*u16) callconv(.c) ra8_err_t;

const ra8_tile_cache_cfg_t = extern struct {
    cell_mem: ?[*]u8,
    cell_bytes: u32,
    cell_count: u32,
    meta: ?*anyopaque,
    keys: ?*anyopaque,
    dims: ?*anyopaque,
    buckets: ?[*]i32,
    bucket_count: u32,
    decode: ra8_tile_decode_fn,
    decode_ctx: ?*anyopaque,
};

const ra8_tile_cache_t = extern struct {
    cfg: ra8_tile_cache_cfg_t,
    pb_head: i32,
    pb_tail: i32,
    pt_head: i32,
    pt_tail: i32,
    protected_count: u32,
    protected_cap: u32,
    hits: u32,
    misses: u32,
    evictions: u32,
};

const s_atlas: [64]u8 = @splat(0);
const s_payload = [4]u8{ 0xDE, 0xAD, 0xBE, 0xEF };
var s_forced_tile_err: ra8_err_t = 0;
var s_cfg: ra8_tile_cache_cfg_t = undefined;

fn hasSubstring(hay: [*:0]const u8, needle: []const u8) bool {
    var i: usize = 0;
    while (hay[i] != 0) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len and hay[i + j] == needle[j]) : (j += 1) {}
        if (j == needle.len) return true;
    }
    return false;
}

export fn epub_entry_open(book: ?*anyopaque, path: ?[*:0]const u8, out_reader: ?*anyopaque, out_size: ?*u64) callconv(.c) ra8_err_t {
    _ = book;
    _ = out_reader;
    if (hasSubstring(path.?, "missing")) {
        return k_ra8_err_not_found;
    }
    out_size.?.* = 64;
    return k_ra8_ok;
}

export fn epub_entry_close(reader: ?*anyopaque) callconv(.c) ra8_err_t {
    _ = reader;
    return k_ra8_ok;
}

export fn epub_entry_pread(book: ?*anyopaque, path: ?[*:0]const u8, offset: u64, buf: ?[*]u8, len: usize, got: ?*usize) callconv(.c) ra8_err_t {
    _ = book;
    _ = path;
    if (offset >= s_atlas.len) {
        got.?.* = 0;
        return k_ra8_ok;
    }
    const off: usize = @intCast(offset);
    const avail = s_atlas.len - off;
    const n = @min(len, avail);
    if (n > 0) @memcpy(buf.?[0..n], s_atlas[off .. off + n]);
    got.?.* = n;
    return k_ra8_ok;
}

export fn epub_get_resource(book: ?*anyopaque, path: ?[*:0]const u8, out_buf: ?[*]u8, max_len: usize, got_len: ?*usize) callconv(.c) ra8_err_t {
    _ = book;
    _ = path;
    const n = @min(max_len, s_payload.len);
    if (n > 0) @memcpy(out_buf.?[0..n], s_payload[0..n]);
    got_len.?.* = n;
    return k_ra8_ok;
}

export fn jof_parse(pread: jof_pread_fn, pread_ctx: ?*anyopaque, total_size: u64, out_info: ?*jof_info_t) callconv(.c) ra8_err_t {
    _ = pread;
    _ = pread_ctx;
    _ = total_size;
    const info = out_info.?;
    info.* = .{
        .width = 128,
        .height = 128,
        .tile_w = 64,
        .tile_h = 64,
        .tile_cols = 2,
        .tile_rows = 2,
        .bpp = 4,
        .codec = 0,
        .tile_count = 4,
        .index_off = 0,
        .total_size = 64,
    };
    return k_ra8_ok;
}

export fn tiles_teststub_set_tile_err(code: u16) callconv(.c) void {
    s_forced_tile_err = code;
}

export fn jof_read_tile(
    pread: jof_pread_fn,
    pread_ctx: ?*anyopaque,
    info: ?*const jof_info_t,
    tile_x: u16,
    tile_y: u16,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_px: ?[*]u8,
    out_cap: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) ra8_err_t {
    _ = pread;
    _ = pread_ctx;
    _ = info;
    _ = tile_x;
    _ = tile_y;
    _ = scratch;
    _ = scratch_cap;
    if (s_forced_tile_err != 0) {
        return s_forced_tile_err;
    }
    const n: usize = @min(@as(usize, out_cap), 4096);
    if (n > 0) @memset(out_px.?[0..n], 0xA5);
    out_w.?.* = 64;
    out_h.?.* = 64;
    return k_ra8_ok;
}

export fn ra8_tile_cache_init(tc: ?*ra8_tile_cache_t, cfg: ?*const ra8_tile_cache_cfg_t) callconv(.c) ra8_err_t {
    const c = cfg.?;
    if (c.cell_bytes == 0 or c.cell_count == 0 or c.bucket_count == 0) {
        return k_ra8_err_invalid_size;
    }
    tc.?.* = std.mem.zeroes(ra8_tile_cache_t);
    s_cfg = c.*;
    return k_ra8_ok;
}

export fn ra8_tile_cache_get(tc: ?*ra8_tile_cache_t, key: ?*const ra8_tile_key_t, out_tile: ?*ra8_tile_t) callconv(.c) ra8_err_t {
    _ = tc;
    var w: u16 = 0;
    var h: u16 = 0;
    const err = s_cfg.decode(s_cfg.decode_ctx, key, s_cfg.cell_mem, s_cfg.cell_bytes, &w, &h);
    if (err != k_ra8_ok) return err;
    out_tile.?.* = .{
        .pixels = s_cfg.cell_mem,
        .width = w,
        .height = h,
    };
    return k_ra8_ok;
}

export fn ra8_tile_cache_put(tc: ?*ra8_tile_cache_t, pixels: ?[*]const u8) callconv(.c) ra8_err_t {
    _ = tc;
    _ = pixels;
    return k_ra8_ok;
}

export fn ra8_tile_cache_prefetch_pan(tc: ?*ra8_tile_cache_t, req: ?*const anyopaque, out_warmed: ?*u16) callconv(.c) ra8_err_t {
    _ = tc;
    _ = req;
    out_warmed.?.* = 1;
    return k_ra8_ok;
}

export fn tiles_teststub_ext_pread(ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: usize, got: ?*usize) callconv(.c) ra8_err_t {
    _ = ctx;
    return epub_entry_pread(null, "stub", offset, buf, len, got);
}

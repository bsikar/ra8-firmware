//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Test-only stand-ins for the RA8FW-1193 img-import TU's externs: entry
//! cursor quartet, tile-binder registration pair, and `jof_produce`.

const std = @import("std");

const ra8_err_t = u16;
const jof_sink_fn = ?*const fn (?*anyopaque, ?[*]const u8, usize) callconv(.c) u16;
const jof_pread_fn = ?*const fn (?*anyopaque, u64, ?[*]u8, usize, ?*usize) callconv(.c) u16;
const jof_pull_fn = ?*const fn (?*anyopaque, ?[*]u8, usize, ?*usize) callconv(.c) u16;

const epub_entry_reader_t = extern struct {
    iter: ?*anyopaque,
    book: ?*anyopaque,
    total: u64,
    consumed: u64,
    done: u8,
    reserved: [7]u8,
};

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

const jof_produce_cfg_t = extern struct {
    pull: jof_pull_fn,
    pull_ctx: ?*anyopaque,
    sink: jof_sink_fn,
    sink_ctx: ?*anyopaque,
    tile_w: u16,
    tile_h: u16,
    codec: u8,
    max_width: u16,
    max_height: u16,
    work: ?[*]u8,
    work_cap: usize,
    webp_work: ?[*]u8,
    webp_work_cap: usize,
};

export var teststub_open_calls: c_int = 0;
export var teststub_read_calls: c_int = 0;
export var teststub_close_calls: c_int = 0;
export var teststub_pread_calls: c_int = 0;
export var teststub_add_calls: c_int = 0;
export var teststub_add_ext_calls: c_int = 0;
export var teststub_produce_calls: c_int = 0;
export var teststub_open_result: u16 = 0;
export var teststub_close_result: u16 = 0;
export var teststub_pread_result: u16 = 0;
export var teststub_add_result: u16 = 0;
export var teststub_add_ext_result: u16 = 0;
export var teststub_produce_result: u16 = 0;
export var teststub_entry_size: u64 = 0;
export var teststub_read_remaining: usize = 0;
export var teststub_read_fill: u8 = 0xA5;
export var teststub_read_cap_seen: usize = 0;
export var teststub_produced_total: u32 = 0;
export var teststub_add_image_id: u32 = 0;
export var teststub_add_path: [256]u8 = @splat(0);
export var teststub_add_ext_total: u64 = 0;
export var teststub_add_ext_image_id: u32 = 0;
export var teststub_add_ext_pread_seen: c_int = 0;
export var teststub_add_ext_ctx_seen: c_int = 0;
export var teststub_pcfg_tile_w: u16 = 0;
export var teststub_pcfg_tile_h: u16 = 0;
export var teststub_pcfg_codec: u8 = 0;
export var teststub_pcfg_max_w: u16 = 0;
export var teststub_pcfg_max_h: u16 = 0;
export var teststub_pcfg_work_cap: usize = 0;
export var teststub_pcfg_webp_cap: usize = 0;
export var teststub_pcfg_work_seen: c_int = 0;
export var teststub_pcfg_webp_seen: c_int = 0;
export var teststub_pcfg_sink_seen: c_int = 0;
export var teststub_pcfg_sink_ctx_seen: c_int = 0;
export var teststub_pcfg_pull_ctx_seen: c_int = 0;
export var teststub_pcfg_pull_seen: c_int = 0;
export var teststub_pread_buf: [4]u8 = @splat(0);
export var teststub_pread_len: usize = 0;

export fn teststub_reset() callconv(.c) void {
    teststub_open_calls = 0;
    teststub_read_calls = 0;
    teststub_close_calls = 0;
    teststub_pread_calls = 0;
    teststub_add_calls = 0;
    teststub_add_ext_calls = 0;
    teststub_produce_calls = 0;
    teststub_open_result = 0;
    teststub_close_result = 0;
    teststub_pread_result = 0;
    teststub_add_result = 0;
    teststub_add_ext_result = 0;
    teststub_produce_result = 0;
    teststub_entry_size = 0;
    teststub_read_remaining = 0;
    teststub_read_fill = 0xA5;
    teststub_read_cap_seen = 0;
    teststub_produced_total = 0;
    teststub_add_image_id = 0;
    @memset(&teststub_add_path, 0);
    teststub_add_ext_total = 0;
    teststub_add_ext_image_id = 0;
    teststub_add_ext_pread_seen = 0;
    teststub_add_ext_ctx_seen = 0;
    teststub_pcfg_tile_w = 0;
    teststub_pcfg_tile_h = 0;
    teststub_pcfg_codec = 0;
    teststub_pcfg_max_w = 0;
    teststub_pcfg_max_h = 0;
    teststub_pcfg_work_cap = 0;
    teststub_pcfg_webp_cap = 0;
    teststub_pcfg_work_seen = 0;
    teststub_pcfg_webp_seen = 0;
    teststub_pcfg_sink_seen = 0;
    teststub_pcfg_sink_ctx_seen = 0;
    teststub_pcfg_pull_ctx_seen = 0;
    teststub_pcfg_pull_seen = 0;
    @memset(&teststub_pread_buf, 0);
    teststub_pread_len = 0;
}

export fn epub_entry_open(book: ?*anyopaque, path: ?[*:0]const u8, out_reader: ?*epub_entry_reader_t, out_size: ?*u64) callconv(.c) ra8_err_t {
    _ = path;
    teststub_open_calls += 1;
    const r = out_reader.?;
    r.* = std.mem.zeroes(epub_entry_reader_t);
    r.iter = @ptrFromInt(1);
    r.book = book;
    r.total = teststub_entry_size;
    if (out_size) |os| os.* = teststub_entry_size;
    return teststub_open_result;
}

export fn epub_entry_read(reader: ?*epub_entry_reader_t, buf: ?[*]u8, cap: usize, got: ?*usize) callconv(.c) ra8_err_t {
    teststub_read_calls += 1;
    teststub_read_cap_seen = cap;
    const n = @min(cap, teststub_read_remaining);
    if (buf) |b| {
        if (n > 0) @memset(b[0..n], teststub_read_fill);
    }
    teststub_read_remaining -= n;
    if (got) |g| g.* = n;
    if (teststub_read_remaining == 0) {
        if (reader) |r| r.done = 1;
    }
    return 0;
}

export fn epub_entry_close(reader: ?*epub_entry_reader_t) callconv(.c) ra8_err_t {
    teststub_close_calls += 1;
    if (reader) |r| r.iter = null;
    return teststub_close_result;
}

export fn epub_entry_pread(book: ?*anyopaque, path: ?[*:0]const u8, offset: u64, buf: ?[*]u8, len: usize, got: ?*usize) callconv(.c) ra8_err_t {
    _ = book;
    _ = path;
    _ = offset;
    teststub_pread_calls += 1;
    if (got) |g| g.* = 0;
    if (teststub_pread_result != 0) return teststub_pread_result;
    const n = @min(len, teststub_pread_len);
    if (buf) |b| {
        if (n != 0) @memcpy(b[0..n], teststub_pread_buf[0..n]);
    }
    if (got) |g| g.* = n;
    return 0;
}

export fn epub_tile_binder_add(binder: ?*anyopaque, book: ?*anyopaque, path: ?[*:0]const u8, image_id: u32) callconv(.c) ra8_err_t {
    _ = binder;
    _ = book;
    teststub_add_calls += 1;
    teststub_add_image_id = image_id;
    @memset(&teststub_add_path, 0);
    if (path) |src| {
        var j: usize = 0;
        while (src[j] != 0 and j < teststub_add_path.len - 1) : (j += 1) {
            teststub_add_path[j] = src[j];
        }
    }
    return teststub_add_result;
}

export fn epub_tile_binder_add_ext(binder: ?*anyopaque, pread: jof_pread_fn, pread_ctx: ?*anyopaque, total_size: u64, image_id: u32) callconv(.c) ra8_err_t {
    _ = binder;
    teststub_add_ext_calls += 1;
    teststub_add_ext_total = total_size;
    teststub_add_ext_image_id = image_id;
    teststub_add_ext_pread_seen = if (pread != null) 1 else 0;
    teststub_add_ext_ctx_seen = if (pread_ctx != null) 1 else 0;
    return teststub_add_ext_result;
}

export fn jof_produce(cfg: ?*const jof_produce_cfg_t, out_info: ?*jof_info_t) callconv(.c) ra8_err_t {
    teststub_produce_calls += 1;
    if (cfg) |c| {
        teststub_pcfg_tile_w = c.tile_w;
        teststub_pcfg_tile_h = c.tile_h;
        teststub_pcfg_codec = c.codec;
        teststub_pcfg_max_w = c.max_width;
        teststub_pcfg_max_h = c.max_height;
        teststub_pcfg_work_cap = c.work_cap;
        teststub_pcfg_webp_cap = c.webp_work_cap;
        teststub_pcfg_work_seen = if (c.work != null) 1 else 0;
        teststub_pcfg_webp_seen = if (c.webp_work != null) 1 else 0;
        teststub_pcfg_sink_seen = if (c.sink != null) 1 else 0;
        teststub_pcfg_sink_ctx_seen = if (c.sink_ctx != null) 1 else 0;
        teststub_pcfg_pull_ctx_seen = if (c.pull_ctx != null) 1 else 0;
        teststub_pcfg_pull_seen = if (c.pull != null) 1 else 0;
    }
    if (out_info) |info| {
        info.* = std.mem.zeroes(jof_info_t);
        info.total_size = teststub_produced_total;
    }
    return teststub_produce_result;
}

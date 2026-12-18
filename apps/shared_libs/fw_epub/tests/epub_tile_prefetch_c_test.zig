//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pan-direction tile prefetch through the EPUB tile binder (`test_epub_tile_prefetch.c`).

const std = @import("std");
const testing = std.testing;
const c = @import("epub_test_compat");
const epub = @import("fw_epub");

const k_tp_tile: u16 = 4;
const k_tp_w: u16 = 12;
const k_tp_h: u16 = 8;

const k_tp_tile_bytes: u32 = 16;
const k_tp_tiles: u32 = 6;
const k_tp_cells: usize = 8;
const k_tp_buckets: usize = 16;
const k_tp_image_id: u32 = 7;
const k_tp_store_cap: usize = 512;

const k_tp_hdr_pad: usize = 12;
const k_tp_ftr_tail: u32 = 8;
const k_tp_bpp_gray8: u8 = 1;

var s_store: c.jof_memstore_t = std.mem.zeroes(c.jof_memstore_t);
var s_store_buf: [k_tp_store_cap]u8 = undefined;
var s_cell_mem: [k_tp_cells * k_tp_tile_bytes]u8 = undefined;
var s_keys: [k_tp_cells]c.ra8_tile_key_t = undefined;
var s_dims: [k_tp_cells]c.ra8_tile_dims_t = undefined;
var s_meta: [k_tp_cells]c.fw_keycache_cell_t = undefined;
var s_buckets: [k_tp_buckets]i32 = undefined;

fn tpPutU16(v: u16) !void {
    const b = [2]u8{ @truncate(v & 0xFF), @truncate(v >> 8) };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.jof_memstore_sink(&s_store, &b, b.len));
}

fn tpPutU32(v: u32) !void {
    const b = [4]u8{
        @truncate(v & 0xFF),
        @truncate((v >> 8) & 0xFF),
        @truncate((v >> 16) & 0xFF),
        @truncate((v >> 24) & 0xFF),
    };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.jof_memstore_sink(&s_store, &b, b.len));
}

fn tpPutBytes(p: []const u8) !void {
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.jof_memstore_sink(&s_store, p.ptr, p.len));
}

fn tpWriteHeader() !void {
    try tpPutBytes("JOF1");
    try tpPutU16(k_tp_w);
    try tpPutU16(k_tp_h);
    try tpPutU16(k_tp_tile);
    try tpPutU16(k_tp_tile);
    const bpp_codec = [2]u8{ k_tp_bpp_gray8, @intCast(c.k_jof_codec_raw) };
    try tpPutBytes(&bpp_codec);
    try tpPutU16(0);
    try tpPutU32(k_tp_tiles);
    const pad: [k_tp_hdr_pad]u8 = @splat(0);
    try tpPutBytes(&pad);
}

fn tpBuildAtlas() !void {
    s_store = .{ .buf = &s_store_buf, .cap = s_store_buf.len, .len = 0 };
    try tpWriteHeader();
    const tiles_off: u32 = @intCast(s_store.len);
    for (0..k_tp_tiles) |i| {
        const fill: u8 = @intCast(i + 1);
        var tile: [k_tp_tile_bytes]u8 = @splat(fill);
        try tpPutBytes(&tile);
    }
    const index_off: u32 = @intCast(s_store.len);
    for (0..k_tp_tiles) |i| {
        try tpPutU32(tiles_off + (@as(u32, @intCast(i)) * k_tp_tile_bytes));
        try tpPutU32(k_tp_tile_bytes);
    }
    try tpPutU32(index_off);
    try tpPutU32(k_tp_tiles);
    try tpPutU32(@as(u32, @intCast(s_store.len)) + k_tp_ftr_tail);
    try tpPutBytes("JOFE");
}

fn tpInitBinder(binder: *epub.EpubTileBinder) !void {
    const storage: c.fw_tile_cache_cfg_t = .{
        .cell_mem = &s_cell_mem,
        .cell_bytes = k_tp_tile_bytes,
        .cell_count = k_tp_cells,
        .meta = &s_meta,
        .keys = &s_keys,
        .dims = &s_dims,
        .buckets = &s_buckets,
        .bucket_count = k_tp_buckets,
        .decode = null,
        .decode_ctx = null,
    };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_tile_binder_init(binder, &storage, null, 0));
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        epub.epub_tile_binder_add_ext(binder, c.jof_memstore_pread, &s_store, s_store.len, k_tp_image_id),
    );
}

fn tpFetchOk(b: *epub.EpubTileBinder, tx: u16, ty: u16) !void {
    var t: c.ra8_tile_t = std.mem.zeroes(c.ra8_tile_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_tile_binder_get(b, k_tp_image_id, tx, ty, &t));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_tile_binder_put(b, t.pixels));
}

test "epub tile prefetch: pan warms the lead column, resident" {
    try tpBuildAtlas();
    var binder: epub.EpubTileBinder = std.mem.zeroes(epub.EpubTileBinder);
    try tpInitBinder(&binder);

    const view: c.ra8_tile_rect_t = .{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = 1 };
    var warmed: u16 = 0;
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        epub.epub_tile_binder_prefetch_pan(&binder, k_tp_image_id, &view, c.k_ra8_tile_pan_right, k_tp_cells, &warmed),
    );
    try testing.expectEqual(@as(u16, 2), warmed);

    var miss_before: u32 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_tile_cache_stats(@ptrCast(&binder.cache), null, &miss_before, null));
    try tpFetchOk(&binder, 1, 0);
    try tpFetchOk(&binder, 1, 1);
    var miss_after: u32 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_tile_cache_stats(@ptrCast(&binder.cache), null, &miss_after, null));
    try testing.expectEqual(miss_before, miss_after);

    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_not_found),
        epub.epub_tile_binder_prefetch_pan(&binder, 999, &view, c.k_ra8_tile_pan_right, 4, &warmed),
    );
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        epub.epub_tile_binder_prefetch_pan(null, k_tp_image_id, &view, c.k_ra8_tile_pan_right, 4, &warmed),
    );
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        epub.epub_tile_binder_prefetch_pan(&binder, k_tp_image_id, null, c.k_ra8_tile_pan_right, 4, &warmed),
    );
    const bad: c.ra8_tile_rect_t = .{ .tx0 = 2, .ty0 = 0, .tx1 = 1, .ty1 = 0 };
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_invalid_arg),
        epub.epub_tile_binder_prefetch_pan(&binder, k_tp_image_id, &bad, c.k_ra8_tile_pan_right, 4, &warmed),
    );
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_tile_cache.c`.

const std = @import("std");
const c = @import("graphics_api");

const k_t_image_id: u32 = 0x42;
const k_t_tile_id: u16 = 99;

const k_t_cell_bytes: u32 = 256;
const k_t_cells: usize = 3;
const k_t_buckets: usize = 8;

const k_t_full_dim: u16 = 16;
const k_t_edge_dim: u16 = 7;
const k_t_edge_x: u16 = 9;

const k_t_grid: u16 = 4;
const k_t_pan_span: u16 = 2;
const k_t_distinct_tx: u16 = 20;

var s_cells: [k_t_cells * k_t_cell_bytes]u8 = @splat(0);
var s_keys: [k_t_cells]c.Ra8TileKey = undefined;
var s_dims: [k_t_cells]c.Ra8TileDims = undefined;
var s_meta: [k_t_cells]c.FwKeycacheCell = undefined;
var s_buckets: [k_t_buckets]i32 = @splat(0);
var s_decode_calls: u32 = 0;

fn internalHostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

fn internalTDecode(
    ctx: ?*anyopaque,
    key: ?*const c.Ra8TileKey,
    cell: ?[*]u8,
    cell_bytes: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) c.Ra8Err {
    _ = ctx;
    s_decode_calls += 1;
    @memset(cell.?[0..cell_bytes], 0);
    cell.?[0] = @truncate(key.?.*.image_id);
    cell.?[1] = @truncate(key.?.*.tile_x);
    cell.?[2] = @truncate(key.?.*.tile_y);
    cell.?[3] = @truncate(key.?.*.zoom);
    if (key.?.*.tile_x == k_t_edge_x) {
        out_w.?.* = k_t_edge_dim;
        out_h.?.* = k_t_edge_dim;
    } else {
        out_w.?.* = k_t_full_dim;
        out_h.?.* = k_t_full_dim;
    }
    return c.k_ra8_ok;
}

fn internalTDecodeFail(
    ctx: ?*anyopaque,
    key: ?*const c.Ra8TileKey,
    cell: ?[*]u8,
    cell_bytes: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) c.Ra8Err {
    _ = ctx;
    _ = key;
    _ = cell;
    _ = cell_bytes;
    _ = out_w;
    _ = out_h;
    return c.k_ra8_err_timeout;
}

fn internalTCfg() c.FwTileCacheCfg {
    s_keys = std.mem.zeroes([k_t_cells]c.Ra8TileKey);
    s_dims = std.mem.zeroes([k_t_cells]c.Ra8TileDims);
    s_meta = std.mem.zeroes([k_t_cells]c.FwKeycacheCell);
    s_buckets = @splat(0);
    return .{
        .cell_mem = &s_cells,
        .cell_bytes = k_t_cell_bytes,
        .cell_count = k_t_cells,
        .meta = &s_meta,
        .keys = &s_keys,
        .dims = &s_dims,
        .buckets = &s_buckets,
        .bucket_count = k_t_buckets,
        .decode = internalTDecode,
        .decode_ctx = null,
    };
}

fn internalTKey(image: u32, tx: u16, ty: u16, zoom: u16) c.Ra8TileKey {
    return .{
        .image_id = image,
        .tile_x = tx,
        .tile_y = ty,
        .zoom = zoom,
    };
}

fn internalTReq(v: c.Ra8TileRect, dir: c.Ra8TilePanDir, max_tiles: u16) c.Ra8TilePrefetchReq {
    return .{
        .image_id = k_t_image_id,
        .view = v,
        .tile_cols = k_t_grid,
        .tile_rows = k_t_grid,
        .zoom = 0,
        .max_tiles = max_tiles,
        .dir = dir,
    };
}

fn internalTPan(tc: *c.FwTileCache, v: c.Ra8TileRect, dir: c.Ra8TilePanDir, maxt: u16) !u16 {
    const req = internalTReq(v, dir, maxt);
    var warmed: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_prefetch_pan(tc, &req, &warmed));
    return warmed;
}

test "tile decode-on-miss + hit" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    s_decode_calls = 0;
    var tc: c.FwTileCache = .{};
    const cfg = internalTCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));

    const k = internalTKey(k_t_image_id, 1, 2, 0);
    var t: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k, &t));
    try std.testing.expectEqual(k_t_full_dim, t.width);
    try std.testing.expectEqual(k_t_full_dim, t.height);
    try std.testing.expectEqual(@as(u8, 0x42), t.pixels.?[0]);
    try std.testing.expectEqual(@as(u8, 1), t.pixels.?[1]);
    try std.testing.expectEqual(@as(u32, 1), s_decode_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t.pixels));

    var t2: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k, &t2));
    try std.testing.expect(t2.pixels == t.pixels);
    try std.testing.expectEqual(@as(u32, 1), s_decode_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t2.pixels));

    const ke = internalTKey(k_t_image_id, k_t_edge_x, 0, 0);
    var te: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &ke, &te));
    try std.testing.expectEqual(k_t_edge_dim, te.width);
    try std.testing.expectEqual(k_t_edge_dim, te.height);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, te.pixels));

    var hits: u32 = 0;
    var miss: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_stats(&tc, &hits, &miss, null));
    try std.testing.expectEqual(@as(u32, 1), hits);
    try std.testing.expectEqual(@as(u32, 2), miss);
}

test "tile LRU eviction" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    s_decode_calls = 0;
    var tc: c.FwTileCache = .{};
    const cfg = internalTCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));

    for (0..6) |i| {
        const k = internalTKey(1, @intCast(i), 0, 0);
        var t: c.Ra8Tile = .{};
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k, &t));
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t.pixels));
    }
    var ev: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_stats(&tc, null, null, &ev));
    try std.testing.expectEqual(@as(u32, 3), ev);

    const before = s_decode_calls;
    const k0 = internalTKey(1, 0, 0, 0);
    var t0: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k0, &t0));
    try std.testing.expectEqual(before + 1, s_decode_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t0.pixels));
}

test "tile pin protection" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var tc: c.FwTileCache = .{};
    const cfg = internalTCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));

    var pins: [k_t_cells]?[*]const u8 = @splat(null);
    for (0..k_t_cells) |i| {
        const k = internalTKey(2, @intCast(i), 1, 0);
        var t: c.Ra8Tile = .{};
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k, &t));
        pins[i] = t.pixels;
    }
    const kn = internalTKey(2, k_t_tile_id, 1, 0);
    var tn: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.fw_tile_cache_get(&tc, &kn, &tn));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, pins[0]));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &kn, &tn));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, tn.pixels));
    for (1..k_t_cells) |i| {
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, pins[i]));
    }
}

test "tile decode failure leaves cell cold" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var tc: c.FwTileCache = .{};
    var cfg = internalTCfg();
    cfg.decode = internalTDecodeFail;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));

    const k = internalTKey(3, 0, 0, 0);
    var t: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_err_timeout, c.fw_tile_cache_get(&tc, &k, &t));

    var miss: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_stats(&tc, null, &miss, null));
    try std.testing.expectEqual(@as(u32, 1), miss);
}

test "tile validation" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var tc: c.FwTileCache = .{};
    const cfg = internalTCfg();
    const k = internalTKey(1, 0, 0, 0);
    var t: c.Ra8Tile = .{};

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_init(null, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_init(&tc, null));

    var bad = internalTCfg();
    bad.decode = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_init(&tc, &bad));

    bad = internalTCfg();
    bad.cell_count = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_tile_cache_init(&tc, &bad));

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_get(null, &k, &t));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_get(&tc, null, &t));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_get(&tc, &k, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_put(&tc, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_tile_cache_put(&tc, @ptrCast(&s_cells[1])));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k, &t));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t.pixels));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_tile_cache_put(&tc, t.pixels));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_stats(null, null, null, null));
}

test "tile prefetch warms resident + unpinned" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    s_decode_calls = 0;
    var tc: c.FwTileCache = .{};
    const cfg = internalTCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));

    const k = internalTKey(k_t_image_id, 1, 2, 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_prefetch(&tc, &k));
    try std.testing.expectEqual(@as(u32, 1), s_decode_calls);

    var t: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k, &t));
    try std.testing.expectEqual(@as(u32, 1), s_decode_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t.pixels));

    for (0..k_t_cells) |i| {
        const kf = internalTKey(k_t_image_id, k_t_distinct_tx + @as(u16, @intCast(i)), 0, 0);
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_prefetch(&tc, &kf));
    }
    const before = s_decode_calls;
    var t2: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k, &t2));
    try std.testing.expectEqual(before + 1, s_decode_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t2.pixels));
}

test "tile pan prefetch warms the lead column, resident" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    s_decode_calls = 0;
    var tc: c.FwTileCache = .{};
    const cfg = internalTCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));

    const v: c.Ra8TileRect = .{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = 1 };
    const req = internalTReq(v, c.k_ra8_tile_pan_right, k_t_pan_span);
    var warmed: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_prefetch_pan(&tc, &req, &warmed));
    try std.testing.expectEqual(@as(u16, 2), warmed);
    try std.testing.expectEqual(@as(u32, 2), s_decode_calls);

    const k10 = internalTKey(k_t_image_id, 1, 0, 0);
    const k11 = internalTKey(k_t_image_id, 1, 1, 0);
    var t: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k10, &t));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t.pixels));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k11, &t));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t.pixels));
    try std.testing.expectEqual(@as(u32, 2), s_decode_calls);

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_prefetch_pan(&tc, &req, null));
}

test "tile pan prefetch: each direction, edges, none, budget" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var tc: c.FwTileCache = .{};
    const cfg = internalTCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));

    const col: c.Ra8TileRect = .{ .tx0 = 1, .ty0 = 1, .tx1 = 1, .ty1 = 2 };
    const row: c.Ra8TileRect = .{ .tx0 = 1, .ty0 = 1, .tx1 = 2, .ty1 = 1 };
    try std.testing.expectEqual(@as(u16, 2), try internalTPan(&tc, col, c.k_ra8_tile_pan_right, k_t_pan_span));
    try std.testing.expectEqual(@as(u16, 2), try internalTPan(&tc, col, c.k_ra8_tile_pan_left, k_t_pan_span));
    try std.testing.expectEqual(@as(u16, 2), try internalTPan(&tc, row, c.k_ra8_tile_pan_down, k_t_pan_span));
    try std.testing.expectEqual(@as(u16, 2), try internalTPan(&tc, row, c.k_ra8_tile_pan_up, k_t_pan_span));

    const e_r: c.Ra8TileRect = .{ .tx0 = 3, .ty0 = 0, .tx1 = 3, .ty1 = 1 };
    const e_l: c.Ra8TileRect = .{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = 1 };
    const e_d: c.Ra8TileRect = .{ .tx0 = 0, .ty0 = 3, .tx1 = 1, .ty1 = 3 };
    const e_u: c.Ra8TileRect = .{ .tx0 = 0, .ty0 = 0, .tx1 = 1, .ty1 = 0 };
    try std.testing.expectEqual(@as(u16, 0), try internalTPan(&tc, e_r, c.k_ra8_tile_pan_right, k_t_pan_span));
    try std.testing.expectEqual(@as(u16, 0), try internalTPan(&tc, e_l, c.k_ra8_tile_pan_left, k_t_pan_span));
    try std.testing.expectEqual(@as(u16, 0), try internalTPan(&tc, e_d, c.k_ra8_tile_pan_down, k_t_pan_span));
    try std.testing.expectEqual(@as(u16, 0), try internalTPan(&tc, e_u, c.k_ra8_tile_pan_up, k_t_pan_span));
    try std.testing.expectEqual(@as(u16, 0), try internalTPan(&tc, col, c.k_ra8_tile_pan_none, k_t_pan_span));
    try std.testing.expectEqual(@as(u16, 1), try internalTPan(&tc, col, c.k_ra8_tile_pan_right, 1));
}

test "tile pan prefetch is best-effort on a full cache" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var tc: c.FwTileCache = .{};
    const cfg = internalTCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));

    var pins: [k_t_cells]?[*]const u8 = @splat(null);
    for (0..k_t_cells) |i| {
        const kp = internalTKey(k_t_image_id, @intCast(i), 3, 0);
        var tp: c.Ra8Tile = .{};
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &kp, &tp));
        pins[i] = tp.pixels;
    }
    const v: c.Ra8TileRect = .{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = 1 };
    const warmed = try internalTPan(&tc, v, c.k_ra8_tile_pan_right, k_t_pan_span);
    try std.testing.expectEqual(@as(u16, 0), warmed);
    for (0..k_t_cells) |i| {
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, pins[i]));
    }
}

test "tile prefetch validation + capacity" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var tc: c.FwTileCache = .{};
    const cfg = internalTCfg();
    const k = internalTKey(k_t_image_id, 1, 1, 0);
    const v: c.Ra8TileRect = .{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = 1 };
    const req = internalTReq(v, c.k_ra8_tile_pan_right, k_t_pan_span);
    var w: u16 = 0;

    try std.testing.expectEqual(@as(u32, 0), c.fw_tile_cache_capacity(null));
    try std.testing.expectEqual(@as(u32, 0), c.fw_tile_cache_capacity(&tc));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));
    try std.testing.expectEqual(@as(u32, k_t_cells), c.fw_tile_cache_capacity(&tc));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_prefetch(null, &k));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_prefetch(&tc, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_prefetch_pan(null, &req, &w));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_prefetch_pan(&tc, null, &w));

    var bad = req;
    bad.view = .{ .tx0 = 2, .ty0 = 0, .tx1 = 1, .ty1 = 1 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_tile_cache_prefetch_pan(&tc, &bad, &w));

    bad.view = .{ .tx0 = 0, .ty0 = 2, .tx1 = 1, .ty1 = 1 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_tile_cache_prefetch_pan(&tc, &bad, &w));

    bad.view = .{ .tx0 = 0, .ty0 = 0, .tx1 = k_t_grid, .ty1 = 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_tile_cache_prefetch_pan(&tc, &bad, &w));

    bad.view = .{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = k_t_grid };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_tile_cache_prefetch_pan(&tc, &bad, &w));
}

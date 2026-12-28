// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_tile_cache`.

const std = @import("std");
const c = @import("graphics_api");

const t_image_id: u32 = 0x42;
const t_tile_id: u16 = 99;

const t_cell_bytes: u32 = 256;
const t_cells: usize = 3;
const t_buckets: usize = 8;

const t_full_dim: u16 = 16;
const t_edge_dim: u16 = 7;
const t_edge_x: u16 = 9;

const t_grid: u16 = 4;
const t_pan_span: u16 = 2;
const t_distinct_tx: u16 = 20;

var cells: [t_cells * t_cell_bytes]u8 = @splat(0);
var state_keys: [t_cells]c.Ra8TileKey = undefined;
var state_dims: [t_cells]c.Ra8TileDims = undefined;
var state_meta: [t_cells]c.FwKeycacheCell = undefined;
var state_buckets: [t_buckets]i32 = @splat(0);
var decode_calls: u32 = 0;

fn hostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

fn tDecode(
    ctx: ?*anyopaque,
    key: ?*const c.Ra8TileKey,
    cell: ?[*]u8,
    cell_bytes: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) c.Ra8Err {
    _ = ctx;
    decode_calls += 1;
    @memset(cell.?[0..cell_bytes], 0);
    cell.?[0] = @truncate(key.?.*.image_id);
    cell.?[1] = @truncate(key.?.*.tile_x);
    cell.?[2] = @truncate(key.?.*.tile_y);
    cell.?[3] = @truncate(key.?.*.zoom);
    if (key.?.*.tile_x == t_edge_x) {
        out_w.?.* = t_edge_dim;
        out_h.?.* = t_edge_dim;
    } else {
        out_w.?.* = t_full_dim;
        out_h.?.* = t_full_dim;
    }
    return c.k_ra8_ok;
}

fn tDecodeFail(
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

fn tCfg() c.FwTileCacheCfg {
    state_keys = @splat(.{});
    state_dims = @splat(.{});
    state_meta = @splat(.{});
    state_buckets = @splat(0);
    return .{
        .cell_mem = &cells,
        .cell_bytes = t_cell_bytes,
        .cell_count = t_cells,
        .meta = &state_meta,
        .keys = &state_keys,
        .dims = &state_dims,
        .buckets = &state_buckets,
        .bucket_count = t_buckets,
        .decode = tDecode,
        .decode_ctx = null,
    };
}

fn tKey(image: u32, tx: u16, ty: u16, zoom: u16) c.Ra8TileKey {
    return .{
        .image_id = image,
        .tile_x = tx,
        .tile_y = ty,
        .zoom = zoom,
    };
}

fn tReq(v: c.Ra8TileRect, dir: c.Ra8TilePanDir, max_tiles: u16) c.Ra8TilePrefetchReq {
    return .{
        .image_id = t_image_id,
        .view = v,
        .tile_cols = t_grid,
        .tile_rows = t_grid,
        .zoom = 0,
        .max_tiles = max_tiles,
        .dir = dir,
    };
}

fn tPan(tc: *c.FwTileCache, v: c.Ra8TileRect, dir: c.Ra8TilePanDir, maxt: u16) !u16 {
    const req = tReq(v, dir, maxt);
    var warmed: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_prefetch_pan(tc, &req, &warmed));
    return warmed;
}

test "tile decode-on-miss + hit" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    decode_calls = 0;
    var tc: c.FwTileCache = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));

    const k = tKey(t_image_id, 1, 2, 0);
    var t: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k, &t));
    try std.testing.expectEqual(t_full_dim, t.width);
    try std.testing.expectEqual(t_full_dim, t.height);
    try std.testing.expectEqual(@as(u8, 0x42), t.pixels.?[0]);
    try std.testing.expectEqual(@as(u8, 1), t.pixels.?[1]);
    try std.testing.expectEqual(@as(u32, 1), decode_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t.pixels));

    var t2: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k, &t2));
    try std.testing.expect(t2.pixels == t.pixels);
    try std.testing.expectEqual(@as(u32, 1), decode_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t2.pixels));

    const ke = tKey(t_image_id, t_edge_x, 0, 0);
    var te: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &ke, &te));
    try std.testing.expectEqual(t_edge_dim, te.width);
    try std.testing.expectEqual(t_edge_dim, te.height);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, te.pixels));

    var hits: u32 = 0;
    var miss: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_stats(&tc, &hits, &miss, null));
    try std.testing.expectEqual(@as(u32, 1), hits);
    try std.testing.expectEqual(@as(u32, 2), miss);
}

test "tile LRU eviction" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    decode_calls = 0;
    var tc: c.FwTileCache = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));

    for (0..6) |i| {
        const k = tKey(1, @intCast(i), 0, 0);
        var t: c.Ra8Tile = .{};
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k, &t));
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t.pixels));
    }
    var ev: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_stats(&tc, null, null, &ev));
    try std.testing.expectEqual(@as(u32, 3), ev);

    const before = decode_calls;
    const k0 = tKey(1, 0, 0, 0);
    var t0: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k0, &t0));
    try std.testing.expectEqual(before + 1, decode_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t0.pixels));
}

test "tile pin protection" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var tc: c.FwTileCache = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));

    var pins: [t_cells]?[*]const u8 = @splat(null);
    for (0..t_cells) |i| {
        const k = tKey(2, @intCast(i), 1, 0);
        var t: c.Ra8Tile = .{};
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k, &t));
        pins[i] = t.pixels;
    }
    const kn = tKey(2, t_tile_id, 1, 0);
    var tn: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.fw_tile_cache_get(&tc, &kn, &tn));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, pins[0]));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &kn, &tn));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, tn.pixels));
    for (1..t_cells) |i| {
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, pins[i]));
    }
}

test "tile decode failure leaves cell cold" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var tc: c.FwTileCache = .{};
    var cfg = tCfg();
    cfg.decode = tDecodeFail;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));

    const k = tKey(3, 0, 0, 0);
    var t: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_err_timeout, c.fw_tile_cache_get(&tc, &k, &t));

    var miss: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_stats(&tc, null, &miss, null));
    try std.testing.expectEqual(@as(u32, 1), miss);
}

test "tile validation" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var tc: c.FwTileCache = .{};
    const cfg = tCfg();
    const k = tKey(1, 0, 0, 0);
    var t: c.Ra8Tile = .{};

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_init(null, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_init(&tc, null));

    var bad = tCfg();
    bad.decode = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_init(&tc, &bad));

    bad = tCfg();
    bad.cell_count = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_tile_cache_init(&tc, &bad));

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_get(null, &k, &t));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_get(&tc, null, &t));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_get(&tc, &k, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_put(&tc, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_tile_cache_put(&tc, @ptrCast(&cells[1])));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k, &t));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t.pixels));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_tile_cache_put(&tc, t.pixels));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_stats(null, null, null, null));
}

test "tile prefetch warms resident + unpinned" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    decode_calls = 0;
    var tc: c.FwTileCache = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));

    const k = tKey(t_image_id, 1, 2, 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_prefetch(&tc, &k));
    try std.testing.expectEqual(@as(u32, 1), decode_calls);

    var t: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k, &t));
    try std.testing.expectEqual(@as(u32, 1), decode_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t.pixels));

    for (0..t_cells) |i| {
        const kf = tKey(t_image_id, t_distinct_tx + @as(u16, @intCast(i)), 0, 0);
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_prefetch(&tc, &kf));
    }
    const before = decode_calls;
    var t2: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k, &t2));
    try std.testing.expectEqual(before + 1, decode_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t2.pixels));
}

test "tile pan prefetch warms the lead column, resident" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    decode_calls = 0;
    var tc: c.FwTileCache = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));

    const v: c.Ra8TileRect = .{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = 1 };
    const req = tReq(v, c.k_ra8_tile_pan_right, t_pan_span);
    var warmed: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_prefetch_pan(&tc, &req, &warmed));
    try std.testing.expectEqual(@as(u16, 2), warmed);
    try std.testing.expectEqual(@as(u32, 2), decode_calls);

    const k10 = tKey(t_image_id, 1, 0, 0);
    const k11 = tKey(t_image_id, 1, 1, 0);
    var t: c.Ra8Tile = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k10, &t));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t.pixels));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &k11, &t));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, t.pixels));
    try std.testing.expectEqual(@as(u32, 2), decode_calls);

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_prefetch_pan(&tc, &req, null));
}

test "tile pan prefetch: each direction, edges, none, budget" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var tc: c.FwTileCache = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));

    const col: c.Ra8TileRect = .{ .tx0 = 1, .ty0 = 1, .tx1 = 1, .ty1 = 2 };
    const row: c.Ra8TileRect = .{ .tx0 = 1, .ty0 = 1, .tx1 = 2, .ty1 = 1 };
    try std.testing.expectEqual(@as(u16, 2), try tPan(&tc, col, c.k_ra8_tile_pan_right, t_pan_span));
    try std.testing.expectEqual(@as(u16, 2), try tPan(&tc, col, c.k_ra8_tile_pan_left, t_pan_span));
    try std.testing.expectEqual(@as(u16, 2), try tPan(&tc, row, c.k_ra8_tile_pan_down, t_pan_span));
    try std.testing.expectEqual(@as(u16, 2), try tPan(&tc, row, c.k_ra8_tile_pan_up, t_pan_span));

    const e_r: c.Ra8TileRect = .{ .tx0 = 3, .ty0 = 0, .tx1 = 3, .ty1 = 1 };
    const e_l: c.Ra8TileRect = .{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = 1 };
    const e_d: c.Ra8TileRect = .{ .tx0 = 0, .ty0 = 3, .tx1 = 1, .ty1 = 3 };
    const e_u: c.Ra8TileRect = .{ .tx0 = 0, .ty0 = 0, .tx1 = 1, .ty1 = 0 };
    try std.testing.expectEqual(@as(u16, 0), try tPan(&tc, e_r, c.k_ra8_tile_pan_right, t_pan_span));
    try std.testing.expectEqual(@as(u16, 0), try tPan(&tc, e_l, c.k_ra8_tile_pan_left, t_pan_span));
    try std.testing.expectEqual(@as(u16, 0), try tPan(&tc, e_d, c.k_ra8_tile_pan_down, t_pan_span));
    try std.testing.expectEqual(@as(u16, 0), try tPan(&tc, e_u, c.k_ra8_tile_pan_up, t_pan_span));
    try std.testing.expectEqual(@as(u16, 0), try tPan(&tc, col, c.k_ra8_tile_pan_none, t_pan_span));
    try std.testing.expectEqual(@as(u16, 1), try tPan(&tc, col, c.k_ra8_tile_pan_right, 1));
}

test "tile pan prefetch is best-effort on a full cache" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var tc: c.FwTileCache = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));

    var pins: [t_cells]?[*]const u8 = @splat(null);
    for (0..t_cells) |i| {
        const kp = tKey(t_image_id, @intCast(i), 3, 0);
        var tp: c.Ra8Tile = .{};
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(&tc, &kp, &tp));
        pins[i] = tp.pixels;
    }
    const v: c.Ra8TileRect = .{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = 1 };
    const warmed = try tPan(&tc, v, c.k_ra8_tile_pan_right, t_pan_span);
    try std.testing.expectEqual(@as(u16, 0), warmed);
    for (0..t_cells) |i| {
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(&tc, pins[i]));
    }
}

test "tile prefetch validation + capacity" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var tc: c.FwTileCache = .{};
    const cfg = tCfg();
    const k = tKey(t_image_id, 1, 1, 0);
    const v: c.Ra8TileRect = .{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = 1 };
    const req = tReq(v, c.k_ra8_tile_pan_right, t_pan_span);
    var w: u16 = 0;

    try std.testing.expectEqual(@as(u32, 0), c.fw_tile_cache_capacity(null));
    try std.testing.expectEqual(@as(u32, 0), c.fw_tile_cache_capacity(&tc));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(&tc, &cfg));
    try std.testing.expectEqual(@as(u32, t_cells), c.fw_tile_cache_capacity(&tc));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_prefetch(null, &k));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_prefetch(&tc, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_prefetch_pan(null, &req, &w));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_tile_cache_prefetch_pan(&tc, null, &w));

    var bad = req;
    bad.view = .{ .tx0 = 2, .ty0 = 0, .tx1 = 1, .ty1 = 1 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_tile_cache_prefetch_pan(&tc, &bad, &w));

    bad.view = .{ .tx0 = 0, .ty0 = 2, .tx1 = 1, .ty1 = 1 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_tile_cache_prefetch_pan(&tc, &bad, &w));

    bad.view = .{ .tx0 = 0, .ty0 = 0, .tx1 = t_grid, .ty1 = 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_tile_cache_prefetch_pan(&tc, &bad, &w));

    bad.view = .{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = t_grid };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_tile_cache_prefetch_pan(&tc, &bad, &w));
}

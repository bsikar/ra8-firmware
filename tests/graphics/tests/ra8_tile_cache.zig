// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_tile_cache`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_mem = @import("fw_mem");
const fw_err = fw_core.err;

fn tileCacheInit(tc: ?*fw_mem.Tiles, cfg: ?*const fw_mem.tile_cache.Cfg) fw_err.Err {
    const self = tc orelse return fw_err.null_ptr;
    const c_cfg = cfg orelse return fw_err.null_ptr;
    return self.init(c_cfg).code();
}

fn tileCacheGet(tc: ?*fw_mem.Tiles, key: ?*const fw_mem.tile_cache.Key, out_tile: ?*fw_mem.tile_cache.Tile) fw_err.Err {
    const self = tc orelse return fw_err.null_ptr;
    const k = key orelse return fw_err.null_ptr;
    const out = out_tile orelse return fw_err.null_ptr;
    return switch (self.get(k)) {
        .tile => |t| {
            out.* = t;
            return fw_err.ok;
        },
        .failed => |e| e.code(),
    };
}

fn tileCachePut(tc: ?*fw_mem.Tiles, pixels: ?[*]const u8) fw_err.Err {
    const self = tc orelse return fw_err.null_ptr;
    const ptr = pixels orelse return fw_err.null_ptr;
    return self.put(ptr).code();
}

fn tileCacheCapacity(tc: ?*const fw_mem.Tiles) u32 {
    const self = tc orelse return 0;
    return self.capacity() orelse 0;
}

fn tileCachePrefetch(tc: ?*fw_mem.Tiles, key: ?*const fw_mem.tile_cache.Key) fw_err.Err {
    const self = tc orelse return fw_err.null_ptr;
    const k = key orelse return fw_err.null_ptr;
    return self.prefetch(k).code();
}

fn tileCachePrefetchPan(tc: ?*fw_mem.Tiles, req: ?*const fw_mem.tile_cache.PrefetchReq, out_warmed: ?*u16) fw_err.Err {
    const self = tc orelse return fw_err.null_ptr;
    const r = req orelse return fw_err.null_ptr;
    return switch (self.prefetchPan(r)) {
        .warmed => |w| {
            if (out_warmed) |dst| dst.* = w;
            return fw_err.ok;
        },
        .failed => |e| e.code(),
    };
}

fn tileCacheStats(tc: ?*const fw_mem.Tiles, out_hits: ?*u32, out_misses: ?*u32, out_evictions: ?*u32) fw_err.Err {
    const self = tc orelse return fw_err.null_ptr;
    return self.stats(out_hits, out_misses, out_evictions).code();
}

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
var state_keys: [t_cells]fw_mem.tile_cache.Key = undefined;
var state_dims: [t_cells]fw_mem.tile_cache.Dims = undefined;
var state_meta: [t_cells]fw_mem.keycache.Cell = undefined;
var state_buckets: [t_buckets]i32 = @splat(0);
var decode_calls: u32 = 0;

fn hostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

fn tDecode(
    ctx: ?*anyopaque,
    key: ?*const fw_mem.tile_cache.Key,
    cell: ?[*]u8,
    cell_bytes: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) fw_err.Err {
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
    return fw_err.ok;
}

fn tDecodeFail(
    ctx: ?*anyopaque,
    key: ?*const fw_mem.tile_cache.Key,
    cell: ?[*]u8,
    cell_bytes: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = key;
    _ = cell;
    _ = cell_bytes;
    _ = out_w;
    _ = out_h;
    return fw_err.timeout;
}

fn tCfg() fw_mem.tile_cache.Cfg {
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

fn tKey(image: u32, tx: u16, ty: u16, zoom: u16) fw_mem.tile_cache.Key {
    return .{
        .image_id = image,
        .tile_x = tx,
        .tile_y = ty,
        .zoom = zoom,
    };
}

fn tReq(v: fw_mem.tile_cache.Rect, dir: fw_mem.tile_cache.PanDir, max_tiles: u16) fw_mem.tile_cache.PrefetchReq {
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

fn tPan(tc: *fw_mem.Tiles, v: fw_mem.tile_cache.Rect, dir: fw_mem.tile_cache.PanDir, maxt: u16) !u16 {
    const req = tReq(v, dir, maxt);
    var warmed: u16 = 0;
    try std.testing.expectEqual(fw_err.ok, tileCachePrefetchPan(tc, &req, &warmed));
    return warmed;
}

test "tile decode-on-miss + hit" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    decode_calls = 0;
    var tc: fw_mem.Tiles = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(fw_err.ok, tileCacheInit(&tc, &cfg));

    const k = tKey(t_image_id, 1, 2, 0);
    var t: fw_mem.tile_cache.Tile = .{};
    try std.testing.expectEqual(fw_err.ok, tileCacheGet(&tc, &k, &t));
    try std.testing.expectEqual(t_full_dim, t.width);
    try std.testing.expectEqual(t_full_dim, t.height);
    try std.testing.expectEqual(@as(u8, 0x42), t.pixels.?[0]);
    try std.testing.expectEqual(@as(u8, 1), t.pixels.?[1]);
    try std.testing.expectEqual(@as(u32, 1), decode_calls);
    try std.testing.expectEqual(fw_err.ok, tileCachePut(&tc, t.pixels));

    var t2: fw_mem.tile_cache.Tile = .{};
    try std.testing.expectEqual(fw_err.ok, tileCacheGet(&tc, &k, &t2));
    try std.testing.expect(t2.pixels == t.pixels);
    try std.testing.expectEqual(@as(u32, 1), decode_calls);
    try std.testing.expectEqual(fw_err.ok, tileCachePut(&tc, t2.pixels));

    const ke = tKey(t_image_id, t_edge_x, 0, 0);
    var te: fw_mem.tile_cache.Tile = .{};
    try std.testing.expectEqual(fw_err.ok, tileCacheGet(&tc, &ke, &te));
    try std.testing.expectEqual(t_edge_dim, te.width);
    try std.testing.expectEqual(t_edge_dim, te.height);
    try std.testing.expectEqual(fw_err.ok, tileCachePut(&tc, te.pixels));

    var hits: u32 = 0;
    var miss: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, tileCacheStats(&tc, &hits, &miss, null));
    try std.testing.expectEqual(@as(u32, 1), hits);
    try std.testing.expectEqual(@as(u32, 2), miss);
}

test "tile LRU eviction" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    decode_calls = 0;
    var tc: fw_mem.Tiles = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(fw_err.ok, tileCacheInit(&tc, &cfg));

    for (0..6) |i| {
        const k = tKey(1, @intCast(i), 0, 0);
        var t: fw_mem.tile_cache.Tile = .{};
        try std.testing.expectEqual(fw_err.ok, tileCacheGet(&tc, &k, &t));
        try std.testing.expectEqual(fw_err.ok, tileCachePut(&tc, t.pixels));
    }
    var ev: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, tileCacheStats(&tc, null, null, &ev));
    try std.testing.expectEqual(@as(u32, 3), ev);

    const before = decode_calls;
    const k0 = tKey(1, 0, 0, 0);
    var t0: fw_mem.tile_cache.Tile = .{};
    try std.testing.expectEqual(fw_err.ok, tileCacheGet(&tc, &k0, &t0));
    try std.testing.expectEqual(before + 1, decode_calls);
    try std.testing.expectEqual(fw_err.ok, tileCachePut(&tc, t0.pixels));
}

test "tile pin protection" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var tc: fw_mem.Tiles = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(fw_err.ok, tileCacheInit(&tc, &cfg));

    var pins: [t_cells]?[*]const u8 = @splat(null);
    for (0..t_cells) |i| {
        const k = tKey(2, @intCast(i), 1, 0);
        var t: fw_mem.tile_cache.Tile = .{};
        try std.testing.expectEqual(fw_err.ok, tileCacheGet(&tc, &k, &t));
        pins[i] = t.pixels;
    }
    const kn = tKey(2, t_tile_id, 1, 0);
    var tn: fw_mem.tile_cache.Tile = .{};
    try std.testing.expectEqual(fw_err.no_mem, tileCacheGet(&tc, &kn, &tn));
    try std.testing.expectEqual(fw_err.ok, tileCachePut(&tc, pins[0]));
    try std.testing.expectEqual(fw_err.ok, tileCacheGet(&tc, &kn, &tn));
    try std.testing.expectEqual(fw_err.ok, tileCachePut(&tc, tn.pixels));
    for (1..t_cells) |i| {
        try std.testing.expectEqual(fw_err.ok, tileCachePut(&tc, pins[i]));
    }
}

test "tile decode failure leaves cell cold" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var tc: fw_mem.Tiles = .{};
    var cfg = tCfg();
    cfg.decode = tDecodeFail;
    try std.testing.expectEqual(fw_err.ok, tileCacheInit(&tc, &cfg));

    const k = tKey(3, 0, 0, 0);
    var t: fw_mem.tile_cache.Tile = .{};
    try std.testing.expectEqual(fw_err.timeout, tileCacheGet(&tc, &k, &t));

    var miss: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, tileCacheStats(&tc, null, &miss, null));
    try std.testing.expectEqual(@as(u32, 1), miss);
}

test "tile validation" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var tc: fw_mem.Tiles = .{};
    const cfg = tCfg();
    const k = tKey(1, 0, 0, 0);
    var t: fw_mem.tile_cache.Tile = .{};

    try std.testing.expectEqual(fw_err.null_ptr, tileCacheInit(null, &cfg));
    try std.testing.expectEqual(fw_err.null_ptr, tileCacheInit(&tc, null));

    var bad = tCfg();
    bad.decode = null;
    try std.testing.expectEqual(fw_err.null_ptr, tileCacheInit(&tc, &bad));

    bad = tCfg();
    bad.cell_count = 0;
    try std.testing.expectEqual(fw_err.invalid_size, tileCacheInit(&tc, &bad));

    try std.testing.expectEqual(fw_err.ok, tileCacheInit(&tc, &cfg));
    try std.testing.expectEqual(fw_err.null_ptr, tileCacheGet(null, &k, &t));
    try std.testing.expectEqual(fw_err.null_ptr, tileCacheGet(&tc, null, &t));
    try std.testing.expectEqual(fw_err.null_ptr, tileCacheGet(&tc, &k, null));
    try std.testing.expectEqual(fw_err.null_ptr, tileCachePut(&tc, null));
    try std.testing.expectEqual(fw_err.invalid_arg, tileCachePut(&tc, @ptrCast(&cells[1])));
    try std.testing.expectEqual(fw_err.ok, tileCacheGet(&tc, &k, &t));
    try std.testing.expectEqual(fw_err.ok, tileCachePut(&tc, t.pixels));
    try std.testing.expectEqual(fw_err.invalid_arg, tileCachePut(&tc, t.pixels));
    try std.testing.expectEqual(fw_err.null_ptr, tileCacheStats(null, null, null, null));
}

test "tile prefetch warms resident + unpinned" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    decode_calls = 0;
    var tc: fw_mem.Tiles = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(fw_err.ok, tileCacheInit(&tc, &cfg));

    const k = tKey(t_image_id, 1, 2, 0);
    try std.testing.expectEqual(fw_err.ok, tileCachePrefetch(&tc, &k));
    try std.testing.expectEqual(@as(u32, 1), decode_calls);

    var t: fw_mem.tile_cache.Tile = .{};
    try std.testing.expectEqual(fw_err.ok, tileCacheGet(&tc, &k, &t));
    try std.testing.expectEqual(@as(u32, 1), decode_calls);
    try std.testing.expectEqual(fw_err.ok, tileCachePut(&tc, t.pixels));

    for (0..t_cells) |i| {
        const kf = tKey(t_image_id, t_distinct_tx + @as(u16, @intCast(i)), 0, 0);
        try std.testing.expectEqual(fw_err.ok, tileCachePrefetch(&tc, &kf));
    }
    const before = decode_calls;
    var t2: fw_mem.tile_cache.Tile = .{};
    try std.testing.expectEqual(fw_err.ok, tileCacheGet(&tc, &k, &t2));
    try std.testing.expectEqual(before + 1, decode_calls);
    try std.testing.expectEqual(fw_err.ok, tileCachePut(&tc, t2.pixels));
}

test "tile pan prefetch warms the lead column, resident" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    decode_calls = 0;
    var tc: fw_mem.Tiles = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(fw_err.ok, tileCacheInit(&tc, &cfg));

    const v: fw_mem.tile_cache.Rect = .{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = 1 };
    const req = tReq(v, .right, t_pan_span);
    var warmed: u16 = 0;
    try std.testing.expectEqual(fw_err.ok, tileCachePrefetchPan(&tc, &req, &warmed));
    try std.testing.expectEqual(@as(u16, 2), warmed);
    try std.testing.expectEqual(@as(u32, 2), decode_calls);

    const k10 = tKey(t_image_id, 1, 0, 0);
    const k11 = tKey(t_image_id, 1, 1, 0);
    var t: fw_mem.tile_cache.Tile = .{};
    try std.testing.expectEqual(fw_err.ok, tileCacheGet(&tc, &k10, &t));
    try std.testing.expectEqual(fw_err.ok, tileCachePut(&tc, t.pixels));
    try std.testing.expectEqual(fw_err.ok, tileCacheGet(&tc, &k11, &t));
    try std.testing.expectEqual(fw_err.ok, tileCachePut(&tc, t.pixels));
    try std.testing.expectEqual(@as(u32, 2), decode_calls);

    try std.testing.expectEqual(fw_err.ok, tileCachePrefetchPan(&tc, &req, null));
}

test "tile pan prefetch: each direction, edges, none, budget" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var tc: fw_mem.Tiles = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(fw_err.ok, tileCacheInit(&tc, &cfg));

    const col: fw_mem.tile_cache.Rect = .{ .tx0 = 1, .ty0 = 1, .tx1 = 1, .ty1 = 2 };
    const row: fw_mem.tile_cache.Rect = .{ .tx0 = 1, .ty0 = 1, .tx1 = 2, .ty1 = 1 };
    try std.testing.expectEqual(@as(u16, 2), try tPan(&tc, col, .right, t_pan_span));
    try std.testing.expectEqual(@as(u16, 2), try tPan(&tc, col, .left, t_pan_span));
    try std.testing.expectEqual(@as(u16, 2), try tPan(&tc, row, .down, t_pan_span));
    try std.testing.expectEqual(@as(u16, 2), try tPan(&tc, row, .up, t_pan_span));

    const e_r: fw_mem.tile_cache.Rect = .{ .tx0 = 3, .ty0 = 0, .tx1 = 3, .ty1 = 1 };
    const e_l: fw_mem.tile_cache.Rect = .{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = 1 };
    const e_d: fw_mem.tile_cache.Rect = .{ .tx0 = 0, .ty0 = 3, .tx1 = 1, .ty1 = 3 };
    const e_u: fw_mem.tile_cache.Rect = .{ .tx0 = 0, .ty0 = 0, .tx1 = 1, .ty1 = 0 };
    try std.testing.expectEqual(@as(u16, 0), try tPan(&tc, e_r, .right, t_pan_span));
    try std.testing.expectEqual(@as(u16, 0), try tPan(&tc, e_l, .left, t_pan_span));
    try std.testing.expectEqual(@as(u16, 0), try tPan(&tc, e_d, .down, t_pan_span));
    try std.testing.expectEqual(@as(u16, 0), try tPan(&tc, e_u, .up, t_pan_span));
    try std.testing.expectEqual(@as(u16, 0), try tPan(&tc, col, .none, t_pan_span));
    try std.testing.expectEqual(@as(u16, 1), try tPan(&tc, col, .right, 1));
}

test "tile pan prefetch is best-effort on a full cache" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var tc: fw_mem.Tiles = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(fw_err.ok, tileCacheInit(&tc, &cfg));

    var pins: [t_cells]?[*]const u8 = @splat(null);
    for (0..t_cells) |i| {
        const kp = tKey(t_image_id, @intCast(i), 3, 0);
        var tp: fw_mem.tile_cache.Tile = .{};
        try std.testing.expectEqual(fw_err.ok, tileCacheGet(&tc, &kp, &tp));
        pins[i] = tp.pixels;
    }
    const v: fw_mem.tile_cache.Rect = .{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = 1 };
    const warmed = try tPan(&tc, v, .right, t_pan_span);
    try std.testing.expectEqual(@as(u16, 0), warmed);
    for (0..t_cells) |i| {
        try std.testing.expectEqual(fw_err.ok, tileCachePut(&tc, pins[i]));
    }
}

test "tile prefetch validation + capacity" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var tc: fw_mem.Tiles = .{};
    const cfg = tCfg();
    const k = tKey(t_image_id, 1, 1, 0);
    const v: fw_mem.tile_cache.Rect = .{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = 1 };
    const req = tReq(v, .right, t_pan_span);
    var w: u16 = 0;

    try std.testing.expectEqual(@as(u32, 0), tileCacheCapacity(null));
    try std.testing.expectEqual(@as(u32, 0), tileCacheCapacity(&tc));
    try std.testing.expectEqual(fw_err.ok, tileCacheInit(&tc, &cfg));
    try std.testing.expectEqual(@as(u32, t_cells), tileCacheCapacity(&tc));

    try std.testing.expectEqual(fw_err.null_ptr, tileCachePrefetch(null, &k));
    try std.testing.expectEqual(fw_err.null_ptr, tileCachePrefetch(&tc, null));
    try std.testing.expectEqual(fw_err.null_ptr, tileCachePrefetchPan(null, &req, &w));
    try std.testing.expectEqual(fw_err.null_ptr, tileCachePrefetchPan(&tc, null, &w));

    var bad = req;
    bad.view = .{ .tx0 = 2, .ty0 = 0, .tx1 = 1, .ty1 = 1 };
    try std.testing.expectEqual(fw_err.invalid_arg, tileCachePrefetchPan(&tc, &bad, &w));

    bad.view = .{ .tx0 = 0, .ty0 = 2, .tx1 = 1, .ty1 = 1 };
    try std.testing.expectEqual(fw_err.invalid_arg, tileCachePrefetchPan(&tc, &bad, &w));

    bad.view = .{ .tx0 = 0, .ty0 = 0, .tx1 = t_grid, .ty1 = 0 };
    try std.testing.expectEqual(fw_err.invalid_arg, tileCachePrefetchPan(&tc, &bad, &w));

    bad.view = .{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = t_grid };
    try std.testing.expectEqual(fw_err.invalid_arg, tileCachePrefetchPan(&tc, &bad, &w));
}

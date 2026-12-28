// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_glyph_atlas`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_mem = @import("fw_mem");
const fw_err = fw_core.err;

fn atlasInit(atlas: ?*fw_mem.Atlas, cfg: ?*const fw_mem.glyph_atlas.Cfg) fw_err.Err {
    const self = atlas orelse return fw_err.null_ptr;
    const c_cfg = cfg orelse return fw_err.null_ptr;
    return self.init(c_cfg).code();
}

fn atlasGet(atlas: ?*fw_mem.Atlas, key: ?*const fw_mem.glyph_atlas.Key, out_glyph: ?*fw_mem.glyph_atlas.Glyph) fw_err.Err {
    const self = atlas orelse return fw_err.null_ptr;
    const k = key orelse return fw_err.null_ptr;
    const out = out_glyph orelse return fw_err.null_ptr;
    return switch (self.get(k)) {
        .glyph => |g| {
            out.* = g;
            return fw_err.ok;
        },
        .failed => |e| e.code(),
    };
}

fn atlasPut(atlas: ?*fw_mem.Atlas, bitmap: ?[*]const u8) fw_err.Err {
    const self = atlas orelse return fw_err.null_ptr;
    const ptr = bitmap orelse return fw_err.null_ptr;
    return self.put(ptr).code();
}

fn atlasStats(atlas: ?*const fw_mem.Atlas, out_hits: ?*u32, out_misses: ?*u32, out_evictions: ?*u32) fw_err.Err {
    const self = atlas orelse return fw_err.null_ptr;
    return self.stats(out_hits, out_misses, out_evictions).code();
}

const ga_pixel_size: u16 = 12;
const ga_codepoint: u32 = 0x41;
const ga_codepoint_absent: u32 = 99;

const t_cell_bytes: usize = 64;
const t_cells: usize = 4;
const t_buckets: usize = 8;

var cells: [t_cells * t_cell_bytes]u8 = @splat(0);
var state_meta: [t_cells]fw_mem.keycache.Cell = @splat(.{});
var state_keys: [t_cells]fw_mem.glyph_atlas.Key = @splat(.{});
var state_dims: [t_cells]fw_mem.glyph_atlas.Dims = @splat(.{});
var state_buckets: [t_buckets]i32 = @splat(0);
var render_calls: u32 = 0;

fn hostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

fn tRender(
    ctx: ?*anyopaque,
    key: ?*const fw_mem.glyph_atlas.Key,
    cell: ?[*]u8,
    cell_bytes: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) fw_err.Err {
    _ = ctx;
    render_calls += 1;
    @memset(cell.?[0..cell_bytes], 0);
    cell.?[0] = @truncate(key.?.*.glyph_id);
    cell.?[1] = @truncate(key.?.*.face_id);
    cell.?[2] = @truncate(key.?.*.mode);
    out_w.?.* = 4;
    out_h.?.* = 4;
    return fw_err.ok;
}

fn tCfg() fw_mem.glyph_atlas.Cfg {
    return .{
        .cell_mem = &cells,
        .cell_bytes = t_cell_bytes,
        .cell_count = t_cells,
        .meta = &state_meta,
        .keys = &state_keys,
        .dims = &state_dims,
        .buckets = &state_buckets,
        .bucket_count = t_buckets,
        .render = tRender,
        .render_ctx = null,
    };
}

fn tKey(glyph: u32, face: u16, size: u16, mode: u16) fw_mem.glyph_atlas.Key {
    return .{
        .glyph_id = glyph,
        .face_id = face,
        .size_px = size,
        .mode = mode,
    };
}

test "glyph render-on-miss + hit" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    render_calls = 0;
    var a: fw_mem.Atlas = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasInit(&a, &cfg));

    const k = tKey(ga_codepoint, 1, 16, 0);
    var g: fw_mem.glyph_atlas.Glyph = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasGet(&a, &k, &g));
    try std.testing.expectEqual(@as(u16, 4), g.width);
    try std.testing.expectEqual(@as(u16, 4), g.height);
    try std.testing.expectEqual(@as(u8, 0x41), g.bitmap.?[0]);
    try std.testing.expectEqual(@as(u32, 1), render_calls);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasPut(&a, g.bitmap));

    var g2: fw_mem.glyph_atlas.Glyph = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasGet(&a, &k, &g2));
    try std.testing.expect(g2.bitmap == g.bitmap);
    try std.testing.expectEqual(@as(u32, 1), render_calls);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasPut(&a, g2.bitmap));

    var hits: u32 = 0;
    var miss: u32 = 0;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasStats(&a, &hits, &miss, null));
    try std.testing.expectEqual(@as(u32, 1), hits);
    try std.testing.expectEqual(@as(u32, 1), miss);
}

test "glyph LRU eviction" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    render_calls = 0;
    var a: fw_mem.Atlas = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasInit(&a, &cfg));

    for (0..8) |i| {
        const k = tKey(@intCast(i), 1, 16, 0);
        var g: fw_mem.glyph_atlas.Glyph = .{};
        try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasGet(&a, &k, &g));
        try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasPut(&a, g.bitmap));
    }
    var ev: u32 = 0;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasStats(&a, null, null, &ev));
    try std.testing.expectEqual(@as(u32, 4), ev);

    const before = render_calls;
    const k0 = tKey(0, 1, 16, 0);
    var g0: fw_mem.glyph_atlas.Glyph = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasGet(&a, &k0, &g0));
    try std.testing.expectEqual(before + 1, render_calls);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasPut(&a, g0.bitmap));
}

test "glyph pin protection" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var a: fw_mem.Atlas = .{};
    const cfg = tCfg();
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasInit(&a, &cfg));

    var pins: [t_cells]?[*]const u8 = @splat(null);
    for (0..t_cells) |i| {
        const k = tKey(@intCast(i), 2, ga_pixel_size, 0);
        var g: fw_mem.glyph_atlas.Glyph = .{};
        try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasGet(&a, &k, &g));
        pins[i] = g.bitmap;
    }
    const kn = tKey(ga_codepoint_absent, 2, ga_pixel_size, 0);
    var gn: fw_mem.glyph_atlas.Glyph = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.no_mem), atlasGet(&a, &kn, &gn));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasPut(&a, pins[0]));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasGet(&a, &kn, &gn));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasPut(&a, gn.bitmap));
    for (1..t_cells) |i| {
        try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasPut(&a, pins[i]));
    }
}

test "glyph validation" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var a: fw_mem.Atlas = .{};
    const cfg = tCfg();
    const k = tKey(1, 1, 16, 0);
    var g: fw_mem.glyph_atlas.Glyph = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), atlasInit(null, &cfg));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), atlasInit(&a, null));
    var bad = tCfg();
    bad.cell_count = 0;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_size), atlasInit(&a, &bad));

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasInit(&a, &cfg));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), atlasGet(null, &k, &g));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), atlasGet(&a, null, &g));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), atlasGet(&a, &k, null));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), atlasPut(&a, null));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), atlasPut(&a, @ptrCast(&cells[1])));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasGet(&a, &k, &g));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), atlasPut(&a, g.bitmap));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), atlasPut(&a, g.bitmap));
}

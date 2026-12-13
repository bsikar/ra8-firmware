// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_glyph_atlas.c`.

const std = @import("std");
const c = @import("c");

const k_ga_pixel_size: u16 = 12;
const k_ga_codepoint: u32 = 0x41;
const k_ga_codepoint_absent: u32 = 99;

const k_t_cell_bytes: usize = 64;
const k_t_cells: usize = 4;
const k_t_buckets: usize = 8;

var s_cells: [k_t_cells * k_t_cell_bytes]u8 = @splat(0);
var s_meta: [k_t_cells]c.ra8_keycache_cell_t = @splat(.{});
var s_keys: [k_t_cells]c.ra8_glyph_key_t = @splat(.{});
var s_dims: [k_t_cells]c.ra8_glyph_dims_t = @splat(.{});
var s_buckets: [k_t_buckets]i32 = @splat(0);
var s_render_calls: u32 = 0;

fn internalHostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

fn internalTRender(
    ctx: ?*anyopaque,
    key: [*c]const c.ra8_glyph_key_t,
    cell: [*c]u8,
    cell_bytes: u32,
    out_w: [*c]u16,
    out_h: [*c]u16,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    s_render_calls += 1;
    @memset(cell[0..cell_bytes], 0);
    cell[0] = @truncate(key.*.glyph_id);
    cell[1] = @truncate(key.*.face_id);
    cell[2] = @truncate(key.*.mode);
    out_w.* = 4;
    out_h.* = 4;
    return c.k_ra8_ok;
}

fn internalTCfg() c.ra8_glyph_atlas_cfg_t {
    return .{
        .cell_mem = &s_cells,
        .cell_bytes = k_t_cell_bytes,
        .cell_count = k_t_cells,
        .meta = &s_meta,
        .keys = &s_keys,
        .dims = &s_dims,
        .buckets = &s_buckets,
        .bucket_count = k_t_buckets,
        .render = internalTRender,
        .render_ctx = null,
    };
}

fn internalTKey(glyph: u32, face: u16, size: u16, mode: u16) c.ra8_glyph_key_t {
    return .{
        .glyph_id = glyph,
        .face_id = face,
        .size_px = size,
        .mode = mode,
    };
}

test "glyph render-on-miss + hit" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    s_render_calls = 0;
    var a: c.ra8_glyph_atlas_t = .{};
    const cfg = internalTCfg();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_init(&a, &cfg));

    const k = internalTKey(k_ga_codepoint, 1, 16, 0);
    var g: c.ra8_glyph_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_get(&a, &k, &g));
    try std.testing.expectEqual(@as(u16, 4), g.width);
    try std.testing.expectEqual(@as(u16, 4), g.height);
    try std.testing.expectEqual(@as(u8, 0x41), g.bitmap[0]);
    try std.testing.expectEqual(@as(u32, 1), s_render_calls);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_put(&a, g.bitmap));

    var g2: c.ra8_glyph_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_get(&a, &k, &g2));
    try std.testing.expect(g2.bitmap == g.bitmap);
    try std.testing.expectEqual(@as(u32, 1), s_render_calls);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_put(&a, g2.bitmap));

    var hits: u32 = 0;
    var miss: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_stats(&a, &hits, &miss, null));
    try std.testing.expectEqual(@as(u32, 1), hits);
    try std.testing.expectEqual(@as(u32, 1), miss);
}

test "glyph LRU eviction" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    s_render_calls = 0;
    var a: c.ra8_glyph_atlas_t = .{};
    const cfg = internalTCfg();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_init(&a, &cfg));

    for (0..8) |i| {
        const k = internalTKey(@intCast(i), 1, 16, 0);
        var g: c.ra8_glyph_t = .{};
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_get(&a, &k, &g));
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_put(&a, g.bitmap));
    }
    var ev: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_stats(&a, null, null, &ev));
    try std.testing.expectEqual(@as(u32, 4), ev);

    const before = s_render_calls;
    const k0 = internalTKey(0, 1, 16, 0);
    var g0: c.ra8_glyph_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_get(&a, &k0, &g0));
    try std.testing.expectEqual(before + 1, s_render_calls);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_put(&a, g0.bitmap));
}

test "glyph pin protection" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var a: c.ra8_glyph_atlas_t = .{};
    const cfg = internalTCfg();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_init(&a, &cfg));

    var pins: [k_t_cells][*c]const u8 = @splat(null);
    for (0..k_t_cells) |i| {
        const k = internalTKey(@intCast(i), 2, k_ga_pixel_size, 0);
        var g: c.ra8_glyph_t = .{};
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_get(&a, &k, &g));
        pins[i] = g.bitmap;
    }
    const kn = internalTKey(k_ga_codepoint_absent, 2, k_ga_pixel_size, 0);
    var gn: c.ra8_glyph_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.ra8_glyph_atlas_get(&a, &kn, &gn));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_put(&a, pins[0]));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_get(&a, &kn, &gn));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_put(&a, gn.bitmap));
    for (1..k_t_cells) |i| {
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_put(&a, pins[i]));
    }
}

test "glyph validation" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var a: c.ra8_glyph_atlas_t = .{};
    const cfg = internalTCfg();
    const k = internalTKey(1, 1, 16, 0);
    var g: c.ra8_glyph_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_glyph_atlas_init(null, &cfg));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_glyph_atlas_init(&a, null));
    var bad = internalTCfg();
    bad.cell_count = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_glyph_atlas_init(&a, &bad));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_init(&a, &cfg));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_glyph_atlas_get(null, &k, &g));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_glyph_atlas_get(&a, null, &g));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_glyph_atlas_get(&a, &k, null));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_glyph_atlas_put(&a, null));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_glyph_atlas_put(&a, &s_cells[1]));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_get(&a, &k, &g));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_glyph_atlas_put(&a, g.bitmap));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_glyph_atlas_put(&a, g.bitmap));
}

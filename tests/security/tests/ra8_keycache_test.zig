// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_ra8_keycache.c`.
//! Verifies ra8_keycache render-on-miss, hit, LRU eviction, pin protection,
//! render failure rollback, no-descriptor mode, and validation guards via the C ABI.

const std = @import("std");
const c = @import("c");

const k_kc_image_a: u8 = 0x41;
const k_kc_tile_shared: u8 = 7;
const k_kc_tile_a: u8 = 0x99;
const k_kc_image_absent: u8 = 99;
const k_kc_image_b: u8 = 0xAB;
const k_kc_tile_b: u8 = 0xCD;

const k_t_cell_bytes: u32 = 32;
const k_t_cells: u32 = 4;
const k_t_buckets: u32 = 8;

const k_t_dim_w: u16 = 5;
const k_t_dim_h: u16 = 6;

const Key = extern struct {
    a: u32 = 0,
    b: u32 = 0,
};

const Dims = extern struct {
    w: u16 = 0,
    h: u16 = 0,
};

var s_cells: [k_t_cells * k_t_cell_bytes]u8 = @splat(0);
var s_keys: [k_t_cells * @sizeOf(Key)]u8 = @splat(0);
var s_users: [k_t_cells]Dims = undefined;
var s_meta: [k_t_cells]c.ra8_keycache_cell_t = undefined;
var s_buckets: [k_t_buckets]i32 = @splat(0);
var s_render_calls: u32 = 0;

fn hostLogSink(_: ?*anyopaque, _: u8) callconv(.c) void {}

fn renderOk(_: ?*anyopaque, key: ?*const anyopaque, cell: ?[*]u8, cell_bytes: u32, user: ?*anyopaque) callconv(.c) c.ra8_err_t {
    s_render_calls += 1;
    const k: *const Key = @ptrCast(@alignCast(key.?));
    const dst = cell.?[0..cell_bytes];
    @memset(dst, 0);
    dst[0] = @truncate(k.a);
    dst[1] = @truncate(k.b);
    if (user) |u| {
        const d: *Dims = @ptrCast(@alignCast(u));
        d.w = k_t_dim_w;
        d.h = k_t_dim_h;
    }
    return c.k_ra8_ok;
}

fn renderFail(_: ?*anyopaque, _: ?*const anyopaque, _: ?[*]u8, _: u32, _: ?*anyopaque) callconv(.c) c.ra8_err_t {
    return c.k_ra8_err_timeout;
}

fn makeCfg() c.ra8_keycache_cfg_t {
    var cfg: c.ra8_keycache_cfg_t = .{};
    cfg.cell_mem = &s_cells;
    cfg.cell_bytes = k_t_cell_bytes;
    cfg.cell_count = k_t_cells;
    cfg.key_mem = &s_keys;
    cfg.key_bytes = @sizeOf(Key);
    cfg.user_mem = @ptrCast(&s_users);
    cfg.user_bytes = @sizeOf(Dims);
    cfg.meta = &s_meta;
    cfg.buckets = &s_buckets;
    cfg.bucket_count = k_t_buckets;
    cfg.render = renderOk;
    cfg.render_ctx = null;
    return cfg;
}

test "keycache render-on-miss + hit" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    s_render_calls = 0;
    var kc: c.ra8_keycache_t = .{};
    var cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_init(&kc, &cfg));

    var k: Key = .{ .a = k_kc_image_a, .b = k_kc_tile_a };
    var v: c.ra8_keycache_view_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_get(&kc, &k, &v));
    try std.testing.expectEqual(@as(u8, 0x41), v.data[0]);
    try std.testing.expectEqual(@as(u8, 0x99), v.data[1]);
    try std.testing.expect(v.user != null);
    const d: *const Dims = @ptrCast(@alignCast(v.user.?));
    try std.testing.expectEqual(k_t_dim_w, d.w);
    try std.testing.expectEqual(k_t_dim_h, d.h);
    try std.testing.expectEqual(@as(u32, 1), s_render_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_put(&kc, v.data));

    var v2: c.ra8_keycache_view_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_get(&kc, &k, &v2));
    try std.testing.expectEqual(v.data, v2.data);
    try std.testing.expectEqual(@as(u32, 1), s_render_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_put(&kc, v2.data));

    var hits: u32 = 0;
    var miss: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_stats(&kc, &hits, &miss, null));
    try std.testing.expectEqual(@as(u32, 1), hits);
    try std.testing.expectEqual(@as(u32, 1), miss);
}

test "keycache LRU eviction" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    s_render_calls = 0;
    var kc: c.ra8_keycache_t = .{};
    var cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_init(&kc, &cfg));

    for (0..8) |i| {
        var k: Key = .{ .a = @intCast(i), .b = 0 };
        var v: c.ra8_keycache_view_t = .{};
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_get(&kc, &k, &v));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_put(&kc, v.data));
    }
    var ev: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_stats(&kc, null, null, &ev));
    try std.testing.expectEqual(@as(u32, 4), ev);

    const before = s_render_calls;
    var k0: Key = .{ .a = 0, .b = 0 };
    var v0: c.ra8_keycache_view_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_get(&kc, &k0, &v0));
    try std.testing.expectEqual(before + 1, s_render_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_put(&kc, v0.data));

    const before2 = s_render_calls;
    var k7: Key = .{ .a = k_kc_tile_shared, .b = 0 };
    var v7: c.ra8_keycache_view_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_get(&kc, &k7, &v7));
    try std.testing.expectEqual(before2, s_render_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_put(&kc, v7.data));
}

test "keycache pin protection" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var kc: c.ra8_keycache_t = .{};
    var cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_init(&kc, &cfg));

    var pins: [k_t_cells][*c]const u8 = undefined;
    for (0..k_t_cells) |i| {
        var k: Key = .{ .a = @intCast(i), .b = k_kc_tile_shared };
        var v: c.ra8_keycache_view_t = .{};
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_get(&kc, &k, &v));
        pins[i] = v.data;
    }
    var kn: Key = .{ .a = k_kc_image_absent, .b = k_kc_tile_shared };
    var vn: c.ra8_keycache_view_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_keycache_get(&kc, &kn, &vn));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_put(&kc, pins[0]));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_get(&kc, &kn, &vn));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_put(&kc, vn.data));
    for (1..k_t_cells) |i| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_put(&kc, pins[i]));
    }
}

test "keycache render failure leaves cell cold" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var kc: c.ra8_keycache_t = .{};
    var cfg = makeCfg();
    cfg.render = renderFail;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_init(&kc, &cfg));

    var k: Key = .{ .a = 1, .b = 2 };
    var v: c.ra8_keycache_view_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_timeout, c.ra8_keycache_get(&kc, &k, &v));
    var miss: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_stats(&kc, null, &miss, null));
    try std.testing.expectEqual(@as(u32, 1), miss);

    s_render_calls = 0;
    cfg.render = renderOk;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_init(&kc, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_get(&kc, &k, &v));
    try std.testing.expectEqual(@as(u32, 1), s_render_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_put(&kc, v.data));
}

test "keycache without user descriptor" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var kc: c.ra8_keycache_t = .{};
    var cfg = makeCfg();
    cfg.user_mem = null;
    cfg.user_bytes = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_init(&kc, &cfg));

    var k: Key = .{ .a = k_kc_image_b, .b = k_kc_tile_b };
    var v: c.ra8_keycache_view_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_get(&kc, &k, &v));
    try std.testing.expect(v.user == null);
    try std.testing.expectEqual(@as(u8, 0xAB), v.data[0]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_put(&kc, v.data));
}

test "keycache validation" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var kc: c.ra8_keycache_t = .{};
    var cfg = makeCfg();
    var k: Key = .{ .a = 1, .b = 1 };
    var v: c.ra8_keycache_view_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_keycache_init(null, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_keycache_init(&kc, null));

    var bad = makeCfg();
    bad.cell_count = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_keycache_init(&kc, &bad));

    bad = makeCfg();
    bad.key_bytes = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_keycache_init(&kc, &bad));

    bad = makeCfg();
    bad.user_bytes = @sizeOf(Dims);
    bad.user_mem = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_keycache_init(&kc, &bad));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_init(&kc, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_keycache_get(null, &k, &v));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_keycache_get(&kc, null, &v));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_keycache_get(&kc, &k, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_keycache_put(&kc, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_keycache_put(&kc, &s_cells[1]));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_get(&kc, &k, &v));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_keycache_put(&kc, v.data));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_keycache_put(&kc, v.data));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_keycache_stats(null, null, null, null));
}

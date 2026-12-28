// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Verifies fw_keycache render-on-miss, hit, LRU eviction, pin protection,
//! render failure rollback, no-descriptor mode, and validation guards via the C ABI.

const std = @import("std");
const c = @import("security_api");

const kc_image_a: u8 = 0x41;
const kc_tile_shared: u8 = 7;
const kc_tile_a: u8 = 0x99;
const kc_image_absent: u8 = 99;
const kc_image_b: u8 = 0xAB;
const kc_tile_b: u8 = 0xCD;

const t_cell_bytes: u32 = 32;
const t_cells: u32 = 4;
const t_buckets: u32 = 8;

const t_dim_w: u16 = 5;
const t_dim_h: u16 = 6;

const Key = extern struct {
    a: u32 = 0,
    b: u32 = 0,
};

const Dims = extern struct {
    w: u16 = 0,
    h: u16 = 0,
};

var cells: [t_cells * t_cell_bytes]u8 = @splat(0);
var keys: [t_cells * @sizeOf(Key)]u8 = @splat(0);
var users: [t_cells]Dims = undefined;
var test_meta: [t_cells]c.FwKeycacheCell = undefined;
var test_buckets: [t_buckets]i32 = @splat(0);
var render_calls: u32 = 0;

fn hostLogSink(_: ?*anyopaque, _: u8) callconv(.c) void {}

fn renderOk(_: ?*anyopaque, key: ?*const anyopaque, cell: ?[*]u8, cell_bytes: u32, user: ?*anyopaque) callconv(.c) c.Ra8Err {
    render_calls += 1;
    const k: *const Key = @ptrCast(@alignCast(key.?));
    const dst = cell.?[0..cell_bytes];
    @memset(dst, 0);
    dst[0] = @truncate(k.a);
    dst[1] = @truncate(k.b);
    if (user) |u| {
        const d: *Dims = @ptrCast(@alignCast(u));
        d.w = t_dim_w;
        d.h = t_dim_h;
    }
    return c.k_ra8_ok;
}

fn renderFail(_: ?*anyopaque, _: ?*const anyopaque, _: ?[*]u8, _: u32, _: ?*anyopaque) callconv(.c) c.Ra8Err {
    return c.k_ra8_err_timeout;
}

fn makeCfg() c.FwKeycacheCfg {
    var cfg: c.FwKeycacheCfg = .{};
    cfg.cell_mem = &cells;
    cfg.cell_bytes = t_cell_bytes;
    cfg.cell_count = t_cells;
    cfg.key_mem = &keys;
    cfg.key_bytes = @sizeOf(Key);
    cfg.user_mem = @ptrCast(&users);
    cfg.user_bytes = @sizeOf(Dims);
    cfg.meta = &test_meta;
    cfg.buckets = &test_buckets;
    cfg.bucket_count = t_buckets;
    cfg.render = renderOk;
    cfg.render_ctx = null;
    return cfg;
}

test "keycache render-on-miss + hit" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    render_calls = 0;
    var kc: c.FwKeycache = .{};
    var cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_init(&kc, &cfg));

    var k: Key = .{ .a = kc_image_a, .b = kc_tile_a };
    var v: c.FwKeycacheView = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_get(&kc, &k, &v));
    try std.testing.expectEqual(@as(u8, 0x41), v.data.?[0]);
    try std.testing.expectEqual(@as(u8, 0x99), v.data.?[1]);
    try std.testing.expect(v.user != null);
    const d: *const Dims = @ptrCast(@alignCast(v.user.?));
    try std.testing.expectEqual(t_dim_w, d.w);
    try std.testing.expectEqual(t_dim_h, d.h);
    try std.testing.expectEqual(@as(u32, 1), render_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_put(&kc, v.data));

    var v2: c.FwKeycacheView = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_get(&kc, &k, &v2));
    try std.testing.expectEqual(v.data, v2.data);
    try std.testing.expectEqual(@as(u32, 1), render_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_put(&kc, v2.data));

    var hits: u32 = 0;
    var miss: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_stats(&kc, &hits, &miss, null));
    try std.testing.expectEqual(@as(u32, 1), hits);
    try std.testing.expectEqual(@as(u32, 1), miss);
}

test "keycache LRU eviction" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    render_calls = 0;
    var kc: c.FwKeycache = .{};
    var cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_init(&kc, &cfg));

    for (0..8) |i| {
        var k: Key = .{ .a = @intCast(i), .b = 0 };
        var v: c.FwKeycacheView = .{};
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_get(&kc, &k, &v));
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_put(&kc, v.data));
    }
    var ev: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_stats(&kc, null, null, &ev));
    try std.testing.expectEqual(@as(u32, 4), ev);

    const before = render_calls;
    var k0: Key = .{ .a = 0, .b = 0 };
    var v0: c.FwKeycacheView = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_get(&kc, &k0, &v0));
    try std.testing.expectEqual(before + 1, render_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_put(&kc, v0.data));

    const before2 = render_calls;
    var k7: Key = .{ .a = kc_tile_shared, .b = 0 };
    var v7: c.FwKeycacheView = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_get(&kc, &k7, &v7));
    try std.testing.expectEqual(before2, render_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_put(&kc, v7.data));
}

test "keycache pin protection" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var kc: c.FwKeycache = .{};
    var cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_init(&kc, &cfg));

    var pins: [t_cells]?[*]const u8 = undefined;
    for (0..t_cells) |i| {
        var k: Key = .{ .a = @intCast(i), .b = kc_tile_shared };
        var v: c.FwKeycacheView = .{};
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_get(&kc, &k, &v));
        pins[i] = v.data;
    }
    var kn: Key = .{ .a = kc_image_absent, .b = kc_tile_shared };
    var vn: c.FwKeycacheView = .{};
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.fw_keycache_get(&kc, &kn, &vn));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_put(&kc, pins[0]));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_get(&kc, &kn, &vn));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_put(&kc, vn.data));
    for (1..t_cells) |i| {
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_put(&kc, pins[i]));
    }
}

test "keycache render failure leaves cell cold" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var kc: c.FwKeycache = .{};
    var cfg = makeCfg();
    cfg.render = renderFail;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_init(&kc, &cfg));

    var k: Key = .{ .a = 1, .b = 2 };
    var v: c.FwKeycacheView = .{};
    try std.testing.expectEqual(c.k_ra8_err_timeout, c.fw_keycache_get(&kc, &k, &v));
    var miss: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_stats(&kc, null, &miss, null));
    try std.testing.expectEqual(@as(u32, 1), miss);

    render_calls = 0;
    cfg.render = renderOk;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_init(&kc, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_get(&kc, &k, &v));
    try std.testing.expectEqual(@as(u32, 1), render_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_put(&kc, v.data));
}

test "keycache without user descriptor" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var kc: c.FwKeycache = .{};
    var cfg = makeCfg();
    cfg.user_mem = null;
    cfg.user_bytes = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_init(&kc, &cfg));

    var k: Key = .{ .a = kc_image_b, .b = kc_tile_b };
    var v: c.FwKeycacheView = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_get(&kc, &k, &v));
    try std.testing.expect(v.user == null);
    try std.testing.expectEqual(@as(u8, 0xAB), v.data.?[0]);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_put(&kc, v.data));
}

test "keycache validation" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var kc: c.FwKeycache = .{};
    var cfg = makeCfg();
    var k: Key = .{ .a = 1, .b = 1 };
    var v: c.FwKeycacheView = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_keycache_init(null, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_keycache_init(&kc, null));

    var bad = makeCfg();
    bad.cell_count = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_keycache_init(&kc, &bad));

    bad = makeCfg();
    bad.key_bytes = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_keycache_init(&kc, &bad));

    bad = makeCfg();
    bad.user_bytes = @sizeOf(Dims);
    bad.user_mem = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_keycache_init(&kc, &bad));

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_init(&kc, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_keycache_get(null, &k, &v));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_keycache_get(&kc, null, &v));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_keycache_get(&kc, &k, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_keycache_put(&kc, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_keycache_put(&kc, @ptrCast(&cells[1])));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_get(&kc, &k, &v));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_keycache_put(&kc, v.data));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_keycache_put(&kc, v.data));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_keycache_stats(null, null, null, null));
}

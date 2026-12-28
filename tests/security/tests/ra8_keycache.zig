// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Verifies fw_keycache render-on-miss, hit, LRU eviction, pin protection,
//! render failure rollback, no-descriptor mode, and validation guards via the C ABI.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_mem = @import("fw_mem");
const fw_err = fw_core.err;
const kc_mod = fw_mem.keycache;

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
var test_meta: [t_cells]kc_mod.Cell = undefined;
var test_buckets: [t_buckets]i32 = @splat(0);
var render_calls: u32 = 0;

fn hostLogSink(_: ?*anyopaque, _: u8) callconv(.c) void {}

fn renderOk(_: ?*anyopaque, key: ?*const anyopaque, cell: ?[*]u8, cell_bytes: u32, user: ?*anyopaque) callconv(.c) fw_err.Err {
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
    return fw_err.ok;
}

fn renderFail(_: ?*anyopaque, _: ?*const anyopaque, _: ?[*]u8, _: u32, _: ?*anyopaque) callconv(.c) fw_err.Err {
    return fw_err.timeout;
}

fn makeCfg() kc_mod.Cfg {
    var cfg: kc_mod.Cfg = .{};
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
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    render_calls = 0;
    var kc: kc_mod.State = .{};
    var cfg = makeCfg();
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.init(&kc, &cfg));

    var k: Key = .{ .a = kc_image_a, .b = kc_tile_a };
    var v: kc_mod.View = .{};
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.get(&kc, std.mem.asBytes(&k), &v));
    try std.testing.expectEqual(@as(u8, 0x41), v.data.?[0]);
    try std.testing.expectEqual(@as(u8, 0x99), v.data.?[1]);
    try std.testing.expect(v.user != null);
    const d: *const Dims = @ptrCast(@alignCast(v.user.?));
    try std.testing.expectEqual(t_dim_w, d.w);
    try std.testing.expectEqual(t_dim_h, d.h);
    try std.testing.expectEqual(@as(u32, 1), render_calls);
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.put(&kc, v.data.?));

    var v2: kc_mod.View = .{};
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.get(&kc, std.mem.asBytes(&k), &v2));
    try std.testing.expectEqual(v.data, v2.data);
    try std.testing.expectEqual(@as(u32, 1), render_calls);
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.put(&kc, v2.data.?));

    var hits: u32 = 0;
    var miss: u32 = 0;
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.stats(&kc, &hits, &miss, null));
    try std.testing.expectEqual(@as(u32, 1), hits);
    try std.testing.expectEqual(@as(u32, 1), miss);
}

test "keycache LRU eviction" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    render_calls = 0;
    var kc: kc_mod.State = .{};
    var cfg = makeCfg();
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.init(&kc, &cfg));

    for (0..8) |i| {
        var k: Key = .{ .a = @intCast(i), .b = 0 };
        var v: kc_mod.View = .{};
        try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.get(&kc, std.mem.asBytes(&k), &v));
        try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.put(&kc, v.data.?));
    }
    var ev: u32 = 0;
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.stats(&kc, null, null, &ev));
    try std.testing.expectEqual(@as(u32, 4), ev);

    const before = render_calls;
    var k0: Key = .{ .a = 0, .b = 0 };
    var v0: kc_mod.View = .{};
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.get(&kc, std.mem.asBytes(&k0), &v0));
    try std.testing.expectEqual(before + 1, render_calls);
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.put(&kc, v0.data.?));

    const before2 = render_calls;
    var k7: Key = .{ .a = kc_tile_shared, .b = 0 };
    var v7: kc_mod.View = .{};
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.get(&kc, std.mem.asBytes(&k7), &v7));
    try std.testing.expectEqual(before2, render_calls);
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.put(&kc, v7.data.?));
}

test "keycache pin protection" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var kc: kc_mod.State = .{};
    var cfg = makeCfg();
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.init(&kc, &cfg));

    var pins: [t_cells]?[*]const u8 = undefined;
    for (0..t_cells) |i| {
        var k: Key = .{ .a = @intCast(i), .b = kc_tile_shared };
        var v: kc_mod.View = .{};
        try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.get(&kc, std.mem.asBytes(&k), &v));
        pins[i] = v.data;
    }
    var kn: Key = .{ .a = kc_image_absent, .b = kc_tile_shared };
    var vn: kc_mod.View = .{};
    try std.testing.expectEqual(fw_mem.Err.no_mem, kc_mod.get(&kc, std.mem.asBytes(&kn), &vn));
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.put(&kc, pins[0].?));
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.get(&kc, std.mem.asBytes(&kn), &vn));
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.put(&kc, vn.data.?));
    for (1..t_cells) |i| {
        try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.put(&kc, pins[i].?));
    }
}

test "keycache render failure leaves cell cold" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var kc: kc_mod.State = .{};
    var cfg = makeCfg();
    cfg.render = renderFail;
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.init(&kc, &cfg));

    var k: Key = .{ .a = 1, .b = 2 };
    var v: kc_mod.View = .{};
    try std.testing.expectEqual(fw_mem.Err.from(fw_err.timeout), kc_mod.get(&kc, std.mem.asBytes(&k), &v));
    var miss: u32 = 0;
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.stats(&kc, null, &miss, null));
    try std.testing.expectEqual(@as(u32, 1), miss);

    render_calls = 0;
    cfg.render = renderOk;
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.init(&kc, &cfg));
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.get(&kc, std.mem.asBytes(&k), &v));
    try std.testing.expectEqual(@as(u32, 1), render_calls);
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.put(&kc, v.data.?));
}

test "keycache without user descriptor" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var kc: kc_mod.State = .{};
    var cfg = makeCfg();
    cfg.user_mem = null;
    cfg.user_bytes = 0;
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.init(&kc, &cfg));

    var k: Key = .{ .a = kc_image_b, .b = kc_tile_b };
    var v: kc_mod.View = .{};
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.get(&kc, std.mem.asBytes(&k), &v));
    try std.testing.expect(v.user == null);
    try std.testing.expectEqual(@as(u8, 0xAB), v.data.?[0]);
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.put(&kc, v.data.?));
}

test "keycache validation" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var kc: kc_mod.State = .{};
    var cfg = makeCfg();
    var k: Key = .{ .a = 1, .b = 1 };
    var v: kc_mod.View = .{};

    var bad = makeCfg();
    bad.cell_count = 0;
    try std.testing.expectEqual(fw_mem.Err.invalid_size, kc_mod.init(&kc, &bad));

    bad = makeCfg();
    bad.key_bytes = 0;
    try std.testing.expectEqual(fw_mem.Err.invalid_size, kc_mod.init(&kc, &bad));

    bad = makeCfg();
    bad.user_bytes = @sizeOf(Dims);
    bad.user_mem = null;
    try std.testing.expectEqual(fw_mem.Err.null_ptr, kc_mod.init(&kc, &bad));

    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.init(&kc, &cfg));
    try std.testing.expectEqual(fw_mem.Err.null_ptr, kc_mod.put(&kc, null));
    try std.testing.expectEqual(fw_mem.Err.invalid_arg, kc_mod.put(&kc, @ptrCast(&cells[1])));
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.get(&kc, std.mem.asBytes(&k), &v));
    try std.testing.expectEqual(fw_mem.Err.ok, kc_mod.put(&kc, v.data.?));
    try std.testing.expectEqual(fw_mem.Err.invalid_arg, kc_mod.put(&kc, v.data.?));
    try std.testing.expectEqual(fw_mem.Err.null_ptr, kc_mod.stats(null, null, null, null));
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_imgdec_mux_carve.c`.

const std = @import("std");
const c = @import("c");

const k_pool_bytes: usize = 2048;
const k_small_budget: u32 = 128;
const k_big_budget: u32 = 512;
const k_strong_align: u32 = 32;
const k_fake_dim: u32 = 4096;
const k_fill_byte: u8 = 0x5A;

const FakeBackend = struct {
    formats: u32 = 0,
    pixels: u32 = 0,
    scratch: u32 = 0,
    @"align": u32 = 0,
};

fn internalFakeCaps(ctx: ?*anyopaque, out: [*c]c.ra8_imgdec_caps_t) callconv(.c) c.ra8_err_t {
    const be: *const FakeBackend = @ptrCast(@alignCast(ctx.?));
    out.*.formats = be.formats;
    out.*.pixels = be.pixels;
    out.*.scratch_bytes = be.scratch;
    out.*.scratch_align = be.@"align";
    out.*.dim_max = k_fake_dim;
    out.*.streams = false;
    return c.k_ra8_ok;
}

fn internalFakeDecode(
    ctx: ?*anyopaque,
    req: [*c]const c.ra8_imgdec_req_t,
    out: [*c]c.ra8_imgdec_image_t,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = req;
    _ = out;
    return c.k_ra8_err_not_supported;
}

const s_fake_iface: c.ra8_imgdec_iface_t = .{
    .get_caps = internalFakeCaps,
    .decode = internalFakeDecode,
};

var g_pool: [k_pool_bytes]u8 align(64) = @splat(0);

fn internalFreshArena(arena: *c.ra8_arena_t) !void {
    @memset(&g_pool, k_fill_byte);
    arena.* = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_init(arena, &g_pool, g_pool.len));
}

fn internalBuild(mux: *c.ra8_imgdec_mux_t, a: ?*FakeBackend, b: ?*FakeBackend) !void {
    mux.* = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_init(mux));
    if (a) |pa| {
        const dec: c.ra8_imgdec_t = .{ .iface = &s_fake_iface, .ctx = pa };
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_add(mux, &dec));
    }
    if (b) |pb| {
        const dec: c.ra8_imgdec_t = .{ .iface = &s_fake_iface, .ctx = pb };
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_add(mux, &dec));
    }
}

test "the set's budget is the peak member, not the sum and not the first" {
    var small: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_png,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .scratch = k_small_budget,
    };
    var big: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_webp,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .scratch = k_big_budget,
    };

    var mux: c.ra8_imgdec_mux_t = .{};
    try internalBuild(&mux, &small, &big);

    var bytes: u32 = 0;
    var align_out: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_scratch_budget(&mux, &bytes, &align_out));
    try std.testing.expectEqual(k_big_budget, bytes);
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_scratch_align), align_out);

    try internalBuild(&mux, &big, &small);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_scratch_budget(&mux, &bytes, &align_out));
    try std.testing.expectEqual(k_big_budget, bytes);
}

test "a member reporting align 0 has no preference, it does not weaken one" {
    var loud: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_png,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .scratch = k_small_budget,
        .@"align" = c.k_ra8_imgdec_scratch_align,
    };
    var quiet: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_webp,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .scratch = k_small_budget,
        .@"align" = 0,
    };

    var mux: c.ra8_imgdec_mux_t = .{};
    try internalBuild(&mux, &loud, &quiet);

    var bytes: u32 = 0;
    var align_out: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_scratch_budget(&mux, &bytes, &align_out));
    try std.testing.expectEqual(@as(u32, c.k_ra8_imgdec_scratch_align), align_out);
}

test "one carve funds whichever member the router picks" {
    var small: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_png,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .scratch = k_small_budget,
    };
    var big: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_webp,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .scratch = k_big_budget,
    };

    var mux: c.ra8_imgdec_mux_t = .{};
    try internalBuild(&mux, &small, &big);

    var arena: c.ra8_arena_t = .{};
    try internalFreshArena(&arena);

    var scratch: c.ra8_imgdec_scratch_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_carve(&mux, &arena, &scratch));
    try std.testing.expect(scratch.base != null);
    try std.testing.expectEqual(@as(usize, k_big_budget), scratch.cap);
    try std.testing.expectEqual(@as(usize, 0), scratch.live);

    const block = c.ra8_imgdec_scratch_alloc(&scratch, k_big_budget);
    try std.testing.expect(block != null);
}

test "a set that needs no scratch carves nothing and keeps the arena whole" {
    var free_a: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_png,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .scratch = 0,
    };
    var free_b: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_jpeg,
        .pixels = c.k_ra8_imgdec_pixel_rgb888,
        .scratch = 0,
    };

    var mux: c.ra8_imgdec_mux_t = .{};
    try internalBuild(&mux, &free_a, &free_b);

    var bytes: u32 = 0xFFFF;
    var align_out: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_scratch_budget(&mux, &bytes, &align_out));
    try std.testing.expectEqual(@as(u32, 0), bytes);

    var arena: c.ra8_arena_t = .{};
    try internalFreshArena(&arena);
    var before: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&arena, &before));

    var scratch: c.ra8_imgdec_scratch_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_carve(&mux, &arena, &scratch));
    try std.testing.expect(scratch.base == null);
    try std.testing.expectEqual(@as(usize, 0), scratch.cap);

    var after: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&arena, &after));
    try std.testing.expectEqual(before, after);
}

test "a member wanting more alignment than the contract gives is refused" {
    var picky: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_webp,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .scratch = k_small_budget,
        .@"align" = k_strong_align,
    };

    var mux: c.ra8_imgdec_mux_t = .{};
    try internalBuild(&mux, &picky, null);

    var bytes: u32 = 0;
    var align_out: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_scratch_budget(&mux, &bytes, &align_out));
    try std.testing.expectEqual(k_strong_align, align_out);

    var arena: c.ra8_arena_t = .{};
    try internalFreshArena(&arena);
    var before: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&arena, &before));

    var scratch: c.ra8_imgdec_scratch_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_imgdec_mux_carve(&mux, &arena, &scratch));
    try std.testing.expect(scratch.base == null);

    var after: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&arena, &after));
    try std.testing.expectEqual(before, after);
}

test "a peak the arena cannot fund is no_mem, and spends nothing" {
    var huge: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_webp,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .scratch = @as(u32, k_pool_bytes) * 2,
    };

    var mux: c.ra8_imgdec_mux_t = .{};
    try internalBuild(&mux, &huge, null);

    var arena: c.ra8_arena_t = .{};
    try internalFreshArena(&arena);
    var before: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&arena, &before));

    var scratch: c.ra8_imgdec_scratch_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_imgdec_mux_carve(&mux, &arena, &scratch));
    try std.testing.expect(scratch.base == null);

    var after: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&arena, &after));
    try std.testing.expectEqual(before, after);
}

test "an empty or absent set is refused before any arena is touched" {
    var one: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_png,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .scratch = k_small_budget,
    };

    var bytes: u32 = 0xFFFF;
    var align_out: u32 = 0xFFFF;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_mux_scratch_budget(null, &bytes, &align_out));
    try std.testing.expectEqual(@as(u32, 0), bytes);
    try std.testing.expectEqual(@as(u32, 0), align_out);

    var mux: c.ra8_imgdec_mux_t = .{};
    try internalBuild(&mux, &one, null);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_mux_scratch_budget(&mux, null, &align_out));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_mux_scratch_budget(&mux, &bytes, null));

    var empty: c.ra8_imgdec_mux_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_init(&empty));
    bytes = 0xFFFF;
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_imgdec_mux_scratch_budget(&empty, &bytes, &align_out),
    );
    try std.testing.expectEqual(@as(u32, 0), bytes);

    var arena: c.ra8_arena_t = .{};
    try internalFreshArena(&arena);
    var scratch: c.ra8_imgdec_scratch_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_mux_carve(&mux, null, &scratch));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_mux_carve(&mux, &arena, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_imgdec_mux_carve(null, &arena, &scratch));
    try std.testing.expect(scratch.base == null);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_imgdec_mux_carve(&empty, &arena, &scratch));
    try std.testing.expect(scratch.base == null);

    var after: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&arena, &after));
    try std.testing.expectEqual(@as(u32, k_pool_bytes), after);
}

test "the carved scratch rewinds between decodes instead of re-carving" {
    var big: FakeBackend = .{
        .formats = c.k_ra8_imgdec_format_webp,
        .pixels = c.k_ra8_imgdec_pixel_rgba8888,
        .scratch = k_big_budget,
    };

    var mux: c.ra8_imgdec_mux_t = .{};
    try internalBuild(&mux, &big, null);

    var arena: c.ra8_arena_t = .{};
    try internalFreshArena(&arena);

    var scratch: c.ra8_imgdec_scratch_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_mux_carve(&mux, &arena, &scratch));
    var after_carve: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&arena, &after_carve));

    for (0..3) |_| {
        const block = c.ra8_imgdec_scratch_alloc(&scratch, k_big_budget);
        try std.testing.expect(block != null);
        c.ra8_imgdec_scratch_free(&scratch, block);
        try std.testing.expectEqual(@as(usize, 0), scratch.live);
        try std.testing.expectEqual(@as(usize, 0), scratch.offset);

        var now: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&arena, &now));
        try std.testing.expectEqual(after_carve, now);
    }
}

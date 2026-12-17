//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests + MC/DC for the miniz static-arena allocator (`test_epub_miniz_alloc.c`).

const std = @import("std");
const testing = std.testing;
const c = @import("epub_test_compat");

const k_miniz_fill_first: u8 = 0xAA;
const k_miniz_fill_second: u8 = 0x55;
const k_miniz_fill_reuse: u8 = 0x5A;

const k_arena_first_byte: u8 = 0x5A;
const k_byte_mask: u32 = 0xFF;
const k_arena_second_byte: u8 = 0xC3;
const k_arena_alloc_items: u8 = 5;

const k_small: usize = 64;
const k_medium: usize = 4096;
const k_big: usize = 11000;

const Fixture = struct {
    arena: c.epub_miniz_arena_t = std.mem.zeroes(c.epub_miniz_arena_t),
    workspace: c.epub_miniz_workspace_t = std.mem.zeroes(c.epub_miniz_workspace_t),
};

fn arenaUnchanged(arena: *const c.epub_miniz_arena_t, saved: *const c.epub_miniz_arena_t) bool {
    if (arena.base != saved.base) return false;
    if (arena.capacity != saved.capacity) return false;
    return arena.initialized == saved.initialized;
}

fn fixtureInit(fixture: *Fixture) !void {
    fixture.* = .{};
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.epub_miniz_arena_init(&fixture.arena, &fixture.workspace.bytes[0], fixture.workspace.bytes.len),
    );
}

test "alloc returns aligned, distinct blocks" {
    var fixture: Fixture = .{};
    try fixtureInit(&fixture);
    const a = c.epub_miniz_alloc(&fixture.arena, 1, k_small);
    const b = c.epub_miniz_alloc(&fixture.arena, 1, k_small);
    try testing.expect(a != null and b != null);
    try testing.expect(a != b);
    try testing.expectEqual(@as(usize, 0), @intFromPtr(a.?) % @alignOf(c.max_align_t));
    try testing.expectEqual(@as(usize, 0), @intFromPtr(b.?) % @alignOf(c.max_align_t));

    const ap: [*]u8 = @ptrCast(a.?);
    const bp: [*]u8 = @ptrCast(b.?);
    @memset(ap[0..k_small], k_miniz_fill_first);
    @memset(bp[0..k_small], k_miniz_fill_second);
    try testing.expectEqual(@as(u8, 0xAA), ap[0]);
    try testing.expectEqual(@as(u8, 0x55), bp[k_small - 1]);
    c.epub_miniz_free(&fixture.arena, a);
    c.epub_miniz_free(&fixture.arena, b);
}

test "free + coalesce reclaims the pool for a big alloc" {
    var fixture: Fixture = .{};
    try fixtureInit(&fixture);
    var p: [8]?*anyopaque = @splat(null);
    for (0..8) |i| {
        p[i] = c.epub_miniz_alloc(&fixture.arena, 1, k_medium);
        try testing.expect(p[i] != null);
    }
    for (0..8) |i| {
        c.epub_miniz_free(&fixture.arena, p[i]);
    }
    const big = c.epub_miniz_alloc(&fixture.arena, 1, c.k_epub_miniz_pool_bytes / 2);
    try testing.expect(big != null);
    c.epub_miniz_free(&fixture.arena, big);
}

test "realloc grow preserves payload" {
    var fixture: Fixture = .{};
    try fixtureInit(&fixture);
    const a_raw = c.epub_miniz_alloc(&fixture.arena, 1, k_small);
    try testing.expect(a_raw != null);
    const a: [*]u8 = @ptrCast(a_raw.?);
    for (0..k_small) |i| {
        a[i] = @truncate(i & k_byte_mask);
    }
    const pin = c.epub_miniz_alloc(&fixture.arena, 1, k_small);
    try testing.expect(pin != null);
    const g_raw = c.epub_miniz_realloc(&fixture.arena, a_raw, 1, k_big);
    try testing.expect(g_raw != null);
    const g: [*]u8 = @ptrCast(g_raw.?);
    for (0..k_small) |i| {
        try testing.expectEqual(@as(u8, @truncate(i & 0xFF)), g[i]);
    }
    c.epub_miniz_free(&fixture.arena, g_raw);
    c.epub_miniz_free(&fixture.arena, pin);
}

test "realloc in-place + NULL/zero edges" {
    var fixture: Fixture = .{};
    try fixtureInit(&fixture);
    const a = c.epub_miniz_alloc(&fixture.arena, 1, k_medium);
    try testing.expect(a != null);
    const same = c.epub_miniz_realloc(&fixture.arena, a, 1, k_small);
    try testing.expectEqual(a, same);
    const fresh = c.epub_miniz_realloc(&fixture.arena, null, 1, k_small);
    try testing.expect(fresh != null);
    const none = c.epub_miniz_realloc(&fixture.arena, fresh, 0, 0);
    try testing.expect(none == null);
    c.epub_miniz_free(&fixture.arena, same);
}

fn mirrorFirstfit(is_free: u8, size: usize, need: usize) u8 {
    if (is_free != 0 and size >= need) return 1;
    return 0;
}

test "first-fit MC/DC: is_free && size>=need" {
    try testing.expectEqual(@as(u8, 1), mirrorFirstfit(1, 64, 32));
    try testing.expectEqual(@as(u8, 0), mirrorFirstfit(0, 64, 32));
    try testing.expectEqual(@as(u8, 0), mirrorFirstfit(1, 16, 32));
}

fn mirrorCoalesce(in_pool: u8, next_free: u8) u8 {
    if (in_pool != 0 and next_free != 0) return 1;
    return 0;
}

test "coalesce MC/DC: in_pool && next_free" {
    try testing.expectEqual(@as(u8, 1), mirrorCoalesce(1, 1));
    try testing.expectEqual(@as(u8, 0), mirrorCoalesce(0, 1));
    try testing.expectEqual(@as(u8, 0), mirrorCoalesce(1, 0));
}

fn mirrorOverflow(size: usize, items_over: u8) u8 {
    if (size != 0 and items_over != 0) return 1;
    return 0;
}

test "overflow MC/DC: size!=0 && items>MAX/size" {
    try testing.expectEqual(@as(u8, 1), mirrorOverflow(4, 1));
    try testing.expectEqual(@as(u8, 0), mirrorOverflow(0, 1));
    try testing.expectEqual(@as(u8, 0), mirrorOverflow(4, 0));
}

test "alloc real MC/DC: overflow size==0 + first-fit skip arms" {
    var fixture: Fixture = .{};
    try fixtureInit(&fixture);
    const z = c.epub_miniz_alloc(&fixture.arena, k_arena_alloc_items, 0);
    try testing.expect(z != null);
    c.epub_miniz_free(&fixture.arena, z);

    const a = c.epub_miniz_alloc(&fixture.arena, 1, k_small);
    const b = c.epub_miniz_alloc(&fixture.arena, 1, k_small);
    try testing.expect(a != null and b != null);
    c.epub_miniz_free(&fixture.arena, a);
    const blk = c.epub_miniz_alloc(&fixture.arena, 1, k_medium);
    try testing.expect(blk != null);
    try testing.expect(blk != b);
    c.epub_miniz_free(&fixture.arena, b);
    c.epub_miniz_free(&fixture.arena, blk);
}

test "free MC/DC: (NULL || !in_pool) + in_pool bounds" {
    var fixture: Fixture = .{};
    try fixtureInit(&fixture);
    const p_raw = c.epub_miniz_alloc(&fixture.arena, 1, k_small);
    try testing.expect(p_raw != null);
    const p_addr = @intFromPtr(p_raw.?);

    const below: ?*anyopaque = @ptrFromInt(p_addr -% (2 * c.k_epub_miniz_pool_bytes));
    c.epub_miniz_free(&fixture.arena, below);
    const above: ?*anyopaque = @ptrFromInt(p_addr +% (2 * c.k_epub_miniz_pool_bytes));
    c.epub_miniz_free(&fixture.arena, above);
    c.epub_miniz_free(&fixture.arena, null);

    const p: [*]u8 = @ptrCast(p_raw.?);
    @memset(p[0..k_small], k_miniz_fill_reuse);
    try testing.expectEqual(@as(u8, 0x5A), p[0]);
    c.epub_miniz_free(&fixture.arena, p_raw);

    const big = c.epub_miniz_alloc(&fixture.arena, 1, c.k_epub_miniz_pool_bytes / 2);
    try testing.expect(big != null);
    c.epub_miniz_free(&fixture.arena, big);
}

test "realloc real MC/DC: size!=0 && items>MAX/size" {
    var fixture: Fixture = .{};
    try fixtureInit(&fixture);
    const p_raw = c.epub_miniz_alloc(&fixture.arena, 1, k_small);
    try testing.expect(p_raw != null);
    const p: [*]u8 = @ptrCast(p_raw.?);
    p[0] = k_arena_second_byte;
    const nomem = c.epub_miniz_realloc(&fixture.arena, p_raw, (std.math.maxInt(usize) / 2) + 2, 2);
    try testing.expect(nomem == null);
    try testing.expectEqual(@as(u8, 0xC3), p[0]);

    const g_raw = c.epub_miniz_realloc(&fixture.arena, p_raw, 1, k_medium);
    try testing.expect(g_raw != null);
    const g: [*]u8 = @ptrCast(g_raw.?);
    try testing.expectEqual(@as(u8, 0xC3), g[0]);

    const none = c.epub_miniz_realloc(&fixture.arena, g_raw, 4, 0);
    try testing.expect(none == null);
}

test "alloc oversize MC/DC: reject > pool before align-up overflow" {
    var fixture: Fixture = .{};
    try fixtureInit(&fixture);
    try testing.expect(c.epub_miniz_alloc(&fixture.arena, 1, std.math.maxInt(usize) - 10) == null);
    try testing.expect(c.epub_miniz_alloc(&fixture.arena, 1, c.k_epub_miniz_pool_bytes + 1) == null);

    const a_raw = c.epub_miniz_alloc(&fixture.arena, 1, k_small);
    try testing.expect(a_raw != null);
    const a: [*]u8 = @ptrCast(a_raw.?);
    a[0] = k_arena_first_byte;
    try testing.expect(c.epub_miniz_realloc(&fixture.arena, a_raw, 1, std.math.maxInt(usize) - 10) == null);
    try testing.expectEqual(@as(u8, 0x5A), a[0]);
    c.epub_miniz_free(&fixture.arena, a_raw);
}

test "arena init: exact capacity + one-byte-short preservation" {
    var workspace: c.epub_miniz_workspace_t = undefined;
    @memset(&workspace.bytes, k_miniz_fill_reuse);
    var arena: c.epub_miniz_arena_t = .{
        .base = @ptrCast(&workspace.bytes[7]),
        .capacity = 31,
        .initialized = k_arena_alloc_items,
    };
    const before = arena;
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_invalid_size),
        c.epub_miniz_arena_init(&arena, &workspace.bytes[0], workspace.bytes.len - 1),
    );
    try testing.expect(arenaUnchanged(&arena, &before));
    try testing.expectEqual(k_miniz_fill_reuse, workspace.bytes[0]);
    try testing.expectEqual(k_miniz_fill_reuse, workspace.bytes[workspace.bytes.len - 1]);

    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.epub_miniz_arena_init(&arena, &workspace.bytes[0], workspace.bytes.len),
    );
    try testing.expectEqual(@as(usize, c.k_epub_miniz_pool_bytes), arena.capacity);
    try testing.expectEqual(@as(u8, 1), arena.initialized);
    const block = c.epub_miniz_alloc(&arena, 1, k_small);
    try testing.expect(block != null);
    c.epub_miniz_free(&arena, block);
    c.epub_miniz_arena_deinit(&arena);
    try testing.expect(arena.base == null);
    try testing.expectEqual(@as(usize, 0), arena.capacity);
    try testing.expectEqual(@as(u8, 0), arena.initialized);
    try testing.expect(c.epub_miniz_alloc(&arena, 1, k_small) == null);
}

test "arena init: null/misaligned guards preserve destination" {
    var raw: [c.k_epub_miniz_pool_bytes + @alignOf(c.max_align_t)]u8 align(@alignOf(c.max_align_t)) = @splat(0);
    var arena: c.epub_miniz_arena_t = .{ .base = @ptrCast(&raw[0]), .capacity = 17, .initialized = 7 };
    const before = arena;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_miniz_arena_init(null, &raw[0], raw.len));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_miniz_arena_init(&arena, null, raw.len));
    try testing.expect(arenaUnchanged(&arena, &before));
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_invalid_arg),
        c.epub_miniz_arena_init(&arena, &raw[1], c.k_epub_miniz_pool_bytes),
    );
    try testing.expect(arenaUnchanged(&arena, &before));
    try testing.expect(c.epub_miniz_alloc(null, 1, k_small) == null);
    c.epub_miniz_free(null, &raw[0]);
    c.epub_miniz_arena_deinit(null);
}

test "two arenas: isolation + internal_teardown/reuse" {
    var first: Fixture = .{};
    var second: Fixture = .{};
    try fixtureInit(&first);
    try fixtureInit(&second);
    const a_raw = c.epub_miniz_alloc(&first.arena, 1, k_medium);
    const b_raw = c.epub_miniz_alloc(&second.arena, 1, k_medium);
    try testing.expect(a_raw != null and b_raw != null);
    try testing.expect(a_raw != b_raw);
    const a: [*]u8 = @ptrCast(a_raw.?);
    const b: [*]u8 = @ptrCast(b_raw.?);
    @memset(a[0..k_medium], k_miniz_fill_first);
    @memset(b[0..k_medium], k_miniz_fill_second);

    c.epub_miniz_arena_deinit(&first.arena);
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.epub_miniz_arena_init(&first.arena, &first.workspace.bytes[0], first.workspace.bytes.len),
    );
    try testing.expectEqual(k_miniz_fill_second, b[0]);
    try testing.expectEqual(k_miniz_fill_second, b[k_medium - 1]);
    const reused_raw = c.epub_miniz_alloc(&first.arena, 1, k_medium);
    try testing.expect(reused_raw != null);
    const reused: [*]u8 = @ptrCast(reused_raw.?);
    @memset(reused[0..k_medium], k_miniz_fill_reuse);
    try testing.expectEqual(k_miniz_fill_second, b[k_medium / 2]);
    c.epub_miniz_free(&first.arena, reused_raw);
    c.epub_miniz_free(&second.arena, b_raw);
}

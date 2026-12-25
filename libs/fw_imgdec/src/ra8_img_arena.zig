//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The stb_image allocator hooks (RA8FW-1238): the module-global bound slot
//! the single-TU stb decoder reaches its bump arena through, ported from
//! apps/shared_libs/fw_reflow/src/ra8_img_arena.c.
//!
//! stb_image_impl.c builds as one TU with no context to carry a user pointer
//! through, so its STBI_MALLOC / STBI_FREE / STBI_REALLOC_SIZED macros call
//! these five entry points and the app binds its arena before decoding. The
//! hooks are pure forwarding: the bump logic lives one door down in
//! internal/scratch.zig (RA8FW-308), and a zero-size request reserves one
//! byte so stb never sees a null from a "successful" allocation.

const scratch_mod = @import("internal/scratch.zig");

pub const Scratch = @import("internal/types.zig").Scratch;
const Err = @import("internal/vocab.zig").Err;

/// The reserve `fw_imgdec_scratch_alloc` refuses (zero bytes) becomes a
/// one-byte block, so a zero-size stb request still returns a non-null pointer.
pub const zero_request_bytes: usize = 1;

/// The arena stb allocates from, bound with `ra8_img_arena_bind`.
var s_arena: ?*Scratch = null;

pub export fn ra8_img_arena_bind(arena: ?*Scratch) callconv(.c) void {
    s_arena = arena;
    if (arena) |a| {
        if (a.base) |base| {
            if (scratch_mod.init(a, base[0..a.cap]) != Err.ok) scratch_mod.reset(a);
        } else {
            scratch_mod.reset(a);
        }
    }
}

pub export fn ra8_img_arena_unbind() callconv(.c) void {
    s_arena = null;
}

pub export fn ra8_img_arena_malloc(bytes: usize) callconv(.c) ?*anyopaque {
    const want = if (bytes == 0) zero_request_bytes else bytes;
    const arena = s_arena orelse return null;
    return @ptrCast(scratch_mod.alloc(arena, want));
}

pub export fn ra8_img_arena_free(ptr: ?*anyopaque) callconv(.c) void {
    const arena = s_arena orelse return;
    scratch_mod.free(arena, @ptrCast(ptr));
}

pub export fn ra8_img_arena_realloc_sized(
    ptr: ?*anyopaque,
    old_bytes: usize,
    new_bytes: usize,
) callconv(.c) ?*anyopaque {
    if (new_bytes == 0) {
        ra8_img_arena_free(ptr);
        return ra8_img_arena_malloc(0);
    }
    const arena = s_arena orelse return null;
    return @ptrCast(scratch_mod.realloc(arena, @ptrCast(ptr), old_bytes, new_bytes));
}

const std = @import("std");
const test_sut = @This();

test "bind routes malloc into the bound arena" {
    test_sut.ra8_img_arena_unbind();
    defer test_sut.ra8_img_arena_unbind();

    var store: [64]u8 = undefined;
    var arena = Scratch{};
    arena.base = &store;
    arena.cap = store.len;

    test_sut.ra8_img_arena_bind(&arena);
    const block = test_sut.ra8_img_arena_malloc(16);
    try std.testing.expect(block != null);
    const bytes: [*]u8 = @ptrCast(block.?);
    const store_addr = @intFromPtr(&store);
    try std.testing.expect(@intFromPtr(bytes) >= store_addr);
    try std.testing.expect(@intFromPtr(bytes) < store_addr + store.len);
    try std.testing.expectEqual(@as(usize, 1), arena.live);
}

test "malloc before a bind returns null" {
    test_sut.ra8_img_arena_unbind();
    defer test_sut.ra8_img_arena_unbind();

    try std.testing.expect(test_sut.ra8_img_arena_malloc(8) == null);
    try std.testing.expect(test_sut.ra8_img_arena_realloc_sized(null, 0, 8) == null);
    test_sut.ra8_img_arena_free(null);
}

test "zero-size request reserves one byte" {
    test_sut.ra8_img_arena_unbind();
    defer test_sut.ra8_img_arena_unbind();

    var store: [16]u8 = undefined;
    var arena = Scratch{};
    arena.base = &store;
    arena.cap = store.len;

    test_sut.ra8_img_arena_bind(&arena);
    const block = test_sut.ra8_img_arena_malloc(0);
    try std.testing.expect(block != null);
    // The one-byte reserve still takes a whole 16-byte-aligned step.
    try std.testing.expectEqual(@as(usize, 16), arena.offset);
}

test "unbind clears the slot so nothing hands out after it" {
    test_sut.ra8_img_arena_unbind();
    defer test_sut.ra8_img_arena_unbind();

    var store: [64]u8 = undefined;
    var arena = Scratch{};
    arena.base = &store;
    arena.cap = store.len;

    test_sut.ra8_img_arena_bind(&arena);
    test_sut.ra8_img_arena_unbind();
    try std.testing.expect(test_sut.ra8_img_arena_malloc(8) == null);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
}

test "realloc grows by copying then rewinds when the copy frees the last block" {
    test_sut.ra8_img_arena_unbind();
    defer test_sut.ra8_img_arena_unbind();

    var store: [64]u8 = undefined;
    var arena = Scratch{};
    arena.base = &store;
    arena.cap = store.len;

    test_sut.ra8_img_arena_bind(&arena);
    const first = test_sut.ra8_img_arena_malloc(8);
    try std.testing.expect(first != null);
    const first_bytes: [*]u8 = @ptrCast(first.?);
    @memset(first_bytes[0..8], 0xAB);

    const grown = test_sut.ra8_img_arena_realloc_sized(first, 8, 32);
    try std.testing.expect(grown != null);
    const grown_bytes: [*]u8 = @ptrCast(grown.?);
    try std.testing.expectEqualSlices(u8, first_bytes[0..8], grown_bytes[0..8]);
    // The old block released, so with one live block the cursor rewinds and
    // the copy re-reserves from the top: the whole buffer still fits.
    try std.testing.expectEqual(@as(usize, 1), arena.live);

    const shrunk = test_sut.ra8_img_arena_realloc_sized(grown, 32, 4);
    try std.testing.expect(shrunk != null);
    try std.testing.expectEqual(@as(usize, 1), arena.live);
}

test "realloc to zero reserves one byte instead of returning null" {
    test_sut.ra8_img_arena_unbind();
    defer test_sut.ra8_img_arena_unbind();

    var store: [64]u8 = undefined;
    var arena = Scratch{};
    arena.base = &store;
    arena.cap = store.len;

    test_sut.ra8_img_arena_bind(&arena);
    const first = test_sut.ra8_img_arena_malloc(8);
    try std.testing.expect(first != null);
    const shrunk = test_sut.ra8_img_arena_realloc_sized(first, 8, 0);
    try std.testing.expect(shrunk != null);
}

test "bind of an unusable arena leaves the hooks refusing" {
    test_sut.ra8_img_arena_unbind();
    defer test_sut.ra8_img_arena_unbind();

    var empty = Scratch{};
    test_sut.ra8_img_arena_bind(&empty);
    try std.testing.expect(test_sut.ra8_img_arena_malloc(8) == null);

    var full = Scratch{ .cap = 8 };
    test_sut.ra8_img_arena_bind(&full);
    try std.testing.expect(test_sut.ra8_img_arena_malloc(8) == null);
}

test "malloc overflow returns null and failed realloc preserves live count" {
    test_sut.ra8_img_arena_unbind();
    defer test_sut.ra8_img_arena_unbind();

    var store: [64]u8 = undefined;
    var arena = Scratch{ .base = &store, .cap = store.len };
    test_sut.ra8_img_arena_bind(&arena);

    try std.testing.expect(test_sut.ra8_img_arena_malloc(std.math.maxInt(usize)) == null);
    const first = test_sut.ra8_img_arena_malloc(16);
    try std.testing.expect(first != null);
    try std.testing.expect(test_sut.ra8_img_arena_realloc_sized(first, 16, 128) == null);
    try std.testing.expectEqual(@as(usize, 1), arena.live);

    test_sut.ra8_img_arena_bind(null);
    try std.testing.expect(test_sut.ra8_img_arena_malloc(8) == null);
}

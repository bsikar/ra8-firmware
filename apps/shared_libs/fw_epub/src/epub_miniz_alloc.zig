//! Caller-owned bounded-arena allocator for miniz, ported from
//! src/epub_miniz_alloc.c (RA8FW-1167). Semantics and error paths match the
//! C TU exactly: first-fit over one caller-owned workspace, in-band block
//! headers, free coalescing on every free, realloc preserving the original
//! block when a grow cannot be satisfied. No global arena and no host heap
//! fallback exist. The inc/ header stays the contract for the C side.

const std = @import("std");

// ---- ra8_err_t (`fw_core` error codes) --------------
const ra8_err_t = u16;
pub const k_ra8_ok: ra8_err_t = 0;
pub const k_ra8_err_invalid_arg: ra8_err_t = 0x103;
pub const k_ra8_err_invalid_size: ra8_err_t = 0x105;
pub const k_ra8_err_null_ptr: ra8_err_t = 0x504;

// ---- arena geometry (epub_miniz_alloc.h) -----------------------------------
pub const k_epub_miniz_pool_bytes = 163840;

/// alignof(max_align_t): 16 on the 64-bit SysV hosts, 8 under AAPCS32.
pub const k_priv_align = if (@sizeOf(usize) == 8) 16 else 8;

/// alignof(max_align_t)-aligned storage for one miniz arena.
const epub_miniz_workspace_t = extern struct {
    bytes: [k_epub_miniz_pool_bytes]u8 align(k_priv_align),
};

pub const epub_miniz_arena_t = extern struct {
    base: ?[*]u8,
    capacity: usize,
    initialized: u8,
};

/// Header prefixing every arena block.
const priv_blk_t = extern struct {
    size: usize,
    is_free: usize,
};

pub const k_priv_hdr_bytes = ((@sizeOf(priv_blk_t) + k_priv_align - 1) / k_priv_align) * k_priv_align;
pub const k_priv_blk_free: usize = 1;
pub const k_priv_blk_used: usize = 0;
const k_priv_walk_max = k_epub_miniz_pool_bytes / (k_priv_hdr_bytes + k_priv_align);

comptime {
    if ((k_epub_miniz_pool_bytes % k_priv_align) != 0)
        @compileError("miniz workspace size must be a whole number of aligned cells");
    if (@sizeOf(epub_miniz_workspace_t) != k_epub_miniz_pool_bytes)
        @compileError("public miniz workspace must have exact advertised capacity");
}

// ---- private helpers -------------------------------------------------------

/// Convert an optional pointer to its integer address (0 for null).
fn internal_pointer_address(pointer: ?*const anyopaque) usize {
    const p = pointer orelse return 0;
    return @intFromPtr(p);
}

/// Validate an arena descriptor before using caller-owned storage: lifecycle,
/// exact capacity, backing pointer, and alignment. Pure, touches nothing.
pub fn internal_ready(arena: ?*const epub_miniz_arena_t) bool {
    const a = arena orelse return false;
    if (a.initialized != 1) return false;
    const base = a.base orelse return false;
    if (a.capacity != k_epub_miniz_pool_bytes) return false;
    return (@intFromPtr(base) % k_priv_align) == 0;
}

/// Safely decode an opaque miniz callback handle into an aligned arena pointer.
fn arenaFromOpaque(opaque_: ?*anyopaque) ?*epub_miniz_arena_t {
    const raw = opaque_ orelse return null;
    if (!std.mem.isAligned(@intFromPtr(raw), @alignOf(epub_miniz_arena_t))) return null;
    return @ptrCast(@alignCast(raw));
}

/// Cast a byte offset to an aligned block header, or null if the arena is
/// unbound or the offset cannot hold a header within capacity.
pub fn internal_cell_at(arena: *const epub_miniz_arena_t, off: usize) ?*priv_blk_t {
    const base_ptr = arena.base orelse return null;
    if (off > arena.capacity or (arena.capacity - off) < k_priv_hdr_bytes) return null;
    const base = @intFromPtr(base_ptr);
    if ((off % k_priv_align) != 0) return null;
    return @ptrFromInt(base + off);
}

/// Address of the payload immediately following the block header.
fn internal_payload(block: *const priv_blk_t) usize {
    return @intFromPtr(block) + k_priv_hdr_bytes;
}

/// Header for an allocation payload address.
pub fn internal_header(arena: *const epub_miniz_arena_t, address: *anyopaque) *priv_blk_t {
    _ = arena;
    const payload = @intFromPtr(address);
    return @ptrFromInt(payload - k_priv_hdr_bytes);
}

/// Validate a block header lies within `[base, end)` and return the next block
/// address, or null if header metadata is corrupted or reaches `end`.
fn internal_next_checked(block: *const priv_blk_t, end: usize) ?*priv_blk_t {
    const blk_addr = @intFromPtr(block);
    if (blk_addr >= end or (end - blk_addr) < k_priv_hdr_bytes) return null;
    const payload = blk_addr + k_priv_hdr_bytes;
    if (block.size > (end - payload)) return null;
    const next_addr = payload + block.size;
    if (next_addr >= end or (end - next_addr) < k_priv_hdr_bytes) return null;
    if ((next_addr % k_priv_align) != 0) return null;
    return @ptrFromInt(next_addr);
}

/// Whether an address lies in the payload-bearing arena range. Rejects
/// inactive arenas, excludes the header-only prefix and the one-past byte,
/// and never dereferences the candidate address.
pub fn internal_in_pool(arena: ?*const epub_miniz_arena_t, address: ?*const anyopaque) bool {
    const a = arena orelse return false;
    const addr = address orelse return false;
    if (!internal_ready(a)) return false;
    const base_ptr = a.base orelse return false;
    const value = @intFromPtr(addr);
    const base = @intFromPtr(base_ptr);
    const first = base + k_priv_hdr_bytes;
    const end = base + a.capacity;
    return (value >= first) and (value < end);
}

/// Align a pool-bounded request upward to a complete arena cell.
fn internal_align_up(bytes: usize) usize {
    const mask: usize = k_priv_align - 1;
    return (bytes + mask) & ~mask;
}

/// Validate and multiply a miniz count/size request exactly once.
fn internal_request_bytes(items: usize, size: usize, out_bytes: *usize) bool {
    if ((size != 0) and (items > (std.math.maxInt(usize) / size))) return false;
    const bytes = items * size;
    if (bytes > k_epub_miniz_pool_bytes) return false;
    out_bytes.* = bytes;
    return true;
}

/// Split a block when its remainder can hold another allocation; unusably
/// small tails stay inside the live block.
fn internal_split(arena: *const epub_miniz_arena_t, block: *priv_blk_t, need: usize) void {
    _ = arena;
    const remainder_min = k_priv_hdr_bytes + k_priv_align;
    if (block.size < need or (block.size - need) < remainder_min) return;
    const rem_addr = internal_payload(block) + need;
    const remainder: *priv_blk_t = @ptrFromInt(rem_addr);
    remainder.size = block.size - need - k_priv_hdr_bytes;
    remainder.is_free = k_priv_blk_free;
    block.size = need;
}

/// Merge all adjacent free blocks in the arena without moving live payload
/// bytes. The fixed walk guard bounds behavior if metadata is corrupted.
fn internal_coalesce(arena: *const epub_miniz_arena_t) void {
    const base_ptr = arena.base orelse return;
    const end = @intFromPtr(base_ptr) + arena.capacity;
    var block = internal_cell_at(arena, 0) orelse return;
    var guard: usize = 0;
    while (guard < k_priv_walk_max) : (guard += 1) {
        const blk_addr = @intFromPtr(block);
        if (blk_addr >= end or (end - blk_addr) < k_priv_hdr_bytes) break;
        if (block.size > (end - internal_payload(block))) break;
        if (block.is_free == k_priv_blk_free) {
            var merge_guard: usize = 0;
            while (merge_guard < k_priv_walk_max) : (merge_guard += 1) {
                const next = internal_next_checked(block, end) orelse break;
                if (next.is_free != k_priv_blk_free) break;
                const next_payload = internal_payload(next);
                if (next.size > (end - next_payload)) break;
                block.size += k_priv_hdr_bytes + next.size;
            }
        }
        block = internal_next_checked(block, end) orelse break;
    }
}

// ---- public API (epub_miniz_alloc.h) ---------------------------------------

/// Initialise or reset a miniz arena over caller-owned storage.
pub export fn epub_miniz_arena_init(arena: ?*epub_miniz_arena_t, workspace: ?*anyopaque, workspace_bytes: usize) callconv(.c) ra8_err_t {
    const a = arena orelse return k_ra8_err_null_ptr;
    const ws = workspace orelse return k_ra8_err_null_ptr;
    if (workspace_bytes < k_epub_miniz_pool_bytes) return k_ra8_err_invalid_size;
    if ((@intFromPtr(ws) % k_priv_align) != 0) return k_ra8_err_invalid_arg;
    const next = epub_miniz_arena_t{
        .base = @ptrCast(ws),
        .capacity = k_epub_miniz_pool_bytes,
        .initialized = 1,
    };
    // The head block lives at offset 0 of the caller's workspace, which is
    // exactly what internal_cell_at(&next, 0) computes.
    const head: *priv_blk_t = @ptrFromInt(@intFromPtr(ws));
    head.size = next.capacity - k_priv_hdr_bytes;
    head.is_free = k_priv_blk_free;
    a.* = next;
    return k_ra8_ok;
}

/// Invalidate an arena descriptor after miniz has released its blocks.
pub export fn epub_miniz_arena_deinit(arena: ?*epub_miniz_arena_t) callconv(.c) void {
    if (arena) |a| {
        a.* = std.mem.zeroes(epub_miniz_arena_t);
    }
}

/// miniz-compatible allocator (mz_alloc_func): first-fit over the free list,
/// max_align_t aligned, NULL on overflow of items*size or pool exhaustion.
pub export fn epub_miniz_alloc(opaque_: ?*anyopaque, items: usize, size: usize) callconv(.c) ?*anyopaque {
    const a = arenaFromOpaque(opaque_) orelse return null;
    if (!internal_ready(a)) return null;
    const base_ptr = a.base orelse return null;
    var bytes: usize = 0;
    if (!internal_request_bytes(items, size, &bytes)) return null;
    var need = internal_align_up(bytes);
    if (need == 0) need = k_priv_align;
    const end = @intFromPtr(base_ptr) + a.capacity;
    var block = internal_cell_at(a, 0) orelse return null;
    var guard: usize = 0;
    while (guard < k_priv_walk_max) : (guard += 1) {
        const blk_addr = @intFromPtr(block);
        if (blk_addr >= end or (end - blk_addr) < k_priv_hdr_bytes) break;
        if (block.size > (end - internal_payload(block))) break;
        if ((block.is_free == k_priv_blk_free) and (block.size >= need)) {
            internal_split(a, block, need);
            block.is_free = k_priv_blk_used;
            return @ptrFromInt(internal_payload(block));
        }
        block = internal_next_checked(block, end) orelse break;
    }
    return null;
}

/// miniz-compatible free (mz_free_func): mark the block free and coalesce.
/// A NULL address, invalid arena, or pointer outside that arena is ignored.
pub export fn epub_miniz_free(opaque_: ?*anyopaque, address: ?*anyopaque) callconv(.c) void {
    const a = arenaFromOpaque(opaque_) orelse return;
    const addr = address orelse return;
    if (!internal_in_pool(a, addr)) return;
    const block = internal_header(a, addr);
    block.is_free = k_priv_blk_free;
    internal_coalesce(a);
}

/// miniz-compatible realloc (mz_realloc_func): alloc on NULL, free and NULL on
/// a zero-byte request, in place when the block already fits, otherwise move
/// the original payload bytes to the fresh block and free the old one.
pub export fn epub_miniz_realloc(opaque_: ?*anyopaque, address: ?*anyopaque, items: usize, size: usize) callconv(.c) ?*anyopaque {
    const addr = address orelse return epub_miniz_alloc(opaque_, items, size);
    const a = arenaFromOpaque(opaque_) orelse return null;
    if (!internal_in_pool(a, addr)) return null;
    const base_ptr = a.base orelse return null;
    var bytes: usize = 0;
    if (!internal_request_bytes(items, size, &bytes)) return null;
    const need = internal_align_up(bytes);
    if (need == 0) {
        epub_miniz_free(opaque_, addr);
        return null;
    }
    const block = internal_header(a, addr);
    const end = @intFromPtr(base_ptr) + a.capacity;
    if (block.size > (end - @intFromPtr(addr))) return null;
    if (block.size >= need) return addr;
    const moved = epub_miniz_alloc(opaque_, items, size) orelse return null;
    const dst: [*]u8 = @ptrCast(moved);
    const src: [*]const u8 = @ptrCast(addr);
    @memcpy(dst[0..block.size], src[0..block.size]);
    epub_miniz_free(opaque_, addr);
    return moved;
}

// ---- tests (self-contained: the TU has no externs, so the tests drive a
// real workspace end to end) --------------------------------------------------

const testing = std.testing;

var t_workspace: [k_epub_miniz_pool_bytes]u8 align(16) = undefined;

var t_arena: epub_miniz_arena_t = undefined;

fn t_init() !void {
    const err = epub_miniz_arena_init(&t_arena, &t_workspace, t_workspace.len);
    try std.testing.expectEqual(k_ra8_ok, err);
}

test "init resets the workspace to one free block; deinit zeroes the descriptor" {
    defer _ = &t_workspace;
    try t_init();
    defer epub_miniz_arena_deinit(&t_arena);
    try std.testing.expectEqual(k_epub_miniz_pool_bytes, t_arena.capacity);
    try std.testing.expectEqual(@as(u8, 1), t_arena.initialized);
    const head = internal_cell_at(&t_arena, 0) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(k_epub_miniz_pool_bytes - k_priv_hdr_bytes, head.size);
    try std.testing.expectEqual(k_priv_blk_free, head.is_free);
    epub_miniz_arena_deinit(&t_arena);
    try std.testing.expectEqual(@as(usize, 0), t_arena.capacity);
    try std.testing.expectEqual(@as(u8, 0), t_arena.initialized);
    try std.testing.expect(t_arena.base == null);
    try std.testing.expect(!internal_ready(&t_arena));
}

test "init rejects null, short, and misaligned workspaces without touching them" {
    var arena: epub_miniz_arena_t = undefined;
    try std.testing.expectEqual(k_ra8_err_null_ptr, epub_miniz_arena_init(null, &t_workspace, t_workspace.len));
    try std.testing.expectEqual(k_ra8_err_null_ptr, epub_miniz_arena_init(&arena, null, t_workspace.len));
    try std.testing.expectEqual(k_ra8_err_invalid_size, epub_miniz_arena_init(&arena, &t_workspace, t_workspace.len - 1));
    const mis: *[k_epub_miniz_pool_bytes]u8 = @ptrFromInt((@intFromPtr(&t_workspace)) + 1);
    try std.testing.expectEqual(k_ra8_err_invalid_arg, epub_miniz_arena_init(&arena, mis, mis.len));
}

test "alloc/free round trip reuses the first block" {
    try t_init();
    defer epub_miniz_arena_deinit(&t_arena);
    const p = epub_miniz_alloc(&t_arena, 1, 1) orelse return error.TestUnexpectedResult;
    try std.testing.expect((@intFromPtr(p) % k_priv_align) == 0);
    try std.testing.expect(internal_in_pool(&t_arena, p));
    const head = internal_cell_at(&t_arena, 0) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(k_priv_blk_used, head.is_free);
    const q = epub_miniz_alloc(&t_arena, 0, 1) orelse return error.TestUnexpectedResult;
    try std.testing.expect(@intFromPtr(q) > @intFromPtr(p));
    epub_miniz_free(&t_arena, p);
    const r = epub_miniz_alloc(&t_arena, 1, 1) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@intFromPtr(p), @intFromPtr(r));
    epub_miniz_free(&t_arena, q);
    epub_miniz_free(&t_arena, r);
    const whole = internal_cell_at(&t_arena, 0) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(k_epub_miniz_pool_bytes - k_priv_hdr_bytes, whole.size);
}

test "first-fit splits and coalesces adjacent free blocks" {
    try t_init();
    defer epub_miniz_arena_deinit(&t_arena);
    const a = epub_miniz_alloc(&t_arena, 64, 1) orelse return error.TestUnexpectedResult;
    const b = epub_miniz_alloc(&t_arena, 64, 1) orelse return error.TestUnexpectedResult;
    const c = epub_miniz_alloc(&t_arena, 64, 1) orelse return error.TestUnexpectedResult;
    const ha = internal_header(&t_arena, a);
    try std.testing.expectEqual(@as(usize, 64), ha.size);
    epub_miniz_free(&t_arena, a);
    try std.testing.expectEqual(k_priv_blk_free, ha.is_free);
    // a's hole is the first fit; its 64-byte payload is reused whole.
    const again = epub_miniz_alloc(&t_arena, 64, 1) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@intFromPtr(a), @intFromPtr(again));
    // free everything; coalescing must rebuild one whole-pool block.
    epub_miniz_free(&t_arena, b);
    epub_miniz_free(&t_arena, c);
    epub_miniz_free(&t_arena, again);
    const head = internal_cell_at(&t_arena, 0) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(k_epub_miniz_pool_bytes - k_priv_hdr_bytes, head.size);
}

test "realloc grow moves and preserves the payload, then frees the old block" {
    try t_init();
    defer epub_miniz_arena_deinit(&t_arena);
    const p = epub_miniz_alloc(&t_arena, 32, 1) orelse return error.TestUnexpectedResult;
    const old: [*]u8 = @ptrCast(p);
    for (0..32) |i| old[i] = @intCast(i & 0xFF);
    const q = epub_miniz_realloc(&t_arena, p, 128, 1) orelse return error.TestUnexpectedResult;
    try std.testing.expect(@intFromPtr(q) != @intFromPtr(p));
    const moved: [*]const u8 = @ptrCast(q);
    for (0..32) |i| try std.testing.expectEqual(@as(u8, @intCast(i & 0xFF)), moved[i]);
    // The old block was freed and coalesced, so first-fit hands it back.
    const back = epub_miniz_alloc(&t_arena, 32, 1) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@intFromPtr(p), @intFromPtr(back));
}

test "realloc shrinks in place and treats a zero-byte request as free" {
    try t_init();
    defer epub_miniz_arena_deinit(&t_arena);
    const p = epub_miniz_alloc(&t_arena, 64, 1) orelse return error.TestUnexpectedResult;
    const shrunk = epub_miniz_realloc(&t_arena, p, 32, 1) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@intFromPtr(p), @intFromPtr(shrunk));
    // items*size == 0 frees the block and returns null.
    try std.testing.expect(epub_miniz_realloc(&t_arena, p, 0, 1) == null);
    const head = internal_cell_at(&t_arena, 0) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(k_priv_blk_free, head.is_free);
    // NULL address: realloc allocates.
    const q = epub_miniz_realloc(&t_arena, null, 16, 1);
    try std.testing.expect(q != null);
    epub_miniz_free(&t_arena, q);
}

test "bad requests are rejected and foreign pointers are ignored" {
    try t_init();
    defer epub_miniz_arena_deinit(&t_arena);
    // Overflow of items*size.
    try std.testing.expect(epub_miniz_alloc(&t_arena, std.math.maxInt(usize), 2) == null);
    // Request larger than the whole pool.
    try std.testing.expect(epub_miniz_alloc(&t_arena, 1, k_epub_miniz_pool_bytes + 1) == null);
    // Free of a foreign pointer or null changes nothing.
    epub_miniz_free(&t_arena, @as(?*anyopaque, @ptrCast(&t_arena)));
    epub_miniz_free(&t_arena, null);
    const head = internal_cell_at(&t_arena, 0) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(k_epub_miniz_pool_bytes - k_priv_hdr_bytes, head.size);
    // Realloc on a foreign pointer fails.
    try std.testing.expect(epub_miniz_realloc(&t_arena, @as(?*anyopaque, @ptrCast(&t_arena)), 8, 1) == null);
    // Dead arena rejects everything.
    var dead: epub_miniz_arena_t = undefined;
    epub_miniz_arena_deinit(&dead);
    try std.testing.expect(epub_miniz_alloc(&dead, 1, 1) == null);
}

test "exhaustion then full recovery" {
    try t_init();
    defer epub_miniz_arena_deinit(&t_arena);
    var blocks: [256]?*anyopaque = @splat(null);
    var count: usize = 0;
    while (count < blocks.len) : (count += 1) {
        const p = epub_miniz_alloc(&t_arena, 4096, 1) orelse break;
        blocks[count] = p;
    }
    try std.testing.expect(count > 0);
    // The pool is not an exact multiple of the 4096-byte stride, so the fill
    // loop leaves a live tail block: drain it before true exhaustion.
    while (count < blocks.len) {
        const p = epub_miniz_alloc(&t_arena, 1, 1) orelse break;
        blocks[count] = p;
        count += 1;
    }
    try std.testing.expect(epub_miniz_alloc(&t_arena, 1, 1) == null);
    for (blocks[0..count]) |p| epub_miniz_free(&t_arena, p);
    // One whole-pool block survives the coalesce after the drain.
    const whole = epub_miniz_alloc(&t_arena, 1, k_epub_miniz_pool_bytes - k_priv_hdr_bytes) orelse return error.TestUnexpectedResult;
    epub_miniz_free(&t_arena, whole);
}

test "in_pool null address, misaligned opaque arena, and corrupt block header fail safely" {
    try t_init();
    defer epub_miniz_arena_deinit(&t_arena);
    try std.testing.expect(!internal_in_pool(&t_arena, null));
    try std.testing.expect(!internal_in_pool(null, null));

    var raw: [64]u8 align(16) = @splat(0);
    const bad_opaque: *anyopaque = @ptrCast(&raw[1]);
    try std.testing.expect(epub_miniz_alloc(bad_opaque, 16, 1) == null);
    try std.testing.expect(epub_miniz_realloc(bad_opaque, &raw[0], 16, 1) == null);
    epub_miniz_free(bad_opaque, &raw[0]);

    const head = internal_cell_at(&t_arena, 0) orelse return error.TestUnexpectedResult;
    head.size = std.math.maxInt(usize);
    try std.testing.expect(epub_miniz_alloc(&t_arena, 16, 1) == null);
}

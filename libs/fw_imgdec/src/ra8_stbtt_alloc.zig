//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The stb_truetype allocator hooks (RA8FW-1239): the static glyph-scratch
//! arena the STBTT_malloc / STBTT_free macros reach through, ported from
//! apps/shared_libs/fw_reflow/src/ra8_stbtt_alloc.c.
//!
//! The macros carry no context parameter, so the hooks keep the file-global
//! backing store: a static arena composed statically over the
//! shared scratch contract (RA8FW-308), with no bind point and no lazy init,
//! because the `stbtt_*` compatibility layer invokes these hooks directly.

const builtin = @import("builtin");

const abi = @import("internal/types.zig");
const scratch_mod = @import("internal/scratch.zig");

const Scratch = abi.Scratch;

/// Allocation alignment, bytes: the shared scratch contract's
/// `k_ra8_imgdec_scratch_align`. A comptime check pins this equality.
/// static_assert; the comptime check below keeps the two honest here.
pub const align_bytes: usize = scratch_mod.Limits.alignment;

/// 3x the 32 KiB worst case: the densest printable-ASCII glyph ('@') of the
/// bundled Literata face at the library's maximum font size accumulates
/// ~32 KiB of stb scratch within a single rasterisation. The margin covers a
/// heavier face or a larger glyph.
pub const arena_bytes: usize = 96 * 1024;

/// What a zero-byte request reserves, so two zero-byte blocks never alias the
/// next real allocation.
pub const zero_request_bytes: usize = 1;

comptime {
    if (align_bytes != 16) @compileError("stb_truetype scratch alignment must match the shared contract (16)");
}

const on_target = builtin.target.os.tag == .freestanding;

/// Backing store for all stb_truetype scratch. Placed in `.sdram_data` on
/// freestanding target builds and ordinary static storage on host test builds
/// (Mach-O rejects bare section names).
const storage = if (on_target) struct {
    pub var buf: [arena_bytes]u8 align(align_bytes) linksection(".sdram_data") = undefined;
} else struct {
    pub var buf: [arena_bytes]u8 align(align_bytes) = undefined;
};

/// The arena, composed statically rather than through scratch init: the hooks
/// are invoked through the `stbtt_*` allocator ABI with no bind point to run an init from, and
/// these are exactly the field values init writes for a fresh store.
var s_scratch: Scratch = .{ .base = &storage.buf, .cap = arena_bytes };

/// Allocate `bytes` of glyph scratch from the static arena. A zero-byte
/// request reserves one aligned slot rather than being refused, so a
/// zero-byte block is still an address of its own. Returns null when the
/// request does not fit the remaining capacity; stb_truetype tolerates that
/// and skips the offending glyph.
pub export fn ra8_stbtt_malloc(bytes: usize) callconv(.c) ?*anyopaque {
    const want = if (bytes == 0) zero_request_bytes else bytes;
    return @ptrCast(scratch_mod.alloc(&s_scratch, want));
}

/// Release one block; the arena fully drains (the cursor rewinds to the base)
/// when the last live block goes, which is the shared scratch's auto-reset.
pub export fn ra8_stbtt_free(ptr: ?*anyopaque) callconv(.c) void {
    scratch_mod.free(&s_scratch, @ptrCast(ptr));
}

/// Worst-case arena high-water mark observed since boot, in bytes.
pub export fn ra8_stbtt_alloc_high_water() callconv(.c) usize {
    return scratch_mod.highWater(&s_scratch);
}

const std = @import("std");
const test_sut = @This();

test "malloc hands out aligned blocks inside the arena" {
    const block = test_sut.ra8_stbtt_malloc(64);
    try std.testing.expect(block != null);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(block.?) % test_sut.align_bytes);
    test_sut.ra8_stbtt_free(block);
}

test "zero request reserves its own aligned slot" {
    const first = test_sut.ra8_stbtt_malloc(0);
    const second = test_sut.ra8_stbtt_malloc(0);
    try std.testing.expect(first != null);
    try std.testing.expect(second != null);
    try std.testing.expect(@intFromPtr(first.?) != @intFromPtr(second.?));
    test_sut.ra8_stbtt_free(first);
    test_sut.ra8_stbtt_free(second);
}

test "null free is ignored" {
    test_sut.ra8_stbtt_free(null);
}

test "drain rewinds: freeing every block returns the cursor to the base" {
    const a = test_sut.ra8_stbtt_malloc(32);
    const b = test_sut.ra8_stbtt_malloc(32);
    try std.testing.expect(a != null and b != null);
    // stb frees composite-glyph buffers out of LIFO order; drain a first.
    test_sut.ra8_stbtt_free(a);
    test_sut.ra8_stbtt_free(b);
    const again = test_sut.ra8_stbtt_malloc(32);
    try std.testing.expect(again != null);
    try std.testing.expectEqual(@intFromPtr(a.?), @intFromPtr(again.?));
    test_sut.ra8_stbtt_free(again);
}

test "exhaustion returns null and the arena recovers on drain" {
    var blocks: [test_sut.arena_bytes / test_sut.align_bytes + 2]?*anyopaque = undefined;
    var count: usize = 0;
    while (count < blocks.len) : (count += 1) {
        blocks[count] = test_sut.ra8_stbtt_malloc(test_sut.align_bytes);
        if (blocks[count] == null) break;
    }
    try std.testing.expect(count < blocks.len);
    for (blocks[0..count]) |block| test_sut.ra8_stbtt_free(block);
    const back = test_sut.ra8_stbtt_malloc(16);
    try std.testing.expect(back != null);
    test_sut.ra8_stbtt_free(back);
}

test "high water never decreases" {
    const before = test_sut.ra8_stbtt_alloc_high_water();
    const block = test_sut.ra8_stbtt_malloc(test_sut.align_bytes * 4);
    try std.testing.expect(block != null);
    try std.testing.expect(test_sut.ra8_stbtt_alloc_high_water() >= before);
    test_sut.ra8_stbtt_free(block);
}

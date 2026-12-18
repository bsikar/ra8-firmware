//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package root for `fw_mem`: exposes the stateless allocator,
//! page-cache, stream, object-source, glyph-atlas, and tile-cache modules
//! without exporting C symbols.

const std = @import("std");

pub const arena = @import("internal/arena.zig");
pub const glyph_atlas = @import("internal/glyph_atlas.zig");
pub const keycache = @import("internal/keycache.zig");
pub const slab = @import("internal/slab.zig");
pub const tile_cache = @import("internal/tile_cache.zig");
pub const tile_geometry = @import("internal/tile_geometry.zig");
pub const vmem = @import("internal/vmem.zig");
pub const vmem_stream = @import("internal/vmem_stream.zig");
pub const vocab = @import("internal/vocab.zig");
pub const vsource = @import("internal/vsource.zig");

pub const Err = vocab.Err;
pub const Slab = slab.Slab;
pub const SlabLimits = vocab.SlabLimits;

/// Shared keycache engine binding for `Atlas`, `Pages`, and `Tiles`.
pub const Engine = struct {
    pub fn init(state: *keycache.State, cfg: *const keycache.Cfg) Err {
        return keycache.init(state, cfg);
    }

    pub fn get(state: *keycache.State, key: anytype, out_view: *keycache.View) Err {
        return keycache.get(state, std.mem.asBytes(key), out_view);
    }

    pub fn put(state: *keycache.State, data: [*]const u8) Err {
        return keycache.put(state, data);
    }

    pub fn prefetch(state: *keycache.State, key: anytype) Err {
        return keycache.prefetch(state, std.mem.asBytes(key));
    }

    pub fn stats(
        state: *const keycache.State,
        out_hits: ?*u32,
        out_misses: ?*u32,
        out_evictions: ?*u32,
    ) Err {
        return keycache.stats(state, out_hits, out_misses, out_evictions);
    }
};

pub const Atlas = glyph_atlas.Atlas(Engine);
pub const Pages = vmem.Vmem(Engine);
pub const Tiles = tile_cache.Cache(Engine);

/// Stream-cache adapter over `Pages`.
pub const StreamCache = struct {
    pub fn get(vm: ?*vmem.State, object_id: u32, offset: u64, frame_bytes: u32) vmem_stream.Frame {
        const cache = vm orelse return .{ .failed = .null_ptr };
        var page: ?*anyopaque = null;
        const err = Pages.get(cache, object_id, offset, &page);
        if (err != .ok) return .{ .failed = err };
        const frame = page orelse return .{ .failed = .null_ptr };
        return .{ .page = @as([*]const u8, @ptrCast(frame))[0..frame_bytes] };
    }

    pub fn put(vm: ?*vmem.State, page: []const u8) Err {
        const cache = vm orelse return .null_ptr;
        return Pages.put(cache, page.ptr);
    }
};

/// `vmem.LoaderFn` callback backed by `vsource.Registry`.
pub fn vsourceLoader(
    ctx: ?*anyopaque,
    object_id: u32,
    offset: u64,
    frame: ?[*]u8,
    frame_bytes: u32,
) callconv(.c) u16 {
    const self: *const vsource.Registry = @ptrCast(@alignCast(ctx orelse
        return Err.null_ptr.code()));
    const dst = frame orelse return Err.null_ptr.code();
    return vsource.load(self, object_id, offset, dst[0..frame_bytes]).code();
}

pub const abi = struct {
    pub extern fn ra8_slab_init(handle: ?*slab.Slab, buffer: ?*anyopaque, buffer_bytes: u32, cell_bytes: u32) callconv(.c) u16;
    pub extern fn ra8_slab_alloc(handle: ?*slab.Slab, out_cell: ?*?*anyopaque) callconv(.c) u16;
    pub extern fn ra8_slab_free(handle: ?*slab.Slab, cell: ?*anyopaque) callconv(.c) u16;
    pub extern fn ra8_slab_stats(handle: ?*const slab.Slab, out_free: ?*u32, out_total: ?*u32) callconv(.c) u16;
    pub extern fn fw_arena_carve(handle: ?*anyopaque, bytes: u32, alignment: u32, out_ptr: ?*?*anyopaque) callconv(.c) u16;
    pub extern fn fw_arena_remaining(handle: ?*const anyopaque, out_remaining: ?*u32) callconv(.c) u16;
    pub extern fn fw_tile_cache_init(tc: ?*anyopaque, cfg: ?*const tile_cache.Cfg) callconv(.c) u16;
    pub extern fn fw_tile_cache_get(tc: ?*anyopaque, key: ?*const tile_cache.Key, out_tile: ?*tile_cache.Tile) callconv(.c) u16;
    pub extern fn fw_tile_cache_put(tc: ?*anyopaque, pixels: ?[*]const u8) callconv(.c) u16;
    pub extern fn fw_tile_cache_prefetch_pan(tc: ?*anyopaque, req: ?*const tile_cache.PrefetchReq, out_warmed: ?*u16) callconv(.c) u16;
    pub extern fn ra8_tile_rect_of_pixels(px: u32, py: u32, pw: u32, ph: u32, tile_w: u16, tile_h: u16, tile_cols: u16, tile_rows: u16, out: ?*tile_cache.Rect) callconv(.c) u16;

    pub extern fn fw_vmem_init(vm: ?*anyopaque, cfg: ?*const anyopaque) callconv(.c) u16;
    pub extern fn fw_vmem_stream_init(st: ?*anyopaque, vm: ?*anyopaque, object_id: u32, size: u64) callconv(.c) u16;
    pub extern fn fw_vmem_stream_read(ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: u32, out_read: ?*u32) callconv(.c) u16;

    pub extern fn ra8_vsource_init(vs: ?*anyopaque, objs: ?*anyopaque, cap: u32) callconv(.c) u16;
    pub extern fn ra8_vsource_add_paged(
        vs: ?*anyopaque,
        read: ?*const fn (?*anyopaque, u64, [*]u8, u32) callconv(.c) u16,
        ctx: ?*anyopaque,
        base: u64,
        size: u64,
        out_id: ?*u32,
    ) callconv(.c) u16;
    pub extern fn ra8_vsource_loader(ctx: ?*anyopaque, key: ?*const anyopaque, frame_dst: ?[*]u8, frame_bytes: u32) callconv(.c) u16;
};

// --- tests ---

test {
    _ = arena;
    _ = glyph_atlas;
    _ = keycache;
    _ = @import("internal/keycache_index.zig");
    _ = @import("internal/keycache_list.zig");
    _ = @import("internal/keycache_policy.zig");
    _ = slab;
    _ = tile_cache;
    _ = tile_geometry;
    _ = vmem;
    _ = vmem_stream;
    _ = vocab;
    _ = vsource;
}

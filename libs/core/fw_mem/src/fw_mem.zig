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
pub const Error = vocab.Error;
pub const PagedReader = vsource.PagedReader;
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

/// Direct pure-Zig wrappers preserving the legacy `fw_mem.abi.*` surface
/// without any `extern fn` link-time bindings.
pub const abi = struct {
    pub fn ra8_slab_init(handle: ?*slab.Slab, buffer: ?*anyopaque, buffer_bytes: u32, cell_bytes: u32) u16 {
        const self = handle orelse return Err.null_ptr.code();
        const pool = buffer orelse return Err.null_ptr.code();
        return slab.init(self, @ptrCast(pool), buffer_bytes, cell_bytes).code();
    }

    pub fn ra8_slab_alloc(handle: ?*slab.Slab, out_cell: ?*?*anyopaque) u16 {
        const self = handle orelse return Err.null_ptr.code();
        const dst = out_cell orelse return Err.null_ptr.code();
        return slab.alloc(self, dst).code();
    }

    pub fn ra8_slab_free(handle: ?*slab.Slab, cell: ?*anyopaque) u16 {
        const self = handle orelse return Err.null_ptr.code();
        const target = cell orelse return Err.null_ptr.code();
        return slab.free(self, target).code();
    }

    pub fn ra8_slab_stats(handle: ?*const slab.Slab, out_free: ?*u32, out_total: ?*u32) u16 {
        const self = handle orelse return Err.null_ptr.code();
        return slab.stats(self, out_free, out_total).code();
    }

    pub fn fw_arena_init(handle: ?*arena.Arena, base: ?*anyopaque, size: u32) u16 {
        const self = handle orelse return Err.null_ptr.code();
        const region = base orelse return Err.null_ptr.code();
        return arena.init(self, @ptrCast(region), size).code();
    }

    pub fn fw_arena_carve(handle: ?*anyopaque, bytes: u32, alignment: u32, out_ptr: ?*?*anyopaque) u16 {
        const self: *arena.Arena = @ptrCast(@alignCast(handle orelse return Err.null_ptr.code()));
        const dst = out_ptr orelse return Err.null_ptr.code();
        return arena.carve(self, bytes, alignment, dst).code();
    }

    pub fn fw_arena_remaining(handle: ?*const anyopaque, out_remaining: ?*u32) u16 {
        const self: *const arena.Arena = @ptrCast(@alignCast(handle orelse return Err.null_ptr.code()));
        const dst = out_remaining orelse return Err.null_ptr.code();
        dst.* = arena.remaining(self);
        return Err.ok.code();
    }

    pub fn fw_arena_high_water(handle: ?*const arena.Arena, out_high_water: ?*u32) u16 {
        const self = handle orelse return Err.null_ptr.code();
        const dst = out_high_water orelse return Err.null_ptr.code();
        dst.* = arena.highWater(self);
        return Err.ok.code();
    }

    pub fn fw_arena_reset(handle: ?*arena.Arena) u16 {
        const self = handle orelse return Err.null_ptr.code();
        arena.reset(self);
        return Err.ok.code();
    }

    pub fn fw_tile_cache_init(tc: ?*anyopaque, cfg: ?*const tile_cache.Cfg) u16 {
        const self: *Tiles = @ptrCast(@alignCast(tc orelse return Err.null_ptr.code()));
        const config = cfg orelse return Err.null_ptr.code();
        return self.init(config).code();
    }

    pub fn fw_tile_cache_get(tc: ?*anyopaque, key: ?*const tile_cache.Key, out_tile: ?*tile_cache.Tile) u16 {
        const self: *Tiles = @ptrCast(@alignCast(tc orelse return Err.null_ptr.code()));
        const k = key orelse return Err.null_ptr.code();
        const dst = out_tile orelse return Err.null_ptr.code();
        switch (self.get(k)) {
            .tile => |tile| {
                dst.* = tile;
                return Err.ok.code();
            },
            .failed => |err| return err.code(),
        }
    }

    pub fn fw_tile_cache_put(tc: ?*anyopaque, pixels: ?[*]const u8) u16 {
        const self: *Tiles = @ptrCast(@alignCast(tc orelse return Err.null_ptr.code()));
        const data = pixels orelse return Err.null_ptr.code();
        return self.put(data).code();
    }

    pub fn fw_tile_cache_prefetch_pan(tc: ?*anyopaque, req: ?*const tile_cache.PrefetchReq, out_warmed: ?*u16) u16 {
        const self: *Tiles = @ptrCast(@alignCast(tc orelse return Err.null_ptr.code()));
        const request = req orelse return Err.null_ptr.code();
        if (out_warmed) |dst| dst.* = 0;
        switch (self.prefetchPan(request)) {
            .warmed => |count| {
                if (out_warmed) |dst| dst.* = count;
                return Err.ok.code();
            },
            .failed => |err| return err.code(),
        }
    }

    pub fn fw_vmem_init(vm: ?*anyopaque, cfg: ?*const anyopaque) u16 {
        const self: *vmem.State = @ptrCast(@alignCast(vm orelse return Err.null_ptr.code()));
        const config: *const vmem.Cfg = @ptrCast(@alignCast(cfg orelse return Err.null_ptr.code()));
        return Pages.init(self, config).code();
    }

    pub fn fw_vmem_stream_init(st: ?*anyopaque, vm: ?*anyopaque, object_id: u32, size: u64) u16 {
        const self: *vmem_stream.Stream = @ptrCast(@alignCast(st orelse return Err.null_ptr.code()));
        const cache: *vmem.State = @ptrCast(@alignCast(vm orelse return Err.null_ptr.code()));
        return vmem_stream.init(self, cache, object_id, size).code();
    }

    pub fn fw_vmem_stream_read(ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: u32, out_read: ?*u32) u16 {
        const copied = out_read orelse return Err.null_ptr.code();
        copied.* = 0;
        const self: *vmem_stream.Stream = @ptrCast(@alignCast(ctx orelse return Err.null_ptr.code()));
        const dst = buf orelse return Err.null_ptr.code();
        const bytes = @as([*]u8, @ptrCast(dst))[0..len];
        const result = vmem_stream.readChecked(StreamCache, self, offset, bytes);
        copied.* = result.copied;
        return result.err.code();
    }

    pub fn ra8_vsource_init(vs: ?*anyopaque, objs: ?*anyopaque, cap: u32) u16 {
        const self: *vsource.Registry = @ptrCast(@alignCast(vs orelse return Err.null_ptr.code()));
        const slots: [*]vsource.Obj = @ptrCast(@alignCast(objs orelse return Err.null_ptr.code()));
        if (cap == 0) return Err.invalid_size.code();
        return vsource.init(self, slots[0..cap]).code();
    }

    pub fn ra8_vsource_add_paged(
        vs: ?*anyopaque,
        read: ?vsource.ReadFn,
        ctx: ?*anyopaque,
        base: u64,
        size: u64,
        out_id: ?*u32,
    ) u16 {
        const self: *vsource.Registry = @ptrCast(@alignCast(vs orelse return Err.null_ptr.code()));
        const backing = read orelse return Err.null_ptr.code();
        const dst = out_id orelse return Err.null_ptr.code();
        return vsource.addPaged(self, backing, ctx, base, size, dst).code();
    }

    pub fn ra8_vsource_loader(ctx: ?*anyopaque, key: ?*const anyopaque, frame_dst: ?[*]u8, frame_bytes: u32) u16 {
        const k: *const vmem.Key = @ptrCast(@alignCast(key orelse return Err.null_ptr.code()));
        return vsourceLoader(ctx, k.object_id, k.page_offset, frame_dst, frame_bytes);
    }
};

test {
    _ = arena;
    _ = glyph_atlas;
    _ = keycache;
    _ = slab;
    _ = tile_cache;
    _ = tile_geometry;
    _ = vmem;
    _ = vmem_stream;
    _ = vocab;
    _ = vsource;
}

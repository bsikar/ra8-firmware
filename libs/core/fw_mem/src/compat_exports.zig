//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI compatibility export table for `fw_mem` symbols still
//! linked by external C-ABI callers (`tests/support/zig/*`, `examples/*`).
//! Scheduled for deletion in W5C once all callers use `@import("fw_mem")`.

const fw_mem = @import("fw_mem.zig");
const arena = fw_mem.arena;
const glyph_atlas = fw_mem.glyph_atlas;
const keycache = fw_mem.keycache;
const slab = fw_mem.slab;
const tile_cache = fw_mem.tile_cache;
const vmem = fw_mem.vmem;
const vmem_stream = fw_mem.vmem_stream;
const vsource = fw_mem.vsource;

const Err = fw_mem.Err;
const Atlas = fw_mem.Atlas;
const Pages = fw_mem.Pages;
const Tiles = fw_mem.Tiles;
const Cache = fw_mem.StreamCache;

// fw_arena

export fn fw_arena_init(handle: ?*arena.Arena, base: ?*anyopaque, size: u32) u16 {
    return fw_mem.abi.fw_arena_init(handle, base, size);
}

export fn fw_arena_carve(
    handle: ?*arena.Arena,
    bytes: u32,
    alignment: u32,
    out_ptr: ?*?*anyopaque,
) u16 {
    return fw_mem.abi.fw_arena_carve(handle, bytes, alignment, out_ptr);
}

export fn fw_arena_remaining(handle: ?*const arena.Arena, out_remaining: ?*u32) u16 {
    return fw_mem.abi.fw_arena_remaining(handle, out_remaining);
}

export fn fw_arena_carve_all(
    handle: ?*arena.Arena,
    slots: ?[*]const arena.Slot,
    slot_count: u32,
) u16 {
    const self = handle orelse return Err.null_ptr.code();
    const table = slots orelse return Err.null_ptr.code();
    if (slot_count == 0 or slot_count > arena.Limits.slot_cap) return Err.invalid_arg.code();
    return arena.carveAll(self, table[0..slot_count]).code();
}

export fn fw_arena_carve_remaining(
    handle: ?*arena.Arena,
    alignment: u32,
    out_ptr: ?*?*anyopaque,
    out_size: ?*u32,
) u16 {
    const self = handle orelse return Err.null_ptr.code();
    const dst = out_ptr orelse return Err.null_ptr.code();
    const size = out_size orelse return Err.null_ptr.code();
    return arena.carveRemaining(self, alignment, dst, size).code();
}

export fn fw_arena_high_water(handle: ?*const arena.Arena, out_high_water: ?*u32) u16 {
    return fw_mem.abi.fw_arena_high_water(handle, out_high_water);
}

export fn fw_arena_reset(handle: ?*arena.Arena) u16 {
    return fw_mem.abi.fw_arena_reset(handle);
}

// ra8_slab

export fn ra8_slab_init(
    handle: ?*slab.Slab,
    buffer: ?*anyopaque,
    buffer_bytes: u32,
    cell_bytes: u32,
) u16 {
    return fw_mem.abi.ra8_slab_init(handle, buffer, buffer_bytes, cell_bytes);
}

export fn ra8_slab_alloc(handle: ?*slab.Slab, out_cell: ?*?*anyopaque) u16 {
    return fw_mem.abi.ra8_slab_alloc(handle, out_cell);
}

export fn ra8_slab_free(handle: ?*slab.Slab, cell: ?*anyopaque) u16 {
    return fw_mem.abi.ra8_slab_free(handle, cell);
}

export fn ra8_slab_stats(handle: ?*const slab.Slab, out_free: ?*u32, out_total: ?*u32) u16 {
    return fw_mem.abi.ra8_slab_stats(handle, out_free, out_total);
}

// fw_vmem_stream

export fn fw_vmem_stream_init(
    handle: ?*vmem_stream.Stream,
    vm: ?*vmem.State,
    object_id: u32,
    size: u64,
) u16 {
    return fw_mem.abi.fw_vmem_stream_init(handle, vm, object_id, size);
}

export fn fw_vmem_stream_read_checked(
    handle: ?*vmem_stream.Stream,
    offset: u64,
    buf: ?*anyopaque,
    len: u32,
    out_read: ?*u32,
) u16 {
    const copied = out_read orelse return Err.null_ptr.code();
    copied.* = 0;
    const self = handle orelse return Err.null_ptr.code();
    const dst = buf orelse return Err.null_ptr.code();
    const bytes = @as([*]u8, @ptrCast(dst))[0..len];
    const result = vmem_stream.readChecked(Cache, self, offset, bytes);
    copied.* = result.copied;
    return result.err.code();
}

export fn fw_vmem_stream_read(
    ctx: ?*anyopaque,
    offset: u64,
    buf: ?*anyopaque,
    len: u32,
    out_read: ?*u32,
) u16 {
    return fw_mem.abi.fw_vmem_stream_read(ctx, offset, buf, len, out_read);
}

// fw_keycache

fn keyBytes(state: *const keycache.State, key: *const anyopaque) []const u8 {
    return @as([*]const u8, @ptrCast(key))[0..state.cfg.key_bytes];
}

export fn fw_keycache_init(kc: ?*keycache.State, cfg: ?*const keycache.Cfg) u16 {
    const self = kc orelse return Err.null_ptr.code();
    const config = cfg orelse return Err.null_ptr.code();
    return keycache.init(self, config).code();
}

export fn fw_keycache_get(
    kc: ?*keycache.State,
    key: ?*const anyopaque,
    out_view: ?*keycache.View,
) u16 {
    const self = kc orelse return Err.null_ptr.code();
    const k = key orelse return Err.null_ptr.code();
    const dst = out_view orelse return Err.null_ptr.code();
    return keycache.get(self, keyBytes(self, k), dst).code();
}

export fn fw_keycache_put(kc: ?*keycache.State, data: ?[*]const u8) u16 {
    const self = kc orelse return Err.null_ptr.code();
    const d = data orelse return Err.null_ptr.code();
    return keycache.put(self, d).code();
}

export fn fw_keycache_stats(
    kc: ?*const keycache.State,
    out_hits: ?*u32,
    out_misses: ?*u32,
    out_evictions: ?*u32,
) u16 {
    const self = kc orelse return Err.null_ptr.code();
    return keycache.stats(self, out_hits, out_misses, out_evictions).code();
}

// fw_vmem

export fn fw_vmem_init(handle: ?*vmem.State, cfg: ?*const vmem.Cfg) u16 {
    return fw_mem.abi.fw_vmem_init(handle, cfg);
}

export fn fw_vmem_get(
    handle: ?*vmem.State,
    object_id: u32,
    offset: u64,
    out_page: ?*?*anyopaque,
) u16 {
    const self = handle orelse return Err.null_ptr.code();
    const dst = out_page orelse return Err.null_ptr.code();
    return Pages.get(self, object_id, offset, dst).code();
}

export fn fw_vmem_stats(
    handle: ?*const vmem.State,
    out_hits: ?*u32,
    out_misses: ?*u32,
    out_evictions: ?*u32,
) u16 {
    const self = handle orelse return Err.null_ptr.code();
    return Pages.stats(self, out_hits, out_misses, out_evictions).code();
}

// fw_glyph_atlas

export fn fw_glyph_atlas_init(handle: ?*Atlas, cfg: ?*const glyph_atlas.Cfg) u16 {
    const self = handle orelse return Err.null_ptr.code();
    const config = cfg orelse return Err.null_ptr.code();
    return self.init(config).code();
}

export fn fw_glyph_atlas_get(
    handle: ?*Atlas,
    key: ?*const glyph_atlas.Key,
    out_glyph: ?*glyph_atlas.Glyph,
) u16 {
    const self = handle orelse return Err.null_ptr.code();
    const k = key orelse return Err.null_ptr.code();
    const dst = out_glyph orelse return Err.null_ptr.code();
    switch (self.get(k)) {
        .glyph => |glyph| {
            dst.* = glyph;
            return Err.ok.code();
        },
        .failed => |err| return err.code(),
    }
}

export fn fw_glyph_atlas_put(handle: ?*Atlas, bitmap: ?[*]const u8) u16 {
    const self = handle orelse return Err.null_ptr.code();
    const data = bitmap orelse return Err.null_ptr.code();
    return self.put(data).code();
}

export fn fw_glyph_atlas_stats(
    handle: ?*const Atlas,
    out_hits: ?*u32,
    out_misses: ?*u32,
    out_evictions: ?*u32,
) u16 {
    const self = handle orelse return Err.null_ptr.code();
    return self.stats(out_hits, out_misses, out_evictions).code();
}

// fw_tile_cache

export fn fw_tile_cache_init(handle: ?*Tiles, cfg: ?*const tile_cache.Cfg) u16 {
    return fw_mem.abi.fw_tile_cache_init(handle, cfg);
}

export fn fw_tile_cache_get(
    handle: ?*Tiles,
    key: ?*const tile_cache.Key,
    out_tile: ?*tile_cache.Tile,
) u16 {
    return fw_mem.abi.fw_tile_cache_get(handle, key, out_tile);
}

export fn fw_tile_cache_put(handle: ?*Tiles, pixels: ?[*]const u8) u16 {
    return fw_mem.abi.fw_tile_cache_put(handle, pixels);
}

export fn fw_tile_cache_capacity(handle: ?*const Tiles) u32 {
    const self = handle orelse return 0;
    return self.capacity() orelse 0;
}

export fn fw_tile_cache_prefetch(handle: ?*Tiles, key: ?*const tile_cache.Key) u16 {
    const self = handle orelse return Err.null_ptr.code();
    const k = key orelse return Err.null_ptr.code();
    return self.prefetch(k).code();
}

export fn fw_tile_cache_prefetch_pan(
    handle: ?*Tiles,
    req: ?*const tile_cache.PrefetchReq,
    out_warmed: ?*u16,
) u16 {
    return fw_mem.abi.fw_tile_cache_prefetch_pan(handle, req, out_warmed);
}

export fn fw_tile_cache_stats(
    handle: ?*const Tiles,
    out_hits: ?*u32,
    out_misses: ?*u32,
    out_evictions: ?*u32,
) u16 {
    const self = handle orelse return Err.null_ptr.code();
    return self.stats(out_hits, out_misses, out_evictions).code();
}

// ra8_vsource

export fn ra8_vsource_init(
    handle: ?*vsource.Registry,
    objs: ?[*]vsource.Obj,
    cap: u32,
) u16 {
    return fw_mem.abi.ra8_vsource_init(handle, objs, cap);
}

export fn ra8_vsource_add_paged(
    handle: ?*vsource.Registry,
    read: ?vsource.ReadFn,
    ctx: ?*anyopaque,
    base: u64,
    size: u64,
    out_id: ?*u32,
) u16 {
    return fw_mem.abi.ra8_vsource_add_paged(handle, read, ctx, base, size, out_id);
}

export fn ra8_vsource_loader(
    ctx: ?*anyopaque,
    object_id: u32,
    offset: u64,
    frame: ?[*]u8,
    frame_bytes: u32,
) u16 {
    return fw_mem.vsourceLoader(ctx, object_id, offset, frame, frame_bytes);
}

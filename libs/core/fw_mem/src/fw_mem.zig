//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig package root for `fw_mem`: exposes the stateless allocator,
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
pub const PagedReader = vsource.ReadFn;
pub const Arena = arena.Arena;
pub const Slab = slab.Slab;
pub const Stream = vmem_stream.Stream;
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
) u16 {
    const self: *const vsource.Registry = @ptrCast(@alignCast(ctx orelse
        return Err.null_ptr.code()));
    const dst = frame orelse return Err.null_ptr.code();
    return vsource.load(self, object_id, offset, dst[0..frame_bytes]).code();
}

/// Read bytes from a `vmem_stream.Stream` backed by `StreamCache`.
pub fn readStream(st: *vmem_stream.Stream, offset: u64, dst: []u8) vmem_stream.Read {
    return vmem_stream.readChecked(StreamCache, st, offset, dst);
}

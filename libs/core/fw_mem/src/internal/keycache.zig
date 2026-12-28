//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The one hash + pin + evict cache engine of `fw_keycache`. A keycache
//! maps a fixed-size opaque key to a fixed-size opaque cell:
//! a hit returns a pinned view, a miss evicts an unpinned victim, fills the
//! cell through the caller's render callback, inserts it and pins it.
//!
//! This file is the engine's surface and its five entry points. The parts it
//! is built from live beside it, one purpose each: `keycache_list.zig` owns the
//! recency links, `keycache_policy.zig` owns LRU vs SLRU and victim choice,
//! `keycache_index.zig` owns hashing and the bucket chains.
//!
//! Zero allocation (NASA P10 Rule 3): every array is caller-owned and arrives
//! through the config. No `extern` lives here, so a facade importing this file
//! is still a valid host test root.

const std = @import("std");

const index = @import("keycache_index.zig");
const list = @import("keycache_list.zig");
const policy = @import("keycache_policy.zig");
const vocab = @import("vocab.zig");

const Err = vocab.Err;
/// `fw_keycache_cell_t`, `fw_keycache_evict_t` and the segment tag are the
/// caller's to see: sizing the metadata array needs `Cell`, and selecting a
/// policy needs `Evict`.
pub const Cell = list.Cell;
const Evict = policy.Evict;
const Seg = policy.Seg;
/// `fw_keycache_hash_fn`. Null in the config selects the built-in FNV-1a.
const HashFn = index.HashFn;
/// `fw_keycache_render_fn`, the render-on-miss seam.
pub const RenderFn = *const fn (
    ctx: ?*anyopaque,
    key: ?*const anyopaque,
    cell: ?[*]u8,
    cell_bytes: u32,
    user: ?*anyopaque,
) callconv(.c) u16;

/// `fw_keycache_cfg_t`: caller-owned storage, policy and renderer.
pub const Cfg = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    key_mem: ?[*]u8 = null,
    key_bytes: u32 = 0,
    user_mem: ?[*]u8 = null,
    user_bytes: u32 = 0,
    meta: ?[*]Cell = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    render: ?RenderFn = null,
    render_ctx: ?*anyopaque = null,
    evict: Evict = @fromBackingInt(@intCast(0)),
    protected_pct: u8 = 0,
    hash: ?HashFn = null,
    hash_ctx: ?*anyopaque = null,
};

/// `fw_keycache_t`. A facade embeds this as its first member, so its size is
/// what decides where the facade's own fields land.
///
/// The six recency words C spells loose on this struct (`pb_head`, `pb_tail`,
/// `pt_head`, `pt_tail`, `protected_count`, `protected_cap`) are grouped into
/// `sets`; the bytes are identical and the asserts below pin that down.
pub const State = extern struct {
    cfg: Cfg = .{},
    sets: policy.Sets = .{},
    hits: u32 = 0,
    misses: u32 = 0,
    evictions: u32 = 0,

    /// The cell metadata as a slice. Only valid once `init` has bound `cfg`.
    fn meta(self: anytype) []Cell {
        return self.cfg.meta.?[0..self.cfg.cell_count];
    }

    /// Cell `idx`'s payload.
    fn cellPtr(self: *State, idx: u32) [*]u8 {
        return self.cfg.cell_mem.? + @as(usize, idx) * self.cfg.cell_bytes;
    }

    /// Cell `idx`'s user descriptor, or null when the cache carries none.
    fn userPtr(self: *State, idx: u32) ?*anyopaque {
        if (self.cfg.user_bytes == 0) return null;
        return @ptrCast(self.cfg.user_mem.? + @as(usize, idx) * self.cfg.user_bytes);
    }

    /// The key-to-cell map over this cache's storage.
    fn table(self: *State) index.Table {
        return .{
            .buckets = self.cfg.buckets.?[0..self.cfg.bucket_count],
            .meta = self.meta(),
            .keys = self.cfg.key_mem.?[0 .. @as(usize, self.cfg.cell_count) * self.cfg.key_bytes],
            .key_bytes = self.cfg.key_bytes,
            .hash = self.cfg.hash,
            .hash_ctx = self.cfg.hash_ctx,
        };
    }
};

/// `fw_keycache_view_t`: a pinned view of a cell, valid until the matching
/// `put`.
pub const View = extern struct {
    data: ?[*]u8 = null,
    user: ?*anyopaque = null,
};

/// Every pointer the config must carry, checked before anything is written.
fn checkPtrs(cfg: *const Cfg) Err {
    if (cfg.cell_mem == null) return .null_ptr;
    if (cfg.key_mem == null) return .null_ptr;
    if (cfg.meta == null) return .null_ptr;
    if (cfg.buckets == null) return .null_ptr;
    if (cfg.render == null) return .null_ptr;
    if (cfg.user_bytes != 0 and cfg.user_mem == null) return .null_ptr;
    return .ok;
}

/// Every size that must be non-zero for the storage arithmetic to mean
/// anything.
fn checkSizes(cfg: *const Cfg) Err {
    if (cfg.cell_count == 0) return .invalid_size;
    if (cfg.cell_bytes == 0) return .invalid_size;
    if (cfg.key_bytes == 0) return .invalid_size;
    if (cfg.bucket_count == 0) return .invalid_size;
    if (std.math.mul(usize, cfg.cell_count, cfg.cell_bytes) == error.Overflow) return .invalid_size;
    if (std.math.mul(usize, cfg.cell_count, cfg.key_bytes) == error.Overflow) return .invalid_size;
    if (cfg.user_bytes != 0 and std.math.mul(usize, cfg.cell_count, cfg.user_bytes) == error.Overflow) {
        return .invalid_size;
    }
    return .ok;
}

/// Initialise a cache over caller-supplied storage.
///
/// On any error the state is left untouched, so a rejected config cannot leave
/// a half-bound cache behind.
pub fn init(self: *State, cfg: *const Cfg) Err {
    const perr = checkPtrs(cfg);
    if (perr != .ok) return perr;
    const serr = checkSizes(cfg);
    if (serr != .ok) return serr;
    if (cfg.evict == .slru and cfg.protected_pct > policy.split.full_pct) return .invalid_arg;

    self.* = .{ .cfg = cfg.*, .sets = .{}, .hits = 0, .misses = 0, .evictions = 0 };
    self.sets.seed(self.meta());
    self.table().clear();
    self.sets.protected_cap = if (cfg.evict == .slru)
        policy.protectedCap(cfg.cell_count, cfg.protected_pct)
    else
        0;
    return .ok;
}

/// Take one pin on cell `f`, refusing rather than wrapping at the ceiling.
///
/// C incremented a `uint16_t` unchecked: the 65536th outstanding pin wrapped
/// the count to zero and handed back a view whose cell was immediately
/// evictable. `no_mem` is already this call's "cannot pin a cell" answer.
fn pin(cell: *Cell) Err {
    if (cell.pin_count == std.math.maxInt(u16)) return .no_mem;
    cell.pin_count += 1;
    return .ok;
}

/// Fill a victim cell with `key` and hand back a pinned view of it.
fn miss(self: *State, key: []const u8, out_view: *View) Err {
    const meta = self.meta();
    const v = self.sets.pickVictim(meta) orelse return .no_mem;

    if (meta[v].valid != 0) {
        self.table().remove(v);
        self.evictions += 1;
    }
    self.sets.detach(meta, v);

    const render_fn = self.cfg.render orelse return .invalid_state;
    const cell = self.cellPtr(v);
    const user = self.userPtr(v);
    const rerr = Err.from(render_fn(self.cfg.render_ctx, key.ptr, cell, self.cfg.cell_bytes, user));
    if (rerr != .ok) {
        // The victim stays cold rather than holding a half-rendered entry.
        meta[v].valid = 0;
        meta[v].seg = @backingInt(Seg.probation);
        self.sets.pb.pushHead(meta, v);
        return rerr;
    }

    @memcpy(self.cfg.key_mem.?[@as(usize, v) * self.cfg.key_bytes ..][0..self.cfg.key_bytes], key);
    meta[v].valid = 1;
    meta[v].pin_count = 1;
    meta[v].seg = @backingInt(Seg.probation);
    self.table().insert(v);
    self.sets.pb.pushHead(meta, v);
    out_view.* = .{ .data = cell, .user = user };
    return .ok;
}

/// Get (and pin) the cell for `key`, rendering it on a miss.
pub fn get(self: *State, key: []const u8, out_view: *View) Err {
    if (self.cfg.cell_mem == null) return .invalid_state;
    if (key.len != self.cfg.key_bytes) return .invalid_arg;
    if (self.table().lookup(key)) |f| {
        const perr = pin(&self.meta()[f]);
        if (perr != .ok) return perr;
        self.hits += 1;
        self.sets.access(self.meta(), self.cfg.evict, f);
        out_view.* = .{ .data = self.cellPtr(f), .user = self.userPtr(f) };
        return .ok;
    }
    self.misses += 1;
    return miss(self, key, out_view);
}

/// Warm the cell for `key` into the cache without holding a pin.
pub fn prefetch(self: *State, key: []const u8) Err {
    var view: View = .{ .data = null, .user = null };
    const gerr = get(self, key, &view);
    if (gerr != .ok) return gerr;
    // Drop the pin now: the cell is resident but evictable, so a wrong
    // read-ahead guess ages out before hot data is displaced.
    const data = view.data orelse return .invalid_state;
    return put(self, data);
}

/// Which cell `data` is the payload of, or null when it is not one of ours.
fn cellIndexOf(self: *State, data: [*]const u8) ?u32 {
    const cell_mem = self.cfg.cell_mem orelse return null;
    if (self.cfg.cell_bytes == 0) return null;
    const span = std.math.mul(usize, self.cfg.cell_count, self.cfg.cell_bytes) catch return null;
    const base = @intFromPtr(cell_mem);
    const addr = @intFromPtr(data);
    if (addr < base) return null;
    const off = addr - base;
    if (off >= span) return null;
    if (off % self.cfg.cell_bytes != 0) return null;
    return @intCast(off / self.cfg.cell_bytes);
}

/// Release one pin taken by `get`.
pub fn put(self: *State, data_opt: ?[*]const u8) Err {
    const data = data_opt orelse return .null_ptr;
    if (self.cfg.cell_mem == null) return .invalid_state;
    const idx = cellIndexOf(self, data) orelse return .invalid_arg;
    const cell = &self.meta()[idx];
    if (cell.pin_count == 0) return .invalid_arg;
    cell.pin_count -= 1;
    return .ok;
}

/// Report the hit / miss / eviction counters. Pure read.
pub fn stats(
    self_opt: ?*const State,
    out_hits: ?*u32,
    out_misses: ?*u32,
    out_evictions: ?*u32,
) Err {
    const self = self_opt orelse return .null_ptr;
    if (self.cfg.cell_mem == null) return .invalid_state;
    if (out_hits) |h| h.* = self.hits;
    if (out_misses) |m| m.* = self.misses;
    if (out_evictions) |e| e.* = self.evictions;
    return .ok;
}

comptime {
    const ptr = @sizeOf(usize);

    // `fw_keycache_cfg_t` is 9 pointers, 5 uint32_t and 2 uint8_t in the
    // header's order. The offsets are spelled out per pointer width rather
    // than derived, because a derivation would happily agree with a reordered
    // header; these numbers only hold for the order C declares.
    std.debug.assert(ptr == 8 or ptr == 4);
    std.debug.assert(@offsetOf(Cfg, "cell_mem") == 0);
    std.debug.assert(@offsetOf(Cfg, "cell_bytes") == ptr);
    std.debug.assert(@offsetOf(Cfg, "cell_count") == ptr + @sizeOf(u32));
    std.debug.assert(@offsetOf(Cfg, "render") == if (ptr == 8) 72 else 40);
    std.debug.assert(@offsetOf(Cfg, "render_ctx") == if (ptr == 8) 80 else 44);
    std.debug.assert(@offsetOf(Cfg, "hash") == if (ptr == 8) 96 else 52);
    std.debug.assert(@sizeOf(Cfg) == if (ptr == 8) 112 else 60);

    // The grouped `sets` has to land exactly where C's four list words and two
    // protected counters did, and the facade's own fields sit after all of it.
    std.debug.assert(@offsetOf(State, "cfg") == 0);
    std.debug.assert(@offsetOf(State, "sets") == @sizeOf(Cfg));
    std.debug.assert(@offsetOf(State, "hits") == @sizeOf(Cfg) + 24);
    // Nine u32 of payload follow `cfg` (six recency words in `sets`, then the
    // three counters). On LP64 the struct is pointer-aligned, so it carries one
    // word of tail padding and measures ten u32 past `cfg`; on 32-bit ARM the
    // alignment is already 4 and there is no tail padding. Spelling both out
    // rather than the host's number, which is what hid this until fw_mem was
    // first cross-compiled for cortex-m85.
    std.debug.assert(@sizeOf(State) == @sizeOf(Cfg) + (if (ptr == 8) 10 else 9) * @sizeOf(u32));

    std.debug.assert(@sizeOf(View) == 2 * ptr);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const keycache = @import("keycache.zig");

    const cell_bytes = 4;
    const key_bytes = 2;

    /// What the render seam did, and what it should do next.
    const Render = struct {
        var calls: u32 = 0;
        var fail_with: u16 = 0;
        var last_user: ?*anyopaque = null;

        fn reset() void {
            calls = 0;
            fail_with = 0;
            last_user = null;
        }

        /// Fills the cell with the key bytes repeated, so a test can tell which
        /// entry it is looking at.
        fn fill(
            _: ?*anyopaque,
            key: ?*const anyopaque,
            cell: ?[*]u8,
            bytes: u32,
            user: ?*anyopaque,
        ) callconv(.c) u16 {
            calls += 1;
            last_user = user;
            if (fail_with != 0) return fail_with;
            const k = @as([*]const u8, @ptrCast(key.?));
            for (0..bytes) |i| cell.?[i] = k[i % key_bytes];
            if (user) |u| @as(*u8, @ptrCast(u)).* = k[0];
            return 0;
        }
    };

    /// Caller-owned storage for a cache of `n` cells, as the engine requires.
    fn Fixture(comptime n: u32) type {
        return struct {
            const Self = @This();

            state: State = undefined,
            cells: [n * cell_bytes]u8 = @splat(0),
            keys: [n * key_bytes]u8 = @splat(0),
            users: [n]u8 = @splat(0),
            meta: [n]Cell = @splat(.{}),
            buckets: [n]i32 = @splat(-1),

            fn cfg(self: *Self, evict: Evict, user_bytes: u32) Cfg {
                return .{
                    .cell_mem = &self.cells,
                    .cell_bytes = cell_bytes,
                    .cell_count = n,
                    .key_mem = &self.keys,
                    .key_bytes = key_bytes,
                    .user_mem = if (user_bytes == 0) null else &self.users,
                    .user_bytes = user_bytes,
                    .meta = &self.meta,
                    .buckets = &self.buckets,
                    .bucket_count = n,
                    .render = Render.fill,
                    .render_ctx = null,
                    .evict = evict,
                    .protected_pct = 0,
                    .hash = null,
                    .hash_ctx = null,
                };
            }

            fn open(self: *Self, evict: Evict, user_bytes: u32) !void {
                Render.reset();
                const c = self.cfg(evict, user_bytes);
                try std.testing.expectEqual(Err.ok, keycache.init(&self.state, &c));
            }

            fn get(self: *Self, key: [key_bytes]u8) struct { err: Err, view: View } {
                var view: View = .{ .data = null, .user = null };
                const err = keycache.get(&self.state, &key, &view);
                return .{ .err = err, .view = view };
            }

            /// Fetch and immediately release, the way a reader touches an entry.
            fn touch(self: *Self, key: [key_bytes]u8) !void {
                const r = self.get(key);
                try std.testing.expectEqual(Err.ok, r.err);
                try std.testing.expectEqual(Err.ok, keycache.put(&self.state, r.view.data.?));
            }
        };
    }

    test "init rejects a config with no cell storage" {
        var fx: Fixture(2) = .{};
        var c = fx.cfg(.lru, 0);
        c.cell_mem = null;
        try std.testing.expectEqual(Err.null_ptr, keycache.init(&fx.state, &c));
    }

    test "init rejects a config with no renderer" {
        var fx: Fixture(2) = .{};
        var c = fx.cfg(.lru, 0);
        c.render = null;
        try std.testing.expectEqual(Err.null_ptr, keycache.init(&fx.state, &c));
    }

    test "init requires user storage once a descriptor is asked for" {
        var fx: Fixture(2) = .{};
        var c = fx.cfg(.lru, 0);
        c.user_bytes = 1;
        c.user_mem = null;
        try std.testing.expectEqual(Err.null_ptr, keycache.init(&fx.state, &c));
    }

    test "init rejects every zero size" {
        var fx: Fixture(2) = .{};
        inline for (.{ "cell_count", "cell_bytes", "key_bytes", "bucket_count" }) |field| {
            var c = fx.cfg(.lru, 0);
            @field(c, field) = 0;
            try std.testing.expectEqual(Err.invalid_size, keycache.init(&fx.state, &c));
        }
    }

    test "init rejects an SLRU share above 100 percent" {
        var fx: Fixture(2) = .{};
        var c = fx.cfg(.slru, 0);
        c.protected_pct = 101;
        try std.testing.expectEqual(Err.invalid_arg, keycache.init(&fx.state, &c));
    }

    test "an out of range share is ignored under LRU, which has no segments" {
        var fx: Fixture(2) = .{};
        var c = fx.cfg(.lru, 0);
        c.protected_pct = 101;
        try std.testing.expectEqual(Err.ok, keycache.init(&fx.state, &c));
        try std.testing.expectEqual(@as(u32, 0), fx.state.sets.protected_cap);
    }

    test "a rejected init leaves the state unbound" {
        var fx: Fixture(2) = .{};
        fx.state = .{};
        var c = fx.cfg(.lru, 0);
        c.bucket_count = 0;
        try std.testing.expectEqual(Err.invalid_size, keycache.init(&fx.state, &c));
        try std.testing.expectEqual(@as(?[*]u8, null), fx.state.cfg.cell_mem);
        try std.testing.expectEqual(Err.invalid_state, keycache.stats(&fx.state, null, null, null));
    }

    test "an SLRU cache sizes its protected segment from the share" {
        var fx: Fixture(4) = .{};
        try fx.open(.slru, 0);
        try std.testing.expectEqual(@as(u32, 3), fx.state.sets.protected_cap);
    }

    test "an LRU cache has no protected segment at all" {
        var fx: Fixture(4) = .{};
        try fx.open(.lru, 0);
        try std.testing.expectEqual(@as(u32, 0), fx.state.sets.protected_cap);
    }

    test "the first get is a miss that renders and pins the cell" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);

        const r = fx.get(.{ 1, 2 });

        try std.testing.expectEqual(Err.ok, r.err);
        try std.testing.expectEqual(@as(u32, 1), Render.calls);
        try std.testing.expectEqualSlices(u8, &.{ 1, 2, 1, 2 }, r.view.data.?[0..cell_bytes]);
        try std.testing.expectEqual(@as(u16, 1), fx.meta[0].pin_count);
    }

    test "a second get of the same key is a hit and does not render again" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);
        try fx.touch(.{ 1, 2 });

        const r = fx.get(.{ 1, 2 });

        try std.testing.expectEqual(Err.ok, r.err);
        try std.testing.expectEqual(@as(u32, 1), Render.calls);

        var hits: u32 = 0;
        var misses: u32 = 0;
        try std.testing.expectEqual(Err.ok, keycache.stats(&fx.state, &hits, &misses, null));
        try std.testing.expectEqual(@as(u32, 1), hits);
        try std.testing.expectEqual(@as(u32, 1), misses);
    }

    test "the render seam writes the per-cell descriptor a facade reads back" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 1);

        const r = fx.get(.{ 9, 0 });

        try std.testing.expectEqual(Err.ok, r.err);
        try std.testing.expectEqual(@as(u8, 9), @as(*const u8, @ptrCast(r.view.user.?)).*);
    }

    test "a cache with no descriptor hands back a null user pointer" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);

        const r = fx.get(.{ 3, 3 });

        try std.testing.expectEqual(@as(?*anyopaque, null), r.view.user);
    }

    test "a full cache of pinned cells cannot take another miss" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);
        _ = fx.get(.{ 1, 1 });
        _ = fx.get(.{ 2, 2 });

        try std.testing.expectEqual(Err.no_mem, fx.get(.{ 3, 3 }).err);
    }

    test "an unpinned cell is evicted and counted" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);
        try fx.touch(.{ 1, 1 });
        try fx.touch(.{ 2, 2 });

        try fx.touch(.{ 3, 3 });

        var evictions: u32 = 0;
        try std.testing.expectEqual(Err.ok, keycache.stats(&fx.state, null, null, &evictions));
        try std.testing.expectEqual(@as(u32, 1), evictions);
        // The evicted key is gone from the index, so fetching it renders again.
        try fx.touch(.{ 1, 1 });
        try std.testing.expectEqual(@as(u32, 4), Render.calls);
    }

    test "the least recently used unpinned cell is the one that goes" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);
        try fx.touch(.{ 1, 1 });
        try fx.touch(.{ 2, 2 });
        // Re-touch 1 so 2 becomes the LRU.
        try fx.touch(.{ 1, 1 });

        try fx.touch(.{ 3, 3 });

        // 1 is still resident (no new render), 2 is not.
        const before = Render.calls;
        try fx.touch(.{ 1, 1 });
        try std.testing.expectEqual(before, Render.calls);
    }

    test "a pinned cell is skipped as a victim" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);
        const held = fx.get(.{ 1, 1 });
        try fx.touch(.{ 2, 2 });

        try fx.touch(.{ 3, 3 });

        // The pinned cell kept its bytes; the unpinned one was recycled.
        try std.testing.expectEqualSlices(u8, &.{ 1, 1, 1, 1 }, held.view.data.?[0..cell_bytes]);
    }

    test "a failed render leaves no entry behind and returns the seam's code" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);
        Render.fail_with = Err.not_supported.code();

        const r = fx.get(.{ 5, 5 });

        try std.testing.expectEqual(Err.not_supported, r.err);
        try std.testing.expectEqual(@as(u8, 0), fx.meta[0].valid);
        try std.testing.expectEqual(@as(u16, 0), fx.meta[0].pin_count);

        // The cell went back to the MRU of the probationary list, so the next miss
        // takes the LRU rather than reusing it, exactly as the C did.
        Render.fail_with = 0;
        try fx.touch(.{ 6, 6 });
        try std.testing.expectEqual(@as(u8, 0), fx.meta[0].valid);
        try std.testing.expectEqual(@as(u8, 1), fx.meta[1].valid);
    }

    test "a failed render on a resident victim still counts the eviction" {
        var fx: Fixture(1) = .{};
        try fx.open(.lru, 0);
        try fx.touch(.{ 1, 1 });
        Render.fail_with = Err.invalid_state.code();

        try std.testing.expectEqual(Err.invalid_state, fx.get(.{ 2, 2 }).err);

        var evictions: u32 = 0;
        try std.testing.expectEqual(Err.ok, keycache.stats(&fx.state, null, null, &evictions));
        try std.testing.expectEqual(@as(u32, 1), evictions);
        // And the old key really is gone rather than half-evicted.
        Render.fail_with = 0;
        const before = Render.calls;
        try fx.touch(.{ 1, 1 });
        try std.testing.expectEqual(before + 1, Render.calls);
    }

    test "put releases the pin so the cell becomes evictable" {
        var fx: Fixture(1) = .{};
        try fx.open(.lru, 0);
        const r = fx.get(.{ 1, 1 });

        try std.testing.expectEqual(Err.no_mem, fx.get(.{ 2, 2 }).err);
        try std.testing.expectEqual(Err.ok, keycache.put(&fx.state, r.view.data.?));
        try std.testing.expectEqual(Err.ok, fx.get(.{ 2, 2 }).err);
    }

    test "put refuses a pointer that is not one of our cells" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);
        var stray: [cell_bytes]u8 = @splat(0);

        try std.testing.expectEqual(Err.invalid_arg, keycache.put(&fx.state, &stray));
    }

    test "put refuses a pointer into the middle of a cell" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);
        const r = fx.get(.{ 1, 1 });

        try std.testing.expectEqual(Err.invalid_arg, keycache.put(&fx.state, r.view.data.? + 1));
    }

    test "put refuses a cell nobody is holding" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);
        try fx.touch(.{ 1, 1 });

        try std.testing.expectEqual(Err.invalid_arg, keycache.put(&fx.state, &fx.cells));
    }

    test "nested gets of one key stack pins that put unwinds one at a time" {
        var fx: Fixture(1) = .{};
        try fx.open(.lru, 0);
        const a = fx.get(.{ 1, 1 });
        const b = fx.get(.{ 1, 1 });

        try std.testing.expectEqual(@as(u16, 2), fx.meta[0].pin_count);
        try std.testing.expectEqual(Err.ok, keycache.put(&fx.state, a.view.data.?));
        try std.testing.expectEqual(Err.no_mem, fx.get(.{ 2, 2 }).err);
        try std.testing.expectEqual(Err.ok, keycache.put(&fx.state, b.view.data.?));
        try std.testing.expectEqual(Err.ok, fx.get(.{ 2, 2 }).err);
    }

    test "the pin count refuses to wrap at the ceiling" {
        var fx: Fixture(1) = .{};
        try fx.open(.lru, 0);
        try fx.touch(.{ 1, 1 });
        fx.meta[0].pin_count = std.math.maxInt(u16);

        // C incremented unchecked here: the count wrapped to zero and the caller
        // got a view of a cell that was immediately evictable.
        try std.testing.expectEqual(Err.no_mem, fx.get(.{ 1, 1 }).err);
        try std.testing.expectEqual(std.math.maxInt(u16), fx.meta[0].pin_count);
    }

    test "a refused pin does not count as a hit" {
        var fx: Fixture(1) = .{};
        try fx.open(.lru, 0);
        try fx.touch(.{ 1, 1 });
        fx.meta[0].pin_count = std.math.maxInt(u16);

        _ = fx.get(.{ 1, 1 });

        // The only prior get was the miss that filled the cell, so a refused pin
        // must leave the hit counter where it was.
        var hits: u32 = 0;
        try std.testing.expectEqual(Err.ok, keycache.stats(&fx.state, &hits, null, null));
        try std.testing.expectEqual(@as(u32, 0), hits);
    }

    test "prefetch leaves the entry resident and unpinned" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);

        try std.testing.expectEqual(Err.ok, keycache.prefetch(&fx.state, &[_]u8{ 7, 7 }));

        try std.testing.expectEqual(@as(u16, 0), fx.meta[0].pin_count);
        try std.testing.expectEqual(@as(u8, 1), fx.meta[0].valid);
        // Resident: the following get is a hit rather than a second render.
        const before = Render.calls;
        try fx.touch(.{ 7, 7 });
        try std.testing.expectEqual(before, Render.calls);
    }

    test "prefetching a resident key is a no-op refresh" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);
        try fx.touch(.{ 7, 7 });

        try std.testing.expectEqual(Err.ok, keycache.prefetch(&fx.state, &[_]u8{ 7, 7 }));

        try std.testing.expectEqual(@as(u32, 1), Render.calls);
        try std.testing.expectEqual(@as(u16, 0), fx.meta[0].pin_count);
    }

    test "prefetch reports the render failure and warms nothing" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);
        Render.fail_with = Err.out_of_range.code();

        try std.testing.expectEqual(Err.out_of_range, keycache.prefetch(&fx.state, &[_]u8{ 7, 7 }));
        try std.testing.expectEqual(@as(u8, 0), fx.meta[0].valid);
    }

    test "prefetch cannot warm into a fully pinned cache" {
        var fx: Fixture(1) = .{};
        try fx.open(.lru, 0);
        _ = fx.get(.{ 1, 1 });

        try std.testing.expectEqual(Err.no_mem, keycache.prefetch(&fx.state, &[_]u8{ 2, 2 }));
    }

    test "stats reports every counter and mutates nothing" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);
        try fx.touch(.{ 1, 1 });
        try fx.touch(.{ 1, 1 });

        var hits: u32 = 0;
        var misses: u32 = 0;
        var evictions: u32 = 0;
        try std.testing.expectEqual(Err.ok, keycache.stats(&fx.state, &hits, &misses, &evictions));
        try std.testing.expectEqual(@as(u32, 1), hits);
        try std.testing.expectEqual(@as(u32, 1), misses);
        try std.testing.expectEqual(@as(u32, 0), evictions);
    }

    test "stats accepts a caller that wants only one counter" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);
        try fx.touch(.{ 1, 1 });

        var misses: u32 = 0;
        try std.testing.expectEqual(Err.ok, keycache.stats(&fx.state, null, &misses, null));
        try std.testing.expectEqual(@as(u32, 1), misses);
    }

    test "an SLRU scan does not evict the protected working set" {
        var fx: Fixture(4) = .{};
        try fx.open(.slru, 0);
        // Two keys earn protection by being touched twice.
        try fx.touch(.{ 1, 1 });
        try fx.touch(.{ 1, 1 });
        try fx.touch(.{ 2, 2 });
        try fx.touch(.{ 2, 2 });

        // A linear flood of one-shot keys.
        for (3..12) |i| try fx.touch(.{ @intCast(i), 0 });

        // The hot pair is still resident: fetching them renders nothing new.
        const before = Render.calls;
        try fx.touch(.{ 1, 1 });
        try fx.touch(.{ 2, 2 });
        try std.testing.expectEqual(before, Render.calls);
    }

    test "the same flood under LRU does displace the working set" {
        var fx: Fixture(4) = .{};
        try fx.open(.lru, 0);
        try fx.touch(.{ 1, 1 });
        try fx.touch(.{ 1, 1 });
        try fx.touch(.{ 2, 2 });
        try fx.touch(.{ 2, 2 });

        for (3..12) |i| try fx.touch(.{ @intCast(i), 0 });

        const before = Render.calls;
        try fx.touch(.{ 1, 1 });
        try std.testing.expectEqual(before + 1, Render.calls);
    }

    test "an injected hash places keys and lookups agree with it" {
        var fx: Fixture(4) = .{};
        Render.reset();
        var c = fx.cfg(.lru, 0);
        c.hash = struct {
            fn always(_: ?*const anyopaque, _: u32, _: ?*anyopaque) callconv(.c) u32 {
                return 0;
            }
        }.always;
        try std.testing.expectEqual(Err.ok, keycache.init(&fx.state, &c));

        // Every key collides in bucket 0, so the chain carries all of them.
        try fx.touch(.{ 1, 1 });
        try fx.touch(.{ 2, 2 });
        try fx.touch(.{ 3, 3 });

        const before = Render.calls;
        try fx.touch(.{ 1, 1 });
        try fx.touch(.{ 2, 2 });
        try fx.touch(.{ 3, 3 });
        try std.testing.expectEqual(before, Render.calls);
    }

    test "keys are compared over every byte, not just the first" {
        var fx: Fixture(4) = .{};
        try fx.open(.lru, 0);
        try fx.touch(.{ 1, 1 });

        try fx.touch(.{ 1, 2 });

        try std.testing.expectEqual(@as(u32, 2), Render.calls);
    }

    test "a one-cell cache recycles the same cell every miss" {
        var fx: Fixture(1) = .{};
        try fx.open(.lru, 0);

        for (0..4) |i| try fx.touch(.{ @intCast(i), 0 });

        var evictions: u32 = 0;
        try std.testing.expectEqual(Err.ok, keycache.stats(&fx.state, null, null, &evictions));
        try std.testing.expectEqual(@as(u32, 3), evictions);
    }

    test "the state is the layout a facade embeds" {
        try std.testing.expectEqual(@as(usize, 0), @offsetOf(State, "cfg"));
        try std.testing.expectEqual(@sizeOf(Cfg), @offsetOf(State, "sets"));
        try std.testing.expectEqual(@sizeOf(Cfg) + 10 * @sizeOf(u32), @sizeOf(State));
    }

    test "get and prefetch reject mismatched key length without panicking" {
        var fx: Fixture(2) = .{};
        try fx.open(.lru, 0);
        var view: View = .{ .data = null, .user = null };
        try std.testing.expectEqual(Err.invalid_arg, keycache.get(&fx.state, &[_]u8{1}, &view));
        try std.testing.expectEqual(Err.invalid_arg, keycache.get(&fx.state, &[_]u8{ 1, 2, 3 }, &view));
        try std.testing.expectEqual(Err.invalid_arg, keycache.prefetch(&fx.state, &[_]u8{}));
    }

    test "unbound keycache rejects get, prefetch, and put cleanly" {
        var state: State = .{};
        var view: View = .{ .data = null, .user = null };
        var dummy: [4]u8 = @splat(0);
        try std.testing.expectEqual(Err.invalid_state, keycache.get(&state, &[_]u8{ 1, 2 }, &view));
        try std.testing.expectEqual(Err.invalid_state, keycache.prefetch(&state, &[_]u8{ 1, 2 }));
        try std.testing.expectEqual(Err.invalid_state, keycache.put(&state, &dummy));
    }
};

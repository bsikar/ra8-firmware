//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The byte-range page cache of `fw_vmem`: a typed facade over
//! `fw_keycache` with an (object id, frame-aligned offset) key, the byte page
//! as the cell payload, and the SLRU policy selected. Every cache mechanic (the
//! probationary/protected lists, the pinned-frame skip, hash chaining) stays in
//! the engine. What this file adds is the frame-boundary alignment, the
//! page-oriented hash, the pointer-handle API and the read-ahead helper.
//!
//! The engine arrives as a comptime parameter rather than being called
//! directly, so this file holds no `extern` and is a valid host test root: the
//! fake can fail an init the real engine accepts, and can drive the fill
//! trampoline and the injected hash without a real cache behind them.

const std = @import("std");

pub const keycache = @import("keycache.zig");
pub const vocab = @import("vocab.zig");

const Err = vocab.Err;
/// `fw_vmem_loader_fn`: fill one frame with a page of an object.
pub const LoaderFn = *const fn (
    ctx: ?*anyopaque,
    object_id: u32,
    offset: u64,
    frame: ?[*]u8,
    frame_bytes: u32,
) callconv(.c) u16;

/// `fw_vmem_key_t`, the page key the engine hashes and compares byte-wise.
/// The C struct carries four bytes of implicit padding after `object_id`.
/// Zig leaves padding undefined, so a key built field by field would carry
/// stack garbage into the comparison and a resident page could miss. Naming
/// the gap `reserved` makes every key literal zero it, which is the
/// zero-filled key the header promises.
pub const Key = extern struct {
    object_id: u32 = 0,
    reserved: u32 = 0,
    offset: u64 = 0,
};

/// `fw_vmem_cfg_t`, field for field.
pub const Cfg = extern struct {
    frame_mem: ?[*]u8 = null,
    frame_bytes: u32 = 0,
    frame_count: u32 = 0,
    meta: ?[*]keycache.Cell = null,
    keys: ?[*]Key = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    loader: ?LoaderFn = null,
    loader_ctx: ?*anyopaque = null,
    protected_pct: u8 = 0,
};

/// `fw_vmem_t`. Caller-allocated on the C side, so the engine state between
/// `cfg` and `protected_cap` has to be exactly the width C gives it.
pub const State = extern struct {
    cfg: Cfg = .{},
    kc: keycache.State = std.mem.zeroes(keycache.State),
    protected_cap: u32 = 0,
};

/// Mixing constants for the page key. Grouped rather than loose `k_` values.
const hash_mul = struct {
    /// Knuth multiplicative hash, applied to the object id.
    pub const object: u32 = 2654435761;
    /// Odd multiplier folding the two halves of the offset.
    pub const page: u32 = 40503;
};

/// Fold the (object id, offset) page key, division-free. The offset is always
/// frame-aligned, so its sub-frame bits are zero and hashing it is hashing the
/// page number without a runtime divide.
fn hashKey(key: *const Key) u32 {
    const lo: u32 = @truncate(key.offset);
    const hi: u32 = @truncate(key.offset >> 32);
    return (key.object_id *% hash_mul.object) ^ ((lo ^ hi) *% hash_mul.page);
}

fn hashTrampoline(key: ?*const anyopaque, key_bytes: u32, ctx: ?*anyopaque) callconv(.c) u32 {
    _ = key_bytes;
    _ = ctx;
    const raw_key = key orelse return 0;
    const k: *const Key = @ptrCast(@alignCast(raw_key));
    return hashKey(k);
}

/// Render-on-miss: hand the page through to the caller's loader. The page
/// cache carries no per-cell descriptor, so `user` is unused.
fn fillTrampoline(
    ctx: ?*anyopaque,
    key: ?*const anyopaque,
    cell: ?[*]u8,
    cell_bytes: u32,
    user: ?*anyopaque,
) callconv(.c) u16 {
    _ = user;
    const raw_ctx = ctx orelse return Err.null_ptr.code();
    const raw_key = key orelse return Err.null_ptr.code();
    const self: *State = @ptrCast(@alignCast(raw_ctx));
    const k: *const Key = @ptrCast(@alignCast(raw_key));
    const loader = self.cfg.loader orelse return Err.invalid_state.code();
    return loader(self.cfg.loader_ctx, k.object_id, k.offset, cell, cell_bytes);
}

/// The frame-aligned base of `offset`, or null when the cache is unbound.
fn frameBase(self: *const State, offset: u64) ?u64 {
    const frame_bytes = self.cfg.frame_bytes;
    if (frame_bytes == 0) return null;
    return offset - (offset % @as(u64, frame_bytes));
}

/// The facade, over whichever engine seam is injected.
pub fn Vmem(comptime KC: type) type {
    return struct {
        pub fn init(self: *State, cfg: *const Cfg) Err {
            self.* = .{ .cfg = cfg.* };

            var engine = std.mem.zeroes(keycache.Cfg);
            engine.cell_mem = cfg.frame_mem;
            engine.cell_bytes = cfg.frame_bytes;
            engine.cell_count = cfg.frame_count;
            engine.key_mem = @ptrCast(cfg.keys);
            engine.key_bytes = @sizeOf(Key);
            engine.meta = cfg.meta;
            engine.buckets = cfg.buckets;
            engine.bucket_count = cfg.bucket_count;
            engine.render = fillTrampoline;
            engine.render_ctx = self;
            engine.evict = .slru;
            engine.protected_pct = cfg.protected_pct;
            engine.hash = hashTrampoline;

            const err = KC.init(&self.kc, &engine);
            if (err != .ok) {
                // Leave the handle unbound rather than half-bound: a later get
                // then reads a zero frame size and says so, where the C divided
                // by it.
                self.* = .{};
                return err;
            }
            self.protected_cap = self.kc.sets.protected_cap;
            return .ok;
        }

        pub fn get(self: *State, object_id: u32, offset: u64, out_page: *?*anyopaque) Err {
            const base = frameBase(self, offset) orelse return .invalid_state;
            const key: Key = .{ .object_id = object_id, .offset = base };

            var view = std.mem.zeroes(keycache.View);
            const err = KC.get(&self.kc, &key, &view);
            if (err != .ok) return err;

            const data = view.data orelse return .invalid_state;
            out_page.* = @ptrCast(data);
            return .ok;
        }

        pub fn put(self: *State, page: [*]const u8) Err {
            return KC.put(&self.kc, page);
        }

        /// Warm a page and drop the pin at once: resident but evictable, so a
        /// wrong read-ahead guess ages out of probation before hot data.
        pub fn prefetch(self: *State, object_id: u32, offset: u64) Err {
            var page: ?*anyopaque = null;
            const err = get(self, object_id, offset, &page);
            if (err != .ok) return err;
            const ptr = page orelse return .invalid_state;
            return put(self, @ptrCast(ptr));
        }

        pub fn stats(
            self: *const State,
            out_hits: ?*u32,
            out_misses: ?*u32,
            out_evictions: ?*u32,
        ) Err {
            if (self.cfg.frame_mem == null) return .invalid_state;
            return KC.stats(&self.kc, out_hits, out_misses, out_evictions);
        }
    };
}

comptime {
    const ptr = @sizeOf(usize);
    std.debug.assert(ptr == 8 or ptr == 4);

    // `fw_vmem_key_t` is a uint32_t then a uint64_t, so the 8-byte member
    // forces the same 16-byte key on both widths. The engine compares keys
    // byte-wise, so a wrong size here would compare padding.
    std.debug.assert(@offsetOf(Key, "reserved") == 4);
    std.debug.assert(@offsetOf(Key, "offset") == 8);
    std.debug.assert(@sizeOf(Key) == 16);

    // Spelled out per pointer width rather than derived: a derivation would
    // agree with a reordered header.
    std.debug.assert(@offsetOf(Cfg, "frame_bytes") == ptr);
    std.debug.assert(@offsetOf(Cfg, "meta") == if (ptr == 8) 16 else 12);
    std.debug.assert(@offsetOf(Cfg, "loader") == if (ptr == 8) 48 else 28);
    std.debug.assert(@sizeOf(Cfg) == if (ptr == 8) 72 else 40);

    // The caller allocates `fw_vmem_t`, so the engine's width decides where
    // `protected_cap` lands.
    std.debug.assert(@offsetOf(State, "kc") == @sizeOf(Cfg));
    std.debug.assert(@offsetOf(State, "protected_cap") == @sizeOf(Cfg) + @sizeOf(keycache.State));
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const vmem = @import("vmem.zig");

    const frame_bytes: u32 = 64;
    const frame_count: u32 = 4;

    var frames: [frame_count * frame_bytes]u8 = undefined;
    var metas: [frame_count]vmem.keycache.Cell = undefined;
    var keys: [frame_count]Key = undefined;
    var buckets: [frame_count]i32 = undefined;

    /// What the fake engine saw and what it will answer with.
    const Seen = struct {
        var cfg: vmem.keycache.Cfg = undefined;
        var key: Key = .{};
        var key_raw: [@sizeOf(Key)]u8 = @splat(0);
        var released: ?[*]const u8 = null;
        var init_err: Err = .ok;
        var get_err: Err = .ok;
        var put_err: Err = .ok;
        var stats_err: Err = .ok;
        var view_data: ?[*]u8 = null;
        var protected_cap: u32 = 3;
        var gets: u32 = 0;
        var puts: u32 = 0;

        fn reset() void {
            cfg = std.mem.zeroes(vmem.keycache.Cfg);
            key = .{};
            key_raw = @splat(0);
            released = null;
            init_err = .ok;
            get_err = .ok;
            put_err = .ok;
            stats_err = .ok;
            view_data = &frames;
            protected_cap = 3;
            gets = 0;
            puts = 0;
        }
    };

    const FakeEngine = struct {
        pub fn init(state: *vmem.keycache.State, cfg: *const vmem.keycache.Cfg) Err {
            Seen.cfg = cfg.*;
            if (Seen.init_err != .ok) return Seen.init_err;
            state.* = std.mem.zeroes(vmem.keycache.State);
            state.cfg = cfg.*;
            state.sets.protected_cap = Seen.protected_cap;
            return .ok;
        }

        pub fn get(_: *vmem.keycache.State, key: anytype, out_view: *vmem.keycache.View) Err {
            Seen.gets += 1;
            Seen.key = @as(*const Key, @ptrCast(@alignCast(key))).*;
            Seen.key_raw = std.mem.asBytes(key).*;
            if (Seen.get_err != .ok) return Seen.get_err;
            out_view.* = .{ .data = Seen.view_data, .user = null };
            return .ok;
        }

        pub fn put(_: *vmem.keycache.State, data: [*]const u8) Err {
            Seen.puts += 1;
            Seen.released = data;
            return Seen.put_err;
        }

        pub fn stats(
            _: *const vmem.keycache.State,
            out_hits: ?*u32,
            _: ?*u32,
            _: ?*u32,
        ) Err {
            if (Seen.stats_err != .ok) return Seen.stats_err;
            if (out_hits) |hits| hits.* = 7;
            return .ok;
        }
    };

    const Cache = vmem.Vmem(FakeEngine);

    var loader_calls: u32 = 0;
    var loader_saw: Key = .{};
    var loader_bytes: u32 = 0;
    var loader_err: Err = .ok;

    fn loader(
        ctx: ?*anyopaque,
        object_id: u32,
        offset: u64,
        frame: ?[*]u8,
        bytes: u32,
    ) callconv(.c) u16 {
        loader_calls += 1;
        loader_saw = .{ .object_id = object_id, .offset = offset };
        loader_bytes = bytes;
        if (ctx) |seen| @as(*u32, @ptrCast(@alignCast(seen))).* = object_id;
        if (frame) |dst| dst[0] = 0xAB;
        return loader_err.code();
    }

    fn config() vmem.Cfg {
        return .{
            .frame_mem = &frames,
            .frame_bytes = frame_bytes,
            .frame_count = frame_count,
            .meta = &metas,
            .keys = &keys,
            .buckets = &buckets,
            .bucket_count = frame_count,
            .loader = loader,
            .loader_ctx = null,
            .protected_pct = 50,
        };
    }

    /// Binds in place. The engine keeps a back-pointer to the handle
    /// (`render_ctx`), so a `State` returned by value would leave the fake looking
    /// at the dead local.
    fn bind(state: *State) void {
        Seen.reset();
        loader_calls = 0;
        loader_err = .ok;
        std.debug.assert(Cache.init(state, &config()) == .ok);
    }

    test "init copies the config and configures the engine for SLRU" {
        var state: State = .{};
        bind(&state);

        try std.testing.expectEqual(frame_bytes, state.cfg.frame_bytes);
        try std.testing.expectEqual(@as(u32, 3), state.protected_cap);
        try std.testing.expectEqual(frame_bytes, Seen.cfg.cell_bytes);
        try std.testing.expectEqual(frame_count, Seen.cfg.cell_count);
        try std.testing.expectEqual(@as(u32, @sizeOf(Key)), Seen.cfg.key_bytes);
        try std.testing.expectEqual(@import("keycache_policy.zig").Evict.slru, Seen.cfg.evict);
        try std.testing.expectEqual(@as(u8, 50), Seen.cfg.protected_pct);
        try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&state)), Seen.cfg.render_ctx);
        try std.testing.expect(Seen.cfg.render != null);
        try std.testing.expect(Seen.cfg.hash != null);
        // The page cache has no per-cell descriptor.
        try std.testing.expectEqual(@as(?[*]u8, null), Seen.cfg.user_mem);
        try std.testing.expectEqual(@as(u32, 0), Seen.cfg.user_bytes);
    }

    test "a failed engine init leaves the handle unbound" {
        Seen.reset();
        Seen.init_err = .invalid_size;

        var state: State = .{};
        try std.testing.expectEqual(Err.invalid_size, Cache.init(&state, &config()));
        try std.testing.expectEqual(@as(u32, 0), state.cfg.frame_bytes);
        try std.testing.expectEqual(@as(?[*]u8, null), state.cfg.frame_mem);
        try std.testing.expectEqual(@as(u32, 0), state.protected_cap);

        // And the unbound handle answers rather than dividing by a zero frame.
        var page: ?*anyopaque = null;
        try std.testing.expectEqual(Err.invalid_state, Cache.get(&state, 1, 100, &page));
        try std.testing.expectEqual(Err.invalid_state, Cache.prefetch(&state, 1, 100));
        try std.testing.expectEqual(Err.invalid_state, Cache.stats(&state, null, null, null));
    }

    test "get rounds the offset down to a frame boundary" {
        var state: State = .{};
        bind(&state);
        var page: ?*anyopaque = null;

        try std.testing.expectEqual(Err.ok, Cache.get(&state, 9, frame_bytes + 1, &page));
        try std.testing.expectEqual(@as(u32, 9), Seen.key.object_id);
        try std.testing.expectEqual(@as(u64, frame_bytes), Seen.key.offset);
        try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&frames)), page);

        try std.testing.expectEqual(Err.ok, Cache.get(&state, 9, frame_bytes - 1, &page));
        try std.testing.expectEqual(@as(u64, 0), Seen.key.offset);

        try std.testing.expectEqual(Err.ok, Cache.get(&state, 9, 10 * frame_bytes, &page));
        try std.testing.expectEqual(@as(u64, 10 * frame_bytes), Seen.key.offset);
    }

    test "get hands the engine a key with zero bytes between its fields" {
        var state: State = .{};
        bind(&state);
        var page: ?*anyopaque = null;

        // The engine compares keys byte-wise, so the gap between `object_id` and
        // `offset` must be zero on every get, not whatever the stack held.
        try std.testing.expectEqual(Err.ok, Cache.get(&state, 0xFFFF_FFFF, 3 * frame_bytes, &page));
        const gap = Seen.key_raw[@sizeOf(u32)..@offsetOf(Key, "offset")];
        try std.testing.expectEqualSlices(u8, &[_]u8{ 0, 0, 0, 0 }, gap);
        try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), Seen.key.object_id);
    }

    test "get returns the engine error and a null view is invalid state" {
        var state: State = .{};
        bind(&state);
        var page: ?*anyopaque = null;

        Seen.get_err = .no_mem;
        try std.testing.expectEqual(Err.no_mem, Cache.get(&state, 1, 0, &page));
        try std.testing.expectEqual(@as(?*anyopaque, null), page);

        Seen.get_err = .ok;
        Seen.view_data = null;
        try std.testing.expectEqual(Err.invalid_state, Cache.get(&state, 1, 0, &page));
    }

    test "put releases the page it was handed" {
        var state: State = .{};
        bind(&state);

        try std.testing.expectEqual(Err.ok, Cache.put(&state, &frames));
        try std.testing.expectEqual(@as(?[*]const u8, &frames), Seen.released);

        Seen.put_err = .invalid_arg;
        try std.testing.expectEqual(Err.invalid_arg, Cache.put(&state, &frames));
    }

    test "prefetch warms the page and drops the pin" {
        var state: State = .{};
        bind(&state);

        try std.testing.expectEqual(Err.ok, Cache.prefetch(&state, 4, frame_bytes + 7));
        try std.testing.expectEqual(@as(u64, frame_bytes), Seen.key.offset);
        try std.testing.expectEqual(@as(u32, 1), Seen.gets);
        try std.testing.expectEqual(@as(u32, 1), Seen.puts);
    }

    test "prefetch holds no pin when the get or the put fails" {
        var state: State = .{};
        bind(&state);

        Seen.get_err = .no_mem;
        try std.testing.expectEqual(Err.no_mem, Cache.prefetch(&state, 4, 0));
        try std.testing.expectEqual(@as(u32, 0), Seen.puts);

        Seen.get_err = .ok;
        Seen.put_err = .invalid_arg;
        try std.testing.expectEqual(Err.invalid_arg, Cache.prefetch(&state, 4, 0));
        try std.testing.expectEqual(@as(u32, 1), Seen.puts);
    }

    test "stats needs a bound cache and otherwise forwards" {
        var state: State = .{};
        bind(&state);

        var hits: u32 = 0;
        try std.testing.expectEqual(Err.ok, Cache.stats(&state, &hits, null, null));
        try std.testing.expectEqual(@as(u32, 7), hits);

        Seen.stats_err = .invalid_state;
        try std.testing.expectEqual(Err.invalid_state, Cache.stats(&state, &hits, null, null));

        state.cfg.frame_mem = null;
        try std.testing.expectEqual(Err.invalid_state, Cache.stats(&state, &hits, null, null));
    }

    test "the injected hash mixes both halves of the offset" {
        const a: Key = .{ .object_id = 1, .offset = 0 };
        const b: Key = .{ .object_id = 1, .offset = frame_bytes };
        const c: Key = .{ .object_id = 2, .offset = 0 };
        const high: Key = .{ .object_id = 1, .offset = 1 << 32 };

        try std.testing.expect(hashKey(&a) != hashKey(&b));
        try std.testing.expect(hashKey(&a) != hashKey(&c));
        try std.testing.expect(hashKey(&a) != hashKey(&high));
        // Pure: the same key hashes the same way every time.
        try std.testing.expectEqual(hashKey(&b), hashKey(&b));

        // A large object id must wrap rather than trap.
        const big: Key = .{ .object_id = 0xFFFF_FFFF, .offset = 0xFFFF_FFFF_FFFF_FFC0 };
        _ = hashKey(&big);
    }

    test "the engine hashes through the same fold the facade published" {
        var state: State = .{};
        bind(&state);
        const key: Key = .{ .object_id = 3, .offset = 2 * frame_bytes };

        const fold = Seen.cfg.hash.?;
        try std.testing.expectEqual(hashKey(&key), fold(&key, @sizeOf(Key), null));
        _ = &state;
    }

    test "the fill trampoline hands the page key to the loader" {
        var state: State = .{};
        bind(&state);
        var ctx_seen: u32 = 0;
        state.cfg.loader_ctx = &ctx_seen;

        const fill = Seen.cfg.render.?;
        var cell: [frame_bytes]u8 = undefined;
        const key: Key = .{ .object_id = 12, .offset = 3 * frame_bytes };

        try std.testing.expectEqual(
            Err.ok.code(),
            fill(&state, &key, &cell, frame_bytes, null),
        );
        try std.testing.expectEqual(@as(u32, 1), loader_calls);
        try std.testing.expectEqual(@as(u32, 12), loader_saw.object_id);
        try std.testing.expectEqual(@as(u64, 3 * frame_bytes), loader_saw.offset);
        try std.testing.expectEqual(frame_bytes, loader_bytes);
        try std.testing.expectEqual(@as(u8, 0xAB), cell[0]);
        try std.testing.expectEqual(@as(u32, 12), ctx_seen);

        loader_err = .out_of_range;
        try std.testing.expectEqual(
            Err.out_of_range.code(),
            fill(&state, &key, &cell, frame_bytes, null),
        );
    }

    test "a forged registry with no loader fills nothing" {
        var state: State = .{};
        bind(&state);
        state.cfg.loader = null;

        const fill = Seen.cfg.render.?;
        var cell: [frame_bytes]u8 = undefined;
        const key: Key = .{ .object_id = 1, .offset = 0 };

        try std.testing.expectEqual(
            Err.invalid_state.code(),
            fill(&state, &key, &cell, frame_bytes, null),
        );
    }

    test "trampolines reject null pointers without trapping and max offset aligns safely" {
        var state: State = .{};
        bind(&state);
        const fold = Seen.cfg.hash.?;
        try std.testing.expectEqual(@as(u32, 0), fold(null, @sizeOf(Key), null));

        const fill = Seen.cfg.render.?;
        var cell: [frame_bytes]u8 = undefined;
        const key: Key = .{ .object_id = 1, .offset = 0 };
        try std.testing.expectEqual(Err.null_ptr.code(), fill(null, &key, &cell, frame_bytes, null));
        try std.testing.expectEqual(Err.null_ptr.code(), fill(&state, null, &cell, frame_bytes, null));

        var page: ?*anyopaque = null;
        const max_u64 = std.math.maxInt(u64);
        try std.testing.expectEqual(Err.ok, Cache.get(&state, 5, max_u64, &page));
        try std.testing.expectEqual(max_u64 - (max_u64 % @as(u64, frame_bytes)), Seen.key.offset);
    }
};

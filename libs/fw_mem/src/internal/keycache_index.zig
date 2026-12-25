//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! How `fw_keycache` finds a cell from a key: the hash policy and the bucket
//! chains threaded through the cell metadata. Keys are opaque blobs compared
//! byte-wise, stored out of line in a caller-owned array.
//!
//! The hash is injectable (a facade whose key carries structure supplies its
//! own); folding the raw 32-bit value into `[0, bucket_count)` is always this
//! file's, so a callback never has to know the bucket count.
//!
//! No `extern` and no engine: this file is a host test root on its own.

const std = @import("std");

const list = @import("keycache_list.zig");

const Cell = list.Cell;
/// FNV-1a 32-bit parameters, as `pub const` under a namespace rather than the
/// C-style `k_` enum constants the C used.
const fnv = struct {
    pub const offset_basis: u32 = 2166136261;
    pub const prime: u32 = 16777619;
};

/// `fw_keycache_hash_fn`: hash a key blob to a raw 32-bit value.
pub const HashFn = *const fn (key: ?*const anyopaque, key_bytes: u32, ctx: ?*anyopaque) callconv(.c) u32;

/// The built-in hash: FNV-1a over the key bytes. Selected when the config
/// leaves `hash` null.
pub fn fnv1a(key: []const u8) u32 {
    var h: u32 = fnv.offset_basis;
    for (key) |b| {
        h ^= b;
        h *%= fnv.prime;
    }
    return h;
}

/// The key-to-cell map: the buckets, the chains threaded through the cell
/// metadata, and the key storage they are keyed on. A view over caller-owned
/// memory, built fresh from the config at each call rather than stored.
pub const Table = struct {
    /// `bucket_count` chain heads, each a cell index or `list.none`.
    buckets: []i32,
    /// One metadata record per cell; `hash_next` is this file's field.
    meta: []Cell,
    /// `cell_count * key_bytes` of key storage.
    keys: []const u8,
    /// Bytes per key.
    key_bytes: u32,
    /// Injected hash, or null for the built-in FNV-1a.
    hash: ?HashFn,
    /// Opaque context handed to `hash`.
    hash_ctx: ?*anyopaque,

    /// Cell `idx`'s stored key.
    pub fn keyOf(self: Table, idx: u32) []const u8 {
        const start = @as(usize, idx) * self.key_bytes;
        return self.keys[start..][0..self.key_bytes];
    }

    /// The bucket `key` belongs in.
    pub fn bucketOf(self: Table, key: []const u8) u32 {
        if (self.buckets.len == 0) return 0;
        const raw = if (self.hash) |h| h(key.ptr, self.key_bytes, self.hash_ctx) else fnv1a(key);
        return raw % @as(u32, @intCast(self.buckets.len));
    }

    /// Prepend cell `f` to the chain of the bucket its stored key hashes to.
    pub fn insert(self: Table, f: u32) void {
        if (self.buckets.len == 0 or f >= self.meta.len) return;
        const b = self.bucketOf(self.keyOf(f));
        self.meta[f].hash_next = self.buckets[b];
        self.buckets[b] = @intCast(f);
    }

    /// Unthread cell `f` from its chain. Bounded by the cell count, so a
    /// corrupt chain terminates instead of spinning (NASA P10 Rule 2).
    pub fn remove(self: Table, f: u32) void {
        if (self.buckets.len == 0 or f >= self.meta.len) return;
        const b = self.bucketOf(self.keyOf(f));
        const target: i32 = @intCast(f);
        if (self.buckets[b] == target) {
            self.buckets[b] = self.meta[f].hash_next;
        } else {
            var cur = self.buckets[b];
            var guard: usize = 0;
            while (cur >= 0 and guard < self.meta.len) : (guard += 1) {
                const idx: u32 = @intCast(cur);
                if (idx >= self.meta.len) break;
                if (self.meta[idx].hash_next == target) {
                    self.meta[idx].hash_next = self.meta[f].hash_next;
                    break;
                }
                cur = self.meta[idx].hash_next;
            }
        }
        self.meta[f].hash_next = list.none;
    }

    /// The valid cell holding `key`, or null when it is not resident.
    pub fn lookup(self: Table, key: []const u8) ?u32 {
        if (self.buckets.len == 0 or self.meta.len == 0) return null;
        var cur = self.buckets[self.bucketOf(key)];
        var guard: usize = 0;
        while (cur >= 0 and guard < self.meta.len) : (guard += 1) {
            const idx: u32 = @intCast(cur);
            if (idx >= self.meta.len) break;
            if (self.meta[idx].valid != 0 and std.mem.eql(u8, self.keyOf(idx), key)) return idx;
            cur = self.meta[idx].hash_next;
        }
        return null;
    }

    /// Clear every bucket. The chains themselves live in the cell metadata,
    /// which the recency seed resets.
    pub fn clear(self: Table) void {
        @memset(self.buckets, list.none);
    }
};

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const index = @import("keycache_index.zig");

    const none: i32 = -1;

    /// A table over fixed-size keys, with everything caller-owned as the engine
    /// has it.
    const Fixture = struct {
        buckets: [4]i32 = .{ none, none, none, none },
        meta: [4]Cell = @splat(.{}),
        keys: [4 * 2]u8 = @splat(0),

        fn table(self: *Fixture, hash: ?index.HashFn, ctx: ?*anyopaque) Table {
            return .{
                .buckets = &self.buckets,
                .meta = &self.meta,
                .keys = &self.keys,
                .key_bytes = 2,
                .hash = hash,
                .hash_ctx = ctx,
            };
        }

        /// Store `key` as cell `idx`'s key and mark the cell live.
        fn place(self: *Fixture, idx: u32, key: [2]u8) void {
            @memcpy(self.keys[idx * 2 ..][0..2], &key);
            self.meta[idx].valid = 1;
        }
    };

    /// Everything lands in bucket 1, so the chain is what is under test.
    fn collide(_: ?*const anyopaque, _: u32, _: ?*anyopaque) callconv(.c) u32 {
        return 5;
    }

    /// Hash by the first key byte, so a caller can steer placement.
    fn firstByte(key: ?*const anyopaque, _: u32, _: ?*anyopaque) callconv(.c) u32 {
        const ptr: [*]const u8 = @ptrCast(key orelse return 0);
        return ptr[0];
    }

    /// Reports the context it was handed, so the plumbing is observable.
    fn viaCtx(_: ?*const anyopaque, _: u32, ctx: ?*anyopaque) callconv(.c) u32 {
        const ptr: *const u32 = @ptrCast(@alignCast(ctx orelse return 0));
        return ptr.*;
    }

    test "fnv1a matches the published offset basis on an empty key" {
        try std.testing.expectEqual(fnv.offset_basis, index.fnv1a(&.{}));
    }

    test "fnv1a folds the reference vector" {
        // FNV-1a 32-bit of "a" is 0xe40c292c, a published test vector.
        try std.testing.expectEqual(@as(u32, 0xe40c292c), index.fnv1a("a"));
    }

    test "fnv1a separates keys that differ in one byte" {
        try std.testing.expect(index.fnv1a(&.{ 1, 2 }) != index.fnv1a(&.{ 1, 3 }));
    }

    test "the built-in hash runs when the config injects none" {
        var fx: Fixture = .{};
        const t = fx.table(null, null);
        const key = [_]u8{ 7, 9 };
        try std.testing.expectEqual(index.fnv1a(&key) % 4, t.bucketOf(&key));
    }

    test "an injected hash replaces the built-in one" {
        var fx: Fixture = .{};
        const t = fx.table(firstByte, null);
        try std.testing.expectEqual(@as(u32, 2), t.bucketOf(&.{ 6, 0 }));
    }

    test "the hash context reaches the injected callback" {
        var fx: Fixture = .{};
        var ctx: u32 = 7;
        const t = fx.table(viaCtx, &ctx);
        try std.testing.expectEqual(@as(u32, 3), t.bucketOf(&.{ 0, 0 }));
    }

    test "the raw hash is folded into the bucket range" {
        var fx: Fixture = .{};
        const t = fx.table(collide, null);
        try std.testing.expectEqual(@as(u32, 1), t.bucketOf(&.{ 0, 0 }));
    }

    test "insert then lookup finds the cell" {
        var fx: Fixture = .{};
        const t = fx.table(null, null);
        fx.place(2, .{ 4, 4 });
        t.insert(2);

        try std.testing.expectEqual(@as(?u32, 2), t.lookup(&.{ 4, 4 }));
    }

    test "lookup misses a key nobody stored" {
        var fx: Fixture = .{};
        const t = fx.table(null, null);
        fx.place(0, .{ 1, 1 });
        t.insert(0);

        try std.testing.expectEqual(@as(?u32, null), t.lookup(&.{ 2, 2 }));
    }

    test "lookup walks a chain of colliding keys" {
        var fx: Fixture = .{};
        const t = fx.table(collide, null);
        fx.place(0, .{ 1, 0 });
        fx.place(1, .{ 2, 0 });
        fx.place(2, .{ 3, 0 });
        t.insert(0);
        t.insert(1);
        t.insert(2);

        try std.testing.expectEqual(@as(?u32, 0), t.lookup(&.{ 1, 0 }));
        try std.testing.expectEqual(@as(?u32, 1), t.lookup(&.{ 2, 0 }));
        try std.testing.expectEqual(@as(?u32, 2), t.lookup(&.{ 3, 0 }));
    }

    test "lookup skips a cell that is chained but not valid" {
        var fx: Fixture = .{};
        const t = fx.table(collide, null);
        fx.place(0, .{ 1, 0 });
        fx.place(1, .{ 1, 0 });
        t.insert(0);
        t.insert(1);
        // Cell 1 is the chain head and holds the same bytes; invalidate it.
        fx.meta[1].valid = 0;

        try std.testing.expectEqual(@as(?u32, 0), t.lookup(&.{ 1, 0 }));
    }

    test "remove takes the chain head out" {
        var fx: Fixture = .{};
        const t = fx.table(collide, null);
        fx.place(0, .{ 1, 0 });
        fx.place(1, .{ 2, 0 });
        t.insert(0);
        t.insert(1);

        t.remove(1);

        try std.testing.expectEqual(@as(?u32, null), t.lookup(&.{ 2, 0 }));
        try std.testing.expectEqual(@as(?u32, 0), t.lookup(&.{ 1, 0 }));
        try std.testing.expectEqual(none, fx.meta[1].hash_next);
    }

    test "remove takes a cell out of the middle of a chain" {
        var fx: Fixture = .{};
        const t = fx.table(collide, null);
        fx.place(0, .{ 1, 0 });
        fx.place(1, .{ 2, 0 });
        fx.place(2, .{ 3, 0 });
        t.insert(0);
        t.insert(1);
        t.insert(2);

        t.remove(1);

        try std.testing.expectEqual(@as(?u32, null), t.lookup(&.{ 2, 0 }));
        try std.testing.expectEqual(@as(?u32, 0), t.lookup(&.{ 1, 0 }));
        try std.testing.expectEqual(@as(?u32, 2), t.lookup(&.{ 3, 0 }));
    }

    test "remove of a cell that is not chained leaves the chain intact" {
        var fx: Fixture = .{};
        const t = fx.table(collide, null);
        fx.place(0, .{ 1, 0 });
        t.insert(0);
        fx.place(3, .{ 9, 0 });

        t.remove(3);

        try std.testing.expectEqual(@as(?u32, 0), t.lookup(&.{ 1, 0 }));
    }

    test "a corrupt chain ring terminates instead of spinning" {
        var fx: Fixture = .{};
        const t = fx.table(collide, null);
        fx.place(0, .{ 1, 0 });
        fx.place(1, .{ 2, 0 });
        fx.buckets[1] = 0;
        fx.meta[0].hash_next = 1;
        fx.meta[1].hash_next = 0;

        try std.testing.expectEqual(@as(?u32, null), t.lookup(&.{ 5, 5 }));
    }

    test "clear empties every bucket" {
        var fx: Fixture = .{};
        const t = fx.table(null, null);
        fx.place(1, .{ 8, 8 });
        t.insert(1);

        t.clear();

        try std.testing.expectEqual(@as(?u32, null), t.lookup(&.{ 8, 8 }));
        for (fx.buckets) |b| try std.testing.expectEqual(none, b);
    }

    test "keyOf addresses the key storage by stride" {
        var fx: Fixture = .{};
        const t = fx.table(null, null);
        fx.place(3, .{ 0xAB, 0xCD });

        try std.testing.expectEqualSlices(u8, &.{ 0xAB, 0xCD }, t.keyOf(3));
    }

    test "corrupt negative or out-of-range chain indices terminate cleanly" {
        var fx: Fixture = .{};
        const t = fx.table(collide, null);
        fx.place(0, .{ 1, 0 });
        fx.buckets[1] = -7;
        try std.testing.expectEqual(@as(?u32, null), t.lookup(&.{ 1, 0 }));
        t.remove(0);

        fx.buckets[1] = 99;
        try std.testing.expectEqual(@as(?u32, null), t.lookup(&.{ 1, 0 }));
        t.remove(0);
    }
};

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1796: Unified bounded zero-heap LRU tile/page cache with O(1) lookup,
//! pin protection, document/page invalidation, and strict runtime RAM-ceiling
//! enforcement for EK-RA8D2 SRAM/SDRAM budgets.
//! Tag: [Ring 2 / App Lib] {World: NS}

const std = @import("std");
const fmt = @import("format.zig");
const facade = @import("facade.zig");

pub const PixelFormat = fmt.PixelFormat;
pub const TileRequest = facade.TileRequest;
pub const DocumentProvider = facade.DocumentProvider;
pub const ReaderError = facade.ReaderError;

/// Error set for cache operations.
pub const CacheError = error{
    TileTooLarge,
    ExceedsRamCeiling,
    AllSlotsPinned,
};

/// Canonical lookup key uniquely identifying a rendered document tile.
pub const TileKey = struct {
    doc_id: u32,
    page_index: u32,
    tile_x: u16,
    tile_y: u16,
    tile_w: u16,
    tile_h: u16,
    zoom_q8_8: u16 = 256,
    pixel_format: PixelFormat = .gray8,
    margin_auto_crop: bool = false,

    /// Build a cache key from a document ID and `TileRequest`.
    pub fn fromRequest(doc_id: u32, req: TileRequest) TileKey {
        return .{
            .doc_id = doc_id,
            .page_index = req.page_index,
            .tile_x = req.tile_x,
            .tile_y = req.tile_y,
            .tile_w = req.tile_w,
            .tile_h = req.tile_h,
            .zoom_q8_8 = req.zoom_q8_8,
            .pixel_format = req.pixel_format,
            .margin_auto_crop = req.margin_auto_crop,
        };
    }

    pub fn eql(a: TileKey, b: TileKey) bool {
        return a.doc_id == b.doc_id and
            a.page_index == b.page_index and
            a.tile_x == b.tile_x and
            a.tile_y == b.tile_y and
            a.tile_w == b.tile_w and
            a.tile_h == b.tile_h and
            a.zoom_q8_8 == b.zoom_q8_8 and
            a.pixel_format == b.pixel_format and
            a.margin_auto_crop == b.margin_auto_crop;
    }

    /// Deterministic FNV-1a 64-bit hash for open-addressed table probing.
    pub fn hash(self: TileKey) u64 {
        var h: u64 = 0xcbf29ce484222325;
        const fields = [_]u64{
            self.doc_id,
            self.page_index,
            (@as(u64, self.tile_x) << 16) | self.tile_y,
            (@as(u64, self.tile_w) << 16) | self.tile_h,
            (@as(u64, self.zoom_q8_8) << 16) |
                (@as(u64, @backingInt(self.pixel_format)) << 8) |
                @intFromBool(self.margin_auto_crop),
        };
        for (fields) |word| {
            h ^= word;
            h *%= 0x100000001b3;
        }
        return h;
    }
};

/// Live telemetry and RAM-ceiling counters reported by `TileCache`.
pub const CacheStats = struct {
    hits: u64 = 0,
    misses: u64 = 0,
    inserts: u64 = 0,
    evictions: u64 = 0,
    pinned_skips: u64 = 0,
    prefetch_inserts: u64 = 0,
    prefetch_hits: u64 = 0,
    prefetch_evicted_unused: u64 = 0,
    used_bytes: usize = 0,
    peak_bytes: usize = 0,
    ram_ceiling_bytes: usize = 0,
    active_slots: usize = 0,
    max_slots: usize = 0,

    /// Cache hit rate in basis points (`0..10000`, where `9500 == 95.00%`).
    pub fn hitRateBps(self: CacheStats) u16 {
        const total: u128 = @as(u128, self.hits) + @as(u128, self.misses);
        if (total == 0) return 0;
        const scaled: u128 = (@as(u128, self.hits) * 10_000) / total;
        return @intCast(scaled);
    }
};

fn nextPow2(min_val: usize) usize {
    var p: usize = 4;
    while (p < min_val) : (p <<= 1) {}
    return p;
}

/// Zero-heap, comptime-bounded O(1) intrusive LRU tile/page cache.
pub fn TileCache(comptime max_slots: usize, comptime max_tile_bytes: usize) type {
    comptime {
        if (max_slots == 0 or max_slots > 4096) {
            @compileError("TileCache max_slots must be in 1..4096");
        }
        if (max_tile_bytes == 0) {
            @compileError("TileCache max_tile_bytes must be > 0");
        }
    }

    const hash_cap: usize = nextPow2(max_slots * 2);
    const hash_mask: usize = hash_cap - 1;
    const k_none: u16 = 0xFFFF;
    const k_tombstone: u16 = 0xFFFE;

    const SlotMeta = struct {
        key: TileKey = .{ .doc_id = 0, .page_index = 0, .tile_x = 0, .tile_y = 0, .tile_w = 0, .tile_h = 0 },
        byte_len: u32 = 0,
        crc32: u32 = 0,
        lru_prev: u16 = k_none,
        lru_next: u16 = k_none,
        pin_count: u8 = 0,
        is_prefetch: bool = false,
        was_read: bool = false,
        occupied: bool = false,
    };

    return struct {
        const Self = @This();

        pub const slot_capacity: usize = max_slots;
        pub const tile_byte_capacity: usize = max_tile_bytes;
        pub const pool_total_bytes: usize = max_slots * max_tile_bytes;

        slots: [max_slots]SlotMeta = @splat(.{}),
        hash_table: [hash_cap]u16 = @splat(k_none),
        storage: [max_slots][max_tile_bytes]u8 = undefined,
        lru_head: u16 = k_none,
        lru_tail: u16 = k_none,
        stats: CacheStats = .{
            .ram_ceiling_bytes = pool_total_bytes,
            .max_slots = max_slots,
        },

        /// Initialize an empty cache with the full static pool as its RAM ceiling.
        pub fn init() Self {
            return initWithCeiling(pool_total_bytes);
        }

        /// Initialize an empty cache enforcing `ceiling_bytes` (clamped to pool size).
        pub fn initWithCeiling(ceiling_bytes: usize) Self {
            var self: Self = .{};
            self.stats.ram_ceiling_bytes = @min(ceiling_bytes, pool_total_bytes);
            self.stats.max_slots = max_slots;
            return self;
        }

        /// Update the runtime RAM ceiling and immediately evict LRU tiles if over budget.
        pub fn setRamCeiling(self: *Self, ceiling_bytes: usize) CacheError!void {
            const clamped = @min(ceiling_bytes, pool_total_bytes);
            self.stats.ram_ceiling_bytes = clamped;
            while (self.stats.used_bytes > clamped) {
                if (!self.evictOneLru()) return error.AllSlotsPinned;
            }
        }

        /// Check presence without mutating LRU order or hit/miss counters.
        pub fn contains(self: *const Self, key: TileKey) bool {
            return self.findSlot(key) != k_none;
        }

        /// Look up a cached tile. On hit, promotes to MRU and returns pixel slice.
        pub fn get(self: *Self, key: TileKey) ?[]const u8 {
            const idx = self.findSlot(key);
            if (idx == k_none) {
                self.stats.misses += 1;
                return null;
            }
            self.stats.hits += 1;
            const slot = &self.slots[idx];
            if (slot.is_prefetch and !slot.was_read) {
                self.stats.prefetch_hits += 1;
            }
            slot.was_read = true;
            self.moveToHead(idx);
            return self.storage[idx][0..slot.byte_len];
        }

        /// Read cached CRC-32 for a key without updating hit counters.
        pub fn getCrc32(self: *const Self, key: TileKey) ?u32 {
            const idx = self.findSlot(key);
            if (idx == k_none) return null;
            return self.slots[idx].crc32;
        }

        /// Insert or update a tile, evicting unpinned LRU tiles to respect `ram_ceiling_bytes`.
        pub fn put(self: *Self, key: TileKey, pixels: []const u8, tile_crc32: u32, is_prefetch: bool) CacheError!void {
            if (pixels.len > max_tile_bytes) return error.TileTooLarge;
            if (pixels.len > self.stats.ram_ceiling_bytes) return error.ExceedsRamCeiling;

            const existing = self.findSlot(key);
            if (existing != k_none) {
                try self.updateExistingSlot(existing, pixels, tile_crc32, is_prefetch);
                return;
            }

            while (self.stats.active_slots >= max_slots or
                (self.stats.used_bytes + pixels.len > self.stats.ram_ceiling_bytes))
            {
                if (!self.evictOneLru()) return error.AllSlotsPinned;
            }

            const free_idx = self.findFreeSlot() orelse return error.AllSlotsPinned;
            @memcpy(self.storage[free_idx][0..pixels.len], pixels);
            self.slots[free_idx] = .{
                .key = key,
                .byte_len = @intCast(pixels.len),
                .crc32 = tile_crc32,
                .pin_count = 0,
                .is_prefetch = is_prefetch,
                .was_read = !is_prefetch,
                .occupied = true,
            };
            self.hashInsert(key, free_idx);
            self.pushHead(free_idx);

            self.stats.active_slots += 1;
            self.stats.used_bytes += pixels.len;
            if (self.stats.used_bytes > self.stats.peak_bytes) {
                self.stats.peak_bytes = self.stats.used_bytes;
            }
            self.stats.inserts += 1;
            if (is_prefetch) self.stats.prefetch_inserts += 1;
        }

        /// Cache-through helper: returns cached pixels or renders via `provider` and caches.
        pub fn fetchOrRender(
            self: *Self,
            doc_id: u32,
            provider: DocumentProvider,
            req: TileRequest,
        ) (ReaderError || CacheError)![]const u8 {
            const key = TileKey.fromRequest(doc_id, req);
            if (self.get(key)) |hit| return hit;

            try req.validate();
            const needed = req.requiredBytes();
            if (needed > max_tile_bytes) return error.TileTooLarge;
            if (needed > self.stats.ram_ceiling_bytes) return error.ExceedsRamCeiling;

            while (self.stats.active_slots >= max_slots or
                (self.stats.used_bytes + needed > self.stats.ram_ceiling_bytes))
            {
                if (!self.evictOneLru()) return error.AllSlotsPinned;
            }

            const slot_idx = self.findFreeSlot() orelse return error.AllSlotsPinned;
            const res = try provider.renderTile(req, self.storage[slot_idx][0..needed]);
            self.slots[slot_idx] = .{
                .key = key,
                .byte_len = @intCast(res.bytes_written),
                .crc32 = res.crc32,
                .pin_count = 0,
                .is_prefetch = false,
                .was_read = true,
                .occupied = true,
            };
            self.hashInsert(key, slot_idx);
            self.pushHead(slot_idx);

            self.stats.active_slots += 1;
            self.stats.used_bytes += res.bytes_written;
            if (self.stats.used_bytes > self.stats.peak_bytes) {
                self.stats.peak_bytes = self.stats.used_bytes;
            }
            self.stats.inserts += 1;
            return self.storage[slot_idx][0..res.bytes_written];
        }

        /// Pin a tile so it cannot be evicted while actively displayed.
        pub fn pin(self: *Self, key: TileKey) bool {
            const idx = self.findSlot(key);
            if (idx == k_none) return false;
            self.slots[idx].pin_count = self.slots[idx].pin_count +| 1;
            return true;
        }

        /// Release one pin reference on a cached tile.
        pub fn unpin(self: *Self, key: TileKey) bool {
            const idx = self.findSlot(key);
            if (idx == k_none) return false;
            if (self.slots[idx].pin_count > 0) {
                self.slots[idx].pin_count -= 1;
            }
            return true;
        }

        /// Evict all tiles belonging to `doc_id` (returns count removed).
        pub fn invalidateDocument(self: *Self, doc_id: u32) usize {
            var removed: usize = 0;
            for (&self.slots, 0..) |*slot, i| {
                if (slot.occupied and slot.key.doc_id == doc_id) {
                    self.removeSlot(@intCast(i), false);
                    removed += 1;
                }
            }
            return removed;
        }

        /// Evict all tiles belonging to `(doc_id, page_index)`.
        pub fn invalidatePage(self: *Self, doc_id: u32, page_index: u32) usize {
            var removed: usize = 0;
            for (&self.slots, 0..) |*slot, i| {
                if (slot.occupied and slot.key.doc_id == doc_id and slot.key.page_index == page_index) {
                    self.removeSlot(@intCast(i), false);
                    removed += 1;
                }
            }
            return removed;
        }

        /// Reset cache entries while preserving the configured RAM ceiling.
        pub fn clear(self: *Self) void {
            const ceiling = self.stats.ram_ceiling_bytes;
            self.slots = @splat(.{});
            self.hash_table = @splat(k_none);
            self.lru_head = k_none;
            self.lru_tail = k_none;
            self.stats = .{
                .ram_ceiling_bytes = ceiling,
                .max_slots = max_slots,
            };
        }

        fn updateExistingSlot(
            self: *Self,
            idx: u16,
            pixels: []const u8,
            tile_crc32: u32,
            is_prefetch: bool,
        ) CacheError!void {
            const old_len: usize = self.slots[idx].byte_len;
            if (pixels.len > old_len) {
                const delta = pixels.len - old_len;
                while (self.stats.used_bytes + delta > self.stats.ram_ceiling_bytes) {
                    if (!self.evictOneLruExcluding(idx)) return error.AllSlotsPinned;
                }
            }
            @memcpy(self.storage[idx][0..pixels.len], pixels);
            self.stats.used_bytes = self.stats.used_bytes - old_len + pixels.len;
            if (self.stats.used_bytes > self.stats.peak_bytes) {
                self.stats.peak_bytes = self.stats.used_bytes;
            }
            self.slots[idx].byte_len = @intCast(pixels.len);
            self.slots[idx].crc32 = tile_crc32;
            self.slots[idx].is_prefetch = is_prefetch;
            self.moveToHead(idx);
        }

        fn evictOneLru(self: *Self) bool {
            return self.evictOneLruExcluding(k_none);
        }

        fn evictOneLruExcluding(self: *Self, skip_idx: u16) bool {
            var cur = self.lru_tail;
            while (cur != k_none) {
                const prev = self.slots[cur].lru_prev;
                if (cur != skip_idx) {
                    if (self.slots[cur].pin_count == 0) {
                        self.removeSlot(cur, true);
                        return true;
                    }
                    self.stats.pinned_skips += 1;
                }
                cur = prev;
            }
            return false;
        }

        fn removeSlot(self: *Self, idx: u16, count_eviction: bool) void {
            const slot = &self.slots[idx];
            self.unlink(idx);
            self.hashDelete(slot.key);
            self.stats.used_bytes -= slot.byte_len;
            self.stats.active_slots -= 1;
            if (count_eviction) {
                self.stats.evictions += 1;
                if (slot.is_prefetch and !slot.was_read) {
                    self.stats.prefetch_evicted_unused += 1;
                }
            }
            slot.* = .{};
        }

        fn findFreeSlot(self: *const Self) ?u16 {
            for (&self.slots, 0..) |*slot, i| {
                if (!slot.occupied) return @intCast(i);
            }
            return null;
        }

        fn findSlot(self: *const Self, key: TileKey) u16 {
            var pos: usize = @intCast(key.hash() & hash_mask);
            var probes: usize = 0;
            while (probes < hash_cap) : (probes += 1) {
                const entry = self.hash_table[pos];
                if (entry == k_none) return k_none;
                if (entry != k_tombstone and self.slots[entry].occupied and self.slots[entry].key.eql(key)) {
                    return entry;
                }
                pos = (pos + 1) & hash_mask;
            }
            return k_none;
        }

        fn hashInsert(self: *Self, key: TileKey, slot_idx: u16) void {
            var pos: usize = @intCast(key.hash() & hash_mask);
            var probes: usize = 0;
            while (probes < hash_cap) : (probes += 1) {
                const entry = self.hash_table[pos];
                if (entry == k_none or entry == k_tombstone) {
                    self.hash_table[pos] = slot_idx;
                    return;
                }
                pos = (pos + 1) & hash_mask;
            }
        }

        fn hashDelete(self: *Self, key: TileKey) void {
            var pos: usize = @intCast(key.hash() & hash_mask);
            var probes: usize = 0;
            while (probes < hash_cap) : (probes += 1) {
                const entry = self.hash_table[pos];
                if (entry == k_none) return;
                if (entry != k_tombstone and self.slots[entry].occupied and self.slots[entry].key.eql(key)) {
                    self.hash_table[pos] = k_tombstone;
                    return;
                }
                pos = (pos + 1) & hash_mask;
            }
        }

        fn pushHead(self: *Self, idx: u16) void {
            self.slots[idx].lru_prev = k_none;
            self.slots[idx].lru_next = self.lru_head;
            if (self.lru_head != k_none) {
                self.slots[self.lru_head].lru_prev = idx;
            } else {
                self.lru_tail = idx;
            }
            self.lru_head = idx;
        }

        fn unlink(self: *Self, idx: u16) void {
            const prev = self.slots[idx].lru_prev;
            const next = self.slots[idx].lru_next;
            if (prev != k_none) {
                self.slots[prev].lru_next = next;
            } else {
                self.lru_head = next;
            }
            if (next != k_none) {
                self.slots[next].lru_prev = prev;
            } else {
                self.lru_tail = prev;
            }
            self.slots[idx].lru_prev = k_none;
            self.slots[idx].lru_next = k_none;
        }

        fn moveToHead(self: *Self, idx: u16) void {
            if (self.lru_head == idx) return;
            self.unlink(idx);
            self.pushHead(idx);
        }
    };
}

/// Compact SRAM-friendly tile cache: 16 slots x 16 KiB = 256 KiB pixel pool.
pub const CompactTileCache = TileCache(16, 16 * 1024);

/// Standard SDRAM-friendly tile cache: 32 slots x 32 KiB = 1 MiB pixel pool.
pub const StandardTileCache = TileCache(32, 32 * 1024);

test "TileCache LRU eviction, pinning, and runtime RAM ceiling enforcement" {
    const SmallCache = TileCache(4, 64);
    var cache = SmallCache.initWithCeiling(128);

    const k0: TileKey = .{ .doc_id = 1, .page_index = 0, .tile_x = 0, .tile_y = 0, .tile_w = 8, .tile_h = 8 };
    const k1: TileKey = .{ .doc_id = 1, .page_index = 1, .tile_x = 0, .tile_y = 0, .tile_w = 8, .tile_h = 8 };
    const k2: TileKey = .{ .doc_id = 1, .page_index = 2, .tile_x = 0, .tile_y = 0, .tile_w = 8, .tile_h = 8 };

    var p0: [64]u8 = @splat(0x10);
    var p1: [64]u8 = @splat(0x20);
    var p2: [64]u8 = @splat(0x30);

    try cache.put(k0, &p0, fmt.crc32(&p0), false);
    try cache.put(k1, &p1, fmt.crc32(&p1), false);
    try std.testing.expectEqual(@as(usize, 128), cache.stats.used_bytes);

    try std.testing.expect(cache.pin(k0));
    try cache.put(k2, &p2, fmt.crc32(&p2), true);
    try std.testing.expect(cache.contains(k0));
    try std.testing.expect(!cache.contains(k1));
    try std.testing.expect(cache.contains(k2));
    try std.testing.expectEqual(@as(u64, 1), cache.stats.evictions);
    try std.testing.expectEqual(@as(u64, 1), cache.stats.pinned_skips);

    const got = cache.get(k2) orelse unreachable;
    try std.testing.expectEqual(@as(u8, 0x30), got[0]);
    try std.testing.expectEqual(@as(u64, 1), cache.stats.prefetch_hits);

    try std.testing.expect(cache.pin(k2));
    try std.testing.expectError(error.AllSlotsPinned, cache.put(k1, &p1, fmt.crc32(&p1), false));

    try std.testing.expect(cache.unpin(k0));
    try std.testing.expectEqual(@as(usize, 2), cache.invalidateDocument(1));
    try std.testing.expectEqual(@as(usize, 0), cache.stats.used_bytes);
}

test "inline tile_cache nextPow2 handles floor, exact powers, and non-powers" {
    try std.testing.expectEqual(@as(usize, 4), nextPow2(0));
    try std.testing.expectEqual(@as(usize, 4), nextPow2(4));
    try std.testing.expectEqual(@as(usize, 8), nextPow2(5));
    try std.testing.expectEqual(@as(usize, 64), nextPow2(64));
    try std.testing.expectEqual(@as(usize, 128), nextPow2(65));
}

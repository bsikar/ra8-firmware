//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1796 integration tests: bounded LRU tile cache, runtime RAM ceiling
//! enforcement, dual-core CPU1 pre-render mailbox, and rapid-flip cancellation.

const std = @import("std");
const fw_reader = @import("fw_reader");

const facade = fw_reader.facade;
const adapters = fw_reader.adapters;
const tc = fw_reader.tile_cache;
const pq = fw_reader.prerender_queue;

test "dual-core CPU1 background pre-render delivers 95%+ hit rate on sequential page turns" {
    var epub = adapters.EpubAdapter.init(.{
        .title = "Long Novel",
        .page_count = 40,
        .chapter_count = 10,
    });
    const provider = epub.provider();

    const Cache = tc.TileCache(12, 1024);
    const Mailbox = pq.PrerenderMailbox(16, 4, 1024);

    var cache = Cache.initWithCeiling(8 * 1024); // Strict 8 KiB ceiling (max 8 tiles)
    var mailbox: Mailbox = .{};
    const planner: pq.PrefetchPlanner = .{ .lookahead_next = 2, .lookahead_prev = 1 };

    var page: u32 = 0;
    while (page < 30) : (page += 1) {
        const req: facade.TileRequest = .{
            .page_index = page,
            .tile_x = 0,
            .tile_y = 0,
            .tile_w = 32,
            .tile_h = 32,
            .pixel_format = .gray8,
        };
        const pixels = try cache.fetchOrRender(50, provider, req);
        try std.testing.expectEqual(@as(usize, 1024), pixels.len);
        try std.testing.expect(cache.stats.used_bytes <= 8 * 1024);

        _ = planner.submitMissing(50, page, 40, req, &cache, &mailbox);
        _ = mailbox.runCpu1Batch(provider, 4);
        _ = mailbox.drainCompletions(&cache);
    }

    // Pages 1..29 were pre-rendered by CPU1 ahead of CPU0 turning the page!
    try std.testing.expectEqual(@as(u64, 1), cache.stats.misses);
    try std.testing.expectEqual(@as(u64, 29), cache.stats.hits);
    try std.testing.expect(cache.stats.hitRateBps() >= 9600);
    try std.testing.expect(cache.stats.prefetch_hits >= 28);
    try std.testing.expect(cache.stats.peak_bytes <= 8 * 1024);
    try std.testing.expect(cache.stats.evictions > 0);
}

test "rapid page-flip generation cancellation leaks zero staging slots" {
    var pdf = adapters.PdfAdapter.init(.{ .page_count = 100 });
    const provider = pdf.provider();

    const Cache = tc.TileCache(8, 512);
    const Mailbox = pq.PrerenderMailbox(16, 4, 512);

    var cache = Cache.init();
    var mailbox: Mailbox = .{};

    // Enqueue 4 jobs across generation 1, then immediately flip pages (bump generation).
    for (0..4) |i| {
        const req: facade.TileRequest = .{
            .page_index = @intCast(i + 1),
            .tile_x = 0,
            .tile_y = 0,
            .tile_w = 32,
            .tile_h = 32,
            .pixel_format = .gray4,
        };
        try std.testing.expect(mailbox.submit(77, req, .next_page_1));
    }
    // All 4 staging slots busy; 5th submit must drop cleanly.
    try std.testing.expect(!mailbox.submit(77, .{
        .page_index = 5,
        .tile_x = 0,
        .tile_y = 0,
        .tile_w = 32,
        .tile_h = 32,
        .pixel_format = .gray4,
    }, .next_page_2));

    _ = mailbox.bumpGeneration();
    _ = mailbox.runCpu1Batch(provider, 8);
    const drained = mailbox.drainCompletions(&cache);
    try std.testing.expectEqual(@as(usize, 0), drained.committed);
    try std.testing.expectEqual(@as(usize, 4), drained.discarded_stale);

    // Every staging slot must now be released and reusable for generation 2!
    for (0..4) |i| {
        const req: facade.TileRequest = .{
            .page_index = @intCast(50 + i),
            .tile_x = 0,
            .tile_y = 0,
            .tile_w = 32,
            .tile_h = 32,
            .pixel_format = .gray4,
        };
        try std.testing.expect(mailbox.submit(77, req, .next_page_1));
    }
    _ = mailbox.runCpu1Batch(provider, 8);
    const drained2 = mailbox.drainCompletions(&cache);
    try std.testing.expectEqual(@as(usize, 4), drained2.committed);
    try std.testing.expectEqual(@as(usize, 4), cache.stats.active_slots);
}

test "runtime setRamCeiling shrinks cache and respects pinned tiles" {
    const Cache = tc.TileCache(6, 256);
    var cache = Cache.initWithCeiling(1536);

    var pixels: [256]u8 = @splat(0x77);
    for (0..6) |i| {
        const key: tc.TileKey = .{ .doc_id = 3, .page_index = @intCast(i), .tile_x = 0, .tile_y = 0, .tile_w = 16, .tile_h = 16 };
        try cache.put(key, &pixels, 0x1234, false);
    }
    const pinned_key: tc.TileKey = .{ .doc_id = 3, .page_index = 0, .tile_x = 0, .tile_y = 0, .tile_w = 16, .tile_h = 16 };
    try std.testing.expect(cache.pin(pinned_key));

    try cache.setRamCeiling(512);
    try std.testing.expectEqual(@as(usize, 512), cache.stats.used_bytes);
    try std.testing.expect(cache.contains(pinned_key));
    try std.testing.expectEqual(@as(usize, 2), cache.stats.active_slots);

    try std.testing.expectEqual(@as(usize, 1), cache.invalidatePage(3, 0));
    try std.testing.expect(!cache.contains(pinned_key));
}

test "PrefetchPlanner handles maxInt(u32) and out-of-range current_page without overflow" {
    const planner: pq.PrefetchPlanner = .{ .lookahead_next = 3, .lookahead_prev = 1 };
    const tmpl: facade.TileRequest = .{ .page_index = 0, .tile_x = 0, .tile_y = 0, .tile_w = 8, .tile_h = 8 };
    var plan: [8]pq.PlannedPrefetch = undefined;

    try std.testing.expectEqual(@as(usize, 0), planner.planNeighbors(std.math.maxInt(u32), 10, tmpl, &plan));
    try std.testing.expectEqual(@as(usize, 0), planner.planNeighbors(10, 10, tmpl, &plan));

    const max_total = std.math.maxInt(u32);
    const n = planner.planNeighbors(max_total - 1, max_total, tmpl, &plan);
    try std.testing.expectEqual(@as(usize, 1), n);
    try std.testing.expectEqual(max_total - 2, plan[0].request.page_index);
    try std.testing.expectEqual(pq.PrerenderPriority.prev_page_1, plan[0].priority);
}

test "CacheStats.hitRateBps handles u64 hits+misses overflow and TileCache handles high tombstone churn" {
    const big: tc.CacheStats = .{ .hits = std.math.maxInt(u64), .misses = std.math.maxInt(u64) };
    try std.testing.expectEqual(@as(u16, 5000), big.hitRateBps());

    const SmallCache = tc.TileCache(4, 32);
    var cache = SmallCache.init();
    var buf: [32]u8 = @splat(0x5A);
    for (0..128) |i| {
        const k: tc.TileKey = .{ .doc_id = 1, .page_index = @intCast(i), .tile_x = 0, .tile_y = 0, .tile_w = 8, .tile_h = 4 };
        buf[0] = @truncate(i);
        try cache.put(k, &buf, @intCast(i), false);
        try std.testing.expectEqual(@as(u8, @truncate(i)), cache.get(k).?[0]);
    }
    try std.testing.expectEqual(@as(usize, 4), cache.stats.active_slots);
    try std.testing.expectEqual(@as(u64, 124), cache.stats.evictions);
}

test "SpscRing survives u32 head/tail index wraparound across 0xFFFFFFFF" {
    var ring: pq.SpscRing(u32, 4) = .{
        .head = std.math.maxInt(u32) - 1,
        .tail = std.math.maxInt(u32) - 1,
    };
    try std.testing.expect(ring.isEmpty());
    for (0..4) |i| try std.testing.expect(ring.push(@intCast(100 + i)));
    try std.testing.expect(ring.isFull());
    try std.testing.expect(!ring.push(999));
    for (0..4) |i| try std.testing.expectEqual(@as(?u32, @intCast(100 + i)), ring.pop());
    try std.testing.expect(ring.isEmpty());
}

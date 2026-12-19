//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit and integration tests for CRC-32 journaled annotations store (RA8FW-1783)
//! and reading statistics tracker (RA8FW-1784).

const std = @import("std");
const lib = @import("fw_library");

test "annotations store auto-compacts across multiple generations in strict NOR-flash mode" {
    // Deliberately small flash (16 KB -> two 8 KB ping-pong regions) to trigger
    // multiple automatic compactions under realistic churn.
    var flash: [16 * 1024]u8 = undefined;
    var slice_store = lib.SliceStorage.initErased(&flash, 4096);
    slice_store.nor_flash_mode = true;

    const Store = lib.AnnotationStore(.{ .max_annotations = 32, .max_bookmarks = 16, .max_books = 8 });
    var store = try Store.format(slice_store.storage());

    // Create 10 highlights, update notes repeatedly, delete half, and verify
    // automatic ping-pong compaction reclaims journal space cleanly.
    var ids: [10]u32 = undefined;
    for (0..10) |i| {
        var ann = lib.Annotation{
            .book_id = @intCast((i % 2) + 1),
            .chapter_idx = @intCast(i),
            .page_offset = @intCast(i * 64),
            .length = 32,
            .color = @fromBackingInt(@intCast(@as(u8, @intCast(i % 6)))),
            .created_at_s = 1_700_000_000 + i,
            .updated_at_s = 1_700_000_000 + i,
        };
        try ann.setQuote("Sample highlighted passage for NOR flash compaction testing.");
        try ann.setNote("Initial note");
        ids[i] = try store.upsertAnnotation(ann);
    }

    // Repeated note edits + progress updates to force >= 3 compactions across
    // alternating ping-pong regions (0 -> 1 -> 0 -> 1).
    for (0..150) |round| {
        const target = ids[round % 10];
        var note_buf: [64]u8 = undefined;
        const note = std.fmt.bufPrint(&note_buf, "Revision #{d} for highlight {d}", .{ round, target }) catch unreachable;
        try store.updateAnnotationNote(target, note, 1_700_001_000 + round);
        try store.setProgress(.{
            .book_id = 1,
            .chapter_idx = @intCast(round % 12),
            .page_idx = @intCast(round),
            .total_pages = 250,
            .chapter_offset = @intCast(round * 128),
            .percent_x100 = @intCast((round * 100) % 10000),
            .updated_at_s = 1_700_001_000 + round,
        });
    }

    // Delete odd-indexed annotations.
    for (0..10) |i| {
        if (i % 2 == 1) try store.deleteAnnotation(ids[i]);
    }

    try std.testing.expect(store.generation >= 3);

    // Reopen from flash and verify exact final state.
    const reopened = try Store.open(slice_store.storage());
    try std.testing.expectEqual(store.generation, reopened.generation);
    try std.testing.expectEqual(@as(usize, 5), reopened.annotationCount());
    for (0..10) |i| {
        if (i % 2 == 1) {
            try std.testing.expect(reopened.getAnnotation(ids[i]) == null);
        } else {
            try std.testing.expect(reopened.getAnnotation(ids[i]) != null);
        }
    }
    const p1 = reopened.getProgress(1).?;
    try std.testing.expectEqual(@as(u16, 149), p1.page_idx);
}

test "reading stats clamps idle dwell, filters skims, falls back to global speed, and recovers corrupt slot" {
    var stats = lib.ReadingStats.init();
    const base_day: u64 = 20_100 * 86400;

    // Session 1 on Book 10: steady 1.50 pages/min (40s/page -> 150 x100).
    stats.startSession(10, base_day + 1000);
    var t = base_day + 1000;
    for (0..8) |_| {
        t += 40;
        try stats.recordPageTurn(1, t);
    }
    // User leaves screen open for 1 hour (3600s) before turning 1 page -> clamped to 300s!
    t += 3600;
    try stats.recordPageTurn(1, t);
    // Rapid 1-second skim -> ignored by EWMA speed estimator (< min_page_dwell_s = 2).
    t += 1;
    try stats.recordPageTurn(1, t);
    const s1 = try stats.endSession(t);
    try std.testing.expectEqual(@as(u32, 10), s1.pages_read);
    try std.testing.expectEqual(@as(u32, 8 * 40 + 300 + 1), s1.seconds_read);

    // Unread Book 99 falls back to global EWMA speed.
    const ppm99 = stats.effectivePagesPerMinX100(99);
    try std.testing.expect(ppm99 > 50 and ppm99 < 200);
    const ttf99 = stats.estimateTimeToFinishBookSeconds(99, 100).?;
    try std.testing.expect(ttf99 > 1800 and ttf99 < 12000);

    // 4 consecutive days of reading -> 4-day streak and accurate range totals.
    for (1..4) |d| {
        const dt = base_day + @as(u64, @intCast(d)) * 86400 + 500;
        stats.startSession(10, dt);
        try stats.recordPageTurn(4, dt + 160);
        _ = try stats.endSession(dt + 160);
    }
    try std.testing.expectEqual(@as(u32, 4), stats.currentStreakDays(20_103, 120));
    try std.testing.expectEqual(@as(u64, 22), stats.totalPagesInRange(20_100, 20_103));

    // Dual-slot flash save: save gen 1 and gen 2, then corrupt gen 2 slot and verify gen 1 loads!
    var flash: [16 * 1024]u8 = undefined;
    var slice_store = lib.SliceStorage.initErased(&flash, 4096);
    try stats.saveToStorage(slice_store.storage()); // gen 1 -> slot 1
    try std.testing.expectEqual(@as(u64, 1), stats.generation);

    stats.startSession(10, base_day + 4 * 86400 + 100);
    try stats.recordPageTurn(3, base_day + 4 * 86400 + 220);
    _ = try stats.endSession(base_day + 4 * 86400 + 220);
    try stats.saveToStorage(slice_store.storage()); // gen 2 -> slot 0
    try std.testing.expectEqual(@as(u64, 2), stats.generation);

    // Corrupt slot 0 (gen 2).
    flash[100] ^= 0xFF;
    const recovered = try lib.ReadingStats.loadFromStorage(slice_store.storage());
    try std.testing.expectEqual(@as(u64, 1), recovered.generation);
    try std.testing.expectEqual(@as(u64, 22), recovered.total_pages_read);
}

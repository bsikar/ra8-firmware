//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding Cortex-M85 (`thumb-freestanding-eabihf`) compile smoke target
//! exercising every subsystem of `fw_library` with zero heap, zero libc, and
//! zero OS dependencies.

const lib = @import("fw_library");

var flash_index: [16 * 1024]u8 = @splat(0xFF);
var flash_ann: [16 * 1024]u8 = @splat(0xFF);
var flash_stats: [16 * 1024]u8 = @splat(0xFF);

var index_ws: lib.CompactWorkspace = .{};
var query_scratch: lib.QueryScratch = .{};
var query_hits: [4]lib.SearchHit = undefined;
var export_buf: [2048]u8 = undefined;

const SmallStore = lib.AnnotationStore(.{ .max_annotations = 8, .max_bookmarks = 4, .max_books = 4 });
var ann_store_storage: lib.SliceStorage = undefined;
var ann_store: SmallStore = undefined;
var stats_state: lib.ReadingStats = .{};

pub export fn fw_library_freestanding_smoke() u32 {
    const sample = "Cortex-M85 pure-Zig embedded reader search index 東京図書館.";

    // 1. Search index + query
    var idx_storage = lib.SliceStorage.initErased(&flash_index, 4096);
    var idx = lib.SearchIndex.format(idx_storage.storage()) catch return 1;
    index_ws.reset();
    _ = idx.addPage(&index_ws, 1, 0, 0, 0, 0, sample) catch return 2;
    idx.flushWorkspace(&index_ws) catch return 3;

    const src = lib.SliceTextSource{ .data = sample };
    const summary = lib.search(
        &idx,
        src.textSource(),
        "embedded reader",
        .{ .mode = .phrase },
        &query_scratch,
        &query_hits,
    ) catch return 4;

    // 2. Journaled annotations store
    ann_store_storage = lib.SliceStorage.initErased(&flash_ann, 4096);
    ann_store = SmallStore.format(ann_store_storage.storage()) catch return 5;
    var a = lib.Annotation{ .book_id = 1, .chapter_idx = 0, .page_offset = 0, .length = 10, .color = .yellow };
    a.setQuote("pure-Zig") catch return 6;
    a.setNote("freestanding") catch return 7;
    _ = ann_store.upsertAnnotation(a) catch return 8;

    // 3. Reading statistics
    stats_state = lib.ReadingStats.init();
    stats_state.startSession(1, 86400);
    stats_state.recordPageTurn(2, 86460) catch return 9;
    _ = stats_state.endSession(86460) catch return 10;
    var stats_storage = lib.SliceStorage.initErased(&flash_stats, 4096);
    stats_state.saveToStorage(stats_storage.storage()) catch return 11;

    // 4. JSON & Markdown export/import
    var anns: [2]lib.Annotation = undefined;
    var bms: [2]lib.Bookmark = undefined;
    var prog: ?lib.ReadingProgress = null;
    const jlen = lib.exportJson(.{ .book_id = 1, .title = "T", .author = "A" }, ann_store.annotations[0..1], bms[0..0], null, &export_buf) catch return 12;
    const jsum = lib.importJson(export_buf[0..jlen], &anns, &bms, &prog) catch return 13;

    const mlen = lib.exportMarkdown(.{ .book_id = 1, .title = "T", .author = "A" }, ann_store.annotations[0..1], bms[0..0], null, &export_buf) catch return 14;
    const msum = lib.importMarkdown(export_buf[0..mlen], &anns, &bms, &prog) catch return 15;

    return @intCast(summary.hits_found + jsum.annotations_imported + msum.annotations_imported);
}

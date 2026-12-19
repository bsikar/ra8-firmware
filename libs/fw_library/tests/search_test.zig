//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit and integration tests for on-flash inverted search index (RA8FW-1781)
//! and phrase/prefix/boolean book search API (RA8FW-1782).

const std = @import("std");
const lib = @import("fw_library");

test "incremental multi-segment indexing, book tombstones, and reopen persistence" {
    var flash: [128 * 1024]u8 = undefined;
    var slice_store = lib.SliceStorage.initErased(&flash, 4096);
    slice_store.nor_flash_mode = true;

    const corpus =
        "Book1 Ch0: Ephemeral quantum resonators achieve cryogenic stability.\n" ++
        "Book1 Ch1: Optical interferometry measures sub-femtometer drift.\n" ++
        "Book2 Ch0: Ephemeral optical lattices trap ultracold rubidium atoms.\n" ++
        "Book3 Ch0: 한국어 전자책 검색 및 日本語全文検索エンジン検証。\n";

    var off0: u32 = 0;
    const nl0 = std.mem.indexOfScalar(u8, corpus, '\n').? + 1;
    const nl1 = std.mem.indexOfScalarPos(u8, corpus, nl0, '\n').? + 1;
    const nl2 = std.mem.indexOfScalarPos(u8, corpus, nl1, '\n').? + 1;
    off0 = 0;

    // Segment 1: Book 1
    var idx = try lib.SearchIndex.format(slice_store.storage());
    var ws = lib.CompactWorkspace{};
    _ = try idx.addPage(&ws, 1, 0, 0, 0, 0, corpus[0..nl0]);
    _ = try idx.addPage(&ws, 1, 1, 0, 0, @intCast(nl0), corpus[nl0..nl1]);
    try idx.flushWorkspace(&ws);

    // Segment 2: Book 2 (incremental append after reopen)
    var idx2 = try lib.SearchIndex.open(slice_store.storage());
    _ = try idx2.addPage(&ws, 2, 0, 0, 0, @intCast(nl1), corpus[nl1..nl2]);
    try idx2.flushWorkspace(&ws);

    // Segment 3: Book 3 (CJK + Hangul)
    _ = try idx2.addPage(&ws, 3, 0, 0, 0, @intCast(nl2), corpus[nl2..]);
    try idx2.flushWorkspace(&ws);
    try std.testing.expectEqual(@as(u16, 3), idx2.manifest.segment_count);

    const src = lib.SliceTextSource{ .data = corpus };
    var scratch = lib.QueryScratch{};
    var hits: [8]lib.SearchHit = undefined;

    // "ephemeral" appears in Book 1 and Book 2 across 2 segments.
    const res_all = try lib.search(&idx2, src.textSource(), "ephemeral", .{ .mode = .phrase }, &scratch, &hits);
    try std.testing.expectEqual(@as(usize, 2), res_all.hits_found);
    try std.testing.expectEqual(@as(u32, 1), hits[0].book_id);
    try std.testing.expectEqual(@as(u32, 2), hits[1].book_id);

    // Filter by book_id = 2.
    const res_b2 = try lib.search(&idx2, src.textSource(), "ephemeral", .{ .mode = .phrase, .book_id = 2 }, &scratch, &hits);
    try std.testing.expectEqual(@as(usize, 1), res_b2.hits_found);
    try std.testing.expectEqual(@as(u32, 2), hits[0].book_id);

    // Korean Hangul + Japanese CJK search.
    const res_ko = try lib.search(&idx2, src.textSource(), "전자책 검색", .{ .mode = .phrase }, &scratch, &hits);
    try std.testing.expectEqual(@as(usize, 1), res_ko.hits_found);
    try std.testing.expectEqual(@as(u32, 3), hits[0].book_id);

    const res_ja = try lib.search(&idx2, src.textSource(), "日本語全文検索", .{ .mode = .phrase }, &scratch, &hits);
    try std.testing.expectEqual(@as(usize, 1), res_ja.hits_found);
    try std.testing.expectEqualStrings("日本語全文検索", hits[0].matchedSlice());

    // Delete Book 1 via tombstone, reopen, and verify Book 1 is hidden.
    try idx2.deleteBook(1);
    var idx3 = try lib.SearchIndex.open(slice_store.storage());
    const res_after_del = try lib.search(&idx3, src.textSource(), "ephemeral", .{ .mode = .phrase }, &scratch, &hits);
    try std.testing.expectEqual(@as(usize, 1), res_after_del.hits_found);
    try std.testing.expectEqual(@as(u32, 2), hits[0].book_id);

    // Un-tombstone Book 1 and confirm hits reappear.
    try idx3.clearTombstone(1);
    const res_restored = try lib.search(&idx3, src.textSource(), "ephemeral", .{ .mode = .phrase }, &scratch, &hits);
    try std.testing.expectEqual(@as(usize, 2), res_restored.hits_found);
}

test "2-char prefix, 1-char fallback scan, accents, and CRC tamper detection" {
    const text = "Éclair recipes and quantum acoustics. Quick quasar observations. 中文字テスト。";
    var flash: [64 * 1024]u8 = undefined;
    var slice_store = lib.SliceStorage.initErased(&flash, 4096);
    var idx = try lib.SearchIndex.format(slice_store.storage());
    var ws = lib.CompactWorkspace{};
    _ = try idx.addPage(&ws, 5, 0, 0, 0, 0, text);
    try idx.flushWorkspace(&ws);

    const src = lib.SliceTextSource{ .data = text };
    var scratch = lib.QueryScratch{};
    var hits: [8]lib.SearchHit = undefined;

    // 2-char prefix "qu" uses indexed prefix2 token (NOT fallback scan!).
    const r_qu = try lib.search(
        &idx,
        src.textSource(),
        "qu",
        .{ .mode = .prefix, .max_matches_per_page = 4 },
        &scratch,
        &hits,
    );
    try std.testing.expect(!r_qu.used_fallback_scan);
    try std.testing.expectEqual(@as(usize, 3), r_qu.hits_found); // quantum, Quick, quasar

    // Latin-1 uppercase accent folding: "éclair" matches "Éclair".
    const r_acc = try lib.search(&idx, src.textSource(), "éclair", .{ .mode = .phrase }, &scratch, &hits);
    try std.testing.expectEqual(@as(usize, 1), r_acc.hits_found);

    // Single CJK character triggers fallback scan and still finds "文" inside "中文字".
    const r_1cjk = try lib.search(&idx, src.textSource(), "文", .{ .mode = .phrase }, &scratch, &hits);
    try std.testing.expect(r_1cjk.used_fallback_scan);
    try std.testing.expectEqual(@as(usize, 1), r_1cjk.hits_found);

    // Segment integrity passes before tamper, fails after flipping a payload byte.
    const seg = idx.manifest.segments[0];
    try std.testing.expect(try idx.verifySegmentIntegrity(seg));
    flash[@intCast(seg.offset + lib.search_index.SEGMENT_HEADER_BYTES + 4)] ^= 0x55;
    try std.testing.expect(!(try idx.verifySegmentIntegrity(seg)));
}

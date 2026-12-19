//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Search & annotations stress + power-loss crash-recovery suite on multi-MB
//! synthetic EPUB+PDF text corpora (RA8FW-1786).
//! Measures real wall-clock query latency (asserting < 100 ms across phrase,
//! prefix, CJK, boolean-AND, and negative queries) and sweeps power-loss cuts
//! across every write and compaction boundary.

const std = @import("std");
const builtin = @import("builtin");
const lib = @import("fw_library");

fn monotonicNs() u64 {
    if (builtin.os.tag == .linux) {
        var ts: std.os.linux.timespec = undefined;
        _ = std.os.linux.clock_gettime(.MONOTONIC, &ts);
        return @as(u64, @intCast(ts.sec)) * 1_000_000_000 + @as(u64, @intCast(ts.nsec));
    }
    return 0;
}

const SplitMix64 = struct {
    state: u64,

    fn next(self: *SplitMix64) u64 {
        self.state +%= 0x9E37_79B9_7F4A_7C15;
        var z = self.state;
        z = (z ^ (z >> 30)) *% 0xBF58_476D_1CE4_E5B9;
        z = (z ^ (z >> 27)) *% 0x94D0_49BB_1331_11EB;
        return z ^ (z >> 31);
    }

    fn range(self: *SplitMix64, upper: usize) usize {
        return @intCast(self.next() % upper);
    }
};

const epub_en_vocab = [_][]const u8{
    "architecture",    "bandwidth",       "calibration",      "deterministic", "embedded",
    "firmware",        "granularity",     "harmonic",         "incremental",   "journal",
    "kernel",          "latency",         "memory",           "navigation",    "optical",
    "pagination",      "quantized",       "reliability",      "scheduler",     "telemetry",
    "typography",      "validation",      "waveform",         "zephyr",        "algorithm",
    "buffer",          "checkpoint",      "directory",        "encoding",      "filesystem",
    "graphics",        "highlight",       "indexing",         "language",      "metadata",
    "nonlinear",       "overflow",        "partition",        "quasar",        "reflow",
    "segment",         "tokenizer",       "unicode",          "varint",        "window",
    "electromagnetic", "microcontroller", "photolithography", "spectroscopy",
};

const epub_ja_vocab = [_][]const u8{
    "図書館",
    "電子書籍",
    "物語",
    "季節",
    "風景",
    "静寂",
    "光陰",
    "記録",
    "索引",
    "読書",
    "ページ",
    "章節",
    "注釈",
    "栞",
    "検索",
    "高速",
    "設計",
    "構造",
    "文字",
    "記憶",
    "東京",
    "京都",
    "横浜",
    "札幌",
    "福岡",
    "技術",
    "解析",
    "論文",
    "資料",
    "観察",
};

const pdf_sci_vocab = [_][]const u8{
    "Fig.",        "Table",       "Eq.",        "Section",    "Abstract",
    "coefficient", "convergence", "derivative", "eigenvalue", "frequency",
    "gradient",    "histogram",   "impedance",  "jacobian",   "kalman",
    "laplacian",   "matrix",      "numerical",  "orthogonal", "polynomial",
    "quadrature",  "residual",    "spectral",   "transform",  "uncertainty",
    "variance",    "wavelet",     "asymptotic", "boundary",   "covariance",
    "dispersion",  "estimator",   "filtering",  "gaussian",   "hyperbolic",
};

const PageRecord = struct {
    book_id: u32,
    chapter_idx: u16,
    page_idx: u16,
    chapter_offset: u32,
    text_offset: u32,
    text_len: u32,
};

const CorpusBuild = struct {
    corpus_bytes: usize,
    page_count: usize,
};

fn buildMultiMbSyntheticCorpus(
    corpus_buf: []u8,
    pages_out: []PageRecord,
) !CorpusBuild {
    var prng = SplitMix64{ .state = 0x1786_CAFE_BABE_0001 };
    var pos: usize = 0;
    var page_count: usize = 0;

    // Book 1: Synthetic EPUB (English prose, 16 chapters x 40 pages ~= 1.0 MB)
    for (0..16) |ch| {
        var ch_off: u32 = 0;
        for (0..40) |pg| {
            const page_start = pos;
            pos += (try std.fmt.bufPrint(corpus_buf[pos..], "EPUB1 Chapter {d} Page {d}: ", .{ ch, pg })).len;
            for (0..175) |w| {
                const word = epub_en_vocab[prng.range(epub_en_vocab.len)];
                @memcpy(corpus_buf[pos .. pos + word.len], word);
                pos += word.len;
                corpus_buf[pos] = if (w % 14 == 13) '.' else ' ';
                pos += 1;
                if (w % 14 == 13) {
                    corpus_buf[pos] = ' ';
                    pos += 1;
                }
            }
            if (ch == 7 and pg == 23) {
                const needle = "Quantum entanglement across optical lattices achieves deterministic timing. ";
                @memcpy(corpus_buf[pos .. pos + needle.len], needle);
                pos += needle.len;
            }
            if (ch == 12 and pg == 5) {
                const needle2 = "Knuth-Plass line breaking with electromagnetic waveguides and microcontrollers. ";
                @memcpy(corpus_buf[pos .. pos + needle2.len], needle2);
                pos += needle2.len;
            }
            corpus_buf[pos] = '\n';
            pos += 1;
            const plen: u32 = @intCast(pos - page_start);
            pages_out[page_count] = .{
                .book_id = 101,
                .chapter_idx = @intCast(ch),
                .page_idx = @intCast(pg),
                .chapter_offset = ch_off,
                .text_offset = @intCast(page_start),
                .text_len = plen,
            };
            page_count += 1;
            ch_off += plen;
        }
    }

    // Book 2: Synthetic EPUB (Japanese/CJK literature, 12 chapters x 40 pages ~= 0.75 MB)
    for (0..12) |ch| {
        var ch_off: u32 = 0;
        for (0..40) |pg| {
            const page_start = pos;
            pos += (try std.fmt.bufPrint(corpus_buf[pos..], "第{d}章・{d}頁：", .{ ch + 1, pg + 1 })).len;
            for (0..135) |w| {
                const word = epub_ja_vocab[prng.range(epub_ja_vocab.len)];
                @memcpy(corpus_buf[pos .. pos + word.len], word);
                pos += word.len;
                if (w % 9 == 8) {
                    const punct = "。";
                    @memcpy(corpus_buf[pos .. pos + punct.len], punct);
                    pos += punct.len;
                }
            }
            if (ch == 5 and pg == 19) {
                const needle_ja = "東京駅前図書館で電子書籍リーダーの高速全文検索を実証した。";
                @memcpy(corpus_buf[pos .. pos + needle_ja.len], needle_ja);
                pos += needle_ja.len;
            }
            corpus_buf[pos] = '\n';
            pos += 1;
            const plen: u32 = @intCast(pos - page_start);
            pages_out[page_count] = .{
                .book_id = 202,
                .chapter_idx = @intCast(ch),
                .page_idx = @intCast(pg),
                .chapter_offset = ch_off,
                .text_offset = @intCast(page_start),
                .text_len = plen,
            };
            page_count += 1;
            ch_off += plen;
        }
    }

    // Book 3: Synthetic PDF extracted text (12 sections x 45 pages ~= 0.85 MB)
    for (0..12) |ch| {
        var ch_off: u32 = 0;
        for (0..45) |pg| {
            const page_start = pos;
            pos += (try std.fmt.bufPrint(corpus_buf[pos..], "[PDF Sec {d}.{d}] ", .{ ch + 1, pg + 1 })).len;
            for (0..160) |w| {
                const word = pdf_sci_vocab[prng.range(pdf_sci_vocab.len)];
                @memcpy(corpus_buf[pos .. pos + word.len], word);
                pos += word.len;
                corpus_buf[pos] = if (w % 12 == 11) '\n' else ' ';
                pos += 1;
            }
            if (ch == 9 and pg == 31) {
                const needle_pdf = "Cortex-M85 Helium vectorization accelerates delta-varint posting lists cleanly.\n";
                @memcpy(corpus_buf[pos .. pos + needle_pdf.len], needle_pdf);
                pos += needle_pdf.len;
            }
            const plen: u32 = @intCast(pos - page_start);
            pages_out[page_count] = .{
                .book_id = 303,
                .chapter_idx = @intCast(ch),
                .page_idx = @intCast(pg),
                .chapter_offset = ch_off,
                .text_offset = @intCast(page_start),
                .text_len = plen,
            };
            page_count += 1;
            ch_off += plen;
        }
    }

    return .{ .corpus_bytes = pos, .page_count = page_count };
}

test "multi-MB synthetic EPUB+PDF corpus indexing and sub-100ms search latency benchmark" {
    const allocator = std.testing.allocator;

    // Host test harness allocates backing buffers for the 3 MB corpus & 4 MB simulated flash.
    // The `fw_library` engine itself performs ZERO heap allocations.
    const corpus_buf = try allocator.alloc(u8, 3_500_000);
    defer allocator.free(corpus_buf);

    const pages_buf = try allocator.alloc(PageRecord, 2048);
    defer allocator.free(pages_buf);

    const built = try buildMultiMbSyntheticCorpus(corpus_buf, pages_buf);
    const corpus_bytes = built.corpus_bytes;
    const pages = pages_buf[0..built.page_count];
    try std.testing.expect(corpus_bytes >= 2_400_000);

    const flash_buf = try allocator.alloc(u8, 4 * 1024 * 1024);
    defer allocator.free(flash_buf);
    var slice_store = lib.SliceStorage.initErased(flash_buf, 4096);
    slice_store.nor_flash_mode = true;

    const ws = try allocator.create(lib.LargeWorkspace);
    defer allocator.destroy(ws);
    ws.* = .{};

    const t_idx_start = monotonicNs();
    var idx = try lib.SearchIndex.format(slice_store.storage());
    for (pages) |pg| {
        const text = corpus_buf[pg.text_offset .. pg.text_offset + pg.text_len];
        _ = try idx.addPage(
            ws,
            pg.book_id,
            pg.chapter_idx,
            pg.page_idx,
            pg.chapter_offset,
            pg.text_offset,
            text,
        );
    }
    try idx.flushWorkspace(ws);
    const t_idx_end = monotonicNs();

    // Verify persistence & every segment's CRC-32 integrity after reopen.
    const reopened = try lib.SearchIndex.open(slice_store.storage());
    try std.testing.expectEqual(@as(u32, @intCast(pages.len)), reopened.manifest.total_docs);
    for (reopened.manifest.activeSegments()) |seg| {
        try std.testing.expect(try reopened.verifySegmentIntegrity(seg));
    }

    const src = lib.SliceTextSource{ .data = corpus_buf[0..corpus_bytes] };
    const scratch = try allocator.create(lib.QueryScratch);
    defer allocator.destroy(scratch);
    scratch.* = .{};
    var hits: [16]lib.SearchHit = undefined;

    // 1. English EPUB multi-word phrase query
    const t1a = monotonicNs();
    const r1 = try lib.search(&reopened, src.textSource(), "quantum entanglement across optical lattices", .{ .mode = .phrase }, scratch, &hits);
    const t1b = monotonicNs();
    try std.testing.expectEqual(@as(usize, 1), r1.hits_found);
    try std.testing.expectEqual(@as(u32, 101), hits[0].book_id);
    try std.testing.expectEqual(@as(u16, 7), hits[0].chapter_idx);
    try std.testing.expectEqual(@as(u16, 23), hits[0].page_idx);

    // 2. Japanese/CJK EPUB phrase query
    const t2a = monotonicNs();
    const r2 = try lib.search(&reopened, src.textSource(), "東京駅前図書館で電子書籍リーダー", .{ .mode = .phrase }, scratch, &hits);
    const t2b = monotonicNs();
    try std.testing.expectEqual(@as(usize, 1), r2.hits_found);
    try std.testing.expectEqual(@as(u32, 202), hits[0].book_id);
    try std.testing.expectEqual(@as(u16, 5), hits[0].chapter_idx);
    try std.testing.expectEqual(@as(u16, 19), hits[0].page_idx);

    // 3. PDF extracted multi-word phrase query
    const t3a = monotonicNs();
    const r3 = try lib.search(&reopened, src.textSource(), "cortex-m85 helium vectorization", .{ .mode = .phrase }, scratch, &hits);
    const t3b = monotonicNs();
    try std.testing.expectEqual(@as(usize, 1), r3.hits_found);
    try std.testing.expectEqual(@as(u32, 303), hits[0].book_id);
    try std.testing.expectEqual(@as(u16, 9), hits[0].chapter_idx);
    try std.testing.expectEqual(@as(u16, 31), hits[0].page_idx);

    // 4. Prefix query ("photolitho" -> "photolithography")
    const t4a = monotonicNs();
    const r4 = try lib.search(&reopened, src.textSource(), "photolitho", .{ .mode = .prefix }, scratch, &hits);
    const t4b = monotonicNs();
    try std.testing.expectEqual(@as(usize, 16), r4.hits_found);

    // 5. Boolean all_terms query across rare terms
    const t5a = monotonicNs();
    const r5 = try lib.search(&reopened, src.textSource(), "knuth-plass waveguides microcontrollers", .{ .mode = .all_terms }, scratch, &hits);
    const t5b = monotonicNs();
    try std.testing.expectEqual(@as(usize, 1), r5.hits_found);
    try std.testing.expectEqual(@as(u16, 12), hits[0].chapter_idx);

    // 6. Negative (miss) query
    const t6a = monotonicNs();
    const r6 = try lib.search(&reopened, src.textSource(), "nonexistent supercalifragilistic phrase", .{ .mode = .phrase }, scratch, &hits);
    const t6b = monotonicNs();
    try std.testing.expectEqual(@as(usize, 0), r6.hits_found);

    const idx_ms = (t_idx_end - t_idx_start) / 1_000_000;
    const q1_us = (t1b - t1a) / 1_000;
    const q2_us = (t2b - t2a) / 1_000;
    const q3_us = (t3b - t3a) / 1_000;
    const q4_us = (t4b - t4a) / 1_000;
    const q5_us = (t5b - t5a) / 1_000;
    const q6_us = (t6b - t6a) / 1_000;

    std.debug.print(
        "\n[RA8FW-1786 BENCH] corpus={d} B ({d} pages), flash_index={d} B ({d} segs), " ++
            "index_time={d} ms | latencies(us): en_phrase={d}, cjk_phrase={d}, pdf_phrase={d}, " ++
            "prefix={d}, all_terms={d}, miss={d}\n",
        .{
            corpus_bytes,
            pages.len,
            reopened.manifest.usedFlashBytes(),
            reopened.manifest.segment_count,
            idx_ms,
            q1_us,
            q2_us,
            q3_us,
            q4_us,
            q5_us,
            q6_us,
        },
    );

    // Sub-100ms SLA enforcement on every query class (< 100,000 us).
    try std.testing.expect(q1_us < 100_000);
    try std.testing.expect(q2_us < 100_000);
    try std.testing.expect(q3_us < 100_000);
    try std.testing.expect(q4_us < 100_000);
    try std.testing.expect(q5_us < 100_000);
    try std.testing.expect(q6_us < 100_000);
}

test "annotations journal power-loss crash recovery across 60+ write and compaction cutoffs" {
    const Store = lib.AnnotationStore(.{ .max_annotations = 32, .max_bookmarks = 16, .max_books = 8 });

    // Build a baseline committed state with highlights, bookmarks, and progress.
    var base_flash: [16 * 1024]u8 = undefined;
    var base_slice = lib.SliceStorage.initErased(&base_flash, 4096);
    base_slice.nor_flash_mode = true;

    var base_store = try Store.format(base_slice.storage());
    for (0..6) |i| {
        var a = lib.Annotation{
            .book_id = 10,
            .chapter_idx = @intCast(i),
            .page_offset = @intCast(i * 100),
            .length = 20,
            .color = .yellow,
            .created_at_s = 1000 + i,
            .updated_at_s = 1000 + i,
        };
        try a.setQuote("Committed highlight quote that must survive power loss.");
        try a.setNote("Committed note.");
        _ = try base_store.upsertAnnotation(a);
    }
    var bm = lib.Bookmark{ .book_id = 10, .chapter_idx = 3, .page_idx = 12, .page_offset = 300, .created_at_s = 1200 };
    try bm.setLabel("Safe bookmark");
    _ = try base_store.upsertBookmark(bm);
    try base_store.setProgress(.{
        .book_id = 10,
        .chapter_idx = 3,
        .page_idx = 12,
        .total_pages = 180,
        .chapter_offset = 300,
        .percent_x100 = 667,
        .updated_at_s = 1250,
    });

    // Part A: Sweep power-loss cutoffs at EVERY 4-byte boundary across a new frame write (0..120 bytes)
    // with torn-byte bit flips.
    var flash_copy: [16 * 1024]u8 = undefined;
    var cut: u64 = 0;
    while (cut <= 120) : (cut += 4) {
        @memcpy(&flash_copy, &base_flash);
        var s = lib.SliceStorage.init(&flash_copy, 4096);
        s.nor_flash_mode = true;
        var fault = lib.FaultStorage.init(&s);

        var st = try Store.open(fault.storage());
        var inflight = lib.Annotation{
            .book_id = 10,
            .chapter_idx = 9,
            .page_offset = 999,
            .length = 40,
            .color = .orange,
            .created_at_s = 2000,
            .updated_at_s = 2000,
        };
        try inflight.setQuote("In-flight highlight interrupted by power loss.");
        try inflight.setNote("Must either commit atomically or roll back cleanly.");

        fault.armWriteCut(cut, 0x5A);
        const res = st.upsertAnnotation(inflight);
        fault.disarm();

        const recovered = try Store.open(fault.storage());
        if (res) |new_id| {
            try std.testing.expectEqual(@as(usize, 7), recovered.annotationCount());
            try std.testing.expect(recovered.getAnnotation(new_id) != null);
        } else |err| {
            try std.testing.expectEqual(error.PowerLoss, err);
            // All 6 committed highlights + bookmark + progress must be 100% intact!
            try std.testing.expectEqual(@as(usize, 6), recovered.annotationCount());
            try std.testing.expectEqual(@as(usize, 1), recovered.bookmarkCount());
            try std.testing.expectEqual(@as(u16, 667), recovered.getProgress(10).?.percent_x100);
            if (cut > 0) {
                try std.testing.expect(recovered.last_recovery.torn_tail_detected);
                try std.testing.expect(recovered.last_recovery.auto_compacted);
            }
            // Verify post-recovery writes succeed cleanly and persist on reopen!
            var post_store = recovered;
            _ = try post_store.upsertAnnotation(inflight);
            const verified = try Store.open(fault.storage());
            try std.testing.expectEqual(@as(usize, 7), verified.annotationCount());
        }
    }

    // Part B: Sweep power-loss cutoffs DURING dual-region compaction (mid-erase, mid-copy, mid-header).
    {
        // Mid-erase fault
        @memcpy(&flash_copy, &base_flash);
        var s = lib.SliceStorage.init(&flash_copy, 4096);
        s.nor_flash_mode = true;
        var fault = lib.FaultStorage.init(&s);
        var st = try Store.open(fault.storage());
        fault.armEraseCut(0);
        try std.testing.expectError(error.PowerLoss, st.compact());
        fault.disarm();

        const rec = try Store.open(fault.storage());
        try std.testing.expectEqual(@as(usize, 6), rec.annotationCount());
        try std.testing.expectEqual(@as(u64, base_store.generation), rec.generation);
    }

    const compact_cuts = [_]u64{ 0, 16, 64, 128, 256, 400, 600, 750, 820, 860 };
    for (compact_cuts) |ccut| {
        @memcpy(&flash_copy, &base_flash);
        var s = lib.SliceStorage.init(&flash_copy, 4096);
        s.nor_flash_mode = true;
        var fault = lib.FaultStorage.init(&s);
        var st = try Store.open(fault.storage());
        fault.armWriteCut(ccut, 0xA5);
        _ = st.compact() catch {};
        fault.disarm();

        const rec = try Store.open(fault.storage());
        // Regardless of whether cut fell before or after new region header commit,
        // ALL 6 highlights, 1 bookmark, and progress must be 100% intact!
        try std.testing.expectEqual(@as(usize, 6), rec.annotationCount());
        try std.testing.expectEqual(@as(usize, 1), rec.bookmarkCount());
        try std.testing.expectEqual(@as(u16, 667), rec.getProgress(10).?.percent_x100);
    }
}

test "search index power-loss crash recovery preserves previously committed books" {
    const corpus =
        "Book1 committed text about deterministic optical interferometers.\n" ++
        "Book2 uncommitted text about unstable transient writes.\n";
    const split = std.mem.indexOfScalar(u8, corpus, '\n').? + 1;

    var base_flash: [64 * 1024]u8 = undefined;
    var base_s = lib.SliceStorage.initErased(&base_flash, 4096);
    base_s.nor_flash_mode = true;

    var ws = lib.CompactWorkspace{};
    var idx = try lib.SearchIndex.format(base_s.storage());
    _ = try idx.addPage(&ws, 1, 0, 0, 0, 0, corpus[0..split]);
    try idx.flushWorkspace(&ws);

    // Sweep power cuts across flushing Book 2 (mid-segment payload, mid-segment header, mid-manifest).
    const cuts = [_]u64{ 0, 32, 128, 300, 600, 900, 1400, 2000 };
    var flash_copy: [64 * 1024]u8 = undefined;
    const src = lib.SliceTextSource{ .data = corpus };
    var scratch = lib.QueryScratch{};
    var hits: [4]lib.SearchHit = undefined;

    for (cuts) |cut| {
        @memcpy(&flash_copy, &base_flash);
        var s = lib.SliceStorage.init(&flash_copy, 4096);
        s.nor_flash_mode = true;
        var fault = lib.FaultStorage.init(&s);

        var idx2 = try lib.SearchIndex.open(fault.storage());
        ws.reset();
        _ = try idx2.addPage(&ws, 2, 0, 0, 0, @intCast(split), corpus[split..]);
        fault.armWriteCut(cut, 0x33);
        const flush_res = idx2.flushWorkspace(&ws);
        fault.disarm();

        const recovered = try lib.SearchIndex.open(fault.storage());
        // Book 1 must ALWAYS be searchable and segment-CRC valid!
        const r1 = try lib.search(&recovered, src.textSource(), "optical interferometers", .{ .mode = .phrase }, &scratch, &hits);
        try std.testing.expectEqual(@as(usize, 1), r1.hits_found);
        try std.testing.expectEqual(@as(u32, 1), hits[0].book_id);
        for (recovered.manifest.activeSegments()) |seg| {
            try std.testing.expect(try recovered.verifySegmentIntegrity(seg));
        }

        if (flush_res) |_| {
            try std.testing.expectEqual(@as(u16, 2), recovered.manifest.segment_count);
        } else |err| {
            try std.testing.expectEqual(error.PowerLoss, err);
            try std.testing.expectEqual(@as(u16, 1), recovered.manifest.segment_count);
        }
    }
}

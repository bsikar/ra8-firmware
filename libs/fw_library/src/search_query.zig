//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Sub-100ms phrase, prefix, and boolean-AND book search API (RA8FW-1782).
//! Returns book_id, chapter index, page index, byte offsets, relevance score,
//! and UTF-8-safe surrounding snippet context with zero heap allocation.

const std = @import("std");
const storage_mod = @import("storage.zig");
const tok_mod = @import("tokenizer.zig");
const idx_mod = @import("search_index.zig");

pub const SearchIndex = idx_mod.SearchIndex;
pub const TextSource = storage_mod.TextSource;
pub const IndexError = idx_mod.IndexError;

pub const MAX_QUERY_TOKENS: usize = 32;
pub const MAX_SNIPPET_BYTES: usize = 160;
pub const MAX_PAGE_TEXT_BYTES: usize = 4096;
pub const MAX_CANDIDATES_PER_SEGMENT: usize = 1024;

pub const QueryMode = enum(u8) {
    /// Exact case-insensitive phrase match across normalized whitespace.
    phrase,
    /// Word/CJK-boundary prefix match (e.g. "quant" -> "quantum", "quantify").
    prefix,
    /// All whitespace-delimited query terms must appear on the same page.
    all_terms,
};

pub const SearchOptions = struct {
    mode: QueryMode = .phrase,
    book_id: ?u32 = null,
    chapter_idx: ?u16 = null,
    context_before: u16 = 40,
    max_matches_per_page: u8 = 2,
};

pub const SearchHit = struct {
    book_id: u32 = 0,
    doc_id: u32 = 0,
    chapter_idx: u16 = 0,
    page_idx: u16 = 0,
    /// Byte offset of match relative to the start of the page.
    page_offset: u32 = 0,
    /// Byte offset of match relative to the start of the chapter.
    chapter_offset: u32 = 0,
    match_len: u16 = 0,
    score: u16 = 0,
    snippet_len: u16 = 0,
    snippet_match_start: u16 = 0,
    snippet_match_len: u16 = 0,
    snippet: [MAX_SNIPPET_BYTES]u8 = @splat(0),

    pub fn snippetSlice(self: *const SearchHit) []const u8 {
        const len = @min(@as(usize, self.snippet_len), self.snippet.len);
        return self.snippet[0..len];
    }

    pub fn matchedSlice(self: *const SearchHit) []const u8 {
        const len = @min(@as(usize, self.snippet_len), self.snippet.len);
        const start = @min(@as(usize, self.snippet_match_start), len);
        const end = @min(start +| @as(usize, self.snippet_match_len), len);
        return self.snippet[start..end];
    }
};

pub const SearchSummary = struct {
    hits_found: usize = 0,
    segments_searched: usize = 0,
    candidates_verified: usize = 0,
    used_fallback_scan: bool = false,
};

/// Zero-heap reusable query scratch buffer so callers on Cortex-M85 can keep
/// stack frames tiny by placing `QueryScratch` in static RAM or a task arena.
pub const QueryScratch = struct {
    candidates_a: [MAX_CANDIDATES_PER_SEGMENT]u32 = undefined,
    candidates_b: [MAX_CANDIDATES_PER_SEGMENT]u32 = undefined,
    page_buf: [MAX_PAGE_TEXT_BYTES]u8 = undefined,
};

const ResolvedTerm = struct {
    entry: idx_mod.TermEntry,
};

/// Executes a phrase, prefix, or all-terms search across `index`, verifying
/// candidate pages via `text_source` and writing hits into `out_hits`.
pub fn search(
    index: *const SearchIndex,
    text_source: TextSource,
    query: []const u8,
    options: SearchOptions,
    scratch: *QueryScratch,
    out_hits: []SearchHit,
) IndexError!SearchSummary {
    var summary = SearchSummary{};
    if (query.len == 0 or out_hits.len == 0) return summary;

    var token_keys: [MAX_QUERY_TOKENS]u64 = undefined;
    const is_prefix = options.mode == .prefix;
    const extracted = tok_mod.extractQueryTokens(query, is_prefix, &token_keys);
    const use_scan = extracted.requires_scan or extracted.count == 0;
    summary.used_fallback_scan = use_scan;

    const segments = index.manifest.activeSegments();
    for (segments) |seg| {
        if (summary.hits_found >= out_hits.len) break;
        const hdr = try index.readSegment(seg);
        summary.segments_searched += 1;

        if (use_scan) {
            try scanSegment(index, seg, hdr, text_source, query, options, scratch, out_hits, &summary);
            continue;
        }

        // Look up all query tokens in this segment's sorted term dictionary.
        var resolved: [MAX_QUERY_TOKENS]ResolvedTerm = undefined;
        var all_present = true;
        for (token_keys[0..extracted.count], 0..) |key, i| {
            if (try index.lookupTerm(seg, hdr, key)) |term| {
                resolved[i] = .{ .entry = term };
            } else {
                all_present = false;
                break;
            }
        }
        if (!all_present) continue;

        // Sort resolved terms ascending by doc_freq (rarest term first).
        sortResolvedByFreq(resolved[0..extracted.count]);

        // Decode the rarest posting list into `candidates_a`.
        var cand_count = try readPostingList(
            index,
            seg,
            hdr,
            resolved[0].entry,
            &scratch.candidates_a,
        );
        if (cand_count == 0) continue;

        // Intersect with remaining posting lists in ascending doc_freq order.
        var ti: usize = 1;
        while (ti < extracted.count and cand_count > 0) : (ti += 1) {
            cand_count = try intersectPostingList(
                index,
                seg,
                hdr,
                resolved[ti].entry,
                scratch.candidates_a[0..cand_count],
                &scratch.candidates_b,
            );
            @memcpy(scratch.candidates_a[0..cand_count], scratch.candidates_b[0..cand_count]);
        }

        // Verify surviving candidate pages against actual text.
        for (scratch.candidates_a[0..cand_count]) |doc_id| {
            if (summary.hits_found >= out_hits.len) break;
            const meta = try index.readDocMeta(seg, hdr, doc_id);
            if (!docPassesFilters(index, meta, options)) continue;
            summary.candidates_verified += 1;
            try verifyDoc(meta, text_source, query, options, scratch, out_hits, &summary);
        }
    }

    return summary;
}

fn scanSegment(
    index: *const SearchIndex,
    seg: idx_mod.SegmentRef,
    hdr: idx_mod.SegmentHeader,
    text_source: TextSource,
    query: []const u8,
    options: SearchOptions,
    scratch: *QueryScratch,
    out_hits: []SearchHit,
    summary: *SearchSummary,
) IndexError!void {
    var i: u32 = 0;
    while (i < hdr.doc_count and summary.hits_found < out_hits.len) : (i += 1) {
        const doc_id = std.math.add(u32, hdr.base_doc_id, i) catch break;
        const meta = try index.readDocMeta(seg, hdr, doc_id);
        if (!docPassesFilters(index, meta, options)) continue;
        summary.candidates_verified += 1;
        try verifyDoc(meta, text_source, query, options, scratch, out_hits, summary);
    }
}

fn docPassesFilters(index: *const SearchIndex, meta: idx_mod.DocMeta, options: SearchOptions) bool {
    if (index.manifest.isBookDeleted(meta.book_id)) return false;
    if (options.book_id) |bid| {
        if (meta.book_id != bid) return false;
    }
    if (options.chapter_idx) |cidx| {
        if (meta.chapter_idx != cidx) return false;
    }
    return true;
}

fn verifyDoc(
    meta: idx_mod.DocMeta,
    text_source: TextSource,
    query: []const u8,
    options: SearchOptions,
    scratch: *QueryScratch,
    out_hits: []SearchHit,
    summary: *SearchSummary,
) IndexError!void {
    const read_len = @min(@as(usize, meta.text_len), scratch.page_buf.len);
    if (read_len == 0) return;
    const got = try text_source.readText(meta.book_id, meta.text_offset, scratch.page_buf[0..read_len]);
    if (got == 0) return;
    const page_text = scratch.page_buf[0..got];

    switch (options.mode) {
        .phrase, .prefix => {
            const require_word_start = options.mode == .prefix;
            var cursor: usize = 0;
            var page_hits: u8 = 0;
            while (page_hits < options.max_matches_per_page and
                summary.hits_found < out_hits.len and
                cursor < page_text.len)
            {
                const span = tok_mod.findNormalizedMatch(page_text, query, require_word_start, cursor) orelse break;
                recordHit(meta, page_text, span, options.context_before, 100, &out_hits[summary.hits_found]);
                summary.hits_found += 1;
                page_hits += 1;
                cursor = span.byte_offset + @max(span.byte_len, 1);
            }
        },
        .all_terms => {
            if (matchAllTerms(page_text, query)) |res| {
                if (summary.hits_found < out_hits.len) {
                    recordHit(meta, page_text, res.first_span, options.context_before, res.score, &out_hits[summary.hits_found]);
                    summary.hits_found += 1;
                }
            }
        },
    }
}

const AllTermsResult = struct {
    first_span: tok_mod.MatchSpan,
    score: u16,
};

fn matchAllTerms(page_text: []const u8, query: []const u8) ?AllTermsResult {
    var pos: usize = 0;
    var term_count: u16 = 0;
    var first_span: ?tok_mod.MatchSpan = null;

    while (pos < query.len) {
        // Skip separators
        while (pos < query.len) {
            const d = tok_mod.decodeUtf8At(query, pos);
            if (d.byte_len == 0) break;
            if (tok_mod.classify(tok_mod.foldCodepoint(d.cp)) != .separator) break;
            pos += d.byte_len;
        }
        if (pos >= query.len) break;

        const start = pos;
        while (pos < query.len) {
            const d = tok_mod.decodeUtf8At(query, pos);
            if (d.byte_len == 0) break;
            if (tok_mod.classify(tok_mod.foldCodepoint(d.cp)) == .separator) break;
            pos += d.byte_len;
        }
        const term = query[start..pos];
        if (term.len == 0) continue;

        const span = tok_mod.findNormalizedMatch(page_text, term, false, 0) orelse return null;
        if (first_span) |prev| {
            if (span.byte_offset < prev.byte_offset) first_span = span;
        } else {
            first_span = span;
        }
        term_count +|= 1;
    }

    if (first_span) |fs| {
        return .{ .first_span = fs, .score = term_count *| 50 };
    }
    return null;
}

fn recordHit(
    meta: idx_mod.DocMeta,
    page_text: []const u8,
    span: tok_mod.MatchSpan,
    context_before: u16,
    score: u16,
    out_hit: *SearchHit,
) void {
    var hit = SearchHit{
        .book_id = meta.book_id,
        .doc_id = meta.doc_id,
        .chapter_idx = meta.chapter_idx,
        .page_idx = meta.page_idx,
        .page_offset = span.byte_offset,
        .chapter_offset = meta.chapter_offset +| span.byte_offset,
        .match_len = @intCast(@min(span.byte_len, std.math.maxInt(u16))),
        .score = score,
    };
    const sn = tok_mod.extractSnippet(
        page_text,
        span.byte_offset,
        span.byte_len,
        context_before,
        &hit.snippet,
    );
    hit.snippet_len = sn.len;
    hit.snippet_match_start = sn.match_start;
    hit.snippet_match_len = sn.match_len;
    out_hit.* = hit;
}

fn sortResolvedByFreq(items: []ResolvedTerm) void {
    var i: usize = 1;
    while (i < items.len) : (i += 1) {
        const key = items[i];
        var j = i;
        while (j > 0 and items[j - 1].entry.doc_freq > key.entry.doc_freq) : (j -= 1) {
            items[j] = items[j - 1];
        }
        items[j] = key;
    }
}

fn readPostingList(
    index: *const SearchIndex,
    seg: idx_mod.SegmentRef,
    hdr: idx_mod.SegmentHeader,
    term: idx_mod.TermEntry,
    out: []u32,
) IndexError!usize {
    var pr = index.openPostingReader(seg, hdr, term);
    var count: usize = 0;
    while (try pr.next()) |doc_id| {
        if (count >= out.len) break;
        out[count] = doc_id;
        count += 1;
    }
    return count;
}

fn intersectPostingList(
    index: *const SearchIndex,
    seg: idx_mod.SegmentRef,
    hdr: idx_mod.SegmentHeader,
    term: idx_mod.TermEntry,
    existing: []const u32,
    out: []u32,
) IndexError!usize {
    if (existing.len == 0) return 0;
    var pr = index.openPostingReader(seg, hdr, term);
    var ei: usize = 0;
    var out_count: usize = 0;
    var cur = try pr.next();

    while (ei < existing.len) {
        const b = cur orelse break;
        const a = existing[ei];
        if (a == b) {
            if (out_count < out.len) {
                out[out_count] = a;
                out_count += 1;
            }
            ei += 1;
            cur = try pr.next();
        } else if (a < b) {
            ei += 1;
        } else {
            cur = try pr.next();
        }
    }
    return out_count;
}

test "phrase, prefix, and all-terms search return exact chapter, page offset, and snippet" {
    const corpus =
        "Chapter 1: Quantum entanglement across optical lattices enables metrology.\n" ++
        "Chapter 2: Classical thermodynamics predates quantum optics.\n" ++
        "第三章：東京駅前図書館で電子書籍リーダーを評価した。";

    var flash: [64 * 1024]u8 = undefined;
    var store = storage_mod.SliceStorage.initErased(&flash, 4096);
    var idx = try SearchIndex.format(store.storage());
    var ws = idx_mod.CompactWorkspace{};

    const p0_end = (std.mem.indexOfScalar(u8, corpus, '\n') orelse return error.TestUnexpectedResult) + 1;
    const p1_end = (std.mem.indexOfScalarPos(u8, corpus, p0_end, '\n') orelse return error.TestUnexpectedResult) + 1;

    _ = try idx.addPage(&ws, 10, 1, 0, 0, 0, corpus[0..p0_end]);
    _ = try idx.addPage(&ws, 10, 2, 0, 0, @intCast(p0_end), corpus[p0_end..p1_end]);
    _ = try idx.addPage(&ws, 11, 3, 2, 512, @intCast(p1_end), corpus[p1_end..]);
    try idx.flushWorkspace(&ws);

    const src = storage_mod.SliceTextSource{ .data = corpus };
    var scratch = QueryScratch{};
    var hits: [8]SearchHit = undefined;

    // 1. Exact phrase search
    const r1 = try search(&idx, src.textSource(), "quantum entanglement", .{ .mode = .phrase }, &scratch, &hits);
    try std.testing.expectEqual(@as(usize, 1), r1.hits_found);
    try std.testing.expectEqual(@as(u32, 10), hits[0].book_id);
    try std.testing.expectEqual(@as(u16, 1), hits[0].chapter_idx);
    try std.testing.expectEqual(@as(u32, 11), hits[0].page_offset);
    try std.testing.expectEqualStrings("Quantum entanglement", hits[0].matchedSlice());

    // 2. Prefix search: "metro" matches "metrology"
    const r2 = try search(&idx, src.textSource(), "metro", .{ .mode = .prefix }, &scratch, &hits);
    try std.testing.expectEqual(@as(usize, 1), r2.hits_found);
    try std.testing.expectEqualStrings("metro", hits[0].matchedSlice());

    // 3. CJK phrase search
    const r3 = try search(&idx, src.textSource(), "電子書籍リーダー", .{ .mode = .phrase }, &scratch, &hits);
    try std.testing.expectEqual(@as(usize, 1), r3.hits_found);
    try std.testing.expectEqual(@as(u32, 11), hits[0].book_id);
    try std.testing.expectEqual(@as(u16, 3), hits[0].chapter_idx);
    try std.testing.expectEqual(@as(u16, 2), hits[0].page_idx);
    try std.testing.expectEqualStrings("電子書籍リーダー", hits[0].matchedSlice());

    // 4. All-terms boolean AND search
    const r4 = try search(&idx, src.textSource(), "optics thermodynamics", .{ .mode = .all_terms }, &scratch, &hits);
    try std.testing.expectEqual(@as(usize, 1), r4.hits_found);
    try std.testing.expectEqual(@as(u16, 2), hits[0].chapter_idx);
}

test "SearchHit slices clamp corrupted lengths and offsets without trapping" {
    var hit = SearchHit{
        .snippet_len = std.math.maxInt(u16),
        .snippet_match_start = std.math.maxInt(u16),
        .snippet_match_len = std.math.maxInt(u16),
    };
    try std.testing.expectEqual(@as(usize, MAX_SNIPPET_BYTES), hit.snippetSlice().len);
    try std.testing.expectEqual(@as(usize, 0), hit.matchedSlice().len);

    hit.snippet_len = 10;
    hit.snippet_match_start = 6;
    hit.snippet_match_len = 50;
    try std.testing.expectEqual(@as(usize, 4), hit.matchedSlice().len);
}

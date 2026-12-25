//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Compact on-flash inverted full-text search index (RA8FW-1781).
//! Features:
//! - Trigram + 2-char prefix + CJK bigram collision-free 64-bit token keys
//! - Delta-varint (LEB128) compressed posting lists per segment
//! - Dual-slot ping-pong CRC-32 manifest for atomic crash-safe incremental updates
//! - Bounded zero-heap in-RAM staging workspace with automatic segment flushing

const std = @import("std");
const storage_mod = @import("storage.zig");
const tok_mod = @import("tokenizer.zig");

pub const Storage = storage_mod.Storage;
pub const StorageError = storage_mod.StorageError;

pub const MANIFEST_MAGIC = [4]u8{ 'F', 'W', 'S', 'M' };
pub const SEGMENT_MAGIC = [4]u8{ 'F', 'W', 'S', 'I' };
pub const FORMAT_VERSION: u16 = 1;

pub const MANIFEST_SLOT_BYTES: u64 = 4096;
pub const DATA_START_OFFSET: u64 = MANIFEST_SLOT_BYTES * 2;
pub const MAX_SEGMENTS: usize = 128;
pub const MAX_TOMBSTONES: usize = 32;

pub const SEGMENT_HEADER_BYTES = 48;
pub const DOC_META_BYTES = 24;
pub const TERM_ENTRY_BYTES = 16;

pub const IndexError = StorageError || storage_mod.VarintError || error{
    CorruptManifest,
    CorruptSegment,
    TooManySegments,
    TooManyTombstones,
    StorageFull,
    UnsupportedVersion,
    BufferTooSmall,
};

pub const SegmentRef = struct {
    offset: u64 = 0,
    byte_len: u32 = 0,
    base_doc_id: u32 = 0,
    doc_count: u32 = 0,
    term_count: u32 = 0,
};

pub const Manifest = struct {
    generation: u64 = 0,
    next_doc_id: u32 = 0,
    write_cursor: u64 = DATA_START_OFFSET,
    total_docs: u32 = 0,
    total_terms: u32 = 0,
    segment_count: u16 = 0,
    tombstone_count: u16 = 0,
    active_slot: u1 = 0,
    segments: [MAX_SEGMENTS]SegmentRef = @splat(.{}),
    tombstones: [MAX_TOMBSTONES]u32 = @splat(0),

    pub fn isBookDeleted(self: *const Manifest, book_id: u32) bool {
        for (self.tombstones[0..self.tombstone_count]) |tid| {
            if (tid == book_id) return true;
        }
        return false;
    }

    pub fn activeSegments(self: *const Manifest) []const SegmentRef {
        return self.segments[0..self.segment_count];
    }

    pub fn usedFlashBytes(self: *const Manifest) u64 {
        return self.write_cursor;
    }
};

pub const SegmentHeader = struct {
    segment_id: u32,
    base_doc_id: u32,
    doc_count: u32,
    term_count: u32,
    doc_table_offset: u32,
    term_dict_offset: u32,
    postings_offset: u32,
    total_bytes: u32,
    payload_crc32: u32,
};

pub const DocMeta = struct {
    doc_id: u32 = 0,
    book_id: u32 = 0,
    chapter_idx: u16 = 0,
    page_idx: u16 = 0,
    chapter_offset: u32 = 0,
    text_offset: u32 = 0,
    text_len: u32 = 0,

    pub fn encode(self: DocMeta, out: *[DOC_META_BYTES]u8) void {
        storage_mod.writeU32(out[0..4], self.doc_id);
        storage_mod.writeU32(out[4..8], self.book_id);
        storage_mod.writeU16(out[8..10], self.chapter_idx);
        storage_mod.writeU16(out[10..12], self.page_idx);
        storage_mod.writeU32(out[12..16], self.chapter_offset);
        storage_mod.writeU32(out[16..20], self.text_offset);
        storage_mod.writeU32(out[20..24], self.text_len);
    }

    pub fn decode(in: *const [DOC_META_BYTES]u8) DocMeta {
        return .{
            .doc_id = storage_mod.readU32(in[0..4]),
            .book_id = storage_mod.readU32(in[4..8]),
            .chapter_idx = storage_mod.readU16(in[8..10]),
            .page_idx = storage_mod.readU16(in[10..12]),
            .chapter_offset = storage_mod.readU32(in[12..16]),
            .text_offset = storage_mod.readU32(in[16..20]),
            .text_len = storage_mod.readU32(in[20..24]),
        };
    }
};

pub const TermEntry = struct {
    token_key: u64,
    postings_rel_offset: u32,
    doc_freq: u32,

    pub fn encode(self: TermEntry, out: *[TERM_ENTRY_BYTES]u8) void {
        storage_mod.writeU64(out[0..8], self.token_key);
        storage_mod.writeU32(out[8..12], self.postings_rel_offset);
        storage_mod.writeU32(out[12..16], self.doc_freq);
    }

    pub fn decode(in: *const [TERM_ENTRY_BYTES]u8) TermEntry {
        return .{
            .token_key = storage_mod.readU64(in[0..8]),
            .postings_rel_offset = storage_mod.readU32(in[8..12]),
            .doc_freq = storage_mod.readU32(in[12..16]),
        };
    }
};

pub const PostingPair = struct {
    token_key: u64,
    doc_id: u32,
};

/// Fixed-capacity zero-heap RAM workspace for building on-flash segments.
pub fn IndexWorkspace(comptime max_postings: usize, comptime max_docs: usize) type {
    return struct {
        const Self = @This();
        pub const capacity_postings = max_postings;
        pub const capacity_docs = max_docs;

        postings: [max_postings]PostingPair = undefined,
        posting_count: usize = 0,
        docs: [max_docs]DocMeta = undefined,
        doc_count: usize = 0,
        /// Per-page deduplication hash table (power of 2) to eliminate duplicate
        /// tokens within a single page before consuming staging slots.
        page_seen_keys: [2048]u64 = undefined,
        page_seen_epoch: [2048]u32 = @splat(0),
        epoch: u32 = 1,

        pub fn reset(self: *Self) void {
            self.posting_count = 0;
            self.doc_count = 0;
        }

        fn nextPageEpoch(self: *Self) u32 {
            self.epoch +%= 1;
            if (self.epoch == 0) {
                @memset(&self.page_seen_epoch, 0);
                self.epoch = 1;
            }
            return self.epoch;
        }

        fn markSeenInPage(self: *Self, key: u64, ep: u32) bool {
            const mask: usize = self.page_seen_keys.len - 1;
            var idx: usize = @intCast((key ^ (key >> 23) ^ (key >> 41)) & mask);
            var probes: usize = 0;
            while (probes < 16) : (probes += 1) {
                if (self.page_seen_epoch[idx] != ep) {
                    self.page_seen_epoch[idx] = ep;
                    self.page_seen_keys[idx] = key;
                    return false;
                }
                if (self.page_seen_keys[idx] == key) return true;
                idx = (idx + 1) & mask;
            }
            return false;
        }
    };
}

pub const CompactWorkspace = IndexWorkspace(4096, 128);
pub const DefaultWorkspace = IndexWorkspace(16384, 512);
pub const LargeWorkspace = IndexWorkspace(65536, 1024);

/// Read/write handle to a crash-safe, multi-segment on-flash search index.
pub const SearchIndex = struct {
    storage: Storage,
    manifest: Manifest,

    /// Formats a clean index onto `storage`, initializing dual ping-pong manifest
    /// slots at offset 0 and offset 4096.
    pub fn format(storage: Storage) IndexError!SearchIndex {
        if (storage.capacity() < DATA_START_OFFSET + 4096) {
            return error.StorageFull;
        }
        try storage.erase(0, DATA_START_OFFSET);
        var idx = SearchIndex{
            .storage = storage,
            .manifest = .{
                .generation = 1,
                .next_doc_id = 0,
                .write_cursor = DATA_START_OFFSET,
                .active_slot = 0,
            },
        };
        try writeManifestSlot(storage, 0, &idx.manifest);
        try storage.sync();
        return idx;
    }

    /// Opens an existing index from `storage`, recovering the highest valid
    /// generation across both ping-pong manifest slots.
    pub fn open(storage: Storage) IndexError!SearchIndex {
        if (storage.capacity() < DATA_START_OFFSET) return error.StorageFull;

        const m0 = readManifestSlot(storage, 0);
        const m1 = readManifestSlot(storage, 1);

        var chosen: Manifest = undefined;
        if (m0 != null and m1 != null) {
            if (m1.?.generation > m0.?.generation) {
                chosen = m1.?;
                chosen.active_slot = 1;
            } else {
                chosen = m0.?;
                chosen.active_slot = 0;
            }
        } else if (m0 != null) {
            chosen = m0.?;
            chosen.active_slot = 0;
        } else if (m1 != null) {
            chosen = m1.?;
            chosen.active_slot = 1;
        } else {
            return error.CorruptManifest;
        }

        for (chosen.segments[0..chosen.segment_count]) |seg| {
            if (seg.offset > storage.capacity() or seg.byte_len > storage.capacity() - seg.offset) {
                return error.CorruptManifest;
            }
            const hdr = try readSegmentHeader(storage, seg.offset);
            if (hdr.total_bytes > seg.byte_len or
                hdr.doc_table_offset > hdr.total_bytes or
                hdr.term_dict_offset > hdr.total_bytes or
                hdr.postings_offset > hdr.total_bytes)
            {
                return error.CorruptManifest;
            }
        }

        return .{
            .storage = storage,
            .manifest = chosen,
        };
    }

    /// Opens an existing valid index or formats a new one if the manifest region
    /// is blank/uninitialized.
    pub fn openOrFormat(storage: Storage) IndexError!SearchIndex {
        return open(storage) catch |err| switch (err) {
            error.CorruptManifest => format(storage),
            else => return err,
        };
    }

    /// Marks `book_id` as logically deleted (tombstoned) and commits atomically.
    pub fn deleteBook(self: *SearchIndex, book_id: u32) IndexError!void {
        if (self.manifest.isBookDeleted(book_id)) return;
        if (self.manifest.tombstone_count >= MAX_TOMBSTONES) {
            return error.TooManyTombstones;
        }
        self.manifest.tombstones[self.manifest.tombstone_count] = book_id;
        self.manifest.tombstone_count += 1;
        try self.commitManifest();
    }

    /// Un-tombstones `book_id` if re-indexing a previously deleted book ID.
    pub fn clearTombstone(self: *SearchIndex, book_id: u32) IndexError!void {
        var i: usize = 0;
        while (i < self.manifest.tombstone_count) : (i += 1) {
            if (self.manifest.tombstones[i] == book_id) {
                const last = self.manifest.tombstone_count - 1;
                self.manifest.tombstones[i] = self.manifest.tombstones[last];
                self.manifest.tombstones[last] = 0;
                self.manifest.tombstone_count -= 1;
                try self.commitManifest();
                return;
            }
        }
    }

    /// Indexes one page/block of text into `workspace`. Automatically flushes
    /// an on-flash segment whenever the staging workspace fills, enabling
    /// arbitrarily large corpora to be indexed with bounded zero-heap RAM.
    pub fn addPage(
        self: *SearchIndex,
        workspace: anytype,
        book_id: u32,
        chapter_idx: u16,
        page_idx: u16,
        chapter_offset: u32,
        text_offset: u32,
        text: []const u8,
    ) IndexError!u32 {
        const WsType = @TypeOf(workspace.*);
        if (workspace.doc_count >= WsType.capacity_docs) {
            try self.flushWorkspace(workspace);
        }

        var doc_id = self.manifest.next_doc_id + @as(u32, @intCast(workspace.doc_count));
        const ep = workspace.nextPageEpoch();
        var tok = tok_mod.Tokenizer.init(text);
        const start_postings = workspace.posting_count;

        while (tok.next()) |t| {
            if (workspace.markSeenInPage(t.key, ep)) continue;
            if (workspace.posting_count >= WsType.capacity_postings) {
                if (workspace.doc_count > 0) {
                    workspace.posting_count = start_postings;
                    try self.flushWorkspace(workspace);
                    return self.addPage(
                        workspace,
                        book_id,
                        chapter_idx,
                        page_idx,
                        chapter_offset,
                        text_offset,
                        text,
                    );
                }
                break;
            }
            workspace.postings[workspace.posting_count] = .{
                .token_key = t.key,
                .doc_id = doc_id,
            };
            workspace.posting_count += 1;
        }

        doc_id = self.manifest.next_doc_id + @as(u32, @intCast(workspace.doc_count));
        workspace.docs[workspace.doc_count] = .{
            .doc_id = doc_id,
            .book_id = book_id,
            .chapter_idx = chapter_idx,
            .page_idx = page_idx,
            .chapter_offset = chapter_offset,
            .text_offset = text_offset,
            .text_len = @intCast(text.len),
        };
        workspace.doc_count += 1;
        return doc_id;
    }

    /// Flushes all staged docs & postings in `workspace` into a new immutable
    /// CRC-32-protected on-flash segment and atomically commits the manifest.
    pub fn flushWorkspace(self: *SearchIndex, workspace: anytype) IndexError!void {
        if (workspace.doc_count == 0) return;
        if (self.manifest.segment_count >= MAX_SEGMENTS) {
            return error.TooManySegments;
        }

        const postings = workspace.postings[0..workspace.posting_count];
        heapsortPostings(postings);

        var unique_postings: usize = 0;
        var term_count: u32 = 0;
        var prev_key: u64 = 0;
        var prev_doc: u32 = 0;
        for (postings) |p| {
            if (unique_postings > 0 and p.token_key == prev_key and p.doc_id == prev_doc) {
                continue;
            }
            if (unique_postings == 0 or p.token_key != prev_key) {
                term_count += 1;
            }
            postings[unique_postings] = p;
            prev_key = p.token_key;
            prev_doc = p.doc_id;
            unique_postings += 1;
        }

        const deduped = postings[0..unique_postings];
        const base_doc_id = workspace.docs[0].doc_id;
        const doc_count: u32 = @intCast(workspace.doc_count);

        const seg_offset = alignUp8(self.manifest.write_cursor);
        const doc_table_rel: u32 = SEGMENT_HEADER_BYTES;
        const doc_tbl_bytes = std.math.mul(u32, doc_count, DOC_META_BYTES) catch return error.StorageFull;
        const term_dict_rel = std.math.add(u32, doc_table_rel, doc_tbl_bytes) catch return error.StorageFull;
        const term_tbl_bytes = std.math.mul(u32, term_count, TERM_ENTRY_BYTES) catch return error.StorageFull;
        const postings_rel = std.math.add(u32, term_dict_rel, term_tbl_bytes) catch return error.StorageFull;

        var postings_byte_len: u32 = 0;
        var idx: usize = 0;
        var tmp_varint: [8]u8 = undefined;
        while (idx < deduped.len) {
            const key = deduped[idx].token_key;
            var prev_rel_doc: u32 = 0;
            var first = true;
            while (idx < deduped.len and deduped[idx].token_key == key) : (idx += 1) {
                const rel_doc = deduped[idx].doc_id - base_doc_id;
                const delta = if (first) rel_doc else rel_doc - prev_rel_doc;
                postings_byte_len += @intCast(try storage_mod.encodeVarintU32(delta, &tmp_varint));
                prev_rel_doc = rel_doc;
                first = false;
            }
        }

        const total_bytes = std.math.add(u32, postings_rel, postings_byte_len) catch return error.StorageFull;
        if (seg_offset > self.storage.capacity() or total_bytes > self.storage.capacity() - seg_offset) {
            return error.StorageFull;
        }

        var payload_crc = storage_mod.Crc32{};
        var writer = FlashChunkWriter.init(self.storage, seg_offset + doc_table_rel, &payload_crc);

        var doc_buf: [DOC_META_BYTES]u8 = undefined;
        for (workspace.docs[0..workspace.doc_count]) |d| {
            d.encode(&doc_buf);
            try writer.write(&doc_buf);
        }

        var rel_off: u32 = 0;
        idx = 0;
        var term_buf: [TERM_ENTRY_BYTES]u8 = undefined;
        while (idx < deduped.len) {
            const key = deduped[idx].token_key;
            var df: u32 = 0;
            var bytes_for_term: u32 = 0;
            var prev_rel_doc: u32 = 0;
            while (idx < deduped.len and deduped[idx].token_key == key) : (idx += 1) {
                const rel_doc = deduped[idx].doc_id - base_doc_id;
                const delta = if (df == 0) rel_doc else rel_doc - prev_rel_doc;
                bytes_for_term += @intCast(try storage_mod.encodeVarintU32(delta, &tmp_varint));
                prev_rel_doc = rel_doc;
                df += 1;
            }
            const te = TermEntry{
                .token_key = key,
                .postings_rel_offset = rel_off,
                .doc_freq = df,
            };
            te.encode(&term_buf);
            try writer.write(&term_buf);
            rel_off += bytes_for_term;
        }

        idx = 0;
        while (idx < deduped.len) {
            const key = deduped[idx].token_key;
            var prev_rel_doc: u32 = 0;
            var first = true;
            while (idx < deduped.len and deduped[idx].token_key == key) : (idx += 1) {
                const rel_doc = deduped[idx].doc_id - base_doc_id;
                const delta = if (first) rel_doc else rel_doc - prev_rel_doc;
                const vlen = try storage_mod.encodeVarintU32(delta, &tmp_varint);
                try writer.write(tmp_varint[0..vlen]);
                prev_rel_doc = rel_doc;
                first = false;
            }
        }
        try writer.flush();

        var hdr_buf: [SEGMENT_HEADER_BYTES]u8 = undefined;
        @memcpy(hdr_buf[0..4], &SEGMENT_MAGIC);
        storage_mod.writeU16(hdr_buf[4..6], FORMAT_VERSION);
        storage_mod.writeU16(hdr_buf[6..8], 0);
        storage_mod.writeU32(hdr_buf[8..12], self.manifest.segment_count);
        storage_mod.writeU32(hdr_buf[12..16], base_doc_id);
        storage_mod.writeU32(hdr_buf[16..20], doc_count);
        storage_mod.writeU32(hdr_buf[20..24], term_count);
        storage_mod.writeU32(hdr_buf[24..28], doc_table_rel);
        storage_mod.writeU32(hdr_buf[28..32], term_dict_rel);
        storage_mod.writeU32(hdr_buf[32..36], postings_rel);
        storage_mod.writeU32(hdr_buf[36..40], total_bytes);
        storage_mod.writeU32(hdr_buf[40..44], payload_crc.final());
        storage_mod.writeU32(hdr_buf[44..48], storage_mod.crc32(hdr_buf[0..44]));
        try self.storage.writeAll(seg_offset, &hdr_buf);
        try self.storage.sync();

        const seg_idx = self.manifest.segment_count;
        self.manifest.segments[seg_idx] = .{
            .offset = seg_offset,
            .byte_len = total_bytes,
            .base_doc_id = base_doc_id,
            .doc_count = doc_count,
            .term_count = term_count,
        };
        self.manifest.segment_count += 1;
        self.manifest.next_doc_id = base_doc_id + doc_count;
        self.manifest.write_cursor = seg_offset + total_bytes;
        self.manifest.total_docs += doc_count;
        self.manifest.total_terms += term_count;
        try self.commitManifest();

        workspace.reset();
    }

    fn commitManifest(self: *SearchIndex) IndexError!void {
        const next_slot: u1 = self.manifest.active_slot ^ 1;
        var next_manifest = self.manifest;
        next_manifest.generation += 1;
        next_manifest.active_slot = next_slot;

        const slot_offset: u64 = @as(u64, next_slot) * MANIFEST_SLOT_BYTES;
        try self.storage.erase(slot_offset, MANIFEST_SLOT_BYTES);
        try writeManifestSlot(self.storage, next_slot, &next_manifest);
        try self.storage.sync();
        self.manifest = next_manifest;
    }

    /// Reads and CRC-validates a segment header.
    pub fn readSegment(self: *const SearchIndex, seg: SegmentRef) IndexError!SegmentHeader {
        return readSegmentHeader(self.storage, seg.offset);
    }

    /// Verifies the full payload CRC-32 of a segment on flash.
    pub fn verifySegmentIntegrity(self: *const SearchIndex, seg: SegmentRef) IndexError!bool {
        const hdr = try readSegmentHeader(self.storage, seg.offset);
        if (hdr.total_bytes < SEGMENT_HEADER_BYTES) return false;
        var crc = storage_mod.Crc32{};
        var buf: [512]u8 = undefined;
        var rem: u32 = hdr.total_bytes - SEGMENT_HEADER_BYTES;
        var pos: u64 = seg.offset + SEGMENT_HEADER_BYTES;
        while (rem > 0) {
            const chunk: usize = @min(buf.len, rem);
            try self.storage.readExact(pos, buf[0..chunk]);
            crc.update(buf[0..chunk]);
            pos += chunk;
            rem -= @intCast(chunk);
        }
        return crc.final() == hdr.payload_crc32;
    }

    /// O(1) lookup of `DocMeta` inside `seg` given `doc_id`.
    pub fn readDocMeta(
        self: *const SearchIndex,
        seg: SegmentRef,
        hdr: SegmentHeader,
        doc_id: u32,
    ) IndexError!DocMeta {
        if (doc_id < hdr.base_doc_id or doc_id - hdr.base_doc_id >= hdr.doc_count) {
            return error.OutOfBounds;
        }
        const rel_idx: u64 = doc_id - hdr.base_doc_id;
        const off = seg.offset + hdr.doc_table_offset + rel_idx * DOC_META_BYTES;
        var buf: [DOC_META_BYTES]u8 = undefined;
        try self.storage.readExact(off, &buf);
        return DocMeta.decode(&buf);
    }

    /// O(log T) binary search for `token_key` in a segment's sorted term dictionary.
    pub fn lookupTerm(
        self: *const SearchIndex,
        seg: SegmentRef,
        hdr: SegmentHeader,
        token_key: u64,
    ) IndexError!?TermEntry {
        if (hdr.term_count == 0) return null;
        var lo: u32 = 0;
        var hi: u32 = hdr.term_count;
        const dict_base = seg.offset + hdr.term_dict_offset;

        var single: [TERM_ENTRY_BYTES]u8 = undefined;
        while (hi - lo > 64) {
            const mid = lo + (hi - lo) / 2;
            try self.storage.readExact(dict_base + @as(u64, mid) * TERM_ENTRY_BYTES, &single);
            const entry = TermEntry.decode(&single);
            if (entry.token_key == token_key) return entry;
            if (entry.token_key < token_key) {
                lo = mid + 1;
            } else {
                hi = mid;
            }
        }

        const count = hi - lo;
        if (count == 0) return null;
        var window: [64 * TERM_ENTRY_BYTES]u8 = undefined;
        const byte_len = @as(usize, count) * TERM_ENTRY_BYTES;
        try self.storage.readExact(dict_base + @as(u64, lo) * TERM_ENTRY_BYTES, window[0..byte_len]);

        var w_lo: usize = 0;
        var w_hi: usize = count;
        while (w_lo < w_hi) {
            const w_mid = w_lo + (w_hi - w_lo) / 2;
            const entry = TermEntry.decode(window[w_mid * TERM_ENTRY_BYTES ..][0..TERM_ENTRY_BYTES]);
            if (entry.token_key == token_key) return entry;
            if (entry.token_key < token_key) {
                w_lo = w_mid + 1;
            } else {
                w_hi = w_mid;
            }
        }
        return null;
    }

    /// Streaming reader over a delta-varint posting list on flash (zero heap).
    pub fn openPostingReader(
        self: *const SearchIndex,
        seg: SegmentRef,
        hdr: SegmentHeader,
        term: TermEntry,
    ) PostingReader {
        return .{
            .storage = self.storage,
            .flash_pos = seg.offset + hdr.postings_offset + term.postings_rel_offset,
            .flash_end = seg.offset + hdr.total_bytes,
            .base_doc_id = hdr.base_doc_id,
            .remaining = term.doc_freq,
        };
    }
};

pub const PostingReader = struct {
    storage: Storage,
    flash_pos: u64,
    flash_end: u64,
    base_doc_id: u32,
    remaining: u32,
    prev_rel_doc: u32 = 0,
    started: bool = false,
    buf: [256]u8 = undefined,
    buf_pos: usize = 0,
    buf_len: usize = 0,

    fn refill(self: *PostingReader) IndexError!void {
        const unread = self.buf_len - self.buf_pos;
        if (unread > 0 and self.buf_pos > 0) {
            std.mem.copyForwards(u8, self.buf[0..unread], self.buf[self.buf_pos..self.buf_len]);
        }
        self.buf_pos = 0;
        self.buf_len = unread;
        const avail_flash = self.flash_end - self.flash_pos;
        if (avail_flash == 0) return;
        const space = self.buf.len - self.buf_len;
        const to_read: usize = @intCast(@min(@as(u64, space), avail_flash));
        if (to_read == 0) return;
        const n = try self.storage.read(self.flash_pos, self.buf[self.buf_len .. self.buf_len + to_read]);
        self.flash_pos += n;
        self.buf_len += n;
    }

    pub fn next(self: *PostingReader) IndexError!?u32 {
        if (self.remaining == 0) return null;
        if (self.buf_len - self.buf_pos < 8) {
            try self.refill();
        }
        const dec = try storage_mod.decodeVarintU32(self.buf[self.buf_pos..self.buf_len]);
        self.buf_pos += dec.len;
        const rel = if (!self.started) dec.value else (std.math.add(u32, self.prev_rel_doc, dec.value) catch return error.CorruptSegment);
        self.started = true;
        self.prev_rel_doc = rel;
        self.remaining -= 1;
        return std.math.add(u32, self.base_doc_id, rel) catch return error.CorruptSegment;
    }
};

const FlashChunkWriter = struct {
    storage: Storage,
    offset: u64,
    crc: *storage_mod.Crc32,
    buf: [512]u8 = undefined,
    pos: usize = 0,

    fn init(storage: Storage, start_offset: u64, crc: *storage_mod.Crc32) FlashChunkWriter {
        return .{ .storage = storage, .offset = start_offset, .crc = crc };
    }

    fn write(self: *FlashChunkWriter, data: []const u8) StorageError!void {
        self.crc.update(data);
        var src = data;
        while (src.len > 0) {
            const space = self.buf.len - self.pos;
            const take = @min(space, src.len);
            @memcpy(self.buf[self.pos .. self.pos + take], src[0..take]);
            self.pos += take;
            src = src[take..];
            if (self.pos == self.buf.len) {
                try self.flush();
            }
        }
    }

    fn flush(self: *FlashChunkWriter) StorageError!void {
        if (self.pos == 0) return;
        try self.storage.writeAll(self.offset, self.buf[0..self.pos]);
        self.offset += self.pos;
        self.pos = 0;
    }
};

fn alignUp8(v: u64) u64 {
    return (v + 7) & ~@as(u64, 7);
}

fn postingLess(a: PostingPair, b: PostingPair) bool {
    if (a.token_key != b.token_key) return a.token_key < b.token_key;
    return a.doc_id < b.doc_id;
}

fn heapsortPostings(items: []PostingPair) void {
    const n = items.len;
    if (n < 2) return;

    var start = n / 2;
    while (start > 0) {
        start -= 1;
        siftDown(items, start, n);
    }
    var end = n;
    while (end > 1) {
        end -= 1;
        const tmp = items[0];
        items[0] = items[end];
        items[end] = tmp;
        siftDown(items, 0, end);
    }
}

fn siftDown(items: []PostingPair, root_in: usize, end: usize) void {
    var root = root_in;
    while (true) {
        const left = root * 2 + 1;
        if (left >= end) break;
        var swap = root;
        if (postingLess(items[swap], items[left])) {
            swap = left;
        }
        const right = left + 1;
        if (right < end and postingLess(items[swap], items[right])) {
            swap = right;
        }
        if (swap == root) break;
        const tmp = items[root];
        items[root] = items[swap];
        items[swap] = tmp;
        root = swap;
    }
}

const MANIFEST_SERIALIZED_BYTES: usize = 48 + MAX_SEGMENTS * 24 + MAX_TOMBSTONES * 4;

fn writeManifestSlot(storage: Storage, slot: u1, m: *const Manifest) StorageError!void {
    var buf: [MANIFEST_SERIALIZED_BYTES]u8 = @splat(0);
    @memcpy(buf[0..4], &MANIFEST_MAGIC);
    storage_mod.writeU16(buf[4..6], FORMAT_VERSION);
    storage_mod.writeU16(buf[6..8], m.segment_count);
    storage_mod.writeU64(buf[8..16], m.generation);
    storage_mod.writeU32(buf[16..20], m.next_doc_id);
    storage_mod.writeU16(buf[20..22], m.tombstone_count);
    storage_mod.writeU16(buf[22..24], 0);
    storage_mod.writeU64(buf[24..32], m.write_cursor);
    storage_mod.writeU32(buf[32..36], m.total_docs);
    storage_mod.writeU32(buf[36..40], m.total_terms);
    storage_mod.writeU32(buf[44..48], 0);

    var off: usize = 48;
    for (0..MAX_SEGMENTS) |i| {
        const seg = m.segments[i];
        storage_mod.writeU64(buf[off .. off + 8], seg.offset);
        storage_mod.writeU32(buf[off + 8 .. off + 12], seg.byte_len);
        storage_mod.writeU32(buf[off + 12 .. off + 16], seg.base_doc_id);
        storage_mod.writeU32(buf[off + 16 .. off + 20], seg.doc_count);
        storage_mod.writeU32(buf[off + 20 .. off + 24], seg.term_count);
        off += 24;
    }
    for (0..MAX_TOMBSTONES) |i| {
        storage_mod.writeU32(buf[off .. off + 4], m.tombstones[i]);
        off += 4;
    }

    const checksum = storage_mod.crc32(&buf);
    storage_mod.writeU32(buf[40..44], checksum);

    const slot_offset: u64 = @as(u64, slot) * MANIFEST_SLOT_BYTES;
    try storage.writeAll(slot_offset, &buf);
}

fn readManifestSlot(storage: Storage, slot: u1) ?Manifest {
    var buf: [MANIFEST_SERIALIZED_BYTES]u8 = undefined;
    const slot_offset: u64 = @as(u64, slot) * MANIFEST_SLOT_BYTES;
    storage.readExact(slot_offset, &buf) catch return null;

    if (!std.mem.eql(u8, buf[0..4], &MANIFEST_MAGIC)) return null;
    if (storage_mod.readU16(buf[4..6]) != FORMAT_VERSION) return null;

    const stored_crc = storage_mod.readU32(buf[40..44]);
    storage_mod.writeU32(buf[40..44], 0);
    const computed_crc = storage_mod.crc32(&buf);
    if (stored_crc != computed_crc) return null;

    const seg_count = storage_mod.readU16(buf[6..8]);
    const tomb_count = storage_mod.readU16(buf[20..22]);
    if (seg_count > MAX_SEGMENTS or tomb_count > MAX_TOMBSTONES) return null;

    var m = Manifest{
        .generation = storage_mod.readU64(buf[8..16]),
        .next_doc_id = storage_mod.readU32(buf[16..20]),
        .write_cursor = storage_mod.readU64(buf[24..32]),
        .total_docs = storage_mod.readU32(buf[32..36]),
        .total_terms = storage_mod.readU32(buf[36..40]),
        .segment_count = seg_count,
        .tombstone_count = tomb_count,
        .active_slot = slot,
    };

    var off: usize = 48;
    for (0..MAX_SEGMENTS) |i| {
        m.segments[i] = .{
            .offset = storage_mod.readU64(buf[off .. off + 8]),
            .byte_len = storage_mod.readU32(buf[off + 8 .. off + 12]),
            .base_doc_id = storage_mod.readU32(buf[off + 12 .. off + 16]),
            .doc_count = storage_mod.readU32(buf[off + 16 .. off + 20]),
            .term_count = storage_mod.readU32(buf[off + 20 .. off + 24]),
        };
        off += 24;
    }
    for (0..MAX_TOMBSTONES) |i| {
        m.tombstones[i] = storage_mod.readU32(buf[off .. off + 4]);
        off += 4;
    }
    return m;
}

fn readSegmentHeader(storage: Storage, offset: u64) IndexError!SegmentHeader {
    var hdr_buf: [SEGMENT_HEADER_BYTES]u8 = undefined;
    try storage.readExact(offset, &hdr_buf);
    if (!std.mem.eql(u8, hdr_buf[0..4], &SEGMENT_MAGIC)) return error.CorruptSegment;
    if (storage_mod.readU16(hdr_buf[4..6]) != FORMAT_VERSION) return error.UnsupportedVersion;
    const stored_crc = storage_mod.readU32(hdr_buf[44..48]);
    if (stored_crc != storage_mod.crc32(hdr_buf[0..44])) return error.CorruptSegment;

    return .{
        .segment_id = storage_mod.readU32(hdr_buf[8..12]),
        .base_doc_id = storage_mod.readU32(hdr_buf[12..16]),
        .doc_count = storage_mod.readU32(hdr_buf[16..20]),
        .term_count = storage_mod.readU32(hdr_buf[20..24]),
        .doc_table_offset = storage_mod.readU32(hdr_buf[24..28]),
        .term_dict_offset = storage_mod.readU32(hdr_buf[28..32]),
        .postings_offset = storage_mod.readU32(hdr_buf[32..36]),
        .total_bytes = storage_mod.readU32(hdr_buf[36..40]),
        .payload_crc32 = storage_mod.readU32(hdr_buf[40..44]),
    };
}

test "search index builds, flushes, verifies CRC, and reads delta-varint postings" {
    var flash: [64 * 1024]u8 = undefined;
    var store = storage_mod.SliceStorage.initErased(&flash, 4096);
    store.nor_flash_mode = true;

    var idx = try SearchIndex.format(store.storage());
    var ws = CompactWorkspace{};

    const p0 = "Quantum mechanics describes optical lattices.";
    const p1 = "Optical telescopes observe distant galaxies.";
    const p2 = "東京駅前図書館で電子書籍を読む。";
    _ = try idx.addPage(&ws, 1, 0, 0, 0, 0, p0);
    _ = try idx.addPage(&ws, 1, 0, 1, 100, 100, p1);
    _ = try idx.addPage(&ws, 2, 1, 0, 0, 200, p2);
    try idx.flushWorkspace(&ws);

    const reopened = try SearchIndex.open(store.storage());
    try std.testing.expectEqual(@as(u16, 1), reopened.manifest.segment_count);
    try std.testing.expectEqual(@as(u32, 3), reopened.manifest.total_docs);

    const seg = reopened.manifest.segments[0];
    try std.testing.expect(try reopened.verifySegmentIntegrity(seg));
    const hdr = try reopened.readSegment(seg);

    const opt_term = (try reopened.lookupTerm(seg, hdr, tok_mod.packTrigram('o', 'p', 't'))).?;
    try std.testing.expectEqual(@as(u32, 2), opt_term.doc_freq);
    var pr = reopened.openPostingReader(seg, hdr, opt_term);
    try std.testing.expectEqual(@as(?u32, 0), try pr.next());
    try std.testing.expectEqual(@as(?u32, 1), try pr.next());
    try std.testing.expectEqual(@as(?u32, null), try pr.next());

    const cjk_term = (try reopened.lookupTerm(seg, hdr, tok_mod.packCjkBigram(0x96FB, 0x5B50))).?;
    try std.testing.expectEqual(@as(u32, 1), cjk_term.doc_freq);
    var pr2 = reopened.openPostingReader(seg, hdr, cjk_term);
    try std.testing.expectEqual(@as(?u32, 2), try pr2.next());
}

test "inline search_index alignUp8, postingLess, and heapsortPostings invariants" {
    try std.testing.expectEqual(@as(u64, 0), alignUp8(0));
    try std.testing.expectEqual(@as(u64, 8), alignUp8(1));
    try std.testing.expectEqual(@as(u64, 8), alignUp8(8));
    try std.testing.expectEqual(@as(u64, 16), alignUp8(9));

    var postings = [_]PostingPair{
        .{ .token_key = 30, .doc_id = 2 },
        .{ .token_key = 10, .doc_id = 5 },
        .{ .token_key = 10, .doc_id = 1 },
        .{ .token_key = 20, .doc_id = 3 },
        .{ .token_key = 10, .doc_id = 1 },
    };
    heapsortPostings(&postings);
    try std.testing.expect(postingLess(postings[0], postings[2]));
    for (1..postings.len) |i| {
        try std.testing.expect(!postingLess(postings[i], postings[i - 1]));
    }
    try std.testing.expectEqual(@as(u64, 10), postings[0].token_key);
    try std.testing.expectEqual(@as(u32, 1), postings[0].doc_id);
    try std.testing.expectEqual(@as(u64, 30), postings[4].token_key);
}

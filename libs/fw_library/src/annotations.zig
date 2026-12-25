//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CRC-32 journaled annotations, highlights, bookmarks, and reading-progress
//! store with power-loss crash recovery and atomic dual-region compaction
//! (RA8FW-1783). Pure freestanding zero-heap Zig.

const std = @import("std");
const storage_mod = @import("storage.zig");

pub const Storage = storage_mod.Storage;
pub const StorageError = storage_mod.StorageError;

pub const REGION_MAGIC = [4]u8{ 'F', 'W', 'J', 'A' };
pub const JOURNAL_VERSION: u16 = 1;
pub const FRAME_MAGIC: u16 = 0xA55A;
pub const COMMIT_MARKER: u32 = 0xC0AA_17ED;

pub const REGION_HEADER_BYTES = 32;
pub const FRAME_HEADER_BYTES = 12;
pub const FRAME_TRAILER_BYTES = 8; // 4-byte CRC-32 + 4-byte commit marker

pub const MAX_QUOTE_LEN: usize = 256;
pub const MAX_NOTE_LEN: usize = 256;
pub const MAX_LABEL_LEN: usize = 64;
pub const MAX_FRAME_PAYLOAD_BYTES: usize = 640;

pub const AnnotationError = StorageError || error{
    StorageTooSmall,
    StoreFull,
    NotFound,
    TextTooLong,
    JournalFull,
    CorruptJournal,
};

pub const HighlightColor = enum(u8) {
    yellow = 0,
    green = 1,
    blue = 2,
    pink = 3,
    orange = 4,
    underline = 5,

    pub fn name(self: HighlightColor) []const u8 {
        return switch (self) {
            .yellow => "yellow",
            .green => "green",
            .blue => "blue",
            .pink => "pink",
            .orange => "orange",
            .underline => "underline",
        };
    }

    pub fn fromName(s: []const u8) ?HighlightColor {
        if (std.ascii.eqlIgnoreCase(s, "yellow")) return .yellow;
        if (std.ascii.eqlIgnoreCase(s, "green")) return .green;
        if (std.ascii.eqlIgnoreCase(s, "blue")) return .blue;
        if (std.ascii.eqlIgnoreCase(s, "pink")) return .pink;
        if (std.ascii.eqlIgnoreCase(s, "orange")) return .orange;
        if (std.ascii.eqlIgnoreCase(s, "underline")) return .underline;
        return null;
    }

    pub fn fromByte(b: u8) ?HighlightColor {
        return switch (b) {
            0 => .yellow,
            1 => .green,
            2 => .blue,
            3 => .pink,
            4 => .orange,
            5 => .underline,
            else => null,
        };
    }
};

pub const Annotation = struct {
    id: u32 = 0,
    book_id: u32 = 0,
    chapter_idx: u16 = 0,
    color: HighlightColor = .yellow,
    active: bool = false,
    page_offset: u32 = 0,
    length: u32 = 0,
    created_at_s: u64 = 0,
    updated_at_s: u64 = 0,
    quote_len: u16 = 0,
    note_len: u16 = 0,
    quote: [MAX_QUOTE_LEN]u8 = @splat(0),
    note: [MAX_NOTE_LEN]u8 = @splat(0),

    pub fn quoteSlice(self: *const Annotation) []const u8 {
        return self.quote[0..self.quote_len];
    }

    pub fn noteSlice(self: *const Annotation) []const u8 {
        return self.note[0..self.note_len];
    }

    pub fn setQuote(self: *Annotation, text: []const u8) AnnotationError!void {
        if (text.len > MAX_QUOTE_LEN) return error.TextTooLong;
        @memcpy(self.quote[0..text.len], text);
        self.quote_len = @intCast(text.len);
    }

    pub fn setNote(self: *Annotation, text: []const u8) AnnotationError!void {
        if (text.len > MAX_NOTE_LEN) return error.TextTooLong;
        @memcpy(self.note[0..text.len], text);
        self.note_len = @intCast(text.len);
    }
};

pub const Bookmark = struct {
    id: u32 = 0,
    book_id: u32 = 0,
    chapter_idx: u16 = 0,
    page_idx: u16 = 0,
    page_offset: u32 = 0,
    created_at_s: u64 = 0,
    label_len: u8 = 0,
    active: bool = false,
    label: [MAX_LABEL_LEN]u8 = @splat(0),

    pub fn labelSlice(self: *const Bookmark) []const u8 {
        return self.label[0..self.label_len];
    }

    pub fn setLabel(self: *Bookmark, text: []const u8) AnnotationError!void {
        if (text.len > MAX_LABEL_LEN) return error.TextTooLong;
        @memcpy(self.label[0..text.len], text);
        self.label_len = @intCast(text.len);
    }
};

pub const ReadingProgress = struct {
    book_id: u32 = 0,
    chapter_idx: u16 = 0,
    page_idx: u16 = 0,
    total_pages: u32 = 0,
    chapter_offset: u32 = 0,
    percent_x100: u16 = 0,
    active: bool = false,
    updated_at_s: u64 = 0,
};

pub const RecoveryStats = struct {
    active_region: u1 = 0,
    generation: u64 = 0,
    valid_frames_replayed: u32 = 0,
    torn_tail_detected: bool = false,
    auto_compacted: bool = false,
    recovered_annotations: u32 = 0,
    recovered_bookmarks: u32 = 0,
    recovered_progress: u32 = 0,
};

const JournalOp = enum(u8) {
    put_annotation = 1,
    delete_annotation = 2,
    put_bookmark = 3,
    delete_bookmark = 4,
    put_progress = 5,
};

pub const StoreConfig = struct {
    max_annotations: usize = 256,
    max_bookmarks: usize = 128,
    max_books: usize = 64,
};

pub const DefaultStoreConfig = StoreConfig{};

/// Bounded zero-heap CRC-32 journaled store with atomic dual-region ping-pong
/// compaction so power loss at any byte never corrupts committed records.
pub fn AnnotationStore(comptime cfg: StoreConfig) type {
    return struct {
        const Self = @This();

        storage: Storage,
        region_size: u64,
        active_region: u1 = 0,
        generation: u64 = 1,
        next_seq: u32 = 1,
        next_ann_id: u32 = 1,
        next_bm_id: u32 = 1,
        write_pos: u64 = REGION_HEADER_BYTES,
        needs_compaction: bool = false,
        last_recovery: RecoveryStats = .{},

        annotations: [cfg.max_annotations]Annotation = @splat(.{}),
        bookmarks: [cfg.max_bookmarks]Bookmark = @splat(.{}),
        progress: [cfg.max_books]ReadingProgress = @splat(.{}),

        /// Formats both ping-pong regions and initializes Region 0 at generation 1.
        pub fn format(storage: Storage) AnnotationError!Self {
            const rsize = computeRegionSize(storage) orelse return error.StorageTooSmall;
            try storage.erase(0, rsize * 2);
            const self = Self{
                .storage = storage,
                .region_size = rsize,
                .active_region = 0,
                .generation = 1,
                .next_seq = 1,
                .write_pos = REGION_HEADER_BYTES,
            };
            try writeRegionHeader(storage, 0, 1);
            try storage.sync();
            return self;
        }

        /// Opens an existing journal, selecting the highest valid generation
        /// between Region 0 and Region 1 and replaying all CRC-32-valid,
        /// commit-marked frames. If a torn tail is detected, immediately
        /// compacts cleanly into the alternate region so future appends hit
        /// freshly erased flash.
        pub fn open(storage: Storage) AnnotationError!Self {
            const rsize = computeRegionSize(storage) orelse return error.StorageTooSmall;
            const g0 = readRegionHeader(storage, 0);
            const g1 = readRegionHeader(storage, rsize);

            var active: u1 = 0;
            var gen: u64 = 0;
            if (g0 != null and g1 != null) {
                if (g1.? > g0.?) {
                    active = 1;
                    gen = g1.?;
                } else {
                    active = 0;
                    gen = g0.?;
                }
            } else if (g0 != null) {
                active = 0;
                gen = g0.?;
            } else if (g1 != null) {
                active = 1;
                gen = g1.?;
            } else {
                return error.CorruptJournal;
            }

            var self = Self{
                .storage = storage,
                .region_size = rsize,
                .active_region = active,
                .generation = gen,
            };

            const stats = try self.replayActiveRegion();
            self.last_recovery = stats;
            if (stats.torn_tail_detected) {
                // Heal torn tail by compacting atomically into the alternate region.
                // If compaction itself hits a fault (e.g. during fault testing),
                // keep `needs_compaction = true` and return the recovered in-memory state.
                if (self.compact()) |_| {
                    self.last_recovery.auto_compacted = true;
                } else |_| {
                    self.needs_compaction = true;
                }
            }
            return self;
        }

        pub fn openOrFormat(storage: Storage) AnnotationError!Self {
            return open(storage) catch |err| switch (err) {
                error.CorruptJournal => format(storage),
                else => return err,
            };
        }

        pub fn annotationCount(self: *const Self) usize {
            var n: usize = 0;
            for (&self.annotations) |*a| {
                if (a.active) n += 1;
            }
            return n;
        }

        pub fn bookmarkCount(self: *const Self) usize {
            var n: usize = 0;
            for (&self.bookmarks) |*b| {
                if (b.active) n += 1;
            }
            return n;
        }

        pub fn progressCount(self: *const Self) usize {
            var n: usize = 0;
            for (&self.progress) |*p| {
                if (p.active) n += 1;
            }
            return n;
        }

        /// Inserts a new highlight/annotation or updates an existing one if
        /// `ann_in.id != 0` and already exists. Assigns an ID if `id == 0`.
        pub fn upsertAnnotation(self: *Self, ann_in: Annotation) AnnotationError!u32 {
            var ann = ann_in;
            if (ann.quote_len > MAX_QUOTE_LEN or ann.note_len > MAX_NOTE_LEN) {
                return error.TextTooLong;
            }
            if (ann.id == 0) {
                ann.id = self.next_ann_id;
            }
            ann.active = true;

            // Ensure there is a slot before writing to journal.
            const slot = self.findOrAllocAnnotationSlot(ann.id) orelse return error.StoreFull;

            var payload: [MAX_FRAME_PAYLOAD_BYTES]u8 = undefined;
            const plen = encodeAnnotation(&ann, &payload);
            try self.appendFrame(.put_annotation, payload[0..plen]);

            self.annotations[slot] = ann;
            if (ann.id >= self.next_ann_id) self.next_ann_id = ann.id + 1;
            return ann.id;
        }

        /// Updates the note text and timestamp of an existing annotation.
        pub fn updateAnnotationNote(
            self: *Self,
            id: u32,
            new_note: []const u8,
            updated_at_s: u64,
        ) AnnotationError!void {
            if (new_note.len > MAX_NOTE_LEN) return error.TextTooLong;
            const slot = self.findAnnotationSlot(id) orelse return error.NotFound;
            var updated = self.annotations[slot];
            try updated.setNote(new_note);
            updated.updated_at_s = updated_at_s;

            var payload: [MAX_FRAME_PAYLOAD_BYTES]u8 = undefined;
            const plen = encodeAnnotation(&updated, &payload);
            try self.appendFrame(.put_annotation, payload[0..plen]);
            self.annotations[slot] = updated;
        }

        /// Deletes an annotation by ID (journaled tombstone).
        pub fn deleteAnnotation(self: *Self, id: u32) AnnotationError!void {
            const slot = self.findAnnotationSlot(id) orelse return error.NotFound;
            var payload: [4]u8 = undefined;
            storage_mod.writeU32(&payload, id);
            try self.appendFrame(.delete_annotation, &payload);
            self.annotations[slot].active = false;
        }

        pub fn getAnnotation(self: *const Self, id: u32) ?*const Annotation {
            const slot = self.findAnnotationSlot(id) orelse return null;
            return &self.annotations[slot];
        }

        pub fn listAnnotationsForBook(self: *const Self, book_id: u32, out: []Annotation) usize {
            var n: usize = 0;
            for (&self.annotations) |*a| {
                if (a.active and a.book_id == book_id) {
                    if (n < out.len) {
                        out[n] = a.*;
                        n += 1;
                    }
                }
            }
            return n;
        }

        /// Inserts or updates a bookmark. Assigns an ID if `bm_in.id == 0`.
        pub fn upsertBookmark(self: *Self, bm_in: Bookmark) AnnotationError!u32 {
            var bm = bm_in;
            if (bm.label_len > MAX_LABEL_LEN) return error.TextTooLong;
            if (bm.id == 0) {
                bm.id = self.next_bm_id;
            }
            bm.active = true;

            const slot = self.findOrAllocBookmarkSlot(bm.id) orelse return error.StoreFull;
            var payload: [128]u8 = undefined;
            const plen = encodeBookmark(&bm, &payload);
            try self.appendFrame(.put_bookmark, payload[0..plen]);

            self.bookmarks[slot] = bm;
            if (bm.id >= self.next_bm_id) self.next_bm_id = bm.id + 1;
            return bm.id;
        }

        pub fn deleteBookmark(self: *Self, id: u32) AnnotationError!void {
            const slot = self.findBookmarkSlot(id) orelse return error.NotFound;
            var payload: [4]u8 = undefined;
            storage_mod.writeU32(&payload, id);
            try self.appendFrame(.delete_bookmark, &payload);
            self.bookmarks[slot].active = false;
        }

        pub fn getBookmark(self: *const Self, id: u32) ?*const Bookmark {
            const slot = self.findBookmarkSlot(id) orelse return null;
            return &self.bookmarks[slot];
        }

        pub fn listBookmarksForBook(self: *const Self, book_id: u32, out: []Bookmark) usize {
            var n: usize = 0;
            for (&self.bookmarks) |*b| {
                if (b.active and b.book_id == book_id) {
                    if (n < out.len) {
                        out[n] = b.*;
                        n += 1;
                    }
                }
            }
            return n;
        }

        /// Persists reading progress for `prog_in.book_id`.
        pub fn setProgress(self: *Self, prog_in: ReadingProgress) AnnotationError!void {
            var prog = prog_in;
            prog.active = true;
            if (prog.percent_x100 > 10000) prog.percent_x100 = 10000;
            const slot = self.findOrAllocProgressSlot(prog.book_id) orelse return error.StoreFull;

            var payload: [32]u8 = undefined;
            const plen = encodeProgress(&prog, &payload);
            try self.appendFrame(.put_progress, payload[0..plen]);
            self.progress[slot] = prog;
        }

        pub fn getProgress(self: *const Self, book_id: u32) ?ReadingProgress {
            const slot = self.findProgressSlot(book_id) orelse return null;
            return self.progress[slot];
        }

        /// Atomically compacts all live records into the inactive ping-pong
        /// region with `generation + 1`. Power loss at any point leaves the
        /// previous region intact and recoverable.
        pub fn compact(self: *Self) AnnotationError!void {
            const target_region: u1 = self.active_region ^ 1;
            const target_base: u64 = @as(u64, target_region) * self.region_size;
            const new_gen = self.generation + 1;

            // Step 1: Erase inactive region (active region untouched).
            try self.storage.erase(target_base, self.region_size);

            // Step 2: Write all live records into inactive region starting at offset 32.
            var pos: u64 = REGION_HEADER_BYTES;
            var seq: u32 = 1;
            var payload: [MAX_FRAME_PAYLOAD_BYTES]u8 = undefined;

            for (&self.annotations) |*a| {
                if (!a.active) continue;
                const plen = encodeAnnotation(a, &payload);
                pos = try writeFrameAt(self.storage, target_base, self.region_size, pos, .put_annotation, seq, payload[0..plen]);
                seq += 1;
            }
            for (&self.bookmarks) |*b| {
                if (!b.active) continue;
                const plen = encodeBookmark(b, &payload);
                pos = try writeFrameAt(self.storage, target_base, self.region_size, pos, .put_bookmark, seq, payload[0..plen]);
                seq += 1;
            }
            for (&self.progress) |*p| {
                if (!p.active) continue;
                const plen = encodeProgress(p, &payload);
                pos = try writeFrameAt(self.storage, target_base, self.region_size, pos, .put_progress, seq, payload[0..plen]);
                seq += 1;
            }
            try self.storage.sync();

            // Step 3: Commit new Region Header with `generation + 1` last!
            try writeRegionHeader(self.storage, target_base, new_gen);
            try self.storage.sync();

            // Step 4: Switch live state.
            self.active_region = target_region;
            self.generation = new_gen;
            self.next_seq = seq;
            self.write_pos = pos;
            self.needs_compaction = false;
        }

        // --- Internal journal mechanics ---

        fn appendFrame(self: *Self, op: JournalOp, payload: []const u8) AnnotationError!void {
            const needed = FRAME_HEADER_BYTES + payload.len + FRAME_TRAILER_BYTES;
            if (self.needs_compaction or self.write_pos + needed > self.region_size) {
                try self.compact();
                if (self.write_pos + needed > self.region_size) {
                    return error.JournalFull;
                }
            }
            const base = @as(u64, self.active_region) * self.region_size;
            const new_pos = try writeFrameAt(
                self.storage,
                base,
                self.region_size,
                self.write_pos,
                op,
                self.next_seq,
                payload,
            );
            try self.storage.sync();
            self.write_pos = new_pos;
            self.next_seq += 1;
        }

        fn replayActiveRegion(self: *Self) AnnotationError!RecoveryStats {
            const base = @as(u64, self.active_region) * self.region_size;
            var pos: u64 = REGION_HEADER_BYTES;
            var expected_seq: u32 = 1;
            var stats = RecoveryStats{
                .active_region = self.active_region,
                .generation = self.generation,
            };

            var hdr_buf: [FRAME_HEADER_BYTES]u8 = undefined;
            var body_buf: [MAX_FRAME_PAYLOAD_BYTES + FRAME_TRAILER_BYTES]u8 = undefined;

            while (pos + FRAME_HEADER_BYTES + FRAME_TRAILER_BYTES <= self.region_size) {
                try self.storage.readExact(base + pos, &hdr_buf);

                // Clean erased flash marks normal end-of-log.
                if (isAllErased(&hdr_buf)) break;

                const magic = storage_mod.readU16(hdr_buf[0..2]);
                const op_byte = hdr_buf[2];
                const seq = storage_mod.readU32(hdr_buf[4..8]);
                const plen = storage_mod.readU16(hdr_buf[8..10]);

                if (magic != FRAME_MAGIC or
                    seq != expected_seq or
                    plen > MAX_FRAME_PAYLOAD_BYTES or
                    pos + FRAME_HEADER_BYTES + plen + FRAME_TRAILER_BYTES > self.region_size)
                {
                    stats.torn_tail_detected = true;
                    break;
                }

                const tail_len = @as(usize, plen) + FRAME_TRAILER_BYTES;
                try self.storage.readExact(base + pos + FRAME_HEADER_BYTES, body_buf[0..tail_len]);

                const stored_crc = storage_mod.readU32(body_buf[plen .. plen + 4]);
                const marker = storage_mod.readU32(body_buf[plen + 4 .. plen + 8]);
                if (marker != COMMIT_MARKER) {
                    stats.torn_tail_detected = true;
                    break;
                }

                var crc = storage_mod.Crc32{};
                crc.update(&hdr_buf);
                crc.update(body_buf[0..plen]);
                if (crc.final() != stored_crc) {
                    stats.torn_tail_detected = true;
                    break;
                }

                // Frame is 100% authentic; apply to in-memory tables.
                if (!self.applyReplayOp(op_byte, body_buf[0..plen])) {
                    stats.torn_tail_detected = true;
                    break;
                }

                pos += FRAME_HEADER_BYTES + tail_len;
                expected_seq += 1;
                stats.valid_frames_replayed += 1;
            }

            self.write_pos = pos;
            self.next_seq = expected_seq;
            stats.recovered_annotations = @intCast(self.annotationCount());
            stats.recovered_bookmarks = @intCast(self.bookmarkCount());
            stats.recovered_progress = @intCast(self.progressCount());
            return stats;
        }

        fn applyReplayOp(self: *Self, op_byte: u8, payload: []const u8) bool {
            const op: JournalOp = switch (op_byte) {
                1 => .put_annotation,
                2 => .delete_annotation,
                3 => .put_bookmark,
                4 => .delete_bookmark,
                5 => .put_progress,
                else => return false,
            };
            switch (op) {
                .put_annotation => {
                    const ann = decodeAnnotation(payload) orelse return false;
                    const slot = self.findOrAllocAnnotationSlot(ann.id) orelse return false;
                    self.annotations[slot] = ann;
                    if (ann.id >= self.next_ann_id) self.next_ann_id = ann.id + 1;
                    return true;
                },
                .delete_annotation => {
                    if (payload.len < 4) return false;
                    const id = storage_mod.readU32(payload[0..4]);
                    if (self.findAnnotationSlot(id)) |slot| {
                        self.annotations[slot].active = false;
                    }
                    return true;
                },
                .put_bookmark => {
                    const bm = decodeBookmark(payload) orelse return false;
                    const slot = self.findOrAllocBookmarkSlot(bm.id) orelse return false;
                    self.bookmarks[slot] = bm;
                    if (bm.id >= self.next_bm_id) self.next_bm_id = bm.id + 1;
                    return true;
                },
                .delete_bookmark => {
                    if (payload.len < 4) return false;
                    const id = storage_mod.readU32(payload[0..4]);
                    if (self.findBookmarkSlot(id)) |slot| {
                        self.bookmarks[slot].active = false;
                    }
                    return true;
                },
                .put_progress => {
                    const p = decodeProgress(payload) orelse return false;
                    const slot = self.findOrAllocProgressSlot(p.book_id) orelse return false;
                    self.progress[slot] = p;
                    return true;
                },
            }
        }

        fn findAnnotationSlot(self: *const Self, id: u32) ?usize {
            for (&self.annotations, 0..) |*a, i| {
                if (a.active and a.id == id) return i;
            }
            return null;
        }

        fn findOrAllocAnnotationSlot(self: *const Self, id: u32) ?usize {
            if (self.findAnnotationSlot(id)) |slot| return slot;
            for (&self.annotations, 0..) |*a, i| {
                if (!a.active) return i;
            }
            return null;
        }

        fn findBookmarkSlot(self: *const Self, id: u32) ?usize {
            for (&self.bookmarks, 0..) |*b, i| {
                if (b.active and b.id == id) return i;
            }
            return null;
        }

        fn findOrAllocBookmarkSlot(self: *const Self, id: u32) ?usize {
            if (self.findBookmarkSlot(id)) |slot| return slot;
            for (&self.bookmarks, 0..) |*b, i| {
                if (!b.active) return i;
            }
            return null;
        }

        fn findProgressSlot(self: *const Self, book_id: u32) ?usize {
            for (&self.progress, 0..) |*p, i| {
                if (p.active and p.book_id == book_id) return i;
            }
            return null;
        }

        fn findOrAllocProgressSlot(self: *const Self, book_id: u32) ?usize {
            if (self.findProgressSlot(book_id)) |slot| return slot;
            for (&self.progress, 0..) |*p, i| {
                if (!p.active) return i;
            }
            return null;
        }
    };
}

pub const DefaultAnnotationStore = AnnotationStore(DefaultStoreConfig);

// --- Binary codecs & region header helpers ---

fn computeRegionSize(storage: Storage) ?u64 {
    const cap = storage.capacity();
    const blk = @max(@as(u64, storage.eraseBlockSize()), 64);
    const half = (cap / 2) - ((cap / 2) % blk);
    if (half < REGION_HEADER_BYTES + 256) return null;
    return half;
}

fn isAllErased(bytes: []const u8) bool {
    for (bytes) |b| {
        if (b != 0xFF) return false;
    }
    return true;
}

fn writeRegionHeader(storage: Storage, region_base: u64, generation: u64) StorageError!void {
    var buf: [REGION_HEADER_BYTES]u8 = @splat(0);
    @memcpy(buf[0..4], &REGION_MAGIC);
    storage_mod.writeU16(buf[4..6], JOURNAL_VERSION);
    storage_mod.writeU16(buf[6..8], 0);
    storage_mod.writeU64(buf[8..16], generation);
    storage_mod.writeU64(buf[16..24], 0);
    storage_mod.writeU32(buf[24..28], storage_mod.crc32(buf[0..24]));
    storage_mod.writeU32(buf[28..32], COMMIT_MARKER);
    try storage.writeAll(region_base, &buf);
}

fn readRegionHeader(storage: Storage, region_base: u64) ?u64 {
    var buf: [REGION_HEADER_BYTES]u8 = undefined;
    storage.readExact(region_base, &buf) catch return null;
    if (!std.mem.eql(u8, buf[0..4], &REGION_MAGIC)) return null;
    if (storage_mod.readU16(buf[4..6]) != JOURNAL_VERSION) return null;
    if (storage_mod.readU32(buf[28..32]) != COMMIT_MARKER) return null;
    if (storage_mod.readU32(buf[24..28]) != storage_mod.crc32(buf[0..24])) return null;
    const gen = storage_mod.readU64(buf[8..16]);
    return if (gen == 0) null else gen;
}

fn writeFrameAt(
    storage: Storage,
    region_base: u64,
    region_size: u64,
    pos: u64,
    op: JournalOp,
    seq: u32,
    payload: []const u8,
) AnnotationError!u64 {
    const frame_len = FRAME_HEADER_BYTES + payload.len + FRAME_TRAILER_BYTES;
    if (pos + frame_len > region_size) return error.JournalFull;

    var hdr: [FRAME_HEADER_BYTES]u8 = @splat(0);
    storage_mod.writeU16(hdr[0..2], FRAME_MAGIC);
    hdr[2] = @backingInt(op);
    hdr[3] = 0;
    storage_mod.writeU32(hdr[4..8], seq);
    storage_mod.writeU16(hdr[8..10], @intCast(payload.len));
    storage_mod.writeU16(hdr[10..12], 0);

    var crc = storage_mod.Crc32{};
    crc.update(&hdr);
    crc.update(payload);

    var trailer: [FRAME_TRAILER_BYTES]u8 = undefined;
    storage_mod.writeU32(trailer[0..4], crc.final());
    storage_mod.writeU32(trailer[4..8], COMMIT_MARKER);

    const abs = region_base + pos;
    try storage.writeAll(abs, &hdr);
    if (payload.len > 0) {
        try storage.writeAll(abs + FRAME_HEADER_BYTES, payload);
    }
    try storage.writeAll(abs + FRAME_HEADER_BYTES + payload.len, &trailer);
    return pos + frame_len;
}

fn encodeAnnotation(a: *const Annotation, out: []u8) usize {
    // Fixed 40-byte header + quote + note
    storage_mod.writeU32(out[0..4], a.id);
    storage_mod.writeU32(out[4..8], a.book_id);
    storage_mod.writeU16(out[8..10], a.chapter_idx);
    out[10] = @backingInt(a.color);
    out[11] = 0;
    storage_mod.writeU32(out[12..16], a.page_offset);
    storage_mod.writeU32(out[16..20], a.length);
    storage_mod.writeU64(out[20..28], a.created_at_s);
    storage_mod.writeU64(out[28..36], a.updated_at_s);
    storage_mod.writeU16(out[36..38], a.quote_len);
    storage_mod.writeU16(out[38..40], a.note_len);
    var pos: usize = 40;
    @memcpy(out[pos .. pos + a.quote_len], a.quote[0..a.quote_len]);
    pos += a.quote_len;
    @memcpy(out[pos .. pos + a.note_len], a.note[0..a.note_len]);
    pos += a.note_len;
    return pos;
}

fn decodeAnnotation(in: []const u8) ?Annotation {
    if (in.len < 40) return null;
    const color = HighlightColor.fromByte(in[10]) orelse return null;
    const qlen = storage_mod.readU16(in[36..38]);
    const nlen = storage_mod.readU16(in[38..40]);
    if (qlen > MAX_QUOTE_LEN or nlen > MAX_NOTE_LEN) return null;
    if (in.len != 40 + @as(usize, qlen) + @as(usize, nlen)) return null;

    var a = Annotation{
        .id = storage_mod.readU32(in[0..4]),
        .book_id = storage_mod.readU32(in[4..8]),
        .chapter_idx = storage_mod.readU16(in[8..10]),
        .color = color,
        .active = true,
        .page_offset = storage_mod.readU32(in[12..16]),
        .length = storage_mod.readU32(in[16..20]),
        .created_at_s = storage_mod.readU64(in[20..28]),
        .updated_at_s = storage_mod.readU64(in[28..36]),
        .quote_len = qlen,
        .note_len = nlen,
    };
    @memcpy(a.quote[0..qlen], in[40 .. 40 + qlen]);
    @memcpy(a.note[0..nlen], in[40 + qlen .. 40 + qlen + nlen]);
    return a;
}

fn encodeBookmark(b: *const Bookmark, out: []u8) usize {
    // Fixed 28-byte header + label
    storage_mod.writeU32(out[0..4], b.id);
    storage_mod.writeU32(out[4..8], b.book_id);
    storage_mod.writeU16(out[8..10], b.chapter_idx);
    storage_mod.writeU16(out[10..12], b.page_idx);
    storage_mod.writeU32(out[12..16], b.page_offset);
    storage_mod.writeU64(out[16..24], b.created_at_s);
    out[24] = b.label_len;
    out[25] = 0;
    out[26] = 0;
    out[27] = 0;
    @memcpy(out[28 .. 28 + b.label_len], b.label[0..b.label_len]);
    return 28 + b.label_len;
}

fn decodeBookmark(in: []const u8) ?Bookmark {
    if (in.len < 28) return null;
    const llen = in[24];
    if (llen > MAX_LABEL_LEN or in.len != 28 + @as(usize, llen)) return null;
    var b = Bookmark{
        .id = storage_mod.readU32(in[0..4]),
        .book_id = storage_mod.readU32(in[4..8]),
        .chapter_idx = storage_mod.readU16(in[8..10]),
        .page_idx = storage_mod.readU16(in[10..12]),
        .page_offset = storage_mod.readU32(in[12..16]),
        .created_at_s = storage_mod.readU64(in[16..24]),
        .label_len = llen,
        .active = true,
    };
    @memcpy(b.label[0..llen], in[28 .. 28 + llen]);
    return b;
}

fn encodeProgress(p: *const ReadingProgress, out: []u8) usize {
    storage_mod.writeU32(out[0..4], p.book_id);
    storage_mod.writeU16(out[4..6], p.chapter_idx);
    storage_mod.writeU16(out[6..8], p.page_idx);
    storage_mod.writeU32(out[8..12], p.total_pages);
    storage_mod.writeU32(out[12..16], p.chapter_offset);
    storage_mod.writeU16(out[16..18], p.percent_x100);
    storage_mod.writeU16(out[18..20], 0);
    storage_mod.writeU64(out[20..28], p.updated_at_s);
    return 28;
}

fn decodeProgress(in: []const u8) ?ReadingProgress {
    if (in.len != 28) return null;
    return .{
        .book_id = storage_mod.readU32(in[0..4]),
        .chapter_idx = storage_mod.readU16(in[4..6]),
        .page_idx = storage_mod.readU16(in[6..8]),
        .total_pages = storage_mod.readU32(in[8..12]),
        .chapter_offset = storage_mod.readU32(in[12..16]),
        .percent_x100 = storage_mod.readU16(in[16..18]),
        .active = true,
        .updated_at_s = storage_mod.readU64(in[20..28]),
    };
}

test "journaled annotations store persists CRUD, compacts, and recovers from torn tail" {
    var flash: [16 * 1024]u8 = undefined;
    var slice_store = storage_mod.SliceStorage.initErased(&flash, 4096);
    slice_store.nor_flash_mode = true;
    var fault = storage_mod.FaultStorage.init(&slice_store);

    const SmallStore = AnnotationStore(.{ .max_annotations = 16, .max_bookmarks = 8, .max_books = 8 });
    var store = try SmallStore.format(fault.storage());

    var a1 = Annotation{ .book_id = 7, .chapter_idx = 2, .page_offset = 120, .length = 24, .color = .yellow, .created_at_s = 1000, .updated_at_s = 1000 };
    try a1.setQuote("deterministic crash recovery");
    try a1.setNote("key invariant");
    const id1 = try store.upsertAnnotation(a1);

    var bm1 = Bookmark{ .book_id = 7, .chapter_idx = 2, .page_idx = 5, .page_offset = 400, .created_at_s = 1010 };
    try bm1.setLabel("Section 2.3");
    const bmid = try store.upsertBookmark(bm1);

    try store.setProgress(.{ .book_id = 7, .chapter_idx = 2, .page_idx = 5, .total_pages = 100, .chapter_offset = 400, .percent_x100 = 500, .updated_at_s = 1020 });

    // Simulate power cut mid-frame write of a second annotation.
    fault.armWriteCut(20, 0x3C);
    var a2 = Annotation{ .book_id = 7, .chapter_idx = 3, .page_offset = 50, .length = 10, .color = .blue, .created_at_s = 1030, .updated_at_s = 1030 };
    try a2.setQuote("torn write payload");
    try std.testing.expectError(error.PowerLoss, store.upsertAnnotation(a2));

    // Power restored: reopen and verify committed records survive, torn write rolled back & healed.
    fault.disarm();
    const recovered = try SmallStore.open(fault.storage());
    try std.testing.expect(recovered.last_recovery.torn_tail_detected);
    try std.testing.expect(recovered.last_recovery.auto_compacted);
    try std.testing.expectEqual(@as(usize, 1), recovered.annotationCount());
    try std.testing.expectEqualStrings("deterministic crash recovery", recovered.getAnnotation(id1).?.quoteSlice());
    try std.testing.expectEqualStrings("Section 2.3", recovered.getBookmark(bmid).?.labelSlice());
    try std.testing.expectEqual(@as(u16, 500), recovered.getProgress(7).?.percent_x100);
}

test "inline annotations computeRegionSize and isAllErased boundaries" {
    try std.testing.expect(isAllErased(&[_]u8{}));
    try std.testing.expect(isAllErased(&[_]u8{ 0xFF, 0xFF, 0xFF }));
    try std.testing.expect(!isAllErased(&[_]u8{ 0xFF, 0xFE, 0xFF }));

    var tiny_buf: [256]u8 = @splat(0xFF);
    var tiny = storage_mod.SliceStorage.initErased(&tiny_buf, 64);
    try std.testing.expect(computeRegionSize(tiny.storage()) == null);

    var ok_buf: [4096]u8 = @splat(0xFF);
    var ok_mem = storage_mod.SliceStorage.initErased(&ok_buf, 512);
    try std.testing.expectEqual(@as(?u64, 2048), computeRegionSize(ok_mem.storage()));
}

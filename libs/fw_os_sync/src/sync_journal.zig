//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Crash-safe CRC-32 delta Write-Ahead Log (`SyncJournal`) with tombstones,
//! compaction preserving Lamport monotonicity, and torn-write tail recovery.
//! Zero dynamic allocation; freestanding Cortex-M85 safe.

const std = @import("std");
const sync_queue = @import("sync_queue.zig");

pub const Error = error{
    JournalFull,
    KeyTooLong,
    PayloadTooLong,
    StaleLamport,
    BadMagic,
    UnsupportedVersion,
    TruncatedHeader,
    LiveTableFull,
    BufferTooSmall,
};

pub const wal_magic: u32 = 0x4C57_5346; // "FSWL" LE
pub const rec_magic: u32 = 0x5244_4C57; // "WLDR" LE
pub const wal_version: u16 = 1;
pub const wal_header_size: usize = 16;
pub const rec_header_size: usize = 32;
pub const crc_size: usize = 4;

pub const RecordOp = enum(u8) {
    put = 1,
    tombstone = 2,

    pub fn fromByte(raw: u8) ?RecordOp {
        return switch (raw) {
            1 => .put,
            2 => .tombstone,
            else => null,
        };
    }
};

/// Materialized live state for a single `(kind, doc_key, item_id)` entry.
pub const LiveRecord = struct {
    active: bool = false,
    op: RecordOp = .put,
    kind: sync_queue.MutationKind = .kosync_progress,
    doc_key: [sync_queue.max_doc_key_len]u8 = @splat(0),
    doc_key_len: u8 = 0,
    item_id: u32 = 0,
    lamport_ts: u64 = 0,
    updated_ms: u64 = 0,
    payload: [sync_queue.max_payload_len]u8 = @splat(0),
    payload_len: u8 = 0,

    pub fn docKeySlice(self: *const LiveRecord) []const u8 {
        return self.doc_key[0..self.doc_key_len];
    }

    pub fn payloadSlice(self: *const LiveRecord) []const u8 {
        return self.payload[0..self.payload_len];
    }

    pub fn matchesKey(
        self: *const LiveRecord,
        kind: sync_queue.MutationKind,
        doc_key: []const u8,
        item_id: u32,
    ) bool {
        if (!self.active) return false;
        if (self.kind != kind or self.item_id != item_id) return false;
        if (self.doc_key_len != doc_key.len) return false;
        return std.mem.eql(u8, self.docKeySlice(), doc_key);
    }
};

pub const RecoveryStats = struct {
    valid_records: u32 = 0,
    torn_tail_bytes: usize = 0,
    recovered_from_torn_write: bool = false,
    high_water_lamport: u64 = 0,
};

pub const CompactionStats = struct {
    bytes_before: usize = 0,
    bytes_after: usize = 0,
    reclaimed_bytes: usize = 0,
    kept_puts: usize = 0,
    kept_tombstones: usize = 0,
    preserved_lamport_floor: u64 = 0,
};

/// Zero-heap crash-safe CRC-32 delta WAL backed by an inline byte buffer.
pub fn SyncJournal(comptime capacity_bytes: usize, comptime max_live_keys: usize) type {
    if (capacity_bytes < wal_header_size + 128) {
        @compileError("SyncJournal capacity_bytes too small");
    }
    if (max_live_keys == 0 or max_live_keys > 128) {
        @compileError("SyncJournal max_live_keys must be in 1..128");
    }

    return struct {
        const Self = @This();

        storage: [capacity_bytes]u8 = @splat(0),
        len: usize = wal_header_size,
        high_water_lamport: u64 = 0,
        record_count: u32 = 0,
        compaction_count: u32 = 0,

        pub fn init(initial_lamport_floor: u64) Self {
            var self = Self{
                .len = wal_header_size,
                .high_water_lamport = initial_lamport_floor,
            };
            writeWalHeader(&self.storage, initial_lamport_floor);
            return self;
        }

        fn writeWalHeader(buf: []u8, min_lamport: u64) void {
            std.mem.writeInt(u32, buf[0..4], wal_magic, .little);
            std.mem.writeInt(u16, buf[4..6], wal_version, .little);
            std.mem.writeInt(u16, buf[6..8], 0, .little);
            std.mem.writeInt(u64, buf[8..16], min_lamport, .little);
        }

        pub fn bytes(self: *const Self) []const u8 {
            return self.storage[0..self.len];
        }

        pub fn freeBytes(self: *const Self) usize {
            return capacity_bytes - self.len;
        }

        /// Appends a CRC-32 framed `.put` mutation record.
        /// Rejects `lamport_ts < high_water_lamport` to enforce monotonic causality.
        pub fn appendPut(
            self: *Self,
            kind: sync_queue.MutationKind,
            doc_key: []const u8,
            item_id: u32,
            lamport_ts: u64,
            updated_ms: u64,
            payload: []const u8,
        ) Error!void {
            return self.appendRecord(.put, kind, doc_key, item_id, lamport_ts, updated_ms, payload);
        }

        /// Appends a CRC-32 framed `.tombstone` deletion record.
        pub fn appendTombstone(
            self: *Self,
            kind: sync_queue.MutationKind,
            doc_key: []const u8,
            item_id: u32,
            lamport_ts: u64,
            updated_ms: u64,
        ) Error!void {
            return self.appendRecord(.tombstone, kind, doc_key, item_id, lamport_ts, updated_ms, "");
        }

        fn appendRecord(
            self: *Self,
            op: RecordOp,
            kind: sync_queue.MutationKind,
            doc_key: []const u8,
            item_id: u32,
            lamport_ts: u64,
            updated_ms: u64,
            payload: []const u8,
        ) Error!void {
            if (doc_key.len == 0 or doc_key.len > sync_queue.max_doc_key_len) return error.KeyTooLong;
            if (payload.len > sync_queue.max_payload_len) return error.PayloadTooLong;
            if (lamport_ts < self.high_water_lamport) return error.StaleLamport;

            const frame_len = rec_header_size + doc_key.len + payload.len + crc_size;
            if (self.len + frame_len > capacity_bytes) return error.JournalFull;

            const start = self.len;
            try encodeFrame(
                self.storage[start .. start + frame_len],
                op,
                kind,
                doc_key,
                item_id,
                lamport_ts,
                updated_ms,
                payload,
            );
            self.len += frame_len;
            self.high_water_lamport = @max(self.high_water_lamport, lamport_ts);
            self.record_count +|= 1;
        }

        fn encodeFrame(
            dst: []u8,
            op: RecordOp,
            kind: sync_queue.MutationKind,
            doc_key: []const u8,
            item_id: u32,
            lamport_ts: u64,
            updated_ms: u64,
            payload: []const u8,
        ) Error!void {
            const body_len = rec_header_size + doc_key.len + payload.len;
            if (dst.len < body_len + crc_size) return error.BufferTooSmall;
            std.mem.writeInt(u32, dst[0..4], rec_magic, .little);
            dst[4] = @backingInt(op);
            dst[5] = @backingInt(kind);
            std.mem.writeInt(u16, dst[6..8], @intCast(doc_key.len), .little);
            std.mem.writeInt(u32, dst[8..12], item_id, .little);
            std.mem.writeInt(u32, dst[12..16], @intCast(payload.len), .little);
            std.mem.writeInt(u64, dst[16..24], lamport_ts, .little);
            std.mem.writeInt(u64, dst[24..32], updated_ms, .little);
            @memcpy(dst[32 .. 32 + doc_key.len], doc_key);
            @memcpy(dst[32 + doc_key.len .. body_len], payload);
            const crc = std.hash.Crc32.hash(dst[0..body_len]);
            std.mem.writeInt(u32, dst[body_len..][0..4], crc, .little);
        }

        /// Recovers a journal from raw flash/SD bytes, validating each record's
        /// framing and IEEE CRC-32 and cleanly truncating any torn tail write.
        pub fn recover(raw: []const u8) Error!struct { journal: Self, stats: RecoveryStats } {
            if (raw.len < wal_header_size) return error.TruncatedHeader;
            if (raw.len > capacity_bytes) return error.BufferTooSmall;

            const magic = std.mem.readInt(u32, raw[0..4], .little);
            if (magic != wal_magic) return error.BadMagic;
            const version = std.mem.readInt(u16, raw[4..6], .little);
            if (version != wal_version) return error.UnsupportedVersion;
            const min_lamport = std.mem.readInt(u64, raw[8..16], .little);

            var pos: usize = wal_header_size;
            var prev_record_ts: u64 = 0;
            var valid_records: u32 = 0;

            while (pos < raw.len) {
                if (raw.len - pos < rec_header_size + crc_size) break;
                const rmagic = std.mem.readInt(u32, raw[pos..][0..4], .little);
                if (rmagic != rec_magic) break;
                _ = RecordOp.fromByte(raw[pos + 4]) orelse break;
                _ = sync_queue.MutationKind.fromByte(raw[pos + 5]) orelse break;
                const klen: usize = std.mem.readInt(u16, raw[pos + 6 ..][0..2], .little);
                const plen: usize = std.mem.readInt(u32, raw[pos + 12 ..][0..4], .little);
                if (klen == 0 or klen > sync_queue.max_doc_key_len or plen > sync_queue.max_payload_len) break;

                const body_len = rec_header_size + klen + plen;
                const frame_len = body_len + crc_size;
                if (raw.len - pos < frame_len) break;

                const stored_crc = std.mem.readInt(u32, raw[pos + body_len ..][0..4], .little);
                const calc_crc = std.hash.Crc32.hash(raw[pos .. pos + body_len]);
                if (stored_crc != calc_crc) break;

                const ts = std.mem.readInt(u64, raw[pos + 16 ..][0..8], .little);
                if (ts < prev_record_ts) break;
                prev_record_ts = ts;
                valid_records +|= 1;
                pos += frame_len;
            }

            const high_lamport = @max(min_lamport, prev_record_ts);
            var j = Self.init(min_lamport);
            @memcpy(j.storage[0..pos], raw[0..pos]);
            j.len = pos;
            j.high_water_lamport = high_lamport;
            j.record_count = valid_records;

            const torn = raw.len - pos;
            return .{
                .journal = j,
                .stats = .{
                    .valid_records = valid_records,
                    .torn_tail_bytes = torn,
                    .recovered_from_torn_write = torn > 0,
                    .high_water_lamport = high_lamport,
                },
            };
        }

        /// Replays all committed records into `table`, collapsing overwrites and
        /// tracking active tombstones per `(kind, doc_key, item_id)`.
        pub fn materialize(self: *const Self, table: *[max_live_keys]LiveRecord) Error!usize {
            table.* = @splat(.{});
            var pos: usize = wal_header_size;
            var used: usize = 0;

            while (pos < self.len) {
                if (self.len - pos < rec_header_size + crc_size) return error.TruncatedHeader;
                const op = RecordOp.fromByte(self.storage[pos + 4]) orelse return error.BadMagic;
                const kind = sync_queue.MutationKind.fromByte(self.storage[pos + 5]) orelse return error.BadMagic;
                const klen: usize = std.mem.readInt(u16, self.storage[pos + 6 ..][0..2], .little);
                const item_id = std.mem.readInt(u32, self.storage[pos + 8 ..][0..4], .little);
                const plen: usize = std.mem.readInt(u32, self.storage[pos + 12 ..][0..4], .little);
                if (klen == 0 or klen > sync_queue.max_doc_key_len or plen > sync_queue.max_payload_len) return error.BadMagic;
                const frame_len = rec_header_size + klen + plen + crc_size;
                if (self.len - pos < frame_len) return error.TruncatedHeader;
                const lamport_ts = std.mem.readInt(u64, self.storage[pos + 16 ..][0..8], .little);
                const updated_ms = std.mem.readInt(u64, self.storage[pos + 24 ..][0..8], .little);
                const key = self.storage[pos + 32 .. pos + 32 + klen];
                const payload = self.storage[pos + 32 + klen .. pos + 32 + klen + plen];
                pos += frame_len;

                var slot: ?usize = null;
                for (table, 0..) |*r, idx| {
                    if (r.matchesKey(kind, key, item_id)) {
                        slot = idx;
                        break;
                    }
                }
                const target_idx = slot orelse blk: {
                    if (used >= max_live_keys) return error.LiveTableFull;
                    const idx = used;
                    used += 1;
                    break :blk idx;
                };

                var rec = LiveRecord{
                    .active = true,
                    .op = op,
                    .kind = kind,
                    .doc_key_len = @intCast(klen),
                    .item_id = item_id,
                    .lamport_ts = lamport_ts,
                    .updated_ms = updated_ms,
                    .payload_len = @intCast(plen),
                };
                @memcpy(rec.doc_key[0..klen], key);
                @memcpy(rec.payload[0..plen], payload);
                table[target_idx] = rec;
            }
            return used;
        }

        /// Compacts the WAL into `scratch` (preserving `high_water_lamport` in
        /// the WAL header even when tombstones are purged) and swaps cleanly.
        pub fn compact(
            self: *Self,
            retain_tombstones: bool,
            scratch: *[capacity_bytes]u8,
        ) Error!CompactionStats {
            var table: [max_live_keys]LiveRecord = undefined;
            const live_n = try self.materialize(&table);

            @memset(scratch, 0);
            writeWalHeader(scratch, self.high_water_lamport);

            var out_pos: usize = wal_header_size;
            var kept_puts: usize = 0;
            var kept_tombstones: usize = 0;

            var order: [max_live_keys]usize = undefined;
            var order_len: usize = 0;
            for (0..live_n) |idx| {
                if (!table[idx].active) continue;
                if (table[idx].op == .tombstone and !retain_tombstones) continue;
                var ins: usize = order_len;
                while (ins > 0 and table[order[ins - 1]].lamport_ts > table[idx].lamport_ts) : (ins -= 1) {
                    order[ins] = order[ins - 1];
                }
                order[ins] = idx;
                order_len += 1;
            }

            for (order[0..order_len]) |idx| {
                const r = &table[idx];
                const frame_len = rec_header_size + r.doc_key_len + r.payload_len + crc_size;
                if (out_pos + frame_len > capacity_bytes) return error.JournalFull;
                try encodeFrame(
                    scratch[out_pos .. out_pos + frame_len],
                    r.op,
                    r.kind,
                    r.docKeySlice(),
                    r.item_id,
                    r.lamport_ts,
                    r.updated_ms,
                    r.payloadSlice(),
                );
                out_pos += frame_len;
                if (r.op == .put) kept_puts += 1 else kept_tombstones += 1;
            }

            const before = self.len;
            @memcpy(self.storage[0..out_pos], scratch[0..out_pos]);
            self.len = out_pos;
            self.record_count = @intCast(kept_puts + kept_tombstones);
            self.compaction_count +|= 1;

            return .{
                .bytes_before = before,
                .bytes_after = out_pos,
                .reclaimed_bytes = before -| out_pos,
                .kept_puts = kept_puts,
                .kept_tombstones = kept_tombstones,
                .preserved_lamport_floor = self.high_water_lamport,
            };
        }
    };
}

test "SyncJournal appends, compacts with tombstones, and preserves Lamport monotonicity" {
    const Wal = SyncJournal(2048, 16);
    var wal = Wal.init(10);

    // Stale Lamport below header floor rejected.
    try std.testing.expectError(
        error.StaleLamport,
        wal.appendPut(.kosync_progress, "book1", 0, 9, 100, "p=1"),
    );

    // Rapid overwrites on same key + highlight + tombstone on a deleted bookmark.
    try wal.appendPut(.kosync_progress, "book1", 0, 11, 1000, "p=1");
    try wal.appendPut(.kosync_progress, "book1", 0, 12, 2000, "p=2");
    try wal.appendPut(.kosync_progress, "book1", 0, 13, 3000, "p=3");
    try wal.appendPut(.bookmark, "book1", 5, 14, 4000, "ch2");
    try wal.appendTombstone(.bookmark, "book1", 5, 15, 5000);
    try wal.appendPut(.highlight, "book2", 9, 16, 6000, "favorite quote");

    // Compact while retaining tombstones so remote peer learns of bookmark deletion.
    var scratch: [2048]u8 = undefined;
    const c1 = try wal.compact(true, &scratch);
    try std.testing.expect(c1.reclaimed_bytes > 0);
    try std.testing.expectEqual(@as(usize, 2), c1.kept_puts);
    try std.testing.expectEqual(@as(usize, 1), c1.kept_tombstones);
    try std.testing.expectEqual(@as(u64, 16), c1.preserved_lamport_floor);

    var table: [16]LiveRecord = undefined;
    const n1 = try wal.materialize(&table);
    try std.testing.expectEqual(@as(usize, 3), n1);
    try std.testing.expectEqualStrings("p=3", table[0].payloadSlice());
    try std.testing.expectEqual(RecordOp.tombstone, table[1].op);
    try std.testing.expectEqualStrings("favorite quote", table[2].payloadSlice());

    // Now purge tombstones + delete remaining keys -> Lamport floor MUST remain >= 18!
    try wal.appendTombstone(.kosync_progress, "book1", 0, 17, 7000);
    try wal.appendTombstone(.highlight, "book2", 9, 18, 8000);
    const c2 = try wal.compact(false, &scratch);
    try std.testing.expectEqual(@as(usize, 0), c2.kept_puts);
    try std.testing.expectEqual(@as(usize, 0), c2.kept_tombstones);
    try std.testing.expectEqual(@as(u64, 18), c2.preserved_lamport_floor);

    // After full purge, recovering from bytes MUST still reject Lamport 17!
    const recov = try Wal.recover(wal.bytes());
    var restored = recov.journal;
    try std.testing.expectEqual(@as(u64, 18), restored.high_water_lamport);
    try std.testing.expectError(
        error.StaleLamport,
        restored.appendPut(.kosync_progress, "book1", 0, 17, 9000, "regressed"),
    );
    try restored.appendPut(.kosync_progress, "book1", 0, 19, 9000, "monotonic");
}

test "SyncJournal adversarial torn-write recovery preserves all prior committed records" {
    const Wal = SyncJournal(1024, 8);
    var wal = Wal.init(1);

    try wal.appendPut(.kosync_progress, "docA", 0, 2, 100, "p=10");
    try wal.appendPut(.user_note, "docA", 42, 3, 200, "critical note");
    const committed_len = wal.len;
    try wal.appendPut(.kosync_progress, "docB", 0, 4, 300, "p=99_unflushed");
    const full_len = wal.len;

    // Scenario 1: Power loss truncated half of the 3rd record mid-write.
    const half_len = committed_len + (full_len - committed_len) / 2;
    const r_trunc = try Wal.recover(wal.storage[0..half_len]);
    try std.testing.expect(r_trunc.stats.recovered_from_torn_write);
    try std.testing.expectEqual(@as(u32, 2), r_trunc.stats.valid_records);
    try std.testing.expectEqual(@as(u64, 3), r_trunc.stats.high_water_lamport);
    try std.testing.expectEqual(committed_len, r_trunc.journal.len);

    var table: [8]LiveRecord = undefined;
    const n = try r_trunc.journal.materialize(&table);
    try std.testing.expectEqual(@as(usize, 2), n);
    try std.testing.expectEqualStrings("critical note", table[1].payloadSlice());

    // Scenario 2: Power loss flipped bits in the 3rd record payload (bad CRC-32).
    var flipped: [1024]u8 = undefined;
    @memcpy(flipped[0..full_len], wal.storage[0..full_len]);
    flipped[full_len - 6] ^= 0x55;
    const r_crc = try Wal.recover(flipped[0..full_len]);
    try std.testing.expect(r_crc.stats.recovered_from_torn_write);
    try std.testing.expectEqual(@as(u32, 2), r_crc.stats.valid_records);
    try std.testing.expectEqual(full_len - committed_len, r_crc.stats.torn_tail_bytes);

    // Scenario 3: Flash erased trailing 0xFF garbage bytes after valid tail.
    var ff_tail: [1024]u8 = @splat(0xFF);
    @memcpy(ff_tail[0..committed_len], wal.storage[0..committed_len]);
    const r_ff = try Wal.recover(ff_tail[0 .. committed_len + 64]);
    try std.testing.expect(r_ff.stats.recovered_from_torn_write);
    try std.testing.expectEqual(@as(u32, 2), r_ff.stats.valid_records);
    try std.testing.expectEqual(@as(usize, 64), r_ff.stats.torn_tail_bytes);
}

test "SyncJournal recover after compaction preserves out-of-order overwritten keys and Lamport floor" {
    const Wal = SyncJournal(2048, 16);
    var wal = Wal.init(10);
    try wal.appendPut(.kosync_progress, "bookA", 0, 11, 100, "p=1");
    try wal.appendPut(.highlight, "bookB", 1, 15, 200, "keep_me");
    try wal.appendPut(.kosync_progress, "bookA", 0, 20, 300, "p=9");
    try wal.appendTombstone(.bookmark, "bookC", 2, 25, 400);
    var scratch: [2048]u8 = undefined;
    const c = try wal.compact(false, &scratch);
    try std.testing.expectEqual(@as(usize, 2), c.kept_puts);
    try std.testing.expectEqual(@as(u64, 25), c.preserved_lamport_floor);
    const rec = try Wal.recover(wal.bytes());
    try std.testing.expect(!rec.stats.recovered_from_torn_write);
    try std.testing.expectEqual(@as(u32, 2), rec.stats.valid_records);
    try std.testing.expectEqual(@as(u64, 25), rec.stats.high_water_lamport);
    var table: [16]LiveRecord = undefined;
    const n = try rec.journal.materialize(&table);
    try std.testing.expectEqual(@as(usize, 2), n);
    try std.testing.expectEqualStrings("keep_me", table[0].payloadSlice());
    try std.testing.expectEqualStrings("p=9", table[1].payloadSlice());
}

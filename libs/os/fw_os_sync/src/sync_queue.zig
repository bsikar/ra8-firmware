//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap CRC-32 persistent offline mutation queue (KOSync progress deltas,
//! bookmark/highlight/note updates, and reading-stats snapshots) with key
//! coalescing, capped exponential retry backoff, and bounded ring eviction that
//! protects unsynced user annotations.

const std = @import("std");

pub const Error = error{
    KeyTooLong,
    PayloadTooLong,
    ProtectedQueueFull,
    BufferTooSmall,
    BadMagic,
    UnsupportedVersion,
    Truncated,
    CrcMismatch,
    CapacityExceeded,
    InvalidEntry,
};

pub const max_doc_key_len: usize = 32;
pub const max_payload_len: usize = 96;

pub const persist_magic: u32 = 0x5153_5746; // "FWSQ" LE
pub const persist_version: u16 = 1;
pub const header_wire_size: usize = 28;
pub const entry_wire_size: usize = 176;
pub const crc_wire_size: usize = 4;

pub const MutationKind = enum(u8) {
    kosync_progress = 0,
    stats_snapshot = 1,
    bookmark = 2,
    highlight = 3,
    user_note = 4,

    pub fn fromByte(raw: u8) ?MutationKind {
        return switch (raw) {
            0 => .kosync_progress,
            1 => .stats_snapshot,
            2 => .bookmark,
            3 => .highlight,
            4 => .user_note,
            else => null,
        };
    }

    /// Unsynced user annotations are never evicted by bounded ring pressure.
    pub fn isProtected(self: MutationKind) bool {
        return switch (self) {
            .bookmark, .highlight, .user_note => true,
            .kosync_progress, .stats_snapshot => false,
        };
    }

    /// Eviction victim rank among non-protected entries (higher = evicted first).
    pub fn evictionPriority(self: MutationKind) u8 {
        return switch (self) {
            .stats_snapshot => 2,
            .kosync_progress => 1,
            .bookmark, .highlight, .user_note => 0,
        };
    }

    /// Sync dispatch priority (higher = sent earlier when ready).
    pub fn dispatchPriority(self: MutationKind) u8 {
        return switch (self) {
            .user_note, .highlight, .bookmark => 3,
            .kosync_progress => 2,
            .stats_snapshot => 1,
        };
    }
};

/// Single offline mutation record stored inline without heap allocation.
pub const Mutation = struct {
    kind: MutationKind = .kosync_progress,
    doc_key: [max_doc_key_len]u8 = @splat(0),
    doc_key_len: u8 = 0,
    item_id: u32 = 0,
    lamport_ts: u64 = 0,
    updated_ms: u64 = 0,
    payload: [max_payload_len]u8 = @splat(0),
    payload_len: u8 = 0,

    pub fn init(
        kind: MutationKind,
        doc_key: []const u8,
        item_id: u32,
        lamport_ts: u64,
        updated_ms: u64,
        payload: []const u8,
    ) Error!Mutation {
        if (doc_key.len == 0 or doc_key.len > max_doc_key_len) return error.KeyTooLong;
        if (payload.len > max_payload_len) return error.PayloadTooLong;
        var out = Mutation{
            .kind = kind,
            .doc_key_len = @intCast(doc_key.len),
            .item_id = item_id,
            .lamport_ts = lamport_ts,
            .updated_ms = updated_ms,
            .payload_len = @intCast(payload.len),
        };
        @memcpy(out.doc_key[0..doc_key.len], doc_key);
        @memcpy(out.payload[0..payload.len], payload);
        return out;
    }

    pub fn docKeySlice(self: *const Mutation) []const u8 {
        return self.doc_key[0..self.doc_key_len];
    }

    pub fn payloadSlice(self: *const Mutation) []const u8 {
        return self.payload[0..self.payload_len];
    }

    pub fn sameCoalesceKey(self: *const Mutation, other: *const Mutation) bool {
        if (self.kind != other.kind) return false;
        if (self.item_id != other.item_id) return false;
        if (self.doc_key_len != other.doc_key_len) return false;
        return std.mem.eql(u8, self.docKeySlice(), other.docKeySlice());
    }
};

pub const QueueEntry = struct {
    active: bool = false,
    seq: u64 = 0,
    mutation: Mutation = .{},
    attempts: u8 = 0,
    next_retry_ms: u64 = 0,
    last_error_code: u16 = 0,
};

pub const BackoffConfig = struct {
    base_ms: u64 = 5_000,
    max_ms: u64 = 300_000,
    max_attempts: u8 = 8,

    /// Capped exponential retry backoff: `min(base_ms * 2^(attempts-1), max_ms)`.
    pub fn delayForAttempt(self: BackoffConfig, attempts: u8) u64 {
        if (attempts == 0) return 0;
        const shift: u6 = @intCast(@min(attempts - 1, 30));
        const mult = @as(u64, 1) << shift;
        const prod = std.math.mul(u64, self.base_ms, mult) catch return self.max_ms;
        return @min(prod, self.max_ms);
    }
};

pub const EnqueueOutcome = struct {
    seq: u64,
    coalesced: bool,
    evicted_seq: ?u64,
};

pub const RetryOutcome = struct {
    found: bool,
    attempts: u8,
    next_retry_ms: u64,
    exhausted: bool,
    dropped: bool,
};

/// Bounded, zero-heap persistent offline sync queue with key coalescing and
/// protected-annotation eviction semantics.
pub fn SyncQueue(comptime capacity: usize) type {
    if (capacity == 0 or capacity > 256) {
        @compileError("SyncQueue capacity must be in 1..256");
    }
    return struct {
        const Self = @This();

        entries: [capacity]QueueEntry = @splat(.{}),
        backoff: BackoffConfig = .{},
        next_seq: u64 = 1,
        coalesced_count: u64 = 0,
        evicted_count: u32 = 0,
        synced_count: u64 = 0,

        pub const max_serialized_bytes: usize =
            header_wire_size + capacity * entry_wire_size + crc_wire_size;

        pub fn init(backoff: BackoffConfig) Self {
            return .{ .backoff = backoff };
        }

        pub fn count(self: *const Self) usize {
            var n: usize = 0;
            for (&self.entries) |*e| {
                if (e.active) n += 1;
            }
            return n;
        }

        pub fn protectedCount(self: *const Self) usize {
            var n: usize = 0;
            for (&self.entries) |*e| {
                if (e.active and e.mutation.kind.isProtected()) n += 1;
            }
            return n;
        }

        pub fn clear(self: *Self) void {
            self.entries = @splat(.{});
        }

        /// Enqueues `m`, coalescing into an existing entry with identical
        /// `(kind, doc_key, item_id)` or evicting the oldest non-protected
        /// entry when full. Returns `error.ProtectedQueueFull` if every slot
        /// holds an unsynced protected user annotation.
        pub fn enqueue(self: *Self, m: Mutation) Error!EnqueueOutcome {
            if (m.doc_key_len == 0 or m.doc_key_len > max_doc_key_len) return error.KeyTooLong;
            if (m.payload_len > max_payload_len) return error.PayloadTooLong;

            // 1. Key coalescing: collapse repeated updates for the same key.
            for (&self.entries) |*e| {
                if (e.active and e.mutation.sameCoalesceKey(&m)) {
                    const merged_lamport = @max(e.mutation.lamport_ts, m.lamport_ts);
                    e.mutation = m;
                    e.mutation.lamport_ts = merged_lamport;
                    e.attempts = 0;
                    e.next_retry_ms = 0;
                    e.last_error_code = 0;
                    self.coalesced_count +|= 1;
                    return .{
                        .seq = e.seq,
                        .coalesced = true,
                        .evicted_seq = null,
                    };
                }
            }

            // 2. Find a free slot.
            for (&self.entries) |*e| {
                if (!e.active) {
                    const seq = self.next_seq;
                    self.next_seq +|= 1;
                    e.* = .{
                        .active = true,
                        .seq = seq,
                        .mutation = m,
                        .attempts = 0,
                        .next_retry_ms = 0,
                        .last_error_code = 0,
                    };
                    return .{
                        .seq = seq,
                        .coalesced = false,
                        .evicted_seq = null,
                    };
                }
            }

            // 3. Queue full: evict highest evictionPriority (oldest seq tie-break),
            //    strictly protecting unsynced bookmarks/highlights/notes.
            var victim_idx: ?usize = null;
            var best_prio: u8 = 0;
            var oldest_seq: u64 = std.math.maxInt(u64);

            for (&self.entries, 0..) |*e, idx| {
                if (!e.active or e.mutation.kind.isProtected()) continue;
                const prio = e.mutation.kind.evictionPriority();
                if (victim_idx == null or prio > best_prio or (prio == best_prio and e.seq < oldest_seq)) {
                    victim_idx = idx;
                    best_prio = prio;
                    oldest_seq = e.seq;
                }
            }

            const idx = victim_idx orelse return error.ProtectedQueueFull;
            const evicted_seq = self.entries[idx].seq;
            const seq = self.next_seq;
            self.next_seq +|= 1;
            self.evicted_count +|= 1;
            self.entries[idx] = .{
                .active = true,
                .seq = seq,
                .mutation = m,
                .attempts = 0,
                .next_retry_ms = 0,
                .last_error_code = 0,
            };
            return .{
                .seq = seq,
                .coalesced = false,
                .evicted_seq = evicted_seq,
            };
        }

        pub fn findBySeq(self: *const Self, seq: u64) ?*const QueueEntry {
            for (&self.entries) |*e| {
                if (e.active and e.seq == seq) return e;
            }
            return null;
        }

        /// Returns the highest-priority ready entry (`next_retry_ms <= now_ms`).
        pub fn peekReady(self: *const Self, now_ms: u64) ?*const QueueEntry {
            var best: ?*const QueueEntry = null;
            for (&self.entries) |*e| {
                if (!e.active or e.next_retry_ms > now_ms) continue;
                if (best == null) {
                    best = e;
                    continue;
                }
                const cur_prio = e.mutation.kind.dispatchPriority();
                const best_prio = best.?.mutation.kind.dispatchPriority();
                if (cur_prio > best_prio or (cur_prio == best_prio and e.seq < best.?.seq)) {
                    best = e;
                }
            }
            return best;
        }

        /// Collects up to `out_seqs.len` ready entry sequence IDs in priority/FIFO order.
        pub fn collectReadyBatch(self: *const Self, now_ms: u64, out_seqs: []u64) usize {
            var chosen: [capacity]bool = @splat(false);
            var n: usize = 0;
            while (n < out_seqs.len) {
                var best_idx: ?usize = null;
                for (&self.entries, 0..) |*e, idx| {
                    if (!e.active or chosen[idx] or e.next_retry_ms > now_ms) continue;
                    if (best_idx == null) {
                        best_idx = idx;
                        continue;
                    }
                    const b = &self.entries[best_idx.?];
                    const cur_prio = e.mutation.kind.dispatchPriority();
                    const b_prio = b.mutation.kind.dispatchPriority();
                    if (cur_prio > b_prio or (cur_prio == b_prio and e.seq < b.seq)) {
                        best_idx = idx;
                    }
                }
                const picked = best_idx orelse break;
                chosen[picked] = true;
                out_seqs[n] = self.entries[picked].seq;
                n += 1;
            }
            return n;
        }

        pub fn ackSuccess(self: *Self, seq: u64) bool {
            for (&self.entries) |*e| {
                if (e.active and e.seq == seq) {
                    e.* = .{};
                    self.synced_count +|= 1;
                    return true;
                }
            }
            return false;
        }

        /// Records a failed sync attempt with exponential retry backoff.
        /// Protected user annotations are parked at max backoff rather than dropped
        /// when `max_attempts` is reached; non-protected telemetry/progress entries
        /// are dropped once retries exhaust.
        pub fn recordFailure(self: *Self, seq: u64, now_ms: u64, error_code: u16) RetryOutcome {
            for (&self.entries) |*e| {
                if (!e.active or e.seq != seq) continue;
                e.attempts = e.attempts +| 1;
                e.last_error_code = error_code;
                const exhausted = e.attempts >= self.backoff.max_attempts;
                if (exhausted and !e.mutation.kind.isProtected()) {
                    const att = e.attempts;
                    e.* = .{};
                    return .{
                        .found = true,
                        .attempts = att,
                        .next_retry_ms = 0,
                        .exhausted = true,
                        .dropped = true,
                    };
                }
                const delay = if (exhausted) self.backoff.max_ms else self.backoff.delayForAttempt(e.attempts);
                e.next_retry_ms = now_ms +| delay;
                return .{
                    .found = true,
                    .attempts = e.attempts,
                    .next_retry_ms = e.next_retry_ms,
                    .exhausted = exhausted,
                    .dropped = false,
                };
            }
            return .{
                .found = false,
                .attempts = 0,
                .next_retry_ms = 0,
                .exhausted = false,
                .dropped = false,
            };
        }

        /// Serializes all active queue entries into a CRC-32 protected LE frame.
        pub fn serialize(self: *const Self, out: []u8) Error![]const u8 {
            const active_n = self.count();
            const total = header_wire_size + active_n * entry_wire_size + crc_wire_size;
            if (out.len < total) return error.BufferTooSmall;

            std.mem.writeInt(u32, out[0..4], persist_magic, .little);
            std.mem.writeInt(u16, out[4..6], persist_version, .little);
            std.mem.writeInt(u16, out[6..8], @intCast(active_n), .little);
            std.mem.writeInt(u64, out[8..16], self.next_seq, .little);
            std.mem.writeInt(u64, out[16..24], self.coalesced_count, .little);
            std.mem.writeInt(u32, out[24..28], self.evicted_count, .little);

            var pos: usize = header_wire_size;
            for (&self.entries) |*e| {
                if (!e.active) continue;
                var rec = out[pos .. pos + entry_wire_size];
                @memset(rec, 0);
                std.mem.writeInt(u64, rec[0..8], e.seq, .little);
                std.mem.writeInt(u64, rec[8..16], e.mutation.lamport_ts, .little);
                std.mem.writeInt(u64, rec[16..24], e.mutation.updated_ms, .little);
                std.mem.writeInt(u64, rec[24..32], e.next_retry_ms, .little);
                std.mem.writeInt(u32, rec[32..36], e.mutation.item_id, .little);
                std.mem.writeInt(u16, rec[36..38], e.last_error_code, .little);
                rec[38] = @backingInt(e.mutation.kind);
                rec[39] = e.attempts;
                rec[40] = e.mutation.doc_key_len;
                rec[41] = e.mutation.payload_len;
                // bytes 42..48 reserved zero
                @memcpy(rec[48 .. 48 + max_doc_key_len], &e.mutation.doc_key);
                @memcpy(rec[80 .. 80 + max_payload_len], &e.mutation.payload);
                pos += entry_wire_size;
            }

            const crc = std.hash.Crc32.hash(out[0..pos]);
            std.mem.writeInt(u32, out[pos..][0..4], crc, .little);
            return out[0 .. pos + 4];
        }

        /// Deserializes a CRC-32 protected frame back into a `SyncQueue`.
        pub fn deserialize(data: []const u8, backoff: BackoffConfig) Error!Self {
            if (data.len < header_wire_size + crc_wire_size) return error.Truncated;
            const magic = std.mem.readInt(u32, data[0..4], .little);
            if (magic != persist_magic) return error.BadMagic;
            const version = std.mem.readInt(u16, data[4..6], .little);
            if (version != persist_version) return error.UnsupportedVersion;
            const active_n: usize = std.mem.readInt(u16, data[6..8], .little);
            if (active_n > capacity) return error.CapacityExceeded;

            const expected_len = header_wire_size + active_n * entry_wire_size + crc_wire_size;
            if (data.len != expected_len) return error.Truncated;

            const payload_end = expected_len - crc_wire_size;
            const stored_crc = std.mem.readInt(u32, data[payload_end..][0..4], .little);
            const calc_crc = std.hash.Crc32.hash(data[0..payload_end]);
            if (stored_crc != calc_crc) return error.CrcMismatch;

            var q = Self.init(backoff);
            q.next_seq = std.mem.readInt(u64, data[8..16], .little);
            q.coalesced_count = std.mem.readInt(u64, data[16..24], .little);
            q.evicted_count = std.mem.readInt(u32, data[24..28], .little);

            var pos: usize = header_wire_size;
            for (0..active_n) |i| {
                const rec = data[pos .. pos + entry_wire_size];
                const kind = MutationKind.fromByte(rec[38]) orelse return error.InvalidEntry;
                const dk_len = rec[40];
                const pl_len = rec[41];
                if (dk_len == 0 or dk_len > max_doc_key_len or pl_len > max_payload_len) {
                    return error.InvalidEntry;
                }
                const entry_seq = std.mem.readInt(u64, rec[0..8], .little);
                if (entry_seq == 0) return error.InvalidEntry;
                for (q.entries[0..i]) |prev| {
                    if (prev.seq == entry_seq) return error.InvalidEntry;
                }
                var entry = QueueEntry{
                    .active = true,
                    .seq = entry_seq,
                    .attempts = rec[39],
                    .next_retry_ms = std.mem.readInt(u64, rec[24..32], .little),
                    .last_error_code = std.mem.readInt(u16, rec[36..38], .little),
                    .mutation = .{
                        .kind = kind,
                        .lamport_ts = std.mem.readInt(u64, rec[8..16], .little),
                        .updated_ms = std.mem.readInt(u64, rec[16..24], .little),
                        .item_id = std.mem.readInt(u32, rec[32..36], .little),
                        .doc_key_len = dk_len,
                        .payload_len = pl_len,
                    },
                };
                @memcpy(&entry.mutation.doc_key, rec[48 .. 48 + max_doc_key_len]);
                @memcpy(&entry.mutation.payload, rec[80 .. 80 + max_payload_len]);
                q.entries[i] = entry;
                if (q.next_seq <= entry_seq) q.next_seq = entry_seq +| 1;
                pos += entry_wire_size;
            }
            return q;
        }
    };
}

pub const DefaultSyncQueue = SyncQueue(32);

test "SyncQueue coalesces 50 offline page turns into 1 KOSync delta" {
    var q = SyncQueue(8).init(.{});
    var first_seq: u64 = 0;

    var turn: u32 = 1;
    while (turn <= 50) : (turn += 1) {
        var pl_buf: [16]u8 = undefined;
        const pl = std.fmt.bufPrint(&pl_buf, "page={d}", .{turn}) catch unreachable;
        const m = try Mutation.init(.kosync_progress, "book-dune-md5", 0, turn, turn * 1000, pl);
        const out = try q.enqueue(m);
        if (turn == 1) {
            first_seq = out.seq;
            try std.testing.expect(!out.coalesced);
        } else {
            try std.testing.expect(out.coalesced);
            try std.testing.expectEqual(first_seq, out.seq);
        }
    }

    try std.testing.expectEqual(@as(usize, 1), q.count());
    try std.testing.expectEqual(@as(u64, 49), q.coalesced_count);
    const ready = q.peekReady(60_000).?;
    try std.testing.expectEqualStrings("page=50", ready.mutation.payloadSlice());
    try std.testing.expectEqual(@as(u64, 50), ready.mutation.lamport_ts);
}

test "SyncQueue ring eviction protects unsynced user notes and highlights" {
    var q = SyncQueue(3).init(.{});

    // Slot 0: protected user note, Slot 1: stats snapshot, Slot 2: kosync progress.
    const note = try Mutation.init(.user_note, "book-a", 101, 1, 100, "important margin note");
    const stats = try Mutation.init(.stats_snapshot, "book-a", 0, 2, 200, "mins=42");
    const prog = try Mutation.init(.kosync_progress, "book-b", 0, 3, 300, "page=12");

    const r_note = try q.enqueue(note);
    const r_stats = try q.enqueue(stats);
    _ = try q.enqueue(prog);
    try std.testing.expectEqual(@as(usize, 3), q.count());

    // Enqueue a highlight -> must evict stats_snapshot first, never user_note.
    const hl = try Mutation.init(.highlight, "book-a", 102, 4, 400, "quote");
    const r_hl = try q.enqueue(hl);
    try std.testing.expectEqual(r_stats.seq, r_hl.evicted_seq.?);
    try std.testing.expect(q.findBySeq(r_note.seq) != null);
    try std.testing.expect(q.findBySeq(r_stats.seq) == null);

    // Enqueue a bookmark -> must evict kosync_progress next.
    const bm = try Mutation.init(.bookmark, "book-c", 103, 5, 500, "ch7");
    const r_bm = try q.enqueue(bm);
    try std.testing.expect(r_bm.evicted_seq != null);
    try std.testing.expectEqual(@as(usize, 3), q.protectedCount());

    // Now all 3 slots hold protected annotations -> further non-coalescing insert MUST fail.
    const extra = try Mutation.init(.kosync_progress, "book-d", 0, 6, 600, "page=1");
    try std.testing.expectError(error.ProtectedQueueFull, q.enqueue(extra));
    try std.testing.expect(q.findBySeq(r_note.seq) != null);
}

test "SyncQueue exponential retry backoff and CRC-32 persistence round-trip" {
    var q = SyncQueue(4).init(.{
        .base_ms = 2_000,
        .max_ms = 20_000,
        .max_attempts = 3,
    });

    const note = try Mutation.init(.user_note, "book-z", 7, 10, 1_000, "keep forever");
    const prog = try Mutation.init(.kosync_progress, "book-z", 0, 11, 1_100, "page=9");
    const rn = try q.enqueue(note);
    const rp = try q.enqueue(prog);

    // Protected user note dispatches before kosync_progress.
    try std.testing.expectEqual(rn.seq, q.peekReady(1_200).?.seq);

    // Exponential backoff: 2s -> 4s -> exhausted (note kept parked, prog dropped).
    const f1 = q.recordFailure(rn.seq, 10_000, 503);
    try std.testing.expectEqual(@as(u64, 12_000), f1.next_retry_ms);
    try std.testing.expect(!f1.exhausted and !f1.dropped);

    const f2 = q.recordFailure(rn.seq, 12_000, 503);
    try std.testing.expectEqual(@as(u64, 16_000), f2.next_retry_ms);
    const f3 = q.recordFailure(rn.seq, 16_000, 503);
    try std.testing.expect(f3.exhausted and !f3.dropped);
    try std.testing.expectEqual(@as(u64, 36_000), f3.next_retry_ms);

    // Non-protected progress drops on 3rd failure.
    _ = q.recordFailure(rp.seq, 10_000, 500);
    _ = q.recordFailure(rp.seq, 12_000, 500);
    const fp3 = q.recordFailure(rp.seq, 16_000, 500);
    try std.testing.expect(fp3.exhausted and fp3.dropped);
    try std.testing.expectEqual(@as(usize, 1), q.count());

    // CRC-32 serialize -> deserialize round-trip + tamper detection.
    var wire: [SyncQueue(4).max_serialized_bytes]u8 = undefined;
    const framed = try q.serialize(&wire);
    const restored = try SyncQueue(4).deserialize(framed, q.backoff);
    try std.testing.expectEqual(@as(usize, 1), restored.count());
    const entry = restored.findBySeq(rn.seq).?;
    try std.testing.expectEqualStrings("keep forever", entry.mutation.payloadSlice());
    try std.testing.expectEqual(@as(u8, 3), entry.attempts);

    // Flip one bit -> CRC mismatch detected.
    var corrupted: [SyncQueue(4).max_serialized_bytes]u8 = undefined;
    @memcpy(corrupted[0..framed.len], framed);
    corrupted[header_wire_size + 50] ^= 0x04;
    try std.testing.expectError(error.CrcMismatch, SyncQueue(4).deserialize(corrupted[0..framed.len], q.backoff));
}

test "SyncQueue deserialize rejects zero or duplicate seq and repairs stale next_seq" {
    const Q = SyncQueue(4);
    var q = Q.init(.{});
    _ = try q.enqueue(try Mutation.init(.bookmark, "doc1", 1, 1, 10, "b1"));
    _ = try q.enqueue(try Mutation.init(.highlight, "doc2", 2, 2, 20, "h2"));
    var buf: [Q.max_serialized_bytes]u8 = undefined;
    const raw = try q.serialize(&buf);
    const end = raw.len - crc_wire_size;
    var stale: [Q.max_serialized_bytes]u8 = undefined;
    @memcpy(stale[0..raw.len], raw);
    std.mem.writeInt(u64, stale[8..16], 1, .little);
    std.mem.writeInt(u32, stale[end..][0..4], std.hash.Crc32.hash(stale[0..end]), .little);
    var restored = try Q.deserialize(stale[0..raw.len], .{});
    const out = try restored.enqueue(try Mutation.init(.user_note, "doc3", 3, 3, 30, "n3"));
    try std.testing.expectEqual(@as(u64, 3), out.seq);
    var dup: [Q.max_serialized_bytes]u8 = undefined;
    @memcpy(dup[0..raw.len], raw);
    std.mem.writeInt(u64, dup[header_wire_size + entry_wire_size ..][0..8], 1, .little);
    std.mem.writeInt(u32, dup[end..][0..4], std.hash.Crc32.hash(dup[0..end]), .little);
    try std.testing.expectError(error.InvalidEntry, Q.deserialize(dup[0..raw.len], .{}));
}

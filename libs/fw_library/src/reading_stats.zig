//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Reading statistics tracker (RA8FW-1784):
//! - Per-book and global pages/minute (EWMA + session average) with idle-time clamping
//! - Time-to-finish chapter and time-to-finish book estimators
//! - Bounded daily reading log with streak calculation and date-range aggregation
//! - Dual-slot atomic CRC-32 flash persistence (pure freestanding zero-heap Zig)

const std = @import("std");
const storage_mod = @import("storage.zig");

pub const Storage = storage_mod.Storage;
pub const StorageError = storage_mod.StorageError;

pub const STATS_MAGIC = [4]u8{ 'F', 'W', 'R', 'D' };
pub const STATS_VERSION: u16 = 1;
pub const STATS_COMMIT_MARKER: u32 = 0x57A7_5EED;

pub const MAX_TRACKED_BOOKS: usize = 32;
pub const MAX_DAILY_LOG_DAYS: usize = 90;

/// Default maximum dwell time counted for a single page turn (5 minutes).
/// Prevents idle screen-on pauses from skewing pages/minute speed.
pub const DEFAULT_MAX_PAGE_DWELL_S: u32 = 300;
/// Minimum plausible dwell time for a real page turn (2 seconds).
pub const DEFAULT_MIN_PAGE_DWELL_S: u32 = 2;

pub const StatsError = StorageError || error{
    BufferTooSmall,
    CorruptStats,
    NoActiveSession,
    InvalidTimestamp,
    StorageTooSmall,
};

pub const BookReadingStats = struct {
    book_id: u32 = 0,
    active: bool = false,
    total_pages_read: u32 = 0,
    total_seconds_read: u32 = 0,
    sessions_count: u32 = 0,
    /// Exponentially weighted moving average speed in hundredths of pages/min
    /// (e.g. 150 == 1.50 pages/min). Zero means no speed samples yet.
    ewma_ppm_x100: u32 = 0,
    last_read_at_s: u64 = 0,

    pub fn averagePpmX100(self: BookReadingStats) u32 {
        if (self.total_seconds_read == 0 or self.total_pages_read == 0) return 0;
        const num: u64 = @as(u64, self.total_pages_read) * 6000;
        return @intCast(@min(num / self.total_seconds_read, std.math.maxInt(u32)));
    }
};

pub const DailyLogEntry = struct {
    /// UTC day number (`unix_timestamp_s / 86400`).
    day_index: u32 = 0,
    seconds_read: u32 = 0,
    pages_read: u32 = 0,
    sessions_count: u16 = 0,
    active: bool = false,
    last_book_id: u32 = 0,
};

pub const ActiveSession = struct {
    active: bool = false,
    book_id: u32 = 0,
    start_ts_s: u64 = 0,
    last_event_ts_s: u64 = 0,
    pages_turned: u32 = 0,
    elapsed_s: u32 = 0,
};

pub const SessionSummary = struct {
    book_id: u32,
    pages_read: u32,
    seconds_read: u32,
    session_ppm_x100: u32,
};

pub const ReadingStats = struct {
    generation: u64 = 0,
    total_pages_read: u64 = 0,
    total_seconds_read: u64 = 0,
    global_ewma_ppm_x100: u32 = 0,
    max_page_dwell_s: u32 = DEFAULT_MAX_PAGE_DWELL_S,
    min_page_dwell_s: u32 = DEFAULT_MIN_PAGE_DWELL_S,
    session: ActiveSession = .{},
    books: [MAX_TRACKED_BOOKS]BookReadingStats = @splat(.{}),
    daily_log: [MAX_DAILY_LOG_DAYS]DailyLogEntry = @splat(.{}),

    pub fn init() ReadingStats {
        return .{};
    }

    /// Starts a reading session for `book_id` at `timestamp_s`.
    /// If another session is already active, closes it first cleanly.
    pub fn startSession(self: *ReadingStats, book_id: u32, timestamp_s: u64) void {
        if (self.session.active) {
            _ = self.endSession(if (timestamp_s >= self.session.last_event_ts_s)
                timestamp_s
            else
                self.session.last_event_ts_s) catch {};
        }
        self.session = .{
            .active = true,
            .book_id = book_id,
            .start_ts_s = timestamp_s,
            .last_event_ts_s = timestamp_s,
            .pages_turned = 0,
            .elapsed_s = 0,
        };
        const day: u32 = @intCast(timestamp_s / 86400);
        const daily = self.getOrAllocDaily(day);
        daily.sessions_count +|= 1;
        daily.last_book_id = book_id;
        const b = self.getOrAllocBook(book_id);
        b.sessions_count +|= 1;
        b.last_read_at_s = timestamp_s;
    }

    /// Records `pages_delta` page turns at `timestamp_s`, clamping idle dwell
    /// intervals to `max_page_dwell_s` and updating EWMA pages/min + daily log.
    pub fn recordPageTurn(
        self: *ReadingStats,
        pages_delta: u32,
        timestamp_s: u64,
    ) StatsError!void {
        if (!self.session.active) return error.NoActiveSession;
        if (timestamp_s < self.session.last_event_ts_s) return error.InvalidTimestamp;
        if (pages_delta == 0) return;

        const raw_dt_u64 = timestamp_s - self.session.last_event_ts_s;
        const max_dwell: u64 = @as(u64, self.max_page_dwell_s) * @max(pages_delta, 1);
        const clamped_dt: u32 = @intCast(@min(raw_dt_u64, max_dwell));
        self.session.last_event_ts_s = timestamp_s;
        self.session.pages_turned +|= pages_delta;
        self.session.elapsed_s +|= clamped_dt;

        self.total_pages_read +|= pages_delta;
        self.total_seconds_read +|= clamped_dt;

        // Instantaneous pages/min (x100) only updated for plausible dwell times
        // (ignores rapid skimming < min_page_dwell_s per page).
        const min_dwell: u32 = self.min_page_dwell_s *| pages_delta;
        const sample_ppm: ?u32 = if (clamped_dt >= min_dwell and clamped_dt > 0) blk: {
            const ppm = (@as(u64, pages_delta) * 6000) / clamped_dt;
            break :blk @intCast(@min(ppm, 60000));
        } else null;

        const b = self.getOrAllocBook(self.session.book_id);
        b.total_pages_read +|= pages_delta;
        b.total_seconds_read +|= clamped_dt;
        b.last_read_at_s = timestamp_s;

        if (sample_ppm) |ppm| {
            b.ewma_ppm_x100 = updateEwma(b.ewma_ppm_x100, ppm);
            self.global_ewma_ppm_x100 = updateEwma(self.global_ewma_ppm_x100, ppm);
        }

        const day: u32 = @intCast(timestamp_s / 86400);
        const daily = self.getOrAllocDaily(day);
        daily.pages_read +|= pages_delta;
        daily.seconds_read +|= clamped_dt;
        daily.last_book_id = self.session.book_id;
    }

    /// Ends the active reading session, folding any trailing dwell time.
    pub fn endSession(self: *ReadingStats, timestamp_s: u64) StatsError!SessionSummary {
        if (!self.session.active) return error.NoActiveSession;
        if (timestamp_s < self.session.last_event_ts_s) return error.InvalidTimestamp;

        const raw_tail = timestamp_s - self.session.last_event_ts_s;
        const tail_s: u32 = @intCast(@min(raw_tail, self.max_page_dwell_s));
        if (tail_s > 0) {
            self.session.elapsed_s +|= tail_s;
            self.total_seconds_read +|= tail_s;
            const b = self.getOrAllocBook(self.session.book_id);
            b.total_seconds_read +|= tail_s;
            b.last_read_at_s = timestamp_s;
            const day: u32 = @intCast(timestamp_s / 86400);
            const daily = self.getOrAllocDaily(day);
            daily.seconds_read +|= tail_s;
        }

        const ppm_x100: u32 = if (self.session.elapsed_s > 0 and self.session.pages_turned > 0)
            @intCast(@min((@as(u64, self.session.pages_turned) * 6000) / self.session.elapsed_s, std.math.maxInt(u32)))
        else
            0;

        const summary = SessionSummary{
            .book_id = self.session.book_id,
            .pages_read = self.session.pages_turned,
            .seconds_read = self.session.elapsed_s,
            .session_ppm_x100 = ppm_x100,
        };
        self.session = .{};
        return summary;
    }

    /// Returns effective reading speed in hundredths of pages/min for `book_id`,
    /// falling back to global EWMA speed if the book has no speed history yet.
    pub fn effectivePagesPerMinX100(self: *const ReadingStats, book_id: u32) u32 {
        if (self.getBookStats(book_id)) |b| {
            if (b.ewma_ppm_x100 > 0) return b.ewma_ppm_x100;
            const avg = b.averagePpmX100();
            if (avg > 0) return avg;
        }
        return self.global_ewma_ppm_x100;
    }

    /// Estimates remaining reading time in seconds for `remaining_pages` in a
    /// chapter of `book_id`. Returns `null` if no reading speed is established.
    pub fn estimateTimeToFinishChapterSeconds(
        self: *const ReadingStats,
        book_id: u32,
        remaining_pages_in_chapter: u32,
    ) ?u32 {
        return self.estimateSeconds(book_id, remaining_pages_in_chapter);
    }

    /// Estimates remaining reading time in seconds for `remaining_pages` in the
    /// entire book `book_id`. Returns `null` if no reading speed is established.
    pub fn estimateTimeToFinishBookSeconds(
        self: *const ReadingStats,
        book_id: u32,
        remaining_pages_in_book: u32,
    ) ?u32 {
        return self.estimateSeconds(book_id, remaining_pages_in_book);
    }

    fn estimateSeconds(self: *const ReadingStats, book_id: u32, remaining_pages: u32) ?u32 {
        if (remaining_pages == 0) return 0;
        const ppm_x100 = self.effectivePagesPerMinX100(book_id);
        if (ppm_x100 == 0) return null;
        // seconds = remaining_pages / (ppm_x100 / 100 / 60) = remaining_pages * 6000 / ppm_x100
        const secs = (@as(u64, remaining_pages) * 6000 + ppm_x100 / 2) / ppm_x100;
        return @intCast(@min(secs, std.math.maxInt(u32)));
    }

    pub fn getBookStats(self: *const ReadingStats, book_id: u32) ?BookReadingStats {
        for (self.books) |b| {
            if (b.active and b.book_id == book_id) return b;
        }
        return null;
    }

    pub fn getDailyEntry(self: *const ReadingStats, day_index: u32) ?DailyLogEntry {
        for (self.daily_log) |d| {
            if (d.active and d.day_index == day_index) return d;
        }
        return null;
    }

    /// Counts consecutive reading days ending on `today_day_index` (or yesterday
    /// if today has not yet reached `min_seconds_per_day`).
    pub fn currentStreakDays(
        self: *const ReadingStats,
        today_day_index: u32,
        min_seconds_per_day: u32,
    ) u32 {
        var day = today_day_index;
        if (!self.dayMeetsGoal(day, min_seconds_per_day)) {
            if (day == 0) return 0;
            day -= 1;
            if (!self.dayMeetsGoal(day, min_seconds_per_day)) return 0;
        }
        var streak: u32 = 0;
        while (self.dayMeetsGoal(day, min_seconds_per_day)) {
            streak += 1;
            if (day == 0) break;
            day -= 1;
        }
        return streak;
    }

    pub fn totalSecondsInRange(self: *const ReadingStats, start_day: u32, end_day_inclusive: u32) u64 {
        var total: u64 = 0;
        for (self.daily_log) |d| {
            if (d.active and d.day_index >= start_day and d.day_index <= end_day_inclusive) {
                total += d.seconds_read;
            }
        }
        return total;
    }

    pub fn totalPagesInRange(self: *const ReadingStats, start_day: u32, end_day_inclusive: u32) u64 {
        var total: u64 = 0;
        for (self.daily_log) |d| {
            if (d.active and d.day_index >= start_day and d.day_index <= end_day_inclusive) {
                total += d.pages_read;
            }
        }
        return total;
    }

    // --- Serialization & atomic dual-slot flash persistence ---

    pub const SERIALIZED_BYTES: usize = 48 + MAX_TRACKED_BOOKS * 32 + MAX_DAILY_LOG_DAYS * 20;

    pub fn serialize(self: *const ReadingStats, out: []u8) StatsError!usize {
        if (out.len < SERIALIZED_BYTES) return error.BufferTooSmall;
        @memset(out[0..SERIALIZED_BYTES], 0);

        @memcpy(out[0..4], &STATS_MAGIC);
        storage_mod.writeU16(out[4..6], STATS_VERSION);
        storage_mod.writeU16(out[6..8], 0);
        storage_mod.writeU64(out[8..16], self.generation);
        storage_mod.writeU64(out[16..24], self.total_pages_read);
        storage_mod.writeU64(out[24..32], self.total_seconds_read);
        storage_mod.writeU32(out[32..36], self.global_ewma_ppm_x100);
        storage_mod.writeU16(out[36..38], @intCast(@min(self.max_page_dwell_s, std.math.maxInt(u16))));
        storage_mod.writeU16(out[38..40], @intCast(@min(self.min_page_dwell_s, std.math.maxInt(u16))));
        // 40..44 = crc32, 44..48 = commit marker

        var off: usize = 48;
        for (self.books) |b| {
            storage_mod.writeU32(out[off .. off + 4], b.book_id);
            out[off + 4] = if (b.active) 1 else 0;
            storage_mod.writeU32(out[off + 8 .. off + 12], b.total_pages_read);
            storage_mod.writeU32(out[off + 12 .. off + 16], b.total_seconds_read);
            storage_mod.writeU32(out[off + 16 .. off + 20], b.sessions_count);
            storage_mod.writeU32(out[off + 20 .. off + 24], b.ewma_ppm_x100);
            storage_mod.writeU64(out[off + 24 .. off + 32], b.last_read_at_s);
            off += 32;
        }
        for (self.daily_log) |d| {
            storage_mod.writeU32(out[off .. off + 4], d.day_index);
            storage_mod.writeU32(out[off + 4 .. off + 8], d.seconds_read);
            storage_mod.writeU32(out[off + 8 .. off + 12], d.pages_read);
            storage_mod.writeU16(out[off + 12 .. off + 14], d.sessions_count);
            out[off + 14] = if (d.active) 1 else 0;
            storage_mod.writeU32(out[off + 16 .. off + 20], d.last_book_id);
            off += 20;
        }

        storage_mod.writeU32(out[44..48], STATS_COMMIT_MARKER);
        const checksum = storage_mod.crc32(out[0..SERIALIZED_BYTES]);
        storage_mod.writeU32(out[40..44], checksum);
        return SERIALIZED_BYTES;
    }

    pub fn deserialize(in: []const u8) StatsError!ReadingStats {
        if (in.len < SERIALIZED_BYTES) return error.CorruptStats;
        if (!std.mem.eql(u8, in[0..4], &STATS_MAGIC)) return error.CorruptStats;
        if (storage_mod.readU16(in[4..6]) != STATS_VERSION) return error.CorruptStats;
        if (storage_mod.readU32(in[44..48]) != STATS_COMMIT_MARKER) return error.CorruptStats;

        const stored_crc = storage_mod.readU32(in[40..44]);
        var crc = storage_mod.Crc32{};
        crc.update(in[0..40]);
        const zeros = [4]u8{ 0, 0, 0, 0 };
        crc.update(&zeros);
        crc.update(in[44..SERIALIZED_BYTES]);
        if (crc.final() != stored_crc) return error.CorruptStats;

        var s = ReadingStats{
            .generation = storage_mod.readU64(in[8..16]),
            .total_pages_read = storage_mod.readU64(in[16..24]),
            .total_seconds_read = storage_mod.readU64(in[24..32]),
            .global_ewma_ppm_x100 = storage_mod.readU32(in[32..36]),
            .max_page_dwell_s = storage_mod.readU16(in[36..38]),
            .min_page_dwell_s = storage_mod.readU16(in[38..40]),
        };
        if (s.max_page_dwell_s == 0) s.max_page_dwell_s = DEFAULT_MAX_PAGE_DWELL_S;

        var off: usize = 48;
        for (&s.books) |*b| {
            b.* = .{
                .book_id = storage_mod.readU32(in[off .. off + 4]),
                .active = in[off + 4] != 0,
                .total_pages_read = storage_mod.readU32(in[off + 8 .. off + 12]),
                .total_seconds_read = storage_mod.readU32(in[off + 12 .. off + 16]),
                .sessions_count = storage_mod.readU32(in[off + 16 .. off + 20]),
                .ewma_ppm_x100 = storage_mod.readU32(in[off + 20 .. off + 24]),
                .last_read_at_s = storage_mod.readU64(in[off + 24 .. off + 32]),
            };
            off += 32;
        }
        for (&s.daily_log) |*d| {
            d.* = .{
                .day_index = storage_mod.readU32(in[off .. off + 4]),
                .seconds_read = storage_mod.readU32(in[off + 4 .. off + 8]),
                .pages_read = storage_mod.readU32(in[off + 8 .. off + 12]),
                .sessions_count = storage_mod.readU16(in[off + 12 .. off + 14]),
                .active = in[off + 14] != 0,
                .last_book_id = storage_mod.readU32(in[off + 16 .. off + 20]),
            };
            off += 20;
        }
        return s;
    }

    /// Saves atomically to dual ping-pong slots in `storage`.
    pub fn saveToStorage(self: *ReadingStats, storage: Storage) StatsError!void {
        const slot_size = computeSlotSize(storage) orelse return error.StorageTooSmall;
        const next_gen = self.generation + 1;
        const next_slot: u64 = next_gen & 1;
        const slot_offset = next_slot * slot_size;

        var copy = self.*;
        copy.generation = next_gen;

        var buf: [SERIALIZED_BYTES]u8 = undefined;
        _ = try copy.serialize(&buf);

        try storage.erase(slot_offset, slot_size);
        try storage.writeAll(slot_offset, &buf);
        try storage.sync();
        self.generation = next_gen;
    }

    /// Loads the highest CRC-valid generation from dual ping-pong slots.
    pub fn loadFromStorage(storage: Storage) StatsError!ReadingStats {
        const slot_size = computeSlotSize(storage) orelse return error.StorageTooSmall;
        var buf: [SERIALIZED_BYTES]u8 = undefined;

        var best: ?ReadingStats = null;
        for ([_]u64{ 0, 1 }) |slot| {
            if (storage.readExact(slot * slot_size, &buf)) |_| {
                if (deserialize(&buf)) |parsed| {
                    if (best == null or parsed.generation > best.?.generation) {
                        best = parsed;
                    }
                } else |_| {}
            } else |_| {}
        }
        return best orelse error.CorruptStats;
    }

    // --- Internal helpers ---

    fn dayMeetsGoal(self: *const ReadingStats, day_index: u32, min_seconds: u32) bool {
        if (self.getDailyEntry(day_index)) |d| {
            return d.seconds_read >= min_seconds;
        }
        return false;
    }

    fn getOrAllocBook(self: *ReadingStats, book_id: u32) *BookReadingStats {
        for (&self.books) |*b| {
            if (b.active and b.book_id == book_id) return b;
        }
        var lru_idx: usize = 0;
        var lru_ts: u64 = std.math.maxInt(u64);
        for (&self.books, 0..) |*b, i| {
            if (!b.active) {
                b.* = .{ .book_id = book_id, .active = true };
                return b;
            }
            if (b.last_read_at_s < lru_ts) {
                lru_ts = b.last_read_at_s;
                lru_idx = i;
            }
        }
        self.books[lru_idx] = .{ .book_id = book_id, .active = true };
        return &self.books[lru_idx];
    }

    fn getOrAllocDaily(self: *ReadingStats, day_index: u32) *DailyLogEntry {
        for (&self.daily_log) |*d| {
            if (d.active and d.day_index == day_index) return d;
        }
        var oldest_idx: usize = 0;
        var oldest_day: u32 = std.math.maxInt(u32);
        for (&self.daily_log, 0..) |*d, i| {
            if (!d.active) {
                d.* = .{ .day_index = day_index, .active = true };
                return d;
            }
            if (d.day_index < oldest_day) {
                oldest_day = d.day_index;
                oldest_idx = i;
            }
        }
        self.daily_log[oldest_idx] = .{ .day_index = day_index, .active = true };
        return &self.daily_log[oldest_idx];
    }
};

fn updateEwma(current: u32, sample: u32) u32 {
    if (current == 0) return sample;
    // alpha = 0.25 -> (3 * current + sample + 2) / 4
    return @intCast((@as(u64, current) * 3 + sample + 2) / 4);
}

fn computeSlotSize(storage: Storage) ?u64 {
    const cap = storage.capacity();
    const blk = @max(@as(u64, storage.eraseBlockSize()), 64);
    const half = (cap / 2) - ((cap / 2) % blk);
    if (half < ReadingStats.SERIALIZED_BYTES) return null;
    return half;
}

test "reading stats computes EWMA pages/min, time-to-finish, daily log, and streaks" {
    var stats = ReadingStats.init();
    const day0: u64 = 20_000 * 86400; // deterministic UTC day 20000

    // Day 0: read 10 pages in 300s (2.00 pages/min -> 200 x100)
    stats.startSession(42, day0 + 3600);
    var t = day0 + 3600;
    for (0..10) |_| {
        t += 30;
        try stats.recordPageTurn(1, t);
    }
    const s0 = try stats.endSession(t);
    try std.testing.expectEqual(@as(u32, 10), s0.pages_read);
    try std.testing.expectEqual(@as(u32, 300), s0.seconds_read);
    try std.testing.expectEqual(@as(u32, 200), s0.session_ppm_x100);
    try std.testing.expectEqual(@as(u32, 200), stats.effectivePagesPerMinX100(42));

    // Remaining 20 pages in chapter at 2.00 pages/min = 600s (10 min).
    try std.testing.expectEqual(@as(?u32, 600), stats.estimateTimeToFinishChapterSeconds(42, 20));
    // Remaining 120 pages in book at 2.00 pages/min = 3600s (60 min).
    try std.testing.expectEqual(@as(?u32, 3600), stats.estimateTimeToFinishBookSeconds(42, 120));

    // Day 1: read 5 pages -> 2-day streak.
    stats.startSession(42, day0 + 86400 + 100);
    try stats.recordPageTurn(5, day0 + 86400 + 250);
    _ = try stats.endSession(day0 + 86400 + 250);
    try std.testing.expectEqual(@as(u32, 2), stats.currentStreakDays(20_001, 60));

    // Persist to flash & reload.
    var flash: [16 * 1024]u8 = undefined;
    var slice_store = storage_mod.SliceStorage.initErased(&flash, 4096);
    try stats.saveToStorage(slice_store.storage());
    const loaded = try ReadingStats.loadFromStorage(slice_store.storage());
    try std.testing.expectEqual(@as(u64, 15), loaded.total_pages_read);
    try std.testing.expectEqual(@as(u32, 2), loaded.currentStreakDays(20_001, 60));
}

test "inline reading_stats updateEwma and computeSlotSize boundaries" {
    try std.testing.expectEqual(@as(u32, 180), updateEwma(0, 180));
    try std.testing.expectEqual(@as(u32, 190), updateEwma(200, 160));
    try std.testing.expectEqual(@as(u32, 200), updateEwma(200, 200));

    var tiny_buf: [128]u8 = @splat(0xFF);
    var tiny = storage_mod.SliceStorage.initErased(&tiny_buf, 64);
    try std.testing.expect(computeSlotSize(tiny.storage()) == null);
}

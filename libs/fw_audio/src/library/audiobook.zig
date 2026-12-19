//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Audiobook engine (`RA8FW-1701`): chapter progress tracker (including MP4
//! `chpl` chapter parsing), persistent CRC-32 bookmark store, smooth-fade
//! sleep timer, and a zero-heap pitch-preserving WSOLA time-scaler.

const std = @import("std");
const metadata = @import("metadata.zig");
const FixedStr = metadata.FixedStr;

pub const AudiobookError = error{
    TooManyChapters,
    TooManyBookmarks,
    MalformedChapters,
    CorruptedBookmarks,
    BufferTooSmall,
    InvalidSampleRate,
    InvalidChannels,
    InvalidSpeed,
};

pub const Chapter = struct {
    title: FixedStr(64) = .{},
    start_ms: u32 = 0,
    end_ms: u32 = 0,
};

pub const ChapterProgress = struct {
    chapter_index: u16,
    chapter_count: u16,
    elapsed_in_chapter_ms: u32,
    remaining_in_chapter_ms: u32,
    chapter_duration_ms: u32,
    /// Hundredths of a percent (`0..10000`).
    chapter_percent_x100: u16,
    /// Hundredths of a percent (`0..10000`).
    book_percent_x100: u16,
};

/// Zero-heap ordered chapter list with progress queries and M4B `chpl` parser.
pub fn ChapterList(comptime max_chapters: usize) type {
    comptime {
        std.debug.assert(max_chapters > 0 and max_chapters <= std.math.maxInt(u16));
    }
    return struct {
        const Self = @This();
        pub const capacity: usize = max_chapters;

        chapters: [max_chapters]Chapter = @splat(.{}),
        count: u16 = 0,

        pub fn reset(self: *Self) void {
            self.count = 0;
        }

        pub fn slice(self: *const Self) []const Chapter {
            return self.chapters[0..self.count];
        }

        pub fn addChapter(self: *Self, title: []const u8, start_ms: u32, end_ms: u32) AudiobookError!void {
            if (self.count >= max_chapters) return error.TooManyChapters;
            self.chapters[self.count] = .{
                .title = FixedStr(64).fromSlice(title),
                .start_ms = start_ms,
                .end_ms = end_ms,
            };
            self.count += 1;
        }

        /// Sorts chapters by `start_ms` and derives each `end_ms` from the next chapter.
        pub fn finalizeEndTimes(self: *Self, total_book_ms: u32) void {
            // Insertion sort by start_ms (zero recursion, zero heap).
            var i: usize = 1;
            while (i < self.count) : (i += 1) {
                const key = self.chapters[i];
                var j = i;
                while (j > 0 and self.chapters[j - 1].start_ms > key.start_ms) : (j -= 1) {
                    self.chapters[j] = self.chapters[j - 1];
                }
                self.chapters[j] = key;
            }
            for (0..self.count) |idx| {
                const next_start = if (idx + 1 < self.count) self.chapters[idx + 1].start_ms else total_book_ms;
                if (self.chapters[idx].end_ms <= self.chapters[idx].start_ms) {
                    self.chapters[idx].end_ms = @max(next_start, self.chapters[idx].start_ms);
                }
            }
        }

        /// Parses a Nero MP4/M4B `chpl` atom body (after the 8-byte box header).
        pub fn parseMp4Chpl(self: *Self, body: []const u8, total_book_ms: u32) AudiobookError!void {
            if (body.len < 9) return error.MalformedChapters;
            const version = body[0];
            // v1 has 4-byte flags + 4-byte reserved + 1-byte count; v0 has 4-byte flags + 1-byte count.
            var pos: usize = if (version == 1) 8 else 4;
            if (pos >= body.len) return error.MalformedChapters;
            const entry_count: usize = body[pos];
            pos += 1;

            self.reset();
            var i: usize = 0;
            while (i < entry_count) : (i += 1) {
                if (pos + 9 > body.len) return error.MalformedChapters;
                // Timestamps are in 100-nanosecond units (10,000 ticks per millisecond).
                const ticks_100ns = std.mem.readInt(u64, body[pos .. pos + 8][0..8], .big);
                pos += 8;
                const title_len: usize = body[pos];
                pos += 1;
                if (pos + title_len > body.len) return error.MalformedChapters;
                const start_ms: u32 = @intCast(@min(ticks_100ns / 10_000, std.math.maxInt(u32)));
                try self.addChapter(body[pos .. pos + title_len], start_ms, 0);
                pos += title_len;
            }
            self.finalizeEndTimes(total_book_ms);
        }

        pub fn chapterAt(self: *const Self, position_ms: u32) ?u16 {
            if (self.count == 0) return null;
            var lo: usize = 0;
            var hi: usize = self.count;
            while (lo + 1 < hi) {
                const mid = lo + (hi - lo) / 2;
                if (self.chapters[mid].start_ms <= position_ms) {
                    lo = mid;
                } else {
                    hi = mid;
                }
            }
            return @intCast(lo);
        }

        pub fn progressAt(self: *const Self, position_ms: u32, total_book_ms: u32) ?ChapterProgress {
            const idx = self.chapterAt(position_ms) orelse return null;
            const ch = &self.chapters[idx];
            const dur = if (ch.end_ms > ch.start_ms) ch.end_ms - ch.start_ms else 0;
            const clamped_pos = @max(position_ms, ch.start_ms);
            const elapsed = @min(clamped_pos - ch.start_ms, dur);
            const remaining = dur - elapsed;

            return .{
                .chapter_index = idx,
                .chapter_count = self.count,
                .elapsed_in_chapter_ms = elapsed,
                .remaining_in_chapter_ms = remaining,
                .chapter_duration_ms = dur,
                .chapter_percent_x100 = ratioX10000(elapsed, dur),
                .book_percent_x100 = ratioX10000(@min(position_ms, total_book_ms), total_book_ms),
            };
        }

        pub fn nextChapterStart(self: *const Self, position_ms: u32) ?u32 {
            const idx = self.chapterAt(position_ms) orelse return null;
            if (idx + 1 >= self.count) return null;
            return self.chapters[idx + 1].start_ms;
        }

        pub fn prevChapterStart(self: *const Self, position_ms: u32, restart_threshold_ms: u32) ?u32 {
            const idx = self.chapterAt(position_ms) orelse return null;
            const ch = &self.chapters[idx];
            if (position_ms > ch.start_ms + restart_threshold_ms or idx == 0) {
                return ch.start_ms;
            }
            return self.chapters[idx - 1].start_ms;
        }
    };
}

pub const Bookmark = struct {
    book_id: u64 = 0,
    position_ms: u32 = 0,
    chapter_index: u16 = 0,
    speed_milli: u16 = 1000,
    created_sec: u32 = 0,
    is_auto_resume: bool = false,
    label: FixedStr(48) = .{},
};

const bmk_magic = "RA8BMK01";
const bmk_header_bytes: usize = 16;
const bmk_record_bytes: usize = 72;

/// Fixed-capacity audiobook bookmark & auto-resume store with CRC-32 serialization.
pub fn BookmarkStore(comptime max_bookmarks: usize) type {
    comptime {
        std.debug.assert(max_bookmarks > 0 and max_bookmarks <= std.math.maxInt(u16));
    }
    return struct {
        const Self = @This();
        pub const capacity: usize = max_bookmarks;

        entries: [max_bookmarks]Bookmark = @splat(.{}),
        occupied: [max_bookmarks]bool = @splat(false),
        count: u16 = 0,

        pub fn reset(self: *Self) void {
            @memset(&self.occupied, false);
            self.count = 0;
        }

        /// Sets or updates the per-book automatic resume point.
        pub fn setAutoResume(
            self: *Self,
            book_id: u64,
            position_ms: u32,
            chapter_index: u16,
            speed_milli: u16,
            now_sec: u32,
        ) AudiobookError!void {
            for (0..max_bookmarks) |i| {
                if (self.occupied[i] and self.entries[i].book_id == book_id and self.entries[i].is_auto_resume) {
                    self.entries[i].position_ms = position_ms;
                    self.entries[i].chapter_index = chapter_index;
                    self.entries[i].speed_milli = speed_milli;
                    self.entries[i].created_sec = now_sec;
                    return;
                }
            }
            return self.insert(.{
                .book_id = book_id,
                .position_ms = position_ms,
                .chapter_index = chapter_index,
                .speed_milli = speed_milli,
                .created_sec = now_sec,
                .is_auto_resume = true,
                .label = FixedStr(48).fromSlice("Auto Resume"),
            });
        }

        pub fn getAutoResume(self: *const Self, book_id: u64) ?*const Bookmark {
            for (0..max_bookmarks) |i| {
                if (self.occupied[i] and self.entries[i].book_id == book_id and self.entries[i].is_auto_resume) {
                    return &self.entries[i];
                }
            }
            return null;
        }

        pub fn addBookmark(
            self: *Self,
            book_id: u64,
            position_ms: u32,
            chapter_index: u16,
            speed_milli: u16,
            now_sec: u32,
            label: []const u8,
        ) AudiobookError!void {
            return self.insert(.{
                .book_id = book_id,
                .position_ms = position_ms,
                .chapter_index = chapter_index,
                .speed_milli = speed_milli,
                .created_sec = now_sec,
                .is_auto_resume = false,
                .label = FixedStr(48).fromSlice(label),
            });
        }

        pub fn deleteBookmark(self: *Self, book_id: u64, position_ms: u32) bool {
            for (0..max_bookmarks) |i| {
                if (self.occupied[i] and self.entries[i].book_id == book_id and
                    !self.entries[i].is_auto_resume and self.entries[i].position_ms == position_ms)
                {
                    self.occupied[i] = false;
                    self.count -= 1;
                    return true;
                }
            }
            return false;
        }

        pub fn listForBook(self: *const Self, book_id: u64, out_slots: []u16) usize {
            var n: usize = 0;
            for (0..max_bookmarks) |i| {
                if (self.occupied[i] and self.entries[i].book_id == book_id) {
                    if (n < out_slots.len) {
                        out_slots[n] = @intCast(i);
                        n += 1;
                    }
                }
            }
            return n;
        }

        pub fn serialize(self: *const Self, out: []u8) AudiobookError!usize {
            const needed = bmk_header_bytes + @as(usize, self.count) * bmk_record_bytes + 4;
            if (out.len < needed) return error.BufferTooSmall;

            @memcpy(out[0..8], bmk_magic);
            std.mem.writeInt(u16, out[8..10], 1, .little);
            std.mem.writeInt(u16, out[10..12], self.count, .little);
            std.mem.writeInt(u32, out[12..16], 0, .little);

            var pos: usize = bmk_header_bytes;
            for (0..max_bookmarks) |i| {
                if (!self.occupied[i]) continue;
                const b = &self.entries[i];
                @memset(out[pos .. pos + bmk_record_bytes], 0);
                std.mem.writeInt(u64, out[pos .. pos + 8][0..8], b.book_id, .little);
                std.mem.writeInt(u32, out[pos + 8 .. pos + 12][0..4], b.position_ms, .little);
                std.mem.writeInt(u16, out[pos + 12 .. pos + 14][0..2], b.chapter_index, .little);
                std.mem.writeInt(u16, out[pos + 14 .. pos + 16][0..2], b.speed_milli, .little);
                std.mem.writeInt(u32, out[pos + 16 .. pos + 20][0..4], b.created_sec, .little);
                out[pos + 20] = if (b.is_auto_resume) 1 else 0;
                const lbl = b.label.slice();
                out[pos + 21] = @intCast(lbl.len);
                @memcpy(out[pos + 24 .. pos + 24 + lbl.len], lbl);
                pos += bmk_record_bytes;
            }
            const crc = std.hash.Crc32.hash(out[0..pos]);
            std.mem.writeInt(u32, out[pos .. pos + 4][0..4], crc, .little);
            return pos + 4;
        }

        pub fn deserialize(self: *Self, data: []const u8) AudiobookError!void {
            if (data.len < bmk_header_bytes + 4) return error.CorruptedBookmarks;
            if (!std.mem.eql(u8, data[0..8], bmk_magic)) return error.CorruptedBookmarks;
            if (std.mem.readInt(u16, data[8..10], .little) != 1) return error.CorruptedBookmarks;
            const count = std.mem.readInt(u16, data[10..12], .little);
            if (count > max_bookmarks) return error.CorruptedBookmarks;

            const expected = bmk_header_bytes + @as(usize, count) * bmk_record_bytes + 4;
            if (data.len < expected) return error.CorruptedBookmarks;
            const body_len = expected - 4;
            const stored_crc = std.mem.readInt(u32, data[body_len .. body_len + 4][0..4], .little);
            if (std.hash.Crc32.hash(data[0..body_len]) != stored_crc) return error.CorruptedBookmarks;

            self.reset();
            var pos: usize = bmk_header_bytes;
            for (0..count) |i| {
                const lbl_len: usize = @min(data[pos + 21], 48);
                self.entries[i] = .{
                    .book_id = std.mem.readInt(u64, data[pos .. pos + 8][0..8], .little),
                    .position_ms = std.mem.readInt(u32, data[pos + 8 .. pos + 12][0..4], .little),
                    .chapter_index = std.mem.readInt(u16, data[pos + 12 .. pos + 14][0..2], .little),
                    .speed_milli = std.mem.readInt(u16, data[pos + 14 .. pos + 16][0..2], .little),
                    .created_sec = std.mem.readInt(u32, data[pos + 16 .. pos + 20][0..4], .little),
                    .is_auto_resume = data[pos + 20] != 0,
                    .label = FixedStr(48).fromSlice(data[pos + 24 .. pos + 24 + lbl_len]),
                };
                self.occupied[i] = true;
                pos += bmk_record_bytes;
            }
            self.count = count;
        }

        fn insert(self: *Self, bmk: Bookmark) AudiobookError!void {
            for (0..max_bookmarks) |i| {
                if (!self.occupied[i]) {
                    self.entries[i] = bmk;
                    self.occupied[i] = true;
                    self.count += 1;
                    return;
                }
            }
            return error.TooManyBookmarks;
        }
    };
}

pub const SleepMode = enum(u8) {
    off = 0,
    countdown = 1,
    end_of_chapter = 2,
};

pub const SleepAction = enum(u8) {
    inactive = 0,
    running = 1,
    fading = 2,
    pause_now = 3,
};

/// Audiobook sleep timer with countdown, end-of-chapter trigger, smooth fade,
/// snooze extension, and smart rewind on resume.
pub const SleepTimer = struct {
    mode: SleepMode = .off,
    remaining_ms: u32 = 0,
    fade_duration_ms: u32 = 10_000,
    rewind_on_resume_ms: u32 = 15_000,
    gain_q15: u16 = 32768,

    pub fn armCountdown(self: *SleepTimer, duration_ms: u32, fade_ms: u32, rewind_ms: u32) void {
        self.mode = .countdown;
        self.remaining_ms = duration_ms;
        self.fade_duration_ms = fade_ms;
        self.rewind_on_resume_ms = rewind_ms;
        self.gain_q15 = 32768;
    }

    pub fn armEndOfChapter(self: *SleepTimer, rewind_ms: u32) void {
        self.mode = .end_of_chapter;
        self.remaining_ms = 0;
        self.rewind_on_resume_ms = rewind_ms;
        self.gain_q15 = 32768;
    }

    pub fn cancel(self: *SleepTimer) void {
        self.mode = .off;
        self.remaining_ms = 0;
        self.gain_q15 = 32768;
    }

    pub fn extend(self: *SleepTimer, extra_ms: u32) void {
        if (self.mode == .countdown) {
            self.remaining_ms = self.remaining_ms +| extra_ms;
            if (self.remaining_ms > self.fade_duration_ms) self.gain_q15 = 32768;
        }
    }

    pub fn tick(self: *SleepTimer, elapsed_ms: u32, chapter_changed: bool) SleepAction {
        switch (self.mode) {
            .off => return .inactive,
            .end_of_chapter => {
                if (chapter_changed) {
                    self.mode = .off;
                    self.gain_q15 = 0;
                    return .pause_now;
                }
                self.gain_q15 = 32768;
                return .running;
            },
            .countdown => {
                if (elapsed_ms >= self.remaining_ms) {
                    self.remaining_ms = 0;
                    self.gain_q15 = 0;
                    self.mode = .off;
                    return .pause_now;
                }
                self.remaining_ms -= elapsed_ms;
                if (self.fade_duration_ms > 0 and self.remaining_ms <= self.fade_duration_ms) {
                    self.gain_q15 = @intCast((@as(u64, self.remaining_ms) * 32768) / self.fade_duration_ms);
                    return .fading;
                }
                self.gain_q15 = 32768;
                return .running;
            },
        }
    }

    /// Applies the current Q15 fade gain in place to interleaved `i16` PCM.
    pub fn applyGainInPlace(self: *const SleepTimer, pcm: []i16) void {
        if (self.gain_q15 >= 32768) return;
        const g: i32 = self.gain_q15;
        for (pcm) |*s| {
            const scaled = (@as(i32, s.*) * g + 16384) >> 15;
            s.* = @intCast(std.math.clamp(scaled, std.math.minInt(i16), std.math.maxInt(i16)));
        }
    }

    /// Rewinds the saved pause timestamp slightly so listeners regain context.
    pub fn computeResumePosition(self: *const SleepTimer, paused_pos_ms: u32) u32 {
        return paused_pos_ms -| self.rewind_on_resume_ms;
    }
};

/// Zero-heap pitch-preserving WSOLA (Waveform Similarity Overlap-Add)
/// time-scaler supporting 0.50x to 3.00x mono/stereo `i16` PCM.
pub const WsolaScaler = struct {
    pub const max_channels: usize = 2;
    pub const max_window_frames: usize = 1024;
    pub const max_hop_frames: usize = max_window_frames / 2;
    pub const max_in_frames: usize = 4096;
    pub const min_speed_milli: u16 = 500;
    pub const max_speed_milli: u16 = 3000;

    sample_rate_hz: u32 = 16_000,
    channels: u8 = 1,
    speed_milli: u16 = 1000,
    window_frames: usize = 320,
    hop_frames: usize = 160,
    search_delta: usize = 80,

    /// Rising half of a symmetric Hann window (`0..hop_frames`) in Q15 (`0..32768`).
    /// Exact COLA property: `w_fall[n] = 32768 - w_rise[n]`.
    hann_rise_q15: [max_hop_frames]u16 = @splat(0),

    in_buf: [max_in_frames * max_channels]i16 = @splat(0),
    in_frames: usize = 0,
    prev_tail: [max_hop_frames * max_channels]i16 = @splat(0),
    primed: bool = false,
    /// Exact rational numerator (`frame_pos * 1000`) for drift-free stride tracking.
    nominal_num: u64 = 0,

    /// Initializes the scaler in place (avoiding large stack copies on Cortex-M).
    pub fn initInPlace(self: *WsolaScaler, sample_rate_hz: u32, channels: u8) AudiobookError!void {
        if (sample_rate_hz < 8000 or sample_rate_hz > 48_000) return error.InvalidSampleRate;
        if (channels == 0 or channels > max_channels) return error.InvalidChannels;

        // ~20 ms Hann window rounded to an even frame count, clamped to [160, max_window_frames].
        var win: usize = (sample_rate_hz * 20) / 1000;
        win = (win + 1) & ~@as(usize, 1);
        win = std.math.clamp(win, 160, max_window_frames);
        const hop: usize = win / 2;
        const delta: usize = @max(16, hop / 2);

        self.sample_rate_hz = sample_rate_hz;
        self.channels = channels;
        self.speed_milli = 1000;
        self.window_frames = win;
        self.hop_frames = hop;
        self.search_delta = delta;
        self.in_frames = 0;
        self.primed = false;
        self.nominal_num = 0;

        // Precompute exact Q15 rising half-Hann window.
        const win_f: f64 = @floatFromInt(win);
        for (0..hop) |n| {
            const angle = (2.0 * std.math.pi * @as(f64, @floatFromInt(n))) / win_f;
            const w = 0.5 * (1.0 - std.math.cos(angle));
            self.hann_rise_q15[n] = @intFromFloat(@round(w * 32768.0));
        }
    }

    pub fn reset(self: *WsolaScaler) void {
        self.in_frames = 0;
        self.primed = false;
        self.nominal_num = 0;
    }

    pub fn setSpeedMilli(self: *WsolaScaler, speed_milli: u16) AudiobookError!void {
        if (speed_milli < min_speed_milli or speed_milli > max_speed_milli) return error.InvalidSpeed;
        self.speed_milli = speed_milli;
    }

    /// Pushes interleaved `i16` PCM samples; returns number of frames accepted.
    pub fn pushInput(self: *WsolaScaler, interleaved: []const i16) usize {
        const ch: usize = self.channels;
        const avail_frames = max_in_frames - self.in_frames;
        const src_frames = interleaved.len / ch;
        const take = @min(avail_frames, src_frames);
        if (take == 0) return 0;
        @memcpy(
            self.in_buf[self.in_frames * ch .. (self.in_frames + take) * ch],
            interleaved[0 .. take * ch],
        );
        self.in_frames += take;
        return take;
    }

    /// Synthesizes pitch-preserved time-scaled PCM into `out_interleaved`.
    /// Returns number of output frames written.
    pub fn pullOutput(self: *WsolaScaler, out_interleaved: []i16) usize {
        const ch: usize = self.channels;
        const max_out_frames = out_interleaved.len / ch;
        var out_frames: usize = 0;

        while (out_frames + self.hop_frames <= max_out_frames) {
            if (!self.primed) {
                if (self.in_frames < self.window_frames) break;
                // Emit the first hop unmodified and seed prev_tail with its natural continuation.
                @memcpy(
                    out_interleaved[out_frames * ch .. (out_frames + self.hop_frames) * ch],
                    self.in_buf[0 .. self.hop_frames * ch],
                );
                @memcpy(
                    self.prev_tail[0 .. self.hop_frames * ch],
                    self.in_buf[self.hop_frames * ch .. self.window_frames * ch],
                );
                self.primed = true;
                self.nominal_num = @as(u64, self.hop_frames) * @as(u64, self.speed_milli);
                out_frames += self.hop_frames;
                continue;
            }

            const p_nom: usize = @intCast(self.nominal_num / 1000);
            const search_hi = p_nom + self.search_delta;
            if (search_hi + self.window_frames > self.in_frames) break;

            const search_lo: usize = if (p_nom > self.search_delta) p_nom - self.search_delta else 0;
            const p_best = self.findBestOverlap(search_lo, search_hi, p_nom);

            // Constant-overlap-add synthesis: w_fall[n] * prev_tail[n] + w_rise[n] * in[p_best + n].
            const out_base = out_frames * ch;
            for (0..self.hop_frames) |n| {
                const wr: i32 = self.hann_rise_q15[n];
                const wf: i32 = 32768 - wr;
                for (0..ch) |c| {
                    const a: i32 = self.prev_tail[n * ch + c];
                    const b: i32 = self.in_buf[(p_best + n) * ch + c];
                    const mixed = (wf * a + wr * b + 16384) >> 15;
                    out_interleaved[out_base + n * ch + c] = @intCast(
                        std.math.clamp(mixed, std.math.minInt(i16), std.math.maxInt(i16)),
                    );
                }
            }

            // Record the natural continuation of the chosen splice frame for the next hop.
            @memcpy(
                self.prev_tail[0 .. self.hop_frames * ch],
                self.in_buf[(p_best + self.hop_frames) * ch .. (p_best + self.window_frames) * ch],
            );

            self.nominal_num += @as(u64, self.hop_frames) * @as(u64, self.speed_milli);
            out_frames += self.hop_frames;

            // Discard input frames strictly behind the next search window.
            const next_nom: usize = @intCast(self.nominal_num / 1000);
            if (next_nom > self.search_delta) {
                const drop = next_nom - self.search_delta;
                if (drop > 0 and drop <= self.in_frames) {
                    const rem = self.in_frames - drop;
                    std.mem.copyForwards(
                        i16,
                        self.in_buf[0 .. rem * ch],
                        self.in_buf[drop * ch .. self.in_frames * ch],
                    );
                    self.in_frames = rem;
                    self.nominal_num -= @as(u64, drop) * 1000;
                }
            }
        }
        return out_frames;
    }

    fn findBestOverlap(self: *const WsolaScaler, lo: usize, hi: usize, p_nom: usize) usize {
        if (self.speed_milli == 1000) return p_nom;
        const ch: usize = self.channels;
        // Decimation stride of 2 halves correlation cost on MCU with negligible pitch error.
        const stride: usize = 2;
        var best_pos: usize = p_nom;
        var best_score: f64 = -1e30;

        var pos = lo;
        while (pos <= hi) : (pos += 1) {
            var dot: f64 = 0.0;
            var energy: f64 = 1.0; // small floor prevents division by zero in silence
            var n: usize = 0;
            while (n < self.hop_frames) : (n += stride) {
                const ref_val: f64 = if (ch == 1)
                    @floatFromInt(self.prev_tail[n])
                else
                    @as(f64, @floatFromInt(@as(i32, self.prev_tail[n * 2]) + @as(i32, self.prev_tail[n * 2 + 1])));
                const cand_val: f64 = if (ch == 1)
                    @floatFromInt(self.in_buf[pos + n])
                else
                    @as(f64, @floatFromInt(@as(i32, self.in_buf[(pos + n) * 2]) + @as(i32, self.in_buf[(pos + n) * 2 + 1])));
                dot += ref_val * cand_val;
                energy += cand_val * cand_val;
            }
            // Monotonic normalized cross-correlation proxy: sign(dot) * dot^2 / energy.
            const score = (dot * @abs(dot)) / energy;
            if (score > best_score) {
                best_score = score;
                best_pos = pos;
            }
        }
        return best_pos;
    }
};

fn ratioX10000(num: u32, den: u32) u16 {
    if (den == 0) return 0;
    const v = (@as(u64, num) * 10_000) / den;
    return @intCast(@min(v, 10_000));
}

// --- tests ---

const testing = std.testing;

test "ChapterList M4B chpl parsing, progress math, and navigation" {
    // Build Nero v1 chpl atom with 3 chapters (0s, 60s, 180s)
    var chpl: [128]u8 = @splat(0);
    chpl[0] = 1; // version 1
    chpl[8] = 3; // 3 chapters
    var pos: usize = 9;
    const titles = [_][]const u8{ "Prologue", "Chapter 1", "Chapter 2" };
    const starts_ms = [_]u64{ 0, 60_000, 180_000 };
    for (titles, starts_ms) |t, ms| {
        std.mem.writeInt(u64, chpl[pos .. pos + 8][0..8], ms * 10_000, .big);
        pos += 8;
        chpl[pos] = @intCast(t.len);
        pos += 1;
        @memcpy(chpl[pos .. pos + t.len], t);
        pos += t.len;
    }

    var chapters: ChapterList(16) = .{};
    try chapters.parseMp4Chpl(chpl[0..pos], 300_000);
    try testing.expectEqual(@as(u16, 3), chapters.count);
    try testing.expectEqualStrings("Chapter 1", chapters.chapters[1].title.slice());
    try testing.expectEqual(@as(u32, 180_000), chapters.chapters[1].end_ms);

    const prog = chapters.progressAt(120_000, 300_000).?;
    try testing.expectEqual(@as(u16, 1), prog.chapter_index);
    try testing.expectEqual(@as(u32, 60_000), prog.elapsed_in_chapter_ms);
    try testing.expectEqual(@as(u32, 60_000), prog.remaining_in_chapter_ms);
    try testing.expectEqual(@as(u16, 5000), prog.chapter_percent_x100);
    try testing.expectEqual(@as(u16, 4000), prog.book_percent_x100);

    try testing.expectEqual(@as(?u32, 180_000), chapters.nextChapterStart(120_000));
    try testing.expectEqual(@as(?u32, 60_000), chapters.prevChapterStart(120_000, 3000));
    try testing.expectEqual(@as(?u32, 0), chapters.prevChapterStart(61_000, 3000));
}

test "BookmarkStore auto-resume, CRUD, and CRC-32 serialization" {
    var store: BookmarkStore(8) = .{};
    try store.setAutoResume(0xCAFE, 45_000, 1, 1500, 100);
    try store.setAutoResume(0xCAFE, 90_000, 2, 1500, 200);
    try store.addBookmark(0xCAFE, 30_000, 0, 1000, 150, "Favorite quote");
    try testing.expectEqual(@as(u16, 2), store.count);
    try testing.expectEqual(@as(u32, 90_000), store.getAutoResume(0xCAFE).?.position_ms);

    var buf: [512]u8 = undefined;
    const n = try store.serialize(&buf);
    var restored: BookmarkStore(8) = .{};
    try restored.deserialize(buf[0..n]);
    try testing.expectEqual(@as(u16, 2), restored.count);
    try testing.expectEqual(@as(u32, 90_000), restored.getAutoResume(0xCAFE).?.position_ms);
    try testing.expect(restored.deleteBookmark(0xCAFE, 30_000));
    try testing.expectEqual(@as(u16, 1), restored.count);
}

test "SleepTimer countdown fade, snooze, end-of-chapter, and smart rewind" {
    var st: SleepTimer = .{};
    st.armCountdown(30_000, 10_000, 15_000);
    try testing.expectEqual(SleepAction.running, st.tick(15_000, false));
    try testing.expectEqual(@as(u16, 32768), st.gain_q15);

    // 5s remaining inside 10s fade window -> 50% gain (16384 Q15).
    try testing.expectEqual(SleepAction.fading, st.tick(10_000, false));
    try testing.expectEqual(@as(u16, 16384), st.gain_q15);
    var pcm = [_]i16{ 20_000, -20_000 };
    st.applyGainInPlace(&pcm);
    try testing.expectEqual(@as(i16, 10_000), pcm[0]);
    try testing.expectEqual(@as(i16, -10_000), pcm[1]);

    // Snooze restores full gain.
    st.extend(20_000);
    try testing.expectEqual(@as(u16, 32768), st.gain_q15);
    try testing.expectEqual(SleepAction.pause_now, st.tick(30_000, false));
    try testing.expectEqual(@as(u32, 85_000), st.computeResumePosition(100_000));

    // End-of-chapter mode pauses cleanly on chapter transition.
    st.armEndOfChapter(5_000);
    try testing.expectEqual(SleepAction.running, st.tick(1000, false));
    try testing.expectEqual(SleepAction.pause_now, st.tick(1000, true));
}

fn goertzelMag(samples: []const i16, sr: f64, freq_hz: f64) f64 {
    const omega = (2.0 * std.math.pi * freq_hz) / sr;
    const coeff = 2.0 * std.math.cos(omega);
    var s1: f64 = 0.0;
    var s2: f64 = 0.0;
    for (samples) |x| {
        const s0 = @as(f64, @floatFromInt(x)) + coeff * s1 - s2;
        s2 = s1;
        s1 = s0;
    }
    const power = s1 * s1 + s2 * s2 - coeff * s1 * s2;
    return @sqrt(@max(0.0, power)) / @as(f64, @floatFromInt(samples.len));
}

test "WsolaScaler 1.0x bit-exact unity and 1.5x/0.75x pitch-preserving duration scaling" {
    const sr: u32 = 16_000;
    const f0: f64 = 400.0; // Voice-band fundamental frequency
    const in_len: usize = 8000; // 0.5 seconds

    var input: [in_len]i16 = undefined;
    for (0..in_len) |i| {
        const t = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(sr));
        input[i] = @intFromFloat(@round(16000.0 * std.math.sin(2.0 * std.math.pi * f0 * t)));
    }

    var scaler: WsolaScaler = undefined;
    try scaler.initInPlace(sr, 1);

    // 1) 1.0x pass-through should match input sample-for-sample.
    var out1x: [in_len]i16 = @splat(0);
    var pushed: usize = 0;
    var produced: usize = 0;
    while (pushed < in_len) {
        pushed += scaler.pushInput(input[pushed..]);
        produced += scaler.pullOutput(out1x[produced..]);
    }
    try testing.expect(produced >= 7000);
    var max_err: i32 = 0;
    for (0..produced) |i| {
        const e = @as(i32, out1x[i]) - @as(i32, input[i]);
        const ae = if (e < 0) -e else e;
        if (ae > max_err) max_err = ae;
    }
    try testing.expect(max_err <= 1);

    // 2) 1.5x time-compression: output ~in_len / 1.5, fundamental pitch stays at 400 Hz (not 600 Hz!).
    scaler.reset();
    try scaler.setSpeedMilli(1500);
    var out15x: [in_len]i16 = @splat(0);
    pushed = 0;
    produced = 0;
    while (pushed < in_len) {
        pushed += scaler.pushInput(input[pushed..]);
        produced += scaler.pullOutput(out15x[produced..]);
    }
    // Expected ~ (8000 - 400) / 1.5 ≈ 5066 frames.
    try testing.expect(produced >= 4500 and produced <= 5400);
    const mag_f0_15 = goertzelMag(out15x[320..produced], @floatFromInt(sr), f0);
    const mag_shifted_15 = goertzelMag(out15x[320..produced], @floatFromInt(sr), f0 * 1.5);
    try testing.expect(mag_f0_15 > 6000.0);
    try testing.expect(mag_f0_15 > mag_shifted_15 * 20.0);

    // 3) 0.75x time-expansion: output ~in_len / 0.75, fundamental pitch stays at 400 Hz (not 300 Hz!).
    scaler.reset();
    try scaler.setSpeedMilli(750);
    var out075x: [12_000]i16 = @splat(0);
    pushed = 0;
    produced = 0;
    while (pushed < in_len) {
        pushed += scaler.pushInput(input[pushed..]);
        produced += scaler.pullOutput(out075x[produced..]);
    }
    try testing.expect(produced >= 9400 and produced <= 10800);
    const mag_f0_075 = goertzelMag(out075x[320..produced], @floatFromInt(sr), f0);
    const mag_shifted_075 = goertzelMag(out075x[320..produced], @floatFromInt(sr), f0 * 0.75);
    try testing.expect(mag_f0_075 > 6000.0);
    try testing.expect(mag_f0_075 > mag_shifted_075 * 20.0);
}

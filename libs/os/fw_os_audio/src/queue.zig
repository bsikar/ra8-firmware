//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-allocation playback queue, CUE track span support, deterministic
//! Fisher-Yates shuffle, gapless next-track pre-roll lookup, and CRC-32
//! protected audiobook bookmark store for `cpu1` (`AudioDaemon`).

const std = @import("std");
const protocol = @import("protocol.zig");

/// Maximum tracks stored simultaneously in the zero-allocation playback queue.
pub const max_queue_tracks: usize = 64;

/// Maximum audiobook bookmarks retained in RAM/persistent table.
pub const max_bookmarks: usize = 32;

/// Elapsed threshold (ms) above which `prev` restarts the active track unless forced.
pub const prev_restart_threshold_ms: u32 = 3_000;

/// Default spoken-word smart rewind when resuming an audiobook bookmark (ms).
pub const default_resume_rewind_ms: u32 = 2_000;

pub const QueueError = error{
    QueueFull,
    InvalidIndex,
};

pub const BookmarkError = error{
    BufferTooSmall,
    CorruptData,
};

/// Single entry in the playback queue, supporting full files, CUE track spans,
/// gapless encoder delay/padding trim, and audiobook book/chapter metadata.
pub const QueueTrack = struct {
    track_id: u32 = 0,
    book_id: u32 = 0,
    duration_ms: u32 = 0,
    cue_start_ms: u32 = 0,
    cue_end_ms: u32 = 0,
    encoder_delay_samples: u16 = 0,
    encoder_padding_samples: u16 = 0,
    sample_rate_hz: u32 = 44_100,
    bit_depth: u8 = 16,
    channels: u8 = 2,
    codec: protocol.AudioCodec = .flac,
    chapter_index: u16 = 0,
    title_buf: [protocol.max_title_len]u8 = @splat(0),
    title_len: u8 = 0,
    artist_buf: [protocol.max_artist_len]u8 = @splat(0),
    artist_len: u8 = 0,

    pub fn fromWire(wire: protocol.QueueTrackWire) QueueTrack {
        return .{
            .track_id = wire.track_id,
            .book_id = wire.book_id,
            .duration_ms = wire.duration_ms,
            .cue_start_ms = wire.cue_start_ms,
            .cue_end_ms = wire.cue_end_ms,
            .encoder_delay_samples = wire.encoder_delay_samples,
            .encoder_padding_samples = wire.encoder_padding_samples,
            .sample_rate_hz = if (wire.sample_rate_hz == 0) 44_100 else wire.sample_rate_hz,
            .bit_depth = if (wire.bit_depth == 0) 16 else wire.bit_depth,
            .channels = if (wire.channels == 0) 2 else wire.channels,
            .codec = wire.codec,
            .chapter_index = wire.chapter_index,
        };
    }

    pub fn toWire(self: *const QueueTrack) protocol.QueueTrackWire {
        return .{
            .track_id = self.track_id,
            .book_id = self.book_id,
            .duration_ms = self.duration_ms,
            .cue_start_ms = self.cue_start_ms,
            .cue_end_ms = self.cue_end_ms,
            .encoder_delay_samples = self.encoder_delay_samples,
            .encoder_padding_samples = self.encoder_padding_samples,
            .sample_rate_hz = self.sample_rate_hz,
            .bit_depth = self.bit_depth,
            .channels = self.channels,
            .codec = self.codec,
            .chapter_index = @intCast(@min(self.chapter_index, std.math.maxInt(u8))),
        };
    }

    pub fn title(self: *const QueueTrack) []const u8 {
        return self.title_buf[0..@min(@as(usize, self.title_len), self.title_buf.len)];
    }

    pub fn artist(self: *const QueueTrack) []const u8 {
        return self.artist_buf[0..@min(@as(usize, self.artist_len), self.artist_buf.len)];
    }

    pub fn setTitle(self: *QueueTrack, text: []const u8) void {
        const n = @min(text.len, self.title_buf.len);
        @memcpy(self.title_buf[0..n], text[0..n]);
        self.title_len = @intCast(n);
    }

    pub fn setArtist(self: *QueueTrack, text: []const u8) void {
        const n = @min(text.len, self.artist_buf.len);
        @memcpy(self.artist_buf[0..n], text[0..n]);
        self.artist_len = @intCast(n);
    }

    /// True if this entry represents a CUE sheet sub-track span within a parent file.
    pub fn isCueSpan(self: *const QueueTrack) bool {
        return self.cue_end_ms > self.cue_start_ms;
    }

    /// Start offset inside the underlying audio stream (ms).
    pub fn effectiveStartMs(self: *const QueueTrack) u32 {
        return if (self.isCueSpan()) self.cue_start_ms else 0;
    }

    /// End offset inside the underlying audio stream (ms).
    pub fn effectiveEndMs(self: *const QueueTrack) u32 {
        return if (self.isCueSpan()) self.cue_end_ms else self.duration_ms;
    }

    /// Playable duration of the track or CUE span (ms).
    pub fn effectiveDurationMs(self: *const QueueTrack) u32 {
        if (self.isCueSpan()) return self.cue_end_ms - self.cue_start_ms;
        return self.duration_ms;
    }
};

pub const PrevOutcome = enum(u8) {
    empty,
    restarted,
    moved,
};

/// Zero-allocation deterministic playback queue with repeat, shuffle, and gapless peek.
pub const PlaybackQueue = struct {
    tracks: [max_queue_tracks]QueueTrack = @splat(.{}),
    order: [max_queue_tracks]u16 = blk: {
        var init_order: [max_queue_tracks]u16 = undefined;
        for (&init_order, 0..) |*slot, i| slot.* = @intCast(i);
        break :blk init_order;
    },
    count: u16 = 0,
    cursor: u16 = 0,
    repeat: protocol.RepeatMode = .off,
    shuffle: bool = false,
    prng_state: u32 = 0x5A17_A0D1,

    pub fn clear(self: *PlaybackQueue) void {
        self.count = 0;
        self.cursor = 0;
        for (&self.order, 0..) |*slot, i| slot.* = @intCast(i);
    }

    pub fn len(self: *const PlaybackQueue) u16 {
        return self.count;
    }

    pub fn isEmpty(self: *const PlaybackQueue) bool {
        return self.count == 0;
    }

    pub fn append(self: *PlaybackQueue, track: QueueTrack) QueueError!void {
        if (self.count >= max_queue_tracks) return error.QueueFull;
        const idx = self.count;
        self.tracks[idx] = track;
        self.order[idx] = idx;
        self.count += 1;
    }

    pub fn replace(
        self: *PlaybackQueue,
        items: []const QueueTrack,
        start_index: u16,
        repeat: protocol.RepeatMode,
        shuffle: bool,
        seed: u32,
    ) QueueError!void {
        if (items.len > max_queue_tracks) return error.QueueFull;
        self.clear();
        for (items) |item| {
            try self.append(item);
        }
        self.repeat = repeat;
        if (self.count > 0) {
            self.cursor = @min(start_index, self.count - 1);
        } else {
            self.cursor = 0;
        }
        self.shuffle = false;
        if (shuffle) {
            self.setShuffle(true, seed);
        }
    }

    pub fn current(self: *const PlaybackQueue) ?*const QueueTrack {
        if (self.count == 0 or self.cursor >= self.count) return null;
        return &self.tracks[self.order[self.cursor]];
    }

    pub fn currentMut(self: *PlaybackQueue) ?*QueueTrack {
        if (self.count == 0 or self.cursor >= self.count) return null;
        return &self.tracks[self.order[self.cursor]];
    }

    /// Selects a track by its 0-based position in the current playback order.
    pub fn selectOrderIndex(self: *PlaybackQueue, order_idx: u16) QueueError!*const QueueTrack {
        if (order_idx >= self.count) return error.InvalidIndex;
        self.cursor = order_idx;
        return &self.tracks[self.order[self.cursor]];
    }

    /// Toggles deterministic Fisher-Yates shuffle without jumping off the active track.
    pub fn setShuffle(self: *PlaybackQueue, enabled: bool, seed: u32) void {
        if (self.count <= 1) {
            self.shuffle = enabled;
            return;
        }
        if (enabled == self.shuffle) return;

        const active_track_idx = self.order[self.cursor];
        self.shuffle = enabled;

        if (!enabled) {
            for (0..self.count) |i| {
                self.order[i] = @intCast(i);
            }
            self.cursor = active_track_idx;
            return;
        }

        // Put the currently playing track at order[0], then shuffle order[1..count].
        var write_pos: usize = 1;
        self.order[0] = active_track_idx;
        for (0..self.count) |i| {
            const idx: u16 = @intCast(i);
            if (idx == active_track_idx) continue;
            self.order[write_pos] = idx;
            write_pos += 1;
        }
        self.cursor = 0;

        if (seed != 0) {
            self.prng_state = seed;
        } else if (self.prng_state == 0) {
            self.prng_state = 0x5A17_A0D1;
        }

        var i: usize = self.count - 1;
        while (i > 1) : (i -= 1) {
            const r = nextXorshift32(&self.prng_state);
            const j: usize = 1 + (@as(usize, r) % i);
            const tmp = self.order[i];
            self.order[i] = self.order[j];
            self.order[j] = tmp;
        }
    }

    /// Returns the next playback-order cursor for automatic/gapless track end.
    pub fn peekGaplessNextCursor(self: *const PlaybackQueue) ?u16 {
        if (self.count == 0) return null;
        return switch (self.repeat) {
            .one => self.cursor,
            .all => (self.cursor + 1) % self.count,
            .off => if (self.cursor + 1 < self.count) self.cursor + 1 else null,
        };
    }

    /// Returns the next track to pre-roll for gapless transition, if any.
    pub fn peekGaplessNext(self: *const PlaybackQueue) ?*const QueueTrack {
        const next_cursor = self.peekGaplessNextCursor() orelse return null;
        return &self.tracks[self.order[next_cursor]];
    }

    /// Advances to the next track at natural end-of-stream (respects `repeat == .one`).
    pub fn advanceGapless(self: *PlaybackQueue) ?*const QueueTrack {
        const next_cursor = self.peekGaplessNextCursor() orelse return null;
        self.cursor = next_cursor;
        return &self.tracks[self.order[self.cursor]];
    }

    /// Advances on explicit user `next` command (steps forward even in `.one` mode).
    pub fn advanceManualNext(self: *PlaybackQueue) ?*const QueueTrack {
        if (self.count == 0) return null;
        if (self.cursor + 1 < self.count) {
            self.cursor += 1;
            return &self.tracks[self.order[self.cursor]];
        }
        if (self.repeat == .all or self.repeat == .one) {
            self.cursor = 0;
            return &self.tracks[self.order[self.cursor]];
        }
        return null;
    }

    /// Handles user `prev`: restarts active track if elapsed >= 3 s unless forced.
    pub fn stepPrev(self: *PlaybackQueue, track_elapsed_ms: u32, force_previous: bool) PrevOutcome {
        if (self.count == 0) return .empty;
        if (!force_previous and track_elapsed_ms >= prev_restart_threshold_ms) {
            return .restarted;
        }
        if (self.cursor > 0) {
            self.cursor -= 1;
            return .moved;
        }
        if (self.repeat == .all) {
            self.cursor = self.count - 1;
            return .moved;
        }
        return .restarted;
    }
};

fn nextXorshift32(state: *u32) u32 {
    var x = state.*;
    if (x == 0) x = 0x5A17_A0D1;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    state.* = x;
    return x;
}

/// Persistent audiobook resume entry.
pub const BookmarkEntry = struct {
    valid: bool = false,
    book_id: u32 = 0,
    position_ms: u32 = 0,
    chapter_index: u16 = 0,
    speed_x100: u16 = 100,
    updated_tick_ms: u64 = 0,
};

/// Fixed-capacity CRC-32 protected audiobook bookmark store with LRU eviction.
pub const BookmarkStore = struct {
    const magic: [4]u8 = .{ 'R', 'A', '8', 'B' };
    const format_version: u16 = 1;
    const header_bytes: usize = 8;
    const entry_bytes: usize = 20;
    const footer_bytes: usize = 4;

    pub const max_serialized_bytes: usize = header_bytes + (max_bookmarks * entry_bytes) + footer_bytes;

    entries: [max_bookmarks]BookmarkEntry = @splat(.{}),
    resume_rewind_ms: u32 = default_resume_rewind_ms,

    pub fn clear(self: *BookmarkStore) void {
        self.entries = @splat(.{});
    }

    pub fn count(self: *const BookmarkStore) usize {
        var n: usize = 0;
        for (self.entries) |e| {
            if (e.valid) n += 1;
        }
        return n;
    }

    pub fn save(
        self: *BookmarkStore,
        book_id: u32,
        position_ms: u32,
        chapter_index: u16,
        speed_x100: u16,
        now_ms: u64,
    ) void {
        if (book_id == 0) return;

        var free_slot: ?usize = null;
        var oldest_slot: usize = 0;
        var oldest_tick: u64 = std.math.maxInt(u64);

        for (&self.entries, 0..) |*entry, idx| {
            if (entry.valid and entry.book_id == book_id) {
                entry.* = .{
                    .valid = true,
                    .book_id = book_id,
                    .position_ms = position_ms,
                    .chapter_index = chapter_index,
                    .speed_x100 = if (speed_x100 == 0) 100 else speed_x100,
                    .updated_tick_ms = now_ms,
                };
                return;
            }
            if (!entry.valid and free_slot == null) {
                free_slot = idx;
            }
            if (entry.valid and entry.updated_tick_ms < oldest_tick) {
                oldest_tick = entry.updated_tick_ms;
                oldest_slot = idx;
            }
        }

        const dst = free_slot orelse oldest_slot;
        self.entries[dst] = .{
            .valid = true,
            .book_id = book_id,
            .position_ms = position_ms,
            .chapter_index = chapter_index,
            .speed_x100 = if (speed_x100 == 0) 100 else speed_x100,
            .updated_tick_ms = now_ms,
        };
    }

    pub fn lookup(self: *const BookmarkStore, book_id: u32) ?BookmarkEntry {
        if (book_id == 0) return null;
        for (self.entries) |entry| {
            if (entry.valid and entry.book_id == book_id) return entry;
        }
        return null;
    }

    /// Returns the smart-rewound resume position for `book_id` if stored.
    pub fn resumePositionMs(self: *const BookmarkStore, book_id: u32) ?u32 {
        const entry = self.lookup(book_id) orelse return null;
        return entry.position_ms -| self.resume_rewind_ms;
    }

    pub fn remove(self: *BookmarkStore, book_id: u32) bool {
        if (book_id == 0) return false;
        for (&self.entries) |*entry| {
            if (entry.valid and entry.book_id == book_id) {
                entry.* = .{};
                return true;
            }
        }
        return false;
    }

    pub fn serialize(self: *const BookmarkStore, out: []u8) BookmarkError![]const u8 {
        const n = self.count();
        const total = header_bytes + n * entry_bytes + footer_bytes;
        if (out.len < total) return error.BufferTooSmall;

        @memcpy(out[0..4], &magic);
        std.mem.writeInt(u16, out[4..6], format_version, .little);
        std.mem.writeInt(u16, out[6..8], @intCast(n), .little);

        var offset: usize = header_bytes;
        for (self.entries) |entry| {
            if (!entry.valid) continue;
            std.mem.writeInt(u32, out[offset..][0..4], entry.book_id, .little);
            std.mem.writeInt(u32, out[offset + 4 ..][0..4], entry.position_ms, .little);
            std.mem.writeInt(u16, out[offset + 8 ..][0..2], entry.chapter_index, .little);
            std.mem.writeInt(u16, out[offset + 10 ..][0..2], entry.speed_x100, .little);
            std.mem.writeInt(u64, out[offset + 12 ..][0..8], entry.updated_tick_ms, .little);
            offset += entry_bytes;
        }

        const crc = std.hash.Crc32.hash(out[0..offset]);
        std.mem.writeInt(u32, out[offset..][0..4], crc, .little);
        return out[0 .. offset + footer_bytes];
    }

    pub fn deserialize(self: *BookmarkStore, data: []const u8) BookmarkError!void {
        if (data.len < header_bytes + footer_bytes) return error.CorruptData;
        if (!std.mem.eql(u8, data[0..4], &magic)) return error.CorruptData;
        if (std.mem.readInt(u16, data[4..6], .little) != format_version) return error.CorruptData;

        const n = std.mem.readInt(u16, data[6..8], .little);
        if (n > max_bookmarks) return error.CorruptData;
        const expected_len = header_bytes + @as(usize, n) * entry_bytes + footer_bytes;
        if (data.len != expected_len) return error.CorruptData;

        const payload_end = expected_len - footer_bytes;
        const expected_crc = std.mem.readInt(u32, data[payload_end..][0..4], .little);
        const actual_crc = std.hash.Crc32.hash(data[0..payload_end]);
        if (expected_crc != actual_crc) return error.CorruptData;

        var next_store: BookmarkStore = .{ .resume_rewind_ms = self.resume_rewind_ms };
        var offset: usize = header_bytes;
        for (0..n) |i| {
            next_store.entries[i] = .{
                .valid = true,
                .book_id = std.mem.readInt(u32, data[offset..][0..4], .little),
                .position_ms = std.mem.readInt(u32, data[offset + 4 ..][0..4], .little),
                .chapter_index = std.mem.readInt(u16, data[offset + 8 ..][0..2], .little),
                .speed_x100 = std.mem.readInt(u16, data[offset + 10 ..][0..2], .little),
                .updated_tick_ms = std.mem.readInt(u64, data[offset + 12 ..][0..8], .little),
            };
            offset += entry_bytes;
        }
        self.* = next_store;
    }
};

test "queue repeat modes: off, all, and one" {
    var q: qmod.PlaybackQueue = .{};
    const items = [_]qmod.QueueTrack{
        makeTrack(1, 10_000),
        makeTrack(2, 10_000),
        makeTrack(3, 10_000),
    };

    // repeat = .off stops at end of queue
    try q.replace(&items, 0, .off, false, 0);
    try std.testing.expectEqual(@as(u32, 1), q.current().?.track_id);
    try std.testing.expectEqual(@as(u32, 2), q.peekGaplessNext().?.track_id);
    try std.testing.expectEqual(@as(u32, 2), q.advanceGapless().?.track_id);
    try std.testing.expectEqual(@as(u32, 3), q.advanceGapless().?.track_id);
    try std.testing.expect(q.peekGaplessNext() == null);
    try std.testing.expect(q.advanceGapless() == null);

    // repeat = .all wraps seamlessly back to track 1
    q.repeat = .all;
    try std.testing.expectEqual(@as(u32, 1), q.peekGaplessNext().?.track_id);
    try std.testing.expectEqual(@as(u32, 1), q.advanceGapless().?.track_id);

    // repeat = .one repeats current track on gapless advance, but manual next advances
    q.repeat = .one;
    try std.testing.expectEqual(@as(u32, 1), q.peekGaplessNext().?.track_id);
    try std.testing.expectEqual(@as(u32, 1), q.advanceGapless().?.track_id);
    try std.testing.expectEqual(@as(u32, 2), q.advanceManualNext().?.track_id);
}

const audio = @import("root.zig");
const qmod = @This();

fn makeTrack(id: u32, duration_ms: u32) qmod.QueueTrack {
    var t: qmod.QueueTrack = .{
        .track_id = id,
        .duration_ms = duration_ms,
        .sample_rate_hz = 48_000,
        .bit_depth = 24,
        .codec = .flac,
    };
    t.setTitle("Track");
    t.setArtist("Artist");
    return t;
}

test "prev respects 3s restart threshold, force_previous, and repeat-all wrap" {
    var q: qmod.PlaybackQueue = .{};
    const items = [_]qmod.QueueTrack{
        makeTrack(10, 60_000),
        makeTrack(20, 60_000),
        makeTrack(30, 60_000),
    };
    try q.replace(&items, 1, .off, false, 0);

    // >= 3s elapsed restarts current track unless forced
    try std.testing.expectEqual(qmod.PrevOutcome.restarted, q.stepPrev(5_000, false));
    try std.testing.expectEqual(@as(u32, 20), q.current().?.track_id);

    // forced previous jumps back even past 3s
    try std.testing.expectEqual(qmod.PrevOutcome.moved, q.stepPrev(5_000, true));
    try std.testing.expectEqual(@as(u32, 10), q.current().?.track_id);

    // at index 0 with repeat=off stays at start
    try std.testing.expectEqual(qmod.PrevOutcome.restarted, q.stepPrev(500, false));
    try std.testing.expectEqual(@as(u32, 10), q.current().?.track_id);

    // at index 0 with repeat=all wraps to last track
    q.repeat = .all;
    try std.testing.expectEqual(qmod.PrevOutcome.moved, q.stepPrev(500, false));
    try std.testing.expectEqual(@as(u32, 30), q.current().?.track_id);
}

test "deterministic shuffle anchors current track and visits every track once" {
    var q: qmod.PlaybackQueue = .{};
    var items: [8]qmod.QueueTrack = undefined;
    for (&items, 0..) |*slot, i| {
        slot.* = makeTrack(@intCast(100 + i), 30_000);
    }
    try q.replace(&items, 3, .off, false, 0);
    try std.testing.expectEqual(@as(u32, 103), q.current().?.track_id);

    // Turning shuffle on anchors active track (103) at order[0], cursor=0
    q.setShuffle(true, 0xCAFE_BABE);
    try std.testing.expectEqual(@as(u16, 0), q.cursor);
    try std.testing.expectEqual(@as(u32, 103), q.current().?.track_id);

    // Walk entire queue and verify every track ID 100..107 appears exactly once
    var seen: [8]bool = @splat(false);
    var visited: usize = 0;
    while (true) {
        const cur = q.current().?;
        const idx = cur.track_id - 100;
        try std.testing.expect(!seen[idx]);
        seen[idx] = true;
        visited += 1;
        if (q.advanceGapless() == null) break;
    }
    try std.testing.expectEqual(@as(usize, 8), visited);

    // Disabling shuffle preserves current track without jumping
    const active_id = q.current().?.track_id;
    q.setShuffle(false, 0);
    try std.testing.expectEqual(active_id, q.current().?.track_id);
    try std.testing.expectEqual(@as(u16, @intCast(active_id - 100)), q.cursor);
}

test "CUE track span calculations" {
    const cue_track: qmod.QueueTrack = .{
        .track_id = 7,
        .duration_ms = 600_000,
        .cue_start_ms = 120_000,
        .cue_end_ms = 305_000,
    };
    try std.testing.expect(cue_track.isCueSpan());
    try std.testing.expectEqual(@as(u32, 120_000), cue_track.effectiveStartMs());
    try std.testing.expectEqual(@as(u32, 305_000), cue_track.effectiveEndMs());
    try std.testing.expectEqual(@as(u32, 185_000), cue_track.effectiveDurationMs());
}

test "BookmarkStore save, smart rewind, LRU eviction, and CRC-32 serialization" {
    var store: qmod.BookmarkStore = .{};
    store.save(1001, 45_000, 2, 125, 1_000);
    store.save(1002, 1_200, 0, 100, 2_000);

    // Smart 2-second rewind saturates at 0
    try std.testing.expectEqual(@as(u32, 43_000), store.resumePositionMs(1001).?);
    try std.testing.expectEqual(@as(u32, 0), store.resumePositionMs(1002).?);

    // Round-trip CRC-32 serialization
    var raw: [qmod.BookmarkStore.max_serialized_bytes]u8 = undefined;
    const encoded = try store.serialize(&raw);

    var restored: qmod.BookmarkStore = .{};
    try restored.deserialize(encoded);
    try std.testing.expectEqual(@as(usize, 2), restored.count());
    try std.testing.expectEqual(@as(u32, 45_000), restored.lookup(1001).?.position_ms);
    try std.testing.expectEqual(@as(u16, 125), restored.lookup(1001).?.speed_x100);

    // Single bit flip invalidates CRC-32 and leaves target store untouched
    var corrupted: [qmod.BookmarkStore.max_serialized_bytes]u8 = undefined;
    @memcpy(corrupted[0..encoded.len], encoded);
    corrupted[10] ^= 0x01;
    try std.testing.expectError(error.CorruptData, restored.deserialize(corrupted[0..encoded.len]));

    // LRU eviction when exceeding max_bookmarks (32)
    store.clear();
    for (0..qmod.max_bookmarks + 2) |i| {
        store.save(@intCast(500 + i), @intCast(i * 1000), 0, 100, @intCast(100 + i));
    }
    try std.testing.expectEqual(qmod.max_bookmarks, store.count());
    try std.testing.expect(store.lookup(500) == null);
    try std.testing.expect(store.lookup(501) == null);
    try std.testing.expect(store.lookup(502) != null);
    try std.testing.expect(store.lookup(@intCast(500 + qmod.max_bookmarks + 1)) != null);
}

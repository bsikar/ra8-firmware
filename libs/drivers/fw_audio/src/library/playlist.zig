//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap M3U/M3U8/PLS playlist parser & writer plus deterministic
//! play-queue state persistence with shuffle, repeat, and resume (`RA8FW-1699`).

const std = @import("std");
const metadata = @import("metadata.zig");
const FixedStr = metadata.FixedStr;

pub const PlaylistError = error{
    PlaylistFull,
    BufferTooSmall,
    MalformedPlaylist,
};

pub const QueueError = error{
    QueueFull,
    InvalidIndex,
    BufferTooSmall,
    CorruptedState,
};

pub const PlaylistFormat = enum(u8) {
    m3u = 0,
    m3u8 = 1,
    pls = 2,
};

pub const PlaylistEntry = struct {
    path: FixedStr(192) = .{},
    title: FixedStr(96) = .{},
    duration_sec: i32 = -1,
};

/// Fixed-capacity M3U/M3U8/PLS playlist container with parser and serializer.
pub fn Playlist(comptime max_entries: usize) type {
    comptime {
        std.debug.assert(max_entries > 0 and max_entries <= std.math.maxInt(u16));
    }
    return struct {
        const Self = @This();
        pub const capacity: usize = max_entries;

        entries: [max_entries]PlaylistEntry = @splat(.{}),
        count: u16 = 0,
        detected_format: PlaylistFormat = .m3u,

        pub fn reset(self: *Self) void {
            self.count = 0;
            self.detected_format = .m3u;
        }

        pub fn slice(self: *const Self) []const PlaylistEntry {
            return self.entries[0..self.count];
        }

        pub fn add(self: *Self, path: []const u8, title: []const u8, duration_sec: i32) PlaylistError!void {
            if (self.count >= max_entries) return error.PlaylistFull;
            self.entries[self.count] = .{
                .path = FixedStr(192).fromSlice(path),
                .title = FixedStr(96).fromSlice(title),
                .duration_sec = duration_sec,
            };
            self.count += 1;
        }

        /// Auto-detects PLS vs M3U/M3U8 and parses into `self`.
        pub fn parse(self: *Self, raw_text: []const u8) PlaylistError!void {
            const has_bom = raw_text.len >= 3 and raw_text[0] == 0xEF and raw_text[1] == 0xBB and raw_text[2] == 0xBF;
            const text = if (has_bom) raw_text[3..] else raw_text;

            var it = std.mem.splitScalar(u8, text, '\n');
            while (it.next()) |raw_line| {
                const line = std.mem.trim(u8, raw_line, " \t\r");
                if (line.len == 0) continue;
                if (std.ascii.eqlIgnoreCase(line, "[playlist]")) {
                    return self.parsePls(text);
                }
                break;
            }
            try self.parseM3u(text);
            if (has_bom) self.detected_format = .m3u8;
        }

        pub fn parseM3u(self: *Self, raw_text: []const u8) PlaylistError!void {
            self.reset();
            self.detected_format = .m3u;
            const text = stripUtf8Bom(raw_text);

            var pending_title: FixedStr(96) = .{};
            var pending_dur: i32 = -1;
            var has_extinf = false;

            var it = std.mem.splitScalar(u8, text, '\n');
            while (it.next()) |raw_line| {
                const line = std.mem.trim(u8, raw_line, " \t\r");
                if (line.len == 0) continue;

                if (line[0] == '#') {
                    if (startsWithIgnoreCase(line, "#EXTM3U")) {
                        self.detected_format = .m3u8;
                    } else if (startsWithIgnoreCase(line, "#EXTINF:")) {
                        const rest = line[8..];
                        pending_title.clear();
                        pending_dur = -1;
                        if (std.mem.indexOfScalar(u8, rest, ',')) |comma| {
                            pending_dur = parseSignedInt(rest[0..comma]) orelse -1;
                            pending_title.setTrimmed(rest[comma + 1 ..]);
                        } else {
                            pending_dur = parseSignedInt(rest) orelse -1;
                        }
                        has_extinf = true;
                    }
                    continue;
                }

                if (self.count >= max_entries) return error.PlaylistFull;
                self.entries[self.count] = .{
                    .path = FixedStr(192).fromSlice(line),
                    .title = if (has_extinf) pending_title else .{},
                    .duration_sec = if (has_extinf) pending_dur else -1,
                };
                self.count += 1;
                pending_title.clear();
                pending_dur = -1;
                has_extinf = false;
            }
        }

        pub fn parsePls(self: *Self, raw_text: []const u8) PlaylistError!void {
            self.reset();
            self.detected_format = .pls;
            const text = stripUtf8Bom(raw_text);

            var present: [max_entries]bool = @splat(false);
            var max_idx: usize = 0;
            var saw_header = false;

            var it = std.mem.splitScalar(u8, text, '\n');
            while (it.next()) |raw_line| {
                const line = std.mem.trim(u8, raw_line, " \t\r");
                if (line.len == 0 or line[0] == ';' or line[0] == '#') continue;
                if (std.ascii.eqlIgnoreCase(line, "[playlist]")) {
                    saw_header = true;
                    continue;
                }
                const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
                const key = std.mem.trim(u8, line[0..eq], " \t");
                const val = std.mem.trim(u8, line[eq + 1 ..], " \t");

                if (startsWithIgnoreCase(key, "File")) {
                    const idx = parseOneBasedIdx(key[4..]) orelse continue;
                    if (idx >= max_entries) return error.PlaylistFull;
                    if (!present[idx]) self.entries[idx] = .{};
                    self.entries[idx].path.set(val);
                    present[idx] = true;
                    if (idx + 1 > max_idx) max_idx = idx + 1;
                } else if (startsWithIgnoreCase(key, "Title")) {
                    const idx = parseOneBasedIdx(key[5..]) orelse continue;
                    if (idx >= max_entries) return error.PlaylistFull;
                    if (!present[idx]) self.entries[idx] = .{};
                    self.entries[idx].title.set(val);
                    present[idx] = true;
                    if (idx + 1 > max_idx) max_idx = idx + 1;
                } else if (startsWithIgnoreCase(key, "Length")) {
                    const idx = parseOneBasedIdx(key[6..]) orelse continue;
                    if (idx >= max_entries) return error.PlaylistFull;
                    if (!present[idx]) self.entries[idx] = .{};
                    self.entries[idx].duration_sec = parseSignedInt(val) orelse -1;
                    present[idx] = true;
                    if (idx + 1 > max_idx) max_idx = idx + 1;
                }
            }
            if (!saw_header) return error.MalformedPlaylist;

            // Compact sparse 1-based slots down into contiguous entries[0..count].
            var out_i: u16 = 0;
            for (0..max_idx) |i| {
                if (present[i] and !self.entries[i].path.isEmpty()) {
                    if (out_i != i) self.entries[out_i] = self.entries[i];
                    out_i += 1;
                }
            }
            self.count = out_i;
        }

        pub fn writeM3u(self: *const Self, out: []u8) PlaylistError![]const u8 {
            var pos: usize = 0;
            try appendOut(out, &pos, "#EXTM3U\n");
            for (self.slice()) |e| {
                if (!e.title.isEmpty() or e.duration_sec >= 0) {
                    const line = std.fmt.bufPrint(
                        out[pos..],
                        "#EXTINF:{d},{s}\n",
                        .{ e.duration_sec, e.title.slice() },
                    ) catch return error.BufferTooSmall;
                    pos += line.len;
                }
                try appendOut(out, &pos, e.path.slice());
                try appendOut(out, &pos, "\n");
            }
            return out[0..pos];
        }

        pub fn writePls(self: *const Self, out: []u8) PlaylistError![]const u8 {
            var pos: usize = 0;
            try appendOut(out, &pos, "[playlist]\n");
            for (self.slice(), 0..) |e, idx| {
                const n = idx + 1;
                const f_line = std.fmt.bufPrint(out[pos..], "File{d}={s}\n", .{ n, e.path.slice() }) catch return error.BufferTooSmall;
                pos += f_line.len;
                if (!e.title.isEmpty()) {
                    const t_line = std.fmt.bufPrint(out[pos..], "Title{d}={s}\n", .{ n, e.title.slice() }) catch return error.BufferTooSmall;
                    pos += t_line.len;
                }
                const l_line = std.fmt.bufPrint(out[pos..], "Length{d}={d}\n", .{ n, e.duration_sec }) catch return error.BufferTooSmall;
                pos += l_line.len;
            }
            const tail = std.fmt.bufPrint(out[pos..], "NumberOfEntries={d}\nVersion=2\n", .{self.count}) catch return error.BufferTooSmall;
            pos += tail.len;
            return out[0..pos];
        }
    };
}

pub const RepeatMode = enum(u8) {
    off = 0,
    all = 1,
    one = 2,
};

pub const QueueItem = struct {
    track_id: u32 = 0,
    path_hash: u64 = 0,
    duration_ms: u32 = 0,
};

const queue_magic = "RA8QUE01";
const queue_header_bytes: usize = 44;
const queue_item_bytes: usize = 16;

/// Play-queue state machine supporting deterministic Fisher-Yates shuffle,
/// repeat modes, gapless `peekNext`, and CRC-32-protected persistence.
pub fn PlayQueue(comptime max_items: usize) type {
    comptime {
        std.debug.assert(max_items > 0 and max_items <= std.math.maxInt(u16));
    }
    return struct {
        const Self = @This();
        pub const capacity: usize = max_items;

        items: [max_items]QueueItem = @splat(.{}),
        order: [max_items]u16 = @splat(0),
        count: u16 = 0,
        cursor: u16 = 0,
        repeat_mode: RepeatMode = .off,
        shuffle_enabled: bool = false,
        shuffle_seed: u64 = 0x9E3779B97F4A7C15,
        resume_position_ms: u32 = 0,
        resume_sample_offset: u64 = 0,

        pub fn reset(self: *Self) void {
            self.count = 0;
            self.cursor = 0;
            self.repeat_mode = .off;
            self.shuffle_enabled = false;
            self.resume_position_ms = 0;
            self.resume_sample_offset = 0;
        }

        pub fn enqueue(self: *Self, item: QueueItem) QueueError!void {
            if (self.count >= max_items) return error.QueueFull;
            const idx = self.count;
            self.items[idx] = item;
            self.order[idx] = idx;
            self.count += 1;
        }

        /// Inserts `item` immediately after the currently playing track.
        pub fn insertNext(self: *Self, item: QueueItem) QueueError!void {
            if (self.count >= max_items) return error.QueueFull;
            const new_slot = self.count;
            self.items[new_slot] = item;
            if (self.count == 0) {
                self.order[0] = 0;
                self.count = 1;
                self.cursor = 0;
                return;
            }
            const insert_pos: usize = @min(@as(usize, self.cursor) + 1, @as(usize, self.count));
            var i: usize = self.count;
            while (i > insert_pos) : (i -= 1) {
                self.order[i] = self.order[i - 1];
            }
            self.order[insert_pos] = new_slot;
            self.count += 1;
        }

        pub fn removeAt(self: *Self, order_pos: u16) QueueError!void {
            if (order_pos >= self.count) return error.InvalidIndex;
            const removed_slot = self.order[order_pos];

            // Compact items[] down by 1.
            var i: usize = removed_slot;
            while (i + 1 < self.count) : (i += 1) {
                self.items[i] = self.items[i + 1];
            }
            // Compact order[] and shift slot references > removed_slot.
            var j: usize = order_pos;
            while (j + 1 < self.count) : (j += 1) {
                self.order[j] = self.order[j + 1];
            }
            self.count -= 1;
            for (0..self.count) |k| {
                if (self.order[k] > removed_slot) self.order[k] -= 1;
            }
            if (self.count == 0) {
                self.cursor = 0;
            } else if (order_pos < self.cursor) {
                self.cursor -= 1;
            } else if (self.cursor >= self.count) {
                self.cursor = self.count - 1;
            }
        }

        pub fn current(self: *const Self) ?QueueItem {
            if (self.count == 0 or self.cursor >= self.count) return null;
            return self.items[self.order[self.cursor]];
        }

        /// Returns the next item that will play (used for gapless pre-roll).
        pub fn peekNext(self: *const Self) ?QueueItem {
            if (self.count == 0) return null;
            const next_idx: usize = (@as(usize, self.cursor) + 1) % @as(usize, self.count);
            return switch (self.repeat_mode) {
                .one => self.items[self.order[self.cursor]],
                .all => self.items[self.order[next_idx]],
                .off => if (@as(usize, self.cursor) + 1 < @as(usize, self.count)) self.items[self.order[@as(usize, self.cursor) + 1]] else null,
            };
        }

        pub fn next(self: *Self) ?QueueItem {
            if (self.count == 0) return null;
            self.resume_position_ms = 0;
            self.resume_sample_offset = 0;
            switch (self.repeat_mode) {
                .one => return self.items[self.order[self.cursor]],
                .all => {
                    self.cursor = @intCast((@as(u32, self.cursor) + 1) % @as(u32, self.count));
                    return self.items[self.order[self.cursor]];
                },
                .off => {
                    if (@as(usize, self.cursor) + 1 >= @as(usize, self.count)) return null;
                    self.cursor += 1;
                    return self.items[self.order[self.cursor]];
                },
            }
        }

        /// Steps to previous track, or restarts the current track if `elapsed_ms > restart_threshold_ms`.
        pub fn prev(self: *Self, elapsed_ms: u32, restart_threshold_ms: u32) ?QueueItem {
            if (self.count == 0) return null;
            self.resume_position_ms = 0;
            self.resume_sample_offset = 0;
            if (elapsed_ms > restart_threshold_ms) {
                return self.items[self.order[self.cursor]];
            }
            if (self.cursor > 0) {
                self.cursor -= 1;
            } else if (self.repeat_mode == .all) {
                self.cursor = self.count - 1;
            }
            return self.items[self.order[self.cursor]];
        }

        /// Toggles shuffle deterministically using SplitMix64 Fisher-Yates.
        /// Keeps the currently playing track active without interruption.
        pub fn setShuffle(self: *Self, enabled: bool, seed: u64) void {
            if (self.count <= 1) {
                self.shuffle_enabled = enabled;
                self.shuffle_seed = seed;
                return;
            }
            const active_slot = self.order[self.cursor];
            self.shuffle_enabled = enabled;
            self.shuffle_seed = seed;

            if (!enabled) {
                for (0..self.count) |i| self.order[i] = @intCast(i);
                self.cursor = active_slot;
                return;
            }

            // Pin active track at position 0, shuffle remaining items[1..count].
            self.order[0] = active_slot;
            var w: usize = 1;
            for (0..self.count) |i| {
                const slot: u16 = @intCast(i);
                if (slot != active_slot) {
                    self.order[w] = slot;
                    w += 1;
                }
            }
            var rng = SplitMix64{ .state = seed };
            var i: usize = self.count - 1;
            while (i > 1) : (i -= 1) {
                const j: usize = 1 + @as(usize, @intCast(rng.next() % i));
                const tmp = self.order[i];
                self.order[i] = self.order[j];
                self.order[j] = tmp;
            }
            self.cursor = 0;
        }

        pub fn setResumePoint(self: *Self, position_ms: u32, sample_offset: u64) void {
            self.resume_position_ms = position_ms;
            self.resume_sample_offset = sample_offset;
        }

        /// Serializes full queue state + resume offset with trailing CRC-32.
        pub fn serialize(self: *const Self, out: []u8) QueueError!usize {
            const needed = queue_header_bytes + @as(usize, self.count) * (queue_item_bytes + 2) + 4;
            if (out.len < needed) return error.BufferTooSmall;

            var pos: usize = 0;
            @memcpy(out[0..8], queue_magic);
            pos = 8;
            std.mem.writeInt(u16, out[pos .. pos + 2][0..2], 1, .little); // version
            out[pos + 2] = @backingInt(self.repeat_mode);
            out[pos + 3] = if (self.shuffle_enabled) 1 else 0;
            pos += 4;
            std.mem.writeInt(u16, out[pos .. pos + 2][0..2], self.count, .little);
            std.mem.writeInt(u16, out[pos + 2 .. pos + 4][0..2], self.cursor, .little);
            pos += 4;
            std.mem.writeInt(u64, out[pos .. pos + 8][0..8], self.shuffle_seed, .little);
            pos += 8;
            std.mem.writeInt(u32, out[pos .. pos + 4][0..4], self.resume_position_ms, .little);
            pos += 4;
            std.mem.writeInt(u64, out[pos .. pos + 8][0..8], self.resume_sample_offset, .little);
            pos += 8;
            std.mem.writeInt(u64, out[pos .. pos + 8][0..8], 0, .little); // reserved
            pos += 8;
            std.debug.assert(pos == queue_header_bytes);

            for (0..self.count) |i| {
                std.mem.writeInt(u32, out[pos .. pos + 4][0..4], self.items[i].track_id, .little);
                std.mem.writeInt(u64, out[pos + 4 .. pos + 12][0..8], self.items[i].path_hash, .little);
                std.mem.writeInt(u32, out[pos + 12 .. pos + 16][0..4], self.items[i].duration_ms, .little);
                pos += queue_item_bytes;
            }
            for (0..self.count) |i| {
                std.mem.writeInt(u16, out[pos .. pos + 2][0..2], self.order[i], .little);
                pos += 2;
            }
            const crc = std.hash.Crc32.hash(out[0..pos]);
            std.mem.writeInt(u32, out[pos .. pos + 4][0..4], crc, .little);
            pos += 4;
            return pos;
        }

        /// Restores queue state from a CRC-32-verified binary buffer.
        pub fn deserialize(self: *Self, data: []const u8) QueueError!void {
            if (data.len < queue_header_bytes + 4) return error.CorruptedState;
            if (!std.mem.eql(u8, data[0..8], queue_magic)) return error.CorruptedState;
            const ver = std.mem.readInt(u16, data[8..10], .little);
            if (ver != 1) return error.CorruptedState;

            const rep_raw = data[10];
            if (rep_raw > 2) return error.CorruptedState;
            const count = std.mem.readInt(u16, data[12..14], .little);
            const cursor = std.mem.readInt(u16, data[14..16], .little);
            if (count > max_items) return error.QueueFull;
            if (count > 0 and cursor >= count) return error.CorruptedState;

            const expected_len = queue_header_bytes + @as(usize, count) * (queue_item_bytes + 2) + 4;
            if (data.len < expected_len) return error.CorruptedState;

            const body_len = expected_len - 4;
            const stored_crc = std.mem.readInt(u32, data[body_len .. body_len + 4][0..4], .little);
            if (std.hash.Crc32.hash(data[0..body_len]) != stored_crc) return error.CorruptedState;

            self.reset();
            self.repeat_mode = @fromBackingInt(@intCast(rep_raw));
            self.shuffle_enabled = data[11] != 0;
            self.count = count;
            self.cursor = cursor;
            self.shuffle_seed = std.mem.readInt(u64, data[16..24], .little);
            self.resume_position_ms = std.mem.readInt(u32, data[24..28], .little);
            self.resume_sample_offset = std.mem.readInt(u64, data[28..36], .little);

            var pos: usize = queue_header_bytes;
            for (0..count) |i| {
                self.items[i] = .{
                    .track_id = std.mem.readInt(u32, data[pos .. pos + 4][0..4], .little),
                    .path_hash = std.mem.readInt(u64, data[pos + 4 .. pos + 12][0..8], .little),
                    .duration_ms = std.mem.readInt(u32, data[pos + 12 .. pos + 16][0..4], .little),
                };
                pos += queue_item_bytes;
            }
            for (0..count) |i| {
                const ord = std.mem.readInt(u16, data[pos .. pos + 2][0..2], .little);
                if (ord >= count) {
                    self.reset();
                    return error.CorruptedState;
                }
                self.order[i] = ord;
                pos += 2;
            }
        }
    };
}

const SplitMix64 = struct {
    state: u64,

    fn next(self: *SplitMix64) u64 {
        self.state +%= 0x9e3779b97f4a7c15;
        var z = self.state;
        z = (z ^ (z >> 30)) *% 0xbf58476d1ce4e5b9;
        z = (z ^ (z >> 27)) *% 0x94d049bb133111eb;
        return z ^ (z >> 31);
    }
};

fn stripUtf8Bom(raw: []const u8) []const u8 {
    if (raw.len >= 3 and raw[0] == 0xEF and raw[1] == 0xBB and raw[2] == 0xBF) {
        return raw[3..];
    }
    return raw;
}

fn startsWithIgnoreCase(s: []const u8, prefix: []const u8) bool {
    if (s.len < prefix.len) return false;
    return std.ascii.eqlIgnoreCase(s[0..prefix.len], prefix);
}

fn parseOneBasedIdx(s: []const u8) ?usize {
    if (s.len == 0) return null;
    var acc: usize = 0;
    for (s) |c| {
        if (!std.ascii.isDigit(c)) return null;
        acc = acc * 10 + @as(usize, c - '0');
        if (acc > 65535) return null;
    }
    if (acc == 0) return null;
    return acc - 1;
}

fn parseSignedInt(raw: []const u8) ?i32 {
    const s = std.mem.trim(u8, raw, " \t\r\n");
    if (s.len == 0) return null;
    var i: usize = 0;
    var neg = false;
    if (s[0] == '-') {
        neg = true;
        i = 1;
    } else if (s[0] == '+') {
        i = 1;
    }
    if (i >= s.len) return null;
    var acc: i64 = 0;
    while (i < s.len) : (i += 1) {
        if (!std.ascii.isDigit(s[i])) break;
        acc = acc * 10 + @as(i64, s[i] - '0');
        if (acc > std.math.maxInt(i32)) return null;
    }
    const val: i32 = @intCast(acc);
    return if (neg) -val else val;
}

fn appendOut(out: []u8, pos: *usize, s: []const u8) PlaylistError!void {
    if (pos.* + s.len > out.len) return error.BufferTooSmall;
    @memcpy(out[pos.* .. pos.* + s.len], s);
    pos.* += s.len;
}

const testing = std.testing;

test "M3U8 and PLS parse/write round-trip including out-of-order PLS keys" {
    const m3u_text =
        "\xEF\xBB\xBF#EXTM3U\r\n" ++
        "#EXTINF:215,Miles Davis - So What\r\n" ++
        "/music/jazz/01_so_what.flac\r\n" ++
        "#EXTINF:-1,Live Stream\r\n" ++
        "http://radio.example/stream.opus\r\n";

    var pl: Playlist(16) = .{};
    try pl.parse(m3u_text);
    try testing.expectEqual(PlaylistFormat.m3u8, pl.detected_format);
    try testing.expectEqual(@as(u16, 2), pl.count);
    try testing.expectEqual(@as(i32, 215), pl.entries[0].duration_sec);
    try testing.expectEqualStrings("Miles Davis - So What", pl.entries[0].title.slice());
    try testing.expectEqualStrings("/music/jazz/01_so_what.flac", pl.entries[0].path.slice());
    try testing.expectEqual(@as(i32, -1), pl.entries[1].duration_sec);

    var m3u_out: [512]u8 = undefined;
    const written_m3u = try pl.writeM3u(&m3u_out);
    var pl2: Playlist(16) = .{};
    try pl2.parse(written_m3u);
    try testing.expectEqual(@as(u16, 2), pl2.count);
    try testing.expectEqualStrings(pl.entries[0].path.slice(), pl2.entries[0].path.slice());
    try testing.expectEqualStrings(pl.entries[1].title.slice(), pl2.entries[1].title.slice());

    // PLS round-trip with out-of-order Title2 before File2
    const pls_text =
        "[playlist]\n" ++
        "Title2=Second Track\n" ++
        "Length2=180\n" ++
        "File2=/music/02.mp3\n" ++
        "File1=/music/01.flac\n" ++
        "Title1=First Track\n" ++
        "Length1=240\n" ++
        "NumberOfEntries=2\n" ++
        "Version=2\n";

    var pls: Playlist(16) = .{};
    try pls.parse(pls_text);
    try testing.expectEqual(PlaylistFormat.pls, pls.detected_format);
    try testing.expectEqual(@as(u16, 2), pls.count);
    try testing.expectEqualStrings("/music/01.flac", pls.entries[0].path.slice());
    try testing.expectEqualStrings("Second Track", pls.entries[1].title.slice());
    try testing.expectEqual(@as(i32, 180), pls.entries[1].duration_sec);

    var pls_out: [512]u8 = undefined;
    const written_pls = try pls.writePls(&pls_out);
    var pls2: Playlist(16) = .{};
    try pls2.parse(written_pls);
    try testing.expectEqual(@as(u16, 2), pls2.count);
    try testing.expectEqualStrings("/music/02.mp3", pls2.entries[1].path.slice());
}

test "PlayQueue shuffle pinning, repeat modes, insertNext, and CRC-32 resume persistence" {
    var q: PlayQueue(16) = .{};
    for (1..6) |i| {
        try q.enqueue(.{ .track_id = @intCast(i), .path_hash = i * 100, .duration_ms = 60_000 });
    }
    try testing.expectEqual(@as(u32, 1), q.current().?.track_id);
    try testing.expectEqual(@as(u32, 2), q.peekNext().?.track_id);

    // Advance to track 3, then enable shuffle: track 3 must remain active at cursor 0.
    _ = q.next();
    _ = q.next();
    try testing.expectEqual(@as(u32, 3), q.current().?.track_id);

    q.setShuffle(true, 0x1234_5678_ABCD_EF01);
    try testing.expectEqual(@as(u16, 0), q.cursor);
    try testing.expectEqual(@as(u32, 3), q.current().?.track_id);

    // Insert track 99 next and verify peekNext sees it immediately.
    try q.insertNext(.{ .track_id = 99, .path_hash = 9999, .duration_ms = 30_000 });
    try testing.expectEqual(@as(u32, 99), q.peekNext().?.track_id);

    // Repeat-one keeps returning current track.
    q.repeat_mode = .one;
    try testing.expectEqual(@as(u32, 3), q.next().?.track_id);

    // Save resume point and serialize.
    q.repeat_mode = .all;
    q.setResumePoint(42_500, 1_874_250);
    var blob: [512]u8 = undefined;
    const n = try q.serialize(&blob);

    var restored: PlayQueue(16) = .{};
    try restored.deserialize(blob[0..n]);
    try testing.expectEqual(RepeatMode.all, restored.repeat_mode);
    try testing.expect(restored.shuffle_enabled);
    try testing.expectEqual(@as(u32, 3), restored.current().?.track_id);
    try testing.expectEqual(@as(u32, 99), restored.peekNext().?.track_id);
    try testing.expectEqual(@as(u32, 42_500), restored.resume_position_ms);
    try testing.expectEqual(@as(u64, 1_874_250), restored.resume_sample_offset);

    // Corrupting a single byte must fail CRC-32 validation.
    blob[n - 10] ^= 0x01;
    try testing.expectError(error.CorruptedState, restored.deserialize(blob[0..n]));
}

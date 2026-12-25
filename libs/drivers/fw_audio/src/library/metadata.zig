//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified zero-heap metadata extractor (`RA8FW-1696`) normalizing ID3v1,
//! ID3v2 (v2.2/v2.3/v2.4), VorbisComment (raw, FLAC, Ogg/Opus, Ogg/Vorbis),
//! and MP4/iTunes `ilst` atoms into a single freestanding `TrackMeta`.

const std = @import("std");
pub const id3 = @import("metadata_id3.zig");

pub const ParseError = error{
    UnsupportedFormat,
    Truncated,
    MalformedHeader,
    InvalidSynchsafe,
};

/// Fixed-capacity UTF-8 string stored inline with zero heap allocation.
pub fn FixedStr(comptime cap: usize) type {
    comptime {
        std.debug.assert(cap > 0 and cap <= std.math.maxInt(u16));
    }
    return struct {
        const Self = @This();

        pub const capacity: usize = cap;

        buf: [cap]u8 = @splat(0),
        len: u16 = 0,

        pub fn fromSlice(s: []const u8) Self {
            var self: Self = .{};
            self.set(s);
            return self;
        }

        pub fn clear(self: *Self) void {
            self.len = 0;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.len == 0;
        }

        pub fn slice(self: *const Self) []const u8 {
            return self.buf[0..self.len];
        }

        pub fn set(self: *Self, s: []const u8) void {
            self.len = 0;
            self.appendSlice(s);
        }

        pub fn setTrimmed(self: *Self, s: []const u8) void {
            const trimmed = std.mem.trim(u8, s, " \t\r\n\x00");
            self.set(trimmed);
        }

        pub fn appendByte(self: *Self, b: u8) void {
            if (self.len < cap) {
                self.buf[self.len] = b;
                self.len += 1;
            }
        }

        /// Appends UTF-8 bytes without splitting a multi-byte UTF-8 codepoint.
        pub fn appendSlice(self: *Self, s: []const u8) void {
            const avail = cap - self.len;
            if (avail == 0 or s.len == 0) return;
            if (s.len <= avail) {
                @memcpy(self.buf[self.len .. self.len + s.len], s);
                self.len += @intCast(s.len);
                return;
            }
            var copy_len = avail;
            while (copy_len > 0 and (s[copy_len] & 0xC0) == 0x80) {
                copy_len -= 1;
            }
            if (copy_len > 0) {
                @memcpy(self.buf[self.len .. self.len + copy_len], s[0..copy_len]);
                self.len += @intCast(copy_len);
            }
        }

        pub fn eql(self: *const Self, other: []const u8) bool {
            return std.mem.eql(u8, self.slice(), other);
        }

        pub fn eqlIgnoreCase(self: *const Self, other: []const u8) bool {
            return std.ascii.eqlIgnoreCase(self.slice(), other);
        }
    };
}

pub const TagFormat = enum(u8) {
    none = 0,
    id3v1 = 1,
    id3v2_2 = 2,
    id3v2_3 = 3,
    id3v2_4 = 4,
    vorbis_comment = 5,
    flac = 6,
    opus_tags = 7,
    mp4_ilst = 8,
};

/// Embedded artwork span referencing bytes inside the parsed input buffer.
pub const CoverArtRef = struct {
    present: bool = false,
    offset: u32 = 0,
    length: u32 = 0,
    picture_type: u8 = 0,
    mime: FixedStr(32) = .{},

    pub fn bytes(self: *const CoverArtRef, source: []const u8) ?[]const u8 {
        if (!self.present) return null;
        const start: usize = self.offset;
        if (start > source.len or self.length > source.len - start) return null;
        return source[start .. start + self.length];
    }
};

/// Normalized track metadata shared across codecs, catalog, and playlists.
pub const TrackMeta = struct {
    title: FixedStr(128) = .{},
    artist: FixedStr(128) = .{},
    album_artist: FixedStr(128) = .{},
    album: FixedStr(128) = .{},
    genre: FixedStr(64) = .{},
    comment: FixedStr(128) = .{},
    year: u16 = 0,
    track_number: u16 = 0,
    track_total: u16 = 0,
    disc_number: u16 = 0,
    disc_total: u16 = 0,
    bpm: u16 = 0,
    duration_ms: u32 = 0,
    sample_rate_hz: u32 = 0,
    channels: u8 = 0,
    bits_per_sample: u8 = 0,
    compilation: bool = false,
    replaygain_track_gain_millidb: ?i32 = null,
    replaygain_album_gain_millidb: ?i32 = null,
    replaygain_track_peak_q15: ?u32 = null,
    replaygain_album_peak_q15: ?u32 = null,
    cover_art: CoverArtRef = .{},
    source_format: TagFormat = .none,

    pub fn reset(self: *TrackMeta) void {
        self.* = .{};
    }

    pub fn effectiveAlbumArtist(self: *const TrackMeta) []const u8 {
        if (!self.album_artist.isEmpty()) return self.album_artist.slice();
        return self.artist.slice();
    }
};

pub const parseId3v1 = id3.parseId3v1;
pub const parseId3v2 = id3.parseId3v2;

/// Auto-detects container/tag format and populates `out`.
pub fn extract(data: []const u8, out: *TrackMeta) ParseError!void {
    out.reset();
    if (data.len >= 10 and std.mem.eql(u8, data[0..3], "ID3")) {
        const tag_total = id3.id3v2TotalSize(data) catch 0;
        if (tag_total > 0 and tag_total + 4 <= data.len and
            std.mem.eql(u8, data[tag_total .. tag_total + 4], "fLaC"))
        {
            try parseFlacAt(data, tag_total, out);
            var id3_tmp: TrackMeta = .{};
            parseId3v2(data[0..tag_total], &id3_tmp) catch {};
            mergeMissing(out, &id3_tmp);
            return;
        }
        try parseId3v2(data, out);
        if (data.len >= 128 and std.mem.eql(u8, data[data.len - 128 .. data.len - 125], "TAG")) {
            var v1_tmp: TrackMeta = .{};
            parseId3v1(data, &v1_tmp) catch {};
            mergeMissing(out, &v1_tmp);
        }
        return;
    }
    if (data.len >= 4 and std.mem.eql(u8, data[0..4], "fLaC")) {
        return parseFlacAt(data, 0, out);
    }
    if (data.len >= 4 and std.mem.eql(u8, data[0..4], "OggS")) {
        return parseOgg(data, out);
    }
    if (data.len >= 8 and std.mem.eql(u8, data[0..8], "OpusTags")) {
        return parseOpusTags(data, out);
    }
    if (isMp4Buffer(data)) {
        return parseMp4(data, out);
    }
    if (data.len >= 128 and std.mem.eql(u8, data[data.len - 128 .. data.len - 125], "TAG")) {
        return parseId3v1(data, out);
    }
    return error.UnsupportedFormat;
}

/// Parses a raw VorbisComment block (little-endian vendor string + key=value list).
pub fn parseVorbisComment(data: []const u8, out: *TrackMeta) ParseError!void {
    if (data.len < 8) return error.Truncated;
    const vendor_len: usize = std.mem.readInt(u32, data[0..4], .little);
    if (vendor_len > data.len - 8) return error.Truncated;
    var pos: usize = 4 + vendor_len;
    const count: usize = std.mem.readInt(u32, data[pos .. pos + 4][0..4], .little);
    pos += 4;

    if (out.source_format == .none) out.source_format = .vorbis_comment;

    var i: usize = 0;
    while (i < count) : (i += 1) {
        if (pos + 4 > data.len) return error.Truncated;
        const entry_len: usize = std.mem.readInt(u32, data[pos .. pos + 4][0..4], .little);
        pos += 4;
        if (entry_len > data.len - pos) return error.Truncated;
        const entry = data[pos .. pos + entry_len];
        pos += entry_len;
        if (std.mem.indexOfScalar(u8, entry, '=')) |eq| {
            applyVorbisTag(entry[0..eq], entry[eq + 1 ..], out);
        }
    }
}

/// Parses an `OpusTags` packet header and embedded VorbisComment list.
pub fn parseOpusTags(data: []const u8, out: *TrackMeta) ParseError!void {
    if (data.len < 16) return error.Truncated;
    if (!std.mem.eql(u8, data[0..8], "OpusTags")) return error.UnsupportedFormat;
    out.source_format = .opus_tags;
    return parseVorbisComment(data[8..], out);
}

/// Parses FLAC metadata blocks (`STREAMINFO`, `VORBIS_COMMENT`, `PICTURE`).
pub fn parseFlac(data: []const u8, out: *TrackMeta) ParseError!void {
    out.reset();
    return parseFlacAt(data, 0, out);
}

fn parseFlacAt(data: []const u8, base_offset: usize, out: *TrackMeta) ParseError!void {
    if (base_offset + 4 > data.len) return error.Truncated;
    if (!std.mem.eql(u8, data[base_offset .. base_offset + 4], "fLaC")) {
        return error.UnsupportedFormat;
    }
    out.source_format = .flac;
    var pos = base_offset + 4;
    while (pos + 4 <= data.len) {
        const hdr = data[pos];
        const is_last = (hdr & 0x80) != 0;
        const block_type = hdr & 0x7F;
        const block_len: usize = (@as(usize, data[pos + 1]) << 16) |
            (@as(usize, data[pos + 2]) << 8) |
            @as(usize, data[pos + 3]);
        pos += 4;
        if (pos + block_len > data.len) return error.Truncated;
        const payload = data[pos .. pos + block_len];

        switch (block_type) {
            0 => parseFlacStreamInfo(payload, out),
            4 => parseVorbisComment(payload, out) catch {},
            6 => parseFlacPicture(payload, pos, out),
            else => {},
        }
        pos += block_len;
        if (is_last) break;
    }
}

/// Parses Ogg container pages for Opus (`OpusHead`/`OpusTags`) or Vorbis headers.
pub fn parseOgg(data: []const u8, out: *TrackMeta) ParseError!void {
    if (data.len < 27 or !std.mem.eql(u8, data[0..4], "OggS")) {
        return error.UnsupportedFormat;
    }
    var pos: usize = 0;
    var pages_scanned: u32 = 0;
    var found_tags = false;
    while (pos + 27 <= data.len and pages_scanned < 16) : (pages_scanned += 1) {
        if (!std.mem.eql(u8, data[pos .. pos + 4], "OggS")) break;
        const seg_count: usize = data[pos + 26];
        const seg_table_start = pos + 27;
        const body_start = seg_table_start + seg_count;
        if (body_start > data.len) return error.Truncated;

        var body_len: usize = 0;
        for (data[seg_table_start..body_start]) |seg| body_len += seg;
        if (body_start + body_len > data.len) return error.Truncated;

        const body = data[body_start .. body_start + body_len];
        if (body.len >= 19 and std.mem.eql(u8, body[0..8], "OpusHead")) {
            out.channels = body[9];
            out.sample_rate_hz = 48_000;
            out.source_format = .opus_tags;
        } else if (body.len >= 16 and std.mem.eql(u8, body[0..8], "OpusTags")) {
            try parseOpusTags(body, out);
            found_tags = true;
            break;
        } else if (body.len >= 30 and body[0] == 1 and std.mem.eql(u8, body[1..7], "vorbis")) {
            out.channels = body[11];
            out.sample_rate_hz = std.mem.readInt(u32, body[12..16], .little);
            out.source_format = .vorbis_comment;
        } else if (body.len >= 15 and body[0] == 3 and std.mem.eql(u8, body[1..7], "vorbis")) {
            out.source_format = .vorbis_comment;
            try parseVorbisComment(body[7..], out);
            found_tags = true;
            break;
        }
        pos = body_start + body_len;
    }
    if (!found_tags and out.source_format == .none) return error.UnsupportedFormat;
}

/// Parses ISO BMFF / MP4 / M4A / M4B `mvhd` and `moov/udta/meta/ilst` atoms.
pub fn parseMp4(data: []const u8, out: *TrackMeta) ParseError!void {
    if (!isMp4Buffer(data)) return error.UnsupportedFormat;
    out.reset();
    out.source_format = .mp4_ilst;
    parseMp4Container(data, 0, data.len, 0, out);
}

/// Parses a ReplayGain string like `"-7.35 dB"` or `"+1.2 dB"` into milli-dB.
pub fn parseReplayGainDbToMilliDb(raw: []const u8) ?i32 {
    const s = std.mem.trim(u8, raw, " \t\r\n");
    if (s.len == 0) return null;
    var i: usize = 0;
    var neg = false;
    if (s[i] == '-') {
        neg = true;
        i += 1;
    } else if (s[i] == '+') {
        i += 1;
    }
    if (i >= s.len or !std.ascii.isDigit(s[i])) return null;

    var whole: i32 = 0;
    while (i < s.len and std.ascii.isDigit(s[i])) : (i += 1) {
        whole = whole * 10 + @as(i32, s[i] - '0');
        if (whole > 1000) return null;
    }
    var frac: i32 = 0;
    var scale: i32 = 100;
    if (i < s.len and s[i] == '.') {
        i += 1;
        while (i < s.len and std.ascii.isDigit(s[i])) : (i += 1) {
            if (scale > 0) {
                frac += @as(i32, s[i] - '0') * scale;
                scale = @divTrunc(scale, 10);
            }
        }
    }
    const mag = whole * 1000 + frac;
    return if (neg) -mag else mag;
}

/// Parses a ReplayGain peak string like `"0.988525"` into Q15 (`1.0 == 32768`).
pub fn parseReplayGainPeakToQ15(raw: []const u8) ?u32 {
    const s = std.mem.trim(u8, raw, " \t\r\n");
    if (s.len == 0) return null;
    var i: usize = 0;
    if (s[i] == '+') i += 1;
    if (i >= s.len or (!std.ascii.isDigit(s[i]) and s[i] != '.')) return null;

    var whole: u64 = 0;
    while (i < s.len and std.ascii.isDigit(s[i])) : (i += 1) {
        whole = whole * 10 + @as(u64, s[i] - '0');
        if (whole > 16) return null;
    }
    var frac_num: u64 = 0;
    var frac_den: u64 = 1;
    if (i < s.len and s[i] == '.') {
        i += 1;
        while (i < s.len and std.ascii.isDigit(s[i])) : (i += 1) {
            if (frac_den < 1_000_000) {
                frac_num = frac_num * 10 + @as(u64, s[i] - '0');
                frac_den *= 10;
            }
        }
    }
    const q15_whole = whole * 32768;
    const q15_frac = (frac_num * 32768 + (frac_den / 2)) / frac_den;
    return @intCast(q15_whole + q15_frac);
}

/// Extracts a 4-digit year from prefixes like `"2024"` or `"2024-05-12"`.
pub fn parseYearPrefix(raw: []const u8) u16 {
    const s = std.mem.trim(u8, raw, " \t\r\n\x00");
    if (s.len < 4) return 0;
    var y: u16 = 0;
    for (s[0..4]) |c| {
        if (!std.ascii.isDigit(c)) return 0;
        y = y * 10 + @as(u16, c - '0');
    }
    return y;
}

// Shared internal helpers used across `metadata.zig` and `metadata_id3.zig`.

pub fn recordCoverArt(out: *TrackMeta, offset: u32, length: u32, pic_type: u8, mime: []const u8) void {
    if (out.cover_art.present and out.cover_art.picture_type == 3 and pic_type != 3) return;
    out.cover_art = .{
        .present = true,
        .offset = offset,
        .length = length,
        .picture_type = pic_type,
        .mime = FixedStr(32).fromSlice(mime),
    };
}

pub fn applyVorbisTag(key: []const u8, val_raw: []const u8, out: *TrackMeta) void {
    const val = std.mem.trim(u8, val_raw, " \t\r\n\x00");
    if (val.len == 0) return;

    if (std.ascii.eqlIgnoreCase(key, "TITLE")) {
        out.title.set(val);
    } else if (std.ascii.eqlIgnoreCase(key, "ARTIST")) {
        out.artist.set(val);
    } else if (std.ascii.eqlIgnoreCase(key, "ALBUMARTIST") or std.ascii.eqlIgnoreCase(key, "ALBUM_ARTIST") or std.ascii.eqlIgnoreCase(key, "ALBUM ARTIST")) {
        out.album_artist.set(val);
    } else if (std.ascii.eqlIgnoreCase(key, "ALBUM")) {
        out.album.set(val);
    } else if (std.ascii.eqlIgnoreCase(key, "GENRE")) {
        id3.normalizeGenre(val, &out.genre);
    } else if (std.ascii.eqlIgnoreCase(key, "DATE") or std.ascii.eqlIgnoreCase(key, "YEAR")) {
        const y = parseYearPrefix(val);
        if (y != 0) out.year = y;
    } else if (std.ascii.eqlIgnoreCase(key, "TRACKNUMBER")) {
        parsePair(val, &out.track_number, &out.track_total);
    } else if (std.ascii.eqlIgnoreCase(key, "TRACKTOTAL") or std.ascii.eqlIgnoreCase(key, "TOTALTRACKS")) {
        out.track_total = parseU16(val);
    } else if (std.ascii.eqlIgnoreCase(key, "DISCNUMBER")) {
        parsePair(val, &out.disc_number, &out.disc_total);
    } else if (std.ascii.eqlIgnoreCase(key, "DISCTOTAL") or std.ascii.eqlIgnoreCase(key, "TOTALDISCS")) {
        out.disc_total = parseU16(val);
    } else if (std.ascii.eqlIgnoreCase(key, "BPM")) {
        out.bpm = parseU16(val);
    } else if (std.ascii.eqlIgnoreCase(key, "COMPILATION")) {
        out.compilation = std.mem.eql(u8, val, "1") or std.ascii.eqlIgnoreCase(val, "true");
    } else if (std.ascii.eqlIgnoreCase(key, "COMMENT") or std.ascii.eqlIgnoreCase(key, "DESCRIPTION")) {
        if (out.comment.isEmpty()) out.comment.set(val);
    } else if (std.ascii.eqlIgnoreCase(key, "REPLAYGAIN_TRACK_GAIN")) {
        out.replaygain_track_gain_millidb = parseReplayGainDbToMilliDb(val);
    } else if (std.ascii.eqlIgnoreCase(key, "REPLAYGAIN_ALBUM_GAIN")) {
        out.replaygain_album_gain_millidb = parseReplayGainDbToMilliDb(val);
    } else if (std.ascii.eqlIgnoreCase(key, "REPLAYGAIN_TRACK_PEAK")) {
        out.replaygain_track_peak_q15 = parseReplayGainPeakToQ15(val);
    } else if (std.ascii.eqlIgnoreCase(key, "REPLAYGAIN_ALBUM_PEAK")) {
        out.replaygain_album_peak_q15 = parseReplayGainPeakToQ15(val);
    }
}

pub fn parsePair(raw: []const u8, first: *u16, second: *u16) void {
    if (std.mem.indexOfScalar(u8, raw, '/')) |slash| {
        first.* = parseU16(raw[0..slash]);
        second.* = parseU16(raw[slash + 1 ..]);
    } else {
        first.* = parseU16(raw);
    }
}

pub fn parseU16(raw: []const u8) u16 {
    const s = std.mem.trim(u8, raw, " \t\r\n");
    var acc: u32 = 0;
    for (s) |c| {
        if (!std.ascii.isDigit(c)) break;
        acc = acc * 10 + @as(u32, c - '0');
        if (acc > std.math.maxInt(u16)) return std.math.maxInt(u16);
    }
    return @intCast(acc);
}

pub fn parseU32(raw: []const u8) u32 {
    const s = std.mem.trim(u8, raw, " \t\r\n");
    var acc: u64 = 0;
    for (s) |c| {
        if (!std.ascii.isDigit(c)) break;
        acc = acc * 10 + @as(u64, c - '0');
        if (acc > std.math.maxInt(u32)) return std.math.maxInt(u32);
    }
    return @intCast(acc);
}

// Private FLAC & MP4 helpers

fn parseFlacStreamInfo(payload: []const u8, out: *TrackMeta) void {
    if (payload.len < 18) return;
    const word = std.mem.readInt(u64, payload[10..18], .big);
    const sr: u32 = @intCast((word >> 44) & 0xF_FFFF);
    const ch: u8 = @intCast(((word >> 41) & 0x7) + 1);
    const bps: u8 = @intCast(((word >> 36) & 0x1F) + 1);
    const total_samples: u64 = word & 0xF_FFFF_FFFF;
    out.sample_rate_hz = sr;
    out.channels = ch;
    out.bits_per_sample = bps;
    if (sr > 0 and total_samples > 0) {
        const ms = (total_samples * 1000) / sr;
        out.duration_ms = @intCast(@min(ms, std.math.maxInt(u32)));
    }
}

fn parseFlacPicture(payload: []const u8, abs_offset: usize, out: *TrackMeta) void {
    if (payload.len < 32) return;
    var pos: usize = 0;
    const pic_type = std.mem.readInt(u32, payload[pos .. pos + 4][0..4], .big);
    pos += 4;
    const mime_len = std.mem.readInt(u32, payload[pos .. pos + 4][0..4], .big);
    pos += 4;
    if (payload.len - pos < 4 or mime_len > payload.len - pos - 4) return;
    const mime = payload[pos .. pos + mime_len];
    pos += mime_len;
    const desc_len = std.mem.readInt(u32, payload[pos .. pos + 4][0..4], .big);
    pos += 4;
    if (payload.len - pos < 20 or desc_len > payload.len - pos - 20) return;
    pos += desc_len + 16;
    const data_len = std.mem.readInt(u32, payload[pos .. pos + 4][0..4], .big);
    pos += 4;
    if (data_len == 0 or data_len > payload.len - pos) return;
    const art_off = abs_offset + pos;
    if (art_off > std.math.maxInt(u32)) return;

    recordCoverArt(
        out,
        @intCast(art_off),
        data_len,
        @intCast(@min(pic_type, 255)),
        mime,
    );
}

fn isMp4Buffer(data: []const u8) bool {
    if (data.len < 8) return false;
    const tag = data[4..8];
    return std.mem.eql(u8, tag, "ftyp") or std.mem.eql(u8, tag, "moov") or std.mem.eql(u8, tag, "free");
}

fn parseMp4Container(data: []const u8, start: usize, end: usize, depth: u8, out: *TrackMeta) void {
    if (depth > 8) return;
    var pos = start;
    while (pos + 8 <= end) {
        const size32 = std.mem.readInt(u32, data[pos .. pos + 4][0..4], .big);
        const atom_type = data[pos + 4 .. pos + 8];
        var hdr_len: usize = 8;
        var box_size: usize = size32;
        if (size32 == 1) {
            if (pos + 16 > end) break;
            const size64 = std.mem.readInt(u64, data[pos + 8 .. pos + 16][0..8], .big);
            if (size64 > end - pos) break;
            box_size = @intCast(size64);
            hdr_len = 16;
        } else if (size32 == 0) {
            box_size = end - pos;
        }
        if (box_size < hdr_len or box_size > end - pos) break;

        const body_start = pos + hdr_len;
        const body_end = pos + box_size;

        if (std.mem.eql(u8, atom_type, "moov") or std.mem.eql(u8, atom_type, "udta")) {
            parseMp4Container(data, body_start, body_end, depth + 1, out);
        } else if (std.mem.eql(u8, atom_type, "meta")) {
            if (body_start + 4 <= body_end) {
                parseMp4Container(data, body_start + 4, body_end, depth + 1, out);
            }
        } else if (std.mem.eql(u8, atom_type, "ilst")) {
            parseMp4Ilst(data, body_start, body_end, out);
        } else if (std.mem.eql(u8, atom_type, "mvhd")) {
            parseMp4Mvhd(data[body_start..body_end], out);
        }
        pos = body_end;
    }
}

fn parseMp4Mvhd(body: []const u8, out: *TrackMeta) void {
    if (body.len < 20) return;
    const version = body[0];
    if (version == 0 and body.len >= 20) {
        const timescale = std.mem.readInt(u32, body[12..16], .big);
        const duration = std.mem.readInt(u32, body[16..20], .big);
        if (timescale > 0) {
            const ms = (@as(u64, duration) * 1000) / timescale;
            out.duration_ms = @intCast(@min(ms, std.math.maxInt(u32)));
        }
    } else if (version == 1 and body.len >= 32) {
        const timescale = std.mem.readInt(u32, body[20..24], .big);
        const duration = std.mem.readInt(u64, body[24..32], .big);
        if (timescale > 0) {
            const ms = (@as(u128, duration) * 1000) / @as(u128, timescale);
            out.duration_ms = @intCast(@min(ms, std.math.maxInt(u32)));
        }
    }
}

fn parseMp4Ilst(data: []const u8, start: usize, end: usize, out: *TrackMeta) void {
    var pos = start;
    while (pos + 8 <= end) {
        const box_size: usize = std.mem.readInt(u32, data[pos .. pos + 4][0..4], .big);
        const atom_type = data[pos + 4 .. pos + 8];
        if (box_size < 8 or box_size > end - pos) break;
        const item_start = pos + 8;
        const item_end = pos + box_size;

        if (std.mem.eql(u8, atom_type, "----")) {
            parseMp4Freeform(data, item_start, item_end, out);
        } else {
            parseMp4IlstItem(data, atom_type, item_start, item_end, out);
        }
        pos = item_end;
    }
}

const Mp4DataAtom = struct {
    type_indicator: u32,
    abs_offset: usize,
    payload: []const u8,
};

fn findMp4DataAtom(data: []const u8, start: usize, end: usize) ?Mp4DataAtom {
    var pos = start;
    while (pos + 8 <= end) {
        const sz: usize = std.mem.readInt(u32, data[pos .. pos + 4][0..4], .big);
        const kind = data[pos + 4 .. pos + 8];
        if (sz < 8 or sz > end - pos) break;
        if (std.mem.eql(u8, kind, "data") and sz >= 16) {
            const type_ind = std.mem.readInt(u32, data[pos + 8 .. pos + 12][0..4], .big);
            return .{
                .type_indicator = type_ind,
                .abs_offset = pos + 16,
                .payload = data[pos + 16 .. pos + sz],
            };
        }
        pos += sz;
    }
    return null;
}

fn parseMp4IlstItem(data: []const u8, atom_type: []const u8, start: usize, end: usize, out: *TrackMeta) void {
    const atom = findMp4DataAtom(data, start, end) orelse return;
    if (std.mem.eql(u8, atom_type, "\xA9nam")) {
        decodeMp4Text(atom, &out.title);
    } else if (std.mem.eql(u8, atom_type, "\xA9ART")) {
        decodeMp4Text(atom, &out.artist);
    } else if (std.mem.eql(u8, atom_type, "aART")) {
        decodeMp4Text(atom, &out.album_artist);
    } else if (std.mem.eql(u8, atom_type, "\xA9alb")) {
        decodeMp4Text(atom, &out.album);
    } else if (std.mem.eql(u8, atom_type, "\xA9gen")) {
        var tmp: FixedStr(64) = .{};
        decodeMp4Text(atom, &tmp);
        id3.normalizeGenre(tmp.slice(), &out.genre);
    } else if (std.mem.eql(u8, atom_type, "gnre")) {
        if (atom.payload.len >= 2) {
            const idx = std.mem.readInt(u16, atom.payload[0..2], .big);
            if (idx > 0) {
                if (id3.id3v1GenreName(@intCast(@min(idx - 1, 255)))) |g| out.genre.set(g);
            }
        }
    } else if (std.mem.eql(u8, atom_type, "\xA9day")) {
        var tmp: FixedStr(32) = .{};
        decodeMp4Text(atom, &tmp);
        out.year = parseYearPrefix(tmp.slice());
    } else if (std.mem.eql(u8, atom_type, "\xA9cmt")) {
        decodeMp4Text(atom, &out.comment);
    } else if (std.mem.eql(u8, atom_type, "trkn")) {
        if (atom.payload.len >= 4) out.track_number = std.mem.readInt(u16, atom.payload[2..4], .big);
        if (atom.payload.len >= 6) out.track_total = std.mem.readInt(u16, atom.payload[4..6], .big);
    } else if (std.mem.eql(u8, atom_type, "disk")) {
        if (atom.payload.len >= 4) out.disc_number = std.mem.readInt(u16, atom.payload[2..4], .big);
        if (atom.payload.len >= 6) out.disc_total = std.mem.readInt(u16, atom.payload[4..6], .big);
    } else if (std.mem.eql(u8, atom_type, "tmpo")) {
        if (atom.payload.len >= 2) out.bpm = std.mem.readInt(u16, atom.payload[0..2], .big);
    } else if (std.mem.eql(u8, atom_type, "cpil")) {
        if (atom.payload.len >= 1) out.compilation = atom.payload[0] != 0;
    } else if (std.mem.eql(u8, atom_type, "covr")) {
        if (atom.payload.len > 0) {
            const mime = switch (atom.type_indicator) {
                13 => "image/jpeg",
                14 => "image/png",
                else => "application/octet-stream",
            };
            if (atom.abs_offset <= std.math.maxInt(u32) and atom.payload.len <= std.math.maxInt(u32)) {
                recordCoverArt(out, @intCast(atom.abs_offset), @intCast(atom.payload.len), 3, mime);
            }
        }
    }
}

fn parseMp4Freeform(data: []const u8, start: usize, end: usize, out: *TrackMeta) void {
    var name: []const u8 = &.{};
    var data_atom: ?Mp4DataAtom = null;
    var pos = start;
    while (pos + 8 <= end) {
        const sz: usize = std.mem.readInt(u32, data[pos .. pos + 4][0..4], .big);
        const kind = data[pos + 4 .. pos + 8];
        if (sz < 8 or sz > end - pos) break;
        if (std.mem.eql(u8, kind, "name") and sz >= 12) {
            name = data[pos + 12 .. pos + sz];
        } else if (std.mem.eql(u8, kind, "data") and sz >= 16) {
            data_atom = .{
                .type_indicator = std.mem.readInt(u32, data[pos + 8 .. pos + 12][0..4], .big),
                .abs_offset = pos + 16,
                .payload = data[pos + 16 .. pos + sz],
            };
        }
        pos += sz;
    }
    if (name.len > 0) {
        if (data_atom) |da| {
            var val: FixedStr(64) = .{};
            decodeMp4Text(da, &val);
            applyVorbisTag(name, val.slice(), out);
        }
    }
}

fn decodeMp4Text(atom: Mp4DataAtom, out: anytype) void {
    if (atom.type_indicator == 2) {
        id3.decodeUtf16(atom.payload, .big, out);
    } else {
        out.setTrimmed(atom.payload);
    }
}

fn mergeMissing(dst: *TrackMeta, src: *const TrackMeta) void {
    if (dst.title.isEmpty()) dst.title = src.title;
    if (dst.artist.isEmpty()) dst.artist = src.artist;
    if (dst.album_artist.isEmpty()) dst.album_artist = src.album_artist;
    if (dst.album.isEmpty()) dst.album = src.album;
    if (dst.genre.isEmpty()) dst.genre = src.genre;
    if (dst.comment.isEmpty()) dst.comment = src.comment;
    if (dst.year == 0) dst.year = src.year;
    if (dst.track_number == 0) dst.track_number = src.track_number;
    if (dst.track_total == 0) dst.track_total = src.track_total;
    if (dst.disc_number == 0) dst.disc_number = src.disc_number;
    if (dst.disc_total == 0) dst.disc_total = src.disc_total;
    if (dst.bpm == 0) dst.bpm = src.bpm;
    if (dst.duration_ms == 0) dst.duration_ms = src.duration_ms;
    if (!dst.cover_art.present and src.cover_art.present) dst.cover_art = src.cover_art;
}

const testing = std.testing;

fn putSynchsafe(dst: *[4]u8, val: u32) void {
    dst[0] = @intCast((val >> 21) & 0x7F);
    dst[1] = @intCast((val >> 14) & 0x7F);
    dst[2] = @intCast((val >> 7) & 0x7F);
    dst[3] = @intCast(val & 0x7F);
}

fn appendId3v23Frame(buf: []u8, pos: *usize, fid: *const [4]u8, payload: []const u8) void {
    @memcpy(buf[pos.* .. pos.* + 4], fid);
    std.mem.writeInt(u32, buf[pos.* + 4 .. pos.* + 8][0..4], @intCast(payload.len), .big);
    buf[pos.* + 8] = 0;
    buf[pos.* + 9] = 0;
    pos.* += 10;
    @memcpy(buf[pos.* .. pos.* + payload.len], payload);
    pos.* += payload.len;
}

test "ID3v2.3 UTF-8/UTF-16/Latin-1, TCON numeric genre, TXXX ReplayGain, and APIC" {
    var buf: [512]u8 = @splat(0);
    @memcpy(buf[0..3], "ID3");
    buf[3] = 3;
    var pos: usize = 10;

    const tit2 = [_]u8{ 0x01, 0xFF, 0xFE, 'C', 0, 'a', 0, 'f', 0, 0xE9, 0 };
    appendId3v23Frame(&buf, &pos, "TIT2", &tit2);
    appendId3v23Frame(&buf, &pos, "TPE1", "\x00Miles Davis");
    appendId3v23Frame(&buf, &pos, "TALB", "\x03Kind of Blue");
    appendId3v23Frame(&buf, &pos, "TCON", "\x00(8)");
    appendId3v23Frame(&buf, &pos, "TYER", "\x001959");
    appendId3v23Frame(&buf, &pos, "TRCK", "\x001/5");
    appendId3v23Frame(&buf, &pos, "TPOS", "\x001/2");
    appendId3v23Frame(&buf, &pos, "TXXX", "\x00REPLAYGAIN_TRACK_GAIN\x00-6.25 dB");
    appendId3v23Frame(&buf, &pos, "TXXX", "\x00REPLAYGAIN_TRACK_PEAK\x000.950000");
    appendId3v23Frame(&buf, &pos, "APIC", "\x00image/jpeg\x00\x03Front\x00\xFF\xD8\xFF\xE0FAKEJPEG");

    putSynchsafe(buf[6..10], @intCast(pos - 10));

    var meta: TrackMeta = .{};
    try extract(buf[0..pos], &meta);

    try testing.expectEqual(TagFormat.id3v2_3, meta.source_format);
    try testing.expectEqualStrings("Caf\xC3\xA9", meta.title.slice());
    try testing.expectEqualStrings("Miles Davis", meta.artist.slice());
    try testing.expectEqualStrings("Kind of Blue", meta.album.slice());
    try testing.expectEqualStrings("Jazz", meta.genre.slice());
    try testing.expectEqual(@as(u16, 1959), meta.year);
    try testing.expectEqual(@as(u16, 1), meta.track_number);
    try testing.expectEqual(@as(u16, 5), meta.track_total);
    try testing.expectEqual(@as(u16, 1), meta.disc_number);
    try testing.expectEqual(@as(u16, 2), meta.disc_total);
    try testing.expectEqual(@as(?i32, -6250), meta.replaygain_track_gain_millidb);
    try testing.expectEqual(@as(?u32, 31130), meta.replaygain_track_peak_q15);
    try testing.expect(meta.cover_art.present);
    try testing.expectEqualStrings("image/jpeg", meta.cover_art.mime.slice());
    try testing.expectEqualStrings("\xFF\xD8\xFF\xE0FAKEJPEG", meta.cover_art.bytes(buf[0..pos]).?);
}

test "FLAC STREAMINFO + VORBIS_COMMENT + PICTURE extraction" {
    var buf: [512]u8 = @splat(0);
    var pos: usize = 0;
    @memcpy(buf[0..4], "fLaC");
    pos = 4;

    buf[pos] = 0x00;
    buf[pos + 3] = 34;
    pos += 4;
    const packed_word: u64 = (@as(u64, 44100) << 44) | (@as(u64, 1) << 41) | (@as(u64, 15) << 36) | 441000;
    std.mem.writeInt(u64, buf[pos + 10 .. pos + 18][0..8], packed_word, .big);
    pos += 34;

    const vc_hdr_pos = pos;
    pos += 4;
    const vc_start = pos;
    const vendor = "ra8-flac";
    std.mem.writeInt(u32, buf[pos .. pos + 4][0..4], vendor.len, .little);
    pos += 4;
    @memcpy(buf[pos .. pos + vendor.len], vendor);
    pos += vendor.len;
    const comments = [_][]const u8{
        "TITLE=So What",
        "ARTIST=Miles Davis",
        "ALBUMARTIST=Miles Davis Sextet",
        "ALBUM=Kind of Blue",
        "GENRE=Jazz",
        "DATE=1959-08-17",
        "TRACKNUMBER=1",
        "TRACKTOTAL=5",
        "REPLAYGAIN_ALBUM_GAIN=-8.10 dB",
    };
    std.mem.writeInt(u32, buf[pos .. pos + 4][0..4], comments.len, .little);
    pos += 4;
    for (comments) |c| {
        std.mem.writeInt(u32, buf[pos .. pos + 4][0..4], @intCast(c.len), .little);
        pos += 4;
        @memcpy(buf[pos .. pos + c.len], c);
        pos += c.len;
    }
    const vc_len = pos - vc_start;
    buf[vc_hdr_pos] = 0x04;
    buf[vc_hdr_pos + 1] = @intCast((vc_len >> 16) & 0xFF);
    buf[vc_hdr_pos + 2] = @intCast((vc_len >> 8) & 0xFF);
    buf[vc_hdr_pos + 3] = @intCast(vc_len & 0xFF);

    const pic_hdr_pos = pos;
    pos += 4;
    const pic_start = pos;
    std.mem.writeInt(u32, buf[pos .. pos + 4][0..4], 3, .big);
    pos += 4;
    const mime = "image/png";
    std.mem.writeInt(u32, buf[pos .. pos + 4][0..4], mime.len, .big);
    pos += 4;
    @memcpy(buf[pos .. pos + mime.len], mime);
    pos += mime.len;
    std.mem.writeInt(u32, buf[pos .. pos + 4][0..4], 0, .big);
    pos += 20;
    const png_bytes = "\x89PNG\r\n\x1a\nFAKE";
    std.mem.writeInt(u32, buf[pos .. pos + 4][0..4], png_bytes.len, .big);
    pos += 4;
    @memcpy(buf[pos .. pos + png_bytes.len], png_bytes);
    pos += png_bytes.len;
    const pic_len = pos - pic_start;
    buf[pic_hdr_pos] = 0x80 | 0x06;
    buf[pic_hdr_pos + 1] = @intCast((pic_len >> 16) & 0xFF);
    buf[pic_hdr_pos + 2] = @intCast((pic_len >> 8) & 0xFF);
    buf[pic_hdr_pos + 3] = @intCast(pic_len & 0xFF);

    var meta: TrackMeta = .{};
    try extract(buf[0..pos], &meta);

    try testing.expectEqual(TagFormat.flac, meta.source_format);
    try testing.expectEqual(@as(u32, 44100), meta.sample_rate_hz);
    try testing.expectEqual(@as(u8, 2), meta.channels);
    try testing.expectEqual(@as(u8, 16), meta.bits_per_sample);
    try testing.expectEqual(@as(u32, 10_000), meta.duration_ms);
    try testing.expectEqualStrings("So What", meta.title.slice());
    try testing.expectEqualStrings("Miles Davis Sextet", meta.effectiveAlbumArtist());
    try testing.expectEqual(@as(u16, 1959), meta.year);
    try testing.expectEqual(@as(?i32, -8100), meta.replaygain_album_gain_millidb);
    try testing.expect(meta.cover_art.present);
    try testing.expectEqualStrings(png_bytes, meta.cover_art.bytes(buf[0..pos]).?);
}

fn writeMp4Box(buf: []u8, pos: *usize, tag: *const [4]u8, payload: []const u8) void {
    const total: u32 = @intCast(8 + payload.len);
    std.mem.writeInt(u32, buf[pos.* .. pos.* + 4][0..4], total, .big);
    @memcpy(buf[pos.* + 4 .. pos.* + 8], tag);
    @memcpy(buf[pos.* + 8 .. pos.* + 8 + payload.len], payload);
    pos.* += total;
}

fn buildMp4DataItem(out: []u8, atom: *const [4]u8, type_ind: u32, payload: []const u8) usize {
    const data_size: u32 = @intCast(16 + payload.len);
    const total_size: u32 = 8 + data_size;
    std.mem.writeInt(u32, out[0..4], total_size, .big);
    @memcpy(out[4..8], atom);
    std.mem.writeInt(u32, out[8..12], data_size, .big);
    @memcpy(out[12..16], "data");
    std.mem.writeInt(u32, out[16..20], type_ind, .big);
    std.mem.writeInt(u32, out[20..24], 0, .big);
    @memcpy(out[24 .. 24 + payload.len], payload);
    return total_size;
}

test "MP4/iTunes mvhd + moov/udta/meta/ilst normalization" {
    var ilst_body: [256]u8 = undefined;
    var ilen: usize = 0;
    ilen += buildMp4DataItem(ilst_body[ilen..], "\xA9nam", 1, "Dune Chapter 1");
    ilen += buildMp4DataItem(ilst_body[ilen..], "\xA9ART", 1, "Frank Herbert");
    ilen += buildMp4DataItem(ilst_body[ilen..], "\xA9alb", 1, "Dune");
    ilen += buildMp4DataItem(ilst_body[ilen..], "\xA9day", 1, "1965");
    ilen += buildMp4DataItem(ilst_body[ilen..], "trkn", 0, "\x00\x00\x00\x02\x00\x0A\x00\x00");
    ilen += buildMp4DataItem(ilst_body[ilen..], "covr", 13, "\xFF\xD8\xFF\xDBIMG");

    var meta_body: [320]u8 = @splat(0);
    var mpos: usize = 4;
    writeMp4Box(&meta_body, &mpos, "ilst", ilst_body[0..ilen]);

    var udta_body: [360]u8 = undefined;
    var upos: usize = 0;
    writeMp4Box(&udta_body, &upos, "meta", meta_body[0..mpos]);

    var mvhd_body: [20]u8 = @splat(0);
    std.mem.writeInt(u32, mvhd_body[12..16], 1000, .big);
    std.mem.writeInt(u32, mvhd_body[16..20], 98_765, .big);

    var moov_body: [420]u8 = undefined;
    var mopos: usize = 0;
    writeMp4Box(&moov_body, &mopos, "mvhd", &mvhd_body);
    writeMp4Box(&moov_body, &mopos, "udta", udta_body[0..upos]);

    var mp4: [512]u8 = undefined;
    var pos: usize = 0;
    writeMp4Box(&mp4, &pos, "ftyp", "M4B \x00\x00\x00\x00M4B mp42");
    writeMp4Box(&mp4, &pos, "moov", moov_body[0..mopos]);

    var meta: TrackMeta = .{};
    try extract(mp4[0..pos], &meta);

    try testing.expectEqual(TagFormat.mp4_ilst, meta.source_format);
    try testing.expectEqualStrings("Dune Chapter 1", meta.title.slice());
    try testing.expectEqualStrings("Frank Herbert", meta.artist.slice());
    try testing.expectEqualStrings("Dune", meta.album.slice());
    try testing.expectEqual(@as(u16, 1965), meta.year);
    try testing.expectEqual(@as(u16, 2), meta.track_number);
    try testing.expectEqual(@as(u16, 10), meta.track_total);
    try testing.expectEqual(@as(u32, 98_765), meta.duration_ms);
    try testing.expect(meta.cover_art.present);
    try testing.expectEqualStrings("image/jpeg", meta.cover_art.mime.slice());
    try testing.expectEqualStrings("\xFF\xD8\xFF\xDBIMG", meta.cover_art.bytes(mp4[0..pos]).?);
}

test "ID3v1.1 and UTF-8 safe truncation" {
    var v1: [128]u8 = @splat(0);
    @memcpy(v1[0..3], "TAG");
    @memcpy(v1[3..11], "BlueNote");
    @memcpy(v1[33..41], "Coltrane");
    @memcpy(v1[63..71], "GiantStp");
    @memcpy(v1[93..97], "1960");
    v1[125] = 0;
    v1[126] = 4;
    v1[127] = 8;

    var meta: TrackMeta = .{};
    try extract(&v1, &meta);
    try testing.expectEqual(TagFormat.id3v1, meta.source_format);
    try testing.expectEqualStrings("BlueNote", meta.title.slice());
    try testing.expectEqual(@as(u16, 4), meta.track_number);
    try testing.expectEqualStrings("Jazz", meta.genre.slice());

    var s: FixedStr(4) = .{};
    s.set("ab\xE2\x99\xAA");
    try testing.expectEqualStrings("ab", s.slice());
}

test "adversarial: MP4 mvhd v1 max u64 duration and FLAC huge PICTURE lengths do not overflow" {
    var mvhd: [32]u8 = @splat(0);
    mvhd[0] = 1;
    std.mem.writeInt(u32, mvhd[20..24], 1000, .big);
    std.mem.writeInt(u64, mvhd[24..32], std.math.maxInt(u64), .big);
    var meta: TrackMeta = .{};
    parseMp4Mvhd(&mvhd, &meta);
    try testing.expectEqual(std.math.maxInt(u32), meta.duration_ms);

    var pic: [36]u8 = @splat(0);
    std.mem.writeInt(u32, pic[0..4], 3, .big);
    std.mem.writeInt(u32, pic[4..8], std.math.maxInt(u32), .big);
    parseFlacPicture(&pic, 0, &meta);
    try testing.expect(!meta.cover_art.present);
}

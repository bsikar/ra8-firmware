//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-allocation streaming metadata parsers for `cpu1` (`AudioDaemon`):
//! - ID3v2.3 & ID3v2.4 tags + `APIC` cover-art stream offset locator
//! - FLAC `STREAMINFO`, `VORBIS_COMMENT`, and `PICTURE` offset locator
//! - Single-file CUE sheet parser (MM:SS:FF -> exact ms spans)
//!
//! Guarantees zero full-image RAM buffering (only exact stream byte offsets and
//! lengths are recorded) and UTF-8-safe bounded string truncation.

const std = @import("std");
const protocol = @import("protocol.zig");
const queue_mod = @import("queue.zig");
const decoder_mod = @import("decoder.zig");

pub const MetadataError = error{
    InvalidHeader,
    TruncatedStream,
    TooManyTracks,
};

/// Bounded UTF-8 string that truncates cleanly on UTF-8 codepoint boundaries.
pub fn FixedUtf8(comptime cap: usize) type {
    return struct {
        const Self = @This();
        pub const capacity = cap;

        buf: [cap]u8 = @splat(0),
        len: u16 = 0,

        pub fn clear(self: *Self) void {
            self.len = 0;
        }

        pub fn slice(self: *const Self) []const u8 {
            return self.buf[0..@min(@as(usize, self.len), cap)];
        }

        pub fn setUtf8(self: *Self, raw: []const u8) void {
            const trimmed = std.mem.trim(u8, raw, "\x00 \t\r\n");
            if (trimmed.len <= cap) {
                @memcpy(self.buf[0..trimmed.len], trimmed);
                self.len = @intCast(trimmed.len);
                return;
            }
            // Walk backward to avoid splitting a multi-byte UTF-8 sequence.
            var cut: usize = cap;
            while (cut > 0 and (trimmed[cut] & 0xC0) == 0x80) : (cut -= 1) {}
            @memcpy(self.buf[0..cut], trimmed[0..cut]);
            self.len = @intCast(cut);
        }

        pub fn setLatin1(self: *Self, raw: []const u8) void {
            var out_len: usize = 0;
            for (raw) |b| {
                if (b == 0) break;
                if (b < 0x80) {
                    if (out_len + 1 > cap) break;
                    self.buf[out_len] = b;
                    out_len += 1;
                } else {
                    if (out_len + 2 > cap) break;
                    self.buf[out_len] = 0xC0 | (b >> 6);
                    self.buf[out_len + 1] = 0x80 | (b & 0x3F);
                    out_len += 2;
                }
            }
            self.len = @intCast(out_len);
        }

        pub fn setUtf16(self: *Self, raw: []const u8) void {
            if (raw.len < 2) {
                self.len = 0;
                return;
            }
            var big_endian = false;
            var pos: usize = 0;
            if (raw[0] == 0xFE and raw[1] == 0xFF) {
                big_endian = true;
                pos = 2;
            } else if (raw[0] == 0xFF and raw[1] == 0xFE) {
                big_endian = false;
                pos = 2;
            }
            var out_len: usize = 0;
            while (pos + 1 < raw.len) : (pos += 2) {
                const cp: u16 = if (big_endian)
                    (@as(u16, raw[pos]) << 8) | raw[pos + 1]
                else
                    (@as(u16, raw[pos + 1]) << 8) | raw[pos];
                if (cp == 0) break;
                var tmp: [4]u8 = undefined;
                const enc_len = std.unicode.utf8Encode(@as(u21, cp), &tmp) catch continue;
                if (out_len + enc_len > cap) break;
                @memcpy(self.buf[out_len..][0..enc_len], tmp[0..enc_len]);
                out_len += enc_len;
            }
            self.len = @intCast(out_len);
        }
    };
}

/// Zero-copy cover-art location inside the source audio stream.
pub const CoverArtLocation = struct {
    present: bool = false,
    offset: u64 = 0,
    length: u32 = 0,
    mime: FixedUtf8(24) = .{},
};

/// Unified track metadata populated by ID3v2 or FLAC metadata parsers.
pub const TrackMetadata = struct {
    title: FixedUtf8(protocol.max_title_len) = .{},
    artist: FixedUtf8(protocol.max_artist_len) = .{},
    album: FixedUtf8(48) = .{},
    track_number: u16 = 0,
    disc_number: u16 = 0,
    year: u16 = 0,
    sample_rate_hz: u32 = 0,
    bit_depth: u8 = 0,
    channels: u8 = 0,
    duration_ms: u32 = 0,
    codec: protocol.AudioCodec = .unknown,
    replaygain_track_tenth_db: i16 = 0,
    replaygain_album_tenth_db: i16 = 0,
    cover_art: CoverArtLocation = .{},
};

fn decodeSynchsafe32(bytes: *const [4]u8) u32 {
    return (@as(u32, bytes[0] & 0x7F) << 21) |
        (@as(u32, bytes[1] & 0x7F) << 14) |
        (@as(u32, bytes[2] & 0x7F) << 7) |
        @as(u32, bytes[3] & 0x7F);
}

fn parseLeadingU16(text: []const u8) u16 {
    var acc: u32 = 0;
    var any = false;
    for (text) |c| {
        if (c >= '0' and c <= '9') {
            any = true;
            acc = acc * 10 + (c - '0');
            if (acc > std.math.maxInt(u16)) return std.math.maxInt(u16);
        } else if (any) {
            break;
        }
    }
    return if (any) @intCast(acc) else 0;
}

/// Parses a ReplayGain string like `"-6.45 dB"` or `"+1.2 dB"` into tenths of a dB.
pub fn parseGainTenthDb(text: []const u8) i16 {
    const trimmed = std.mem.trim(u8, text, " \t\r\n");
    if (trimmed.len == 0) return 0;
    var idx: usize = 0;
    var neg = false;
    if (trimmed[idx] == '-') {
        neg = true;
        idx += 1;
    } else if (trimmed[idx] == '+') {
        idx += 1;
    }
    var whole: i32 = 0;
    var frac: i32 = 0;
    var seen_dot = false;
    var frac_digits: usize = 0;
    while (idx < trimmed.len) : (idx += 1) {
        const c = trimmed[idx];
        if (c == '.' and !seen_dot) {
            seen_dot = true;
            continue;
        }
        if (c >= '0' and c <= '9') {
            if (!seen_dot) {
                whole = @min(whole * 10 + (c - '0'), 240);
            } else if (frac_digits == 0) {
                frac = c - '0';
                frac_digits = 1;
            }
        } else {
            break;
        }
    }
    const tenths = whole * 10 + frac;
    const signed = if (neg) -tenths else tenths;
    return @intCast(std.math.clamp(signed, -240, 240));
}

fn decodeId3Text(comptime cap: usize, encoding: u8, payload: []const u8, dst: *FixedUtf8(cap)) void {
    switch (encoding) {
        0 => dst.setLatin1(payload),
        1, 2 => dst.setUtf16(payload),
        3 => dst.setUtf8(payload),
        else => dst.setUtf8(payload),
    }
}

/// Streams ID3v2.3 or ID3v2.4 frames from `reader` at offset 0 without loading
/// embedded `APIC` images into RAM (records exact stream offset + byte length).
pub fn parseId3v2(reader: decoder_mod.ByteReader, out: *TrackMetadata) MetadataError!u64 {
    var hdr: [10]u8 = undefined;
    reader.readExact(0, &hdr) catch return error.TruncatedStream;
    if (!std.mem.eql(u8, hdr[0..3], "ID3")) return error.InvalidHeader;

    const major = hdr[3];
    if (major != 3 and major != 4) return error.InvalidHeader;
    const flags = hdr[5];
    const tag_size: u64 = decodeSynchsafe32(hdr[6..10]);
    const tag_end: u64 = 10 + tag_size;
    if (tag_end > reader.size(reader.ptr)) return error.TruncatedStream;

    var pos: u64 = 10;
    // Skip optional extended header (bit 6).
    if ((flags & 0x40) != 0) {
        var ext_b: [4]u8 = undefined;
        reader.readExact(pos, &ext_b) catch return error.TruncatedStream;
        const ext_size: u64 = if (major == 4)
            decodeSynchsafe32(&ext_b)
        else
            4 + @as(u64, std.mem.readInt(u32, &ext_b, .big));
        if (ext_size > tag_end - pos) return tag_end;
        pos += ext_size;
    }

    var text_buf: [192]u8 = undefined;

    while (tag_end - pos >= 10) {
        var fhdr: [10]u8 = undefined;
        reader.readExact(pos, &fhdr) catch return error.TruncatedStream;
        if (fhdr[0] == 0) break; // Zero padding at end of tag.

        const fid = fhdr[0..4];
        const fsize: u64 = if (major == 4)
            decodeSynchsafe32(fhdr[4..8])
        else
            std.mem.readInt(u32, fhdr[4..8], .big);
        const fpay_off = pos + 10;
        if (fsize == 0 or fsize > tag_end - fpay_off) break;

        if (std.mem.eql(u8, fid, "APIC")) {
            // Locate cover-art payload offset without reading image bytes!
            var apic_hdr: [96]u8 = undefined;
            const probe_len: usize = @intCast(@min(fsize, apic_hdr.len));
            reader.readExact(fpay_off, apic_hdr[0..probe_len]) catch return error.TruncatedStream;
            if (probe_len >= 4) {
                const enc = apic_hdr[0];
                const mime_end = std.mem.indexOfScalarPos(u8, apic_hdr[0..probe_len], 1, 0) orelse probe_len;
                const mime = apic_hdr[1..mime_end];
                var desc_pos = mime_end + 2; // Skip NUL + picture type byte
                if (desc_pos < probe_len) {
                    if (enc == 1 or enc == 2) {
                        while (desc_pos + 1 < probe_len) : (desc_pos += 2) {
                            if (apic_hdr[desc_pos] == 0 and apic_hdr[desc_pos + 1] == 0) {
                                desc_pos += 2;
                                break;
                            }
                        }
                    } else {
                        const d_end = std.mem.indexOfScalarPos(u8, apic_hdr[0..probe_len], desc_pos, 0) orelse probe_len;
                        desc_pos = @min(d_end + 1, probe_len);
                    }
                    if (desc_pos < fsize) {
                        out.cover_art.present = true;
                        out.cover_art.offset = fpay_off + desc_pos;
                        out.cover_art.length = @intCast(fsize - desc_pos);
                        out.cover_art.mime.setUtf8(mime);
                    }
                }
            }
        } else if (fid[0] == 'T') {
            const read_len: usize = @intCast(@min(fsize, text_buf.len));
            reader.readExact(fpay_off, text_buf[0..read_len]) catch return error.TruncatedStream;
            if (read_len >= 2) {
                const enc = text_buf[0];
                const content = text_buf[1..read_len];
                if (std.mem.eql(u8, fid, "TIT2")) {
                    decodeId3Text(protocol.max_title_len, enc, content, &out.title);
                } else if (std.mem.eql(u8, fid, "TPE1")) {
                    decodeId3Text(protocol.max_artist_len, enc, content, &out.artist);
                } else if (std.mem.eql(u8, fid, "TALB")) {
                    decodeId3Text(48, enc, content, &out.album);
                } else if (std.mem.eql(u8, fid, "TRCK")) {
                    var tmp: FixedUtf8(16) = .{};
                    decodeId3Text(16, enc, content, &tmp);
                    out.track_number = parseLeadingU16(tmp.slice());
                } else if (std.mem.eql(u8, fid, "TPOS")) {
                    var tmp: FixedUtf8(16) = .{};
                    decodeId3Text(16, enc, content, &tmp);
                    out.disc_number = parseLeadingU16(tmp.slice());
                } else if (std.mem.eql(u8, fid, "TYER") or std.mem.eql(u8, fid, "TDRC")) {
                    var tmp: FixedUtf8(16) = .{};
                    decodeId3Text(16, enc, content, &tmp);
                    out.year = parseLeadingU16(tmp.slice());
                } else if (std.mem.eql(u8, fid, "TXXX")) {
                    parseId3Txxx(enc, content, out);
                }
            }
        }

        pos = fpay_off + fsize;
    }

    return tag_end;
}

fn parseId3Txxx(enc: u8, content: []const u8, out: *TrackMetadata) void {
    if (enc != 0 and enc != 3) return;
    const nul = std.mem.indexOfScalar(u8, content, 0) orelse return;
    const key = content[0..nul];
    const val = content[nul + 1 ..];
    if (std.ascii.eqlIgnoreCase(key, "REPLAYGAIN_TRACK_GAIN")) {
        out.replaygain_track_tenth_db = parseGainTenthDb(val);
    } else if (std.ascii.eqlIgnoreCase(key, "REPLAYGAIN_ALBUM_GAIN")) {
        out.replaygain_album_tenth_db = parseGainTenthDb(val);
    }
}

/// Streams FLAC metadata blocks (`STREAMINFO`, `VORBIS_COMMENT`, `PICTURE`)
/// without loading embedded cover-art image bytes into RAM.
/// Returns the byte offset of the first FLAC audio frame.
pub fn parseFlacMetadata(reader: decoder_mod.ByteReader, out: *TrackMetadata) MetadataError!u64 {
    var magic: [4]u8 = undefined;
    reader.readExact(0, &magic) catch return error.TruncatedStream;
    if (!std.mem.eql(u8, &magic, "fLaC")) return error.InvalidHeader;

    out.codec = .flac;
    const total_size = reader.size(reader.ptr);
    var pos: u64 = 4;

    while (pos + 4 <= total_size) {
        var bhdr: [4]u8 = undefined;
        reader.readExact(pos, &bhdr) catch return error.TruncatedStream;
        const is_last = (bhdr[0] & 0x80) != 0;
        const btype = bhdr[0] & 0x7F;
        const blen: u64 = (@as(u64, bhdr[1]) << 16) | (@as(u64, bhdr[2]) << 8) | @as(u64, bhdr[3]);
        const bpay = pos + 4;
        if (bpay + blen > total_size) return error.TruncatedStream;

        switch (btype) {
            0 => { // STREAMINFO (34 bytes)
                if (blen < 34) return error.InvalidHeader;
                var si: [34]u8 = undefined;
                reader.readExact(bpay, &si) catch return error.TruncatedStream;
                const sr: u32 = (@as(u32, si[10]) << 12) | (@as(u32, si[11]) << 4) | (@as(u32, si[12]) >> 4);
                const ch: u8 = ((si[12] >> 1) & 0x07) + 1;
                const bps: u8 = (((si[12] & 0x01) << 4) | (si[13] >> 4)) + 1;
                const total_samples: u64 = (@as(u64, si[13] & 0x0F) << 32) |
                    (@as(u64, si[14]) << 24) |
                    (@as(u64, si[15]) << 16) |
                    (@as(u64, si[16]) << 8) |
                    @as(u64, si[17]);

                out.sample_rate_hz = sr;
                out.channels = ch;
                out.bit_depth = bps;
                if (sr > 0) {
                    out.duration_ms = @intCast(@min((total_samples * 1000) / sr, std.math.maxInt(u32)));
                }
            },
            4 => { // VORBIS_COMMENT
                try parseVorbisComment(reader, bpay, blen, out);
            },
            6 => { // PICTURE (zero-copy offset locator!)
                try parseFlacPictureOffset(reader, bpay, blen, &out.cover_art);
            },
            else => {},
        }

        pos = bpay + blen;
        if (is_last) break;
    }

    return pos;
}

fn parseVorbisComment(
    reader: decoder_mod.ByteReader,
    start: u64,
    len: u64,
    out: *TrackMetadata,
) MetadataError!void {
    const end = start +| len;
    var pos = start;
    if (end - pos < 4) return;

    var u32_b: [4]u8 = undefined;
    reader.readExact(pos, &u32_b) catch return error.TruncatedStream;
    const vendor_len: u64 = std.mem.readInt(u32, &u32_b, .little);
    const skip_vendor: u64 = 4 + vendor_len;
    if (skip_vendor > end - pos) return;
    pos += skip_vendor;
    if (end - pos < 4) return;

    reader.readExact(pos, &u32_b) catch return error.TruncatedStream;
    const comment_count = std.mem.readInt(u32, &u32_b, .little);
    pos += 4;

    var entry_buf: [192]u8 = undefined;
    var i: u32 = 0;
    while (i < comment_count and end - pos >= 4) : (i += 1) {
        reader.readExact(pos, &u32_b) catch return error.TruncatedStream;
        const clen: u64 = std.mem.readInt(u32, &u32_b, .little);
        pos += 4;
        if (clen > end - pos) break;

        const rlen: usize = @intCast(@min(clen, entry_buf.len));
        reader.readExact(pos, entry_buf[0..rlen]) catch return error.TruncatedStream;
        const kv = entry_buf[0..rlen];
        if (std.mem.indexOfScalar(u8, kv, '=')) |eq| {
            const k = kv[0..eq];
            const v = kv[eq + 1 ..];
            if (std.ascii.eqlIgnoreCase(k, "TITLE")) {
                out.title.setUtf8(v);
            } else if (std.ascii.eqlIgnoreCase(k, "ARTIST")) {
                out.artist.setUtf8(v);
            } else if (std.ascii.eqlIgnoreCase(k, "ALBUM")) {
                out.album.setUtf8(v);
            } else if (std.ascii.eqlIgnoreCase(k, "TRACKNUMBER")) {
                out.track_number = parseLeadingU16(v);
            } else if (std.ascii.eqlIgnoreCase(k, "DISCNUMBER")) {
                out.disc_number = parseLeadingU16(v);
            } else if (std.ascii.eqlIgnoreCase(k, "DATE")) {
                out.year = parseLeadingU16(v);
            } else if (std.ascii.eqlIgnoreCase(k, "REPLAYGAIN_TRACK_GAIN")) {
                out.replaygain_track_tenth_db = parseGainTenthDb(v);
            } else if (std.ascii.eqlIgnoreCase(k, "REPLAYGAIN_ALBUM_GAIN")) {
                out.replaygain_album_tenth_db = parseGainTenthDb(v);
            }
        }
        pos += clen;
    }
}

fn parseFlacPictureOffset(
    reader: decoder_mod.ByteReader,
    start: u64,
    len: u64,
    out: *CoverArtLocation,
) MetadataError!void {
    const end = start +| len;
    var pos = start;
    if (end - pos < 8) return;

    // Picture type (4B BE) + MIME length (4B BE)
    var hdr: [8]u8 = undefined;
    reader.readExact(pos, &hdr) catch return error.TruncatedStream;
    const mime_len: u64 = std.mem.readInt(u32, hdr[4..8], .big);
    pos += 8;
    if (mime_len + 4 > end - pos) return;

    var mime_buf: [24]u8 = undefined;
    const mread: usize = @intCast(@min(mime_len, mime_buf.len));
    reader.readExact(pos, mime_buf[0..mread]) catch return error.TruncatedStream;
    pos += mime_len;

    // Description length (4B BE) -> skip description -> skip 16B width/height/depth/colors -> read data_len (4B BE)
    var u32_b: [4]u8 = undefined;
    reader.readExact(pos, &u32_b) catch return error.TruncatedStream;
    const desc_len: u64 = std.mem.readInt(u32, &u32_b, .big);
    const skip_desc: u64 = 4 + desc_len + 16;
    if (skip_desc > end - pos) return;
    pos += skip_desc;
    if (end - pos < 4) return;

    reader.readExact(pos, &u32_b) catch return error.TruncatedStream;
    const data_len: u64 = std.mem.readInt(u32, &u32_b, .big);
    pos += 4;
    if (data_len > end - pos) return;

    out.present = true;
    out.offset = pos;
    out.length = @intCast(data_len);
    out.mime.setUtf8(mime_buf[0..mread]);
}

/// Single parsed track inside a CUE sheet.
pub const CueEntry = struct {
    track_number: u8 = 0,
    title: FixedUtf8(protocol.max_title_len) = .{},
    performer: FixedUtf8(protocol.max_artist_len) = .{},
    start_ms: u32 = 0,
    end_ms: u32 = 0,
};

/// Zero-heap single-file CUE sheet representation (up to `max_queue_tracks`).
pub const CueSheet = struct {
    album_title: FixedUtf8(48) = .{},
    album_performer: FixedUtf8(protocol.max_artist_len) = .{},
    file_name: FixedUtf8(64) = .{},
    tracks: [queue_mod.max_queue_tracks]CueEntry = @splat(.{}),
    count: u16 = 0,

    pub fn slice(self: *const CueSheet) []const CueEntry {
        return self.tracks[0..self.count];
    }

    /// Converts CUE track `idx` into a `queue.QueueTrack` ready for `AudioDaemon`.
    pub fn toQueueTrack(
        self: *const CueSheet,
        idx: usize,
        base_track_id: u32,
        total_file_duration_ms: u32,
        sample_rate_hz: u32,
        bit_depth: u8,
        codec: protocol.AudioCodec,
    ) ?queue_mod.QueueTrack {
        if (idx >= self.count) return null;
        const entry = &self.tracks[idx];
        var qt: queue_mod.QueueTrack = .{
            .track_id = base_track_id + @as(u32, @intCast(idx)),
            .duration_ms = total_file_duration_ms,
            .cue_start_ms = entry.start_ms,
            .cue_end_ms = entry.end_ms,
            .sample_rate_hz = sample_rate_hz,
            .bit_depth = bit_depth,
            .codec = codec,
        };
        qt.setTitle(entry.title.slice());
        const artist = if (entry.performer.len > 0) entry.performer.slice() else self.album_performer.slice();
        qt.setArtist(artist);
        return qt;
    }
};

/// Parses a single-file CUE sheet into bounded UTF-8 tracks and exact ms offsets.
pub fn parseCueSheet(text: []const u8, total_duration_ms: u32) MetadataError!CueSheet {
    var sheet: CueSheet = .{};
    var in_track = false;
    var it = std.mem.splitScalar(u8, text, '\n');

    while (it.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \t\r");
        if (line.len == 0) continue;

        if (startsWithIgnoreCase(line, "TRACK ")) {
            if (sheet.count >= queue_mod.max_queue_tracks) return error.TooManyTracks;
            const rest = std.mem.trimStart(u8, line[6..], " \t");
            const num = parseLeadingU16(rest);
            sheet.tracks[sheet.count] = .{ .track_number = @intCast(@min(num, 99)) };
            sheet.count += 1;
            in_track = true;
        } else if (startsWithIgnoreCase(line, "TITLE ")) {
            const val = extractQuotedOrRest(line[6..]);
            if (in_track and sheet.count > 0) {
                sheet.tracks[sheet.count - 1].title.setUtf8(val);
            } else {
                sheet.album_title.setUtf8(val);
            }
        } else if (startsWithIgnoreCase(line, "PERFORMER ")) {
            const val = extractQuotedOrRest(line[10..]);
            if (in_track and sheet.count > 0) {
                sheet.tracks[sheet.count - 1].performer.setUtf8(val);
            } else {
                sheet.album_performer.setUtf8(val);
            }
        } else if (startsWithIgnoreCase(line, "FILE ")) {
            const val = extractQuotedOrRest(line[5..]);
            sheet.file_name.setUtf8(val);
        } else if (in_track and sheet.count > 0 and startsWithIgnoreCase(line, "INDEX 01 ")) {
            const tc = std.mem.trim(u8, line[9..], " \t");
            if (parseCueTimecodeMs(tc)) |ms| {
                sheet.tracks[sheet.count - 1].start_ms = ms;
            }
        }
    }

    // Derive each track's end_ms from the next track's start_ms (and total_duration_ms for the last).
    for (0..sheet.count) |i| {
        if (i + 1 < sheet.count) {
            sheet.tracks[i].end_ms = @max(sheet.tracks[i + 1].start_ms, sheet.tracks[i].start_ms);
        } else {
            sheet.tracks[i].end_ms = @max(total_duration_ms, sheet.tracks[i].start_ms);
        }
    }

    return sheet;
}

/// Parses CUE timecode `MM:SS:FF` (75 CD frames per second) into milliseconds.
pub fn parseCueTimecodeMs(text: []const u8) ?u32 {
    var parts = std.mem.splitScalar(u8, text, ':');
    const mm_s = parts.next() orelse return null;
    const ss_s = parts.next() orelse return null;
    const ff_s = parts.next() orelse return null;

    const mm = std.fmt.parseInt(u32, mm_s, 10) catch return null;
    const ss = std.fmt.parseInt(u32, ss_s, 10) catch return null;
    const ff = std.fmt.parseInt(u32, ff_s, 10) catch return null;
    if (ss >= 60 or ff >= 75) return null;

    return (mm * 60 + ss) * 1000 + (ff * 1000) / 75;
}

fn startsWithIgnoreCase(haystack: []const u8, prefix: []const u8) bool {
    if (haystack.len < prefix.len) return false;
    return std.ascii.eqlIgnoreCase(haystack[0..prefix.len], prefix);
}

fn extractQuotedOrRest(s: []const u8) []const u8 {
    const trimmed = std.mem.trim(u8, s, " \t");
    if (trimmed.len >= 2 and trimmed[0] == '"') {
        if (std.mem.indexOfScalarPos(u8, trimmed, 1, '"')) |end_q| {
            return trimmed[1..end_q];
        }
    }
    return trimmed;
}

test "metadata parsers handle max u32 vendor_len and desc_len without u32 overflow" {
    // Vorbis comment with vendor_len = 0xFFFF_FFFE
    var vorbis_raw = [_]u8{ 0xFE, 0xFF, 0xFF, 0xFF, 0, 0, 0, 0 };
    var vr = decoder_mod.SliceByteReader.init(&vorbis_raw);
    var meta = TrackMetadata{};
    try parseVorbisComment(vr.reader(), 0, vorbis_raw.len, &meta);

    // FLAC PICTURE with mime_len = 0 and desc_len = 0xFFFF_FFF0
    var pic_raw = [_]u8{
        0, 0, 0, 3, // picture type
        0, 0, 0, 0, // mime_len = 0
        0xFF, 0xFF, 0xFF, 0xF0, // desc_len near maxInt(u32)
    };
    var pr = decoder_mod.SliceByteReader.init(&pic_raw);
    var cover = CoverArtLocation{};
    try parseFlacPictureOffset(pr.reader(), 0, pic_raw.len, &cover);
    try std.testing.expect(!cover.present);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap CUE sheet parser (`RA8FW-1698`) for multi-track single-file
//! FLAC/WAV playback with CD-DA frame math, pregap handling, and exact
//! `INDEX 01` sample-offset seeking.

const std = @import("std");
const metadata = @import("metadata.zig");
const FixedStr = metadata.FixedStr;
const TrackMeta = metadata.TrackMeta;

pub const CueError = error{
    TooManyFiles,
    TooManyTracks,
    InvalidTimecode,
    InvalidTrackNumber,
    MissingFile,
    TrackNotFound,
    NoTracks,
};

pub const frames_per_second: u32 = 75;

/// CD-DA `mm:ss:ff` timecode (75 frames per second).
pub const Timecode = struct {
    minutes: u16 = 0,
    seconds: u8 = 0,
    frames: u8 = 0,

    pub fn parse(raw: []const u8) CueError!Timecode {
        const s = std.mem.trim(u8, raw, " \t\r\n");
        const c1 = std.mem.indexOfScalar(u8, s, ':') orelse return error.InvalidTimecode;
        const rest = s[c1 + 1 ..];
        const c2_rel = std.mem.indexOfScalar(u8, rest, ':') orelse return error.InvalidTimecode;
        const min_s = s[0..c1];
        const sec_s = rest[0..c2_rel];
        const frm_s = rest[c2_rel + 1 ..];
        if (min_s.len == 0 or sec_s.len == 0 or frm_s.len == 0) return error.InvalidTimecode;

        const mins = parseStrictUint(u16, min_s) orelse return error.InvalidTimecode;
        const secs = parseStrictUint(u8, sec_s) orelse return error.InvalidTimecode;
        const frms = parseStrictUint(u8, frm_s) orelse return error.InvalidTimecode;
        if (secs >= 60 or frms >= frames_per_second) return error.InvalidTimecode;
        return .{ .minutes = mins, .seconds = secs, .frames = frms };
    }

    pub fn totalFrames(self: Timecode) u64 {
        return (@as(u64, self.minutes) * 60 + @as(u64, self.seconds)) * frames_per_second + self.frames;
    }

    /// Converts CD-DA frames to an exact PCM sample offset at `sample_rate_hz`.
    /// For 44100 Hz this is `totalFrames() * 588` with zero rounding drift.
    pub fn toSamples(self: Timecode, sample_rate_hz: u32) u64 {
        return (self.totalFrames() * @as(u64, sample_rate_hz)) / frames_per_second;
    }

    pub fn toMillis(self: Timecode) u32 {
        const ms = (self.totalFrames() * 1000) / frames_per_second;
        return @intCast(@min(ms, std.math.maxInt(u32)));
    }
};

pub const FileType = enum(u8) {
    wave = 0,
    flac = 1,
    binary = 2,
    motorola = 3,
    mp3 = 4,
    aiff = 5,
    other = 6,
};

pub const CueFile = struct {
    filename: FixedStr(160) = .{},
    file_type: FileType = .wave,
};

pub const TrackFlags = packed struct(u8) {
    dcp: bool = false,
    four_ch: bool = false,
    pre: bool = false,
    scms: bool = false,
    _pad: u4 = 0,
};

pub const CueTrack = struct {
    number: u8 = 0,
    file_index: u8 = 0,
    is_audio: bool = true,
    title: FixedStr(128) = .{},
    performer: FixedStr(128) = .{},
    isrc: FixedStr(16) = .{},
    flags: TrackFlags = .{},
    has_index00: bool = false,
    index00: Timecode = .{},
    has_index01: bool = false,
    index01: Timecode = .{},
    has_pregap: bool = false,
    pregap: Timecode = .{},
    has_postgap: bool = false,
    postgap: Timecode = .{},
    replaygain_track_gain_millidb: ?i32 = null,
    replaygain_track_peak_q15: ?u32 = null,
};

/// Resolved playback bounds for one CUE track at a target sample rate.
pub const TrackSpan = struct {
    track_number: u8,
    file_index: u8,
    /// First sample belonging to this track (INDEX 00 if present, else INDEX 01).
    pregap_start_sample: u64,
    /// Exact playback start sample (INDEX 01).
    index01_start_sample: u64,
    /// Exclusive end sample (next track's INDEX 00/01 in same file, or EOF).
    end_sample: u64,
    /// File-backed pregap samples (`index01_start_sample - pregap_start_sample`).
    pregap_samples: u64,
    /// Virtual silence pregap requested by `PREGAP mm:ss:ff`.
    virtual_pregap_samples: u64,
    /// Playable audio samples from INDEX 01 to end.
    audio_samples: u64,
};

pub const SampleLookup = struct {
    track_index: u8,
    track_number: u8,
    in_pregap: bool,
    /// Signed offset relative to INDEX 01 (negative while in pregap countdown).
    relative_sample: i64,
};

pub const max_cue_files: usize = 8;
pub const max_cue_tracks: usize = 99;

/// Parsed CUE sheet container stored inline with zero heap allocation.
pub const CueSheet = struct {
    title: FixedStr(128) = .{},
    performer: FixedStr(128) = .{},
    catalog: FixedStr(32) = .{},
    genre: FixedStr(64) = .{},
    disc_id: FixedStr(32) = .{},
    comment: FixedStr(128) = .{},
    year: u16 = 0,
    replaygain_album_gain_millidb: ?i32 = null,
    replaygain_album_peak_q15: ?u32 = null,
    files: [max_cue_files]CueFile = @splat(.{}),
    file_count: u8 = 0,
    tracks: [max_cue_tracks]CueTrack = @splat(.{}),
    track_count: u8 = 0,

    pub fn reset(self: *CueSheet) void {
        self.* = .{};
    }

    /// Parses UTF-8 (optional BOM) CUE text into `self`.
    pub fn parse(self: *CueSheet, text_raw: []const u8) CueError!void {
        self.reset();
        const text = if (text_raw.len >= 3 and text_raw[0] == 0xEF and text_raw[1] == 0xBB and text_raw[2] == 0xBF)
            text_raw[3..]
        else
            text_raw;

        var current_track: ?usize = null;
        var it = std.mem.splitScalar(u8, text, '\n');
        while (it.next()) |raw_line| {
            const line = std.mem.trim(u8, raw_line, " \t\r");
            if (line.len == 0) continue;

            var cursor: usize = 0;
            const cmd = nextToken(line, &cursor) orelse continue;

            if (std.ascii.eqlIgnoreCase(cmd, "REM")) {
                self.parseRem(line[cursor..], current_track);
            } else if (std.ascii.eqlIgnoreCase(cmd, "FILE")) {
                if (self.file_count >= max_cue_files) return error.TooManyFiles;
                const fname = nextToken(line, &cursor) orelse continue;
                const ftype_tok = nextToken(line, &cursor) orelse "WAVE";
                const idx = self.file_count;
                self.files[idx] = .{
                    .filename = FixedStr(160).fromSlice(fname),
                    .file_type = parseFileType(ftype_tok),
                };
                self.file_count += 1;
            } else if (std.ascii.eqlIgnoreCase(cmd, "TRACK")) {
                if (self.file_count == 0) return error.MissingFile;
                if (self.track_count >= max_cue_tracks) return error.TooManyTracks;
                const num_tok = nextToken(line, &cursor) orelse return error.InvalidTrackNumber;
                const mode_tok = nextToken(line, &cursor) orelse "AUDIO";
                const num = parseStrictUint(u8, num_tok) orelse return error.InvalidTrackNumber;
                if (num == 0 or num > 99) return error.InvalidTrackNumber;

                const idx: usize = self.track_count;
                self.tracks[idx] = .{
                    .number = num,
                    .file_index = self.file_count - 1,
                    .is_audio = std.ascii.eqlIgnoreCase(mode_tok, "AUDIO"),
                };
                self.track_count += 1;
                current_track = idx;
            } else if (std.ascii.eqlIgnoreCase(cmd, "TITLE")) {
                const val = nextToken(line, &cursor) orelse "";
                if (current_track) |ti| {
                    self.tracks[ti].title.set(val);
                } else {
                    self.title.set(val);
                }
            } else if (std.ascii.eqlIgnoreCase(cmd, "PERFORMER")) {
                const val = nextToken(line, &cursor) orelse "";
                if (current_track) |ti| {
                    self.tracks[ti].performer.set(val);
                } else {
                    self.performer.set(val);
                }
            } else if (std.ascii.eqlIgnoreCase(cmd, "CATALOG")) {
                const val = nextToken(line, &cursor) orelse "";
                self.catalog.set(val);
            } else if (std.ascii.eqlIgnoreCase(cmd, "ISRC")) {
                if (current_track) |ti| {
                    const val = nextToken(line, &cursor) orelse "";
                    self.tracks[ti].isrc.set(val);
                }
            } else if (std.ascii.eqlIgnoreCase(cmd, "FLAGS")) {
                if (current_track) |ti| {
                    while (nextToken(line, &cursor)) |flag_tok| {
                        if (std.ascii.eqlIgnoreCase(flag_tok, "DCP")) self.tracks[ti].flags.dcp = true;
                        if (std.ascii.eqlIgnoreCase(flag_tok, "4CH")) self.tracks[ti].flags.four_ch = true;
                        if (std.ascii.eqlIgnoreCase(flag_tok, "PRE")) self.tracks[ti].flags.pre = true;
                        if (std.ascii.eqlIgnoreCase(flag_tok, "SCMS")) self.tracks[ti].flags.scms = true;
                    }
                }
            } else if (std.ascii.eqlIgnoreCase(cmd, "PREGAP")) {
                if (current_track) |ti| {
                    const tc_tok = nextToken(line, &cursor) orelse return error.InvalidTimecode;
                    self.tracks[ti].pregap = try Timecode.parse(tc_tok);
                    self.tracks[ti].has_pregap = true;
                }
            } else if (std.ascii.eqlIgnoreCase(cmd, "POSTGAP")) {
                if (current_track) |ti| {
                    const tc_tok = nextToken(line, &cursor) orelse return error.InvalidTimecode;
                    self.tracks[ti].postgap = try Timecode.parse(tc_tok);
                    self.tracks[ti].has_postgap = true;
                }
            } else if (std.ascii.eqlIgnoreCase(cmd, "INDEX")) {
                if (current_track) |ti| {
                    const idx_tok = nextToken(line, &cursor) orelse return error.InvalidTimecode;
                    const tc_tok = nextToken(line, &cursor) orelse return error.InvalidTimecode;
                    const idx_num = parseStrictUint(u8, idx_tok) orelse return error.InvalidTimecode;
                    const tc = try Timecode.parse(tc_tok);
                    if (idx_num == 0) {
                        self.tracks[ti].index00 = tc;
                        self.tracks[ti].has_index00 = true;
                    } else if (idx_num == 1) {
                        self.tracks[ti].index01 = tc;
                        self.tracks[ti].has_index01 = true;
                    }
                }
            }
        }
        if (self.track_count == 0) return error.NoTracks;
    }

    pub fn trackSlice(self: *const CueSheet) []const CueTrack {
        return self.tracks[0..self.track_count];
    }

    pub fn fileSlice(self: *const CueSheet) []const CueFile {
        return self.files[0..self.file_count];
    }

    pub fn findTrackByNumber(self: *const CueSheet, track_number: u8) ?usize {
        for (self.tracks[0..self.track_count], 0..) |t, i| {
            if (t.number == track_number) return i;
        }
        return null;
    }

    /// Returns the exact sample offset for `INDEX 01` of `track_number`.
    pub fn seekTrackIndex01(self: *const CueSheet, track_number: u8, sample_rate_hz: u32) CueError!u64 {
        const ti = self.findTrackByNumber(track_number) orelse return error.TrackNotFound;
        const tr = &self.tracks[ti];
        const tc = if (tr.has_index01) tr.index01 else tr.index00;
        return tc.toSamples(sample_rate_hz);
    }

    /// Resolves pregap start, `INDEX 01` start, and exclusive end sample for track `track_index`.
    pub fn resolveTrackSpan(
        self: *const CueSheet,
        track_index: usize,
        sample_rate_hz: u32,
        file_total_samples: u64,
    ) CueError!TrackSpan {
        if (track_index >= self.track_count) return error.TrackNotFound;
        const tr = &self.tracks[track_index];
        const idx01_sample = if (tr.has_index01) tr.index01.toSamples(sample_rate_hz) else tr.index00.toSamples(sample_rate_hz);
        const pregap_start = if (tr.has_index00) tr.index00.toSamples(sample_rate_hz) else idx01_sample;

        var end_sample = file_total_samples;
        if (track_index + 1 < self.track_count) {
            const next_tr = &self.tracks[track_index + 1];
            if (next_tr.file_index == tr.file_index) {
                const next_boundary = if (next_tr.has_index00)
                    next_tr.index00.toSamples(sample_rate_hz)
                else
                    next_tr.index01.toSamples(sample_rate_hz);
                end_sample = @min(next_boundary, file_total_samples);
            }
        }
        const safe_pregap = @min(pregap_start, idx01_sample);
        const audio_len = if (end_sample > idx01_sample) end_sample - idx01_sample else 0;
        return .{
            .track_number = tr.number,
            .file_index = tr.file_index,
            .pregap_start_sample = safe_pregap,
            .index01_start_sample = idx01_sample,
            .end_sample = end_sample,
            .pregap_samples = idx01_sample - safe_pregap,
            .virtual_pregap_samples = if (tr.has_pregap) tr.pregap.toSamples(sample_rate_hz) else 0,
            .audio_samples = audio_len,
        };
    }

    /// Maps a sample offset in `file_index` to its active track and pregap state.
    pub fn findTrackAtSample(
        self: *const CueSheet,
        file_index: u8,
        sample_pos: u64,
        sample_rate_hz: u32,
        file_total_samples: u64,
    ) ?SampleLookup {
        for (0..self.track_count) |i| {
            if (self.tracks[i].file_index != file_index) continue;
            const span = self.resolveTrackSpan(i, sample_rate_hz, file_total_samples) catch continue;
            if (sample_pos >= span.pregap_start_sample and sample_pos < span.end_sample) {
                const in_pregap = sample_pos < span.index01_start_sample;
                const rel: i64 = if (sample_pos >= span.index01_start_sample)
                    @intCast(@min(sample_pos - span.index01_start_sample, std.math.maxInt(i64)))
                else
                    -@as(i64, @intCast(@min(span.index01_start_sample - sample_pos, std.math.maxInt(i64))));
                return .{
                    .track_index = @intCast(i),
                    .track_number = span.track_number,
                    .in_pregap = in_pregap,
                    .relative_sample = rel,
                };
            }
        }
        return null;
    }

    /// Populates a normalized `TrackMeta` for one track in this CUE sheet.
    pub fn toTrackMeta(
        self: *const CueSheet,
        track_index: usize,
        sample_rate_hz: u32,
        file_total_samples: u64,
        out: *TrackMeta,
    ) CueError!void {
        const span = try self.resolveTrackSpan(track_index, sample_rate_hz, file_total_samples);
        const tr = &self.tracks[track_index];
        out.reset();
        out.title = tr.title;
        out.artist = if (!tr.performer.isEmpty()) tr.performer else self.performer;
        out.album_artist = self.performer;
        out.album = self.title;
        out.genre = self.genre;
        out.comment = self.comment;
        out.year = self.year;
        out.track_number = tr.number;
        out.track_total = self.track_count;
        out.sample_rate_hz = sample_rate_hz;
        if (sample_rate_hz > 0) {
            const ms = (@as(u128, span.audio_samples) * 1000) / @as(u128, sample_rate_hz);
            out.duration_ms = @intCast(@min(ms, std.math.maxInt(u32)));
        }
        out.replaygain_album_gain_millidb = self.replaygain_album_gain_millidb;
        out.replaygain_album_peak_q15 = self.replaygain_album_peak_q15;
        out.replaygain_track_gain_millidb = tr.replaygain_track_gain_millidb;
        out.replaygain_track_peak_q15 = tr.replaygain_track_peak_q15;
    }

    fn parseRem(self: *CueSheet, rest: []const u8, current_track: ?usize) void {
        var cursor: usize = 0;
        const key = nextToken(rest, &cursor) orelse return;
        const val = nextToken(rest, &cursor) orelse "";
        if (std.ascii.eqlIgnoreCase(key, "GENRE")) {
            self.genre.set(val);
        } else if (std.ascii.eqlIgnoreCase(key, "DATE")) {
            const y = metadata.parseYearPrefix(val);
            if (y != 0) self.year = y;
        } else if (std.ascii.eqlIgnoreCase(key, "DISCID")) {
            self.disc_id.set(val);
        } else if (std.ascii.eqlIgnoreCase(key, "COMMENT")) {
            self.comment.set(val);
        } else if (std.ascii.eqlIgnoreCase(key, "REPLAYGAIN_ALBUM_GAIN")) {
            self.replaygain_album_gain_millidb = metadata.parseReplayGainDbToMilliDb(val);
        } else if (std.ascii.eqlIgnoreCase(key, "REPLAYGAIN_ALBUM_PEAK")) {
            self.replaygain_album_peak_q15 = metadata.parseReplayGainPeakToQ15(val);
        } else if (std.ascii.eqlIgnoreCase(key, "REPLAYGAIN_TRACK_GAIN")) {
            if (current_track) |ti| {
                self.tracks[ti].replaygain_track_gain_millidb = metadata.parseReplayGainDbToMilliDb(val);
            }
        } else if (std.ascii.eqlIgnoreCase(key, "REPLAYGAIN_TRACK_PEAK")) {
            if (current_track) |ti| {
                self.tracks[ti].replaygain_track_peak_q15 = metadata.parseReplayGainPeakToQ15(val);
            }
        }
    }
};

fn parseFileType(tok: []const u8) FileType {
    if (std.ascii.eqlIgnoreCase(tok, "WAVE")) return .wave;
    if (std.ascii.eqlIgnoreCase(tok, "FLAC")) return .flac;
    if (std.ascii.eqlIgnoreCase(tok, "BINARY")) return .binary;
    if (std.ascii.eqlIgnoreCase(tok, "MOTOROLA")) return .motorola;
    if (std.ascii.eqlIgnoreCase(tok, "MP3")) return .mp3;
    if (std.ascii.eqlIgnoreCase(tok, "AIFF")) return .aiff;
    return .other;
}

fn nextToken(line: []const u8, cursor: *usize) ?[]const u8 {
    var i = cursor.*;
    while (i < line.len and (line[i] == ' ' or line[i] == '\t')) : (i += 1) {}
    if (i >= line.len) {
        cursor.* = i;
        return null;
    }
    if (line[i] == '"') {
        i += 1;
        const start = i;
        while (i < line.len and line[i] != '"') : (i += 1) {}
        const tok = line[start..i];
        if (i < line.len and line[i] == '"') i += 1;
        cursor.* = i;
        return tok;
    }
    const start = i;
    while (i < line.len and line[i] != ' ' and line[i] != '\t') : (i += 1) {}
    cursor.* = i;
    return line[start..i];
}

fn parseStrictUint(comptime T: type, s: []const u8) ?T {
    if (s.len == 0) return null;
    var acc: u64 = 0;
    for (s) |c| {
        if (!std.ascii.isDigit(c)) return null;
        acc = acc * 10 + @as(u64, c - '0');
        if (acc > std.math.maxInt(T)) return null;
    }
    return @intCast(acc);
}

const testing = std.testing;

const sample_cue =
    "\xEF\xBB\xBF" ++
    "REM GENRE \"Progressive Rock\"\r\n" ++
    "REM DATE 1973\r\n" ++
    "REM DISCID 7B0A1209\r\n" ++
    "REM REPLAYGAIN_ALBUM_GAIN -5.50 dB\r\n" ++
    "PERFORMER \"Pink Floyd\"\r\n" ++
    "TITLE \"The Dark Side of the Moon\"\r\n" ++
    "FILE \"DarkSide.flac\" WAVE\r\n" ++
    "  TRACK 01 AUDIO\r\n" ++
    "    TITLE \"Speak to Me\"\r\n" ++
    "    PERFORMER \"Pink Floyd\"\r\n" ++
    "    PREGAP 00:02:00\r\n" ++
    "    INDEX 01 00:00:00\r\n" ++
    "  TRACK 02 AUDIO\r\n" ++
    "    TITLE \"Breathe\"\r\n" ++
    "    FLAGS DCP PRE\r\n" ++
    "    REM REPLAYGAIN_TRACK_GAIN -6.20 dB\r\n" ++
    "    INDEX 00 01:05:00\r\n" ++
    "    INDEX 01 01:07:37\r\n" ++
    "  TRACK 03 AUDIO\r\n" ++
    "    TITLE \"On the Run\"\r\n" ++
    "    INDEX 01 03:56:00\r\n";

test "CUE sheet parse, pregap spans, INDEX 01 exact seek, and TrackMeta conversion" {
    var cue: CueSheet = .{};
    try cue.parse(sample_cue);

    try testing.expectEqualStrings("Pink Floyd", cue.performer.slice());
    try testing.expectEqualStrings("The Dark Side of the Moon", cue.title.slice());
    try testing.expectEqualStrings("Progressive Rock", cue.genre.slice());
    try testing.expectEqual(@as(u16, 1973), cue.year);
    try testing.expectEqual(@as(?i32, -5500), cue.replaygain_album_gain_millidb);
    try testing.expectEqual(@as(u8, 1), cue.file_count);
    try testing.expectEqualStrings("DarkSide.flac", cue.files[0].filename.slice());
    try testing.expectEqual(@as(u8, 3), cue.track_count);

    // 44.1 kHz: 1 CD frame = 588 samples exactly.
    const sr: u32 = 44100;
    const file_samples: u64 = 5 * 60 * sr; // 5 minutes total

    // Track 2 INDEX 01 = 01:07:37 = (67*75 + 37) = 5062 frames = 2,976,456 samples.
    const t2_seek = try cue.seekTrackIndex01(2, sr);
    try testing.expectEqual(@as(u64, 5062 * 588), t2_seek);

    const span1 = try cue.resolveTrackSpan(0, sr, file_samples);
    try testing.expectEqual(@as(u64, 0), span1.index01_start_sample);
    try testing.expectEqual(@as(u64, 65 * sr), span1.end_sample); // ends at track 2 INDEX 00
    try testing.expectEqual(@as(u64, 2 * sr), span1.virtual_pregap_samples);

    const span2 = try cue.resolveTrackSpan(1, sr, file_samples);
    try testing.expectEqual(@as(u64, 65 * sr), span2.pregap_start_sample);
    try testing.expectEqual(@as(u64, 5062 * 588), span2.index01_start_sample);
    try testing.expectEqual(@as(u64, (2 * 75 + 37) * 588), span2.pregap_samples);
    try testing.expectEqual(@as(u64, (3 * 60 + 56) * sr), span2.end_sample);
    try testing.expect(cue.tracks[1].flags.dcp);
    try testing.expect(cue.tracks[1].flags.pre);
    try testing.expect(!cue.tracks[1].flags.scms);

    // Lookup inside track 2 pregap produces negative relative sample offset.
    const in_pregap = cue.findTrackAtSample(0, 66 * sr, sr, file_samples).?;
    try testing.expectEqual(@as(u8, 2), in_pregap.track_number);
    try testing.expect(in_pregap.in_pregap);
    try testing.expect(in_pregap.relative_sample < 0);

    // Lookup after INDEX 01 is in main track audio.
    const in_audio = cue.findTrackAtSample(0, t2_seek + 1000, sr, file_samples).?;
    try testing.expectEqual(@as(u8, 2), in_audio.track_number);
    try testing.expect(!in_audio.in_pregap);
    try testing.expectEqual(@as(i64, 1000), in_audio.relative_sample);

    var meta: TrackMeta = .{};
    try cue.toTrackMeta(1, sr, file_samples, &meta);
    try testing.expectEqualStrings("Breathe", meta.title.slice());
    try testing.expectEqualStrings("Pink Floyd", meta.artist.slice());
    try testing.expectEqual(@as(?i32, -6200), meta.replaygain_track_gain_millidb);
    try testing.expectEqual(@as(u16, 2), meta.track_number);
    try testing.expectEqual(@as(u16, 3), meta.track_total);
}

test "CUE rejects invalid timecodes and tracks without FILE" {
    try testing.expectError(error.InvalidTimecode, Timecode.parse("01:60:00"));
    try testing.expectError(error.InvalidTimecode, Timecode.parse("01:00:75"));
    try testing.expectError(error.InvalidTimecode, Timecode.parse("bad"));

    var cue: CueSheet = .{};
    try testing.expectError(error.MissingFile, cue.parse("TRACK 01 AUDIO\nINDEX 01 00:00:00\n"));
}

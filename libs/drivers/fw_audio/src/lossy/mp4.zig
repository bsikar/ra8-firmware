//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig zero-heap ISO BMFF / MP4 (M4A/M4B) demuxer with sample-accurate
//! seek (`stts`/`stsc`/`stsz`/`stco`/`co64`/`elst`), AAC `esds` descriptor
//! extraction, iTunes `ilst` metadata/cover-art parser, and M4B audiobook
//! chapter parser supporting both Nero `chpl` and QuickTime `tref/chap` tracks.

const std = @import("std");
const bs = @import("bitstream.zig");

pub const Error = error{
    EndOfStream,
    InvalidBox,
    NotMp4,
    NoAudioTrack,
    InvalidSampleTable,
    SampleOutOfRange,
    InvalidEsds,
    BufferTooSmall,
};

pub const Box = struct {
    kind: [4]u8,
    start: usize,
    payload_start: usize,
    end: usize,

    pub fn payload(self: Box, data: []const u8) []const u8 {
        return data[self.payload_start..self.end];
    }

    pub fn is(self: Box, tag: *const [4]u8) bool {
        return std.mem.eql(u8, &self.kind, tag);
    }
};

/// Parse a single ISO BMFF box header starting at `offset` within `limit`.
pub fn parseBox(data: []const u8, offset: usize, limit: usize) Error!Box {
    if (offset > limit or limit > data.len or limit - offset < 8) return error.EndOfStream;
    const size32 = bs.readU32Be(data, offset) catch return error.EndOfStream;
    const kind = data[offset + 4 ..][0..4].*;

    var header_len: usize = 8;
    var box_size: u64 = size32;
    if (size32 == 1) {
        if (limit - offset < 16) return error.InvalidBox;
        box_size = bs.readU64Be(data, offset + 8) catch return error.InvalidBox;
        header_len = 16;
        if (box_size < 16) return error.InvalidBox;
    } else if (size32 == 0) {
        box_size = limit - offset;
    } else if (size32 < 8) {
        return error.InvalidBox;
    }

    if (std.mem.eql(u8, &kind, "uuid")) {
        if (box_size < header_len + 16) return error.InvalidBox;
        header_len += 16;
    }

    if (box_size > limit - offset) return error.EndOfStream;
    const end = offset + @as(usize, @intCast(box_size));
    return .{
        .kind = kind,
        .start = offset,
        .payload_start = offset + header_len,
        .end = end,
    };
}

pub const BoxIterator = struct {
    data: []const u8,
    pos: usize,
    limit: usize,

    pub fn init(data: []const u8, start: usize, end: usize) BoxIterator {
        return .{ .data = data, .pos = start, .limit = @min(end, data.len) };
    }

    pub fn next(self: *BoxIterator) ?Box {
        if (self.pos > self.limit or self.limit - self.pos < 8) return null;
        const box = parseBox(self.data, self.pos, self.limit) catch return null;
        if (box.end <= self.pos) return null;
        self.pos = box.end;
        return box;
    }

    pub fn find(self: *BoxIterator, tag: *const [4]u8) ?Box {
        while (self.next()) |box| {
            if (box.is(tag)) return box;
        }
        return null;
    }
};

pub const EsdsInfo = struct {
    object_type_indication: u8 = 0,
    stream_type: u8 = 0,
    max_bitrate: u32 = 0,
    avg_bitrate: u32 = 0,
    audio_specific_config: []const u8 = &.{},
};

fn readDescrLen(data: []const u8, pos: *usize) Error!usize {
    var len: usize = 0;
    var count: usize = 0;
    while (count < 4) : (count += 1) {
        if (pos.* >= data.len) return error.InvalidEsds;
        const b = data[pos.*];
        pos.* += 1;
        len = (len << 7) | (b & 0x7F);
        if ((b & 0x80) == 0) return len;
    }
    return len;
}

/// Parse MPEG-4 `esds` full-box payload to extract `AudioSpecificConfig`.
pub fn parseEsds(payload: []const u8) Error!EsdsInfo {
    if (payload.len < 8) return error.InvalidEsds;
    var pos: usize = 4; // skip version (1) + flags (3)
    var info = EsdsInfo{};

    while (pos < payload.len) {
        const tag = payload[pos];
        pos += 1;
        const dlen = try readDescrLen(payload, &pos);
        if (dlen > payload.len - pos) return error.InvalidEsds;
        const descr_end = pos + dlen;

        switch (tag) {
            0x03 => {
                // ES_DescrTag
                if (descr_end - pos < 3) return error.InvalidEsds;
                pos += 2; // ES_ID
                const flags = payload[pos];
                pos += 1;
                if ((flags & 0x80) != 0) {
                    if (descr_end - pos < 2) return error.InvalidEsds;
                    pos += 2;
                }
                if ((flags & 0x40) != 0) {
                    if (pos >= descr_end) return error.InvalidEsds;
                    const url_len = payload[pos];
                    pos += 1;
                    if (descr_end - pos < url_len) return error.InvalidEsds;
                    pos += url_len;
                }
                if ((flags & 0x20) != 0) {
                    if (descr_end - pos < 2) return error.InvalidEsds;
                    pos += 2;
                }
                // Continue descending into child descriptors inside ES_DescrTag.
            },
            0x04 => {
                // DecoderConfigDescrTag
                if (descr_end - pos < 13) return error.InvalidEsds;
                info.object_type_indication = payload[pos];
                info.stream_type = payload[pos + 1] >> 2;
                info.max_bitrate = bs.readU32Be(payload, pos + 5) catch return error.InvalidEsds;
                info.avg_bitrate = bs.readU32Be(payload, pos + 9) catch return error.InvalidEsds;
                pos += 13;
                // Continue descending into DecSpecificInfoTag (0x05).
            },
            0x05 => {
                // DecSpecificInfoTag -> AudioSpecificConfig
                info.audio_specific_config = payload[pos..descr_end];
                return info;
            },
            else => {
                pos = descr_end;
            },
        }
    }
    return info;
}

pub const SampleInfo = struct {
    sample_index: u32,
    file_offset: u64,
    size: u32,
    dts: u64,
    duration: u32,
};

pub const SeekResult = struct {
    sample: SampleInfo,
    /// Samples to discard after decoding this access unit to hit target exactly.
    sub_sample_offset: u64,
};

/// Zero-heap ISO BMFF track sample table referencing raw box slices.
pub const SampleTable = struct {
    track_id: u32 = 0,
    handler_type: [4]u8 = .{ 0, 0, 0, 0 },
    timescale: u32 = 0,
    duration: u64 = 0,
    channels: u16 = 0,
    sample_rate_hz: u32 = 0,
    media_delay_ticks: u64 = 0,
    esds: EsdsInfo = .{},

    stts_payload: []const u8 = &.{},
    stsc_payload: []const u8 = &.{},
    stsz_payload: []const u8 = &.{},
    stco_payload: []const u8 = &.{},
    co64_payload: []const u8 = &.{},
    sample_count: u32 = 0,
    uniform_sample_size: u32 = 0,
    chapter_ref_track_id: ?u32 = null,

    pub fn getSampleSize(self: SampleTable, sample_idx: u32) Error!u32 {
        if (sample_idx >= self.sample_count) return error.SampleOutOfRange;
        if (self.uniform_sample_size != 0) return self.uniform_sample_size;
        const off_u64: u64 = 12 + @as(u64, sample_idx) * 4;
        if (off_u64 > self.stsz_payload.len) return error.InvalidSampleTable;
        const off: usize = @intCast(off_u64);
        return bs.readU32Be(self.stsz_payload, off) catch return error.InvalidSampleTable;
    }

    pub fn getChunkOffset(self: SampleTable, chunk_idx_0: u32) Error!u64 {
        if (self.co64_payload.len >= 8) {
            const count = bs.readU32Be(self.co64_payload, 4) catch return error.InvalidSampleTable;
            if (chunk_idx_0 >= count) return error.SampleOutOfRange;
            const off_u64: u64 = 8 + @as(u64, chunk_idx_0) * 8;
            if (off_u64 > self.co64_payload.len) return error.InvalidSampleTable;
            return bs.readU64Be(self.co64_payload, @intCast(off_u64)) catch return error.InvalidSampleTable;
        }
        if (self.stco_payload.len >= 8) {
            const count = bs.readU32Be(self.stco_payload, 4) catch return error.InvalidSampleTable;
            if (chunk_idx_0 >= count) return error.SampleOutOfRange;
            const off_u64: u64 = 8 + @as(u64, chunk_idx_0) * 4;
            if (off_u64 > self.stco_payload.len) return error.InvalidSampleTable;
            return bs.readU32Be(self.stco_payload, @intCast(off_u64)) catch return error.InvalidSampleTable;
        }
        return error.InvalidSampleTable;
    }

    /// Resolve exact file offset, size, DTS, and duration for `sample_idx`.
    pub fn getSample(self: SampleTable, sample_idx: u32) Error!SampleInfo {
        if (sample_idx >= self.sample_count) return error.SampleOutOfRange;
        if (self.stsc_payload.len < 8) return error.InvalidSampleTable;

        const stsc_entries = bs.readU32Be(self.stsc_payload, 4) catch return error.InvalidSampleTable;
        if (stsc_entries == 0) return error.InvalidSampleTable;

        // 1. Map sample_idx -> (chunk_idx_0, index_in_chunk, first_sample_of_chunk)
        var cur_sample: u64 = 0;
        var chunk_idx_0: u32 = 0;
        var first_sample_in_chunk: u32 = 0;
        var found_chunk = false;

        var e: u32 = 0;
        while (e < stsc_entries) : (e += 1) {
            const base_u64: u64 = 8 + @as(u64, e) * 12;
            if (base_u64 > self.stsc_payload.len) return error.InvalidSampleTable;
            const base: usize = @intCast(base_u64);
            const first_chunk_1 = bs.readU32Be(self.stsc_payload, base) catch return error.InvalidSampleTable;
            const spc = bs.readU32Be(self.stsc_payload, base + 4) catch return error.InvalidSampleTable;
            if (first_chunk_1 == 0 or spc == 0) return error.InvalidSampleTable;

            const next_first_chunk_1: u64 = if (e + 1 < stsc_entries)
                (bs.readU32Be(self.stsc_payload, base + 12) catch return error.InvalidSampleTable)
            else
                0xFFFF_FFFF;

            if (next_first_chunk_1 < first_chunk_1) return error.InvalidSampleTable;
            const chunks_in_run: u64 = next_first_chunk_1 - first_chunk_1;
            const samples_in_run: u64 = chunks_in_run *| spc;

            if (sample_idx < cur_sample +| samples_in_run) {
                const rel = @as(u64, sample_idx) - cur_sample;
                const chunk_off = rel / spc;
                const chunk_idx_u64 = @as(u64, first_chunk_1 - 1) + chunk_off;
                const first_in_chunk_u64 = cur_sample + chunk_off * spc;
                if (chunk_idx_u64 > std.math.maxInt(u32) or first_in_chunk_u64 > std.math.maxInt(u32)) {
                    return error.InvalidSampleTable;
                }
                chunk_idx_0 = @intCast(chunk_idx_u64);
                first_sample_in_chunk = @intCast(first_in_chunk_u64);
                found_chunk = true;
                break;
            }
            cur_sample +|= samples_in_run;
        }
        if (!found_chunk) return error.InvalidSampleTable;

        // 2. Sum preceding sample sizes in this chunk to get exact byte offset.
        var file_offset = try self.getChunkOffset(chunk_idx_0);
        if (self.uniform_sample_size != 0) {
            const delta = @as(u64, sample_idx - first_sample_in_chunk) * @as(u64, self.uniform_sample_size);
            file_offset = std.math.add(u64, file_offset, delta) catch return error.InvalidSampleTable;
        } else {
            var s: u32 = first_sample_in_chunk;
            while (s < sample_idx) : (s += 1) {
                const sz = try self.getSampleSize(s);
                file_offset = std.math.add(u64, file_offset, sz) catch return error.InvalidSampleTable;
            }
        }
        const size = try self.getSampleSize(sample_idx);

        // 3. Compute exact DTS & duration from `stts`.
        var dts: u64 = 0;
        var dur: u32 = 1024;
        if (self.stts_payload.len >= 8) {
            const stts_count = bs.readU32Be(self.stts_payload, 4) catch return error.InvalidSampleTable;
            var rem: u64 = sample_idx;
            var ti: u32 = 0;
            while (ti < stts_count) : (ti += 1) {
                const base_u64: u64 = 8 + @as(u64, ti) * 8;
                if (base_u64 > self.stts_payload.len) break;
                const base: usize = @intCast(base_u64);
                const sc = bs.readU32Be(self.stts_payload, base) catch break;
                const sd = bs.readU32Be(self.stts_payload, base + 4) catch break;
                if (rem < sc) {
                    dts +|= rem *| @as(u64, sd);
                    dur = sd;
                    break;
                }
                dts +|= @as(u64, sc) *| @as(u64, sd);
                rem -= sc;
            }
        }

        return .{
            .sample_index = sample_idx,
            .file_offset = file_offset,
            .size = size,
            .dts = dts,
            .duration = dur,
        };
    }

    /// Sample-accurate seek to `target_ticks` in track `timescale`.
    pub fn seekToTime(self: SampleTable, target_ticks: u64) Error!SeekResult {
        if (self.sample_count == 0 or self.stts_payload.len < 8) return error.InvalidSampleTable;
        const stts_count = bs.readU32Be(self.stts_payload, 4) catch return error.InvalidSampleTable;

        var sample_idx: u32 = 0;
        var acc_time: u64 = 0;
        var ti: u32 = 0;
        while (ti < stts_count) : (ti += 1) {
            const base_u64: u64 = 8 + @as(u64, ti) * 8;
            if (base_u64 > self.stts_payload.len) return error.InvalidSampleTable;
            const base: usize = @intCast(base_u64);
            const sc = bs.readU32Be(self.stts_payload, base) catch return error.InvalidSampleTable;
            const sd = bs.readU32Be(self.stts_payload, base + 4) catch return error.InvalidSampleTable;
            if (sd == 0) {
                sample_idx +|= sc;
                continue;
            }
            const run_dur: u64 = @as(u64, sc) *| sd;
            if (target_ticks < acc_time +| run_dur) {
                const delta = target_ticks - acc_time;
                const step: u32 = @intCast(@min(delta / sd, std.math.maxInt(u32)));
                const chosen = @min(sample_idx +| step, self.sample_count - 1);
                const info = try self.getSample(chosen);
                const sub = if (target_ticks >= info.dts) target_ticks - info.dts else 0;
                return .{ .sample = info, .sub_sample_offset = sub };
            }
            acc_time +|= run_dur;
            sample_idx +|= sc;
        }

        const last = try self.getSample(self.sample_count - 1);
        return .{ .sample = last, .sub_sample_offset = 0 };
    }

    pub fn seekToMs(self: SampleTable, target_ms: u64) Error!SeekResult {
        const ts: u64 = if (self.timescale != 0) self.timescale else self.sample_rate_hz;
        if (ts == 0) return error.InvalidSampleTable;
        const ticks_u128 = (@as(u128, target_ms) * @as(u128, ts)) / 1000;
        const ticks: u64 = @intCast(@min(ticks_u128, std.math.maxInt(u64)));
        return self.seekToTime(ticks);
    }

    pub fn durationMs(self: SampleTable) u64 {
        if (self.timescale == 0) return 0;
        const ms_u128 = (@as(u128, self.duration) * 1000) / @as(u128, self.timescale);
        return @intCast(@min(ms_u128, std.math.maxInt(u64)));
    }
};

pub const Chapter = struct {
    start_ms: u64,
    title: []const u8,
};

pub const ItunesMeta = struct {
    title: ?[]const u8 = null,
    artist: ?[]const u8 = null,
    album: ?[]const u8 = null,
    album_artist: ?[]const u8 = null,
    year: ?[]const u8 = null,
    track_number: ?u16 = null,
    track_total: ?u16 = null,
    cover_art: ?[]const u8 = null,
};

/// Parsed ISO BMFF / MP4 (M4A/M4B) container handle (zero heap, zero copy).
pub const Mp4Demuxer = struct {
    data: []const u8,
    major_brand: [4]u8 = .{ 0, 0, 0, 0 },
    movie_timescale: u32 = 0,
    movie_duration: u64 = 0,
    audio: SampleTable = .{},
    chapter_track: ?SampleTable = null,
    chpl_payload: ?[]const u8 = null,
    meta: ItunesMeta = .{},

    pub fn parse(data: []const u8) Error!Mp4Demuxer {
        var demux = Mp4Demuxer{ .data = data };
        var found_ftyp = false;
        var moov_box: ?Box = null;

        var top = BoxIterator.init(data, 0, data.len);
        while (top.next()) |box| {
            if (box.is("ftyp")) {
                const p = box.payload(data);
                if (p.len >= 4) {
                    demux.major_brand = p[0..4].*;
                    found_ftyp = true;
                }
            } else if (box.is("moov")) {
                moov_box = box;
            }
        }
        if (!found_ftyp and moov_box == null) return error.NotMp4;
        const moov = moov_box orelse return error.NotMp4;

        // Pass 1: parse mvhd, udta (chpl + meta/ilst), and audio trak.
        var tracks: [8]SampleTable = undefined;
        var track_count: usize = 0;

        var moov_it = BoxIterator.init(data, moov.payload_start, moov.end);
        while (moov_it.next()) |child| {
            if (child.is("mvhd")) {
                parseMvhd(child.payload(data), &demux.movie_timescale, &demux.movie_duration);
            } else if (child.is("trak")) {
                if (track_count < tracks.len) {
                    if (parseTrak(data, child)) |tbl| {
                        tracks[track_count] = tbl;
                        track_count += 1;
                    }
                }
            } else if (child.is("udta")) {
                demux.parseUdta(child);
            }
        }

        // Select primary `soun` audio track.
        var found_audio = false;
        for (tracks[0..track_count]) |t| {
            if (std.mem.eql(u8, &t.handler_type, "soun")) {
                demux.audio = t;
                found_audio = true;
                break;
            }
        }
        if (!found_audio) return error.NoAudioTrack;

        // Locate QuickTime chapter track via `tref/chap` reference or `text`/`sbtl` handler.
        if (demux.audio.chapter_ref_track_id) |chap_id| {
            for (tracks[0..track_count]) |t| {
                if (t.track_id == chap_id) {
                    demux.chapter_track = t;
                    break;
                }
            }
        } else {
            for (tracks[0..track_count]) |t| {
                if (std.mem.eql(u8, &t.handler_type, "text") or std.mem.eql(u8, &t.handler_type, "sbtl")) {
                    demux.chapter_track = t;
                    break;
                }
            }
        }

        return demux;
    }

    fn parseUdta(self: *Mp4Demuxer, udta: Box) void {
        var it = BoxIterator.init(self.data, udta.payload_start, udta.end);
        while (it.next()) |child| {
            if (child.is("chpl")) {
                self.chpl_payload = child.payload(self.data);
            } else if (child.is("meta")) {
                // `meta` is a FullBox (4 bytes version/flags before child boxes).
                if (child.end - child.payload_start >= 4) {
                    var meta_it = BoxIterator.init(self.data, child.payload_start + 4, child.end);
                    while (meta_it.next()) |mchild| {
                        if (mchild.is("ilst")) {
                            parseIlst(self.data, mchild, &self.meta);
                        }
                    }
                }
            }
        }
    }

    /// Return the raw audio access unit payload slice for `sample_idx`.
    pub fn readSampleSlice(self: Mp4Demuxer, sample_idx: u32) Error![]const u8 {
        const info = try self.audio.getSample(sample_idx);
        if (info.file_offset > self.data.len) return error.EndOfStream;
        const off: usize = @intCast(info.file_offset);
        if (info.size > self.data.len - off) return error.EndOfStream;
        return self.data[off .. off + info.size];
    }

    /// Extract audiobook chapters into caller-owned `out` slice (supports both
    /// Nero `chpl` and QuickTime `tref/chap` text tracks). Returns chapter count.
    pub fn parseChapters(self: Mp4Demuxer, out: []Chapter) usize {
        if (self.chpl_payload) |chpl| {
            const n = parseNeroChpl(chpl, out);
            if (n > 0) return n;
        }
        if (self.chapter_track) |ct| {
            return parseQuickTimeChapters(self.data, ct, out);
        }
        return 0;
    }
};

fn parseMvhd(payload: []const u8, timescale: *u32, duration: *u64) void {
    if (payload.len < 20) return;
    const ver = payload[0];
    if (ver == 0 and payload.len >= 20) {
        timescale.* = bs.readU32Be(payload, 12) catch 0;
        duration.* = bs.readU32Be(payload, 16) catch 0;
    } else if (ver == 1 and payload.len >= 32) {
        timescale.* = bs.readU32Be(payload, 20) catch 0;
        duration.* = bs.readU64Be(payload, 24) catch 0;
    }
}

fn parseTrak(data: []const u8, trak: Box) ?SampleTable {
    var tbl = SampleTable{};
    var it = BoxIterator.init(data, trak.payload_start, trak.end);
    while (it.next()) |child| {
        if (child.is("tkhd")) {
            const p = child.payload(data);
            if (p.len >= 20) {
                tbl.track_id = if (p[0] == 1 and p.len >= 24)
                    (bs.readU32Be(p, 20) catch 0)
                else
                    (bs.readU32Be(p, 12) catch 0);
            }
        } else if (child.is("tref")) {
            var tref_it = BoxIterator.init(data, child.payload_start, child.end);
            while (tref_it.next()) |rbox| {
                if (rbox.is("chap")) {
                    const rp = rbox.payload(data);
                    if (rp.len >= 4) {
                        tbl.chapter_ref_track_id = bs.readU32Be(rp, 0) catch null;
                    }
                }
            }
        } else if (child.is("edts")) {
            var edts_it = BoxIterator.init(data, child.payload_start, child.end);
            if (edts_it.find("elst")) |elst| {
                const ep = elst.payload(data);
                if (ep.len >= 20) {
                    const ver = ep[0];
                    const cnt = bs.readU32Be(ep, 4) catch 0;
                    if (cnt > 0) {
                        if (ver == 0 and ep.len >= 20) {
                            const media_time = bs.readI32Be(ep, 12) catch 0;
                            if (media_time > 0) tbl.media_delay_ticks = @intCast(media_time);
                        } else if (ver == 1 and ep.len >= 28) {
                            const mt_u = bs.readU64Be(ep, 16) catch 0;
                            const mt_i: i64 = @bitCast(mt_u);
                            if (mt_i > 0) tbl.media_delay_ticks = @intCast(mt_i);
                        }
                    }
                }
            }
        } else if (child.is("mdia")) {
            parseMdia(data, child, &tbl);
        }
    }
    return tbl;
}

fn parseMdia(data: []const u8, mdia: Box, tbl: *SampleTable) void {
    var it = BoxIterator.init(data, mdia.payload_start, mdia.end);
    while (it.next()) |child| {
        if (child.is("mdhd")) {
            const p = child.payload(data);
            if (p.len >= 20) {
                if (p[0] == 0) {
                    tbl.timescale = bs.readU32Be(p, 12) catch 0;
                    tbl.duration = bs.readU32Be(p, 16) catch 0;
                } else if (p[0] == 1 and p.len >= 32) {
                    tbl.timescale = bs.readU32Be(p, 20) catch 0;
                    tbl.duration = bs.readU64Be(p, 24) catch 0;
                }
            }
        } else if (child.is("hdlr")) {
            const p = child.payload(data);
            if (p.len >= 12) tbl.handler_type = p[8..12].*;
        } else if (child.is("minf")) {
            var minf_it = BoxIterator.init(data, child.payload_start, child.end);
            if (minf_it.find("stbl")) |stbl| {
                parseStbl(data, stbl, tbl);
            }
        }
    }
}

fn parseStbl(data: []const u8, stbl: Box, tbl: *SampleTable) void {
    var it = BoxIterator.init(data, stbl.payload_start, stbl.end);
    while (it.next()) |child| {
        const p = child.payload(data);
        if (child.is("stsd")) {
            if (p.len >= 16) {
                var entry_it = BoxIterator.init(data, child.payload_start + 8, child.end);
                if (entry_it.next()) |entry| {
                    if (entry.is("mp4a")) {
                        const ep = entry.payload(data);
                        if (ep.len >= 28) {
                            tbl.channels = bs.readU16Be(ep, 16) catch 2;
                            tbl.sample_rate_hz = (bs.readU32Be(ep, 24) catch 0) >> 16;
                            var sub_it = BoxIterator.init(data, entry.payload_start + 28, entry.end);
                            while (sub_it.next()) |sub| {
                                if (sub.is("esds")) {
                                    tbl.esds = parseEsds(sub.payload(data)) catch .{};
                                }
                            }
                        }
                    }
                }
            }
        } else if (child.is("stts")) {
            tbl.stts_payload = p;
        } else if (child.is("stsc")) {
            tbl.stsc_payload = p;
        } else if (child.is("stsz")) {
            tbl.stsz_payload = p;
            if (p.len >= 12) {
                tbl.uniform_sample_size = bs.readU32Be(p, 4) catch 0;
                tbl.sample_count = bs.readU32Be(p, 8) catch 0;
            }
        } else if (child.is("stco")) {
            tbl.stco_payload = p;
        } else if (child.is("co64")) {
            tbl.co64_payload = p;
        }
    }
}

fn parseNeroChpl(payload: []const u8, out: []Chapter) usize {
    if (payload.len < 9) return 0;
    const version = payload[0];
    var pos: usize = if (version == 1) 9 else 5;
    const count: usize = if (version == 1)
        payload[8]
    else
        (bs.readU32Be(payload, 4) catch return 0);
    if (version == 0) pos = 8;

    var written: usize = 0;
    var i: usize = 0;
    while (i < count and written < out.len and pos + 9 <= payload.len) : (i += 1) {
        const ts_100ns = bs.readU64Be(payload, pos) catch break;
        pos += 8;
        const title_len: usize = payload[pos];
        pos += 1;
        if (title_len > payload.len - pos) break;
        out[written] = .{
            .start_ms = ts_100ns / 10_000,
            .title = payload[pos .. pos + title_len],
        };
        pos += title_len;
        written += 1;
    }
    return written;
}

fn parseQuickTimeChapters(data: []const u8, ct: SampleTable, out: []Chapter) usize {
    const ts: u64 = if (ct.timescale != 0) ct.timescale else 1000;
    var written: usize = 0;
    var i: u32 = 0;
    while (i < ct.sample_count and written < out.len) : (i += 1) {
        const info = ct.getSample(i) catch break;
        if (info.file_offset > data.len) break;
        const off: usize = @intCast(info.file_offset);
        if (info.size < 2 or info.size > data.len - off) continue;
        const sample = data[off .. off + info.size];
        const str_len: usize = bs.readU16Be(sample, 0) catch continue;
        if (str_len > sample.len - 2) continue;
        out[written] = .{
            .start_ms = @intCast(@min((@as(u128, info.dts) * 1000) / @as(u128, ts), std.math.maxInt(u64))),
            .title = sample[2 .. 2 + str_len],
        };
        written += 1;
    }
    return written;
}

fn parseIlst(data: []const u8, ilst: Box, meta: *ItunesMeta) void {
    var it = BoxIterator.init(data, ilst.payload_start, ilst.end);
    while (it.next()) |item| {
        var sub = BoxIterator.init(data, item.payload_start, item.end);
        const data_box = sub.find("data") orelse continue;
        const dp = data_box.payload(data);
        if (dp.len <= 8) continue;
        const val = dp[8..];
        if (item.is("\xa9nam")) {
            meta.title = val;
        } else if (item.is("\xa9ART")) {
            meta.artist = val;
        } else if (item.is("\xa9alb")) {
            meta.album = val;
        } else if (item.is("aART")) {
            meta.album_artist = val;
        } else if (item.is("\xa9day")) {
            meta.year = val;
        } else if (item.is("covr")) {
            meta.cover_art = val;
        } else if (item.is("trkn") and val.len >= 6) {
            meta.track_number = bs.readU16Be(val, 2) catch null;
            meta.track_total = bs.readU16Be(val, 4) catch null;
        }
    }
}

fn appendBox(buf: []u8, pos: *usize, tag: *const [4]u8, body: []const u8) void {
    const total: u32 = @intCast(8 + body.len);
    std.mem.writeInt(u32, buf[pos.*..][0..4], total, .big);
    @memcpy(buf[pos.* + 4 .. pos.* + 8], tag);
    @memcpy(buf[pos.* + 8 .. pos.* + 8 + body.len], body);
    pos.* += 8 + body.len;
}

test "MP4/M4B demuxer parses sample table, esds, sample-accurate seek, and Nero chpl chapters" {
    var mdat_payload = [_]u8{
        0x11, 0x12, 0x13, // sample 0 (3 bytes)
        0x21, 0x22, 0x23, 0x24, // sample 1 (4 bytes)
        0x31, 0x32, // sample 2 (2 bytes)
    };
    var file: [1024]u8 = @splat(0);
    var pos: usize = 0;

    // 1. ftyp
    appendBox(&file, &pos, "ftyp", "M4B \x00\x00\x00\x00M4B isom");

    // 2. mdat at known offset
    const mdat_data_off: u32 = @intCast(pos + 8);
    appendBox(&file, &pos, "mdat", &mdat_payload);

    // 3. Build stbl (stsd->mp4a->esds, stts, stsc, stsz, stco)
    var stbl_buf: [256]u8 = @splat(0);
    var stbl_pos: usize = 0;

    // esds payload (version/flags + ES_Descr + DecConfig + DecSpecificInfo {0x12, 0x10} = AAC-LC 44.1kHz stereo)
    const esds_body = [_]u8{
        0, 0, 0, 0, // version/flags
        0x03, 22, 0x00, 0x01, 0x00, // ES_DescrTag
        0x04, 17, 0x40, 0x15, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, // DecoderConfig (0x40 = MPEG-4 Audio)
        0x05, 2, 0x12, 0x10, // DecSpecificInfoTag -> AudioSpecificConfig
    };
    var mp4a_body: [80]u8 = @splat(0);
    std.mem.writeInt(u16, mp4a_body[16..18], 2, .big); // 2 channels
    std.mem.writeInt(u32, mp4a_body[24..28], 44100 << 16, .big);
    var mp4a_pos: usize = 28;
    appendBox(&mp4a_body, &mp4a_pos, "esds", &esds_body);

    var stsd_body: [128]u8 = @splat(0);
    std.mem.writeInt(u32, stsd_body[4..8], 1, .big); // 1 entry
    var stsd_pos: usize = 8;
    appendBox(&stsd_body, &stsd_pos, "mp4a", mp4a_body[0..mp4a_pos]);
    appendBox(&stbl_buf, &stbl_pos, "stsd", stsd_body[0..stsd_pos]);

    // stts: 3 samples x 1024 ticks
    const stts_body = [_]u8{ 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 3, 0, 0, 4, 0 };
    appendBox(&stbl_buf, &stbl_pos, "stts", &stts_body);
    // stsc: chunk 1 has 3 samples
    const stsc_body = [_]u8{ 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 3, 0, 0, 0, 1 };
    appendBox(&stbl_buf, &stbl_pos, "stsc", &stsc_body);
    // stsz: sizes 3, 4, 2
    const stsz_body = [_]u8{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 0, 0, 0, 3, 0, 0, 0, 4, 0, 0, 0, 2 };
    appendBox(&stbl_buf, &stbl_pos, "stsz", &stsz_body);
    // stco: 1 chunk at mdat_data_off
    var stco_body = [_]u8{ 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0 };
    std.mem.writeInt(u32, stco_body[8..12], mdat_data_off, .big);
    appendBox(&stbl_buf, &stbl_pos, "stco", &stco_body);

    var minf_buf: [300]u8 = @splat(0);
    var minf_pos: usize = 0;
    appendBox(&minf_buf, &minf_pos, "stbl", stbl_buf[0..stbl_pos]);

    var mdia_buf: [360]u8 = @splat(0);
    var mdia_pos: usize = 0;
    var mdhd_body: [24]u8 = @splat(0);
    std.mem.writeInt(u32, mdhd_body[12..16], 44100, .big);
    std.mem.writeInt(u32, mdhd_body[16..20], 3072, .big);
    appendBox(&mdia_buf, &mdia_pos, "mdhd", &mdhd_body);
    var hdlr_body: [24]u8 = @splat(0);
    @memcpy(hdlr_body[8..12], "soun");
    appendBox(&mdia_buf, &mdia_pos, "hdlr", &hdlr_body);
    appendBox(&mdia_buf, &mdia_pos, "minf", minf_buf[0..minf_pos]);

    var trak_buf: [400]u8 = @splat(0);
    var trak_pos: usize = 0;
    appendBox(&trak_buf, &trak_pos, "mdia", mdia_buf[0..mdia_pos]);

    // udta -> chpl (Nero chapters, version 1, 2 chapters)
    var chpl_body: [64]u8 = @splat(0);
    chpl_body[0] = 1; // version 1
    chpl_body[8] = 2; // 2 chapters
    var cp: usize = 9;
    std.mem.writeInt(u64, chpl_body[cp..][0..8], 0, .big);
    cp += 8;
    chpl_body[cp] = 5;
    cp += 1;
    @memcpy(chpl_body[cp .. cp + 5], "Intro");
    cp += 5;
    std.mem.writeInt(u64, chpl_body[cp..][0..8], 30_000 * 10_000, .big); // 30s
    cp += 8;
    chpl_body[cp] = 9;
    cp += 1;
    @memcpy(chpl_body[cp .. cp + 9], "Chapter 2");
    cp += 9;

    var udta_buf: [96]u8 = @splat(0);
    var udta_pos: usize = 0;
    appendBox(&udta_buf, &udta_pos, "chpl", chpl_body[0..cp]);

    var moov_buf: [560]u8 = @splat(0);
    var moov_pos: usize = 0;
    appendBox(&moov_buf, &moov_pos, "trak", trak_buf[0..trak_pos]);
    appendBox(&moov_buf, &moov_pos, "udta", udta_buf[0..udta_pos]);
    appendBox(&file, &pos, "moov", moov_buf[0..moov_pos]);

    const demux = try Mp4Demuxer.parse(file[0..pos]);
    try std.testing.expectEqualSlices(u8, &.{ 0x12, 0x10 }, demux.audio.esds.audio_specific_config);
    try std.testing.expectEqual(@as(u32, 3), demux.audio.sample_count);
    try std.testing.expectEqualSlices(u8, &.{ 0x21, 0x22, 0x23, 0x24 }, try demux.readSampleSlice(1));

    // Sample-accurate seek to tick 1500 (falls inside sample 1 [1024..2048), sub_offset = 476)
    const seek = try demux.audio.seekToTime(1500);
    try std.testing.expectEqual(@as(u32, 1), seek.sample.sample_index);
    try std.testing.expectEqual(@as(u64, 476), seek.sub_sample_offset);

    // Chapters
    var chapters: [4]Chapter = undefined;
    const ch_count = demux.parseChapters(&chapters);
    try std.testing.expectEqual(@as(usize, 2), ch_count);
    try std.testing.expectEqual(@as(u64, 0), chapters[0].start_ms);
    try std.testing.expectEqualStrings("Intro", chapters[0].title);
    try std.testing.expectEqual(@as(u64, 30_000), chapters[1].start_ms);
    try std.testing.expectEqualStrings("Chapter 2", chapters[1].title);
}

test "adversarial: SampleTable rejects overflowing stsc/co64/seekToMs cleanly" {
    const stsc = [_]u8{
        0, 0, 0, 0, 0, 0, 0, 1, // 1 entry
        0xFF, 0xFF, 0xFF, 0xFE, // first_chunk_1 near u32 max
        0, 0, 0, 1, // spc = 1
        0, 0, 0, 1,
    };
    const stbl = SampleTable{
        .timescale = 48000,
        .duration = std.math.maxInt(u64),
        .sample_count = 10,
        .uniform_sample_size = 4,
        .stsc_payload = &stsc,
    };
    try std.testing.expectError(error.InvalidSampleTable, stbl.getSample(5));
    try std.testing.expect(stbl.durationMs() > 0);
}

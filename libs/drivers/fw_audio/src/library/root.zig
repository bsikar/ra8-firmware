//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public umbrella for `fw_audio` deterministic music library, CUE/playlist,
//! cover-art pipeline, and audiobook/WSOLA modules (`RA8FW-1695..1701`).
//! Pure freestanding zero-heap Zig with zero C interop.

const std = @import("std");

pub const metadata = @import("metadata.zig");
pub const catalog = @import("catalog.zig");
pub const cue = @import("cue.zig");
pub const playlist = @import("playlist.zig");
pub const cover_art = @import("cover_art.zig");
pub const audiobook = @import("audiobook.zig");

// Top-level re-exports for ergonomic imports.
pub const FixedStr = metadata.FixedStr;
pub const TagFormat = metadata.TagFormat;
pub const CoverArtRef = metadata.CoverArtRef;
pub const TrackMeta = metadata.TrackMeta;
pub const extractMetadata = metadata.extract;

pub const StorageError = catalog.StorageError;
pub const StorageVtable = catalog.StorageVtable;
pub const FlashStorage = catalog.FlashStorage;
pub const RamStorage = catalog.RamStorage;
pub const SortOrder = catalog.SortOrder;
pub const CatalogEntry = catalog.CatalogEntry;
pub const MountStats = catalog.MountStats;
pub const Catalog = catalog.Catalog;
pub const fnv1a64 = catalog.fnv1a64;

pub const CueError = cue.CueError;
pub const Timecode = cue.Timecode;
pub const CueTrack = cue.CueTrack;
pub const TrackSpan = cue.TrackSpan;
pub const CueSheet = cue.CueSheet;

pub const PlaylistFormat = playlist.PlaylistFormat;
pub const PlaylistEntry = playlist.PlaylistEntry;
pub const Playlist = playlist.Playlist;
pub const RepeatMode = playlist.RepeatMode;
pub const QueueItem = playlist.QueueItem;
pub const PlayQueue = playlist.PlayQueue;

pub const ImageFormat = cover_art.ImageFormat;
pub const PixelFormat = cover_art.PixelFormat;
pub const ImageInfo = cover_art.ImageInfo;
pub const ArtSource = cover_art.ArtSource;
pub const RamBudget = cover_art.RamBudget;
pub const DecodePlan = cover_art.DecodePlan;
pub const DecoderVtable = cover_art.DecoderVtable;
pub const DecodeResult = cover_art.DecodeResult;
pub const ThumbCacheEntry = cover_art.ThumbCacheEntry;
pub const ThumbCacheIndex = cover_art.ThumbCacheIndex;

pub const Chapter = audiobook.Chapter;
pub const ChapterProgress = audiobook.ChapterProgress;
pub const ChapterList = audiobook.ChapterList;
pub const Bookmark = audiobook.Bookmark;
pub const BookmarkStore = audiobook.BookmarkStore;
pub const SleepMode = audiobook.SleepMode;
pub const SleepAction = audiobook.SleepAction;
pub const SleepTimer = audiobook.SleepTimer;
pub const WsolaScaler = audiobook.WsolaScaler;

test "library umbrella references all submodule declarations and tests" {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(metadata);
    std.testing.refAllDecls(metadata.id3);
    std.testing.refAllDecls(catalog);
    std.testing.refAllDecls(cue);
    std.testing.refAllDecls(playlist);
    std.testing.refAllDecls(cover_art);
    std.testing.refAllDecls(audiobook);
}

const testing = std.testing;
const lib = @This();

fn makeMinimalPng(out: *[29]u8, width: u32, height: u32) void {
    out.* = @splat(0);
    @memcpy(out[0..8], "\x89PNG\r\n\x1a\n");
    std.mem.writeInt(u32, out[8..12], 13, .big);
    @memcpy(out[12..16], "IHDR");
    std.mem.writeInt(u32, out[16..20], width, .big);
    std.mem.writeInt(u32, out[20..24], height, .big);
    out[24] = 8;
    out[25] = 2; // RGB
}

fn makeMinimalJpeg(out: *[21]u8, width: u16, height: u16) void {
    out.* = .{
        0xFF,                    0xD8,
        0xFF,                    0xE0,
        0x00,                    0x04,
        0x00,                    0x00,
        0xFF,                    0xC0,
        0x00,                    0x0B,
        0x08,                    @intCast(height >> 8),
        @intCast(height & 0xFF), @intCast(width >> 8),
        @intCast(width & 0xFF),  0x03,
        0x00,                    0x00,
        0x00,
    };
}

fn putSynchsafe(dst: *[4]u8, val: u32) void {
    dst[0] = @intCast((val >> 21) & 0x7F);
    dst[1] = @intCast((val >> 14) & 0x7F);
    dst[2] = @intCast((val >> 7) & 0x7F);
    dst[3] = @intCast(val & 0x7F);
}

fn buildId3v24Track(buf: []u8, jpg: []const u8) usize {
    @memset(buf, 0);
    @memcpy(buf[0..3], "ID3");
    buf[3] = 4; // v2.4
    buf[4] = 0;
    buf[5] = 0;
    var pos: usize = 10;

    const frames = [_]struct { id: *const [4]u8, data: []const u8 }{
        .{ .id = "TIT2", .data = "\x03Time" },
        .{ .id = "TPE1", .data = "\x03Pink Floyd" },
        .{ .id = "TALB", .data = "\x03Dark Side" },
        .{ .id = "TCON", .data = "\x03Progressive Rock" },
        .{ .id = "TDRC", .data = "\x031973-03-01" },
        .{ .id = "TRCK", .data = "\x034/10" },
        .{ .id = "TLEN", .data = "\x03413000" },
    };
    for (frames) |f| {
        @memcpy(buf[pos .. pos + 4], f.id);
        putSynchsafe(buf[pos + 4 .. pos + 8][0..4], @intCast(f.data.len));
        buf[pos + 8] = 0;
        buf[pos + 9] = 0;
        pos += 10;
        @memcpy(buf[pos .. pos + f.data.len], f.data);
        pos += f.data.len;
    }

    // APIC frame with embedded JPEG
    const apic_prefix = "\x00image/jpeg\x00\x03\x00";
    const apic_len = apic_prefix.len + jpg.len;
    @memcpy(buf[pos .. pos + 4], "APIC");
    putSynchsafe(buf[pos + 4 .. pos + 8][0..4], @intCast(apic_len));
    buf[pos + 8] = 0;
    buf[pos + 9] = 0;
    pos += 10;
    @memcpy(buf[pos .. pos + apic_prefix.len], apic_prefix);
    pos += apic_prefix.len;
    @memcpy(buf[pos .. pos + jpg.len], jpg);
    pos += jpg.len;

    putSynchsafe(buf[6..10][0..4], @intCast(pos - 10));
    return pos;
}

fn buildOggOpusBuffer(buf: []u8) usize {
    @memset(buf, 0);
    var pos: usize = 0;

    // Page 1: OpusHead (19 bytes)
    @memcpy(buf[pos .. pos + 4], "OggS");
    buf[pos + 26] = 1; // 1 segment
    buf[pos + 27] = 19;
    pos += 28;
    @memcpy(buf[pos .. pos + 8], "OpusHead");
    buf[pos + 8] = 1; // version
    buf[pos + 9] = 2; // stereo
    pos += 19;

    // Page 2: OpusTags
    const page2_start = pos;
    @memcpy(buf[pos .. pos + 4], "OggS");
    buf[pos + 26] = 1;
    pos += 28;
    const body_start = pos;
    @memcpy(buf[pos .. pos + 8], "OpusTags");
    pos += 8;
    const vendor = "ra8-opus";
    std.mem.writeInt(u32, buf[pos .. pos + 4][0..4], vendor.len, .little);
    pos += 4;
    @memcpy(buf[pos .. pos + vendor.len], vendor);
    pos += vendor.len;
    const tags = [_][]const u8{
        "TITLE=Naima",
        "ARTIST=John Coltrane",
        "ALBUM=Giant Steps",
        "GENRE=Jazz",
        "DATE=1960",
        "TRACKNUMBER=5/7",
        "REPLAYGAIN_TRACK_GAIN=-4.50 dB",
    };
    std.mem.writeInt(u32, buf[pos .. pos + 4][0..4], tags.len, .little);
    pos += 4;
    for (tags) |t| {
        std.mem.writeInt(u32, buf[pos .. pos + 4][0..4], @intCast(t.len), .little);
        pos += 4;
        @memcpy(buf[pos .. pos + t.len], t);
        pos += t.len;
    }
    buf[page2_start + 27] = @intCast(pos - body_start);
    return pos;
}

const TestThumbDecoder = struct {
    decoded_count: u32 = 0,

    fn decode(
        ctx: *anyopaque,
        src: []const u8,
        plan: *const lib.DecodePlan,
        scratch: []u8,
        thumb_out: []u8,
    ) lib.cover_art.CoverArtError!usize {
        const self: *TestThumbDecoder = @ptrCast(@alignCast(ctx));
        self.decoded_count += 1;
        // Touch scratch and produce deterministic thumb bytes derived from src.
        const seed: u8 = if (src.len > 0) src[0] else 0x42;
        @memset(scratch, seed);
        @memset(thumb_out[0..plan.thumb_bytes], seed ^ 0x3C);
        return plan.thumb_bytes;
    }
};

test "End-to-end metadata -> catalog -> cover_art -> playlist -> play_queue persistence" {
    var jpg: [21]u8 = undefined;
    makeMinimalJpeg(&jpg, 640, 640);

    var id3_buf: [512]u8 = undefined;
    const id3_len = buildId3v24Track(&id3_buf, &jpg);

    var ogg_buf: [512]u8 = undefined;
    const ogg_len = buildOggOpusBuffer(&ogg_buf);

    var m_id3: lib.TrackMeta = .{};
    try lib.extractMetadata(id3_buf[0..id3_len], &m_id3);
    try testing.expectEqual(lib.TagFormat.id3v2_4, m_id3.source_format);
    try testing.expectEqualStrings("Time", m_id3.title.slice());
    try testing.expectEqual(@as(u32, 413_000), m_id3.duration_ms);
    try testing.expect(m_id3.cover_art.present);

    var m_opus: lib.TrackMeta = .{};
    try lib.extractMetadata(ogg_buf[0..ogg_len], &m_opus);
    try testing.expectEqual(lib.TagFormat.opus_tags, m_opus.source_format);
    try testing.expectEqualStrings("Naima", m_opus.title.slice());
    try testing.expectEqual(@as(u32, 48_000), m_opus.sample_rate_hz);
    try testing.expectEqual(@as(u8, 2), m_opus.channels);
    try testing.expectEqual(@as(?i32, -4500), m_opus.replaygain_track_gain_millidb);

    // Parse a 2-track CUE sheet and convert track 2 into TrackMeta.
    var cue_sheet: lib.CueSheet = .{};
    try cue_sheet.parse(
        "PERFORMER \"Bill Evans\"\n" ++
            "TITLE \"Waltz for Debby\"\n" ++
            "REM GENRE \"Jazz\"\n" ++
            "REM DATE 1961\n" ++
            "FILE \"Waltz.flac\" WAVE\n" ++
            "  TRACK 01 AUDIO\n" ++
            "    TITLE \"My Foolish Heart\"\n" ++
            "    INDEX 01 00:00:00\n" ++
            "  TRACK 02 AUDIO\n" ++
            "    TITLE \"Waltz for Debby\"\n" ++
            "    INDEX 00 04:55:00\n" ++
            "    INDEX 01 04:56:00\n",
    );
    var m_cue: lib.TrackMeta = .{};
    try cue_sheet.toTrackMeta(1, 44100, 10 * 60 * 44100, &m_cue);
    try testing.expectEqualStrings("Waltz for Debby", m_cue.title.slice());
    try testing.expectEqualStrings("Bill Evans", m_cue.artist.slice());

    // Index all 3 tracks into CRC-32 journaled flash catalog.
    var ram: lib.RamStorage(8192, 1024) = .{};
    var cat: lib.Catalog(16) = .{};
    try cat.initInPlace(ram.storage());
    _ = try cat.mount();

    const tid1 = try cat.upsertFromMeta("/music/pf/04_time.mp3", 1000, 8_000_000, &m_id3);
    const tid2 = try cat.upsertFromMeta("/music/jc/05_naima.opus", 1001, 4_000_000, &m_opus);
    const tid3 = try cat.upsertFromMeta("/music/be/waltz.cue#02", 1002, 12_000_000, &m_cue);

    // Artist sort order: Bill Evans -> John Coltrane -> Pink Floyd.
    const by_artist = cat.sortedView(.artist);
    try testing.expectEqual(@as(usize, 3), by_artist.len);
    try testing.expectEqual(tid3, cat.entries[by_artist[0]].track_id);
    try testing.expectEqual(tid2, cat.entries[by_artist[1]].track_id);
    try testing.expectEqual(tid1, cat.entries[by_artist[2]].track_id);

    // Dispatch embedded cover art from ID3v2.4 track through bounded-RAM pipeline & LRU cache.
    const art_bytes = m_id3.cover_art.bytes(id3_buf[0..id3_len]).?;
    var dec = TestThumbDecoder{};
    const vtable = lib.DecoderVtable{ .decode_to_thumb = TestThumbDecoder.decode };
    var scratch: [64 * 1024]u8 = undefined;
    var thumb_out: [64 * 64 * 2]u8 = undefined;
    const budget = lib.RamBudget{
        .max_scratch_bytes = 64 * 1024,
        .target_thumb_w = 64,
        .target_thumb_h = 64,
        .pixel_format = .rgb565,
    };
    const dec_res = try lib.cover_art.dispatchDecode(art_bytes, budget, @ptrCast(&dec), &vtable, &scratch, &thumb_out);
    try testing.expectEqual(@as(u32, 1), dec.decoded_count);
    try testing.expectEqual(lib.ImageFormat.jpeg, dec_res.plan.info.format);

    var cache: lib.ThumbCacheIndex(8) = .{};
    const key = lib.cover_art.computeArtKey(m_id3.effectiveAlbumArtist(), m_id3.album.slice(), dec_res.payload_crc32);
    _ = cache.putOrEvict(.{
        .art_key = key,
        .flash_offset = 0,
        .byte_size = @intCast(dec_res.bytes_written),
        .payload_crc32 = dec_res.payload_crc32,
        .width = dec_res.plan.thumb_w,
        .height = dec_res.plan.thumb_h,
        .pixel_format = .rgb565,
        .source_format = dec_res.plan.info.format,
    }, 100);
    try testing.expect(cache.lookup(key, 101) != null);

    // Export catalog order to M3U8, re-parse, and persist PlayQueue state.
    var pl: lib.Playlist(16) = .{};
    for (by_artist) |slot| {
        const e = &cat.entries[slot];
        try pl.add(e.path.slice(), e.title.slice(), @intCast(e.duration_ms / 1000));
    }
    var m3u_buf: [1024]u8 = undefined;
    const m3u_str = try pl.writeM3u(&m3u_buf);
    var pl_reloaded: lib.Playlist(16) = .{};
    try pl_reloaded.parse(m3u_str);
    try testing.expectEqual(@as(u16, 3), pl_reloaded.count);

    var queue: lib.PlayQueue(16) = .{};
    for (pl_reloaded.slice(), 0..) |entry, i| {
        try queue.enqueue(.{
            .track_id = @intCast(i + 1),
            .path_hash = lib.fnv1a64(entry.path.slice()),
            .duration_ms = if (entry.duration_sec > 0) @as(u32, @intCast(entry.duration_sec)) * 1000 else 0,
        });
    }
    queue.setShuffle(true, 0xDEAD_BEEF_1234_5678);
    queue.setResumePoint(12_345, 544_414);
    var q_blob: [512]u8 = undefined;
    const q_len = try queue.serialize(&q_blob);
    var queue2: lib.PlayQueue(16) = .{};
    try queue2.deserialize(q_blob[0..q_len]);
    try testing.expectEqual(queue.current().?.path_hash, queue2.current().?.path_hash);
    try testing.expectEqual(@as(u32, 12_345), queue2.resume_position_ms);

    // Compact flash catalog & remount fresh instance.
    try cat.compact();
    var cat_rebooted: lib.Catalog(16) = .{};
    try cat_rebooted.initInPlace(ram.storage());
    const stats = try cat_rebooted.mount();
    try testing.expectEqual(@as(u16, 3), stats.live_tracks);
    try testing.expectEqual(@as(u32, 2), stats.generation);
}

fn goertzelChannelMag(interleaved: []const i16, channels: usize, ch: usize, sr: f64, freq_hz: f64) f64 {
    const frames = interleaved.len / channels;
    const omega = (2.0 * std.math.pi * freq_hz) / sr;
    const coeff = 2.0 * std.math.cos(omega);
    var s1: f64 = 0.0;
    var s2: f64 = 0.0;
    for (0..frames) |i| {
        const s0 = @as(f64, @floatFromInt(interleaved[i * channels + ch])) + coeff * s1 - s2;
        s2 = s1;
        s1 = s0;
    }
    const power = s1 * s1 + s2 * s2 - coeff * s1 * s2;
    return @sqrt(@max(0.0, power)) / @as(f64, @floatFromInt(frames));
}

test "Stereo 44.1 kHz WSOLA 2.0x preserves independent L/R pitch without clipping" {
    const sr: u32 = 44_100;
    const in_frames: usize = 22_050; // 0.5 seconds stereo
    const f_left: f64 = 300.0;
    const f_right: f64 = 600.0;

    var input: [in_frames * 2]i16 = undefined;
    for (0..in_frames) |i| {
        const t = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(sr));
        input[i * 2] = @intFromFloat(@round(14000.0 * std.math.sin(2.0 * std.math.pi * f_left * t)));
        input[i * 2 + 1] = @intFromFloat(@round(14000.0 * std.math.sin(2.0 * std.math.pi * f_right * t)));
    }

    var scaler: lib.WsolaScaler = undefined;
    try scaler.initInPlace(sr, 2);
    try scaler.setSpeedMilli(2000);

    var output: [in_frames * 2]i16 = @splat(0);
    var in_pos: usize = 0;
    var out_frames: usize = 0;
    while (in_pos < in_frames) {
        const accepted = scaler.pushInput(input[in_pos * 2 ..]);
        in_pos += accepted;
        out_frames += scaler.pullOutput(output[out_frames * 2 ..]);
    }

    // 2.0x speed halves duration: expect ~10,000..11,200 output frames.
    try testing.expect(out_frames >= 9500 and out_frames <= 11500);

    const active_slice = output[900 * 2 .. out_frames * 2];
    const left_300 = goertzelChannelMag(active_slice, 2, 0, @floatFromInt(sr), f_left);
    const left_600 = goertzelChannelMag(active_slice, 2, 0, @floatFromInt(sr), f_left * 2.0);
    const right_600 = goertzelChannelMag(active_slice, 2, 1, @floatFromInt(sr), f_right);
    const right_1200 = goertzelChannelMag(active_slice, 2, 1, @floatFromInt(sr), f_right * 2.0);

    try testing.expect(left_300 > 5000.0);
    try testing.expect(left_300 > left_600 * 15.0);
    try testing.expect(right_600 > 5000.0);
    try testing.expect(right_600 > right_1200 * 15.0);
}

test "Adversarial malformed inputs and RAM guardrail rejections" {
    var meta: lib.TrackMeta = .{};
    try testing.expectError(error.UnsupportedFormat, lib.extractMetadata("random garbage", &meta));
    // Invalid synchsafe byte (MSB set in size field)
    const bad_id3 = [_]u8{ 'I', 'D', '3', 3, 0, 0, 0x80, 0, 0, 10 };
    try testing.expectError(error.InvalidSynchsafe, lib.metadata.parseId3v2(&bad_id3, &meta));

    // Oversize PNG rejected by RAM budget
    var big_png: [29]u8 = undefined;
    makeMinimalPng(&big_png, 4096, 4096);
    const tiny_budget = lib.RamBudget{
        .max_scratch_bytes = 8 * 1024,
        .target_thumb_w = 128,
        .target_thumb_h = 128,
        .pixel_format = .rgb565,
    };
    try testing.expectError(error.ExceedsRamBudget, lib.cover_art.planDecode(&big_png, tiny_budget));

    // Invalid WSOLA parameters rejected cleanly
    var wsola: lib.WsolaScaler = undefined;
    try testing.expectError(error.InvalidSampleRate, wsola.initInPlace(4000, 1));
    try testing.expectError(error.InvalidChannels, wsola.initInPlace(44100, 3));
    try wsola.initInPlace(44100, 1);
    try testing.expectError(error.InvalidSpeed, wsola.setSpeedMilli(250));
    try testing.expectError(error.InvalidSpeed, wsola.setSpeedMilli(4000));

    // Corrupted bookmark & thumb cache payloads fail cleanly
    var bmk: lib.BookmarkStore(4) = .{};
    try testing.expectError(error.CorruptedBookmarks, bmk.deserialize("RA8BMK01corruptdata"));
    var cache: lib.ThumbCacheIndex(4) = .{};
    try testing.expectError(error.CorruptedCache, cache.deserialize("RA8THM01corruptdata"));
}

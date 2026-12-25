//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig zero-heap FLAC metadata parser (RFC 9639 / RA8FW-1666):
//! STREAMINFO, SEEKTABLE (with sample lookup), VORBIS_COMMENT zero-copy
//! iterator/lookup, embedded PICTURE extractor, and optional ID3v2 prefix skip.

const std = @import("std");
const common = @import("common.zig");
const LosslessError = common.LosslessError;
const SeekPoint = common.SeekPoint;

pub const flac_magic = "fLaC";
pub const seekpoint_placeholder: u64 = 0xFFFF_FFFF_FFFF_FFFF;

pub const BlockType = enum(u7) {
    streaminfo = 0,
    padding = 1,
    application = 2,
    seektable = 3,
    vorbis_comment = 4,
    cuesheet = 5,
    picture = 6,
    _,
};

pub const BlockHeader = struct {
    is_last: bool,
    block_type: BlockType,
    length: u24,
};

pub const StreamInfo = struct {
    min_block_size: u16,
    max_block_size: u16,
    min_frame_size: u24,
    max_frame_size: u24,
    sample_rate: u32,
    channels: u8,
    bits_per_sample: u8,
    total_samples: u64,
    md5_signature: [16]u8,

    pub fn hasMd5(self: StreamInfo) bool {
        for (self.md5_signature) |b| {
            if (b != 0) return true;
        }
        return false;
    }

    pub fn isSubset(self: StreamInfo) bool {
        if (self.max_block_size > 16384) return false;
        if (self.sample_rate <= 48000 and self.max_block_size > 4608) return false;
        return switch (self.bits_per_sample) {
            8, 12, 16, 20, 24, 32 => true,
            else => false,
        };
    }
};

pub const PictureType = enum(u32) {
    other = 0,
    file_icon_32x32 = 1,
    other_file_icon = 2,
    front_cover = 3,
    back_cover = 4,
    leaflet_page = 5,
    media = 6,
    lead_artist = 7,
    artist = 8,
    conductor = 9,
    band = 10,
    composer = 11,
    lyricist = 12,
    recording_location = 13,
    during_recording = 14,
    during_performance = 15,
    video_capture = 16,
    bright_colored_fish = 17,
    illustration = 18,
    artist_logotype = 19,
    publisher_logotype = 20,
    _,
};

pub const Picture = struct {
    picture_type: PictureType,
    mime_type: []const u8,
    description: []const u8,
    width: u32,
    height: u32,
    color_depth: u32,
    indexed_colors: u32,
    data: []const u8,
};

pub const Comment = struct {
    key: []const u8,
    value: []const u8,
    raw: []const u8,
};

pub const VorbisComments = struct {
    vendor: []const u8,
    count: u32,
    entries_bytes: []const u8,

    pub const Iterator = struct {
        bytes: []const u8,
        pos: usize = 0,
        remaining: u32,

        pub fn next(self: *Iterator) LosslessError!?Comment {
            if (self.remaining == 0) return null;
            const len = try common.readLeU32(self.bytes, self.pos);
            self.pos += 4;
            if (len > self.bytes.len - self.pos) return error.UnexpectedEof;
            const raw = self.bytes[self.pos .. self.pos + len];
            self.pos += len;
            self.remaining -= 1;

            const eq_idx = std.mem.indexOfScalar(u8, raw, '=') orelse return Comment{
                .key = raw,
                .value = raw[raw.len..],
                .raw = raw,
            };
            return Comment{
                .key = raw[0..eq_idx],
                .value = raw[eq_idx + 1 ..],
                .raw = raw,
            };
        }
    };

    pub fn iterator(self: VorbisComments) Iterator {
        return .{
            .bytes = self.entries_bytes,
            .pos = 0,
            .remaining = self.count,
        };
    }

    /// Finds the first comment matching `key` (ASCII case-insensitive per Vorbis spec).
    pub fn find(self: VorbisComments, key: []const u8) LosslessError!?[]const u8 {
        var it = self.iterator();
        while (try it.next()) |c| {
            if (common.eqlAsciiIgnoreCase(c.key, key)) return c.value;
        }
        return null;
    }
};

pub const SeekTable = struct {
    raw: []const u8,

    pub fn count(self: SeekTable) usize {
        return self.raw.len / 18;
    }

    pub fn get(self: SeekTable, idx: usize) LosslessError!SeekPoint {
        if (idx >= self.count()) return error.SeekOutOfRange;
        const off = idx * 18;
        return .{
            .sample_offset = try common.readBeU64(self.raw, off),
            .byte_offset = try common.readBeU64(self.raw, off + 8),
            .frame_samples = try common.readBeU16(self.raw, off + 16),
        };
    }

    /// Returns the last non-placeholder seek point with `sample_offset <= target_sample`.
    pub fn lookupSample(self: SeekTable, target_sample: u64) LosslessError!?SeekPoint {
        const n = self.count();
        var best: ?SeekPoint = null;
        var prev_sample: u64 = 0;
        var have_prev = false;
        for (0..n) |i| {
            const sp = try self.get(i);
            if (sp.sample_offset == seekpoint_placeholder) continue;
            if (have_prev and sp.sample_offset <= prev_sample) return error.InvalidSeekTable;
            prev_sample = sp.sample_offset;
            have_prev = true;
            if (sp.sample_offset <= target_sample) {
                best = sp;
            } else {
                break;
            }
        }
        return best;
    }
};

pub const MetadataSummary = struct {
    stream_info: StreamInfo,
    audio_offset: usize,
    block_count: usize,
    seek_table: ?SeekTable = null,
    vorbis_comments: ?VorbisComments = null,
    picture: ?Picture = null,
};

/// Skips an optional leading ID3v2 tag before `"fLaC"` if present.
pub fn skipId3v2Prefix(data: []const u8) LosslessError!usize {
    if (data.len < 10) return 0;
    if (!std.mem.eql(u8, data[0..3], "ID3")) return 0;
    if (data[3] == 0xFF or data[4] == 0xFF) return error.InvalidHeader;
    if ((data[6] & 0x80) != 0 or (data[7] & 0x80) != 0 or (data[8] & 0x80) != 0 or (data[9] & 0x80) != 0) {
        return error.InvalidHeader;
    }
    const tag_size: usize = (@as(usize, data[6]) << 21) |
        (@as(usize, data[7]) << 14) |
        (@as(usize, data[8]) << 7) |
        @as(usize, data[9]);
    const footer: usize = if ((data[5] & 0x10) != 0) 10 else 0;
    const total = 10 + tag_size + footer;
    if (total > data.len) return error.UnexpectedEof;
    return total;
}

pub fn parseBlockHeader(bytes: []const u8) LosslessError!BlockHeader {
    if (bytes.len < 4) return error.UnexpectedEof;
    const b0 = bytes[0];
    const raw_type: u7 = @truncate(b0 & 0x7F);
    if (raw_type == 127) return error.InvalidBlockType;
    const len: u24 = @intCast(try common.readBeU24(bytes, 1));
    return .{
        .is_last = (b0 & 0x80) != 0,
        .block_type = @fromBackingInt(@intCast(raw_type)),
        .length = len,
    };
}

pub fn parseStreamInfo(payload: []const u8) LosslessError!StreamInfo {
    if (payload.len != 34) return error.InvalidHeader;
    const min_bs = try common.readBeU16(payload, 0);
    const max_bs = try common.readBeU16(payload, 2);
    if (min_bs < 16 or max_bs < min_bs) return error.InvalidBlockSize;

    const min_fs: u24 = @intCast(try common.readBeU24(payload, 4));
    const max_fs: u24 = @intCast(try common.readBeU24(payload, 7));

    const packed64 = try common.readBeU64(payload, 10);
    const sample_rate: u32 = @intCast((packed64 >> 44) & 0xFFFFF);
    const channels: u8 = @intCast(((packed64 >> 41) & 0x07) + 1);
    const bits_per_sample: u8 = @intCast(((packed64 >> 36) & 0x1F) + 1);
    const total_samples: u64 = packed64 & 0x0000_000F_FFFF_FFFF;

    if (sample_rate == 0) return error.InvalidSampleRate;
    if (channels == 0 or channels > 8) return error.InvalidChannelCount;
    if (bits_per_sample < 4 or bits_per_sample > 32) return error.InvalidBitDepth;

    var md5: [16]u8 = undefined;
    @memcpy(&md5, payload[18..34]);

    return .{
        .min_block_size = min_bs,
        .max_block_size = max_bs,
        .min_frame_size = min_fs,
        .max_frame_size = max_fs,
        .sample_rate = sample_rate,
        .channels = channels,
        .bits_per_sample = bits_per_sample,
        .total_samples = total_samples,
        .md5_signature = md5,
    };
}

pub fn parseSeekTable(payload: []const u8) LosslessError!SeekTable {
    if ((payload.len % 18) != 0) return error.InvalidSeekTable;
    return .{ .raw = payload };
}

pub fn parseVorbisComments(payload: []const u8) LosslessError!VorbisComments {
    const vendor_len = try common.readLeU32(payload, 0);
    if (vendor_len > payload.len - 4) return error.UnexpectedEof;
    const vendor = payload[4 .. 4 + vendor_len];
    const count_off = 4 + vendor_len;
    const count = try common.readLeU32(payload, count_off);
    const entries = payload[count_off + 4 ..];

    // Validate comment framing eagerly so malformed counts fail immediately.
    var pos: usize = 0;
    for (0..count) |_| {
        const clen = try common.readLeU32(entries, pos);
        pos += 4;
        if (clen > entries.len - pos) return error.UnexpectedEof;
        pos += clen;
    }

    return .{
        .vendor = vendor,
        .count = count,
        .entries_bytes = entries[0..pos],
    };
}

pub fn parsePicture(payload: []const u8) LosslessError!Picture {
    var pos: usize = 0;
    const pic_type_raw = try common.readBeU32(payload, pos);
    pos += 4;

    const mime_len = try common.readBeU32(payload, pos);
    pos += 4;
    if (mime_len > payload.len - pos) return error.UnexpectedEof;
    const mime_type = payload[pos .. pos + mime_len];
    pos += mime_len;

    const desc_len = try common.readBeU32(payload, pos);
    pos += 4;
    if (desc_len > payload.len - pos) return error.UnexpectedEof;
    const description = payload[pos .. pos + desc_len];
    pos += desc_len;

    if (payload.len - pos < 20) return error.UnexpectedEof;
    const width = try common.readBeU32(payload, pos);
    const height = try common.readBeU32(payload, pos + 4);
    const color_depth = try common.readBeU32(payload, pos + 8);
    const indexed_colors = try common.readBeU32(payload, pos + 12);
    const data_len = try common.readBeU32(payload, pos + 16);
    pos += 20;

    if (data_len > payload.len - pos) return error.UnexpectedEof;
    return .{
        .picture_type = @fromBackingInt(@intCast(pic_type_raw)),
        .mime_type = mime_type,
        .description = description,
        .width = width,
        .height = height,
        .color_depth = color_depth,
        .indexed_colors = indexed_colors,
        .data = payload[pos .. pos + data_len],
    };
}

/// Parses all FLAC metadata blocks from the start of a stream, returning
/// `STREAMINFO`, optional `SEEKTABLE`, `VORBIS_COMMENT`, `PICTURE`, and the
/// exact byte offset of the first audio frame.
pub fn parseMetadata(data: []const u8) LosslessError!MetadataSummary {
    const start = try skipId3v2Prefix(data);
    if (data.len - start < 4) return error.UnexpectedEof;
    if (!std.mem.eql(u8, data[start .. start + 4], flac_magic)) return error.InvalidMagic;

    var pos: usize = start + 4;
    var block_count: usize = 0;
    var stream_info: ?StreamInfo = null;
    var seek_table: ?SeekTable = null;
    var vorbis_comments: ?VorbisComments = null;
    var picture: ?Picture = null;

    while (true) {
        const hdr = try parseBlockHeader(data[pos..]);
        pos += 4;
        if (hdr.length > data.len - pos) return error.UnexpectedEof;
        const payload = data[pos .. pos + hdr.length];
        pos += hdr.length;

        if (block_count == 0 and hdr.block_type != .streaminfo) {
            return error.InvalidHeader;
        }
        block_count += 1;

        switch (hdr.block_type) {
            .streaminfo => {
                if (stream_info != null) return error.InvalidHeader;
                stream_info = try parseStreamInfo(payload);
            },
            .seektable => {
                seek_table = try parseSeekTable(payload);
            },
            .vorbis_comment => {
                vorbis_comments = try parseVorbisComments(payload);
            },
            .picture => {
                if (picture == null) {
                    picture = try parsePicture(payload);
                }
            },
            .padding, .application, .cuesheet => {},
            _ => {},
        }

        if (hdr.is_last) break;
    }

    return .{
        .stream_info = stream_info orelse return error.InvalidHeader,
        .audio_offset = pos,
        .block_count = block_count,
        .seek_table = seek_table,
        .vorbis_comments = vorbis_comments,
        .picture = picture,
    };
}

const testing = std.testing;

test "parseStreamInfo parses 44.1kHz stereo 16-bit header" {
    var payload: [34]u8 = @splat(0);
    std.mem.writeInt(u16, payload[0..2], 4096, .big);
    std.mem.writeInt(u16, payload[2..4], 4096, .big);
    // sample_rate=44100 (20b), ch=2 -> 1 (3b), bps=16 -> 15 (5b), total=88200 (36b)
    const packed64: u64 = (@as(u64, 44100) << 44) | (@as(u64, 1) << 41) | (@as(u64, 15) << 36) | 88200;
    std.mem.writeInt(u64, payload[10..18], packed64, .big);
    payload[18] = 0xAB;

    const si = try parseStreamInfo(&payload);
    try testing.expectEqual(@as(u16, 4096), si.min_block_size);
    try testing.expectEqual(@as(u32, 44100), si.sample_rate);
    try testing.expectEqual(@as(u8, 2), si.channels);
    try testing.expectEqual(@as(u8, 16), si.bits_per_sample);
    try testing.expectEqual(@as(u64, 88200), si.total_samples);
    try testing.expect(si.hasMd5());
    try testing.expect(si.isSubset());
}

test "SeekTable lookupSample handles valid points and placeholders" {
    var raw: [54]u8 = @splat(0);
    // Point 0: sample 0, byte 0, frames 4096
    std.mem.writeInt(u64, raw[0..8], 0, .big);
    std.mem.writeInt(u64, raw[8..16], 0, .big);
    std.mem.writeInt(u16, raw[16..18], 4096, .big);
    // Point 1: sample 4096, byte 1200, frames 4096
    std.mem.writeInt(u64, raw[18..26], 4096, .big);
    std.mem.writeInt(u64, raw[26..34], 1200, .big);
    std.mem.writeInt(u16, raw[34..36], 4096, .big);
    // Point 2: placeholder
    std.mem.writeInt(u64, raw[36..44], seekpoint_placeholder, .big);

    const st = try parseSeekTable(&raw);
    try testing.expectEqual(@as(usize, 3), st.count());
    const p = (try st.lookupSample(5000)).?;
    try testing.expectEqual(@as(u64, 4096), p.sample_offset);
    try testing.expectEqual(@as(u64, 1200), p.byte_offset);
}

test "parseVorbisComments extracts vendor and case-insensitive tags" {
    var buf: [64]u8 = @splat(0);
    var pos: usize = 0;
    const vendor = "ra8-flac";
    std.mem.writeInt(u32, buf[pos..][0..4], vendor.len, .little);
    pos += 4;
    @memcpy(buf[pos .. pos + vendor.len], vendor);
    pos += vendor.len;
    std.mem.writeInt(u32, buf[pos..][0..4], 2, .little);
    pos += 4;
    const c1 = "TITLE=Blue in Green";
    std.mem.writeInt(u32, buf[pos..][0..4], c1.len, .little);
    pos += 4;
    @memcpy(buf[pos .. pos + c1.len], c1);
    pos += c1.len;
    const c2 = "Artist=Miles Davis";
    std.mem.writeInt(u32, buf[pos..][0..4], c2.len, .little);
    pos += 4;
    @memcpy(buf[pos .. pos + c2.len], c2);
    pos += c2.len;

    const vc = try parseVorbisComments(buf[0..pos]);
    try testing.expectEqualStrings("ra8-flac", vc.vendor);
    try testing.expectEqualStrings("Blue in Green", (try vc.find("title")).?);
    try testing.expectEqualStrings("Miles Davis", (try vc.find("ARTIST")).?);
    try testing.expect((try vc.find("ALBUM")) == null);
}

test "flac_meta rejects truncated picture trailer and oversized lengths cleanly" {
    // Picture block with valid type/mime/desc (0 lengths) but only 12 of 20 trailer bytes.
    const trunc_pic = [_]u8{
        0, 0, 0, 3, // front_cover
        0, 0, 0, 0, // mime_len = 0
        0, 0, 0, 0, // desc_len = 0
        0, 0, 0, 1, // width
        0, 0, 0, 1, // height
        0, 0, 0, 24, // color_depth (missing indexed_colors & data_len)
    };
    try std.testing.expectError(error.UnexpectedEof, parsePicture(&trunc_pic));

    // Oversized data_len past remaining payload.
    const bad_len_pic = [_]u8{
        0, 0, 0, 3,
        0, 0, 0, 0,
        0, 0, 0, 0,
        0, 0, 0, 1,
        0, 0, 0, 1,
        0, 0, 0, 24,
        0, 0, 0, 0,
        0xFF, 0xFF, 0xFF, 0xFF, // huge data_len
    };
    try std.testing.expectError(error.UnexpectedEof, parsePicture(&bad_len_pic));

    // Truncated Vorbis comment claiming 100 entries with 0 remaining bytes.
    const bad_vc = [_]u8{
        0, 0, 0, 0, // vendor_len = 0
        100, 0, 0, 0, // count = 100
    };
    try std.testing.expectError(error.UnexpectedEof, parseVorbisComments(&bad_vc));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig zero-heap DSD container parsers for Sony DSF and Philips
//! DFF/DSDIFF with embedded ID3v2 tag and channel-map extraction (RA8FW-1671).

const std = @import("std");
const common = @import("common.zig");
const BitOrder = common.BitOrder;
const ChannelRole = common.ChannelRole;
const LosslessError = common.LosslessError;

pub const max_dsd_channels: usize = 8;

pub const ContainerKind = enum {
    dsf,
    dff,
};

pub const DsdRate = enum(u32) {
    dsd64 = 2_822_400,
    dsd128 = 5_644_800,
    dsd256 = 11_289_600,
    dsd512 = 22_579_200,
    dsd64_48k = 3_072_000,
    dsd128_48k = 6_144_000,
    dsd256_48k = 12_288_000,

    pub fn fromSampleRate(hz: u32) LosslessError!DsdRate {
        return switch (hz) {
            2_822_400 => .dsd64,
            5_644_800 => .dsd128,
            11_289_600 => .dsd256,
            22_579_200 => .dsd512,
            3_072_000 => .dsd64_48k,
            6_144_000 => .dsd128_48k,
            12_288_000 => .dsd256_48k,
            else => error.InvalidSampleRate,
        };
    }

    pub fn multiplier(self: DsdRate) u32 {
        return switch (self) {
            .dsd64, .dsd64_48k => 64,
            .dsd128, .dsd128_48k => 128,
            .dsd256, .dsd256_48k => 256,
            .dsd512 => 512,
        };
    }
};

/// Zero-copy summary of embedded ID3v2.3 / ID3v2.4 metadata in DSF or DFF files.
pub const Id3v2Tags = struct {
    version_major: u8 = 0,
    version_minor: u8 = 0,
    raw: []const u8 = &.{},
    title: ?[]const u8 = null,
    artist: ?[]const u8 = null,
    album: ?[]const u8 = null,
    track: ?[]const u8 = null,
    year: ?[]const u8 = null,
    genre: ?[]const u8 = null,
    cover_mime: ?[]const u8 = null,
    cover_data: ?[]const u8 = null,
};

pub const DsdInfo = struct {
    kind: ContainerKind,
    rate: DsdRate,
    sample_rate: u32,
    channels: u8,
    channel_map: [max_dsd_channels]ChannelRole,
    bit_order: BitOrder,
    block_size_per_channel: u32,
    total_dsd_samples: u64,
    data_offset: usize,
    data_size: u64,
    id3: ?Id3v2Tags = null,
    diin_artist: ?[]const u8 = null,
    diin_title: ?[]const u8 = null,

    pub fn channelRoles(self: *const DsdInfo) []const ChannelRole {
        return self.channel_map[0..self.channels];
    }

    pub fn totalBytesPerChannel(self: DsdInfo) u64 {
        return self.total_dsd_samples / 8;
    }
};

/// Parses a zero-copy ID3v2.3 / ID3v2.4 tag slice.
pub fn parseId3v2(data: []const u8) LosslessError!Id3v2Tags {
    if (data.len < 10) return error.UnexpectedEof;
    if (!std.mem.eql(u8, data[0..3], "ID3")) return error.InvalidMagic;
    const major = data[3];
    const minor = data[4];
    const flags = data[5];
    if (major < 2 or major > 4) return error.UnsupportedFormat;
    if ((data[6] & 0x80) != 0 or (data[7] & 0x80) != 0 or (data[8] & 0x80) != 0 or (data[9] & 0x80) != 0) {
        return error.InvalidHeader;
    }
    const tag_body_size: usize = (@as(usize, data[6]) << 21) |
        (@as(usize, data[7]) << 14) |
        (@as(usize, data[8]) << 7) |
        @as(usize, data[9]);
    const total_len = @min(data.len, 10 + tag_body_size);

    var tags = Id3v2Tags{
        .version_major = major,
        .version_minor = minor,
        .raw = data[0..total_len],
    };

    if (major < 3) return tags;

    var pos: usize = 10;
    if ((flags & 0x40) != 0 and pos + 4 <= total_len) {
        const ext_size = if (major == 4)
            readSyncsafeU32(data[pos..][0..4]) catch return error.InvalidHeader
        else
            try common.readBeU32(data, pos);
        const extra: usize = if (major == 4) 0 else 4;
        if (ext_size > total_len - pos or extra > (total_len - pos) - ext_size) return error.UnexpectedEof;
        const skip: usize = @as(usize, ext_size) + extra;
        pos += skip;
    }

    while (pos + 10 <= total_len) {
        const fid = data[pos .. pos + 4];
        if (fid[0] == 0) break;
        const fsize: usize = if (major == 4)
            readSyncsafeU32(data[pos + 4 ..][0..4]) catch break
        else
            try common.readBeU32(data, pos + 4);
        pos += 10;
        if (fsize == 0 or fsize > total_len - pos) break;
        const body = data[pos .. pos + fsize];
        pos += fsize;

        if (std.mem.eql(u8, fid, "TIT2")) {
            tags.title = extractId3Text(body);
        } else if (std.mem.eql(u8, fid, "TPE1")) {
            tags.artist = extractId3Text(body);
        } else if (std.mem.eql(u8, fid, "TALB")) {
            tags.album = extractId3Text(body);
        } else if (std.mem.eql(u8, fid, "TRCK")) {
            tags.track = extractId3Text(body);
        } else if (std.mem.eql(u8, fid, "TYER") or std.mem.eql(u8, fid, "TDRC")) {
            tags.year = extractId3Text(body);
        } else if (std.mem.eql(u8, fid, "TCON")) {
            tags.genre = extractId3Text(body);
        } else if (std.mem.eql(u8, fid, "APIC") and tags.cover_data == null) {
            parseApicFrame(body, &tags);
        }
    }
    return tags;
}

fn readSyncsafeU32(bytes: *const [4]u8) LosslessError!u32 {
    if ((bytes[0] & 0x80) != 0 or (bytes[1] & 0x80) != 0 or (bytes[2] & 0x80) != 0 or (bytes[3] & 0x80) != 0) {
        return error.InvalidHeader;
    }
    return (@as(u32, bytes[0]) << 21) | (@as(u32, bytes[1]) << 14) | (@as(u32, bytes[2]) << 7) | @as(u32, bytes[3]);
}

fn extractId3Text(body: []const u8) ?[]const u8 {
    if (body.len <= 1) return null;
    const text = body[1..];
    var end = text.len;
    while (end > 0 and text[end - 1] == 0) end -= 1;
    if (end == 0) return null;
    return text[0..end];
}

fn parseApicFrame(body: []const u8, tags: *Id3v2Tags) void {
    if (body.len < 4) return;
    const encoding = body[0];
    const mime_end = std.mem.indexOfScalarPos(u8, body, 1, 0) orelse return;
    const mime = body[1..mime_end];
    const pic_type_pos = mime_end + 1;
    if (pic_type_pos >= body.len) return;
    var desc_pos = pic_type_pos + 1;
    if (desc_pos >= body.len) return;
    if (encoding == 1 or encoding == 2) {
        var found_end = false;
        while (desc_pos + 1 < body.len) : (desc_pos += 2) {
            if (body[desc_pos] == 0 and body[desc_pos + 1] == 0) {
                desc_pos += 2;
                found_end = true;
                break;
            }
        }
        if (!found_end) return;
    } else {
        const nul = std.mem.indexOfScalarPos(u8, body, desc_pos, 0) orelse return;
        desc_pos = nul + 1;
    }
    if (desc_pos > body.len) return;
    tags.cover_mime = mime;
    tags.cover_data = body[desc_pos..];
}

/// Auto-detects and parses either DSF (`"DSD "`) or DFF/DSDIFF (`"FRM8"`).
pub fn parseContainer(data: []const u8) LosslessError!DsdInfo {
    if (data.len < 12) return error.UnexpectedEof;
    if (std.mem.eql(u8, data[0..4], "DSD ")) {
        return parseDsf(data);
    }
    if (std.mem.eql(u8, data[0..4], "FRM8")) {
        return parseDff(data);
    }
    return error.InvalidMagic;
}

fn dsfChannelMap(channel_type: u32, channel_num: u8) [max_dsd_channels]ChannelRole {
    var map: [max_dsd_channels]ChannelRole = @splat(.unknown);
    switch (channel_type) {
        1 => map[0] = .mono,
        2 => {
            map[0] = .front_left;
            map[1] = .front_right;
        },
        3 => {
            map[0] = .front_left;
            map[1] = .front_right;
            map[2] = .front_center;
        },
        4 => {
            map[0] = .front_left;
            map[1] = .front_right;
            map[2] = .back_left;
            map[3] = .back_right;
        },
        5 => {
            map[0] = .front_left;
            map[1] = .front_right;
            map[2] = .front_center;
            map[3] = .lfe;
        },
        6 => {
            map[0] = .front_left;
            map[1] = .front_right;
            map[2] = .front_center;
            map[3] = .back_left;
            map[4] = .back_right;
        },
        7 => {
            map[0] = .front_left;
            map[1] = .front_right;
            map[2] = .front_center;
            map[3] = .lfe;
            map[4] = .back_left;
            map[5] = .back_right;
        },
        else => {
            if (channel_num == 1) map[0] = .mono else if (channel_num == 2) {
                map[0] = .front_left;
                map[1] = .front_right;
            }
        },
    }
    return map;
}

fn parseDsf(data: []const u8) LosslessError!DsdInfo {
    if (data.len < 92) return error.UnexpectedEof;
    const dsd_chunk_size = try common.readLeU64(data, 4);
    if (dsd_chunk_size != 28) return error.InvalidHeader;
    _ = try common.readLeU64(data, 12);
    const meta_offset = try common.readLeU64(data, 20);

    if (!std.mem.eql(u8, data[28..32], "fmt ")) return error.InvalidChunk;
    const fmt_size = try common.readLeU64(data, 32);
    if (fmt_size < 52 or fmt_size > data.len - 28) return error.InvalidChunk;

    const format_version = try common.readLeU32(data, 40);
    const format_id = try common.readLeU32(data, 44);
    if (format_version != 1 or format_id != 0) return error.UnsupportedFormat;

    const channel_type = try common.readLeU32(data, 48);
    const channel_num = try common.readLeU32(data, 52);
    const sample_rate = try common.readLeU32(data, 56);
    const bps = try common.readLeU32(data, 60);
    const sample_count = try common.readLeU64(data, 64);
    const block_size = try common.readLeU32(data, 72);

    if (channel_num == 0 or channel_num > max_dsd_channels) return error.InvalidChannelCount;
    if (block_size == 0) return error.InvalidBlockSize;
    const rate = try DsdRate.fromSampleRate(sample_rate);
    const bit_order: BitOrder = switch (bps) {
        1 => .lsb_first,
        8 => .msb_first,
        else => return error.InvalidBitDepth,
    };

    const data_chunk_off_u64 = std.math.add(u64, 28, fmt_size) catch return error.UnexpectedEof;
    if (data_chunk_off_u64 > data.len or data.len - @as(usize, @intCast(data_chunk_off_u64)) < 12) {
        return error.UnexpectedEof;
    }
    const data_chunk_off: usize = @intCast(data_chunk_off_u64);
    if (!std.mem.eql(u8, data[data_chunk_off .. data_chunk_off + 4], "data")) return error.InvalidChunk;
    const data_chunk_size = try common.readLeU64(data, data_chunk_off + 4);
    if (data_chunk_size < 12) return error.InvalidChunk;

    const payload_off = data_chunk_off + 12;
    const avail_payload: u64 = @intCast(data.len - payload_off);
    const payload_size = @min(data_chunk_size - 12, avail_payload);

    var id3: ?Id3v2Tags = null;
    if (meta_offset > 0 and meta_offset < data.len) {
        const moff: usize = @intCast(meta_offset);
        if (moff >= payload_off and data.len - moff >= 10 and std.mem.eql(u8, data[moff .. moff + 3], "ID3")) {
            id3 = parseId3v2(data[moff..]) catch null;
        }
    }

    const ch8: u8 = @intCast(channel_num);
    return .{
        .kind = .dsf,
        .rate = rate,
        .sample_rate = sample_rate,
        .channels = ch8,
        .channel_map = dsfChannelMap(channel_type, ch8),
        .bit_order = bit_order,
        .block_size_per_channel = block_size,
        .total_dsd_samples = sample_count,
        .data_offset = payload_off,
        .data_size = payload_size,
        .id3 = id3,
    };
}

fn dffChannelRole(id: *const [4]u8) ChannelRole {
    if (std.mem.eql(u8, id, "SLFT") or std.mem.eql(u8, id, "MLFT")) return .front_left;
    if (std.mem.eql(u8, id, "SRGT") or std.mem.eql(u8, id, "MRGT")) return .front_right;
    if (std.mem.eql(u8, id, "C   ")) return .front_center;
    if (std.mem.eql(u8, id, "LFE ")) return .lfe;
    if (std.mem.eql(u8, id, "LS  ")) return .back_left;
    if (std.mem.eql(u8, id, "RS  ")) return .back_right;
    if (std.mem.eql(u8, id, "MONO")) return .mono;
    return .unknown;
}

fn parseDff(data: []const u8) LosslessError!DsdInfo {
    if (data.len < 16) return error.UnexpectedEof;
    const form_size = try common.readBeU64(data, 4);
    if (!std.mem.eql(u8, data[12..16], "DSD ")) return error.InvalidMagic;
    const end_limit: usize = @intCast(@min(@as(u64, data.len), 12 +| form_size));

    var pos: usize = 16;
    var sample_rate: u32 = 0;
    var channels: u8 = 0;
    var channel_map: [max_dsd_channels]ChannelRole = @splat(.unknown);
    var has_dsd_data = false;
    var data_offset: usize = 0;
    var data_size: u64 = 0;
    var id3: ?Id3v2Tags = null;
    var diin_artist: ?[]const u8 = null;
    var diin_title: ?[]const u8 = null;

    while (pos + 12 <= end_limit) {
        const cid = data[pos .. pos + 4];
        const csize = try common.readBeU64(data, pos + 4);
        pos += 12;
        if (csize > end_limit - pos) return error.UnexpectedEof;
        const cend = pos + @as(usize, @intCast(csize));

        if (std.mem.eql(u8, cid, "PROP")) {
            if (csize < 4) return error.InvalidChunk;
            if (std.mem.eql(u8, data[pos .. pos + 4], "SND ")) {
                var p = pos + 4;
                while (p + 12 <= cend) {
                    const pid = data[p .. p + 4];
                    const psize = try common.readBeU64(data, p + 4);
                    p += 12;
                    if (psize > cend - p) return error.UnexpectedEof;
                    const p_len: usize = @intCast(psize);
                    if (std.mem.eql(u8, pid, "FS  ") and p_len >= 4) {
                        sample_rate = try common.readBeU32(data, p);
                    } else if (std.mem.eql(u8, pid, "CHNL") and p_len >= 2) {
                        const nch = try common.readBeU16(data, p);
                        if (nch == 0 or nch > max_dsd_channels) return error.InvalidChannelCount;
                        if (2 + @as(usize, nch) * 4 > p_len) return error.InvalidChunk;
                        channels = @intCast(nch);
                        for (0..channels) |i| {
                            channel_map[i] = dffChannelRole(data[p + 2 + i * 4 ..][0..4]);
                        }
                    } else if (std.mem.eql(u8, pid, "CMPR") and p_len >= 4) {
                        const cmpr = data[p .. p + 4];
                        if (std.mem.eql(u8, cmpr, "DST ")) return error.UnsupportedCompression;
                        if (!std.mem.eql(u8, cmpr, "DSD ")) return error.UnsupportedCompression;
                    }
                    p += p_len;
                    if ((p_len & 1) != 0 and p < cend) p += 1;
                }
            }
        } else if (std.mem.eql(u8, cid, "DSD ")) {
            has_dsd_data = true;
            data_offset = pos;
            data_size = csize;
        } else if (std.mem.eql(u8, cid, "ID3 ")) {
            id3 = parseId3v2(data[pos..cend]) catch null;
        } else if (std.mem.eql(u8, cid, "DIIN")) {
            var p = pos;
            while (p + 12 <= cend) {
                const sid = data[p .. p + 4];
                const ssize = try common.readBeU64(data, p + 4);
                p += 12;
                if (ssize > cend - p) break;
                const s_len: usize = @intCast(ssize);
                if (std.mem.eql(u8, sid, "DIAR") and s_len >= 4) {
                    const tlen = try common.readBeU32(data, p);
                    if (tlen <= s_len - 4) diin_artist = data[p + 4 .. p + 4 + tlen];
                } else if (std.mem.eql(u8, sid, "DITI") and s_len >= 4) {
                    const tlen = try common.readBeU32(data, p);
                    if (tlen <= s_len - 4) diin_title = data[p + 4 .. p + 4 + tlen];
                }
                p += s_len;
                if ((s_len & 1) != 0 and p < cend) p += 1;
            }
        }

        pos = cend;
        if ((csize & 1) != 0 and pos < end_limit) pos += 1;
    }

    if (!has_dsd_data or channels == 0 or sample_rate == 0) return error.InvalidHeader;
    const rate = try DsdRate.fromSampleRate(sample_rate);
    const bytes_per_ch = data_size / channels;

    return .{
        .kind = .dff,
        .rate = rate,
        .sample_rate = sample_rate,
        .channels = channels,
        .channel_map = channel_map,
        .bit_order = .msb_first,
        .block_size_per_channel = 1,
        .total_dsd_samples = bytes_per_ch * 8,
        .data_offset = data_offset,
        .data_size = data_size,
        .id3 = id3,
        .diin_artist = diin_artist,
        .diin_title = diin_title,
    };
}

/// Zero-heap streaming DSD reader normalizing DSF block-interleaved and DFF
/// byte-interleaved layouts into planar per-channel DSD byte streams.
pub const DsdReader = struct {
    data: []const u8,
    info: DsdInfo,
    byte_cursor: u64 = 0,

    pub fn init(data: []const u8) LosslessError!DsdReader {
        const info = try parseContainer(data);
        return .{
            .data = data,
            .info = info,
            .byte_cursor = 0,
        };
    }

    pub fn remainingBytesPerChannel(self: DsdReader) u64 {
        const total = self.info.totalBytesPerChannel();
        if (self.byte_cursor >= total) return 0;
        return total - self.byte_cursor;
    }

    /// Seeks to `dsd_sample_index` (aligned down to 8-bit DSD byte boundary).
    pub fn seekDsdSample(self: *DsdReader, dsd_sample_index: u64) LosslessError!void {
        const byte_idx = dsd_sample_index / 8;
        if (byte_idx > self.info.totalBytesPerChannel()) return error.SeekOutOfRange;
        self.byte_cursor = byte_idx;
    }

    /// Reads up to `max_bytes_per_ch` bytes per channel into `out_planar[0..channels]`.
    pub fn readPlanarBytes(
        self: *DsdReader,
        out_planar: []const []u8,
        max_bytes_per_ch: usize,
    ) LosslessError!usize {
        const chs: usize = self.info.channels;
        if (out_planar.len < chs) return error.BufferTooSmall;
        for (0..chs) |c| {
            if (out_planar[c].len < max_bytes_per_ch) return error.BufferTooSmall;
        }

        const rem = self.remainingBytesPerChannel();
        const to_read: usize = @intCast(@min(@as(u64, max_bytes_per_ch), rem));
        if (to_read == 0) return 0;

        const payload = self.data[self.info.data_offset..];
        var read_count: usize = 0;

        switch (self.info.kind) {
            .dff => {
                while (read_count < to_read) : (read_count += 1) {
                    const cur = std.math.add(u64, self.byte_cursor, read_count) catch break;
                    const frame_off_u64 = std.math.mul(u64, cur, @as(u64, chs)) catch break;
                    if (frame_off_u64 > payload.len or payload.len - @as(usize, @intCast(frame_off_u64)) < chs) break;
                    const frame_off: usize = @intCast(frame_off_u64);
                    for (0..chs) |c| {
                        out_planar[c][read_count] = payload[frame_off + c];
                    }
                }
            },
            .dsf => {
                const blk: u64 = self.info.block_size_per_channel;
                if (blk == 0) return 0;
                while (read_count < to_read) : (read_count += 1) {
                    const cur = std.math.add(u64, self.byte_cursor, read_count) catch break;
                    const blk_idx = cur / blk;
                    const in_blk = cur % blk;
                    const blk_stride = std.math.mul(u64, blk, @as(u64, chs)) catch break;
                    const blk_base = std.math.mul(u64, blk_idx, blk_stride) catch break;
                    const tail_off = std.math.mul(u64, @as(u64, chs - 1), blk) catch break;
                    const last_needed_0 = std.math.add(u64, blk_base, tail_off) catch break;
                    const last_needed = std.math.add(u64, last_needed_0, in_blk) catch break;
                    if (last_needed >= payload.len) break;
                    for (0..chs) |c| {
                        const off: usize = @intCast(blk_base + @as(u64, c) * blk + in_blk);
                        out_planar[c][read_count] = payload[off];
                    }
                }
            },
        }
        self.byte_cursor += read_count;
        return read_count;
    }
};

const testing = std.testing;

test "parseId3v2 extracts ID3v2.3 text tags and APIC cover art" {
    var tag: [96]u8 = @splat(0);
    @memcpy(tag[0..3], "ID3");
    tag[3] = 3;
    tag[4] = 0;
    tag[5] = 0;
    var pos: usize = 10;
    @memcpy(tag[pos .. pos + 4], "TIT2");
    std.mem.writeInt(u32, tag[pos + 4 ..][0..4], 13, .big);
    tag[pos + 10] = 3;
    @memcpy(tag[pos + 11 .. pos + 23], "Kind of Blue");
    pos += 23;
    @memcpy(tag[pos .. pos + 4], "APIC");
    const apic_body = "\x00image/png\x00\x03\x00\x89PNG";
    std.mem.writeInt(u32, tag[pos + 4 ..][0..4], apic_body.len, .big);
    @memcpy(tag[pos + 10 .. pos + 10 + apic_body.len], apic_body);
    pos += 10 + apic_body.len;

    const body_size: u32 = @intCast(pos - 10);
    tag[6] = @truncate((body_size >> 21) & 0x7F);
    tag[7] = @truncate((body_size >> 14) & 0x7F);
    tag[8] = @truncate((body_size >> 7) & 0x7F);
    tag[9] = @truncate(body_size & 0x7F);

    const parsed = try parseId3v2(tag[0..pos]);
    try testing.expectEqualStrings("Kind of Blue", parsed.title.?);
    try testing.expectEqualStrings("image/png", parsed.cover_mime.?);
    try testing.expectEqualStrings("\x89PNG", parsed.cover_data.?);
}

test "adversarial: DsdReader readPlanarBytes handles forged huge sample_count without overflow" {
    var dsf: [104]u8 = @splat(0);
    @memcpy(dsf[0..4], "DSD ");
    std.mem.writeInt(u64, dsf[4..12], 28, .little);
    std.mem.writeInt(u64, dsf[12..20], dsf.len, .little);
    @memcpy(dsf[28..32], "fmt ");
    std.mem.writeInt(u64, dsf[32..40], 52, .little);
    std.mem.writeInt(u32, dsf[40..44], 1, .little);
    std.mem.writeInt(u32, dsf[44..48], 0, .little);
    std.mem.writeInt(u32, dsf[48..52], 2, .little);
    std.mem.writeInt(u32, dsf[52..56], 2, .little);
    std.mem.writeInt(u32, dsf[56..60], 2_822_400, .little);
    std.mem.writeInt(u32, dsf[60..64], 1, .little);
    std.mem.writeInt(u64, dsf[64..72], std.math.maxInt(u64), .little);
    std.mem.writeInt(u32, dsf[72..76], 4096, .little);
    @memcpy(dsf[80..84], "data");
    std.mem.writeInt(u64, dsf[84..92], 24, .little);

    var reader = try DsdReader.init(&dsf);
    reader.byte_cursor = std.math.maxInt(u64) - 4;
    var ch0: [8]u8 = @splat(0);
    var ch1: [8]u8 = @splat(0);
    const out = [_][]u8{ &ch0, &ch1 };
    const got = try reader.readPlanarBytes(&out, 8);
    try std.testing.expectEqual(@as(usize, 0), got);
}

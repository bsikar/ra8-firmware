//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig zero-heap MP3 Xing/Info/LAME and Fraunhofer VBRI VBR seek index
//! parser, plus ID3v1/v1.1 and ID3v2.2/v2.3/v2.4 tag & APIC cover-art parser.

const std = @import("std");
const bs = @import("bitstream.zig");

pub const Error = error{
    NotFound,
    InvalidHeader,
    EndOfStream,
    BufferTooSmall,
    InvalidEncoding,
};

pub const ImageFormat = enum(u8) {
    unknown = 0,
    jpeg = 1,
    png = 2,
    webp = 3,
    gif = 4,

    pub fn sniff(data: []const u8) ImageFormat {
        if (data.len >= 3 and data[0] == 0xFF and data[1] == 0xD8 and data[2] == 0xFF) return .jpeg;
        if (data.len >= 8 and std.mem.eql(u8, data[0..8], "\x89PNG\r\n\x1a\n")) return .png;
        if (data.len >= 12 and std.mem.eql(u8, data[0..4], "RIFF") and std.mem.eql(u8, data[8..12], "WEBP")) return .webp;
        if (data.len >= 6 and (std.mem.eql(u8, data[0..6], "GIF87a") or std.mem.eql(u8, data[0..6], "GIF89a"))) return .gif;
        return .unknown;
    }
};

/// Decode a 4-byte ID3v2 28-bit synchsafe integer (MSB of each byte must be 0).
pub fn readSynchsafeU32(bytes: []const u8) Error!u32 {
    if (bytes.len < 4) return error.EndOfStream;
    if (((bytes[0] | bytes[1] | bytes[2] | bytes[3]) & 0x80) != 0) return error.InvalidHeader;
    return (@as(u32, bytes[0]) << 21) |
        (@as(u32, bytes[1]) << 14) |
        (@as(u32, bytes[2]) << 7) |
        @as(u32, bytes[3]);
}

/// Remove ID3v2 unsynchronisation (`0xFF 0x00` -> `0xFF`) into `out`, returning written length.
pub fn deunsync(src: []const u8, out: []u8) Error!usize {
    var dst_i: usize = 0;
    var i: usize = 0;
    while (i < src.len) : (i += 1) {
        if (dst_i >= out.len) return error.BufferTooSmall;
        out[dst_i] = src[i];
        dst_i += 1;
        if (src[i] == 0xFF and i + 1 < src.len and src[i + 1] == 0x00) {
            i += 1;
        }
    }
    return dst_i;
}

/// Parsed ID3v1 / ID3v1.1 footer tag (last 128 bytes of an MP3 stream).
pub const Id3v1Tag = struct {
    title: []const u8,
    artist: []const u8,
    album: []const u8,
    year: []const u8,
    comment: []const u8,
    track: ?u8,
    genre: u8,

    pub fn parse(data: []const u8) Error!Id3v1Tag {
        if (data.len < 128) return error.NotFound;
        const tail = data[data.len - 128 ..];
        if (!std.mem.eql(u8, tail[0..3], "TAG")) return error.NotFound;

        const is_v11 = (tail[125] == 0 and tail[126] != 0);
        return .{
            .title = trimId3v1Field(tail[3..33]),
            .artist = trimId3v1Field(tail[33..63]),
            .album = trimId3v1Field(tail[63..93]),
            .year = trimId3v1Field(tail[93..97]),
            .comment = trimId3v1Field(if (is_v11) tail[97..125] else tail[97..127]),
            .track = if (is_v11) tail[126] else null,
            .genre = tail[127],
        };
    }
};

fn trimId3v1Field(raw: []const u8) []const u8 {
    var end = raw.len;
    if (std.mem.indexOfScalar(u8, raw, 0)) |nul| end = nul;
    while (end > 0 and (raw[end - 1] == ' ' or raw[end - 1] == 0)) {
        end -= 1;
    }
    return raw[0..end];
}

pub const Id3v2Frame = struct {
    id: [4]u8,
    flags: u16,
    payload: []const u8,
    unsynced: bool,
    has_data_len_indicator: bool,

    pub fn isId(self: Id3v2Frame, tag: *const [4]u8) bool {
        return std.mem.eql(u8, &self.id, tag);
    }
};

pub const CoverArt = struct {
    mime: []const u8,
    picture_type: u8,
    description: []const u8,
    image_data: []const u8,
    image_format: ImageFormat,
    data_offset_in_frame: usize,
};

/// Parsed ID3v2.2 / v2.3 / v2.4 header and zero-copy frame slice.
pub const Id3v2Tag = struct {
    version_major: u8,
    version_minor: u8,
    flags: u8,
    total_bytes: usize,
    frames_blob: []const u8,

    pub fn isUnsync(self: Id3v2Tag) bool {
        return (self.flags & 0x80) != 0;
    }

    pub fn hasExtendedHeader(self: Id3v2Tag) bool {
        return (self.flags & 0x40) != 0;
    }

    pub fn hasFooter(self: Id3v2Tag) bool {
        return self.version_major == 4 and (self.flags & 0x10) != 0;
    }

    /// Parse an ID3v2 header at the start of `data` (offset 0).
    pub fn parse(data: []const u8) Error!Id3v2Tag {
        if (data.len < 10) return error.NotFound;
        if (!std.mem.eql(u8, data[0..3], "ID3")) return error.NotFound;
        const major = data[3];
        const minor = data[4];
        if (major < 2 or major > 4 or minor == 0xFF) return error.InvalidHeader;
        const flags = data[5];
        const body_size: usize = try readSynchsafeU32(data[6..10]);
        const footer_size: usize = if (major == 4 and (flags & 0x10) != 0) 10 else 0;
        const total = 10 + body_size + footer_size;
        if (total > data.len) return error.EndOfStream;

        var start: usize = 10;
        const end: usize = 10 + body_size;

        // Skip optional extended header cleanly.
        if ((flags & 0x40) != 0 and major >= 3) {
            if (end - start < 4) return error.InvalidHeader;
            if (major == 3) {
                const ext_size: usize = bs.readU32Be(data, start) catch return error.InvalidHeader;
                if (ext_size > end - start - 4) return error.InvalidHeader;
                start += 4 + ext_size;
            } else {
                const ext_size: usize = try readSynchsafeU32(data[start .. start + 4]);
                if (ext_size < 6 or ext_size > end - start) return error.InvalidHeader;
                start += ext_size;
            }
        }

        return .{
            .version_major = major,
            .version_minor = minor,
            .flags = flags,
            .total_bytes = total,
            .frames_blob = data[start..end],
        };
    }

    pub const FrameIterator = struct {
        major: u8,
        tag_unsync: bool,
        blob: []const u8,
        pos: usize = 0,

        pub fn next(self: *FrameIterator) ?Id3v2Frame {
            if (self.major == 2) {
                if (self.blob.len - self.pos < 6) return null;
                const hdr = self.blob[self.pos .. self.pos + 6];
                if (hdr[0] == 0) return null;
                if (!isValidFrameIdBytes(hdr[0..3])) return null;
                const fsize: usize = (@as(usize, hdr[3]) << 16) | (@as(usize, hdr[4]) << 8) | hdr[5];
                self.pos += 6;
                if (fsize > self.blob.len - self.pos) return null;
                const payload = self.blob[self.pos .. self.pos + fsize];
                self.pos += fsize;
                return .{
                    .id = mapV22Id(hdr[0..3]),
                    .flags = 0,
                    .payload = payload,
                    .unsynced = self.tag_unsync,
                    .has_data_len_indicator = false,
                };
            }

            if (self.blob.len - self.pos < 10) return null;
            const hdr = self.blob[self.pos .. self.pos + 10];
            if (hdr[0] == 0) return null;
            if (!isValidFrameIdBytes(hdr[0..4])) return null;

            const fsize: usize = if (self.major == 4)
                (readSynchsafeU32(hdr[4..8]) catch bs.readU32Be(hdr, 4) catch return null)
            else
                (bs.readU32Be(hdr, 4) catch return null);

            const flags = bs.readU16Be(hdr, 8) catch return null;
            self.pos += 10;
            if (fsize > self.blob.len - self.pos) return null;
            var payload = self.blob[self.pos .. self.pos + fsize];
            self.pos += fsize;

            const has_dli = (self.major == 4) and ((flags & 0x0001) != 0);
            if (has_dli) {
                if (payload.len < 4) return null;
                payload = payload[4..];
            }
            const frame_unsync = self.tag_unsync or ((self.major == 4) and ((flags & 0x0002) != 0));
            return .{
                .id = hdr[0..4].*,
                .flags = flags,
                .payload = payload,
                .unsynced = frame_unsync,
                .has_data_len_indicator = has_dli,
            };
        }
    };

    pub fn iterator(self: Id3v2Tag) FrameIterator {
        return .{
            .major = self.version_major,
            .tag_unsync = self.isUnsync(),
            .blob = self.frames_blob,
        };
    }
};

fn isValidFrameIdBytes(id: []const u8) bool {
    for (id) |c| {
        const ok = (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9');
        if (!ok) return false;
    }
    return true;
}

fn mapV22Id(id3: *const [3]u8) [4]u8 {
    if (std.mem.eql(u8, id3, "TT2")) return "TIT2".*;
    if (std.mem.eql(u8, id3, "TP1")) return "TPE1".*;
    if (std.mem.eql(u8, id3, "TAL")) return "TALB".*;
    if (std.mem.eql(u8, id3, "TP2")) return "TPE2".*;
    if (std.mem.eql(u8, id3, "TRK")) return "TRCK".*;
    if (std.mem.eql(u8, id3, "TYE")) return "TYER".*;
    if (std.mem.eql(u8, id3, "TCO")) return "TCON".*;
    if (std.mem.eql(u8, id3, "PIC")) return "APIC".*;
    return .{ id3[0], id3[1], id3[2], ' ' };
}

/// Decode an ID3v2 text frame payload (encoding byte + text) into UTF-8 `out_utf8`.
/// Supports encoding 0 (ISO-8859-1), 1 (UTF-16 w/ BOM), 2 (UTF-16BE), and 3 (UTF-8).
pub fn decodeTextFrame(payload: []const u8, out_utf8: []u8) Error![]const u8 {
    if (payload.len == 0) return out_utf8[0..0];
    const enc = payload[0];
    const body = payload[1..];
    var dst: usize = 0;

    switch (enc) {
        0 => {
            // ISO-8859-1 -> UTF-8
            for (body) |b| {
                if (b == 0) break;
                if (b < 0x80) {
                    if (dst + 1 > out_utf8.len) break;
                    out_utf8[dst] = b;
                    dst += 1;
                } else {
                    if (dst + 2 > out_utf8.len) break;
                    out_utf8[dst] = 0xC0 | (b >> 6);
                    out_utf8[dst + 1] = 0x80 | (b & 0x3F);
                    dst += 2;
                }
            }
            return out_utf8[0..dst];
        },
        1, 2 => {
            var big_endian = (enc == 2);
            var pos: usize = 0;
            if (enc == 1 and body.len >= 2) {
                if (body[0] == 0xFF and body[1] == 0xFE) {
                    big_endian = false;
                    pos = 2;
                } else if (body[0] == 0xFE and body[1] == 0xFF) {
                    big_endian = true;
                    pos = 2;
                }
            }
            while (pos + 2 <= body.len) {
                const u: u16 = if (big_endian)
                    std.mem.readInt(u16, body[pos..][0..2], .big)
                else
                    std.mem.readInt(u16, body[pos..][0..2], .little);
                pos += 2;
                if (u == 0) break;

                var cp: u21 = u;
                if (u >= 0xD800 and u <= 0xDBFF and pos + 2 <= body.len) {
                    const low: u16 = if (big_endian)
                        std.mem.readInt(u16, body[pos..][0..2], .big)
                    else
                        std.mem.readInt(u16, body[pos..][0..2], .little);
                    if (low >= 0xDC00 and low <= 0xDFFF) {
                        pos += 2;
                        cp = 0x10000 + ((@as(u21, u - 0xD800) << 10) | @as(u21, low - 0xDC00));
                    }
                }
                var tmp: [4]u8 = undefined;
                const n = std.unicode.utf8Encode(cp, &tmp) catch continue;
                if (dst + n > out_utf8.len) break;
                @memcpy(out_utf8[dst .. dst + n], tmp[0..n]);
                dst += n;
            }
            return out_utf8[0..dst];
        },
        3 => {
            var end = body.len;
            if (std.mem.indexOfScalar(u8, body, 0)) |nul| end = nul;
            const take = @min(end, out_utf8.len);
            @memcpy(out_utf8[0..take], body[0..take]);
            return out_utf8[0..take];
        },
        else => return error.InvalidEncoding,
    }
}

/// Parse an ID3v2 `APIC` attached picture frame (zero-copy image payload slice).
pub fn parseApicFrame(payload: []const u8) Error!CoverArt {
    if (payload.len < 4) return error.EndOfStream;
    const enc = payload[0];
    const mime_end = std.mem.indexOfScalarPos(u8, payload, 1, 0) orelse return error.InvalidHeader;
    const mime = payload[1..mime_end];
    const pic_type_pos = mime_end + 1;
    if (pic_type_pos >= payload.len) return error.EndOfStream;
    const pic_type = payload[pic_type_pos];
    const desc_start = pic_type_pos + 1;
    if (desc_start > payload.len) return error.EndOfStream;

    var img_start: usize = desc_start;
    if (enc == 1 or enc == 2) {
        // UTF-16 double-NUL terminator (aligned to 2-byte code units from desc_start).
        var p = desc_start;
        var found = false;
        while (p + 2 <= payload.len) : (p += 2) {
            if (payload[p] == 0 and payload[p + 1] == 0) {
                img_start = p + 2;
                found = true;
                break;
            }
        }
        if (!found) return error.InvalidHeader;
    } else {
        const desc_end = std.mem.indexOfScalarPos(u8, payload, desc_start, 0) orelse return error.InvalidHeader;
        img_start = desc_end + 1;
    }
    if (img_start > payload.len) return error.EndOfStream;
    const desc_end_slice = if (enc == 1 or enc == 2) img_start - 2 else img_start - 1;
    const img_data = payload[img_start..];
    return .{
        .mime = mime,
        .picture_type = pic_type,
        .description = payload[desc_start..desc_end_slice],
        .image_data = img_data,
        .image_format = ImageFormat.sniff(img_data),
        .data_offset_in_frame = img_start,
    };
}

/// Parsed Xing / Info VBR header + optional LAME gapless extension.
pub const XingHeader = struct {
    is_info_cbr: bool,
    flags: u32,
    frames: ?u32 = null,
    bytes: ?u32 = null,
    toc: ?[100]u8 = null,
    quality: ?u32 = null,
    encoder_delay: u16 = 0,
    encoder_padding: u16 = 0,
    has_lame_tag: bool = false,

    /// Parse Xing/Info header from a complete first MP3 frame slice.
    pub fn parseFromFrame(frame: []const u8) Error!XingHeader {
        if (frame.len < 40) return error.EndOfStream;
        // Standard offset depends on MPEG version & channel mode; also scan fallback within frame.
        const version_bits: u2 = @truncate((frame[1] >> 3) & 0x03);
        const chan_mode: u2 = @truncate((frame[3] >> 6) & 0x03);
        const is_mpeg1 = (version_bits == 3);
        const is_mono = (chan_mode == 3);
        const side_len: usize = if (is_mpeg1) (if (is_mono) 17 else 32) else (if (is_mono) 9 else 17);
        const has_crc = (frame[1] & 1) == 0;
        const expected_off = 4 + @as(usize, if (has_crc) 2 else 0) + side_len;

        var tag_off: ?usize = null;
        if (expected_off + 8 <= frame.len and
            (std.mem.eql(u8, frame[expected_off .. expected_off + 4], "Xing") or
                std.mem.eql(u8, frame[expected_off .. expected_off + 4], "Info")))
        {
            tag_off = expected_off;
        } else if (std.mem.indexOf(u8, frame, "Xing")) |idx| {
            tag_off = idx;
        } else if (std.mem.indexOf(u8, frame, "Info")) |idx| {
            tag_off = idx;
        }
        const off = tag_off orelse return error.NotFound;
        if (off + 8 > frame.len) return error.EndOfStream;

        const is_info = std.mem.eql(u8, frame[off .. off + 4], "Info");
        const flags = bs.readU32Be(frame, off + 4) catch return error.EndOfStream;
        var pos = off + 8;

        var hdr = XingHeader{
            .is_info_cbr = is_info,
            .flags = flags,
        };
        if ((flags & 0x01) != 0) {
            hdr.frames = bs.readU32Be(frame, pos) catch return error.EndOfStream;
            pos += 4;
        }
        if ((flags & 0x02) != 0) {
            hdr.bytes = bs.readU32Be(frame, pos) catch return error.EndOfStream;
            pos += 4;
        }
        if ((flags & 0x04) != 0) {
            if (pos + 100 > frame.len) return error.EndOfStream;
            hdr.toc = frame[pos..][0..100].*;
            pos += 100;
        }
        if ((flags & 0x08) != 0) {
            hdr.quality = bs.readU32Be(frame, pos) catch return error.EndOfStream;
            pos += 4;
        }

        // Optional LAME / Lavc gapless extension (36 bytes starting with "LAME" / "Lavc" / "Lavf").
        if (pos + 24 <= frame.len) {
            const sig = frame[pos .. pos + 4];
            if (std.mem.eql(u8, sig, "LAME") or std.mem.eql(u8, sig, "Lavc") or std.mem.eql(u8, sig, "Lavf")) {
                hdr.has_lame_tag = true;
                // Bytes +21..+23 hold 12-bit encoder delay + 12-bit encoder padding.
                const b0: u16 = frame[pos + 21];
                const b1: u16 = frame[pos + 22];
                const b2: u16 = frame[pos + 23];
                hdr.encoder_delay = (b0 << 4) | (b1 >> 4);
                hdr.encoder_padding = ((b1 & 0x0F) << 8) | b2;
            }
        }
        return hdr;
    }

    /// Interpolate byte offset inside audio stream for fraction `permille` in [0, 1000].
    pub fn seekOffsetPermille(self: XingHeader, permille_in: u32, fallback_audio_bytes: usize) usize {
        const total_bytes: u64 = if (self.bytes) |b| b else fallback_audio_bytes;
        const permille = @min(permille_in, 1000);
        if (permille == 0) return 0;
        if (permille >= 1000) return @intCast(total_bytes);

        if (self.toc) |toc| {
            // percent in [0, 100) with fractional tenth.
            const idx: usize = @intCast(permille / 10);
            const frac: u64 = permille % 10; // 0..9 (tenths)
            const fa: u64 = toc[@min(idx, 99)];
            const fb: u64 = if (idx + 1 < 100) toc[idx + 1] else 256;
            // Interpolated table value in 1/2560th of total_bytes:
            const interp_num: u64 = if (fb >= fa)
                fa * 10 + (fb - fa) * frac
            else
                (fa * 10) -| ((fa - fb) * frac);
            const pos = (@as(u128, total_bytes) * @as(u128, interp_num)) / 2560;
            return @intCast(@min(pos, std.math.maxInt(usize)));
        }
        const pos = (@as(u128, total_bytes) * @as(u128, permille)) / 1000;
        return @intCast(@min(pos, std.math.maxInt(usize)));
    }
};

/// Parsed Fraunhofer VBRI VBR header & zero-copy TOC slice.
pub const VbriHeader = struct {
    version: u16,
    delay: u16,
    quality: u16,
    total_bytes: u32,
    total_frames: u32,
    toc_entries: u16,
    toc_scale: u16,
    entry_bytes: u16,
    frames_per_entry: u16,
    toc_data: []const u8,

    pub fn parseFromFrame(frame: []const u8) Error!VbriHeader {
        // VBRI always sits 32 bytes after the 4-byte MPEG header (offset 36).
        const off: usize = 36;
        if (frame.len < off + 26) return error.EndOfStream;
        if (!std.mem.eql(u8, frame[off .. off + 4], "VBRI")) return error.NotFound;

        const version = bs.readU16Be(frame, off + 4) catch return error.EndOfStream;
        const delay = bs.readU16Be(frame, off + 6) catch return error.EndOfStream;
        const quality = bs.readU16Be(frame, off + 8) catch return error.EndOfStream;
        const total_bytes = bs.readU32Be(frame, off + 10) catch return error.EndOfStream;
        const total_frames = bs.readU32Be(frame, off + 14) catch return error.EndOfStream;
        const toc_entries = bs.readU16Be(frame, off + 18) catch return error.EndOfStream;
        const toc_scale = bs.readU16Be(frame, off + 20) catch return error.EndOfStream;
        const entry_bytes = bs.readU16Be(frame, off + 22) catch return error.EndOfStream;
        const frames_per_entry = bs.readU16Be(frame, off + 24) catch return error.EndOfStream;

        if (entry_bytes == 0 or entry_bytes > 4) return error.InvalidHeader;
        const toc_len = @as(usize, toc_entries) * @as(usize, entry_bytes);
        if (off + 26 + toc_len > frame.len) return error.EndOfStream;

        return .{
            .version = version,
            .delay = delay,
            .quality = quality,
            .total_bytes = total_bytes,
            .total_frames = total_frames,
            .toc_entries = toc_entries,
            .toc_scale = toc_scale,
            .entry_bytes = entry_bytes,
            .frames_per_entry = frames_per_entry,
            .toc_data = frame[off + 26 .. off + 26 + toc_len],
        };
    }

    pub fn seekOffsetForFrame(self: VbriHeader, target_frame: u32) usize {
        if (self.frames_per_entry == 0 or self.toc_entries == 0) return 0;
        const target_entry = @min(target_frame / self.frames_per_entry, self.toc_entries);
        var byte_off: u64 = 0;
        var i: usize = 0;
        while (i < target_entry) : (i += 1) {
            const base = i * self.entry_bytes;
            var val: u64 = 0;
            for (0..self.entry_bytes) |b| {
                val = (val << 8) | self.toc_data[base + b];
            }
            byte_off +|= val *| @as(u64, self.toc_scale);
        }
        return @intCast(@min(byte_off, self.total_bytes));
    }
};

/// Unified VBR/CBR seek calculator combining Xing, VBRI, and CBR fallback.
pub const SeekIndex = union(enum) {
    xing: XingHeader,
    vbri: VbriHeader,
    cbr: struct {
        frame_bytes: u32,
        samples_per_frame: u16,
        sample_rate_hz: u32,
        total_audio_bytes: usize,
    },

    pub fn seekToSample(self: SeekIndex, audio_start_offset: usize, target_sample: u64, samples_per_frame: u16) usize {
        switch (self) {
            .xing => |x| {
                const total_frames: u64 = x.frames orelse 0;
                const total_samples = total_frames * samples_per_frame;
                if (total_samples == 0) return audio_start_offset;
                const permille_u128 = (@as(u128, target_sample) * 1000) / @as(u128, total_samples);
                const permille: u32 = @intCast(@min(permille_u128, 1000));
                return audio_start_offset +| x.seekOffsetPermille(permille, x.bytes orelse 0);
            },
            .vbri => |v| {
                const target_frame: u32 = @intCast(@min(target_sample / @max(samples_per_frame, 1), v.total_frames));
                return audio_start_offset +| v.seekOffsetForFrame(target_frame);
            },
            .cbr => |c| {
                if (c.samples_per_frame == 0 or c.frame_bytes == 0) return audio_start_offset;
                const frame_idx = target_sample / c.samples_per_frame;
                const rel = @min(frame_idx *| @as(u64, c.frame_bytes), @as(u64, c.total_audio_bytes));
                return audio_start_offset +| @as(usize, @intCast(rel));
            },
        }
    }
};

test "ID3v1.1 footer parsing extracts fields and track number" {
    var buf: [128]u8 = @splat(0);
    @memcpy(buf[0..3], "TAG");
    @memcpy(buf[3..13], "Test Title");
    @memcpy(buf[33..44], "Test Artist");
    @memcpy(buf[63..73], "Test Album");
    @memcpy(buf[93..97], "2026");
    @memcpy(buf[97..102], "Hello");
    buf[125] = 0;
    buf[126] = 7;
    buf[127] = 17; // Rock

    const tag = try Id3v1Tag.parse(&buf);
    try std.testing.expectEqualStrings("Test Title", tag.title);
    try std.testing.expectEqualStrings("Test Artist", tag.artist);
    try std.testing.expectEqualStrings("2026", tag.year);
    try std.testing.expectEqual(@as(?u8, 7), tag.track);
    try std.testing.expectEqual(@as(u8, 17), tag.genre);
}

test "ID3v2.3 & ID3v2.4 parsing decodes UTF-16/UTF-8 text and APIC JPEG cover art" {
    var tag_buf: [256]u8 = @splat(0);
    // ID3v2.4 header
    @memcpy(tag_buf[0..3], "ID3");
    tag_buf[3] = 4; // v2.4
    tag_buf[4] = 0;
    tag_buf[5] = 0;

    var pos: usize = 10;
    // TIT2 frame (UTF-8 encoding = 3): "RA8 Audio"
    @memcpy(tag_buf[pos .. pos + 4], "TIT2");
    const tit2_payload = "\x03RA8 Audio";
    tag_buf[pos + 4] = 0;
    tag_buf[pos + 5] = 0;
    tag_buf[pos + 6] = 0;
    tag_buf[pos + 7] = @intCast(tit2_payload.len);
    pos += 10;
    @memcpy(tag_buf[pos .. pos + tit2_payload.len], tit2_payload);
    pos += tit2_payload.len;

    // TPE1 frame (UTF-16LE BOM encoding = 1): "Hi"
    @memcpy(tag_buf[pos .. pos + 4], "TPE1");
    const tpe1_payload = [_]u8{ 0x01, 0xFF, 0xFE, 'H', 0, 'i', 0 };
    tag_buf[pos + 7] = @intCast(tpe1_payload.len);
    pos += 10;
    @memcpy(tag_buf[pos .. pos + tpe1_payload.len], &tpe1_payload);
    pos += tpe1_payload.len;

    // APIC frame with embedded JPEG magic
    @memcpy(tag_buf[pos .. pos + 4], "APIC");
    const apic_payload = "\x00image/jpeg\x00\x03Cover\x00\xFF\xD8\xFF\xE0JPEGDATA";
    tag_buf[pos + 7] = @intCast(apic_payload.len);
    pos += 10;
    @memcpy(tag_buf[pos .. pos + apic_payload.len], apic_payload);
    pos += apic_payload.len;

    const body_len = pos - 10;
    tag_buf[6] = 0;
    tag_buf[7] = 0;
    tag_buf[8] = @intCast((body_len >> 7) & 0x7F);
    tag_buf[9] = @intCast(body_len & 0x7F);

    const parsed = try Id3v2Tag.parse(tag_buf[0..pos]);
    try std.testing.expectEqual(@as(u8, 4), parsed.version_major);
    var it = parsed.iterator();
    var utf8: [64]u8 = undefined;

    const f1 = it.next().?;
    try std.testing.expect(f1.isId("TIT2"));
    try std.testing.expectEqualStrings("RA8 Audio", try decodeTextFrame(f1.payload, &utf8));

    const f2 = it.next().?;
    try std.testing.expect(f2.isId("TPE1"));
    try std.testing.expectEqualStrings("Hi", try decodeTextFrame(f2.payload, &utf8));

    const f3 = it.next().?;
    try std.testing.expect(f3.isId("APIC"));
    const art = try parseApicFrame(f3.payload);
    try std.testing.expectEqualStrings("image/jpeg", art.mime);
    try std.testing.expectEqual(@as(u8, 3), art.picture_type);
    try std.testing.expectEqual(ImageFormat.jpeg, art.image_format);
    try std.testing.expectEqual(@as(usize, 12), art.image_data.len);
}

test "Xing/LAME and VBRI VBR headers parse gapless delay/padding and seek TOC" {
    // Xing + LAME frame (MPEG-1 stereo -> side info 32 -> offset 36)
    var xframe: [256]u8 = @splat(0);
    xframe[0] = 0xFF;
    xframe[1] = 0xFB; // MPEG-1 Layer III, no CRC
    xframe[2] = 0x90;
    xframe[3] = 0x00; // Stereo
    @memcpy(xframe[36..40], "Xing");
    std.mem.writeInt(u32, xframe[40..44], 0x0F, .big); // frames|bytes|toc|quality
    std.mem.writeInt(u32, xframe[44..48], 1000, .big); // 1000 frames
    std.mem.writeInt(u32, xframe[48..52], 400_000, .big); // 400 KB
    for (0..100) |i| xframe[52 + i] = @intCast((i * 256) / 100);
    std.mem.writeInt(u32, xframe[152..156], 85, .big);
    @memcpy(xframe[156..165], "LAME3.100");
    // Encode delay = 576 (0x240), padding = 1152 (0x480) -> bytes: 0x24, 0x04, 0x80
    xframe[156 + 21] = 0x24;
    xframe[156 + 22] = 0x04;
    xframe[156 + 23] = 0x80;

    const xing = try XingHeader.parseFromFrame(&xframe);
    try std.testing.expectEqual(@as(?u32, 1000), xing.frames);
    try std.testing.expectEqual(@as(?u32, 400_000), xing.bytes);
    try std.testing.expect(xing.has_lame_tag);
    try std.testing.expectEqual(@as(u16, 576), xing.encoder_delay);
    try std.testing.expectEqual(@as(u16, 1152), xing.encoder_padding);
    const mid = xing.seekOffsetPermille(500, 400_000);
    try std.testing.expect(mid >= 195_000 and mid <= 205_000);

    // VBRI frame
    var vframe: [128]u8 = @splat(0);
    @memcpy(vframe[36..40], "VBRI");
    std.mem.writeInt(u16, vframe[40..42], 1, .big);
    std.mem.writeInt(u32, vframe[46..50], 100_000, .big); // bytes
    std.mem.writeInt(u32, vframe[50..54], 200, .big); // frames
    std.mem.writeInt(u16, vframe[54..56], 4, .big); // 4 entries
    std.mem.writeInt(u16, vframe[56..58], 1, .big); // scale 1
    std.mem.writeInt(u16, vframe[58..60], 2, .big); // 2 bytes/entry
    std.mem.writeInt(u16, vframe[60..62], 50, .big); // 50 frames/entry
    std.mem.writeInt(u16, vframe[62..64], 25_000, .big);
    std.mem.writeInt(u16, vframe[64..66], 25_000, .big);
    std.mem.writeInt(u16, vframe[66..68], 25_000, .big);
    std.mem.writeInt(u16, vframe[68..70], 25_000, .big);

    const vbri = try VbriHeader.parseFromFrame(&vframe);
    try std.testing.expectEqual(@as(usize, 50_000), vbri.seekOffsetForFrame(100));
}

test "adversarial: SeekIndex handles max u64 target_sample without overflow" {
    const idx_xing = SeekIndex{ .xing = .{
        .is_info_cbr = false,
        .flags = 3,
        .frames = 1000,
        .bytes = 100_000,
        .toc = null,
        .quality = null,
    } };
    const off_x = idx_xing.seekToSample(128, std.math.maxInt(u64), 1152);
    try std.testing.expect(off_x >= 128);

    const idx_cbr = SeekIndex{ .cbr = .{
        .frame_bytes = 417,
        .samples_per_frame = 1152,
        .sample_rate_hz = 44100,
        .total_audio_bytes = 50_000,
    } };
    const off_c = idx_cbr.seekToSample(128, std.math.maxInt(u64), 1152);
    try std.testing.expectEqual(@as(usize, 50_128), off_c);
}

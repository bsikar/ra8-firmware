//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap ID3v1/v1.1 and ID3v2.2/v2.3/v2.4 frame parser, text encoding
//! decoders (Latin-1, UTF-16 BOM, UTF-16BE, UTF-8), unsynchronisation, and
//! ID3v1 genre table supporting `metadata.zig` (`RA8FW-1696`).

const std = @import("std");
const metadata = @import("metadata.zig");
const ParseError = metadata.ParseError;
const FixedStr = metadata.FixedStr;
const TrackMeta = metadata.TrackMeta;

/// Parses trailing 128-byte ID3v1/ID3v1.1 metadata block.
pub fn parseId3v1(data: []const u8, out: *TrackMeta) ParseError!void {
    if (data.len < 128) return error.Truncated;
    const tag = data[data.len - 128 ..];
    if (!std.mem.eql(u8, tag[0..3], "TAG")) return error.UnsupportedFormat;
    out.reset();
    out.source_format = .id3v1;
    decodeLatin1(tag[3..33], &out.title);
    decodeLatin1(tag[33..63], &out.artist);
    decodeLatin1(tag[63..93], &out.album);
    out.year = metadata.parseYearPrefix(tag[93..97]);
    if (tag[125] == 0 and tag[126] != 0) {
        decodeLatin1(tag[97..125], &out.comment);
        out.track_number = tag[126];
    } else {
        decodeLatin1(tag[97..127], &out.comment);
    }
    if (id3v1GenreName(tag[127])) |g| {
        out.genre.set(g);
    }
}

/// Parses ID3v2.2, ID3v2.3, or ID3v2.4 header and frames.
pub fn parseId3v2(data: []const u8, out: *TrackMeta) ParseError!void {
    if (data.len < 10) return error.Truncated;
    if (!std.mem.eql(u8, data[0..3], "ID3")) return error.UnsupportedFormat;
    const ver_major = data[3];
    if (ver_major < 2 or ver_major > 4) return error.UnsupportedFormat;
    const flags = data[5];
    const tag_size = try readSynchsafe32(data[6..10]);
    if (10 + tag_size > data.len) return error.Truncated;

    out.reset();
    out.source_format = switch (ver_major) {
        2 => .id3v2_2,
        3 => .id3v2_3,
        4 => .id3v2_4,
        else => unreachable,
    };

    const header_unsync = (flags & 0x80) != 0;
    const has_ext_header = (flags & 0x40) != 0;
    var pos: usize = 10;
    const end: usize = 10 + tag_size;

    if (has_ext_header and ver_major >= 3) {
        if (end - pos < 4) return error.Truncated;
        const ext_size_u64: u64 = if (ver_major == 4)
            try readSynchsafe32(data[pos .. pos + 4])
        else
            @as(u64, std.mem.readInt(u32, data[pos .. pos + 4][0..4], .big)) + 4;
        if (ext_size_u64 < 4 or ext_size_u64 > end - pos) return error.MalformedHeader;
        pos += @intCast(ext_size_u64);
    }

    while (pos < end) {
        if (data[pos] == 0) break; // Padding reached.
        if (ver_major == 2) {
            if (pos + 6 > end) break;
            const fid = data[pos .. pos + 3];
            const fsize: usize = (@as(usize, data[pos + 3]) << 16) |
                (@as(usize, data[pos + 4]) << 8) |
                @as(usize, data[pos + 5]);
            pos += 6;
            if (fsize == 0 or fsize > end - pos) break;
            handleId3v22Frame(fid, data[pos .. pos + fsize], pos, out);
            pos += fsize;
        } else {
            if (pos + 10 > end) break;
            const fid = data[pos .. pos + 4];
            if (!isValidFrameId(fid)) break;
            const fsize: usize = if (ver_major == 4)
                readSynchsafe32(data[pos + 4 .. pos + 8]) catch break
            else
                std.mem.readInt(u32, data[pos + 4 .. pos + 8][0..4], .big);
            const fflags_lo = data[pos + 9];
            pos += 10;
            if (fsize == 0 or fsize > end - pos) break;

            var payload = data[pos .. pos + fsize];
            var payload_abs_offset = pos;
            const frame_unsync = header_unsync or (ver_major == 4 and (fflags_lo & 0x02) != 0);
            const has_dli = ver_major == 4 and (fflags_lo & 0x01) != 0;
            if (has_dli) {
                if (payload.len < 4) {
                    pos += fsize;
                    continue;
                }
                payload = payload[4..];
                payload_abs_offset += 4;
            }
            handleId3v234Frame(fid, payload, payload_abs_offset, frame_unsync, out);
            pos += fsize;
        }
    }
}

pub fn id3v2TotalSize(data: []const u8) ParseError!usize {
    if (data.len < 10) return error.Truncated;
    const sz = try readSynchsafe32(data[6..10]);
    const footer: usize = if ((data[5] & 0x10) != 0) 10 else 0;
    return 10 + sz + footer;
}

pub fn decodeLatin1(raw: []const u8, out: anytype) void {
    out.clear();
    const nul = std.mem.indexOfScalar(u8, raw, 0) orelse raw.len;
    const trimmed = std.mem.trim(u8, raw[0..nul], " \t\r\n");
    var utf8_buf: [4]u8 = undefined;
    for (trimmed) |b| {
        if (b < 0x80) {
            out.appendByte(b);
        } else {
            const n = std.unicode.utf8Encode(@as(u21, b), &utf8_buf) catch continue;
            out.appendSlice(utf8_buf[0..n]);
        }
    }
}

pub fn decodeUtf16(raw: []const u8, endian: std.builtin.Endian, out: anytype) void {
    out.clear();
    var i: usize = 0;
    var utf8_buf: [4]u8 = undefined;
    while (i + 1 < raw.len) {
        const unit = std.mem.readInt(u16, raw[i .. i + 2][0..2], endian);
        i += 2;
        if (unit == 0) break;
        var cp: u21 = unit;
        if (unit >= 0xD800 and unit <= 0xDBFF and i + 1 < raw.len) {
            const lo = std.mem.readInt(u16, raw[i .. i + 2][0..2], endian);
            if (lo >= 0xDC00 and lo <= 0xDFFF) {
                i += 2;
                cp = 0x10000 + ((@as(u21, unit - 0xD800) << 10) | @as(u21, lo - 0xDC00));
            }
        }
        const n = std.unicode.utf8Encode(cp, &utf8_buf) catch continue;
        out.appendSlice(utf8_buf[0..n]);
    }
    while (out.len > 0 and (out.buf[out.len - 1] == ' ' or out.buf[out.len - 1] == '\r' or out.buf[out.len - 1] == '\n')) {
        out.len -= 1;
    }
}

pub fn normalizeGenre(raw: []const u8, out: *FixedStr(64)) void {
    const s = std.mem.trim(u8, raw, " \t\r\n");
    if (s.len == 0) return;
    if (s[0] == '(') {
        if (std.mem.indexOfScalar(u8, s, ')')) |close| {
            const inner = s[1..close];
            if (inner.len > 0 and std.ascii.isDigit(inner[0])) {
                const idx = metadata.parseU16(inner);
                if (idx <= 255) {
                    if (id3v1GenreName(@intCast(idx))) |name| {
                        out.set(name);
                        return;
                    }
                }
            }
        }
    } else if (std.ascii.isDigit(s[0])) {
        var all_digits = true;
        for (s) |c| {
            if (!std.ascii.isDigit(c)) {
                all_digits = false;
                break;
            }
        }
        if (all_digits) {
            const idx = metadata.parseU16(s);
            if (idx <= 255) {
                if (id3v1GenreName(@intCast(idx))) |name| {
                    out.set(name);
                    return;
                }
            }
        }
    }
    out.set(s);
}

pub fn id3v1GenreName(idx: u8) ?[]const u8 {
    return switch (idx) {
        0 => "Blues",
        1 => "Classic Rock",
        2 => "Country",
        3 => "Dance",
        4 => "Disco",
        5 => "Funk",
        6 => "Grunge",
        7 => "Hip-Hop",
        8 => "Jazz",
        9 => "Metal",
        10 => "New Age",
        11 => "Oldies",
        12 => "Other",
        13 => "Pop",
        14 => "R&B",
        15 => "Rap",
        16 => "Reggae",
        17 => "Rock",
        18 => "Techno",
        19 => "Industrial",
        20 => "Alternative",
        21 => "Ska",
        22 => "Death Metal",
        23 => "Pranks",
        24 => "Soundtrack",
        25 => "Euro-Techno",
        26 => "Ambient",
        27 => "Trip-Hop",
        28 => "Vocal",
        29 => "Jazz+Funk",
        30 => "Fusion",
        31 => "Trance",
        32 => "Classical",
        33 => "Instrumental",
        34 => "Acid",
        35 => "House",
        36 => "Game",
        37 => "Sound Clip",
        38 => "Gospel",
        39 => "Noise",
        40 => "AlternRock",
        41 => "Bass",
        42 => "Soul",
        43 => "Punk",
        44 => "Space",
        45 => "Meditative",
        46 => "Instrumental Pop",
        47 => "Instrumental Rock",
        48 => "Ethnic",
        49 => "Gothic",
        50 => "Darkwave",
        51 => "Techno-Industrial",
        52 => "Electronic",
        53 => "Pop-Folk",
        54 => "Eurodance",
        55 => "Dream",
        56 => "Southern Rock",
        57 => "Comedy",
        58 => "Cult",
        59 => "Gangsta",
        60 => "Top 40",
        61 => "Christian Rap",
        62 => "Pop/Funk",
        63 => "Jungle",
        64 => "Native American",
        65 => "Cabaret",
        66 => "New Wave",
        67 => "Psychedelic",
        68 => "Rave",
        69 => "Showtunes",
        70 => "Trailer",
        71 => "Lo-Fi",
        72 => "Tribal",
        73 => "Acid Punk",
        74 => "Acid Jazz",
        75 => "Polka",
        76 => "Retro",
        77 => "Musical",
        78 => "Rock & Roll",
        79 => "Hard Rock",
        else => null,
    };
}

// Internal helpers

fn readSynchsafe32(b: []const u8) ParseError!u32 {
    if (b.len < 4) return error.Truncated;
    if ((b[0] | b[1] | b[2] | b[3]) & 0x80 != 0) return error.InvalidSynchsafe;
    return (@as(u32, b[0]) << 21) |
        (@as(u32, b[1]) << 14) |
        (@as(u32, b[2]) << 7) |
        @as(u32, b[3]);
}

fn isValidFrameId(id: []const u8) bool {
    if (id.len != 4) return false;
    for (id) |c| {
        if (!((c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9'))) return false;
    }
    return true;
}

fn deunsyncCopy(src: []const u8, dst: []u8) usize {
    var i: usize = 0;
    var o: usize = 0;
    while (i < src.len and o < dst.len) {
        const b = src[i];
        dst[o] = b;
        o += 1;
        if (b == 0xFF and i + 1 < src.len and src[i + 1] == 0x00) {
            i += 2;
        } else {
            i += 1;
        }
    }
    return o;
}

fn handleId3v22Frame(fid: []const u8, payload: []const u8, abs_offset: usize, out: *TrackMeta) void {
    if (std.mem.eql(u8, fid, "TT2")) {
        decodeId3Text(payload, &out.title);
    } else if (std.mem.eql(u8, fid, "TP1")) {
        decodeId3Text(payload, &out.artist);
    } else if (std.mem.eql(u8, fid, "TP2")) {
        decodeId3Text(payload, &out.album_artist);
    } else if (std.mem.eql(u8, fid, "TAL")) {
        decodeId3Text(payload, &out.album);
    } else if (std.mem.eql(u8, fid, "TCO")) {
        var tmp: FixedStr(64) = .{};
        decodeId3Text(payload, &tmp);
        normalizeGenre(tmp.slice(), &out.genre);
    } else if (std.mem.eql(u8, fid, "TYE")) {
        var tmp: FixedStr(16) = .{};
        decodeId3Text(payload, &tmp);
        out.year = metadata.parseYearPrefix(tmp.slice());
    } else if (std.mem.eql(u8, fid, "TRK")) {
        var tmp: FixedStr(16) = .{};
        decodeId3Text(payload, &tmp);
        metadata.parsePair(tmp.slice(), &out.track_number, &out.track_total);
    } else if (std.mem.eql(u8, fid, "TPA")) {
        var tmp: FixedStr(16) = .{};
        decodeId3Text(payload, &tmp);
        metadata.parsePair(tmp.slice(), &out.disc_number, &out.disc_total);
    } else if (std.mem.eql(u8, fid, "TBP")) {
        var tmp: FixedStr(16) = .{};
        decodeId3Text(payload, &tmp);
        out.bpm = metadata.parseU16(tmp.slice());
    } else if (std.mem.eql(u8, fid, "PIC")) {
        parseId3v22Pic(payload, abs_offset, out);
    }
}

fn handleId3v234Frame(
    fid: []const u8,
    raw_payload: []const u8,
    abs_offset: usize,
    unsync: bool,
    out: *TrackMeta,
) void {
    if (std.mem.eql(u8, fid, "APIC")) {
        if (!unsync) parseId3Apic(raw_payload, abs_offset, out);
        return;
    }

    var scratch: [512]u8 = undefined;
    const payload = if (unsync) blk: {
        const n = deunsyncCopy(raw_payload, &scratch);
        break :blk scratch[0..n];
    } else raw_payload;

    if (std.mem.eql(u8, fid, "TIT2")) {
        decodeId3Text(payload, &out.title);
    } else if (std.mem.eql(u8, fid, "TPE1")) {
        decodeId3Text(payload, &out.artist);
    } else if (std.mem.eql(u8, fid, "TPE2")) {
        decodeId3Text(payload, &out.album_artist);
    } else if (std.mem.eql(u8, fid, "TALB")) {
        decodeId3Text(payload, &out.album);
    } else if (std.mem.eql(u8, fid, "TCON")) {
        var tmp: FixedStr(64) = .{};
        decodeId3Text(payload, &tmp);
        normalizeGenre(tmp.slice(), &out.genre);
    } else if (std.mem.eql(u8, fid, "TYER") or std.mem.eql(u8, fid, "TDRC")) {
        var tmp: FixedStr(32) = .{};
        decodeId3Text(payload, &tmp);
        const y = metadata.parseYearPrefix(tmp.slice());
        if (y != 0) out.year = y;
    } else if (std.mem.eql(u8, fid, "TRCK")) {
        var tmp: FixedStr(24) = .{};
        decodeId3Text(payload, &tmp);
        metadata.parsePair(tmp.slice(), &out.track_number, &out.track_total);
    } else if (std.mem.eql(u8, fid, "TPOS")) {
        var tmp: FixedStr(24) = .{};
        decodeId3Text(payload, &tmp);
        metadata.parsePair(tmp.slice(), &out.disc_number, &out.disc_total);
    } else if (std.mem.eql(u8, fid, "TBPM")) {
        var tmp: FixedStr(16) = .{};
        decodeId3Text(payload, &tmp);
        out.bpm = metadata.parseU16(tmp.slice());
    } else if (std.mem.eql(u8, fid, "TLEN")) {
        var tmp: FixedStr(24) = .{};
        decodeId3Text(payload, &tmp);
        out.duration_ms = metadata.parseU32(tmp.slice());
    } else if (std.mem.eql(u8, fid, "TCMP")) {
        var tmp: FixedStr(8) = .{};
        decodeId3Text(payload, &tmp);
        out.compilation = std.mem.eql(u8, tmp.slice(), "1");
    } else if (std.mem.eql(u8, fid, "COMM")) {
        parseId3Comm(payload, &out.comment);
    } else if (std.mem.eql(u8, fid, "TXXX")) {
        parseId3Txxx(payload, out);
    }
}

fn parseId3Comm(payload: []const u8, out: *FixedStr(128)) void {
    if (payload.len < 5) return;
    const enc = payload[0];
    const rest = payload[4..];
    const text_start = skipEncodedNul(enc, rest) orelse return;
    decodeEncodedBytes(enc, rest[text_start..], out);
}

fn parseId3Txxx(payload: []const u8, out: *TrackMeta) void {
    if (payload.len < 2) return;
    const enc = payload[0];
    const rest = payload[1..];
    const split = findEncodedNul(enc, rest) orelse return;
    var desc: FixedStr(64) = .{};
    var val: FixedStr(64) = .{};
    decodeEncodedBytes(enc, rest[0..split.end_of_str], &desc);
    decodeEncodedBytes(enc, rest[split.next_pos..], &val);
    metadata.applyVorbisTag(desc.slice(), val.slice(), out);
}

fn parseId3v22Pic(payload: []const u8, abs_offset: usize, out: *TrackMeta) void {
    if (payload.len < 6) return;
    const enc = payload[0];
    const img_fmt = payload[1..4];
    const pic_type = payload[4];
    const desc_and_data = payload[5..];
    const data_rel = skipEncodedNul(enc, desc_and_data) orelse return;
    const data_len = desc_and_data.len - data_rel;
    if (data_len == 0) return;

    const mime = if (std.ascii.eqlIgnoreCase(img_fmt, "JPG"))
        "image/jpeg"
    else if (std.ascii.eqlIgnoreCase(img_fmt, "PNG"))
        "image/png"
    else
        "application/octet-stream";

    const art_off = abs_offset + 5 + data_rel;
    if (art_off <= std.math.maxInt(u32) and data_len <= std.math.maxInt(u32)) {
        metadata.recordCoverArt(out, @intCast(art_off), @intCast(data_len), pic_type, mime);
    }
}

fn parseId3Apic(payload: []const u8, abs_offset: usize, out: *TrackMeta) void {
    if (payload.len < 4) return;
    const enc = payload[0];
    const mime_nul = std.mem.indexOfScalar(u8, payload[1..], 0) orelse return;
    const mime = payload[1 .. 1 + mime_nul];
    const pic_type_pos = 1 + mime_nul + 1;
    if (pic_type_pos + 1 >= payload.len) return;
    const pic_type = payload[pic_type_pos];
    const desc_and_data = payload[pic_type_pos + 1 ..];
    const data_rel = skipEncodedNul(enc, desc_and_data) orelse return;
    const data_len = desc_and_data.len - data_rel;
    if (data_len == 0) return;

    const art_off = abs_offset + pic_type_pos + 1 + data_rel;
    if (art_off <= std.math.maxInt(u32) and data_len <= std.math.maxInt(u32)) {
        metadata.recordCoverArt(
            out,
            @intCast(art_off),
            @intCast(data_len),
            pic_type,
            mime,
        );
    }
}

const NulSplit = struct {
    end_of_str: usize,
    next_pos: usize,
};

fn findEncodedNul(enc: u8, data: []const u8) ?NulSplit {
    if (enc == 1 or enc == 2) {
        var i: usize = 0;
        while (i + 1 < data.len) : (i += 2) {
            if (data[i] == 0 and data[i + 1] == 0) {
                return .{ .end_of_str = i, .next_pos = i + 2 };
            }
        }
        return null;
    }
    const idx = std.mem.indexOfScalar(u8, data, 0) orelse return null;
    return .{ .end_of_str = idx, .next_pos = idx + 1 };
}

fn skipEncodedNul(enc: u8, data: []const u8) ?usize {
    const split = findEncodedNul(enc, data) orelse return null;
    return split.next_pos;
}

fn decodeId3Text(payload: []const u8, out: anytype) void {
    if (payload.len < 2) return;
    decodeEncodedBytes(payload[0], payload[1..], out);
}

fn decodeEncodedBytes(enc: u8, raw: []const u8, out: anytype) void {
    switch (enc) {
        0 => decodeLatin1(raw, out),
        1 => decodeUtf16Bom(raw, out),
        2 => decodeUtf16(raw, .big, out),
        3 => {
            const nul = std.mem.indexOfScalar(u8, raw, 0) orelse raw.len;
            out.setTrimmed(raw[0..nul]);
        },
        else => {},
    }
}

fn decodeUtf16Bom(raw: []const u8, out: anytype) void {
    if (raw.len >= 2 and raw[0] == 0xFF and raw[1] == 0xFE) {
        decodeUtf16(raw[2..], .little, out);
    } else if (raw.len >= 2 and raw[0] == 0xFE and raw[1] == 0xFF) {
        decodeUtf16(raw[2..], .big, out);
    } else {
        decodeUtf16(raw, .big, out);
    }
}

const testing = std.testing;

test "ID3v1 genre table and UTF-16BE decoding" {
    try testing.expectEqualStrings("Jazz", id3v1GenreName(8).?);
    try testing.expectEqualStrings("Rock", id3v1GenreName(17).?);
    try testing.expectEqual(@as(?[]const u8, null), id3v1GenreName(250));

    var s: FixedStr(32) = .{};
    decodeUtf16(&.{ 0x00, 'H', 0x00, 'i', 0x00, 0x00 }, .big, &s);
    try testing.expectEqualStrings("Hi", s.slice());
}

test "adversarial: ID3v2.3 max u32 extended header size returns MalformedHeader without overflow" {
    var tag = [_]u8{
        'I', 'D', '3', 3, 0, 0x40, // v2.3 with extended header flag
        0x00, 0x00, 0x00, 0x10, // tag_size = 16
        0xFF, 0xFF, 0xFF, 0xFF, // ext_size = maxInt(u32); +4 would overflow u32!
        0,    0,    0,    0,
        0,    0,    0,    0,
        0,    0,    0,    0,
    };
    var meta: TrackMeta = .{};
    try testing.expectError(error.MalformedHeader, parseId3v2(&tag, &meta));
}

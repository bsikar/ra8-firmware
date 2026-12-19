//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 3533 Ogg page/packet demuxer with CRC-32 validation, binary-search
//! granule-position seeking, and RFC 7845 OpusHead / OpusTags parsers.
//! Pure freestanding zero-heap Zig.

const std = @import("std");
const bs = @import("bitstream.zig");
const fixed = @import("fixed.zig");

pub const flag_continued: u8 = 0x01;
pub const flag_bos: u8 = 0x02;
pub const flag_eos: u8 = 0x04;
pub const granule_unknown: u64 = 0xFFFF_FFFF_FFFF_FFFF;

pub const Error = error{
    EndOfStream,
    InvalidCapture,
    UnsupportedVersion,
    BadChecksum,
    PacketTooLarge,
    InvalidOpusHead,
    InvalidOpusTags,
    BufferTooSmall,
    SeekFailed,
};

pub const OggPage = struct {
    version: u8,
    header_type: u8,
    granule_pos: u64,
    serial_number: u32,
    page_seq: u32,
    checksum: u32,
    segment_table: []const u8,
    payload: []const u8,
    file_offset: usize,
    total_len: usize,

    pub fn isContinued(self: OggPage) bool {
        return (self.header_type & flag_continued) != 0;
    }

    pub fn isBos(self: OggPage) bool {
        return (self.header_type & flag_bos) != 0;
    }

    pub fn isEos(self: OggPage) bool {
        return (self.header_type & flag_eos) != 0;
    }
};

/// Compute the RFC 3533 CRC-32 for a complete Ogg page slice.
pub fn computePageCrc(page_bytes: []const u8) u32 {
    if (page_bytes.len < 27) return 0;
    const zeros = [_]u8{ 0, 0, 0, 0 };
    var crc = bs.crc32OggUpdate(0, page_bytes[0..22]);
    crc = bs.crc32OggUpdate(crc, &zeros);
    crc = bs.crc32OggUpdate(crc, page_bytes[26..]);
    return crc;
}

/// Parse and CRC-verify a single Ogg page starting exactly at `offset`.
pub fn parsePage(data: []const u8, offset: usize) Error!OggPage {
    if (offset > data.len or data.len - offset < 27) return error.EndOfStream;
    const s = data[offset..];
    if (!std.mem.eql(u8, s[0..4], "OggS")) return error.InvalidCapture;
    if (s[4] != 0) return error.UnsupportedVersion;

    const header_type = s[5];
    const granule_pos = bs.readU64Le(s, 6) catch return error.EndOfStream;
    const serial_number = bs.readU32Le(s, 14) catch return error.EndOfStream;
    const page_seq = bs.readU32Le(s, 18) catch return error.EndOfStream;
    const checksum = bs.readU32Le(s, 22) catch return error.EndOfStream;
    const num_segments: usize = s[26];

    const header_len = 27 + num_segments;
    if (s.len < header_len) return error.EndOfStream;
    const seg_table = s[27..header_len];

    var payload_len: usize = 0;
    for (seg_table) |seg| payload_len += seg;

    const total_len = header_len + payload_len;
    if (s.len < total_len) return error.EndOfStream;

    const computed = computePageCrc(s[0..total_len]);
    if (computed != checksum) return error.BadChecksum;

    return .{
        .version = 0,
        .header_type = header_type,
        .granule_pos = granule_pos,
        .serial_number = serial_number,
        .page_seq = page_seq,
        .checksum = checksum,
        .segment_table = seg_table,
        .payload = s[header_len..total_len],
        .file_offset = offset,
        .total_len = total_len,
    };
}

/// Scan forward from `start_offset` to find the next valid CRC-verified Ogg page.
pub fn findNextPage(data: []const u8, start_offset: usize) ?OggPage {
    if (start_offset >= data.len or data.len - start_offset < 27) return null;
    var pos = start_offset;
    while (pos + 27 <= data.len) {
        if (std.mem.indexOfPos(u8, data, pos, "OggS")) |hit| {
            if (parsePage(data, hit)) |page| {
                return page;
            } else |_| {
                pos = hit + 1;
            }
        } else {
            return null;
        }
    }
    return null;
}

/// Scan backwards from EOF to discover the final valid granule position.
pub fn findLastGranule(data: []const u8, serial_filter: ?u32) ?u64 {
    const window: usize = @min(data.len, 65536 + 282);
    const start = data.len - window;
    var pos = start;
    var last: ?u64 = null;
    while (findNextPage(data, pos)) |page| {
        const matches = if (serial_filter) |sf| page.serial_number == sf else true;
        if (matches and page.granule_pos != granule_unknown) {
            last = page.granule_pos;
        }
        pos = page.file_offset + page.total_len;
    }
    return last;
}

pub const OggPacket = struct {
    data: []const u8,
    granule_pos: u64,
    page_offset: usize,
    serial_number: u32,
    bos: bool,
    eos: bool,
};

/// Zero-heap Ogg packet demuxer reassembling laced packets across pages.
pub const OggDemuxer = struct {
    data: []const u8,
    serial_filter: ?u32 = null,
    page_cursor: usize = 0,
    cur_page: ?OggPage = null,
    seg_idx: usize = 0,
    payload_pos: usize = 0,
    skip_continued_prefix: bool = false,

    pub fn init(data: []const u8) OggDemuxer {
        return .{ .data = data };
    }

    pub fn initWithSerial(data: []const u8, serial: u32) OggDemuxer {
        return .{ .data = data, .serial_filter = serial };
    }

    pub fn resetToOffset(self: *OggDemuxer, offset: usize, skip_continued: bool) void {
        self.page_cursor = offset;
        self.cur_page = null;
        self.seg_idx = 0;
        self.payload_pos = 0;
        self.skip_continued_prefix = skip_continued;
    }

    fn loadNextMatchingPage(self: *OggDemuxer) ?OggPage {
        while (findNextPage(self.data, self.page_cursor)) |page| {
            self.page_cursor = page.file_offset + page.total_len;
            if (self.serial_filter) |sf| {
                if (page.serial_number != sf) continue;
            }
            self.cur_page = page;
            self.seg_idx = 0;
            self.payload_pos = 0;
            return page;
        }
        self.cur_page = null;
        return null;
    }

    /// Reassemble the next complete logical packet into `out_buf`.
    /// Returns `null` at end-of-stream.
    pub fn nextPacket(self: *OggDemuxer, out_buf: []u8) Error!?OggPacket {
        var out_len: usize = 0;
        var started = false;
        var pkt_bos = false;
        var pkt_page_offset: usize = 0;
        var pkt_serial: u32 = 0;

        while (true) {
            if (self.cur_page == null or self.seg_idx >= self.cur_page.?.segment_table.len) {
                const page = self.loadNextMatchingPage() orelse return null;
                if (self.skip_continued_prefix and page.isContinued()) {
                    while (self.seg_idx < page.segment_table.len) {
                        const seg_len = page.segment_table[self.seg_idx];
                        self.seg_idx += 1;
                        self.payload_pos += seg_len;
                        if (seg_len < 255) break;
                    }
                    self.skip_continued_prefix = false;
                    if (self.seg_idx >= page.segment_table.len) continue;
                } else {
                    self.skip_continued_prefix = false;
                }
                if (started and !page.isContinued()) {
                    out_len = 0;
                    started = false;
                }
            }

            const page = self.cur_page.?;
            if (self.seg_idx >= page.segment_table.len) continue;

            if (!started) {
                started = true;
                pkt_bos = page.isBos() and self.seg_idx == 0;
                pkt_page_offset = page.file_offset;
                pkt_serial = page.serial_number;
            }

            while (self.seg_idx < page.segment_table.len) {
                const seg_len: usize = page.segment_table[self.seg_idx];
                self.seg_idx += 1;
                if (self.payload_pos + seg_len > page.payload.len) return error.EndOfStream;
                if (out_len + seg_len > out_buf.len) return error.PacketTooLarge;
                @memcpy(out_buf[out_len .. out_len + seg_len], page.payload[self.payload_pos .. self.payload_pos + seg_len]);
                out_len += seg_len;
                self.payload_pos += seg_len;

                if (seg_len < 255) {
                    const is_last_in_page = self.seg_idx == page.segment_table.len;
                    return .{
                        .data = out_buf[0..out_len],
                        .granule_pos = if (is_last_in_page) page.granule_pos else granule_unknown,
                        .page_offset = pkt_page_offset,
                        .serial_number = pkt_serial,
                        .bos = pkt_bos,
                        .eos = is_last_in_page and page.isEos(),
                    };
                }
            }
        }
    }

    /// Binary-search Ogg pages by granule position and reposition demuxer to
    /// the last page whose granule position is <= `target_granule`.
    pub fn seekGranule(self: *OggDemuxer, target_granule: u64, data_start_offset: usize) Error!u64 {
        if (data_start_offset >= self.data.len) return error.SeekFailed;

        var lo: usize = data_start_offset;
        var hi: usize = self.data.len;
        var best_offset: usize = data_start_offset;
        var best_granule: u64 = 0;
        var found_any = false;

        if (self.findMatchingPageFrom(data_start_offset)) |first_page| {
            best_offset = first_page.file_offset;
            if (first_page.granule_pos != granule_unknown) {
                best_granule = first_page.granule_pos;
                found_any = true;
                if (target_granule <= first_page.granule_pos) {
                    self.resetToOffset(first_page.file_offset, first_page.isContinued());
                    return first_page.granule_pos;
                }
            }
        } else {
            return error.SeekFailed;
        }

        var iter: usize = 0;
        while (hi > lo + 64 and iter < 48) : (iter += 1) {
            const mid = lo + (hi - lo) / 2;
            const page = self.findMatchingPageFrom(mid) orelse {
                hi = mid;
                continue;
            };
            if (page.file_offset >= hi) {
                hi = mid;
                continue;
            }
            if (page.granule_pos == granule_unknown) {
                lo = page.file_offset + page.total_len;
                continue;
            }
            if (page.granule_pos <= target_granule) {
                best_offset = page.file_offset;
                best_granule = page.granule_pos;
                found_any = true;
                lo = page.file_offset + page.total_len;
            } else {
                hi = page.file_offset;
            }
        }

        var scan = best_offset;
        while (self.findMatchingPageFrom(scan)) |page| {
            if (page.granule_pos != granule_unknown and page.granule_pos <= target_granule) {
                best_offset = page.file_offset;
                best_granule = page.granule_pos;
                found_any = true;
                scan = page.file_offset + page.total_len;
            } else if (page.granule_pos == granule_unknown) {
                scan = page.file_offset + page.total_len;
            } else {
                break;
            }
        }

        if (!found_any) return error.SeekFailed;
        const target_page = parsePage(self.data, best_offset) catch return error.SeekFailed;
        self.resetToOffset(best_offset, target_page.isContinued());
        return best_granule;
    }

    fn findMatchingPageFrom(self: OggDemuxer, start: usize) ?OggPage {
        var pos = start;
        while (findNextPage(self.data, pos)) |page| {
            if (self.serial_filter) |sf| {
                if (page.serial_number != sf) {
                    pos = page.file_offset + page.total_len;
                    continue;
                }
            }
            return page;
        }
        return null;
    }
};

/// RFC 7845 Section 5.1 OpusHead identification header.
pub const OpusHead = struct {
    version: u8,
    channels: u8,
    pre_skip: u16,
    input_sample_rate: u32,
    output_gain_q8_db: i16,
    channel_mapping_family: u8,
    stream_count: u8,
    coupled_count: u8,
    channel_mapping: [255]u8,

    pub fn parse(packet: []const u8) Error!OpusHead {
        if (packet.len < 19) return error.InvalidOpusHead;
        if (!std.mem.eql(u8, packet[0..8], "OpusHead")) return error.InvalidOpusHead;
        const version = packet[8];
        if ((version & 0xF0) != 0) return error.InvalidOpusHead;
        const channels = packet[9];
        if (channels == 0) return error.InvalidOpusHead;
        const pre_skip = bs.readU16Le(packet, 10) catch return error.InvalidOpusHead;
        const input_rate = bs.readU32Le(packet, 12) catch return error.InvalidOpusHead;
        const output_gain = bs.readI16Le(packet, 16) catch return error.InvalidOpusHead;
        const family = packet[18];

        var head = OpusHead{
            .version = version,
            .channels = channels,
            .pre_skip = pre_skip,
            .input_sample_rate = input_rate,
            .output_gain_q8_db = output_gain,
            .channel_mapping_family = family,
            .stream_count = 1,
            .coupled_count = if (channels == 2) 1 else 0,
            .channel_mapping = @splat(255),
        };

        if (family == 0) {
            if (channels > 2) return error.InvalidOpusHead;
            head.channel_mapping[0] = 0;
            if (channels == 2) head.channel_mapping[1] = 1;
        } else {
            if (packet.len < 21 + @as(usize, channels)) return error.InvalidOpusHead;
            const stream_count = packet[19];
            const coupled_count = packet[20];
            if (stream_count == 0 or coupled_count > stream_count) return error.InvalidOpusHead;
            const max_idx: u16 = @as(u16, stream_count) + @as(u16, coupled_count);
            for (0..channels) |i| {
                const m = packet[21 + i];
                if (m != 255 and m >= max_idx) return error.InvalidOpusHead;
                head.channel_mapping[i] = m;
            }
            head.stream_count = stream_count;
            head.coupled_count = coupled_count;
        }
        return head;
    }

    pub fn outputGainLinearQ16(self: OpusHead) u32 {
        if (self.output_gain_q8_db == 0) return 65536;
        const g: i64 = self.output_gain_q8_db;
        const exp_q8: i32 = @intCast(@divTrunc(g * 10885, 65536));
        return fixed.exp2Q16(exp_q8);
    }
};

pub const TagComment = struct {
    key: []const u8,
    value: []const u8,
    raw: []const u8,
};

/// RFC 7845 Section 5.2 OpusTags zero-copy comment header.
pub const OpusTags = struct {
    vendor: []const u8,
    comment_count: u32,
    comments_blob: []const u8,

    pub fn parse(packet: []const u8) Error!OpusTags {
        if (packet.len < 16) return error.InvalidOpusTags;
        if (!std.mem.eql(u8, packet[0..8], "OpusTags")) return error.InvalidOpusTags;
        const vendor_len = bs.readU32Le(packet, 8) catch return error.InvalidOpusTags;
        if (packet.len - 12 < vendor_len) return error.InvalidOpusTags;
        const vendor = packet[12 .. 12 + vendor_len];
        const list_off = 12 + vendor_len;
        if (packet.len - list_off < 4) return error.InvalidOpusTags;
        const count = bs.readU32Le(packet, list_off) catch return error.InvalidOpusTags;
        const blob = packet[list_off + 4 ..];

        var pos: usize = 0;
        var i: u32 = 0;
        while (i < count) : (i += 1) {
            if (blob.len - pos < 4) return error.InvalidOpusTags;
            const clen = bs.readU32Le(blob, pos) catch return error.InvalidOpusTags;
            pos += 4;
            if (blob.len - pos < clen) return error.InvalidOpusTags;
            pos += clen;
        }

        return .{
            .vendor = vendor,
            .comment_count = count,
            .comments_blob = blob[0..pos],
        };
    }

    pub const Iterator = struct {
        blob: []const u8,
        pos: usize = 0,
        remaining: u32,

        pub fn next(self: *Iterator) ?TagComment {
            if (self.remaining == 0 or self.blob.len - self.pos < 4) return null;
            const clen = bs.readU32Le(self.blob, self.pos) catch return null;
            self.pos += 4;
            if (self.blob.len - self.pos < clen) return null;
            const raw = self.blob[self.pos .. self.pos + clen];
            self.pos += clen;
            self.remaining -= 1;
            if (std.mem.indexOfScalar(u8, raw, '=')) |eq| {
                return .{ .key = raw[0..eq], .value = raw[eq + 1 ..], .raw = raw };
            }
            return .{ .key = raw, .value = "", .raw = raw };
        }
    };

    pub fn iterator(self: OpusTags) Iterator {
        return .{ .blob = self.comments_blob, .remaining = self.comment_count };
    }

    pub fn findTag(self: OpusTags, key: []const u8) ?[]const u8 {
        var it = self.iterator();
        while (it.next()) |c| {
            if (std.ascii.eqlIgnoreCase(c.key, key)) return c.value;
        }
        return null;
    }
};

/// Build a single RFC 3533 Ogg page containing one or more complete packets.
pub fn writeOggPage(
    out: []u8,
    header_type: u8,
    granule_pos: u64,
    serial_number: u32,
    page_seq: u32,
    packets: []const []const u8,
) Error!usize {
    var seg_count: usize = 0;
    var payload_len: usize = 0;
    for (packets) |pkt| {
        seg_count += (pkt.len / 255) + 1;
        payload_len += pkt.len;
    }
    if (seg_count > 255) return error.PacketTooLarge;
    const total = 27 + seg_count + payload_len;
    if (out.len < total) return error.BufferTooSmall;

    @memcpy(out[0..4], "OggS");
    out[4] = 0;
    out[5] = header_type;
    std.mem.writeInt(u64, out[6..14], granule_pos, .little);
    std.mem.writeInt(u32, out[14..18], serial_number, .little);
    std.mem.writeInt(u32, out[18..22], page_seq, .little);
    std.mem.writeInt(u32, out[22..26], 0, .little);
    out[26] = @intCast(seg_count);

    var seg_i: usize = 0;
    var pay_off: usize = 27 + seg_count;
    for (packets) |pkt| {
        var rem = pkt.len;
        while (rem >= 255) {
            out[27 + seg_i] = 255;
            seg_i += 1;
            rem -= 255;
        }
        out[27 + seg_i] = @intCast(rem);
        seg_i += 1;
        @memcpy(out[pay_off .. pay_off + pkt.len], pkt);
        pay_off += pkt.len;
    }

    const crc = computePageCrc(out[0..total]);
    std.mem.writeInt(u32, out[22..26], crc, .little);
    return total;
}

// --- tests ---

test "Ogg page framing, CRC rejection, multi-packet demux, and granule seek" {
    var stream: [2048]u8 = undefined;
    var off: usize = 0;

    var head_pkt: [19]u8 = undefined;
    @memcpy(head_pkt[0..8], "OpusHead");
    head_pkt[8] = 1;
    head_pkt[9] = 2;
    std.mem.writeInt(u16, head_pkt[10..12], 312, .little);
    std.mem.writeInt(u32, head_pkt[12..16], 48000, .little);
    std.mem.writeInt(i16, head_pkt[16..18], 0, .little);
    head_pkt[18] = 0;

    off += try writeOggPage(stream[off..], flag_bos, 0, 0x1122_3344, 0, &.{&head_pkt});

    var tags_pkt: [64]u8 = undefined;
    @memcpy(tags_pkt[0..8], "OpusTags");
    std.mem.writeInt(u32, tags_pkt[8..12], 4, .little);
    @memcpy(tags_pkt[12..16], "ra8!");
    std.mem.writeInt(u32, tags_pkt[16..20], 1, .little);
    std.mem.writeInt(u32, tags_pkt[20..24], 12, .little);
    @memcpy(tags_pkt[24..36], "TITLE=Test01");
    off += try writeOggPage(stream[off..], 0, 0, 0x1122_3344, 1, &.{tags_pkt[0..36]});

    const audio_start = off;
    const p1 = "pkt1_payload";
    const p2 = "pkt2_payload_longer";
    const p3 = "pkt3_final";
    off += try writeOggPage(stream[off..], 0, 960, 0x1122_3344, 2, &.{p1});
    off += try writeOggPage(stream[off..], 0, 1920, 0x1122_3344, 3, &.{p2});
    off += try writeOggPage(stream[off..], flag_eos, 2880, 0x1122_3344, 4, &.{p3});

    const slice = stream[0..off];
    try std.testing.expectEqual(@as(?u64, 2880), findLastGranule(slice, 0x1122_3344));

    var demux = OggDemuxer.init(slice);
    var pkt_buf: [256]u8 = undefined;
    const h = (try demux.nextPacket(&pkt_buf)).?;
    try std.testing.expect(h.bos);
    const parsed_head = try OpusHead.parse(h.data);
    try std.testing.expectEqual(@as(u8, 2), parsed_head.channels);
    try std.testing.expectEqual(@as(u16, 312), parsed_head.pre_skip);
    try std.testing.expectEqual(@as(u32, 65536), parsed_head.outputGainLinearQ16());

    const t = (try demux.nextPacket(&pkt_buf)).?;
    const parsed_tags = try OpusTags.parse(t.data);
    try std.testing.expectEqualStrings("ra8!", parsed_tags.vendor);
    try std.testing.expectEqualStrings("Test01", parsed_tags.findTag("title").?);

    const landed = try demux.seekGranule(2000, audio_start);
    try std.testing.expectEqual(@as(u64, 1920), landed);
    const s_pkt = (try demux.nextPacket(&pkt_buf)).?;
    try std.testing.expectEqualStrings(p2, s_pkt.data);

    var bad = stream;
    bad[10] ^= 0x01;
    try std.testing.expectError(error.BadChecksum, parsePage(bad[0..off], 0));
}

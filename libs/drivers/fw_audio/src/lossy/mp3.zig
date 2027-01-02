//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig zero-heap MP3 (MPEG-1 / MPEG-2 / MPEG-2.5 Layer III) decoder:
//! frame header sync & CRC-16 check, side information, bit reservoir,
//! scale-factor decoding, Huffman big_values + linbits + count1 decoding,
//! requantization, short-block reordering, M/S & intensity stereo, antialias
//! butterflies, 36-pt/12-pt hybrid IMDCT with overlap-add, and 32-band
//! polyphase synthesis filterbank.

const std = @import("std");
const bs = @import("bitstream.zig");
const fft = @import("fft.zig");
const fixed = @import("fixed.zig");
const tbl = @import("mp3_tables.zig");

pub const max_samples_per_frame: usize = 1152;
pub const max_channels: usize = 2;
pub const reservoir_size: usize = 4096;

pub const MpegVersion = enum(u2) {
    mpeg2_5 = 0,
    mpeg2 = 2,
    mpeg1 = 3,
};

pub const ChannelMode = enum(u2) {
    stereo = 0,
    joint_stereo = 1,
    dual_channel = 2,
    mono = 3,
};

pub const Error = error{
    EndOfStream,
    InvalidSync,
    UnsupportedLayer,
    InvalidHeader,
    BadCrc,
    OutputBufferTooSmall,
    ReservoirUnderflow,
};

/// Parsed 4-byte MPEG Layer III frame header.
pub const FrameHeader = struct {
    version: MpegVersion,
    has_crc: bool,
    bitrate_kbps: u16,
    sample_rate_hz: u32,
    sample_rate_idx: u4, // 0..8 index into sf_band_long/short
    padding: bool,
    channel_mode: ChannelMode,
    mode_ext: u2,
    frame_bytes: usize,
    samples_per_frame: u16,
    channels: u2,
    side_info_bytes: usize,
    granules: u2,

    pub fn isMsStereo(self: FrameHeader) bool {
        return self.channel_mode == .joint_stereo and (self.mode_ext & 0x02) != 0;
    }

    pub fn isIntensityStereo(self: FrameHeader) bool {
        return self.channel_mode == .joint_stereo and (self.mode_ext & 0x01) != 0;
    }

    pub fn parse(hdr: []const u8) Error!FrameHeader {
        if (hdr.len < 4) return error.EndOfStream;
        // 11-bit frame sync: 0xFF, top 3 bits of byte 1 == 0b111
        if (hdr[0] != 0xFF or (hdr[1] & 0xE0) != 0xE0) return error.InvalidSync;

        const ver_bits: u2 = @truncate((hdr[1] >> 3) & 0x03);
        if (ver_bits == 1) return error.InvalidHeader;
        const version: MpegVersion = @fromBackingInt(@intCast(ver_bits));

        const layer_bits: u2 = @truncate((hdr[1] >> 1) & 0x03);
        if (layer_bits != 1) return error.UnsupportedLayer; // 01 = Layer III

        const has_crc = (hdr[1] & 0x01) == 0;
        const br_idx: u4 = @truncate(hdr[2] >> 4);
        const sr_idx: u2 = @truncate((hdr[2] >> 2) & 0x03);
        if (br_idx == 0 or br_idx == 15 or sr_idx == 3) return error.InvalidHeader;

        const is_mpeg1 = (version == .mpeg1);
        const br = tbl.bitrate_kbps[if (is_mpeg1) 0 else 1][br_idx];
        const ver_row: usize = switch (version) {
            .mpeg1 => 0,
            .mpeg2 => 1,
            .mpeg2_5 => 2,
        };
        const sr = tbl.sample_rates[ver_row][sr_idx];
        const padding = ((hdr[2] >> 1) & 0x01) != 0;
        const ch_mode: ChannelMode = @fromBackingInt(@intCast(@as(u2, @truncate(hdr[3] >> 6))));
        const mode_ext: u2 = @truncate((hdr[3] >> 4) & 0x03);

        const channels: u2 = if (ch_mode == .mono) 1 else 2;
        const granules: u2 = if (is_mpeg1) 2 else 1;
        const samples_per_frame: u16 = if (is_mpeg1) 1152 else 576;
        const coeff: u32 = if (is_mpeg1) 144_000 else 72_000;
        const frame_bytes: usize = (@as(usize, coeff) * @as(usize, br)) / @as(usize, sr) + @as(usize, if (padding) 1 else 0);
        const side_info_bytes: usize = if (is_mpeg1)
            (if (channels == 1) 17 else 32)
        else
            (if (channels == 1) 9 else 17);

        if (frame_bytes < 4 + @as(usize, if (has_crc) 2 else 0) + side_info_bytes) {
            return error.InvalidHeader;
        }

        return .{
            .version = version,
            .has_crc = has_crc,
            .bitrate_kbps = br,
            .sample_rate_hz = sr,
            .sample_rate_idx = @intCast(ver_row * 3 + sr_idx),
            .padding = padding,
            .channel_mode = ch_mode,
            .mode_ext = mode_ext,
            .frame_bytes = frame_bytes,
            .samples_per_frame = samples_per_frame,
            .channels = channels,
            .side_info_bytes = side_info_bytes,
            .granules = granules,
        };
    }
};

/// Scan forward from `start` to locate the next valid Layer III frame sync.
pub fn findSync(data: []const u8, start: usize) ?struct { offset: usize, header: FrameHeader } {
    if (start >= data.len or data.len - start < 4) return null;
    var pos = start;
    while (pos + 4 <= data.len) : (pos += 1) {
        if (data[pos] != 0xFF) continue;
        if (FrameHeader.parse(data[pos..])) |hdr| {
            // If another frame fits after this one, prefer syncs that chain cleanly.
            if (pos + hdr.frame_bytes + 4 <= data.len) {
                if (FrameHeader.parse(data[pos + hdr.frame_bytes ..])) |_| {
                    return .{ .offset = pos, .header = hdr };
                } else |_| {
                    // Still accept single-frame buffers if no chained sync exists later.
                    if (pos == start) return .{ .offset = pos, .header = hdr };
                    continue;
                }
            }
            if (pos + hdr.frame_bytes <= data.len) {
                return .{ .offset = pos, .header = hdr };
            }
        } else |_| {}
    }
    return null;
}

const GranuleInfo = struct {
    part2_3_length: u12 = 0,
    big_values: u9 = 0,
    global_gain: u8 = 0,
    scalefac_compress: u9 = 0,
    window_switching: bool = false,
    block_type: u2 = 0,
    mixed_block: bool = false,
    table_select: [3]u5 = .{ 0, 0, 0 },
    subblock_gain: [3]u3 = .{ 0, 0, 0 },
    region0_count: u4 = 0,
    region1_count: u3 = 0,
    preflag: bool = false,
    scalefac_scale: u1 = 0,
    count1table_select: u1 = 0,
};

const SideInfo = struct {
    main_data_begin: u9 = 0,
    scfsi: [2][4]u1 = @splat(@splat(0)),
    gr: [2][2]GranuleInfo = @splat(@splat(.{})),
};

const ScaleFactors = struct {
    long: [23]u8 = @splat(0),
    short: [3][13]u8 = @splat(@splat(0)),
};

pub const DecodedFrame = struct {
    header: FrameHeader,
    samples_per_channel: usize,
    bytes_consumed: usize,
};

/// Zero-heap Zig MP3 (MPEG-1/2/2.5 Layer III) decoder state.
pub const Mp3Decoder = struct {
    reservoir: [reservoir_size]u8 = @splat(0),
    reservoir_len: usize = 0,
    prev_block: [max_channels][32][18]f32 = @splat(@splat(@splat(0.0))),
    synth_v: [max_channels][1024]f32 = @splat(@splat(0.0)),
    synth_v_off: [max_channels]usize = @splat(0),

    // Reusable per-frame scratch buffers inside struct (keeps stack minimal on Cortex-M85).
    is_vals: [max_channels][576]i32 = @splat(@splat(0)),
    xr: [max_channels][576]f32 = @splat(@splat(0.0)),
    hybrid_out: [max_channels][32][18]f32 = @splat(@splat(@splat(0.0))),
    sf: [max_channels]ScaleFactors = .{ .{}, .{} },

    pub fn init() Mp3Decoder {
        return .{};
    }

    pub fn initInPlace(self: *Mp3Decoder) void {
        @memset(&self.reservoir, 0);
        self.reservoir_len = 0;
        @memset(&self.prev_block, @splat(@splat(0.0)));
        @memset(&self.synth_v, @splat(0.0));
        @memset(&self.synth_v_off, 0);
        @memset(&self.is_vals, @splat(0));
        @memset(&self.xr, @splat(0.0));
        @memset(&self.hybrid_out, @splat(@splat(0.0)));
        for (&self.sf) |*s| {
            @memset(&s.long, 0);
            @memset(&s.short, @splat(0));
        }
    }

    pub fn reset(self: *Mp3Decoder) void {
        self.initInPlace();
    }

    /// Decode a single MP3 frame starting at `frame_data[0..]` into interleaved
    /// `pcm_out` (`i16`). Returns metadata + samples per channel decoded.
    pub fn decodeFrame(self: *Mp3Decoder, frame_data: []const u8, pcm_out: []i16) Error!DecodedFrame {
        const hdr = try FrameHeader.parse(frame_data);
        if (frame_data.len < hdr.frame_bytes) return error.EndOfStream;
        const ch: usize = hdr.channels;
        if (pcm_out.len < @as(usize, hdr.samples_per_frame) * ch) return error.OutputBufferTooSmall;

        var pos: usize = 4;
        if (hdr.has_crc) {
            if (hdr.frame_bytes - pos < 2) return error.EndOfStream;
            if (hdr.side_info_bytes > hdr.frame_bytes - (pos + 2)) return error.EndOfStream;
            const expected_crc = bs.readU16Be(frame_data, pos) catch return error.EndOfStream;
            var calc_crc: u16 = 0xFFFF;
            calc_crc = bs.crc16MpegUpdateBytes(calc_crc, frame_data[2..4]);
            calc_crc = bs.crc16MpegUpdateBytes(calc_crc, frame_data[6 .. 6 + hdr.side_info_bytes]);
            if (calc_crc != expected_crc) return error.BadCrc;
            pos += 2;
        }

        if (hdr.side_info_bytes > hdr.frame_bytes - pos) return error.EndOfStream;
        const side_slice = frame_data[pos .. pos + hdr.side_info_bytes];
        const side = try parseSideInfo(hdr, side_slice);
        pos += hdr.side_info_bytes;

        const main_chunk = frame_data[pos..hdr.frame_bytes];
        const main_start = self.appendReservoir(main_chunk, side.main_data_begin);

        var main_reader = bs.BitReader.init(self.reservoir[main_start..self.reservoir_len]);

        var out_sample_off: usize = 0;
        for (0..hdr.granules) |gr_idx| {
            for (0..ch) |c| {
                const gi = side.gr[gr_idx][c];
                const start_bit = main_reader.bitsRead();
                const end_bit = start_bit + gi.part2_3_length;

                if (hdr.version == .mpeg1) {
                    decodeScaleFactorsMpeg1(&main_reader, gi, &side.scfsi[c], gr_idx, &self.sf[c]);
                } else {
                    decodeScaleFactorsMpeg2(&main_reader, gi, &self.sf[c]);
                }

                decodeHuffman(&main_reader, hdr.sample_rate_idx, gi, end_bit, &self.is_vals[c]);
                // Advance to exact granule bit boundary even if Huffman stopped early.
                if (main_reader.bitsRead() < end_bit and end_bit <= main_reader.totalBits()) {
                    main_reader.bit_pos = end_bit;
                }

                requantizeAndReorder(hdr.sample_rate_idx, gi, &self.sf[c], &self.is_vals[c], &self.xr[c]);
            }

            if (ch == 2) {
                applyStereo(hdr, side.gr[gr_idx][0], &self.sf[1], &self.xr[0], &self.xr[1]);
            }

            for (0..ch) |c| {
                const gi = side.gr[gr_idx][c];
                applyAntialias(gi, &self.xr[c]);
                self.hybridImdct(c, gi, &self.xr[c]);
                // 18 subband samples x 32 polyphase outputs = 576 PCM samples per granule.
                for (0..18) |ss| {
                    var sb_in: [32]f32 = undefined;
                    for (0..32) |sb| sb_in[sb] = self.hybrid_out[c][sb][ss];
                    var pcm32: [32]f32 = undefined;
                    synthPolyphaseRing(&self.synth_v[c], &self.synth_v_off[c], &sb_in, &pcm32);
                    for (0..32) |j| {
                        const dst_idx = (out_sample_off + ss * 32 + j) * ch + c;
                        pcm_out[dst_idx] = fixed.f32ToS16(pcm32[j]);
                    }
                }
            }
            out_sample_off += 576;
        }

        return .{
            .header = hdr,
            .samples_per_channel = out_sample_off,
            .bytes_consumed = hdr.frame_bytes,
        };
    }

    fn appendReservoir(self: *Mp3Decoder, chunk: []const u8, main_data_begin: u9) usize {
        const keep = @min(self.reservoir_len, @as(usize, 512));
        if (keep > 0 and keep < self.reservoir_len) {
            std.mem.copyForwards(u8, self.reservoir[0..keep], self.reservoir[self.reservoir_len - keep .. self.reservoir_len]);
            self.reservoir_len = keep;
        }
        const avail_prev = self.reservoir_len;
        const copy_len = @min(chunk.len, reservoir_size - self.reservoir_len);
        @memcpy(self.reservoir[self.reservoir_len .. self.reservoir_len + copy_len], chunk[0..copy_len]);
        self.reservoir_len += copy_len;

        const back: usize = main_data_begin;
        if (back <= avail_prev) return avail_prev - back;
        return 0;
    }

    fn hybridImdct(self: *Mp3Decoder, c: usize, gi: GranuleInfo, xr: *const [576]f32) void {
        var raw_out: [36]f32 = undefined;
        for (0..32) |sb| {
            const is_short = gi.window_switching and gi.block_type == 2 and !(gi.mixed_block and sb < 2);
            const in_slice = xr[sb * 18 ..][0..18];
            if (is_short) {
                imdct12x3(in_slice, &raw_out);
            } else {
                const win_type: usize = if (gi.window_switching and !(gi.mixed_block and sb < 2)) gi.block_type else 0;
                imdct36(in_slice, win_type, &raw_out);
            }

            for (0..18) |i| {
                var val = raw_out[i] + self.prev_block[c][sb][i];
                if ((sb & 1) != 0 and (i & 1) != 0) val = -val; // odd-subband frequency inversion
                self.hybrid_out[c][sb][i] = val;
                self.prev_block[c][sb][i] = raw_out[18 + i];
            }
        }
    }
};

fn parseSideInfo(hdr: FrameHeader, side_bytes: []const u8) Error!SideInfo {
    var br = bs.BitReader.init(side_bytes);
    var si = SideInfo{};
    const ch: usize = hdr.channels;

    if (hdr.version == .mpeg1) {
        si.main_data_begin = br.readBits(u9, 9) catch return error.EndOfStream;
        br.skipBits(if (ch == 1) 5 else 3) catch return error.EndOfStream;
        for (0..ch) |c| {
            for (0..4) |band| {
                si.scfsi[c][band] = br.readBit() catch return error.EndOfStream;
            }
        }
        for (0..2) |g| {
            for (0..ch) |c| {
                var gi = &si.gr[g][c];
                gi.part2_3_length = br.readBits(u12, 12) catch return error.EndOfStream;
                gi.big_values = br.readBits(u9, 9) catch return error.EndOfStream;
                gi.global_gain = br.readBits(u8, 8) catch return error.EndOfStream;
                gi.scalefac_compress = br.readBits(u4, 4) catch return error.EndOfStream;
                gi.window_switching = (br.readBit() catch return error.EndOfStream) != 0;
                if (gi.window_switching) {
                    gi.block_type = br.readBits(u2, 2) catch return error.EndOfStream;
                    gi.mixed_block = (br.readBit() catch return error.EndOfStream) != 0;
                    gi.table_select[0] = br.readBits(u5, 5) catch return error.EndOfStream;
                    gi.table_select[1] = br.readBits(u5, 5) catch return error.EndOfStream;
                    gi.subblock_gain[0] = br.readBits(u3, 3) catch return error.EndOfStream;
                    gi.subblock_gain[1] = br.readBits(u3, 3) catch return error.EndOfStream;
                    gi.subblock_gain[2] = br.readBits(u3, 3) catch return error.EndOfStream;
                    gi.region0_count = if (gi.block_type == 2 and !gi.mixed_block) 8 else 7;
                    gi.region1_count = 7;
                } else {
                    gi.table_select[0] = br.readBits(u5, 5) catch return error.EndOfStream;
                    gi.table_select[1] = br.readBits(u5, 5) catch return error.EndOfStream;
                    gi.table_select[2] = br.readBits(u5, 5) catch return error.EndOfStream;
                    gi.region0_count = br.readBits(u4, 4) catch return error.EndOfStream;
                    gi.region1_count = br.readBits(u3, 3) catch return error.EndOfStream;
                }
                gi.preflag = (br.readBit() catch return error.EndOfStream) != 0;
                gi.scalefac_scale = br.readBit() catch return error.EndOfStream;
                gi.count1table_select = br.readBit() catch return error.EndOfStream;
            }
        }
    } else {
        si.main_data_begin = br.readBits(u8, 8) catch return error.EndOfStream;
        br.skipBits(if (ch == 1) 1 else 2) catch return error.EndOfStream;
        for (0..ch) |c| {
            var gi = &si.gr[0][c];
            gi.part2_3_length = br.readBits(u12, 12) catch return error.EndOfStream;
            gi.big_values = br.readBits(u9, 9) catch return error.EndOfStream;
            gi.global_gain = br.readBits(u8, 8) catch return error.EndOfStream;
            gi.scalefac_compress = br.readBits(u9, 9) catch return error.EndOfStream;
            gi.window_switching = (br.readBit() catch return error.EndOfStream) != 0;
            if (gi.window_switching) {
                gi.block_type = br.readBits(u2, 2) catch return error.EndOfStream;
                gi.mixed_block = (br.readBit() catch return error.EndOfStream) != 0;
                gi.table_select[0] = br.readBits(u5, 5) catch return error.EndOfStream;
                gi.table_select[1] = br.readBits(u5, 5) catch return error.EndOfStream;
                gi.subblock_gain[0] = br.readBits(u3, 3) catch return error.EndOfStream;
                gi.subblock_gain[1] = br.readBits(u3, 3) catch return error.EndOfStream;
                gi.subblock_gain[2] = br.readBits(u3, 3) catch return error.EndOfStream;
                gi.region0_count = if (gi.block_type == 2 and !gi.mixed_block) 8 else 7;
                gi.region1_count = 7;
            } else {
                gi.table_select[0] = br.readBits(u5, 5) catch return error.EndOfStream;
                gi.table_select[1] = br.readBits(u5, 5) catch return error.EndOfStream;
                gi.table_select[2] = br.readBits(u5, 5) catch return error.EndOfStream;
                gi.region0_count = br.readBits(u4, 4) catch return error.EndOfStream;
                gi.region1_count = br.readBits(u3, 3) catch return error.EndOfStream;
            }
            gi.scalefac_scale = br.readBit() catch return error.EndOfStream;
            gi.count1table_select = br.readBit() catch return error.EndOfStream;
        }
    }
    return si;
}

fn decodeScaleFactorsMpeg1(br: *bs.BitReader, gi: GranuleInfo, scfsi: *const [4]u1, gr_idx: usize, sf: *ScaleFactors) void {
    const s1: u6 = tbl.slen1_tab[gi.scalefac_compress & 0x0F];
    const s2: u6 = tbl.slen2_tab[gi.scalefac_compress & 0x0F];

    if (gi.window_switching and gi.block_type == 2) {
        if (gi.mixed_block) {
            for (0..8) |sfb| sf.long[sfb] = @intCast(br.readBitsU32(s1) catch 0);
            for (3..6) |sfb| {
                for (0..3) |w| sf.short[w][sfb] = @intCast(br.readBitsU32(s1) catch 0);
            }
            for (6..12) |sfb| {
                for (0..3) |w| sf.short[w][sfb] = @intCast(br.readBitsU32(s2) catch 0);
            }
        } else {
            for (0..6) |sfb| {
                for (0..3) |w| sf.short[w][sfb] = @intCast(br.readBitsU32(s1) catch 0);
            }
            for (6..12) |sfb| {
                for (0..3) |w| sf.short[w][sfb] = @intCast(br.readBitsU32(s2) catch 0);
            }
        }
        for (0..3) |w| sf.short[w][12] = 0;
    } else {
        if (gr_idx == 0 or scfsi[0] == 0) {
            for (0..6) |sfb| sf.long[sfb] = @intCast(br.readBitsU32(s1) catch 0);
        }
        if (gr_idx == 0 or scfsi[1] == 0) {
            for (6..11) |sfb| sf.long[sfb] = @intCast(br.readBitsU32(s1) catch 0);
        }
        if (gr_idx == 0 or scfsi[2] == 0) {
            for (11..16) |sfb| sf.long[sfb] = @intCast(br.readBitsU32(s2) catch 0);
        }
        if (gr_idx == 0 or scfsi[3] == 0) {
            for (16..21) |sfb| sf.long[sfb] = @intCast(br.readBitsU32(s2) catch 0);
        }
        sf.long[21] = 0;
    }
}

fn decodeScaleFactorsMpeg2(br: *bs.BitReader, gi: GranuleInfo, sf: *ScaleFactors) void {
    // Simplified MPEG-2 LSF scale factor partitions (safe bounded read).
    const sfc = gi.scalefac_compress;
    const slen = [4]u6{
        @intCast((sfc >> 6) & 3),
        @intCast((sfc >> 4) & 3),
        @intCast((sfc >> 2) & 3),
        @intCast(sfc & 3),
    };
    const counts = [4]usize{ 6, 5, 5, 5 };
    var idx: usize = 0;
    for (0..4) |p| {
        for (0..counts[p]) |_| {
            if (idx < 21) sf.long[idx] = @intCast(br.readBitsU32(slen[p]) catch 0);
            idx += 1;
        }
    }
}

fn decodeHuffmanPair(br: *bs.BitReader, table_idx: u5, max_bits_end: usize) struct { x: i32, y: i32 } {
    const info = tbl.getHuffTable(table_idx);
    if (info.entries.len == 0 or br.bitsRead() >= max_bits_end) return .{ .x = 0, .y = 0 };

    const peek = br.peekBitsZeroPad(16);
    var matched: ?tbl.HuffEntry = null;
    for (info.entries) |e| {
        const shift: u4 = @intCast(16 - @as(u5, e.len));
        if ((peek >> shift) == e.code) {
            matched = e;
            break;
        }
    }
    const entry = matched orelse {
        _ = br.skipBits(1) catch {};
        return .{ .x = 0, .y = 0 };
    };
    br.skipBits(entry.len) catch return .{ .x = 0, .y = 0 };

    var x: i32 = entry.x;
    var y: i32 = entry.y;
    if (x == 15 and info.linbits > 0) {
        x += @intCast(br.readBitsU32(info.linbits) catch 0);
    }
    if (x != 0 and (br.readBit() catch 0) != 0) x = -x;
    if (y == 15 and info.linbits > 0) {
        y += @intCast(br.readBitsU32(info.linbits) catch 0);
    }
    if (y != 0 and (br.readBit() catch 0) != 0) y = -y;
    return .{ .x = x, .y = y };
}

fn decodeHuffman(br: *bs.BitReader, sr_idx: u4, gi: GranuleInfo, end_bit: usize, is_out: *[576]i32) void {
    @memset(is_out, 0);
    const big_end = @min(@as(usize, gi.big_values) * 2, 576);

    var r1_start: usize = 0;
    var r2_start: usize = 0;
    if (gi.window_switching and gi.block_type == 2) {
        r1_start = 36;
        r2_start = 576;
    } else {
        const sfb = tbl.sf_band_long[sr_idx];
        const r0_idx = @min(@as(usize, gi.region0_count) + 1, 22);
        const r1_idx = @min(r0_idx + @as(usize, gi.region1_count) + 1, 22);
        r1_start = sfb[r0_idx];
        r2_start = sfb[r1_idx];
    }

    var i: usize = 0;
    while (i + 1 < big_end and br.bitsRead() < end_bit) : (i += 2) {
        const t_idx = if (i < r1_start)
            gi.table_select[0]
        else if (i < r2_start)
            gi.table_select[1]
        else
            gi.table_select[2];
        const pair = decodeHuffmanPair(br, t_idx, end_bit);
        is_out[i] = pair.x;
        is_out[i + 1] = pair.y;
    }

    // Count1 quadruples region.
    while (i + 3 < 576 and br.bitsRead() < end_bit) : (i += 4) {
        var vwxy: u4 = 0;
        if (gi.count1table_select == 1) {
            const raw: u4 = @intCast(br.readBitsU32(4) catch break);
            vwxy = ~raw;
        } else {
            const peek = br.peekBitsZeroPad(8);
            var found = false;
            for (tbl.count1_table_a) |e| {
                const shift: u3 = @intCast(8 - @as(u4, e.len));
                if ((peek >> shift) == e.code) {
                    br.skipBits(e.len) catch break;
                    vwxy = e.vwxy;
                    found = true;
                    break;
                }
            }
            if (!found) break;
        }
        inline for (0..4) |k| {
            const bit: u1 = @truncate(vwxy >> @intCast(3 - k));
            if (bit != 0) {
                const sign = br.readBit() catch 0;
                is_out[i + k] = if (sign != 0) -1 else 1;
            }
        }
    }
}

fn requantizeAndReorder(sr_idx: u4, gi: GranuleInfo, sf: *const ScaleFactors, is_vals: *const [576]i32, xr_out: *[576]f32) void {
    const base_exp: i32 = @as(i32, gi.global_gain) - 210;
    const sf_mult: i32 = if (gi.scalefac_scale != 0) 4 else 2; // in quarter-steps: 0.5 -> 2, 1.0 -> 4
    const sfb_long = tbl.sf_band_long[sr_idx];
    const sfb_short = tbl.sf_band_short[sr_idx];

    if (gi.window_switching and gi.block_type == 2) {
        @memset(xr_out, 0.0);
        var start_sfb: usize = 0;
        if (gi.mixed_block) {
            for (0..8) |sfb| {
                const pre: i32 = if (gi.preflag) tbl.pretab[sfb] else 0;
                const gain = fixed.exp2QuarterF32(base_exp - sf_mult * (@as(i32, sf.long[sfb]) + pre));
                for (sfb_long[sfb]..sfb_long[sfb + 1]) |i| {
                    xr_out[i] = requantSample(is_vals[i], gain);
                }
            }
            start_sfb = 3;
        }
        for (start_sfb..13) |sfb| {
            const w_start: usize = sfb_short[sfb];
            const w_len: usize = sfb_short[sfb + 1] - w_start;
            for (0..3) |win| {
                const sf_v: i32 = if (sfb < 12) sf.short[win][sfb] else 0;
                const q_exp = base_exp - 8 * @as(i32, gi.subblock_gain[win]) - sf_mult * sf_v;
                const gain = fixed.exp2QuarterF32(q_exp);
                for (0..w_len) |j| {
                    const src_i = w_start * 3 + win * w_len + j;
                    const dst_i = (w_start + j) * 3 + win;
                    if (src_i < 576 and dst_i < 576) {
                        xr_out[dst_i] = requantSample(is_vals[src_i], gain);
                    }
                }
            }
        }
    } else {
        for (0..22) |sfb| {
            const pre: i32 = if (gi.preflag) tbl.pretab[sfb] else 0;
            const sf_v: i32 = if (sfb < 21) sf.long[sfb] else 0;
            const gain = fixed.exp2QuarterF32(base_exp - sf_mult * (sf_v + pre));
            for (sfb_long[sfb]..sfb_long[sfb + 1]) |i| {
                xr_out[i] = requantSample(is_vals[i], gain);
            }
        }
    }
}

inline fn requantSample(v: i32, gain: f32) f32 {
    if (v == 0) return 0.0;
    const mag = fixed.pow43F32(@abs(v)) * gain;
    return if (v < 0) -mag else mag;
}

fn applyStereo(hdr: FrameHeader, gi: GranuleInfo, sf_r: *const ScaleFactors, xr_l: *[576]f32, xr_r: *[576]f32) void {
    const ms = hdr.isMsStereo();
    const is_st = hdr.isIntensityStereo();
    if (!ms and !is_st) return;

    const inv_sqrt2: f32 = 0.7071067811865475;
    if (ms) {
        for (0..576) |i| {
            const m = xr_l[i];
            const s = xr_r[i];
            xr_l[i] = (m + s) * inv_sqrt2;
            xr_r[i] = (m - s) * inv_sqrt2;
        }
    }
    if (is_st and !(gi.window_switching and gi.block_type == 2)) {
        const sfb_long = tbl.sf_band_long[hdr.sample_rate_idx];
        for (0..21) |sfb| {
            const is_pos = sf_r.long[sfb];
            if (is_pos >= 7) continue;
            // Apply intensity stereo on zero-coded right-channel upper bands.
            var right_zero = true;
            for (sfb_long[sfb]..sfb_long[sfb + 1]) |i| {
                if (xr_r[i] != 0.0) {
                    right_zero = false;
                    break;
                }
            }
            if (!right_zero) continue;
            const ratio = tbl.is_ratio_mpeg1[is_pos];
            const kl = ratio / (1.0 + ratio);
            const kr = 1.0 / (1.0 + ratio);
            for (sfb_long[sfb]..sfb_long[sfb + 1]) |i| {
                const v = xr_l[i];
                xr_l[i] = v * kl;
                xr_r[i] = v * kr;
            }
        }
    }
}

fn applyAntialias(gi: GranuleInfo, xr: *[576]f32) void {
    const max_sb: usize = if (gi.window_switching and gi.block_type == 2)
        (if (gi.mixed_block) 1 else 0)
    else
        31;
    for (0..max_sb) |sb| {
        const base = (sb + 1) * 18;
        for (0..8) |i| {
            const idx_lo = base - 1 - i;
            const idx_hi = base + i;
            const a = xr[idx_lo];
            const b = xr[idx_hi];
            xr[idx_lo] = a * tbl.aa_cs[i] - b * tbl.aa_ca[i];
            xr[idx_hi] = b * tbl.aa_cs[i] + a * tbl.aa_ca[i];
        }
    }
}

/// 36-point IMDCT with Layer III windowing (block_type 0, 1, or 3).
/// Exploits IMDCT half-mirror symmetry (`raw[17 - i] = -raw[i]`,
/// `raw[35 - i] = raw[18 + i]`) and skips silent subbands, cutting f32 MACs in half.
pub fn imdct36(in18: *const [18]f32, block_type: usize, out36: *[36]f32) void {
    var nonzero = false;
    for (in18) |v| {
        if (v != 0.0) {
            nonzero = true;
            break;
        }
    }
    if (!nonzero) {
        @memset(out36, 0.0);
        return;
    }

    const win = tbl.imdct_win36[if (block_type < 4) block_type else 0];
    const scale: f32 = 2.0 / 18.0;
    for (0..9) |i| {
        var sum_lo: f32 = 0.0;
        var sum_hi: f32 = 0.0;
        const cos_lo = tbl.imdct36_cos[i];
        const cos_hi = tbl.imdct36_cos[18 + i];
        for (0..18) |k| {
            const v = in18[k];
            sum_lo += v * cos_lo[k];
            sum_hi += v * cos_hi[k];
        }
        const s_lo = sum_lo * scale;
        const s_hi = sum_hi * scale;
        out36[i] = s_lo * win[i];
        out36[17 - i] = -s_lo * win[17 - i];
        out36[18 + i] = s_hi * win[18 + i];
        out36[35 - i] = s_hi * win[35 - i];
    }
}

/// 3x 12-point short-block IMDCT with Layer III short windowing & internal overlap.
pub fn imdct12x3(in18: *const [18]f32, out36: *[36]f32) void {
    @memset(out36, 0.0);
    for (0..3) |w| {
        const dst_off = 6 + w * 6;
        for (0..12) |i| {
            var sum: f32 = 0.0;
            for (0..6) |k| {
                sum += in18[k * 3 + w] * tbl.imdct12_cos[i][k];
            }
            out36[dst_off + i] += sum * tbl.imdct_win12[i] * (2.0 / 6.0);
        }
    }
}

/// Ring-buffered ISO/IEC 11172-3 Figure A.2 32-subband polyphase synthesis filterbank.
/// Eliminates the 3.84 KiB per-call FIFO `copyBackwards` and 2 KiB `u[512]` stack array.
pub fn synthPolyphaseRing(v: *[1024]f32, v_offset: *usize, sb_in: *const [32]f32, pcm_out: *[32]f32) void {
    const off: usize = (v_offset.* -% 64) & 1023;
    v_offset.* = off;

    fft.mp3PolyphaseMatrix64(sb_in, v[off..][0..64]);

    @memset(pcm_out, 0.0);
    for (0..8) |i| {
        const base0 = (off + i * 128) & 1023;
        const base1 = (off + i * 128 + 96) & 1023;
        const v0 = v[base0..][0..32];
        const v1 = v[base1..][0..32];
        const d0 = tbl.synth_window_d[i * 64 ..][0..32];
        const d1 = tbl.synth_window_d[i * 64 + 32 ..][0..32];
        for (0..32) |j| {
            pcm_out[j] += v0[j] * d0[j] + v1[j] * d1[j];
        }
    }
}

/// ISO/IEC 11172-3 Figure A.2 32-subband polyphase synthesis filterbank.
pub fn synthPolyphase(v: *[1024]f32, sb_in: *const [32]f32, pcm_out: *[32]f32) void {
    // Shift FIFO right by 64 samples (preserves external non-ring caller contract).
    std.mem.copyBackwards(f32, v[64..1024], v[0..960]);

    fft.mp3PolyphaseMatrix64(sb_in, v[0..64]);

    @memset(pcm_out, 0.0);
    for (0..8) |i| {
        const v0 = v[i * 128 ..][0..32];
        const v1 = v[i * 128 + 96 ..][0..32];
        const d0 = tbl.synth_window_d[i * 64 ..][0..32];
        const d1 = tbl.synth_window_d[i * 64 + 32 ..][0..32];
        for (0..32) |j| {
            pcm_out[j] += v0[j] * d0[j] + v1[j] * d1[j];
        }
    }
}

/// Matching 32-band PQMF analysis filterbank (for deterministic SNR round-trip tests).
pub fn analyzePolyphase(x: *[512]f32, pcm32: *const [32]f32, sb_out: *[32]f32) void {
    std.mem.copyBackwards(f32, x[32..512], x[0..480]);
    for (0..32) |i| x[31 - i] = pcm32[i];

    var y: [64]f32 = @splat(0.0);
    for (0..64) |i| {
        var sum: f32 = 0.0;
        for (0..8) |j| {
            const idx = i + 64 * j;
            // ISO/IEC 11172-3 relation: D[idx] = 32 * C[idx] (both carry (-1)^(idx/64)).
            sum += x[idx] * (tbl.synth_window_d[idx] / 32.0);
        }
        y[i] = sum;
    }
    for (0..32) |k| {
        var sum: f32 = 0.0;
        for (0..64) |i| {
            // N[m][k] = cos((16 + m)*(2k+1)*pi/64).
            // We need M[k][i] = cos((i - 16)*(2k+1)*pi/64).
            // For i >= 32: 16 + (i - 32) = i - 16 -> +N[i - 32][k].
            // For i < 32: 16 + (i + 32) = i + 48 = (i - 16) + 64 -> -N[i + 32][k].
            const ang_cos = if (i >= 32) tbl.synth_matrix_n[i - 32][k] else -tbl.synth_matrix_n[i + 32][k];
            sum += y[i] * ang_cos;
        }
        sb_out[k] = sum;
    }
}

test "MP3 FrameHeader parses MPEG-1 and MPEG-2 Layer III sync headers accurately" {
    // MPEG-1 Layer III, no CRC, 128 kbps (idx 9), 44100 Hz (idx 0), no pad, stereo
    const h1 = [_]u8{ 0xFF, 0xFB, 0x90, 0x00 };
    const parsed1 = try FrameHeader.parse(&h1);
    try std.testing.expectEqual(MpegVersion.mpeg1, parsed1.version);
    try std.testing.expectEqual(@as(u16, 128), parsed1.bitrate_kbps);
    try std.testing.expectEqual(@as(u32, 44100), parsed1.sample_rate_hz);
    try std.testing.expectEqual(@as(usize, 417), parsed1.frame_bytes);
    try std.testing.expectEqual(@as(u16, 1152), parsed1.samples_per_frame);
    try std.testing.expectEqual(@as(u2, 2), parsed1.channels);

    // MPEG-2 Layer III, no CRC, 64 kbps (idx 8), 24000 Hz (idx 1), pad=1, mono
    const h2 = [_]u8{ 0xFF, 0xF3, 0x86, 0xC0 };
    const parsed2 = try FrameHeader.parse(&h2);
    try std.testing.expectEqual(MpegVersion.mpeg2, parsed2.version);
    try std.testing.expectEqual(@as(u16, 64), parsed2.bitrate_kbps);
    try std.testing.expectEqual(@as(u32, 24000), parsed2.sample_rate_hz);
    try std.testing.expectEqual(@as(usize, 193), parsed2.frame_bytes);
    try std.testing.expectEqual(@as(u16, 576), parsed2.samples_per_frame);
    try std.testing.expectEqual(@as(u2, 1), parsed2.channels);
}

test "MP3 36-point forward MDCT + IMDCT overlap-add achieves >100 dB SNR" {
    var input: [72]f32 = undefined;
    for (0..72) |i| {
        input[i] = @floatCast(0.75 * std.math.sin(2.0 * std.math.pi * @as(f64, @floatFromInt(i)) / 18.0));
    }

    var prev: [18]f32 = @splat(0.0);
    var reconstructed: [54]f32 = @splat(0.0);

    for (0..3) |blk_idx| {
        const off = blk_idx * 18;
        var mdct: [18]f32 = @splat(0.0);
        for (0..18) |k| {
            var sum: f32 = 0.0;
            for (0..36) |i| {
                sum += input[off + i] * tbl.imdct_win36[0][i] * tbl.imdct36_cos[i][k];
            }
            mdct[k] = sum;
        }
        var out36: [36]f32 = undefined;
        imdct36(&mdct, 0, &out36);
        for (0..18) |i| {
            reconstructed[off + i] = out36[i] + prev[i];
            prev[i] = out36[18 + i];
        }
    }

    // Compare middle overlap-added segment [18..54] against original input[18..54].
    var sig_pow: f64 = 0.0;
    var err_pow: f64 = 0.0;
    for (18..54) |i| {
        const s: f64 = input[i];
        const e: f64 = reconstructed[i] - input[i];
        sig_pow += s * s;
        err_pow += e * e;
    }
    const snr_db = 10.0 * std.math.log10(sig_pow / @max(err_pow, 1e-18));
    try std.testing.expect(snr_db > 100.0);
}

test "MP3 Decoder decodes a valid MPEG-1 Layer III frame cleanly" {
    var dec = Mp3Decoder.init();
    var frame: [417]u8 = @splat(0);
    frame[0] = 0xFF;
    frame[1] = 0xFB;
    frame[2] = 0x90; // 128 kbps, 44.1 kHz
    frame[3] = 0xC0; // mono (17 bytes side info)
    var pcm: [1152]i16 = undefined;
    const res = try dec.decodeFrame(&frame, &pcm);
    try std.testing.expectEqual(@as(usize, 1152), res.samples_per_channel);
    try std.testing.expectEqual(@as(usize, 417), res.bytes_consumed);
}

test "MP3 synthPolyphaseRing matches synthPolyphase bit-for-bit across ring wraps" {
    var v_shift: [1024]f32 = @splat(0.0);
    var v_ring: [1024]f32 = @splat(0.0);
    var ring_off: usize = 0;

    for (0..40) |blk| {
        var sb: [32]f32 = undefined;
        for (0..32) |k| {
            sb[k] = @floatCast(0.5 * std.math.sin(@as(f64, @floatFromInt(blk * 32 + k)) * 0.29));
        }
        var out_shift: [32]f32 = undefined;
        var out_ring: [32]f32 = undefined;
        synthPolyphase(&v_shift, &sb, &out_shift);
        synthPolyphaseRing(&v_ring, &ring_off, &sb, &out_ring);
        for (0..32) |j| {
            try std.testing.expectEqual(out_shift[j], out_ring[j]);
        }
    }
}

test "symmetric imdct36 matches direct 36x18 transform and skips silent subbands" {
    var zero_in: [18]f32 = @splat(0.0);
    var zero_out: [36]f32 = @splat(99.0);
    imdct36(&zero_in, 0, &zero_out);
    for (zero_out) |v| try std.testing.expectEqual(@as(f32, 0.0), v);

    var input: [18]f32 = undefined;
    for (&input, 0..) |*slot, k| {
        slot.* = @as(f32, @floatFromInt(@as(i32, @intCast(k)) - 9)) * 0.17;
    }
    for (0..4) |bt| {
        var got: [36]f32 = undefined;
        imdct36(&input, bt, &got);
        const win = tbl.imdct_win36[bt];
        for (0..36) |i| {
            var sum: f32 = 0.0;
            for (0..18) |k| sum += input[k] * tbl.imdct36_cos[i][k];
            const expected = sum * win[i] * (2.0 / 18.0);
            try std.testing.expectApproxEqAbs(expected, got[i], 1e-5);
        }
    }
}

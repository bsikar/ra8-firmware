//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig freestanding, zero-heap FLAC frame & subframe decoder (RFC 9639;
//! RA8FW-1667 & RA8FW-1668). Supports 8/12/16/20/24/32-bit PCM, 1..8 channels,
//! CONSTANT/VERBATIM/FIXED(0..4)/LPC(1..32) subframes, 4/5-bit Rice residuals,
//! left/right/mid-side stereo decorrelation, CRC-8/CRC-16 frame integrity,
//! streaming MD5 verification, and bounded zero-heap frame buffers.

const std = @import("std");
const common = @import("common.zig");
const flac_meta = @import("flac_meta.zig");
const flac_crc = @import("flac_crc.zig");
const mve = @import("mve_kernels.zig");

const BitReader = common.BitReader;
const KernelMode = common.KernelMode;
const LosslessError = common.LosslessError;

pub const ChannelAssignment = enum(u4) {
    independent_1 = 0,
    independent_2 = 1,
    independent_3 = 2,
    independent_4 = 3,
    independent_5 = 4,
    independent_6 = 5,
    independent_7 = 6,
    independent_8 = 7,
    left_side = 8,
    right_side = 9,
    mid_side = 10,

    pub fn channelCount(self: ChannelAssignment) u8 {
        return switch (self) {
            .independent_1 => 1,
            .independent_2, .left_side, .right_side, .mid_side => 2,
            .independent_3 => 3,
            .independent_4 => 4,
            .independent_5 => 5,
            .independent_6 => 6,
            .independent_7 => 7,
            .independent_8 => 8,
        };
    }
};

pub const FrameHeader = struct {
    variable_block_size: bool,
    block_size: u32,
    sample_rate: u32,
    channel_assignment: ChannelAssignment,
    channels: u8,
    bits_per_sample: u8,
    frame_or_sample_number: u64,
    header_bytes: usize,
    crc8: u8,
};

pub const DecodedFrame = struct {
    header: FrameHeader,
    bytes_consumed: usize,
    crc16: u16,
};

/// Decodes a FLAC UTF-8 coded integer (1..7 bytes, up to 36 bits).
pub fn decodeUtf8Number(data: []const u8, max_bytes: usize) LosslessError!struct { value: u64, len: usize } {
    if (data.len == 0) return error.UnexpectedEof;
    const b0 = data[0];
    if ((b0 & 0x80) == 0) {
        return .{ .value = b0, .len = 1 };
    }
    var extra: usize = 0;
    var val: u64 = 0;
    if ((b0 & 0xE0) == 0xC0) {
        extra = 1;
        val = b0 & 0x1F;
    } else if ((b0 & 0xF0) == 0xE0) {
        extra = 2;
        val = b0 & 0x0F;
    } else if ((b0 & 0xF8) == 0xF0) {
        extra = 3;
        val = b0 & 0x07;
    } else if ((b0 & 0xFC) == 0xF8) {
        extra = 4;
        val = b0 & 0x03;
    } else if ((b0 & 0xFE) == 0xFC) {
        extra = 5;
        val = b0 & 0x01;
    } else if (b0 == 0xFE) {
        extra = 6;
        val = 0;
    } else {
        return error.InvalidHeader;
    }

    const total = 1 + extra;
    if (total > max_bytes) return error.InvalidHeader;
    if (data.len < total) return error.UnexpectedEof;

    for (1..total) |i| {
        const cont = data[i];
        if ((cont & 0xC0) != 0x80) return error.InvalidHeader;
        val = (val << 6) | @as(u64, cont & 0x3F);
    }
    return .{ .value = val, .len = total };
}

/// Parses and CRC-8-verifies a FLAC frame header starting at `data[0]`.
pub fn parseFrameHeader(data: []const u8, stream_info: ?flac_meta.StreamInfo) LosslessError!FrameHeader {
    if (data.len < 6) return error.UnexpectedEof;

    const sync_word: u16 = (@as(u16, data[0]) << 8) | data[1];
    // Bits 15..2 = 0x3FFE, bit 1 = reserved (must be 0), bit 0 = blocking strategy.
    if ((sync_word & 0xFFFE) != 0xFFF8) return error.InvalidFrameSync;
    const variable_block_size = (sync_word & 0x0001) != 0;

    const bs_code: u4 = @truncate(data[2] >> 4);
    const sr_code: u4 = @truncate(data[2] & 0x0F);
    const ch_code: u4 = @truncate(data[3] >> 4);
    const bps_code: u3 = @truncate((data[3] >> 1) & 0x07);
    const reserved_zero: u1 = @truncate(data[3] & 0x01);

    if (reserved_zero != 0) return error.InvalidHeader;
    if (bs_code == 0) return error.InvalidBlockSize;
    if (sr_code == 0x0F) return error.InvalidSampleRate;
    if (ch_code > 10) return error.InvalidChannelCount;
    if (bps_code == 3) return error.InvalidBitDepth;

    const ch_assign: ChannelAssignment = @fromBackingInt(@intCast(ch_code));

    var pos: usize = 4;
    const utf8_max: usize = if (variable_block_size) 7 else 6;
    const num_res = try decodeUtf8Number(data[pos..], utf8_max);
    pos += num_res.len;

    const block_size: u32 = switch (bs_code) {
        1 => 192,
        2, 3, 4, 5 => @as(u32, 576) << @as(u5, @intCast(bs_code - 2)),
        6 => blk: {
            if (pos >= data.len) return error.UnexpectedEof;
            const v = @as(u32, data[pos]) + 1;
            pos += 1;
            break :blk v;
        },
        7 => blk: {
            const v = @as(u32, try common.readBeU16(data, pos)) + 1;
            pos += 2;
            break :blk v;
        },
        8...15 => @as(u32, 256) << @as(u5, @intCast(bs_code - 8)),
        0 => return error.InvalidBlockSize,
    };

    const sample_rate: u32 = switch (sr_code) {
        0 => if (stream_info) |si| si.sample_rate else return error.InvalidSampleRate,
        1 => 88200,
        2 => 176400,
        3 => 192000,
        4 => 8000,
        5 => 16000,
        6 => 22050,
        7 => 24000,
        8 => 32000,
        9 => 44100,
        10 => 48000,
        11 => 96000,
        12 => blk: {
            if (pos >= data.len) return error.UnexpectedEof;
            const v = @as(u32, data[pos]) * 1000;
            pos += 1;
            break :blk v;
        },
        13 => blk: {
            const v = @as(u32, try common.readBeU16(data, pos));
            pos += 2;
            break :blk v;
        },
        14 => blk: {
            const v = @as(u32, try common.readBeU16(data, pos)) * 10;
            pos += 2;
            break :blk v;
        },
        15 => return error.InvalidSampleRate,
    };
    if (sample_rate == 0) return error.InvalidSampleRate;

    const bits_per_sample: u8 = switch (bps_code) {
        0 => if (stream_info) |si| si.bits_per_sample else return error.InvalidBitDepth,
        1 => 8,
        2 => 12,
        4 => 16,
        5 => 20,
        6 => 24,
        7 => 32,
        3 => return error.InvalidBitDepth,
    };

    if (pos >= data.len) return error.UnexpectedEof;
    const expected_crc8 = data[pos];
    const computed_crc8 = flac_crc.crc8(data[0..pos]);
    if (computed_crc8 != expected_crc8) return error.CrcMismatch;
    pos += 1;

    return .{
        .variable_block_size = variable_block_size,
        .block_size = block_size,
        .sample_rate = sample_rate,
        .channel_assignment = ch_assign,
        .channels = ch_assign.channelCount(),
        .bits_per_sample = bits_per_sample,
        .frame_or_sample_number = num_res.value,
        .header_bytes = pos,
        .crc8 = expected_crc8,
    };
}

/// Zero-heap bounded-buffer FLAC decoder parameterized by max channels and max
/// block size (subset default: 4608 samples/channel).
pub fn FlacDecoder(comptime max_channels_cfg: usize, comptime max_block_size_cfg: usize) type {
    comptime {
        std.debug.assert(max_channels_cfg >= 1 and max_channels_cfg <= 8);
        std.debug.assert(max_block_size_cfg >= 16 and max_block_size_cfg <= 65535);
    }

    return struct {
        const Self = @This();
        pub const max_channels = max_channels_cfg;
        pub const max_block_size = max_block_size_cfg;

        stream_info: ?flac_meta.StreamInfo = null,
        kernel_mode: KernelMode = .auto,
        md5: flac_crc.StreamingMd5 = flac_crc.StreamingMd5.init(),
        verify_crc: bool = true,
        frames_decoded: u64 = 0,
        samples_decoded: u64 = 0,
        /// Bounded zero-heap planar channel buffers.
        channel_buf: [max_channels][max_block_size]i32 = undefined,

        pub fn init(stream_info: ?flac_meta.StreamInfo) Self {
            return .{
                .stream_info = stream_info,
                .kernel_mode = .auto,
                .md5 = flac_crc.StreamingMd5.init(),
                .verify_crc = true,
            };
        }

        pub fn initWithMode(stream_info: ?flac_meta.StreamInfo, mode: KernelMode) Self {
            var dec = Self.init(stream_info);
            dec.kernel_mode = mode;
            return dec;
        }

        pub fn reset(self: *Self) void {
            self.md5.reset();
            self.frames_decoded = 0;
            self.samples_decoded = 0;
        }

        /// Returns a read-only view of decoded channel `ch` for the last frame.
        pub fn channelSamples(self: *const Self, ch: usize, block_size: usize) []const i32 {
            return self.channel_buf[ch][0..block_size];
        }

        /// Finalizes streaming MD5 and verifies it against `STREAMINFO.md5_signature`.
        pub fn verifyStreamMd5(self: *Self) LosslessError!void {
            const si = self.stream_info orelse return;
            if (!self.md5.verify(si.md5_signature)) return error.Md5Mismatch;
        }

        /// Decodes a single FLAC frame starting at `frame_data[0]` into the
        /// internal bounded planar buffers and updates streaming MD5.
        pub fn decodeFrame(self: *Self, frame_data: []const u8) LosslessError!DecodedFrame {
            const hdr = try parseFrameHeader(frame_data, self.stream_info);
            if (hdr.channels > max_channels) return error.InvalidChannelCount;
            if (hdr.block_size == 0 or hdr.block_size > max_block_size) return error.InvalidBlockSize;

            var br = BitReader.init(frame_data[hdr.header_bytes..]);
            const block_size: usize = hdr.block_size;

            for (0..hdr.channels) |ch| {
                const extra_bit: u8 = switch (hdr.channel_assignment) {
                    .left_side => if (ch == 1) 1 else 0,
                    .right_side => if (ch == 0) 1 else 0,
                    .mid_side => if (ch == 1) 1 else 0,
                    else => 0,
                };
                const sub_bps: u8 = hdr.bits_per_sample + extra_bit;
                try self.decodeSubframe(&br, self.channel_buf[ch][0..block_size], sub_bps);
            }

            // RFC 9639: zero-padding to next byte boundary before 16-bit CRC footer.
            try br.alignToByteZeroChecked();
            const payload_bytes = br.bytePos();
            const crc_off = hdr.header_bytes + payload_bytes;
            const expected_crc16 = try common.readBeU16(frame_data, crc_off);
            if (self.verify_crc) {
                const computed_crc16 = flac_crc.crc16(frame_data[0..crc_off]);
                if (computed_crc16 != expected_crc16) return error.CrcMismatch;
            }

            // Channel decorrelation for stereo coupled modes.
            switch (hdr.channel_assignment) {
                .left_side => mve.decorrelateStereo(
                    self.kernel_mode,
                    .left_side,
                    self.channel_buf[0][0..block_size],
                    self.channel_buf[1][0..block_size],
                ),
                .right_side => mve.decorrelateStereo(
                    self.kernel_mode,
                    .right_side,
                    self.channel_buf[0][0..block_size],
                    self.channel_buf[1][0..block_size],
                ),
                .mid_side => mve.decorrelateStereo(
                    self.kernel_mode,
                    .mid_side,
                    self.channel_buf[0][0..block_size],
                    self.channel_buf[1][0..block_size],
                ),
                else => {},
            }

            // Update streaming MD5 over decoded channels.
            var chan_ptrs: [max_channels][]const i32 = undefined;
            for (0..hdr.channels) |ch| {
                chan_ptrs[ch] = self.channel_buf[ch][0..block_size];
            }
            self.md5.updatePlanar(chan_ptrs[0..hdr.channels], block_size, hdr.bits_per_sample);

            self.frames_decoded +|= 1;
            self.samples_decoded +|= block_size;

            return .{
                .header = hdr,
                .bytes_consumed = crc_off + 2,
                .crc16 = expected_crc16,
            };
        }

        /// Decodes a single frame and interleaves its PCM samples into `out_pcm`.
        pub fn decodeFrameInterleaved(
            self: *Self,
            frame_data: []const u8,
            out_pcm: []i32,
        ) LosslessError!DecodedFrame {
            const res = try self.decodeFrame(frame_data);
            const needed = @as(usize, res.header.block_size) * @as(usize, res.header.channels);
            if (out_pcm.len < needed) return error.BufferTooSmall;
            const n = res.header.block_size;
            const chs = res.header.channels;
            for (0..n) |i| {
                for (0..chs) |c| {
                    out_pcm[i * chs + c] = self.channel_buf[c][i];
                }
            }
            return res;
        }

        /// Decodes an entire in-memory FLAC stream (metadata + all frames),
        /// verifying CRC-8, CRC-16, and STREAMINFO MD5 into caller buffer `out_pcm`.
        pub fn decodeAllInterleaved(
            self: *Self,
            stream: []const u8,
            out_pcm: []i32,
        ) LosslessError!struct { meta: flac_meta.MetadataSummary, total_samples_per_ch: usize } {
            const meta = try flac_meta.parseMetadata(stream);
            self.stream_info = meta.stream_info;
            self.reset();

            var pos = meta.audio_offset;
            var out_pos: usize = 0;
            var total_per_ch: usize = 0;
            while (pos < stream.len) {
                const frame = try self.decodeFrameInterleaved(stream[pos..], out_pcm[out_pos..]);
                if (frame.bytes_consumed == 0 or frame.bytes_consumed > stream.len - pos) {
                    return error.InvalidHeader;
                }
                const written = @as(usize, frame.header.block_size) * @as(usize, frame.header.channels);
                if (written > out_pcm.len - out_pos) return error.BufferTooSmall;
                out_pos += written;
                total_per_ch += frame.header.block_size;
                pos += frame.bytes_consumed;
            }
            try self.verifyStreamMd5();
            return .{ .meta = meta, .total_samples_per_ch = total_per_ch };
        }

        fn readSampleSigned(br: *BitReader, bps: u8) LosslessError!i32 {
            if (bps == 0 or bps > 33) return error.InvalidBitDepth;
            if (bps <= 32) {
                return br.readSignedBits(@intCast(bps));
            }
            // 33-bit side-channel sample for 32-bit stereo: low 32 bits are exact
            // modulo 2^32 for two's-complement reconstruction.
            const raw64 = try br.readBitsU64(33);
            return @truncate(@as(i64, @bitCast(raw64)));
        }

        fn decodeSubframe(self: *Self, br: *BitReader, out: []i32, raw_bps: u8) LosslessError!void {
            const pad_zero = try br.readBit();
            if (pad_zero != 0) return error.InvalidSubframe;

            const sub_type = try br.readBits(6);
            var wasted_bits: u8 = 0;
            const has_wasted = try br.readBit();
            if (has_wasted == 1) {
                const k_minus_1 = try br.readUnaryZeros(32);
                if (k_minus_1 + 1 >= raw_bps) return error.InvalidSubframe;
                wasted_bits = @intCast(k_minus_1 + 1);
            }
            const bps: u8 = raw_bps - wasted_bits;
            if (bps == 0) return error.InvalidSubframe;

            if (sub_type == 0) {
                // CONSTANT
                const val = try readSampleSigned(br, bps);
                @memset(out, val);
            } else if (sub_type == 1) {
                // VERBATIM
                for (out) |*s| {
                    s.* = try readSampleSigned(br, bps);
                }
            } else if (sub_type >= 8 and sub_type <= 12) {
                // FIXED order 0..4
                const order: usize = @intCast(sub_type - 8);
                if (order > out.len) return error.InvalidSubframe;
                for (0..order) |i| {
                    out[i] = try readSampleSigned(br, bps);
                }
                try decodeResidual(br, out, order);
                restoreFixed(out, order);
            } else if (sub_type >= 32 and sub_type <= 63) {
                // LPC order 1..32
                const order: usize = @intCast(sub_type - 31);
                if (order > out.len) return error.InvalidSubframe;
                for (0..order) |i| {
                    out[i] = try readSampleSigned(br, bps);
                }
                const prec_raw = try br.readBits(4);
                if (prec_raw == 0x0F) return error.InvalidSubframe;
                const qlp_precision: u6 = @intCast(prec_raw + 1);
                const qlp_shift_signed = try br.readSignedBits(5);
                if (qlp_shift_signed < 0) return error.InvalidSubframe;
                const qlp_shift: u5 = @intCast(qlp_shift_signed);

                var coeffs: [mve.max_lpc_order]i32 = @splat(0);
                for (0..order) |i| {
                    coeffs[i] = try br.readSignedBits(qlp_precision);
                }
                try decodeResidual(br, out, order);
                mve.lpcRestore(self.kernel_mode, out, order, coeffs[0..order], qlp_shift);
            } else {
                return error.InvalidSubframe;
            }

            if (wasted_bits > 0) {
                const sh: u5 = @intCast(@min(wasted_bits, 31));
                for (out) |*s| {
                    s.* = @bitCast(@as(u32, @bitCast(s.*)) << sh);
                }
            }
        }
    };
}

fn decodeResidual(br: *BitReader, out: []i32, predictor_order: usize) LosslessError!void {
    if (out.len == 0) return error.InvalidResidual;
    const coding_method = try br.readBits(2);
    if (coding_method > 1) return error.InvalidResidual;
    const param_bits: u6 = if (coding_method == 0) 4 else 5;
    const escape_code: u32 = if (coding_method == 0) 15 else 31;

    const partition_order: u5 = @intCast(try br.readBits(4));
    const num_partitions: usize = @as(usize, 1) << partition_order;
    if ((out.len & (num_partitions - 1)) != 0) return error.InvalidResidual;
    const partition_samples = out.len >> partition_order;
    if (partition_samples < predictor_order) return error.InvalidResidual;

    var sample_idx: usize = predictor_order;
    for (0..num_partitions) |p| {
        const count = if (p == 0) partition_samples - predictor_order else partition_samples;
        const rice_param = try br.readBits(param_bits);
        if (rice_param == escape_code) {
            const raw_bits: u6 = @intCast(try br.readBits(5));
            if (raw_bits == 0) {
                @memset(out[sample_idx .. sample_idx + count], 0);
                sample_idx += count;
            } else if (raw_bits <= 32) {
                for (0..count) |_| {
                    out[sample_idx] = try br.readSignedBits(raw_bits);
                    sample_idx += 1;
                }
            } else {
                return error.InvalidRiceParam;
            }
        } else {
            const k: u5 = @intCast(rice_param);
            const max_q: u32 = @as(u32, std.math.maxInt(u32)) >> k;
            const bound: u32 = @min(max_q, 1 << 20);
            for (0..count) |_| {
                const q = try br.readUnaryZeros(bound);
                const rem: u32 = if (k > 0) try br.readBits(@intCast(k)) else 0;
                const folded: u32 = (q << k) | rem;
                out[sample_idx] = common.zigzagDecode(folded);
                sample_idx += 1;
            }
        }
    }
}

fn restoreFixed(samples: []i32, order: usize) void {
    if (order == 0 or samples.len <= order) return;
    var i: usize = order;
    switch (order) {
        1 => while (i < samples.len) : (i += 1) {
            samples[i] = samples[i] +% samples[i - 1];
        },
        2 => while (i < samples.len) : (i += 1) {
            const pred: i64 = 2 * @as(i64, samples[i - 1]) - @as(i64, samples[i - 2]);
            samples[i] = samples[i] +% @as(i32, @truncate(pred));
        },
        3 => while (i < samples.len) : (i += 1) {
            const pred: i64 = 3 * @as(i64, samples[i - 1]) - 3 * @as(i64, samples[i - 2]) + @as(i64, samples[i - 3]);
            samples[i] = samples[i] +% @as(i32, @truncate(pred));
        },
        4 => while (i < samples.len) : (i += 1) {
            const pred: i64 = 4 * @as(i64, samples[i - 1]) - 6 * @as(i64, samples[i - 2]) + 4 * @as(i64, samples[i - 3]) - @as(i64, samples[i - 4]);
            samples[i] = samples[i] +% @as(i32, @truncate(pred));
        },
        else => return,
    }
}

/// Default FLAC subset stereo decoder (bounded 36 KiB frame buffer, zero heap).
pub const StereoFlacDecoder = FlacDecoder(2, 4608);

/// Full 8-channel FLAC subset decoder (bounded 144 KiB frame buffer, zero heap).
pub const StandardFlacDecoder = FlacDecoder(8, 4608);

const testing = std.testing;

test "decodeUtf8Number handles 1..7 byte RFC 9639 frame/sample numbers" {
    try testing.expectEqual(@as(u64, 0x7F), (try decodeUtf8Number(&.{0x7F}, 7)).value);
    try testing.expectEqual(@as(u64, 0x80), (try decodeUtf8Number(&.{ 0xC2, 0x80 }, 7)).value);
    try testing.expectEqual(@as(u64, 0x10000), (try decodeUtf8Number(&.{ 0xF0, 0x90, 0x80, 0x80 }, 7)).value);
    try testing.expectError(error.InvalidHeader, decodeUtf8Number(&.{0xFF}, 7));
}

test "FlacDecoder decodes minimal valid CONSTANT mono 16-bit frame with CRC-8/16" {
    // Frame header: sync 0xFFF8 (fixed), bs=1 (192), sr=9 (44100), ch=0 (1ch), bps=4 (16b), frame=0
    var frame: [16]u8 = @splat(0);
    frame[0] = 0xFF;
    frame[1] = 0xF8;
    frame[2] = 0x19; // bs=1 (192), sr=9 (44100)
    frame[3] = 0x08; // ch=0 (1ch), bps=4 (16-bit), reserved=0
    frame[4] = 0x00; // frame number 0
    frame[5] = flac_crc.crc8(frame[0..5]);
    // Subframe: 0 (pad) + 000000 (CONSTANT) + 0 (no wasted) = 0x00
    frame[6] = 0x00;
    // Constant sample value = 0x1234 (16-bit big endian)
    frame[7] = 0x12;
    frame[8] = 0x34;
    // CRC-16 footer over bytes 0..9
    const c16 = flac_crc.crc16(frame[0..9]);
    frame[9] = @truncate(c16 >> 8);
    frame[10] = @truncate(c16);

    var dec = StereoFlacDecoder.init(null);
    const res = try dec.decodeFrame(frame[0..11]);
    try testing.expectEqual(@as(u32, 192), res.header.block_size);
    try testing.expectEqual(@as(u32, 44100), res.header.sample_rate);
    try testing.expectEqual(@as(usize, 11), res.bytes_consumed);
    const samples = dec.channelSamples(0, 192);
    for (samples) |s| try testing.expectEqual(@as(i32, 0x1234), s);

    // Corrupting CRC-16 must fail cleanly.
    var bad = frame;
    bad[10] ^= 0x01;
    try testing.expectError(error.CrcMismatch, dec.decodeFrame(bad[0..11]));
}

test "parseFrameHeader rejects reserved block size, sample rate, and bit depth codes" {
    var hdr: [6]u8 = .{ 0xFF, 0xF8, 0x09, 0x08, 0x00, 0x00 };
    try testing.expectError(error.InvalidBlockSize, parseFrameHeader(&hdr, null));
    hdr[2] = 0x1F;
    try testing.expectError(error.InvalidSampleRate, parseFrameHeader(&hdr, null));
    hdr[2] = 0x19;
    hdr[3] = 0x06; // bps_code = 3 (reserved)
    try testing.expectError(error.InvalidBitDepth, parseFrameHeader(&hdr, null));
}

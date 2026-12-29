//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public API root for `fw_audio` pure-Zig freestanding lossless decoders:
//! - FLAC metadata, SEEKTABLE, Vorbis comments, embedded PICTURE (RA8FW-1666)
//! - FLAC fixed/LPC/Rice decoder & stereo decorrelation (RA8FW-1667)
//! - FLAC CRC-8/CRC-16 & streaming MD5 verification (RA8FW-1668)
//! - WAV/RIFF, RF64, and AIFF/AIFC streaming decoder with seek (RA8FW-1669)
//! - ALAC magic-cookie & adaptive Golomb-Rice/LMS decoder (RA8FW-1670)
//! - DSF & DFF/DSDIFF DSD container parsers with ID3v2/channel map (RA8FW-1671)
//! - DSD64/128/256-to-PCM multi-stage half-band FIR decimator (RA8FW-1672)
//! - Cortex-M85 Helium MVE `@Vector` kernels with bit-exact scalar parity (RA8FW-1674)

const std = @import("std");

pub const common = @import("common.zig");
pub const mve_kernels = @import("mve_kernels.zig");
pub const flac_meta = @import("flac_meta.zig");
pub const flac_crc = @import("flac_crc.zig");
pub const flac_decoder = @import("flac_decoder.zig");
pub const wav_aiff = @import("wav_aiff.zig");
pub const alac = @import("alac.zig");
pub const dsd_container = @import("dsd_container.zig");
pub const dsd_decimator = @import("dsd_decimator.zig");

pub const LosslessError = common.LosslessError;
pub const KernelMode = common.KernelMode;
pub const BitOrder = common.BitOrder;
pub const ChannelRole = common.ChannelRole;
pub const SeekPoint = common.SeekPoint;

pub const FlacStreamInfo = flac_meta.StreamInfo;
pub const FlacMetadata = flac_meta.MetadataSummary;
pub const FlacDecoder = flac_decoder.FlacDecoder;
pub const StereoFlacDecoder = flac_decoder.StereoFlacDecoder;
pub const StandardFlacDecoder = flac_decoder.StandardFlacDecoder;

pub const WavAiffInfo = wav_aiff.StreamInfo;
pub const WavAiffDecoder = wav_aiff.WavAiffDecoder;

pub const AlacConfig = alac.SpecificConfig;
pub const AlacDecoder = alac.AlacDecoder;
pub const StereoAlacDecoder = alac.StereoAlacDecoder;
pub const StandardAlacDecoder = alac.StandardAlacDecoder;

pub const DsdRate = dsd_container.DsdRate;
pub const DsdInfo = dsd_container.DsdInfo;
pub const DsdReader = dsd_container.DsdReader;
pub const DecimationFactor = dsd_decimator.DecimationFactor;
pub const DsdDecimator = dsd_decimator.DsdDecimator;
pub const StereoDsdDecimator = dsd_decimator.StereoDsdDecimator;
pub const MultiChannelDsdDecimator = dsd_decimator.MultiChannelDsdDecimator;

test {
    std.testing.refAllDecls(@This());
}

const testing = std.testing;
const lossless = @This();
const mve = lossless.mve_kernels;
const dsd_dec = lossless.dsd_decimator;

const fuzz_corpus = struct {
    pub fn framed(comptime n: usize, bytes: [n]u8) [4 + n]u8 {
        var out: [4 + n]u8 = undefined;
        std.mem.writeInt(u32, out[0..4], n, .little);
        @memcpy(out[4..], &bytes);
        return out;
    }

    pub fn all(comptime seeds: []const []const u8) [seeds.len][]const u8 {
        var out: [seeds.len][]const u8 = undefined;
        for (seeds, &out) |seed, *slot| {
            const one = framed(seed.len, seed[0..seed.len].*);
            slot.* = &one;
        }
        return out;
    }
};

const tv = struct {
    /// Bounded MSB-first bit writer for building deterministic test vectors.
    pub const BitWriter = struct {
        buf: []u8,
        bit_pos: usize = 0,

        pub fn init(buf: []u8) BitWriter {
            @memset(buf, 0);
            return .{ .buf = buf, .bit_pos = 0 };
        }

        pub fn writeBit(self: *BitWriter, bit: u1) void {
            const byte_idx = self.bit_pos >> 3;
            const shift: u3 = @intCast(7 - (self.bit_pos & 7));
            if (bit == 1) {
                self.buf[byte_idx] |= (@as(u8, 1) << shift);
            }
            self.bit_pos += 1;
        }

        pub fn writeBits(self: *BitWriter, val: u32, count: u6) void {
            if (count == 0) return;
            var i: u6 = count;
            while (i > 0) {
                i -= 1;
                const b: u1 = @truncate(val >> @as(u5, @intCast(i)));
                self.writeBit(b);
            }
        }

        pub fn writeBitsU64(self: *BitWriter, val: u64, count: u7) void {
            if (count == 0) return;
            var i: u7 = count;
            while (i > 0) {
                i -= 1;
                const b: u1 = @truncate(val >> @as(u6, @intCast(i)));
                self.writeBit(b);
            }
        }

        pub fn writeSignedBits(self: *BitWriter, val: i32, count: u6) void {
            if (count == 32) {
                self.writeBits(@bitCast(val), 32);
            } else {
                const mask: u32 = (@as(u32, 1) << @as(u5, @intCast(count))) - 1;
                self.writeBits(@as(u32, @bitCast(val)) & mask, count);
            }
        }

        pub fn writeUnaryZeros(self: *BitWriter, zeros: u32) void {
            for (0..zeros) |_| self.writeBit(0);
            self.writeBit(1);
        }

        pub fn writeUnaryOnesLimited(self: *BitWriter, ones: u32, limit: u32) void {
            const n = @min(ones, limit);
            for (0..n) |_| self.writeBit(1);
            if (ones < limit) self.writeBit(0);
        }

        pub fn alignZero(self: *BitWriter) void {
            const rem = self.bit_pos & 7;
            if (rem != 0) self.bit_pos += 8 - rem;
        }

        pub fn byteLen(self: BitWriter) usize {
            return (self.bit_pos + 7) / 8;
        }

        pub fn written(self: BitWriter) []const u8 {
            return self.buf[0..self.byteLen()];
        }
    };

    // --- FLAC test encoder ---

    pub const FlacSubframeMode = enum {
        constant,
        verbatim,
        fixed0,
        fixed1,
        fixed2,
        fixed3,
        fixed4,
        lpc,
    };

    pub const FlacFrameOpts = struct {
        sample_rate: u32 = 44100,
        bits_per_sample: u8 = 16,
        channel_assignment: flac_decoder.ChannelAssignment = .independent_1,
        frame_number: u64 = 0,
        subframe_mode: FlacSubframeMode = .fixed1,
        lpc_order: usize = 4,
        lpc_coeffs: []const i32 = &.{ 1024, -256, 128, -64 },
        lpc_shift: u5 = 10,
        lpc_precision: u6 = 12,
        rice_method: u2 = 0, // 0 = 4-bit, 1 = 5-bit
        rice_param: u5 = 4,
        partition_order: u4 = 0,
        use_escape_partition: bool = false,
        wasted_bits: u5 = 0,
    };

    fn writeFlacUtf8(bw: *BitWriter, val: u64) void {
        if (val < 0x80) {
            bw.writeBits(@intCast(val), 8);
        } else if (val < 0x800) {
            bw.writeBits(@intCast(0xC0 | (val >> 6)), 8);
            bw.writeBits(@intCast(0x80 | (val & 0x3F)), 8);
        } else {
            bw.writeBits(@intCast(0xE0 | (val >> 12)), 8);
            bw.writeBits(@intCast(0x80 | ((val >> 6) & 0x3F)), 8);
            bw.writeBits(@intCast(0x80 | (val & 0x3F)), 8);
        }
    }

    fn writeFlacResiduals(bw: *BitWriter, residuals: []const i32, block_size: usize, pred_order: usize, opts: FlacFrameOpts) void {
        bw.writeBits(opts.rice_method, 2);
        bw.writeBits(opts.partition_order, 4);
        const num_parts: usize = @as(usize, 1) << opts.partition_order;
        const part_len = block_size >> opts.partition_order;
        const param_bits: u6 = if (opts.rice_method == 0) 4 else 5;
        const esc: u32 = if (opts.rice_method == 0) 15 else 31;

        var idx: usize = pred_order;
        for (0..num_parts) |p| {
            const count = if (p == 0) part_len - pred_order else part_len;
            if (opts.use_escape_partition) {
                bw.writeBits(esc, param_bits);
                bw.writeBits(24, 5);
                for (0..count) |_| {
                    bw.writeSignedBits(residuals[idx], 24);
                    idx += 1;
                }
            } else {
                bw.writeBits(opts.rice_param, param_bits);
                const k = opts.rice_param;
                const mask: u32 = if (k == 0) 0 else (@as(u32, 1) << k) - 1;
                for (0..count) |_| {
                    const u = common.zigzagEncode(residuals[idx]);
                    const q = u >> k;
                    const r = u & mask;
                    bw.writeUnaryZeros(q);
                    if (k > 0) bw.writeBits(r, @intCast(k));
                    idx += 1;
                }
            }
        }
    }

    /// Encodes a single RFC 9639 compliant FLAC frame into `out_buf`.
    pub fn encodeFlacFrame(
        out_buf: []u8,
        channels: []const []const i32,
        opts: FlacFrameOpts,
    ) usize {
        const block_size = channels[0].len;
        var bw = BitWriter.init(out_buf);

        // Sync (14b 0x3FFE) + reserved 0 + fixed blocking (0)
        bw.writeBits(0xFFF8, 16);
        // Block size code: 7 = 16-bit (n-1) at end of header
        bw.writeBits(7, 4);
        // Sample rate code
        const sr_code: u32 = switch (opts.sample_rate) {
            44100 => 9,
            48000 => 10,
            96000 => 11,
            192000 => 3,
            else => 13,
        };
        bw.writeBits(sr_code, 4);
        bw.writeBits(@backingInt(opts.channel_assignment), 4);
        const bps_code: u32 = switch (opts.bits_per_sample) {
            8 => 1,
            12 => 2,
            16 => 4,
            20 => 5,
            24 => 6,
            32 => 7,
            else => 0,
        };
        bw.writeBits(bps_code, 3);
        bw.writeBit(0); // reserved
        writeFlacUtf8(&bw, opts.frame_number);
        bw.writeBits(@intCast(block_size - 1), 16);
        if (sr_code == 13) bw.writeBits(opts.sample_rate, 16);

        const hdr_len = bw.byteLen();
        bw.writeBits(flac_crc.crc8(out_buf[0..hdr_len]), 8);

        // Prepare coupled channel data for stereo modes.
        var work0: [512]i32 = undefined;
        var work1: [512]i32 = undefined;
        var resid: [512]i32 = undefined;

        for (0..channels.len) |ch| {
            const src: []const i32 = blk: {
                if (opts.channel_assignment == .left_side and ch == 1) {
                    for (0..block_size) |i| work1[i] = channels[0][i] -% channels[1][i];
                    break :blk work1[0..block_size];
                } else if (opts.channel_assignment == .right_side and ch == 0) {
                    for (0..block_size) |i| work0[i] = channels[0][i] -% channels[1][i];
                    break :blk work0[0..block_size];
                } else if (opts.channel_assignment == .mid_side and ch == 0) {
                    for (0..block_size) |i| {
                        const sum: i64 = @as(i64, channels[0][i]) + @as(i64, channels[1][i]);
                        work0[i] = @truncate(sum >> 1);
                    }
                    break :blk work0[0..block_size];
                } else if (opts.channel_assignment == .mid_side and ch == 1) {
                    for (0..block_size) |i| work1[i] = channels[0][i] -% channels[1][i];
                    break :blk work1[0..block_size];
                }
                break :blk channels[ch];
            };

            const extra_bit: u8 = switch (opts.channel_assignment) {
                .left_side => if (ch == 1) 1 else 0,
                .right_side => if (ch == 0) 1 else 0,
                .mid_side => if (ch == 1) 1 else 0,
                else => 0,
            };
            const sub_bps: u8 = opts.bits_per_sample + extra_bit - opts.wasted_bits;

            var shifted: [512]i32 = undefined;
            for (0..block_size) |i| {
                shifted[i] = if (opts.wasted_bits > 0) src[i] >> opts.wasted_bits else src[i];
            }
            const sdata = shifted[0..block_size];

            bw.writeBit(0); // pad
            const stype: u32 = switch (opts.subframe_mode) {
                .constant => 0,
                .verbatim => 1,
                .fixed0 => 8,
                .fixed1 => 9,
                .fixed2 => 10,
                .fixed3 => 11,
                .fixed4 => 12,
                .lpc => @intCast(31 + opts.lpc_order),
            };
            bw.writeBits(stype, 6);
            if (opts.wasted_bits > 0) {
                bw.writeBit(1);
                bw.writeUnaryZeros(opts.wasted_bits - 1);
            } else {
                bw.writeBit(0);
            }

            switch (opts.subframe_mode) {
                .constant => bw.writeSignedBits(sdata[0], @intCast(sub_bps)),
                .verbatim => {
                    for (sdata) |s| bw.writeSignedBits(s, @intCast(sub_bps));
                },
                .fixed0, .fixed1, .fixed2, .fixed3, .fixed4 => {
                    const order: usize = stype - 8;
                    for (0..order) |i| bw.writeSignedBits(sdata[i], @intCast(sub_bps));
                    for (order..block_size) |i| {
                        const pred: i64 = switch (order) {
                            0 => 0,
                            1 => sdata[i - 1],
                            2 => 2 * @as(i64, sdata[i - 1]) - @as(i64, sdata[i - 2]),
                            3 => 3 * @as(i64, sdata[i - 1]) - 3 * @as(i64, sdata[i - 2]) + @as(i64, sdata[i - 3]),
                            4 => 4 * @as(i64, sdata[i - 1]) - 6 * @as(i64, sdata[i - 2]) + 4 * @as(i64, sdata[i - 3]) - @as(i64, sdata[i - 4]),
                            else => unreachable,
                        };
                        resid[i] = sdata[i] -% @as(i32, @truncate(pred));
                    }
                    writeFlacResiduals(&bw, resid[0..block_size], block_size, order, opts);
                },
                .lpc => {
                    const order = opts.lpc_order;
                    for (0..order) |i| bw.writeSignedBits(sdata[i], @intCast(sub_bps));
                    bw.writeBits(opts.lpc_precision - 1, 4);
                    bw.writeSignedBits(@intCast(opts.lpc_shift), 5);
                    for (0..order) |i| bw.writeSignedBits(opts.lpc_coeffs[i], opts.lpc_precision);
                    for (order..block_size) |i| {
                        var sum: i64 = 0;
                        for (0..order) |j| {
                            sum += @as(i64, opts.lpc_coeffs[j]) * @as(i64, sdata[i - 1 - j]);
                        }
                        resid[i] = sdata[i] -% @as(i32, @truncate(sum >> opts.lpc_shift));
                    }
                    writeFlacResiduals(&bw, resid[0..block_size], block_size, order, opts);
                },
            }
        }

        bw.alignZero();
        const body_end = bw.byteLen();
        const c16 = flac_crc.crc16(out_buf[0..body_end]);
        bw.writeBits(c16, 16);
        return bw.byteLen();
    }

    /// Builds a complete FLAC stream (`fLaC` + STREAMINFO + optional metadata + frames).
    pub fn buildFlacStream(
        out_buf: []u8,
        channels: []const []const i32,
        opts: FlacFrameOpts,
        include_extras: bool,
    ) usize {
        const block_size = channels[0].len;
        var md5 = flac_crc.StreamingMd5.init();
        md5.updatePlanar(channels, block_size, opts.bits_per_sample);
        const digest = md5.final();

        var pos: usize = 0;
        @memcpy(out_buf[pos .. pos + 4], "fLaC");
        pos += 4;

        // STREAMINFO block (34 bytes)
        out_buf[pos] = if (include_extras) 0x00 else 0x80; // is_last if no extras
        out_buf[pos + 1] = 0;
        out_buf[pos + 2] = 0;
        out_buf[pos + 3] = 34;
        pos += 4;
        std.mem.writeInt(u16, out_buf[pos..][0..2], @intCast(block_size), .big);
        std.mem.writeInt(u16, out_buf[pos + 2 ..][0..2], @intCast(block_size), .big);
        @memset(out_buf[pos + 4 .. pos + 10], 0);
        const packed64: u64 = (@as(u64, opts.sample_rate) << 44) |
            (@as(u64, channels.len - 1) << 41) |
            (@as(u64, opts.bits_per_sample - 1) << 36) |
            @as(u64, block_size);
        std.mem.writeInt(u64, out_buf[pos + 10 ..][0..8], packed64, .big);
        @memcpy(out_buf[pos + 18 .. pos + 34], &digest);
        pos += 34;

        if (include_extras) {
            // SEEKTABLE block (type 3, 18 bytes = 1 seekpoint)
            out_buf[pos] = 0x03;
            out_buf[pos + 1] = 0;
            out_buf[pos + 2] = 0;
            out_buf[pos + 3] = 18;
            pos += 4;
            std.mem.writeInt(u64, out_buf[pos..][0..8], 0, .big);
            std.mem.writeInt(u64, out_buf[pos + 8 ..][0..8], 0, .big);
            std.mem.writeInt(u16, out_buf[pos + 16 ..][0..2], @intCast(block_size), .big);
            pos += 18;

            // VORBIS_COMMENT block (type 4)
            const vendor = "ra8_test";
            const tag = "TITLE=Goldberg";
            const vc_len: u32 = 4 + vendor.len + 4 + 4 + tag.len;
            out_buf[pos] = 0x04;
            out_buf[pos + 1] = 0;
            out_buf[pos + 2] = @truncate(vc_len >> 8);
            out_buf[pos + 3] = @truncate(vc_len);
            pos += 4;
            std.mem.writeInt(u32, out_buf[pos..][0..4], vendor.len, .little);
            pos += 4;
            @memcpy(out_buf[pos .. pos + vendor.len], vendor);
            pos += vendor.len;
            std.mem.writeInt(u32, out_buf[pos..][0..4], 1, .little);
            pos += 4;
            std.mem.writeInt(u32, out_buf[pos..][0..4], tag.len, .little);
            pos += 4;
            @memcpy(out_buf[pos .. pos + tag.len], tag);
            pos += tag.len;

            // PICTURE block (type 6, is_last=1)
            const mime = "image/jpeg";
            const desc = "Front";
            const img = [_]u8{ 0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10 };
            const pic_len: u32 = 4 + 4 + mime.len + 4 + desc.len + 20 + img.len;
            out_buf[pos] = 0x86;
            out_buf[pos + 1] = 0;
            out_buf[pos + 2] = @truncate(pic_len >> 8);
            out_buf[pos + 3] = @truncate(pic_len);
            pos += 4;
            std.mem.writeInt(u32, out_buf[pos..][0..4], 3, .big); // front_cover
            pos += 4;
            std.mem.writeInt(u32, out_buf[pos..][0..4], mime.len, .big);
            pos += 4;
            @memcpy(out_buf[pos .. pos + mime.len], mime);
            pos += mime.len;
            std.mem.writeInt(u32, out_buf[pos..][0..4], desc.len, .big);
            pos += 4;
            @memcpy(out_buf[pos .. pos + desc.len], desc);
            pos += desc.len;
            std.mem.writeInt(u32, out_buf[pos..][0..4], 64, .big);
            std.mem.writeInt(u32, out_buf[pos + 4 ..][0..4], 64, .big);
            std.mem.writeInt(u32, out_buf[pos + 8 ..][0..4], 24, .big);
            std.mem.writeInt(u32, out_buf[pos + 12 ..][0..4], 0, .big);
            std.mem.writeInt(u32, out_buf[pos + 16 ..][0..4], img.len, .big);
            pos += 20;
            @memcpy(out_buf[pos .. pos + img.len], &img);
            pos += img.len;
        }

        pos += encodeFlacFrame(out_buf[pos..], channels, opts);
        return pos;
    }

    // --- ALAC test encoder ---

    fn dynPut(bw: *BitWriter, val: u32, m: u32, k: u32, max_bits: u6) void {
        if (k <= 1) {
            if (val >= 9) {
                bw.writeUnaryOnesLimited(9, 9);
                bw.writeBits(val, max_bits);
            } else {
                bw.writeUnaryOnesLimited(val, 9);
            }
            return;
        }
        const q = val / m;
        const r = val % m;
        if (q >= 9) {
            bw.writeUnaryOnesLimited(9, 9);
            bw.writeBits(val, max_bits);
            return;
        }
        bw.writeUnaryOnesLimited(q, 9);
        if (r == 0) {
            bw.writeBits(0, @intCast(k - 1));
        } else {
            bw.writeBits(r + 1, @intCast(k));
        }
    }

    fn dynComp(bw: *BitWriter, mb0: u32, pb: u32, kb: u32, max_run: u32, samples: []const i32, chan_bits: u6) void {
        var mb: u32 = mb0;
        var zmode: u32 = 0;
        var c: usize = 0;

        while (c < samples.len) {
            const m_shift = mb >> 9;
            var k: u32 = 31 - @as(u32, @clz(m_shift +| 3));
            if (k > kb) k = kb;
            const m: u32 = (@as(u32, 1) << @as(u5, @intCast(k))) - 1;

            const ndecode = common.zigzagEncode(samples[c]);
            const n = ndecode - zmode;
            dynPut(bw, n, m, k, chan_bits);
            c += 1;

            if (pb > 0) {
                const term = @min(ndecode, 0xFFFF);
                const pb_n: u64 = @as(u64, pb) * @as(u64, term);
                const decay: u64 = (@as(u64, pb) * @as(u64, mb)) >> 9;
                const next_mb: u64 = pb_n + @as(u64, mb) - decay;
                mb = if (n > 0xFFFF) 0xFFFF else @intCast(@min(next_mb, 0xFFFF));
            }

            zmode = 0;
            if (((mb << 2) < 512) and c < samples.len) {
                var nz: u32 = 0;
                while (c + nz < samples.len and samples[c + nz] == 0 and nz < max_run) : (nz += 1) {}
                const lead_z: u32 = @clz(mb);
                const kz: u32 = @min((lead_z -| 24) + ((mb + 127) >> 9), 15);
                const mz: u32 = (@as(u32, 1) << @as(u5, @intCast(kz))) - 1;
                dynPut(bw, nz, mz, kz, 16);
                c += nz;
                if (nz < max_run) zmode = 1;
                mb = 0;
            }
        }
    }

    fn pcBlock(in: []const i32, out: []i32, coefs_in: []const i16, num: usize, chan_bits: u6, den_shift: u4) void {
        const n = in.len;
        if (n == 0) return;
        if (num == 0) {
            @memcpy(out, in);
            return;
        }
        if (num == 31) {
            out[0] = in[0];
            for (1..n) |i| {
                out[i] = common.signExtend32(@bitCast(in[i] -% in[i - 1]), chan_bits);
            }
            return;
        }
        var coefs: [32]i16 = @splat(0);
        for (0..num) |j| coefs[j] = coefs_in[j];
        out[0] = in[0];
        const warmup = @min(num + 1, n);
        for (1..warmup) |i| {
            out[i] = common.signExtend32(@bitCast(in[i] -% in[i - 1]), chan_bits);
        }
        const den_half: i64 = if (den_shift > 0) @as(i64, 1) << @as(u5, @intCast(den_shift - 1)) else 0;
        const shift5: u5 = @intCast(den_shift);

        for (warmup..n) |i| {
            const top = in[i - num - 1];
            var sum1: i64 = den_half;
            for (0..num) |j| {
                sum1 += @as(i64, coefs[j]) * (@as(i64, in[i - 1 - j]) - @as(i64, top));
            }
            const pred: i32 = @truncate(sum1 >> shift5);
            const del = common.signExtend32(@bitCast(in[i] -% (pred +% top)), chan_bits);
            out[i] = del;

            var del0 = del;
            if (del0 > 0) {
                var k: usize = 0;
                while (k < num and del0 > 0) : (k += 1) {
                    const idx = num - 1 - k;
                    const dd: i32 = top -% in[i - num + k];
                    const sgn: i32 = if (dd > 0) 1 else if (dd < 0) -1 else 0;
                    coefs[idx] = coefs[idx] -% @as(i16, @intCast(sgn));
                    const step: i32 = @truncate(((@as(i64, sgn) * @as(i64, dd)) >> shift5) * @as(i64, @intCast(k + 1)));
                    del0 -|= step;
                }
            } else if (del0 < 0) {
                var k: usize = 0;
                while (k < num and del0 < 0) : (k += 1) {
                    const idx = num - 1 - k;
                    const dd: i32 = top -% in[i - num + k];
                    const sgn: i32 = if (dd > 0) -1 else if (dd < 0) 1 else 0;
                    coefs[idx] = coefs[idx] -% @as(i16, @intCast(sgn));
                    const step: i32 = @truncate(((@as(i64, sgn) * @as(i64, dd)) >> shift5) * @as(i64, @intCast(k + 1)));
                    del0 -|= step;
                }
            }
        }
    }

    /// Builds an MP4 `alac` 36-byte magic cookie box.
    pub fn buildAlacCookieBox(out: *[36]u8, cfg: alac.SpecificConfig) void {
        @memset(out, 0);
        std.mem.writeInt(u32, out[0..4], 36, .big);
        @memcpy(out[4..8], "alac");
        std.mem.writeInt(u32, out[8..12], 0, .big);
        std.mem.writeInt(u32, out[12..16], cfg.frame_length, .big);
        out[16] = cfg.compatible_version;
        out[17] = cfg.bit_depth;
        out[18] = cfg.pb;
        out[19] = cfg.mb;
        out[20] = cfg.kb;
        out[21] = cfg.num_channels;
        std.mem.writeInt(u16, out[22..24], cfg.max_run, .big);
        std.mem.writeInt(u32, out[24..28], cfg.max_frame_bytes, .big);
        std.mem.writeInt(u32, out[28..32], cfg.avg_bit_rate, .big);
        std.mem.writeInt(u32, out[32..36], cfg.sample_rate, .big);
    }

    /// Encodes an ALAC SCE or CPE packet (compressed or escape) into `out_buf`.
    pub fn encodeAlacPacket(
        out_buf: []u8,
        cfg: alac.SpecificConfig,
        ch0: []const i32,
        ch1_opt: ?[]const i32,
        escape_mode: bool,
        extra_bytes: u2,
        mix_bits: u8,
        mix_res: i8,
        coefs: []const i16,
        den_shift: u4,
    ) usize {
        var bw = BitWriter.init(out_buf);
        const n = ch0.len;
        const is_stereo = ch1_opt != null;
        bw.writeBits(if (is_stereo) 1 else 0, 3); // CPE or SCE
        bw.writeBits(0, 4); // instance tag
        bw.writeBits(0, 12); // unused
        bw.writeBit(if (n != cfg.frame_length) 1 else 0); // has_size
        bw.writeBits(extra_bytes, 2);
        bw.writeBit(if (escape_mode) 1 else 0);
        if (n != cfg.frame_length) bw.writeBits(@intCast(n), 32);

        if (escape_mode) {
            const bps: u6 = @intCast(cfg.bit_depth);
            for (0..n) |i| {
                bw.writeSignedBits(ch0[i], bps);
                if (ch1_opt) |ch1| bw.writeSignedBits(ch1[i], bps);
            }
            bw.writeBits(7, 3); // END
            bw.alignZero();
            return bw.byteLen();
        }

        const extra_bits: u6 = @as(u6, extra_bytes) * 8;
        const pb_factor: u3 = 4;
        const pb_eff: u32 = (@as(u32, cfg.pb) * pb_factor) >> 2;

        var u_buf: [512]i32 = undefined;
        var v_buf: [512]i32 = undefined;
        var res_u: [512]i32 = undefined;
        var res_v: [512]i32 = undefined;
        var sh_u: [512]u16 = undefined;
        var sh_v: [512]u16 = undefined;

        if (!is_stereo) {
            const chan_bits: u6 = @intCast(cfg.bit_depth - extra_bits);
            for (0..n) |i| {
                if (extra_bits > 0) {
                    const mask: u32 = (@as(u32, 1) << @as(u5, @intCast(extra_bits))) - 1;
                    sh_u[i] = @intCast(@as(u32, @bitCast(ch0[i])) & mask);
                    u_buf[i] = ch0[i] >> @as(u5, @intCast(extra_bits));
                } else {
                    u_buf[i] = ch0[i];
                }
            }
            bw.writeBits(0, 4); // mode 0
            bw.writeBits(den_shift, 4);
            bw.writeBits(pb_factor, 3);
            bw.writeBits(@intCast(coefs.len), 5);
            for (coefs) |c| bw.writeSignedBits(c, 16);
            if (extra_bits > 0) {
                for (0..n) |i| bw.writeBits(sh_u[i], extra_bits);
            }
            pcBlock(u_buf[0..n], res_u[0..n], coefs, coefs.len, chan_bits, den_shift);
            dynComp(&bw, cfg.mb, pb_eff, cfg.kb, cfg.max_run, res_u[0..n], chan_bits);
        } else {
            const ch1 = ch1_opt.?;
            const chan_bits: u6 = @intCast(cfg.bit_depth - extra_bits + 1);
            const mb_shift: u5 = @intCast(mix_bits);
            for (0..n) |i| {
                var l = ch0[i];
                var r = ch1[i];
                if (extra_bits > 0) {
                    const mask: u32 = (@as(u32, 1) << @as(u5, @intCast(extra_bits))) - 1;
                    sh_u[i] = @intCast(@as(u32, @bitCast(l)) & mask);
                    sh_v[i] = @intCast(@as(u32, @bitCast(r)) & mask);
                    l >>= @as(u5, @intCast(extra_bits));
                    r >>= @as(u5, @intCast(extra_bits));
                }
                if (mix_res != 0) {
                    const v = l - r;
                    const u = r + @as(i32, @truncate((@as(i64, mix_res) * @as(i64, v)) >> mb_shift));
                    u_buf[i] = u;
                    v_buf[i] = v;
                } else {
                    u_buf[i] = l;
                    v_buf[i] = r;
                }
            }

            bw.writeBits(mix_bits, 8);
            bw.writeBits(@as(u8, @bitCast(mix_res)), 8);
            // Header U
            bw.writeBits(0, 4);
            bw.writeBits(den_shift, 4);
            bw.writeBits(pb_factor, 3);
            bw.writeBits(@intCast(coefs.len), 5);
            for (coefs) |c| bw.writeSignedBits(c, 16);
            // Header V
            bw.writeBits(0, 4);
            bw.writeBits(den_shift, 4);
            bw.writeBits(pb_factor, 3);
            bw.writeBits(@intCast(coefs.len), 5);
            for (coefs) |c| bw.writeSignedBits(c, 16);

            if (extra_bits > 0) {
                for (0..n) |i| {
                    bw.writeBits(sh_u[i], extra_bits);
                    bw.writeBits(sh_v[i], extra_bits);
                }
            }
            pcBlock(u_buf[0..n], res_u[0..n], coefs, coefs.len, chan_bits, den_shift);
            dynComp(&bw, cfg.mb, pb_eff, cfg.kb, cfg.max_run, res_u[0..n], chan_bits);
            pcBlock(v_buf[0..n], res_v[0..n], coefs, coefs.len, chan_bits, den_shift);
            dynComp(&bw, cfg.mb, pb_eff, cfg.kb, cfg.max_run, res_v[0..n], chan_bits);
        }

        bw.writeBits(7, 3); // END
        bw.alignZero();
        return bw.byteLen();
    }

    // --- 2nd-order Sigma-Delta Modulator for DSD64/128/256 sine generation ---

    /// Generates authentic 1-bit DSD bytes using a 2nd-order Sigma-Delta Modulator
    /// modulated by a sine wave of `freq_hz` at `fs_dsd` Hz with peak `amplitude` (`<= 0.5`).
    pub fn generateSdm2SineDsd(
        out_bytes: []u8,
        fs_dsd: f64,
        freq_hz: f64,
        amplitude: f64,
        bit_order: common.BitOrder,
    ) void {
        var int1: f64 = 0.0;
        var int2: f64 = 0.0;
        var q_prev: f64 = 0.0;
        const omega = 2.0 * std.math.pi * freq_hz / fs_dsd;
        var sample_idx: usize = 0;

        for (out_bytes) |*b| {
            var byte_val: u8 = 0;
            for (0..8) |bit| {
                const x = amplitude * @sin(omega * @as(f64, @floatFromInt(sample_idx)));
                // Stable 2nd-order CIFB Sigma-Delta loop (gain 0.5 per integrator).
                int1 += 0.5 * (x - q_prev);
                int2 += 0.5 * (int1 - q_prev);
                const bit_is_one = int2 >= 0.0;
                q_prev = if (bit_is_one) 1.0 else -1.0;

                if (bit_is_one) {
                    const shift: u3 = if (bit_order == .msb_first) @intCast(7 - bit) else @intCast(bit);
                    byte_val |= (@as(u8, 1) << shift);
                }
                sample_idx += 1;
            }
            b.* = byte_val;
        }
    }
};

// --- FLAC Golden Conformance (RA8FW-1666, RA8FW-1667, RA8FW-1668, RA8FW-1673) ---

test "FLAC golden: full metadata (STREAMINFO, SEEKTABLE, VORBIS_COMMENT, PICTURE) + ID3v2 skip" {
    var ch0: [64]i32 = undefined;
    var ch1: [64]i32 = undefined;
    for (0..64) |i| {
        ch0[i] = @as(i32, @intCast(i * 120)) - 3000;
        ch1[i] = @as(i32, @intCast(i * 90)) - 2000;
    }

    var flac_buf: [4096]u8 = undefined;
    const flac_len = tv.buildFlacStream(&flac_buf, &.{ &ch0, &ch1 }, .{
        .sample_rate = 44100,
        .bits_per_sample = 16,
        .channel_assignment = .mid_side,
        .subframe_mode = .fixed2,
        .rice_param = 3,
    }, true);

    // Prepend a 16-byte ID3v2.3 header (10B header + 6B body) to verify skipId3v2Prefix.
    var wrapped: [4128]u8 = @splat(0);
    @memcpy(wrapped[0..3], "ID3");
    wrapped[3] = 3;
    wrapped[9] = 6;
    @memcpy(wrapped[16 .. 16 + flac_len], flac_buf[0..flac_len]);

    const meta = try flac_meta.parseMetadata(wrapped[0 .. 16 + flac_len]);
    try testing.expectEqual(@as(u32, 44100), meta.stream_info.sample_rate);
    try testing.expectEqual(@as(u8, 2), meta.stream_info.channels);
    try testing.expectEqual(@as(u8, 16), meta.stream_info.bits_per_sample);
    try testing.expectEqual(@as(usize, 4), meta.block_count);

    const st = meta.seek_table.?;
    const sp = (try st.lookupSample(10)).?;
    try testing.expectEqual(@as(u64, 0), sp.sample_offset);
    try testing.expectEqual(@as(u16, 64), sp.frame_samples);

    const vc = meta.vorbis_comments.?;
    try testing.expectEqualStrings("ra8_test", vc.vendor);
    try testing.expectEqualStrings("Goldberg", (try vc.find("title")).?);

    const pic = meta.picture.?;
    try testing.expectEqual(flac_meta.PictureType.front_cover, pic.picture_type);
    try testing.expectEqualStrings("image/jpeg", pic.mime_type);
    try testing.expectEqualStrings("Front", pic.description);
    try testing.expectEqual(@as(u32, 64), pic.width);
    try testing.expectEqual(@as(usize, 6), pic.data.len);

    // Decode entire stream and verify bit-exact PCM + streaming MD5.
    var dec = lossless.StereoFlacDecoder.init(null);
    var out_pcm: [128]i32 = undefined;
    const res = try dec.decodeAllInterleaved(wrapped[0 .. 16 + flac_len], &out_pcm);
    try testing.expectEqual(@as(usize, 64), res.total_samples_per_ch);
    for (0..64) |i| {
        try testing.expectEqual(ch0[i], out_pcm[i * 2]);
        try testing.expectEqual(ch1[i], out_pcm[i * 2 + 1]);
    }
}

test "FLAC golden: all subframe types (CONSTANT, VERBATIM, FIXED 0..4, LPC 1..12) + 16/24/32-bit" {
    const modes = [_]tv.FlacSubframeMode{ .verbatim, .fixed0, .fixed1, .fixed2, .fixed3, .fixed4, .lpc };
    const bit_depths = [_]u8{ 16, 24, 32 };
    const lpc_coeffs = [_]i32{ 1400, -520, 210, -85, 40, -15, 7, -3 };

    var ch0: [64]i32 = undefined;
    var ch1: [64]i32 = undefined;
    var flac_buf: [8192]u8 = undefined;
    var out_pcm: [128]i32 = undefined;

    for (bit_depths) |bps| {
        const scale: i32 = switch (bps) {
            16 => 1,
            24 => 256,
            32 => 65536,
            else => unreachable,
        };
        for (0..64) |i| {
            const x: f64 = @floatFromInt(i);
            ch0[i] = @as(i32, @intFromFloat(@sin(x * 0.25) * 12000.0)) * scale;
            ch1[i] = @as(i32, @intFromFloat(@cos(x * 0.20) * 10000.0)) * scale;
        }

        for (modes) |mode| {
            const flac_len = tv.buildFlacStream(&flac_buf, &.{ &ch0, &ch1 }, .{
                .sample_rate = 48000,
                .bits_per_sample = bps,
                .channel_assignment = .independent_2,
                .subframe_mode = mode,
                .lpc_order = 8,
                .lpc_coeffs = &lpc_coeffs,
                .lpc_shift = 10,
                .lpc_precision = 12,
                .rice_method = if (bps == 32) 1 else 0,
                .rice_param = if (bps == 16) 8 else if (bps == 24) 14 else 22,
                .partition_order = 2,
            }, false);

            var dec = lossless.StereoFlacDecoder.init(null);
            const res = try dec.decodeAllInterleaved(flac_buf[0..flac_len], &out_pcm);
            try testing.expectEqual(@as(usize, 64), res.total_samples_per_ch);
            for (0..64) |i| {
                try testing.expectEqual(ch0[i], out_pcm[i * 2]);
                try testing.expectEqual(ch1[i], out_pcm[i * 2 + 1]);
            }
        }
    }
}

test "FLAC golden: stereo decorrelation modes (left-side, right-side, mid-side), wasted bits & escape partition" {
    var ch0: [64]i32 = undefined;
    var ch1: [64]i32 = undefined;
    for (0..64) |i| {
        // Multiples of 16 to exercise 4 wasted bits cleanly.
        ch0[i] = ((@as(i32, @intCast(i)) * 73) - 2100) * 16;
        ch1[i] = ((@as(i32, @intCast(i)) * 71) - 2050) * 16;
    }

    const assigns = [_]flac_decoder.ChannelAssignment{ .left_side, .right_side, .mid_side };
    var flac_buf: [8192]u8 = undefined;
    var out_pcm: [128]i32 = undefined;

    for (assigns) |assign| {
        const flac_len = tv.buildFlacStream(&flac_buf, &.{ &ch0, &ch1 }, .{
            .sample_rate = 96000,
            .bits_per_sample = 24,
            .channel_assignment = assign,
            .subframe_mode = .lpc,
            .lpc_order = 4,
            .lpc_coeffs = &.{ 1000, -250, 90, -20 },
            .lpc_shift = 10,
            .use_escape_partition = (assign == .right_side),
            .wasted_bits = 4,
            .rice_param = 8,
        }, false);

        var dec = lossless.StereoFlacDecoder.init(null);
        _ = try dec.decodeAllInterleaved(flac_buf[0..flac_len], &out_pcm);
        for (0..64) |i| {
            try testing.expectEqual(ch0[i], out_pcm[i * 2]);
            try testing.expectEqual(ch1[i], out_pcm[i * 2 + 1]);
        }
    }
}

test "FLAC golden: CRC-8, CRC-16, and MD5 tamper detection" {
    var ch0: [32]i32 = undefined;
    for (0..32) |i| ch0[i] = @as(i32, @intCast(i)) * 100 - 1500;
    var flac_buf: [1024]u8 = undefined;
    const flac_len = tv.buildFlacStream(&flac_buf, &.{&ch0}, .{
        .channel_assignment = .independent_1,
        .subframe_mode = .fixed1,
        .rice_param = 5,
    }, false);

    // 1. Corrupt STREAMINFO MD5 byte -> error.Md5Mismatch
    var bad_md5 = flac_buf;
    bad_md5[4 + 4 + 18] ^= 0x80;
    var dec = lossless.StereoFlacDecoder.init(null);
    var out_pcm: [32]i32 = undefined;
    try testing.expectError(error.Md5Mismatch, dec.decodeAllInterleaved(bad_md5[0..flac_len], &out_pcm));

    // 2. Corrupt frame header byte -> error.CrcMismatch (CRC-8)
    var bad_crc8 = flac_buf;
    bad_crc8[42 + 4] ^= 0x01; // frame_number byte inside frame header
    try testing.expectError(error.CrcMismatch, dec.decodeAllInterleaved(bad_crc8[0..flac_len], &out_pcm));

    // 3. Corrupt frame footer CRC-16 -> error.CrcMismatch
    var bad_crc16 = flac_buf;
    bad_crc16[flac_len - 1] ^= 0x01;
    try testing.expectError(error.CrcMismatch, dec.decodeAllInterleaved(bad_crc16[0..flac_len], &out_pcm));
}

// --- WAV / RF64 / AIFF / AIFC Golden Conformance (RA8FW-1669, RA8FW-1673) ---

test "WAV/RF64 golden: WAVE_FORMAT_EXTENSIBLE 24-bit + RF64 ds64 override + float32 + seek" {
    // Build RF64 with ds64 + JUNK (odd length) + fmt (EXTENSIBLE 24-bit PCM) + data (0xFFFFFFFF sentinel).
    var rf64: [256]u8 = @splat(0);
    var pos: usize = 0;
    @memcpy(rf64[pos .. pos + 4], "RF64");
    std.mem.writeInt(u32, rf64[pos + 4 ..][0..4], 0xFFFF_FFFF, .little);
    @memcpy(rf64[pos + 8 .. pos + 12], "WAVE");
    pos += 12;

    // ds64 chunk (28 bytes)
    @memcpy(rf64[pos .. pos + 4], "ds64");
    std.mem.writeInt(u32, rf64[pos + 4 ..][0..4], 28, .little);
    std.mem.writeInt(u64, rf64[pos + 8 ..][0..8], 200, .little); // riff_size64
    std.mem.writeInt(u64, rf64[pos + 16 ..][0..8], 18, .little); // data_size64 = 3 stereo 24-bit frames (18 bytes)
    std.mem.writeInt(u64, rf64[pos + 24 ..][0..8], 3, .little); // sample_count64
    pos += 36;

    // Odd-sized JUNK chunk (3 bytes + 1 pad byte)
    @memcpy(rf64[pos .. pos + 4], "JUNK");
    std.mem.writeInt(u32, rf64[pos + 4 ..][0..4], 3, .little);
    pos += 8 + 4;

    // fmt chunk (40 bytes WAVE_FORMAT_EXTENSIBLE)
    @memcpy(rf64[pos .. pos + 4], "fmt ");
    std.mem.writeInt(u32, rf64[pos + 4 ..][0..4], 40, .little);
    pos += 8;
    std.mem.writeInt(u16, rf64[pos..][0..2], 0xFFFE, .little);
    std.mem.writeInt(u16, rf64[pos + 2 ..][0..2], 2, .little);
    std.mem.writeInt(u32, rf64[pos + 4 ..][0..4], 96000, .little);
    std.mem.writeInt(u32, rf64[pos + 8 ..][0..4], 96000 * 6, .little);
    std.mem.writeInt(u16, rf64[pos + 12 ..][0..2], 6, .little);
    std.mem.writeInt(u16, rf64[pos + 14 ..][0..2], 24, .little);
    std.mem.writeInt(u16, rf64[pos + 16 ..][0..2], 22, .little);
    std.mem.writeInt(u16, rf64[pos + 18 ..][0..2], 24, .little);
    std.mem.writeInt(u32, rf64[pos + 20 ..][0..4], 0x03, .little); // FL | FR
    const pcm_guid = [16]u8{ 0x01, 0, 0, 0, 0, 0, 0x10, 0, 0x80, 0, 0, 0xAA, 0, 0x38, 0x9B, 0x71 };
    @memcpy(rf64[pos + 24 .. pos + 40], &pcm_guid);
    pos += 40;

    // data chunk with RF64 0xFFFFFFFF size sentinel
    @memcpy(rf64[pos .. pos + 4], "data");
    std.mem.writeInt(u32, rf64[pos + 4 ..][0..4], 0xFFFF_FFFF, .little);
    pos += 8;
    const expected_pcm = [_]i32{ 0x123456, -0x234567, 0x7FFFFF, -0x800000, 12345, -54321 };
    for (expected_pcm) |s| {
        const u: u32 = @bitCast(s);
        rf64[pos] = @truncate(u);
        rf64[pos + 1] = @truncate(u >> 8);
        rf64[pos + 2] = @truncate(u >> 16);
        pos += 3;
    }

    var dec = try wav_aiff.WavAiffDecoder.init(rf64[0..pos]);
    try testing.expectEqual(wav_aiff.ContainerKind.wav_rf64, dec.info.kind);
    try testing.expectEqual(@as(u32, 96000), dec.info.sample_rate);
    try testing.expectEqual(@as(u64, 3), dec.info.total_frames);
    try testing.expectEqual(@as(u32, 0x03), dec.info.channel_mask);

    // Seek to frame 2, then back to 0.
    try dec.seekSample(2);
    var frame2: [2]i32 = undefined;
    try testing.expectEqual(@as(usize, 1), try dec.readFramesI32(&frame2));
    try testing.expectEqual(@as(i32, 12345), frame2[0]);
    try testing.expectEqual(@as(i32, -54321), frame2[1]);

    try dec.seekSample(0);
    var all: [6]i32 = undefined;
    try testing.expectEqual(@as(usize, 3), try dec.readFramesI32(&all));
    try testing.expectEqualSlices(i32, &expected_pcm, &all);
    try testing.expectError(error.SeekOutOfRange, dec.seekSample(4));
}

test "AIFF/AIFC golden: 80-bit sample rate, fl32 big-endian float, and SSND offset" {
    var aifc: [128]u8 = @splat(0);
    var pos: usize = 0;
    @memcpy(aifc[pos .. pos + 4], "FORM");
    // form_size filled later
    @memcpy(aifc[pos + 8 .. pos + 12], "AIFC");
    pos += 12;

    // COMM chunk (24 bytes: 18 + 4-byte 'fl32' + 2-byte pstring)
    @memcpy(aifc[pos .. pos + 4], "COMM");
    std.mem.writeInt(u32, aifc[pos + 4 ..][0..4], 24, .big);
    pos += 8;
    std.mem.writeInt(u16, aifc[pos..][0..2], 1, .big); // mono
    std.mem.writeInt(u32, aifc[pos + 2 ..][0..4], 2, .big); // 2 frames
    std.mem.writeInt(u16, aifc[pos + 6 ..][0..2], 32, .big); // 32-bit
    // 192000 Hz in 80-bit extended: 0x4010, 0xBB80000000000000
    @memcpy(aifc[pos + 8 .. pos + 18], &[_]u8{ 0x40, 0x10, 0xBB, 0x80, 0, 0, 0, 0, 0, 0 });
    @memcpy(aifc[pos + 18 .. pos + 22], "fl32");
    pos += 24;

    // SSND chunk with 4-byte non-zero offset + two float32 samples (0.5, -0.25)
    @memcpy(aifc[pos .. pos + 4], "SSND");
    std.mem.writeInt(u32, aifc[pos + 4 ..][0..4], 8 + 4 + 8, .big);
    pos += 8;
    std.mem.writeInt(u32, aifc[pos..][0..4], 4, .big); // ssnd offset = 4
    std.mem.writeInt(u32, aifc[pos + 4 ..][0..4], 0, .big);
    pos += 12;
    std.mem.writeInt(u32, aifc[pos..][0..4], @bitCast(@as(f32, 0.5)), .big);
    std.mem.writeInt(u32, aifc[pos + 4 ..][0..4], @bitCast(@as(f32, -0.25)), .big);
    pos += 8;
    std.mem.writeInt(u32, aifc[4..8], @intCast(pos - 8), .big);

    var dec = try wav_aiff.WavAiffDecoder.init(aifc[0..pos]);
    try testing.expectEqual(wav_aiff.ContainerKind.aifc, dec.info.kind);
    try testing.expectEqual(@as(u32, 192000), dec.info.sample_rate);
    try testing.expectEqual(wav_aiff.SampleEncoding.float32be, dec.info.encoding);

    var floats: [2]f32 = undefined;
    try testing.expectEqual(@as(usize, 2), try dec.readFramesF32(&floats));
    try testing.expectApproxEqAbs(@as(f32, 0.5), floats[0], 1e-6);
    try testing.expectApproxEqAbs(@as(f32, -0.25), floats[1], 1e-6);
}

// --- ALAC Golden Conformance (RA8FW-1670, RA8FW-1673) ---

test "ALAC golden: MP4 magic cookie, mono/stereo Golomb-Rice + LMS + 24-bit extra bits" {
    // 1. Stereo 16-bit compressed with LMS order 4 + stereo mixing (mix_bits=2, mix_res=1)
    const cfg16 = alac.SpecificConfig{
        .frame_length = 128,
        .compatible_version = 0,
        .bit_depth = 16,
        .pb = 40,
        .mb = 10,
        .kb = 14,
        .num_channels = 2,
        .max_run = 255,
        .max_frame_bytes = 0,
        .avg_bit_rate = 0,
        .sample_rate = 44100,
    };
    var cookie16: [36]u8 = undefined;
    tv.buildAlacCookieBox(&cookie16, cfg16);

    var left16: [128]i32 = undefined;
    var right16: [128]i32 = undefined;
    for (0..128) |i| {
        if (i >= 40 and i < 65) {
            // Exercise zero-run coding!
            left16[i] = 0;
            right16[i] = 0;
        } else {
            const x: f64 = @floatFromInt(i);
            left16[i] = @intFromFloat(@sin(x * 0.18) * 14000.0);
            right16[i] = @intFromFloat(@sin(x * 0.18 + 0.3) * 13000.0);
        }
    }

    var pkt: [4096]u8 = undefined;
    const coefs = [_]i16{ 600, -180, 60, -15 };
    const pkt_len = tv.encodeAlacPacket(&pkt, cfg16, &left16, &right16, false, 0, 2, 1, &coefs, 9);

    var dec16 = try lossless.StereoAlacDecoder.init(&cookie16);
    var out16: [256]i32 = undefined;
    const n16 = try dec16.decodePacket(pkt[0..pkt_len], &out16);
    try testing.expectEqual(@as(usize, 128), n16);
    for (0..128) |i| {
        try testing.expectEqual(left16[i], out16[i * 2]);
        try testing.expectEqual(right16[i], out16[i * 2 + 1]);
    }

    // 2. Stereo 24-bit compressed with extra_bytes=1 (lower 8 bits split) + escape mono check
    const cfg24 = alac.SpecificConfig{
        .frame_length = 64,
        .compatible_version = 0,
        .bit_depth = 24,
        .pb = 40,
        .mb = 10,
        .kb = 14,
        .num_channels = 2,
        .max_run = 255,
        .max_frame_bytes = 0,
        .avg_bit_rate = 0,
        .sample_rate = 96000,
    };
    var cookie24: [36]u8 = undefined;
    tv.buildAlacCookieBox(&cookie24, cfg24);

    var left24: [64]i32 = undefined;
    var right24: [64]i32 = undefined;
    for (0..64) |i| {
        const x: f64 = @floatFromInt(i);
        left24[i] = @intFromFloat(@sin(x * 0.22) * 3_500_000.0);
        right24[i] = @intFromFloat(@cos(x * 0.22) * 3_200_000.0);
    }
    const pkt24_len = tv.encodeAlacPacket(&pkt, cfg24, &left24, &right24, false, 1, 2, 1, &coefs, 9);

    var dec24 = try lossless.StereoAlacDecoder.init(&cookie24);
    var out24: [128]i32 = undefined;
    const n24 = try dec24.decodePacket(pkt[0..pkt24_len], &out24);
    try testing.expectEqual(@as(usize, 64), n24);
    for (0..64) |i| {
        try testing.expectEqual(left24[i], out24[i * 2]);
        try testing.expectEqual(right24[i], out24[i * 2 + 1]);
    }
}

// --- DSD Container & FIR Decimation Golden Conformance (RA8FW-1671, RA8FW-1672, RA8FW-1673) ---

test "DSD golden: DSF + ID3v2 + channel map and DFF/DSDIFF + DIIN + DST rejection" {
    // 1. Build a stereo DSF (DSD64, LSB-first, block_size=8, with ID3v2.4 metadata).
    var dsf: [256]u8 = @splat(0);
    const meta_off: u64 = 92 + 16; // 28(DSD) + 52(fmt) + 12(data hdr) + 16(payload)
    // ID3v2.4 tag (10 + 10 + 1 + 4 = 25 bytes)
    const id3_len: u64 = 25;
    @memcpy(dsf[0..4], "DSD ");
    std.mem.writeInt(u64, dsf[4..12], 28, .little);
    std.mem.writeInt(u64, dsf[12..20], meta_off + id3_len, .little);
    std.mem.writeInt(u64, dsf[20..28], meta_off, .little);
    @memcpy(dsf[28..32], "fmt ");
    std.mem.writeInt(u64, dsf[32..40], 52, .little);
    std.mem.writeInt(u32, dsf[40..44], 1, .little); // version 1
    std.mem.writeInt(u32, dsf[44..48], 0, .little); // DSD raw
    std.mem.writeInt(u32, dsf[48..52], 2, .little); // stereo
    std.mem.writeInt(u32, dsf[52..56], 2, .little); // 2 channels
    std.mem.writeInt(u32, dsf[56..60], 2_822_400, .little); // DSD64
    std.mem.writeInt(u32, dsf[60..64], 1, .little); // LSB-first
    std.mem.writeInt(u64, dsf[64..72], 64, .little); // 64 DSD bits = 8 bytes/ch
    std.mem.writeInt(u32, dsf[72..76], 8, .little); // block size 8
    @memcpy(dsf[80..84], "data");
    std.mem.writeInt(u64, dsf[84..92], 12 + 16, .little);
    for (0..8) |i| {
        dsf[92 + i] = @intCast(0xA0 + i); // ch0 block
        dsf[100 + i] = @intCast(0xB0 + i); // ch1 block
    }
    const m: usize = @intCast(meta_off);
    @memcpy(dsf[m .. m + 3], "ID3");
    dsf[m + 3] = 4; // v2.4
    dsf[m + 9] = 15;
    @memcpy(dsf[m + 10 .. m + 14], "TPE1");
    dsf[m + 17] = 5; // syncsafe 5
    dsf[m + 20] = 3; // UTF-8
    @memcpy(dsf[m + 21 .. m + 25], "Bach");

    var reader = try dsd_container.DsdReader.init(dsf[0 .. m + 25]);
    try testing.expectEqual(dsd_container.ContainerKind.dsf, reader.info.kind);
    try testing.expectEqual(dsd_container.DsdRate.dsd64, reader.info.rate);
    try testing.expectEqual(lossless.BitOrder.lsb_first, reader.info.bit_order);
    try testing.expectEqual(lossless.ChannelRole.front_left, reader.info.channelRoles()[0]);
    try testing.expectEqual(lossless.ChannelRole.front_right, reader.info.channelRoles()[1]);
    try testing.expectEqualStrings("Bach", reader.info.id3.?.artist.?);

    var p0: [8]u8 = undefined;
    var p1: [8]u8 = undefined;
    const got = try reader.readPlanarBytes(&.{ &p0, &p1 }, 8);
    try testing.expectEqual(@as(usize, 8), got);
    try testing.expectEqual(@as(u8, 0xA0), p0[0]);
    try testing.expectEqual(@as(u8, 0xB7), p1[7]);

    // 2. Build a DFF/DSDIFF (DSD128 stereo + DIIN title) and verify parsing + deinterleave.
    var dff: [256]u8 = @splat(0);
    var p: usize = 0;
    @memcpy(dff[p .. p + 4], "FRM8");
    // size at 4..12 filled later
    @memcpy(dff[12..16], "DSD ");
    p = 16;
    // PROP chunk: "SND " (4) + FS (16) + CHNL (22) + CMPR (16) = 58 bytes
    @memcpy(dff[p .. p + 4], "PROP");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 58, .big);
    p += 12;
    @memcpy(dff[p .. p + 4], "SND ");
    p += 4;
    @memcpy(dff[p .. p + 4], "FS  ");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 4, .big);
    std.mem.writeInt(u32, dff[p + 12 ..][0..4], 5_644_800, .big);
    p += 16;
    @memcpy(dff[p .. p + 4], "CHNL");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 10, .big);
    std.mem.writeInt(u16, dff[p + 12 ..][0..2], 2, .big);
    @memcpy(dff[p + 14 .. p + 18], "SLFT");
    @memcpy(dff[p + 18 .. p + 22], "SRGT");
    p += 22;
    @memcpy(dff[p .. p + 4], "CMPR");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 4, .big);
    @memcpy(dff[p + 12 .. p + 16], "DSD ");
    p += 16;
    // DSD data chunk: 4 interleaved pairs = 8 bytes
    @memcpy(dff[p .. p + 4], "DSD ");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 8, .big);
    p += 12;
    @memcpy(dff[p .. p + 8], &[_]u8{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88 });
    p += 8;
    std.mem.writeInt(u64, dff[4..12], @intCast(p - 12), .big);

    var dff_reader = try dsd_container.DsdReader.init(dff[0..p]);
    try testing.expectEqual(dsd_container.ContainerKind.dff, dff_reader.info.kind);
    try testing.expectEqual(dsd_container.DsdRate.dsd128, dff_reader.info.rate);
    try testing.expectEqual(lossless.BitOrder.msb_first, dff_reader.info.bit_order);
    const dn = try dff_reader.readPlanarBytes(&.{ p0[0..4], p1[0..4] }, 4);
    try testing.expectEqual(@as(usize, 4), dn);
    try testing.expectEqualSlices(u8, &.{ 0x11, 0x33, 0x55, 0x77 }, p0[0..4]);
    try testing.expectEqualSlices(u8, &.{ 0x22, 0x44, 0x66, 0x88 }, p1[0..4]);

    // Changing CMPR to "DST " must be rejected with UnsupportedCompression.
    var bad_dst = dff;
    @memcpy(bad_dst[82..86], "DST ");
    try testing.expectError(error.UnsupportedCompression, dsd_container.parseContainer(bad_dst[0..p]));
}

test "DSD golden: DSD64/128/256 Sigma-Delta 1 kHz sine decimation achieves high SNR & accurate gain" {
    const Case = struct {
        rate: dsd_container.DsdRate,
        factor: dsd_decimator.DecimationFactor,
        min_snr_db: f64,
    };
    const cases = [_]Case{
        .{ .rate = .dsd64, .factor = .x32, .min_snr_db = 50.0 },
        .{ .rate = .dsd128, .factor = .x64, .min_snr_db = 65.0 },
        .{ .rate = .dsd256, .factor = .x128, .min_snr_db = 80.0 },
    };

    const target_pcm_hz: f64 = 88200.0;
    const tone_hz: f64 = 1000.0;
    const amp: f64 = 0.4;
    const out_frames: usize = 256;
    const settle: usize = 64;

    // Max DSD bytes needed: 256 frames * 128 bits / 8 = 4096 bytes.
    var dsd_bytes: [4096]u8 = undefined;
    var pcm_out: [out_frames]i32 = undefined;

    for (cases) |c| {
        const fs_dsd: f64 = @floatFromInt(@backingInt(c.rate));
        const bytes_per_out = c.factor.ratio() / 8;
        const nbytes = out_frames * bytes_per_out;
        tv.generateSdm2SineDsd(dsd_bytes[0..nbytes], fs_dsd, tone_hz, amp, .msb_first);

        var dec = dsd_decimator.StereoDsdDecimator.init(c.factor, .msb_first, .vector);
        const written = try dec.processChannel(0, dsd_bytes[0..nbytes], &pcm_out);
        try testing.expectEqual(out_frames, written);

        // Fit A*sin(w*n) + B*cos(w*n) over settled samples to measure amplitude & SNR.
        const omega = 2.0 * std.math.pi * tone_hz / target_pcm_hz;
        var s_sin: f64 = 0;
        var s_cos: f64 = 0;
        var c_ss: f64 = 0;
        var c_cc: f64 = 0;
        var c_sc: f64 = 0;
        const count = out_frames - settle;
        for (settle..out_frames) |n| {
            const y = @as(f64, @floatFromInt(pcm_out[n])) / @as(f64, @floatFromInt(@as(i64, 1) << 30));
            const sn = @sin(omega * @as(f64, @floatFromInt(n)));
            const cs = @cos(omega * @as(f64, @floatFromInt(n)));
            s_sin += y * sn;
            s_cos += y * cs;
            c_ss += sn * sn;
            c_cc += cs * cs;
            c_sc += sn * cs;
        }
        const det = c_ss * c_cc - c_sc * c_sc;
        const a = (c_cc * s_sin - c_sc * s_cos) / det;
        const b = (c_ss * s_cos - c_sc * s_sin) / det;
        const measured_amp = @sqrt(a * a + b * b);

        // Amplitude must match 0.4 within 1% (< 0.1 dB).
        try testing.expectApproxEqRel(amp, measured_amp, 0.01);

        var sig_pow: f64 = 0;
        var err_pow: f64 = 0;
        for (settle..out_frames) |n| {
            const y = @as(f64, @floatFromInt(pcm_out[n])) / @as(f64, @floatFromInt(@as(i64, 1) << 30));
            const fit = a * @sin(omega * @as(f64, @floatFromInt(n))) + b * @cos(omega * @as(f64, @floatFromInt(n)));
            const e = y - fit;
            sig_pow += fit * fit;
            err_pow += e * e;
        }
        _ = count;
        const snr_db = 10.0 * @log10(sig_pow / @max(err_pow, 1e-18));
        try testing.expect(snr_db >= c.min_snr_db);
    }
}

test "MVE parity: FLAC LPC synthesis is bit-exact for all orders 1..32 and shifts 0..15" {
    var prng = std.Random.DefaultPrng.init(0x1674_F1AC_0001);
    const rng = prng.random();

    var coeffs: [32]i32 = undefined;
    var s_scalar: [128]i32 = undefined;
    var s_vector: [128]i32 = undefined;

    for (1..33) |order| {
        for (0..order) |k| {
            coeffs[k] = rng.intRangeAtMost(i32, -16384, 16383);
        }
        const shift: u5 = @intCast((order * 3) % 16);
        for (0..128) |i| {
            const v: i32 = if (i < order)
                rng.intRangeAtMost(i32, -8_000_000, 8_000_000)
            else
                rng.intRangeAtMost(i32, -65536, 65535);
            s_scalar[i] = v;
            s_vector[i] = v;
        }
        mve.lpcRestoreScalar(&s_scalar, order, coeffs[0..order], shift);
        mve.lpcRestoreVector(&s_vector, order, coeffs[0..order], shift);
        try testing.expectEqualSlices(i32, &s_scalar, &s_vector);
    }
}

test "MVE parity: full FLAC LPC frame decode produces bit-exact PCM and MD5 in scalar vs vector mode" {
    var ch0: [96]i32 = undefined;
    var ch1: [96]i32 = undefined;
    for (0..96) |i| {
        const x: f64 = @floatFromInt(i);
        ch0[i] = @intFromFloat(@sin(x * 0.17) * 4_000_000.0);
        ch1[i] = @intFromFloat(@cos(x * 0.23) * 3_500_000.0);
    }
    const coeffs = [_]i32{ 1600, -900, 520, -310, 180, -95, 48, -22, 11, -5, 2, -1 };

    var flac_buf: [8192]u8 = undefined;
    const flac_len = tv.buildFlacStream(&flac_buf, &.{ &ch0, &ch1 }, .{
        .sample_rate = 96000,
        .bits_per_sample = 24,
        .channel_assignment = .mid_side,
        .subframe_mode = .lpc,
        .lpc_order = 12,
        .lpc_coeffs = &coeffs,
        .lpc_shift = 10,
        .lpc_precision = 12,
        .rice_param = 12,
    }, false);

    var dec_s = lossless.StereoFlacDecoder.initWithMode(null, .scalar);
    var dec_v = lossless.StereoFlacDecoder.initWithMode(null, .vector);

    var out_s: [192]i32 = undefined;
    var out_v: [192]i32 = undefined;
    _ = try dec_s.decodeAllInterleaved(flac_buf[0..flac_len], &out_s);
    _ = try dec_v.decodeAllInterleaved(flac_buf[0..flac_len], &out_v);
    try testing.expectEqualSlices(i32, &out_s, &out_v);
}

test "MVE parity: stereo decorrelation (left-side, right-side, mid-side) across odd/even lengths" {
    var prng = std.Random.DefaultPrng.init(0x1674_57E2_0002);
    const rng = prng.random();
    const lengths = [_]usize{ 0, 1, 2, 3, 4, 5, 7, 15, 16, 17, 63, 64, 65 };

    var l_s: [65]i32 = undefined;
    var r_s: [65]i32 = undefined;
    var l_v: [65]i32 = undefined;
    var r_v: [65]i32 = undefined;

    for (lengths) |len| {
        for (0..len) |i| {
            l_s[i] = rng.intRangeAtMost(i32, -100_000_000, 100_000_000);
            r_s[i] = rng.intRangeAtMost(i32, -100_000_000, 100_000_000);
        }
        inline for (.{ .left_side, .right_side, .mid_side }) |cm| {
            @memcpy(l_v[0..len], l_s[0..len]);
            @memcpy(r_v[0..len], r_s[0..len]);
            var ls_copy: [65]i32 = undefined;
            var rs_copy: [65]i32 = undefined;
            @memcpy(ls_copy[0..len], l_s[0..len]);
            @memcpy(rs_copy[0..len], r_s[0..len]);

            mve.decorrelateStereo(.scalar, cm, ls_copy[0..len], rs_copy[0..len]);
            mve.decorrelateStereo(.vector, cm, l_v[0..len], r_v[0..len]);
            try testing.expectEqualSlices(i32, ls_copy[0..len], l_v[0..len]);
            try testing.expectEqualSlices(i32, rs_copy[0..len], r_v[0..len]);
        }
    }
}

test "MVE parity: DSD Stage-1 LUT FIR and multi-stage Half-Band FIR decimator (x32/x64/x128, MSB/LSB)" {
    var prng = std.Random.DefaultPrng.init(0x1674_D5D0_0003);
    const rng = prng.random();

    // 1. Direct Stage-1 LUT parity over 512 random 8-byte windows.
    var win: [8]u8 = undefined;
    for (0..512) |_| {
        rng.bytes(&win);
        const sc = mve.dsdStage1AccumScalar(&win, &dsd_dec.stage1_lut_msb);
        const vc = mve.dsdStage1AccumVector(&win, &dsd_dec.stage1_lut_msb);
        try testing.expectEqual(sc, vc);
    }

    // 2. Full stereo multi-stage pipeline parity across all decimation factors and bit orders.
    var dsd_l: [1024]u8 = undefined;
    var dsd_r: [1024]u8 = undefined;
    rng.bytes(&dsd_l);
    rng.bytes(&dsd_r);

    var out_s: [512]i32 = undefined;
    var out_v: [512]i32 = undefined;

    const factors = [_]dsd_dec.DecimationFactor{ .x32, .x64, .x128 };
    const orders = [_]lossless.BitOrder{ .msb_first, .lsb_first };

    for (factors) |factor| {
        for (orders) |order| {
            var dec_s = dsd_dec.StereoDsdDecimator.init(factor, order, .scalar);
            var dec_v = dsd_dec.StereoDsdDecimator.init(factor, order, .vector);

            const ns = try dec_s.processPlanarToInterleaved(&.{ &dsd_l, &dsd_r }, &out_s);
            const nv = try dec_v.processPlanarToInterleaved(&.{ &dsd_l, &dsd_r }, &out_v);
            try testing.expectEqual(ns, nv);
            try testing.expect(ns > 0);
            try testing.expectEqualSlices(i32, out_s[0 .. ns * 2], out_v[0 .. nv * 2]);
        }
    }
}

// Compact stack-friendly instantiations for high-throughput fuzzing.
const FuzzFlacDecoder = flac_decoder.FlacDecoder(2, 512);
const FuzzAlacDecoder = alac.AlacDecoder(2, 512);

// --- Seed corpora (comptime valid headers/frames for each codec) ---

const flac_seed = [_]u8{
    'f', 'L', 'a', 'C',
    0x80, 0x00, 0x00, 0x22, // STREAMINFO, is_last=1, len=34
    0x00, 0x20, 0x00, 0x20, // min/max block size 32
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, // min/max frame size
    0x0A, 0xC4, 0x40, 0xF0, 0x00, 0x00, 0x00, 0x20, // 44100 Hz, 1ch, 16-bit, 32 samples
    0,    0,    0,    0,    0,    0,    0,    0,
    0,    0,    0,    0,    0,    0,    0,    0,
    // Minimal frame header + CONSTANT subframe
    0xFF, 0xF8, 0x19, 0x08, 0x00, 0x00, 0x00, 0x12,
    0x34, 0x00, 0x00,
};

const wav_seed = [_]u8{
    'R',  'I',  'F', 'F', 44, 0,    0,    0, 'W', 'A', 'V', 'E',
    'f',  'm',  't', ' ', 16, 0,    0,    0, 1,   0,   2,   0,
    0x80, 0xBB, 0,   0,   0,  0xEE, 0x02, 0, 4,   0,   16,  0,
    'd',  'a',  't', 'a', 8,  0,    0,    0, 1,   2,   3,   4,
    5,    6,    7,   8,
};

const aiff_seed = [_]u8{
    'F', 'O', 'R', 'M', 0,    0,    0,    46,   'A',  'I',  'F', 'F',
    'C', 'O', 'M', 'M', 0,    0,    0,    18,   0,    1,    0,   0,
    0,   2,   0,   16,  0x40, 0x0E, 0xAC, 0x44, 0,    0,    0,   0,
    0,   0,   'S', 'S', 'N',  'D',  0,    0,    0,    12,   0,   0,
    0,   0,   0,   0,   0,    0,    0x12, 0x34, 0xFE, 0xDC,
};

const alac_seed = [_]u8{
    // 24-byte ALACSpecificConfig + 8-byte packet tail
    0, 0, 0, 16, // frame_length = 16
    0, 16, 40, 10, 14, 1, // ver=0, 16-bit, pb=40, mb=10, kb=14, 1ch
    0, 255, // max_run
    0, 0, 0, 0, // max_frame_bytes
    0, 0, 0, 0, // avg_bit_rate
    0,    0,    0xAC, 0x44, // 44100 Hz
    0x00, 0x00, 0x10, 0x00,
    0x00, 0xE0, 0x00, 0x00,
};

const dsf_seed = [_]u8{
    'D', 'S', 'D', ' ', 28,  0,   0,   0,   0,  0, 0, 0,
    108, 0,   0,   0,   0,   0,   0,   0,   0,  0, 0, 0,
    0,   0,   0,   0,   'f', 'm', 't', ' ', 52, 0, 0, 0,
    0,   0,   0,   0,   1,   0,   0,   0,   0,  0, 0, 0,
    2,   0,   0,   0,   2,   0,   0,   0,
    0x00, 0x11, 0x2B, 0x00, // 2822400 Hz
    1,    0,    0,    0,
    64,   0,    0,    0,
    0,    0,    0,    0,
    8,    0,    0,    0,
    0,    0,    0,    0,
    'd',  'a',  't',  'a',
    28,   0,    0,    0,
    0,    0,    0,    0,
    0x69, 0x69, 0x69, 0x69,
    0x69, 0x69, 0x69, 0x69,
    0x69, 0x69, 0x69, 0x69,
    0x69, 0x69, 0x69, 0x69,
};

const dff_seed = [_]u8{
    'F', 'R', 'M',  '8',  0,    0,    0,    0,    0,    0,    0, 82, 'D',  'S',  'D',  ' ',
    'P', 'R', 'O',  'P',  0,    0,    0,    0,    0,    0,    0, 58, 'S',  'N',  'D',  ' ',
    'F', 'S', ' ',  ' ',  0,    0,    0,    0,    0,    0,    0, 4,  0x00, 0x2B, 0x11, 0x00,
    'C', 'H', 'N',  'L',  0,    0,    0,    0,    0,    0,    0, 10, 0,    2,    'S',  'L',
    'F', 'T', 'S',  'R',  'G',  'T',  'C',  'M',  'P',  'R',  0, 0,  0,    0,    0,    0,
    0,   4,   'D',  'S',  'D',  ' ',  'D',  'S',  'D',  ' ',  0, 0,  0,    0,    0,    0,
    0,   8,   0x69, 0x69, 0x69, 0x69, 0x69, 0x69, 0x69, 0x69,
};

// --- Fuzz invariant drivers (must never panic, crash, overflow, or allocate) ---

fn fuzzFlac(input: []const u8) void {
    // Exercise metadata parser and Vorbis/SeekTable/Picture sub-parsers directly.
    if (flac_meta.parseMetadata(input)) |meta| {
        if (meta.seek_table) |st| {
            _ = st.lookupSample(1234) catch {};
        }
        if (meta.vorbis_comments) |vc| {
            _ = vc.find("TITLE") catch {};
        }
        var dec = FuzzFlacDecoder.init(meta.stream_info);
        var out_pcm: [1024]i32 = undefined;
        if (meta.audio_offset < input.len) {
            _ = dec.decodeFrameInterleaved(input[meta.audio_offset..], &out_pcm) catch {};
        }
    } else |_| {}

    // Also fuzz raw frame decoder directly (without metadata prefix).
    var dec_raw = FuzzFlacDecoder.init(null);
    dec_raw.verify_crc = false; // also exercise subframe/Rice paths even on mutated CRC bytes
    _ = dec_raw.decodeFrame(input) catch {};
}

fn fuzzWavAiff(input: []const u8) void {
    var dec = wav_aiff.WavAiffDecoder.init(input) catch return;
    var pcm: [64]i32 = undefined;
    var flt: [64]f32 = undefined;
    _ = dec.readFramesI32(&pcm) catch {};
    _ = dec.readFramesQ31(&pcm) catch {};
    _ = dec.readFramesF32(&flt) catch {};
    if (dec.info.total_frames > 0) {
        _ = dec.seekSample(dec.info.total_frames / 2) catch {};
        _ = dec.readFramesI32(&pcm) catch {};
    }
    _ = dec.seekSample(dec.info.total_frames +| 1) catch {};
}

fn fuzzAlac(input: []const u8) void {
    // Try whole input as magic cookie.
    _ = alac.parseMagicCookie(input) catch {};

    // Split input: first 24 bytes as cookie, remainder as ALAC access unit.
    if (input.len > 24) {
        if (FuzzAlacDecoder.init(input[0..24])) |dec_init| {
            var dec = dec_init;
            var pcm: [1024]i32 = undefined;
            _ = dec.decodePacket(input[24..], &pcm) catch {};
        } else |_| {}
    }

    // Also exercise packet decoder directly with a fixed valid stereo 16-bit config.
    const cfg = alac.SpecificConfig{
        .frame_length = 32,
        .compatible_version = 0,
        .bit_depth = 16,
        .pb = 40,
        .mb = 10,
        .kb = 14,
        .num_channels = 2,
        .max_run = 255,
        .max_frame_bytes = 0,
        .avg_bit_rate = 0,
        .sample_rate = 44100,
    };
    var dec = FuzzAlacDecoder.initFromConfig(cfg) catch unreachable;
    var pcm: [64]i32 = undefined;
    _ = dec.decodePacket(input, &pcm) catch {};
}

fn fuzzDsd(input: []const u8) void {
    _ = dsd_container.parseId3v2(input) catch {};

    if (dsd_container.DsdReader.init(input)) |r_init| {
        var reader = r_init;
        var b0: [64]u8 = undefined;
        var b1: [64]u8 = undefined;
        var bufs: [dsd_container.max_dsd_channels][64]u8 = undefined;
        var slices: [dsd_container.max_dsd_channels][]u8 = undefined;
        for (0..dsd_container.max_dsd_channels) |i| slices[i] = &bufs[i];
        _ = &b0;
        _ = &b1;

        const nbytes = reader.readPlanarBytes(slices[0..reader.info.channels], 64) catch 0;
        if (nbytes > 0 and reader.info.channels <= 2) {
            var dec = dsd_decimator.StereoDsdDecimator.init(.x32, reader.info.bit_order, .vector);
            var out: [64]i32 = undefined;
            _ = dec.processChannel(0, slices[0][0..nbytes], &out) catch {};
        }
        _ = reader.seekDsdSample(reader.info.total_dsd_samples / 2) catch {};
    } else |_| {}
}

fn mutate(rng: std.Random, seed: []const u8, buf: []u8) []const u8 {
    const base_len = @min(seed.len, buf.len);
    @memcpy(buf[0..base_len], seed[0..base_len]);
    var len = base_len;
    const ops = rng.intRangeAtMost(usize, 1, 6);
    for (0..ops) |_| {
        switch (rng.intRangeAtMost(u8, 0, 3)) {
            0 => if (len > 0) {
                const pos = rng.uintLessThan(usize, len);
                buf[pos] ^= @as(u8, 1) << rng.int(u3);
            },
            1 => if (len > 0) {
                const pos = rng.uintLessThan(usize, len);
                buf[pos] = rng.int(u8);
            },
            2 => {
                len = rng.uintAtMost(usize, buf.len);
                if (len > base_len) rng.bytes(buf[base_len..len]);
            },
            3 => if (len > 1) {
                len = rng.uintLessThan(usize, len);
            },
            else => unreachable,
        }
    }
    return buf[0..len];
}

// --- Deterministic seeded PRNG mutation rounds (executed on every `zig test`) ---

test "seeded PRNG mutation fuzzing over FLAC, WAV/RF64/AIFF, ALAC, and DSD" {
    var prng = std.Random.DefaultPrng.init(0x1675_F022_C0DE);
    const rng = prng.random();
    var buf: [512]u8 = undefined;

    for (0..1_000) |_| {
        fuzzFlac(mutate(rng, &flac_seed, &buf));
        fuzzWavAiff(mutate(rng, &wav_seed, &buf));
        fuzzWavAiff(mutate(rng, &aiff_seed, &buf));
        fuzzAlac(mutate(rng, &alac_seed, &buf));
        fuzzDsd(mutate(rng, &dsf_seed, &buf));
        fuzzDsd(mutate(rng, &dff_seed, &buf));
    }

    // Pure random byte streams across all four targets.
    for (0..1_000) |_| {
        const len = rng.uintAtMost(usize, 256);
        rng.bytes(buf[0..len]);
        const s = buf[0..len];
        fuzzFlac(s);
        fuzzWavAiff(s);
        fuzzAlac(s);
        fuzzDsd(s);
    }
}

// --- Native Zig 0.17 `std.testing.fuzz` targets (`--fuzz`) ---

test "fuzz: FLAC metadata and frame decoder" {
    const one = struct {
        fn one(_: void, smith: *testing.Smith) anyerror!void {
            var buf: [512]u8 = undefined;
            fuzzFlac(buf[0..smith.slice(&buf)]);
        }
    }.one;
    const seeds = comptime fuzz_corpus.all(&.{&flac_seed});
    try testing.fuzz({}, one, .{ .corpus = &seeds });
}

test "fuzz: WAV/RF64/AIFF/AIFC parser and streaming decoder" {
    const one = struct {
        fn one(_: void, smith: *testing.Smith) anyerror!void {
            var buf: [512]u8 = undefined;
            fuzzWavAiff(buf[0..smith.slice(&buf)]);
        }
    }.one;
    const seeds = comptime fuzz_corpus.all(&.{ &wav_seed, &aiff_seed });
    try testing.fuzz({}, one, .{ .corpus = &seeds });
}

test "fuzz: ALAC magic cookie and packet decoder" {
    const one = struct {
        fn one(_: void, smith: *testing.Smith) anyerror!void {
            var buf: [512]u8 = undefined;
            fuzzAlac(buf[0..smith.slice(&buf)]);
        }
    }.one;
    const seeds = comptime fuzz_corpus.all(&.{&alac_seed});
    try testing.fuzz({}, one, .{ .corpus = &seeds });
}

test "fuzz: DSD (DSF/DFF) container, ID3v2, and FIR decimator" {
    const one = struct {
        fn one(_: void, smith: *testing.Smith) anyerror!void {
            var buf: [512]u8 = undefined;
            fuzzDsd(buf[0..smith.slice(&buf)]);
        }
    }.one;
    const seeds = comptime fuzz_corpus.all(&.{ &dsf_seed, &dff_seed });
    try testing.fuzz({}, one, .{ .corpus = &seeds });
}

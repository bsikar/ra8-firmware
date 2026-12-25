//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic lossless bitstream encoders, container builders, and
//! Sigma-Delta DSD modulators used by the golden conformance, MVE parity,
//! and fuzz suites (RA8FW-1673, RA8FW-1674, RA8FW-1675).

const std = @import("std");
const lossless = @import("lossless");
const common = lossless.common;
const flac_crc = lossless.flac_crc;
const flac_decoder = lossless.flac_decoder;
const alac = lossless.alac;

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

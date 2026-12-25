//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig freestanding, zero-heap Apple Lossless (ALAC) magic-cookie parser
//! and adaptive Golomb-Rice / adaptive LMS predictor decoder (RA8FW-1670).

const std = @import("std");
const common = @import("common.zig");
const BitReader = common.BitReader;
const LosslessError = common.LosslessError;

pub const max_alac_channels: usize = 8;
pub const max_alac_frame_length: usize = 4096;

const qb_shift: u5 = 9;
const qb: u32 = 1 << qb_shift;
const mmul_shift: u5 = 2;
const mdn_shift: u5 = 9;
const moff: u32 = 127;
const n_max_mean_clamp: u32 = 0xFFFF;
const n_mean_clamp_val: u32 = 0xFFFF;

pub const ElementTag = enum(u3) {
    sce = 0,
    cpe = 1,
    cce = 2,
    lfe = 3,
    dse = 4,
    pce = 5,
    fil = 6,
    end = 7,
};

/// 24-byte `ALACSpecificConfig` extracted from an MP4 `alac` magic cookie.
pub const SpecificConfig = struct {
    frame_length: u32,
    compatible_version: u8,
    bit_depth: u8,
    pb: u8,
    mb: u8,
    kb: u8,
    num_channels: u8,
    max_run: u16,
    max_frame_bytes: u32,
    avg_bit_rate: u32,
    sample_rate: u32,
};

/// Parses an ALAC magic cookie from raw 24-byte `ALACSpecificConfig`, a 36-byte
/// MP4 `alac` fullbox, or a CoreAudio `frma` + `alac` atom sequence.
pub fn parseMagicCookie(cookie: []const u8) LosslessError!SpecificConfig {
    var payload: []const u8 = cookie;

    // Skip optional QuickTime/CoreAudio `frma` atom (12 bytes: size + "frma" + "alac").
    if (payload.len >= 12 and std.mem.eql(u8, payload[4..8], "frma")) {
        const frma_size = try common.readBeU32(payload, 0);
        if (frma_size < 12 or frma_size > payload.len) return error.InvalidCookie;
        if (!std.mem.eql(u8, payload[8..12], "alac")) return error.InvalidCookie;
        payload = payload[frma_size..];
    }

    // Unwrap MP4 `alac` fullbox (4-byte size + "alac" + 4-byte version/flags + 24-byte config).
    if (payload.len >= 36 and std.mem.eql(u8, payload[4..8], "alac")) {
        const atom_size = try common.readBeU32(payload, 0);
        if (atom_size < 36 or atom_size > payload.len) return error.InvalidCookie;
        const ver_flags = try common.readBeU32(payload, 8);
        if (ver_flags != 0) return error.InvalidCookie;
        payload = payload[12..36];
    } else if (payload.len >= 28 and std.mem.eql(u8, payload[0..4], "alac")) {
        // Version/flags + 24-byte config without outer size.
        const ver_flags = try common.readBeU32(payload, 4);
        if (ver_flags != 0) return error.InvalidCookie;
        payload = payload[8..32];
    }

    if (payload.len < 24) return error.InvalidCookie;

    const cfg = SpecificConfig{
        .frame_length = try common.readBeU32(payload, 0),
        .compatible_version = payload[4],
        .bit_depth = payload[5],
        .pb = payload[6],
        .mb = payload[7],
        .kb = payload[8],
        .num_channels = payload[9],
        .max_run = try common.readBeU16(payload, 10),
        .max_frame_bytes = try common.readBeU32(payload, 12),
        .avg_bit_rate = try common.readBeU32(payload, 16),
        .sample_rate = try common.readBeU32(payload, 20),
    };

    if (cfg.compatible_version != 0) return error.UnsupportedFormat;
    if (cfg.frame_length == 0 or cfg.frame_length > max_alac_frame_length) return error.InvalidBlockSize;
    switch (cfg.bit_depth) {
        16, 20, 24, 32 => {},
        else => return error.InvalidBitDepth,
    }
    if (cfg.kb == 0 or cfg.kb > 31) return error.InvalidCookie;
    if (cfg.num_channels == 0 or cfg.num_channels > max_alac_channels) return error.InvalidChannelCount;
    if (cfg.sample_rate == 0) return error.InvalidSampleRate;
    return cfg;
}

const PredictorHeader = struct {
    mode: u4,
    den_shift: u4,
    pb_factor: u3,
    num: u5,
    coefs: [32]i16,
};

fn readPredictorHeader(br: *BitReader) LosslessError!PredictorHeader {
    const mode: u4 = @intCast(try br.readBits(4));
    const den_shift: u4 = @intCast(try br.readBits(4));
    const pb_factor: u3 = @intCast(try br.readBits(3));
    const num: u5 = @intCast(try br.readBits(5));
    var coefs: [32]i16 = @splat(0);
    for (0..num) |i| {
        coefs[i] = @intCast(try br.readSignedBits(16));
    }
    return .{
        .mode = mode,
        .den_shift = den_shift,
        .pb_factor = pb_factor,
        .num = num,
        .coefs = coefs,
    };
}

inline fn lg3a(x: u32) u32 {
    const v = x +| 3;
    return 31 - @as(u32, @clz(v));
}

fn dynGet(br: *BitReader, m: u32, k: u32, max_bits: u6) LosslessError!u32 {
    const q = try br.readUnaryOnesLimited(9);
    if (q >= 9) {
        return br.readBits(max_bits);
    }
    if (k <= 1) return q;
    const extra_bits: u6 = @intCast(k - 1);
    const v = try br.readBits(extra_bits);
    const rem: u32 = if (v == 0) 0 else ((v << 1) | @as(u32, try br.readBit())) - 1;
    const prod = @mulWithOverflow(q, m);
    if (prod[1] != 0) return error.InvalidResidual;
    const sum = @addWithOverflow(prod[0], rem);
    if (sum[1] != 0) return error.InvalidResidual;
    return sum[0];
}

/// Apple ALAC adaptive Golomb-Rice entropy decoder (`dyn_decomp`).
pub fn dynDecomp(
    br: *BitReader,
    mb0: u32,
    pb: u32,
    kb: u32,
    max_run: u32,
    out: []i32,
    chan_bits: u6,
) LosslessError!void {
    if (chan_bits == 0 or chan_bits > 32) return error.InvalidBitDepth;
    const kb_clamped: u32 = @min(kb, 31);
    var mb: u32 = mb0;
    var zmode: u32 = 0;
    var c: usize = 0;
    const n_samples = out.len;

    while (c < n_samples) {
        const m_shift = mb >> qb_shift;
        var k = lg3a(m_shift);
        if (k > kb_clamped) k = kb_clamped;
        const m: u32 = (@as(u32, 1) << @as(u5, @intCast(k))) - 1;

        const n = try dynGet(br, m, k, chan_bits);
        const ndecode = n +| zmode;
        out[c] = common.zigzagDecode(ndecode);
        c += 1;

        if (pb > 0) {
            const term = @min(ndecode, n_max_mean_clamp);
            const pb_n: u64 = @as(u64, pb) * @as(u64, term);
            const decay: u64 = (@as(u64, pb) * @as(u64, mb)) >> qb_shift;
            const next_mb: u64 = (pb_n + @as(u64, mb)) -| decay;
            mb = if (n > n_max_mean_clamp) n_mean_clamp_val else @intCast(@min(next_mb, n_mean_clamp_val));
        }

        zmode = 0;
        if (((mb << mmul_shift) < qb) and c < n_samples) {
            const lead_z: u32 = @clz(mb);
            const k_zero_raw: u32 = (lead_z -| 24) + ((mb + moff) >> mdn_shift);
            const kz: u32 = @min(k_zero_raw, 15);
            const mz: u32 = (@as(u32, 1) << @as(u5, @intCast(kz))) - 1;
            const nz = try dynGet(br, mz, kz, 16);
            if (nz > n_samples - c) return error.InvalidResidual;
            @memset(out[c .. c + nz], 0);
            c += nz;
            if (nz < max_run) {
                zmode = 1;
            }
            mb = 0;
        }
    }
}

inline fn signOfInt(v: i32) i32 {
    if (v > 0) return 1;
    if (v < 0) return -1;
    return 0;
}

/// Apple ALAC adaptive FIR predictor synthesis (`unpc_block`).
pub fn unpcBlock(
    pc1: []const i32,
    out: []i32,
    coefs_in: []const i16,
    num: usize,
    chan_bits: u6,
    den_shift: u4,
) void {
    const n = @min(pc1.len, out.len);
    if (n == 0 or chan_bits == 0 or chan_bits > 32) return;

    if (num == 0) {
        for (0..n) |i| {
            out[i] = common.signExtend32(@bitCast(pc1[i]), chan_bits);
        }
        return;
    }

    if (num == 31) {
        var prev = common.signExtend32(@bitCast(pc1[0]), chan_bits);
        out[0] = prev;
        for (1..n) |i| {
            prev = common.signExtend32(@bitCast(prev +% pc1[i]), chan_bits);
            out[i] = prev;
        }
        return;
    }

    const order = @min(num, @min(coefs_in.len, @as(usize, 31)));
    var coefs: [32]i16 = @splat(0);
    for (0..order) |j| coefs[j] = coefs_in[j];

    const warmup_end = @min(order + 1, n);
    var prev = common.signExtend32(@bitCast(pc1[0]), chan_bits);
    out[0] = prev;
    for (1..warmup_end) |i| {
        prev = common.signExtend32(@bitCast(prev +% pc1[i]), chan_bits);
        out[i] = prev;
    }

    const den_half: i64 = if (den_shift > 0) @as(i64, 1) << @as(u5, @intCast(den_shift - 1)) else 0;
    const shift5: u5 = @intCast(den_shift);

    var i: usize = order + 1;
    while (i < n) : (i += 1) {
        const top: i32 = out[i - order - 1];
        var sum1: i64 = den_half;
        for (0..order) |j| {
            const diff: i64 = @as(i64, out[i - 1 - j]) - @as(i64, top);
            sum1 += @as(i64, coefs[j]) * diff;
        }
        const del: i32 = pc1[i];
        const pred: i32 = @truncate(sum1 >> shift5);
        out[i] = common.signExtend32(@bitCast(pred +% top +% del), chan_bits);

        var del0: i32 = del;
        if (del0 > 0) {
            var k: usize = 0;
            while (k < order and del0 > 0) : (k += 1) {
                const idx = order - 1 - k;
                const dd: i32 = top -% out[i - order + k];
                const sgn = signOfInt(dd);
                coefs[idx] = coefs[idx] -% @as(i16, @intCast(sgn));
                const prod: i64 = @as(i64, sgn) * @as(i64, dd);
                const step: i32 = @truncate((prod >> shift5) * @as(i64, @intCast(k + 1)));
                del0 -|= step;
            }
        } else if (del0 < 0) {
            var k: usize = 0;
            while (k < order and del0 < 0) : (k += 1) {
                const idx = order - 1 - k;
                const dd: i32 = top -% out[i - order + k];
                const sgn = -signOfInt(dd);
                coefs[idx] = coefs[idx] -% @as(i16, @intCast(sgn));
                const prod: i64 = @as(i64, sgn) * @as(i64, dd);
                const step: i32 = @truncate((prod >> shift5) * @as(i64, @intCast(k + 1)));
                del0 -|= step;
            }
        }
    }
}

/// Zero-heap bounded ALAC access-unit decoder.
pub fn AlacDecoder(comptime max_ch_cfg: usize, comptime max_frame_cfg: usize) type {
    comptime {
        std.debug.assert(max_ch_cfg >= 1 and max_ch_cfg <= max_alac_channels);
        std.debug.assert(max_frame_cfg >= 16 and max_frame_cfg <= max_alac_frame_length);
    }

    return struct {
        const Self = @This();
        pub const max_channels = max_ch_cfg;
        pub const max_frame_length = max_frame_cfg;

        config: SpecificConfig,
        pred_u: [max_frame_length]i32 = undefined,
        pred_v: [max_frame_length]i32 = undefined,
        mix_u: [max_frame_length]i32 = undefined,
        mix_v: [max_frame_length]i32 = undefined,
        shift_u: [max_frame_length]u32 = undefined,
        shift_v: [max_frame_length]u32 = undefined,
        channel_buf: [max_channels][max_frame_length]i32 = undefined,

        pub fn init(cookie: []const u8) LosslessError!Self {
            const cfg = try parseMagicCookie(cookie);
            if (cfg.num_channels > max_channels) return error.InvalidChannelCount;
            if (cfg.frame_length > max_frame_length) return error.InvalidBlockSize;
            return .{ .config = cfg };
        }

        pub fn initFromConfig(cfg: SpecificConfig) LosslessError!Self {
            if (cfg.compatible_version != 0) return error.UnsupportedFormat;
            if (cfg.frame_length == 0 or cfg.frame_length > max_frame_length) return error.InvalidBlockSize;
            switch (cfg.bit_depth) {
                16, 20, 24, 32 => {},
                else => return error.InvalidBitDepth,
            }
            if (cfg.kb == 0 or cfg.kb > 31) return error.InvalidCookie;
            if (cfg.num_channels == 0 or cfg.num_channels > max_channels) return error.InvalidChannelCount;
            if (cfg.sample_rate == 0) return error.InvalidSampleRate;
            return .{ .config = cfg };
        }

        pub fn channelSamples(self: *const Self, ch: usize, count: usize) []const i32 {
            return self.channel_buf[ch][0..count];
        }

        /// Decodes one ALAC access unit into planar `channel_buf` and optional
        /// interleaved `out_pcm`. Returns decoded samples per channel.
        pub fn decodePacket(self: *Self, packet: []const u8, out_interleaved: ?[]i32) LosslessError!usize {
            var br = BitReader.init(packet);
            var ch_idx: usize = 0;
            var out_samples: usize = 0;
            var have_samples = false;

            while (true) {
                const tag: ElementTag = @fromBackingInt(@intCast(try br.readBits(3)));
                switch (tag) {
                    .sce, .lfe => {
                        if (ch_idx + 1 > self.config.num_channels) return error.InvalidChannelCount;
                        const n = try self.decodeSce(&br, ch_idx);
                        if (have_samples and n != out_samples) return error.InvalidBlockSize;
                        out_samples = n;
                        have_samples = true;
                        ch_idx += 1;
                    },
                    .cpe => {
                        if (ch_idx + 2 > self.config.num_channels) return error.InvalidChannelCount;
                        const n = try self.decodeCpe(&br, ch_idx);
                        if (have_samples and n != out_samples) return error.InvalidBlockSize;
                        out_samples = n;
                        have_samples = true;
                        ch_idx += 2;
                    },
                    .dse => {
                        _ = try br.readBits(4); // element_instance_tag
                        const align_flag = try br.readBit();
                        var count: usize = try br.readBits(8);
                        if (count == 255) {
                            count += try br.readBits(8);
                        }
                        if (align_flag == 1) br.alignToByte();
                        try br.skipBits(count * 8);
                    },
                    .fil => {
                        var count: usize = try br.readBits(4);
                        if (count == 15) {
                            count += (try br.readBits(8)) -| 1;
                        }
                        try br.skipBits(count * 8);
                    },
                    .end => break,
                    .cce, .pce => return error.UnsupportedFormat,
                }
            }

            if (!have_samples or ch_idx != self.config.num_channels) return error.InvalidHeader;

            if (out_interleaved) |dst| {
                const needed = out_samples * self.config.num_channels;
                if (dst.len < needed) return error.BufferTooSmall;
                for (0..out_samples) |i| {
                    for (0..self.config.num_channels) |ch| {
                        dst[i * self.config.num_channels + ch] = self.channel_buf[ch][i];
                    }
                }
            }
            return out_samples;
        }

        fn decodeSce(self: *Self, br: *BitReader, ch: usize) LosslessError!usize {
            _ = try br.readBits(4); // instance tag
            const unused_hdr = try br.readBits(12);
            if (unused_hdr != 0) return error.InvalidHeader;
            const has_size = try br.readBit();
            const unused_bytes: u32 = try br.readBits(2);
            const escape_flag = try br.readBit();

            const num_samples: usize = if (has_size == 1)
                @intCast(try br.readBits(32))
            else
                self.config.frame_length;
            if (num_samples == 0 or num_samples > max_frame_length) return error.InvalidBlockSize;

            const extra_bits: u6 = @intCast(unused_bytes * 8);
            if (extra_bits >= self.config.bit_depth) return error.InvalidBitDepth;

            if (escape_flag == 1) {
                const bps: u6 = @intCast(self.config.bit_depth);
                for (0..num_samples) |i| {
                    self.channel_buf[ch][i] = try br.readSignedBits(bps);
                }
                return num_samples;
            }

            const hdr = try readPredictorHeader(br);
            if (extra_bits > 0) {
                for (0..num_samples) |i| {
                    self.shift_u[i] = @intCast(try br.readBits(extra_bits));
                }
            }

            const chan_bits: u6 = @intCast(self.config.bit_depth - extra_bits);
            const pb_eff: u32 = (@as(u32, self.config.pb) * @as(u32, hdr.pb_factor)) >> 2;
            try dynDecomp(
                br,
                self.config.mb,
                pb_eff,
                self.config.kb,
                self.config.max_run,
                self.pred_u[0..num_samples],
                chan_bits,
            );

            if (hdr.mode == 0) {
                unpcBlock(
                    self.pred_u[0..num_samples],
                    self.mix_u[0..num_samples],
                    hdr.coefs[0..hdr.num],
                    hdr.num,
                    chan_bits,
                    hdr.den_shift,
                );
            } else {
                unpcBlock(
                    self.pred_u[0..num_samples],
                    self.pred_u[0..num_samples],
                    &.{},
                    31,
                    chan_bits,
                    0,
                );
                unpcBlock(
                    self.pred_u[0..num_samples],
                    self.mix_u[0..num_samples],
                    hdr.coefs[0..hdr.num],
                    hdr.num,
                    chan_bits,
                    hdr.den_shift,
                );
            }

            const out_bps: u6 = @intCast(self.config.bit_depth);
            if (extra_bits > 0) {
                const sh: u5 = @intCast(extra_bits);
                for (0..num_samples) |i| {
                    const combined: u32 = (@as(u32, @bitCast(self.mix_u[i])) << sh) | @as(u32, self.shift_u[i]);
                    self.channel_buf[ch][i] = common.signExtend32(combined, out_bps);
                }
            } else {
                for (0..num_samples) |i| {
                    self.channel_buf[ch][i] = common.signExtend32(@bitCast(self.mix_u[i]), out_bps);
                }
            }
            return num_samples;
        }

        fn decodeCpe(self: *Self, br: *BitReader, ch0: usize) LosslessError!usize {
            _ = try br.readBits(4); // instance tag
            const unused_hdr = try br.readBits(12);
            if (unused_hdr != 0) return error.InvalidHeader;
            const has_size = try br.readBit();
            const unused_bytes: u32 = try br.readBits(2);
            const escape_flag = try br.readBit();

            const num_samples: usize = if (has_size == 1)
                @intCast(try br.readBits(32))
            else
                self.config.frame_length;
            if (num_samples == 0 or num_samples > max_frame_length) return error.InvalidBlockSize;

            const extra_bits: u6 = @intCast(unused_bytes * 8);
            if (extra_bits >= self.config.bit_depth) return error.InvalidBitDepth;

            if (escape_flag == 1) {
                const bps: u6 = @intCast(self.config.bit_depth);
                for (0..num_samples) |i| {
                    self.channel_buf[ch0][i] = try br.readSignedBits(bps);
                    self.channel_buf[ch0 + 1][i] = try br.readSignedBits(bps);
                }
                return num_samples;
            }

            const mix_bits: u8 = @intCast(try br.readBits(8));
            const mix_res: i8 = @bitCast(@as(u8, @intCast(try br.readBits(8))));
            if (mix_bits > 31) return error.InvalidHeader;

            const hdr_u = try readPredictorHeader(br);
            const hdr_v = try readPredictorHeader(br);

            if (extra_bits > 0) {
                for (0..num_samples) |i| {
                    self.shift_u[i] = @intCast(try br.readBits(extra_bits));
                    self.shift_v[i] = @intCast(try br.readBits(extra_bits));
                }
            }

            const chan_bits_raw: u32 = @as(u32, self.config.bit_depth - extra_bits) + 1;
            if (chan_bits_raw > 32) return error.InvalidBitDepth;
            const chan_bits: u6 = @intCast(chan_bits_raw);

            const pb_u: u32 = (@as(u32, self.config.pb) * @as(u32, hdr_u.pb_factor)) >> 2;
            const pb_v: u32 = (@as(u32, self.config.pb) * @as(u32, hdr_v.pb_factor)) >> 2;

            try dynDecomp(br, self.config.mb, pb_u, self.config.kb, self.config.max_run, self.pred_u[0..num_samples], chan_bits);
            if (hdr_u.mode == 0) {
                unpcBlock(self.pred_u[0..num_samples], self.mix_u[0..num_samples], hdr_u.coefs[0..hdr_u.num], hdr_u.num, chan_bits, hdr_u.den_shift);
            } else {
                unpcBlock(self.pred_u[0..num_samples], self.pred_u[0..num_samples], &.{}, 31, chan_bits, 0);
                unpcBlock(self.pred_u[0..num_samples], self.mix_u[0..num_samples], hdr_u.coefs[0..hdr_u.num], hdr_u.num, chan_bits, hdr_u.den_shift);
            }

            try dynDecomp(br, self.config.mb, pb_v, self.config.kb, self.config.max_run, self.pred_v[0..num_samples], chan_bits);
            if (hdr_v.mode == 0) {
                unpcBlock(self.pred_v[0..num_samples], self.mix_v[0..num_samples], hdr_v.coefs[0..hdr_v.num], hdr_v.num, chan_bits, hdr_v.den_shift);
            } else {
                unpcBlock(self.pred_v[0..num_samples], self.pred_v[0..num_samples], &.{}, 31, chan_bits, 0);
                unpcBlock(self.pred_v[0..num_samples], self.mix_v[0..num_samples], hdr_v.coefs[0..hdr_v.num], hdr_v.num, chan_bits, hdr_v.den_shift);
            }

            const out_bps: u6 = @intCast(self.config.bit_depth);
            const mb_shift: u5 = @intCast(mix_bits);
            for (0..num_samples) |i| {
                const u: i64 = self.mix_u[i];
                const v: i64 = self.mix_v[i];
                var l: i32 = undefined;
                var r: i32 = undefined;
                if (mix_res != 0) {
                    const adj: i64 = (@as(i64, mix_res) * v) >> mb_shift;
                    const l64 = u + v - adj;
                    const r64 = l64 - v;
                    l = @truncate(l64);
                    r = @truncate(r64);
                } else {
                    l = @truncate(u);
                    r = @truncate(v);
                }
                if (extra_bits > 0) {
                    const sh: u5 = @intCast(extra_bits);
                    const lc: u32 = (@as(u32, @bitCast(l)) << sh) | @as(u32, self.shift_u[i]);
                    const rc: u32 = (@as(u32, @bitCast(r)) << sh) | @as(u32, self.shift_v[i]);
                    self.channel_buf[ch0][i] = common.signExtend32(lc, out_bps);
                    self.channel_buf[ch0 + 1][i] = common.signExtend32(rc, out_bps);
                } else {
                    self.channel_buf[ch0][i] = common.signExtend32(@bitCast(l), out_bps);
                    self.channel_buf[ch0 + 1][i] = common.signExtend32(@bitCast(r), out_bps);
                }
            }
            return num_samples;
        }
    };
}

pub const StereoAlacDecoder = AlacDecoder(2, 4096);
pub const StandardAlacDecoder = AlacDecoder(8, 4096);

const testing = std.testing;

test "parseMagicCookie parses raw 24-byte and MP4 alac box cookies" {
    var box: [36]u8 = @splat(0);
    std.mem.writeInt(u32, box[0..4], 36, .big);
    @memcpy(box[4..8], "alac");
    std.mem.writeInt(u32, box[8..12], 0, .big);
    std.mem.writeInt(u32, box[12..16], 4096, .big); // frame_length
    box[16] = 0; // compatible_version
    box[17] = 16; // bit_depth
    box[18] = 40; // pb
    box[19] = 10; // mb
    box[20] = 14; // kb
    box[21] = 2; // channels
    std.mem.writeInt(u16, box[22..24], 255, .big); // max_run
    std.mem.writeInt(u32, box[32..36], 44100, .big); // sample_rate

    const cfg = try parseMagicCookie(&box);
    try testing.expectEqual(@as(u32, 4096), cfg.frame_length);
    try testing.expectEqual(@as(u8, 16), cfg.bit_depth);
    try testing.expectEqual(@as(u8, 2), cfg.num_channels);
    try testing.expectEqual(@as(u32, 44100), cfg.sample_rate);

    const cfg_raw = try parseMagicCookie(box[12..36]);
    try testing.expectEqual(cfg.sample_rate, cfg_raw.sample_rate);
}

test "unpcBlock order-31 differential reconstruction" {
    const residuals = [_]i32{ 100, 10, -5, 20, -30 };
    var out: [5]i32 = undefined;
    unpcBlock(&residuals, &out, &.{}, 31, 16, 0);
    try testing.expectEqualSlices(i32, &.{ 100, 110, 105, 125, 95 }, &out);
}

test "initFromConfig rejects invalid fields and dynDecomp survives large pb/kb" {
    const base_cfg = SpecificConfig{
        .frame_length = 64,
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
    var bad = base_cfg;
    bad.kb = 32;
    try testing.expectError(error.InvalidCookie, StereoAlacDecoder.initFromConfig(bad));
    bad = base_cfg;
    bad.num_channels = 0;
    try testing.expectError(error.InvalidChannelCount, StereoAlacDecoder.initFromConfig(bad));
    bad = base_cfg;
    bad.bit_depth = 12;
    try testing.expectError(error.InvalidBitDepth, StereoAlacDecoder.initFromConfig(bad));

    // Direct dynDecomp call with pb > 512 and kb > 31 must neither underflow nor panic.
    const bytes = [_]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
    var br = BitReader.init(&bytes);
    var out: [4]i32 = @splat(0);
    try dynDecomp(&br, 1024, 1024, 40, 255, &out, 16);
    try testing.expectError(error.InvalidBitDepth, dynDecomp(&br, 10, 40, 14, 255, &out, 0));
}

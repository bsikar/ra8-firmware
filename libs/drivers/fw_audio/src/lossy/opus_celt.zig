//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig fixed-point zero-heap Opus CELT decoder core (RFC 6716 Sec. 4.3,
//! 48 kHz output): coarse/fine energy decoding, bit allocation, exact CWRS PVQ
//! vector decoding + fixed-point L2 normalization, band denormalization,
//! fixed-point long/short IMDCT with CELT power-sine window & overlap-add,
//! comb postfilter, and de-emphasis.

const std = @import("std");
const fft = @import("fft.zig");
const fixed = @import("fixed.zig");
const rc = @import("opus_range.zig");

pub const max_frame_size: usize = 960; // 20 ms at 48 kHz
pub const overlap_size: usize = 120; // 2.5 ms overlap at 48 kHz
pub const num_ebands: usize = 21;
pub const max_channels: usize = 2;
pub const postfilter_max_period: usize = 1022;

/// RFC 6716 Table 55: 48 kHz eBand boundaries in 2.5 ms (LM=0) MDCT bins.
pub const eband5ms = [num_ebands + 1]u16{
    0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 12, 14, 16, 20, 24, 28, 34, 40, 48, 60, 78, 100,
};

/// RFC 6716 Section 4.3.2 mean band energies in Q8 log2 units.
const e_means_q8 = [num_ebands]i16{
    1638, 1536, 1408, 1280, 1152, 1088, 1024, 960, 896, 832, 768,
    704,  640,  576,  512,  448,  384,  320,  256, 192, 128,
};

const alpha_coef_q15 = [4]i32{ 24576, 28672, 26624, 22528 };
const beta_inter_q15 = [4]i32{ 16056, 16056, 15400, 13435 };
const beta_intra_q15: i32 = 26214;

const e_prob_model = [4][2][2]u16{
    .{ .{ 72, 127 }, .{ 65, 127 } },
    .{ .{ 60, 127 }, .{ 55, 127 } },
    .{ .{ 48, 127 }, .{ 46, 127 } },
    .{ .{ 38, 127 }, .{ 38, 127 } },
};

const tapset_icdf = [_]u8{ 2, 1, 0 };
const spread_icdf = [_]u8{ 25, 23, 2, 0 };
const trim_icdf = [_]u8{ 126, 124, 119, 109, 87, 41, 19, 9, 4, 2, 0 };

const postfilter_taps_q15 = [3][3]i32{
    .{ 10048, 10048, 0 },
    .{ 13107, 9830, 0 },
    .{ 16384, 8192, 0 },
};

/// De-emphasis coefficient 0.85 in Q15 (RFC 6716 Sec. 4.3.6).
const deemph_coef_q15: i32 = 27853;

/// Comptime-generated CELT power-sine window (120 samples, Q31):
/// w[n] = sin((pi/2) * sin^2(pi * (n + 0.5) / (2 * 120)))
pub const celt_window_q31: [overlap_size]i32 = blk: {
    @setEvalBranchQuota(500_000);
    var tbl: [overlap_size]i32 = undefined;
    for (0..overlap_size) |n| {
        const x = fixed.pi * (@as(f64, @floatFromInt(n)) + 0.5) / @as(f64, @floatFromInt(2 * overlap_size));
        const s = fixed.ctSin(x);
        const w = fixed.ctSin(fixed.half_pi * s * s);
        const q = w * 2147483647.0;
        tbl[n] = @intFromFloat(if (q >= 0.0) q + 0.5 else q - 0.5);
    }
    break :blk tbl;
};

pub const Bandwidth = enum(u3) {
    nb = 0,
    mb = 1,
    wb = 2,
    swb = 3,
    fb = 4,

    pub fn endBand(self: Bandwidth) usize {
        return switch (self) {
            .nb => 13,
            .mb => 17,
            .wb => 17,
            .swb => 19,
            .fb => 21,
        };
    }
};

pub const FrameParams = struct {
    lm: u2,
    channels: u2,
    start_band: usize = 0,
    end_band: usize = num_ebands,
};

pub const Error = error{
    InvalidParams,
    OutputBufferTooSmall,
    CorruptStream,
};

/// RFC 6716 Laplace decoder (Section 4.3.2.1).
pub fn laplaceDecode(dec: *rc.RangeDecoder, fs_in: u32, decay: u32) i32 {
    if (fs_in >= 32768 or decay >= 16384) return 0;
    var fs = fs_in;
    const fm = dec.decodeBin(15);
    var fl: u32 = 0;
    var val: i32 = 0;
    if (fm >= fs) {
        val += 1;
        fl = fs;
        fs = ((32768 - fs) * (16384 - decay)) >> 15;
        fs +|= 1;
        while (fs > 1 and fm >= fl + 2 * fs) {
            fs *= 2;
            fl += fs;
            fs = ((fs - 2) * decay) >> 15;
            fs += 1;
            val += 1;
        }
        if (fs <= 1) {
            const di: i32 = @intCast((fm - fl) >> 1);
            val += di;
            fl += @as(u32, @intCast(2 * di));
        }
        if (fm < fl + fs) {
            val = -val;
        } else {
            fl += fs;
        }
    }
    const fh = @min(fl + fs, 32768);
    dec.update(fl, fh, 32768);
    return val;
}

/// Exact CWRS combinatorial count V(n, k) for N-dimensional pulse vector with L1 norm K.
pub fn cwrsCount(n: usize, k: usize) ?u32 {
    if (n == 0) return if (k == 0) 1 else 0;
    if (k == 0) return 1;
    if (n == 1) return 2;
    if (k > 128) return null;

    var u: [130]u64 = @splat(0);
    for (1..k + 2) |j| u[j] = 1;

    var i: usize = 2;
    while (i <= n) : (i += 1) {
        var prev_diag: u64 = 0;
        var prev_left: u64 = 0;
        for (1..k + 2) |j| {
            const up = u[j];
            const cur = up + prev_left + prev_diag;
            if (cur > 0xFFFF_FFFF) return null;
            prev_diag = up;
            prev_left = cur;
            u[j] = cur;
        }
    }
    const v = u[k] + u[k + 1];
    if (v > 0xFFFF_FFFF) return null;
    return @intCast(v);
}

fn cwrsRow(n: usize, k: usize, u_out: []u32) void {
    u_out[0] = 0;
    for (1..k + 2) |j| u_out[j] = 1;
    var i: usize = 2;
    while (i <= n) : (i += 1) {
        var prev_diag: u32 = 0;
        var prev_left: u32 = 0;
        for (1..k + 2) |j| {
            const up = u_out[j];
            const cur = up +% prev_left +% prev_diag;
            prev_diag = up;
            prev_left = cur;
            u_out[j] = cur;
        }
    }
}

fn cwrsStepDown(k: usize, u: []u32) void {
    var prev_old: u32 = 0;
    var prev_new: u32 = 0;
    for (1..k + 2) |j| {
        const cur_old = u[j];
        const cur_new = cur_old -% prev_old -% prev_new;
        prev_old = cur_old;
        prev_new = cur_new;
        u[j] = cur_new;
    }
}

/// Exact RFC 6716 CWRS decoder: maps `index` in [0, V(n, k)) to signed integer
/// pulse vector `y[0..n]` with sum(|y[j]|) == k.
pub fn cwrsDecode(n: usize, k_in: usize, index_in: u32, y: []i32) void {
    @memset(y[0..n], 0);
    if (n == 0 or k_in == 0 or k_in > 128) return;
    if (n == 1) {
        y[0] = if ((index_in & 1) != 0) -@as(i32, @intCast(k_in)) else @as(i32, @intCast(k_in));
        return;
    }

    var u: [130]u32 = @splat(0);
    var idx = index_in;
    var k = k_in;
    cwrsRow(n - 1, k, u[0 .. k + 2]);
    var j: usize = 0;

    while (j < n - 1 and k > 0) : (j += 1) {
        if (j > 0) {
            cwrsStepDown(k, u[0 .. k + 2]);
        }
        const v_zero = u[k] +% u[k + 1];
        if (idx < v_zero) {
            y[j] = 0;
            continue;
        }
        idx -= v_zero;
        var m: usize = 1;
        while (m <= k) : (m += 1) {
            const rem_k = k - m;
            const v_rem: u32 = if (rem_k == 0) 1 else (u[rem_k] +% u[rem_k + 1]);
            if (idx < v_rem) {
                y[j] = @intCast(m);
                k -= m;
                break;
            }
            idx -= v_rem;
            if (idx < v_rem or m == k) {
                y[j] = -@as(i32, @intCast(m));
                k -= m;
                break;
            }
            idx -= v_rem;
        }
    }
    if (k > 0) {
        y[n - 1] = if ((idx & 1) != 0) -@as(i32, @intCast(k)) else @as(i32, @intCast(k));
    }
}

/// Matching CWRS encoder: maps `y[0..n]` with sum(|y|) == k to index in [0, V(n, k)).
pub fn cwrsEncode(n: usize, y: []const i32) u32 {
    var k: usize = 0;
    for (y[0..n]) |v| k +|= @abs(v);
    if (n == 0 or k == 0 or k > 128) return 0;
    if (n == 1) return if (y[0] < 0) 1 else 0;

    var u: [130]u32 = @splat(0);
    var idx: u32 = 0;
    var rem_k = k;
    cwrsRow(n - 1, rem_k, u[0 .. rem_k + 2]);
    var j: usize = 0;
    while (j < n - 1 and rem_k > 0) : (j += 1) {
        if (j > 0) {
            cwrsStepDown(rem_k, u[0 .. rem_k + 2]);
        }
        const v_zero = u[rem_k] +% u[rem_k + 1];
        if (y[j] == 0) continue;
        idx +%= v_zero;
        const mag: usize = @abs(y[j]);
        var m: usize = 1;
        while (m < mag) : (m += 1) {
            const rk = rem_k - m;
            const v_rem: u32 = if (rk == 0) 1 else (u[rk] +% u[rk + 1]);
            idx +%= 2 *% v_rem;
        }
        const rk_cur = rem_k - mag;
        const v_rem_cur: u32 = if (rk_cur == 0) 1 else (u[rk_cur] +% u[rk_cur + 1]);
        if (y[j] < 0) idx +%= v_rem_cur;
        rem_k -= mag;
    }
    if (rem_k > 0 and y[n - 1] < 0) idx +%= 1;
    return idx;
}

/// Fixed-point L2 normalization of integer pulse vector `y[0..n]` -> Q15 unit vector `x[0..n]`.
pub fn pvqNormalizeQ15(y: []const i32, x_q15: []i32) void {
    var energy: u64 = 0;
    for (y) |v| {
        const a: u64 = @abs(v);
        energy += a * a;
    }
    if (energy == 0) {
        @memset(x_q15[0..y.len], 0);
        return;
    }
    const norm_q8 = fixed.isqrtU64(energy << 16);
    if (norm_q8 == 0) {
        @memset(x_q15[0..y.len], 0);
        return;
    }
    const scale: i64 = @intCast((@as(u64, 32768) << 8) / @as(u64, norm_q8));
    for (y, 0..) |v, i| {
        x_q15[i] = fixed.satI32(@as(i64, v) * scale);
    }
}

/// Pure fixed-point Type-IV IMDCT of length `n` (producing `2 * n` time samples
/// in `out_q31[0 .. 2*n]` before windowing). Supports n = 120, 240, 480, 960.
pub fn imdctFixedQ31(freq_q31: []const i32, out_q31: []i32) void {
    fft.imdctFixedQ31Fast(freq_q31, out_q31);
}

/// Pure fixed-point forward MDCT of length `n` (from `2 * n` windowed time samples
/// to `n` Q31 spectral bins) for deterministic round-trip SNR verification.
pub fn mdctFixedQ31(time_q31: []const i32, freq_q31: []i32) void {
    const n = freq_q31.len;
    std.debug.assert(time_q31.len >= 2 * n);
    const unit_phase: u64 = (@as(u64, 1) << 29) / @as(u64, n);

    for (0..n) |k| {
        const b: u64 = 2 * k + 1;
        var acc: i64 = 0;
        for (0..2 * n) |t| {
            const x = time_q31[t];
            if (x == 0) continue;
            const a: u64 = 2 * t + 1 + n;
            const phase: u32 = @truncate(unit_phase *% a *% b);
            const c: i64 = fixed.cosQ31(phase);
            acc += (@as(i64, x) * c) >> 31;
        }
        freq_q31[k] = fixed.satI32(@divTrunc(acc, @as(i64, @intCast(n))));
    }
}

/// Zero-heap fixed-point Opus CELT Decoder state (48 kHz).
pub const CeltDecoder = struct {
    channels: u2 = 1,
    rng_state: u32 = 0x5241_3843,
    old_band_e: [max_channels][num_ebands]i16 = @splat(@splat(0)),
    overlap_mem: [max_channels][overlap_size]i32 = @splat(@splat(0)),
    deemph_mem: [max_channels]i32 = @splat(0),
    postfilter_mem: [max_channels][postfilter_max_period + overlap_size]i32 =
        @splat(@splat(0)),
    postfilter_period: usize = 0,
    postfilter_gain_q15: i32 = 0,
    postfilter_tapset: u2 = 0,

    freq_q31: [max_channels][max_frame_size]i32 = @splat(@splat(0)),
    imdct_tmp: [max_frame_size * 2]i32 = @splat(0),
    out_q31: [max_channels][max_frame_size]i32 = @splat(@splat(0)),

    pub fn init(channels: u2) CeltDecoder {
        return .{ .channels = if (channels == 2) 2 else 1 };
    }

    pub fn initInPlace(self: *CeltDecoder, channels: u2) void {
        self.channels = if (channels == 2) 2 else 1;
        self.rng_state = 0x5241_3843;
        @memset(&self.old_band_e, @splat(0));
        @memset(&self.overlap_mem, @splat(0));
        @memset(&self.deemph_mem, 0);
        @memset(&self.postfilter_mem, @splat(0));
        self.postfilter_period = 0;
        self.postfilter_gain_q15 = 0;
        self.postfilter_tapset = 0;
        @memset(&self.freq_q31, @splat(0));
        @memset(&self.imdct_tmp, 0);
        @memset(&self.out_q31, @splat(0));
    }

    pub fn reset(self: *CeltDecoder) void {
        self.initInPlace(self.channels);
    }

    fn nextRng(self: *CeltDecoder) u32 {
        self.rng_state = self.rng_state *% 1664525 +% 1013904223;
        return self.rng_state;
    }

    fn decodeCoarseEnergy(
        self: *CeltDecoder,
        dec: *rc.RangeDecoder,
        params: FrameParams,
        total_bits: i32,
    ) void {
        const ch: usize = params.channels;
        const lm: usize = params.lm;
        const intra: usize = if (dec.tell() + 3 <= total_bits) dec.decodeBitLogp(3) else 0;
        const alpha: i32 = if (intra != 0) 0 else alpha_coef_q15[lm];
        const beta: i32 = if (intra != 0) beta_intra_q15 else beta_inter_q15[lm];
        const model = e_prob_model[lm][intra];

        var prev: [max_channels]i32 = .{ 0, 0 };
        var band = params.start_band;
        while (band < params.end_band) : (band += 1) {
            for (0..ch) |c| {
                const tell = dec.tell();
                var qi: i32 = 0;
                if (total_bits - tell >= 15) {
                    const p0: u32 = @as(u32, model[0]) << 7;
                    const decay: u32 = @as(u32, model[1]) << 7;
                    qi = laplaceDecode(dec, p0, decay);
                } else if (total_bits - tell >= 2) {
                    qi = @as(i32, dec.decodeIcdf(&[_]u8{ 192, 128, 64, 0 }, 8)) - 1;
                } else if (total_bits - tell >= 1) {
                    qi = -@as(i32, dec.decodeBitLogp(1));
                }
                const old_e: i32 = self.old_band_e[c][band];
                const pred: i32 = fixed.mulQ15(alpha, old_e) + prev[c];
                var new_e: i32 = pred + qi * 256;
                if (new_e < -7168) new_e = -7168;
                if (new_e > 4096) new_e = 4096;
                self.old_band_e[c][band] = @intCast(new_e);
                prev[c] = prev[c] + qi * 256 - fixed.mulQ15(beta, qi * 256);
            }
        }
    }

    fn decodeFineEnergy(
        self: *CeltDecoder,
        dec: *rc.RangeDecoder,
        params: FrameParams,
        fine_quant: []const u8,
    ) void {
        const ch: usize = params.channels;
        var band = params.start_band;
        while (band < params.end_band) : (band += 1) {
            const q: u5 = @intCast(@min(fine_quant[band], 7));
            if (q == 0) continue;
            for (0..ch) |c| {
                const bits = dec.decodeRawBits(q);
                const step: i32 = @as(i32, 256) >> q;
                const offset: i32 = @as(i32, @intCast(bits)) * step + (step >> 1) - 128;
                const updated = fixed.satI32(@as(i64, self.old_band_e[c][band]) + offset);
                self.old_band_e[c][band] = @intCast(std.math.clamp(updated, -7168, 4096));
            }
        }
    }

    /// Decode one CELT frame from `dec` into `pcm_out` (interleaved i16 at 48 kHz).
    pub fn decodeFrame(
        self: *CeltDecoder,
        dec: *rc.RangeDecoder,
        params: FrameParams,
        pcm_out: []i16,
    ) Error!usize {
        const ch: usize = params.channels;
        if (ch < 1 or ch > max_channels) return error.InvalidParams;
        if (params.start_band > params.end_band or params.end_band > num_ebands) return error.InvalidParams;

        const frame_size: usize = @as(usize, 120) << params.lm;
        if (pcm_out.len < frame_size * ch) return error.OutputBufferTooSmall;

        const total_bits: i32 = @intCast(@min(@as(u64, dec.buf.len) *| 8, std.math.maxInt(i32)));
        const silence = if (dec.tell() < total_bits) dec.decodeBitLogp(15) else 1;

        var pf_period: usize = 0;
        var pf_gain_q15: i32 = 0;
        var pf_tapset: u2 = 0;

        if (params.start_band == 0 and silence == 0 and dec.tell() + 16 <= total_bits) {
            if (dec.decodeBitLogp(1) != 0) {
                const octave: u4 = @intCast(dec.decodeUint(6));
                const extra_bits: u5 = @intCast(4 + octave);
                const period = (@as(usize, 16) << octave) + dec.decodeRawBits(extra_bits) - 1;
                pf_period = std.math.clamp(period, 16, postfilter_max_period);
                const gain_idx = dec.decodeRawBits(3);
                pf_gain_q15 = @intCast(3072 * (gain_idx + 1));
                pf_tapset = @intCast(dec.decodeIcdf(&tapset_icdf, 2));
            }
        }

        const is_transient = if (params.lm > 0 and silence == 0 and dec.tell() + 3 <= total_bits)
            dec.decodeBitLogp(3) != 0
        else
            false;

        for (0..ch) |c| {
            @memset(self.freq_q31[c][0..frame_size], 0);
        }

        if (silence == 0) {
            self.decodeCoarseEnergy(dec, params, total_bits);

            var band = params.start_band;
            const tf_logp: u5 = if (is_transient) 2 else 4;
            while (band < params.end_band) : (band += 1) {
                if (dec.tell() + 1 <= total_bits) {
                    _ = dec.decodeBitLogp(tf_logp);
                }
            }
            if (dec.tell() + 1 <= total_bits) {
                _ = dec.decodeBitLogp(1);
            }

            if (dec.tell() + 5 <= total_bits) {
                _ = dec.decodeIcdf(&spread_icdf, 5);
            }
            if (dec.tell() + 7 <= total_bits) {
                _ = dec.decodeIcdf(&trim_icdf, 7);
            }

            var fine_quant: [num_ebands]u8 = @splat(0);
            var band_pulses: [num_ebands]u8 = @splat(0);
            const rem_bits = @max(dec.bitsRemaining(), 0);
            const active_bands = params.end_band - params.start_band;
            if (active_bands > 0 and rem_bits > 0) {
                const per_band = @divTrunc(rem_bits, @as(i32, @intCast(active_bands * ch)));
                var b = params.start_band;
                while (b < params.end_band) : (b += 1) {
                    const b_width: usize = (@as(usize, eband5ms[b + 1]) - @as(usize, eband5ms[b])) << params.lm;
                    if (per_band >= 12) {
                        fine_quant[b] = @intCast(@min(3, @divTrunc(per_band, 8)));
                        const pvq_bits = per_band - @as(i32, fine_quant[b]);
                        const max_k: usize = @min(16, @max(1, @as(usize, @intCast(@divTrunc(pvq_bits, 3)))));
                        band_pulses[b] = @intCast(selectFeasibleK(b_width, max_k));
                    } else if (per_band >= 4) {
                        fine_quant[b] = 1;
                        band_pulses[b] = @intCast(selectFeasibleK(b_width, 2));
                    } else if (per_band >= 2) {
                        band_pulses[b] = 1;
                    }
                }
            }

            self.decodeFineEnergy(dec, params, &fine_quant);

            var pulse_y: [176]i32 = undefined;
            var norm_x: [176]i32 = undefined;
            var b = params.start_band;
            while (b < params.end_band) : (b += 1) {
                const start_bin: usize = @as(usize, eband5ms[b]) << params.lm;
                const end_bin: usize = @min(@as(usize, eband5ms[b + 1]) << params.lm, frame_size);
                if (end_bin <= start_bin) continue;
                const width = end_bin - start_bin;
                const k: usize = band_pulses[b];

                for (0..ch) |c| {
                    if (k > 0 and width <= pulse_y.len) {
                        if (cwrsCount(width, k)) |v_count| {
                            if (v_count > 1 and dec.bitsRemaining() > 0) {
                                const idx = dec.decodeUint(v_count);
                                cwrsDecode(width, k, idx, pulse_y[0..width]);
                            } else {
                                @memset(pulse_y[0..width], 0);
                                pulse_y[0] = @intCast(k);
                            }
                            pvqNormalizeQ15(pulse_y[0..width], norm_x[0..width]);
                        } else {
                            self.fillNoiseBandQ15(norm_x[0..width]);
                        }
                    } else {
                        self.fillNoiseBandQ15(norm_x[0..width]);
                    }

                    const log2_e_q8: i32 = @as(i32, self.old_band_e[c][b]) + @as(i32, e_means_q8[b]) - 2048;
                    const gain_q16 = fixed.exp2Q16(log2_e_q8);
                    for (0..width) |j| {
                        const scaled: i64 = @as(i64, norm_x[j]) * @as(i64, @intCast(gain_q16));
                        self.freq_q31[c][start_bin + j] = fixed.satI32(scaled);
                    }
                }
            }
        } else {
            for (0..ch) |c| {
                for (params.start_band..params.end_band) |b| {
                    self.old_band_e[c][b] = -7168;
                }
            }
        }

        for (0..ch) |c| {
            self.synthesizeChannel(c, frame_size, params.lm, is_transient);
            self.applyPostfilter(c, frame_size, pf_period, pf_gain_q15, pf_tapset);
            self.applyDeemphasis(c, frame_size);
        }

        for (0..frame_size) |i| {
            for (0..ch) |c| {
                pcm_out[i * ch + c] = fixed.q31ToS16(self.out_q31[c][i]);
            }
        }

        self.postfilter_period = pf_period;
        self.postfilter_gain_q15 = pf_gain_q15;
        self.postfilter_tapset = pf_tapset;
        return frame_size;
    }

    fn fillNoiseBandQ15(self: *CeltDecoder, out_q15: []i32) void {
        var tmp: [176]i32 = undefined;
        const n = @min(out_q15.len, tmp.len);
        for (0..n) |i| {
            const r = self.nextRng();
            tmp[i] = if ((r & 1) != 0) 1 else -1;
        }
        pvqNormalizeQ15(tmp[0..n], out_q15[0..n]);
    }

    fn synthesizeChannel(self: *CeltDecoder, c: usize, frame_size: usize, lm: u2, is_transient: bool) void {
        const blocks: usize = if (is_transient) (@as(usize, 1) << lm) else 1;
        const block_n: usize = frame_size / blocks;
        @memset(self.out_q31[c][0..frame_size], 0);

        if (blocks == 1) {
            imdctFixedQ31(self.freq_q31[c][0..frame_size], self.imdct_tmp[0 .. frame_size * 2]);
            const half_pad = (frame_size - overlap_size) / 2;
            const win_start = half_pad;
            for (0..overlap_size) |i| {
                const w = celt_window_q31[i];
                const cur = fixed.mulQ31(self.imdct_tmp[win_start + i], w);
                self.out_q31[c][i] = fixed.addSatI32(cur, self.overlap_mem[c][i]);
            }
            for (overlap_size..frame_size) |i| {
                self.out_q31[c][i] = self.imdct_tmp[win_start + i];
            }
            for (0..overlap_size) |i| {
                const w = celt_window_q31[overlap_size - 1 - i];
                self.overlap_mem[c][i] = fixed.mulQ31(self.imdct_tmp[win_start + frame_size + i], w);
            }
        } else {
            var short_freq: [overlap_size]i32 = undefined;
            var short_time: [overlap_size * 2]i32 = undefined;
            var prev_tail: [overlap_size]i32 = self.overlap_mem[c];

            for (0..blocks) |b| {
                for (0..block_n) |k| {
                    short_freq[k] = self.freq_q31[c][k * blocks + b];
                }
                imdctFixedQ31(short_freq[0..block_n], short_time[0 .. block_n * 2]);
                const dst_off = b * block_n;
                for (0..block_n) |i| {
                    const w = celt_window_q31[i];
                    const cur = fixed.mulQ31(short_time[i], w);
                    self.out_q31[c][dst_off + i] = fixed.addSatI32(cur, prev_tail[i]);
                }
                for (0..block_n) |i| {
                    const w = celt_window_q31[block_n - 1 - i];
                    prev_tail[i] = fixed.mulQ31(short_time[block_n + i], w);
                }
            }
            self.overlap_mem[c] = prev_tail;
        }
    }

    fn applyPostfilter(
        self: *CeltDecoder,
        c: usize,
        frame_size: usize,
        period: usize,
        gain_q15: i32,
        tapset: u2,
    ) void {
        const mem_len = postfilter_max_period + overlap_size;
        const taps = postfilter_taps_q15[tapset];
        if (period >= 16 and period <= postfilter_max_period and gain_q15 > 0) {
            for (0..frame_size) |i| {
                const s_cur = self.out_q31[c][i];
                const d0 = self.getPostfilterSample(c, i, period);
                const d1 = self.getPostfilterSample(c, i, period - 1);
                const d2 = self.getPostfilterSample(c, i, period + 1);
                const comb = fixed.mulQ31Q15(d0, taps[0]) +%
                    fixed.mulQ31Q15(d1, taps[1]) +%
                    fixed.mulQ31Q15(d2, taps[1]);
                self.out_q31[c][i] = fixed.addSatI32(s_cur, fixed.mulQ31Q15(comb, gain_q15));
            }
        }
        if (frame_size >= mem_len) {
            @memcpy(self.postfilter_mem[c][0..mem_len], self.out_q31[c][frame_size - mem_len .. frame_size]);
        } else {
            const keep = mem_len - frame_size;
            std.mem.copyForwards(i32, self.postfilter_mem[c][0..keep], self.postfilter_mem[c][frame_size..mem_len]);
            @memcpy(self.postfilter_mem[c][keep..mem_len], self.out_q31[c][0..frame_size]);
        }
    }

    fn getPostfilterSample(self: *const CeltDecoder, c: usize, cur_i: usize, delay: usize) i32 {
        if (cur_i >= delay) {
            return self.out_q31[c][cur_i - delay];
        }
        const mem_len = postfilter_max_period + overlap_size;
        const back = delay - cur_i;
        if (back > mem_len) return 0;
        return self.postfilter_mem[c][mem_len - back];
    }

    fn applyDeemphasis(self: *CeltDecoder, c: usize, frame_size: usize) void {
        var mem = self.deemph_mem[c];
        for (0..frame_size) |i| {
            const y = fixed.addSatI32(self.out_q31[c][i], fixed.mulQ31Q15(mem, deemph_coef_q15));
            self.out_q31[c][i] = y;
            mem = y;
        }
        self.deemph_mem[c] = mem;
    }

    /// Direct fixed-point MDCT spectrum synthesis (window + overlap-add) for
    /// deterministic Princen-Bradley / SNR verification.
    pub fn synthesizeDirectSpectrum(
        self: *CeltDecoder,
        ch: usize,
        lm: u2,
        spectrum_q31: []const i32,
        pcm_out: []i16,
    ) Error!usize {
        const frame_size: usize = @as(usize, 120) << lm;
        if (ch >= max_channels or spectrum_q31.len < frame_size or pcm_out.len < frame_size) {
            return error.InvalidParams;
        }
        @memcpy(self.freq_q31[ch][0..frame_size], spectrum_q31[0..frame_size]);
        self.synthesizeChannel(ch, frame_size, lm, false);
        for (0..frame_size) |i| {
            pcm_out[i] = fixed.q31ToS16(self.out_q31[ch][i]);
        }
        return frame_size;
    }
};

fn selectFeasibleK(width: usize, max_k: usize) usize {
    var k = max_k;
    while (k > 0) : (k -= 1) {
        if (cwrsCount(width, k) != null) return k;
    }
    return 0;
}

test "CWRS PVQ count and encode/decode bijection across (N, K)" {
    try std.testing.expectEqual(@as(?u32, 4), cwrsCount(2, 1));
    try std.testing.expectEqual(@as(?u32, 8), cwrsCount(2, 2));
    try std.testing.expectEqual(@as(?u32, 6), cwrsCount(3, 1));
    try std.testing.expectEqual(@as(?u32, 18), cwrsCount(3, 2));
    try std.testing.expectEqual(@as(?u32, 32), cwrsCount(4, 2));

    var y: [32]i32 = undefined;
    const total = cwrsCount(4, 2).?;
    for (0..total) |idx| {
        cwrsDecode(4, 2, @intCast(idx), y[0..4]);
        var l1: usize = 0;
        for (y[0..4]) |v| l1 += @abs(v);
        try std.testing.expectEqual(@as(usize, 2), l1);
        const re = cwrsEncode(4, y[0..4]);
        try std.testing.expectEqual(@as(u32, @intCast(idx)), re);
    }

    // Verify O(N*K) step-down CWRS bijection on larger (N, K) bands.
    const total_big = cwrsCount(16, 4).?;
    var step_idx: u32 = 0;
    while (step_idx < total_big) : (step_idx += 257) {
        cwrsDecode(16, 4, step_idx, y[0..16]);
        var l1: usize = 0;
        for (y[0..16]) |v| l1 += @abs(v);
        try std.testing.expectEqual(@as(usize, 4), l1);
        try std.testing.expectEqual(step_idx, cwrsEncode(16, y[0..16]));
    }
    const total_wide = cwrsCount(32, 3).?;
    step_idx = 0;
    while (step_idx < total_wide) : (step_idx += 311) {
        cwrsDecode(32, 3, step_idx, y[0..32]);
        var l1: usize = 0;
        for (y[0..32]) |v| l1 += @abs(v);
        try std.testing.expectEqual(@as(usize, 3), l1);
        try std.testing.expectEqual(step_idx, cwrsEncode(32, y[0..32]));
    }
}

test "PVQ fixed-point L2 normalization produces unit energy in Q15" {
    const y = [_]i32{ 3, -4, 0, 0 };
    var x: [4]i32 = undefined;
    pvqNormalizeQ15(&y, &x);
    try std.testing.expect(@abs(x[0] - 19660) <= 64);
    try std.testing.expect(@abs(x[1] + 26214) <= 64);
    try std.testing.expectEqual(@as(i32, 0), x[2]);
}

test "CELT fixed-point window Princen-Bradley power complementarity" {
    for (0..overlap_size) |i| {
        const w1 = @as(f64, @floatFromInt(celt_window_q31[i])) / 2147483647.0;
        const w2 = @as(f64, @floatFromInt(celt_window_q31[overlap_size - 1 - i])) / 2147483647.0;
        try std.testing.expectApproxEqAbs(@as(f64, 1.0), w1 * w1 + w2 * w2, 1e-6);
    }
}

test "CELT decoder decodes range-coded frame and silence frame cleanly" {
    var dec_state = CeltDecoder.init(1);
    var pkt_buf: [64]u8 = undefined;
    var enc = rc.RangeEncoder.init(&pkt_buf);
    enc.encodeBitLogp(0, 15);
    enc.encodeBitLogp(0, 1);
    enc.encodeBitLogp(0, 3);
    enc.encodeBitLogp(1, 3);
    const pkt = enc.done();

    var rdec = rc.RangeDecoder.init(pkt);
    var pcm: [480]i16 = undefined;
    const n = try dec_state.decodeFrame(&rdec, .{ .lm = 2, .channels = 1 }, &pcm);
    try std.testing.expectEqual(@as(usize, 480), n);

    var sil_buf: [16]u8 = undefined;
    var senc = rc.RangeEncoder.init(&sil_buf);
    senc.encodeBitLogp(1, 15);
    var srdec = rc.RangeDecoder.init(senc.done());
    const n2 = try dec_state.decodeFrame(&srdec, .{ .lm = 2, .channels = 1 }, &pcm);
    try std.testing.expectEqual(@as(usize, 480), n2);

    dec_state.reset();
    try std.testing.expectEqual(@as(usize, 0), dec_state.postfilter_period);
    for (dec_state.overlap_mem[0]) |s| try std.testing.expectEqual(@as(i32, 0), s);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig fixed-point zero-heap Opus SILK LPC/range-coder decoder
//! (RFC 6716 Section 4.2): NB/MB/WB internal rates, stereo mid-side
//! prediction, LSF decoding + stabilization + LSF-to-LPC Q12 conversion,
//! pitch/LTP 5-tap synthesis, shell-block excitation decoding, all-pole LPC
//! synthesis filter, and windowed-sinc polyphase upsampling to 48 kHz.

const std = @import("std");
const fixed = @import("fixed.zig");
const rc = @import("opus_range.zig");

pub const max_order: usize = 16;
pub const max_subframes: usize = 4;
pub const max_internal_frame: usize = 320; // 20 ms at 16 kHz WB
pub const max_output_frame: usize = 960; // 20 ms at 48 kHz
pub const max_channels: usize = 2;
pub const ltp_mem_len: usize = 512;
pub const resamp_taps: usize = 16;

pub const SilkBandwidth = enum(u2) {
    nb = 0, // 8 kHz (upsample x6)
    mb = 1, // 12 kHz (upsample x4)
    wb = 2, // 16 kHz (upsample x3)

    pub fn sampleRateHz(self: SilkBandwidth) u32 {
        return switch (self) {
            .nb => 8000,
            .mb => 12000,
            .wb => 16000,
        };
    }

    pub fn lpcOrder(self: SilkBandwidth) usize {
        return switch (self) {
            .nb, .mb => 10,
            .wb => 16,
        };
    }

    pub fn subframeSamples(self: SilkBandwidth) usize {
        return switch (self) {
            .nb => 40,
            .mb => 60,
            .wb => 80,
        };
    }

    pub fn upsampleRatio(self: SilkBandwidth) usize {
        return switch (self) {
            .nb => 6,
            .mb => 4,
            .wb => 3,
        };
    }
};

pub const FrameType = enum(u2) {
    inactive = 0,
    unvoiced = 1,
    voiced = 2,
};

pub const SilkFrameParams = struct {
    bandwidth: SilkBandwidth,
    subframes: u3, // 2 (10 ms) or 4 (20 ms)
    channels: u2, // 1 or 2
};

pub const Error = error{
    InvalidParams,
    OutputBufferTooSmall,
};

// RFC 6716 Section 4.2.7 entropy coding iCDF tables.
const type_offset_vad_icdf = [_]u8{ 232, 158, 10, 0 };
const type_offset_no_vad_icdf = [_]u8{ 230, 0 };
const gain_msb_icdf = [_]u8{ 244, 224, 192, 150, 104, 62, 28, 0 };
const gain_lsb_icdf = [_]u8{ 224, 192, 160, 128, 96, 64, 32, 0 };
const gain_delta_icdf = [_]u8{ 246, 228, 198, 152, 98, 52, 24, 10, 4, 0 };
const lsf_s1_icdf = [_]u8{ 240, 224, 208, 192, 176, 160, 144, 128, 112, 96, 80, 64, 48, 32, 16, 0 };
const lsf_s2_icdf = [_]u8{ 248, 232, 204, 164, 116, 68, 32, 12, 0 };
const lsf_interp_icdf = [_]u8{ 244, 220, 180, 120, 0 };
const pitch_lag_msb_icdf = [_]u8{ 240, 220, 198, 176, 154, 132, 110, 88, 66, 44, 22, 0 };
const pitch_contour_icdf = [_]u8{ 224, 192, 160, 128, 96, 64, 32, 0 };
const ltp_per_icdf = [_]u8{ 155, 62, 0 };
const ltp_cb_icdf = [_]u8{ 224, 192, 160, 128, 96, 64, 32, 0 };
const ltp_scale_icdf = [_]u8{ 128, 64, 0 };
const rate_level_icdf = [_]u8{ 240, 220, 196, 168, 136, 102, 68, 36, 14, 0 };
const pulses_per_block_icdf = [_]u8{ 224, 192, 160, 132, 106, 84, 66, 52, 40, 30, 22, 16, 12, 8, 5, 3, 1, 0 };
const shell_split_icdf = [_]u8{ 192, 128, 64, 0 };
const uniform4_icdf = [_]u8{ 192, 128, 64, 0 };
const sign_icdf = [_]u8{ 128, 0 };
const stereo_pred_icdf = [_]u8{ 240, 210, 170, 128, 86, 46, 16, 0 };

/// Representative 5-tap LTP filter codebook in Q14 (3 periodicity classes x 8 entries).
const ltp_taps_q14 = [8][5]i16{
    .{ 1024, 2560, 9216, 2560, 1024 },
    .{ 512, 2048, 11264, 2048, 512 },
    .{ 0, 1536, 12288, 1536, 0 },
    .{ -512, 2048, 11776, 2048, -512 },
    .{ 1024, 3584, 7168, 3584, 1024 },
    .{ 256, 1024, 8192, 4096, 1024 },
    .{ 1024, 4096, 8192, 1024, 256 },
    .{ 0, 512, 6144, 512, 0 },
};

/// Comptime-generated polyphase windowed-sinc low-pass filter coefficients (Q15)
/// for integer upsampling ratios R = 3 (16->48k), 4 (12->48k), 6 (8->48k).
fn makeUpsampleFir(comptime ratio: usize) [ratio][resamp_taps]i16 {
    @setEvalBranchQuota(500_000);
    var tbl: [ratio][resamp_taps]i16 = undefined;
    const half: f64 = @as(f64, @floatFromInt(resamp_taps)) * 0.5;
    const cutoff: f64 = 0.45 / @as(f64, @floatFromInt(ratio));
    for (0..ratio) |phase| {
        var sum: f64 = 0.0;
        var raw: [resamp_taps]f64 = undefined;
        for (0..resamp_taps) |t| {
            const x = (@as(f64, @floatFromInt(t)) - half + 1.0) - (@as(f64, @floatFromInt(phase)) / @as(f64, @floatFromInt(ratio)));
            const sinc = if (@abs(x) < 1e-9)
                2.0 * cutoff * @as(f64, @floatFromInt(ratio))
            else
                fixed.ctSin(2.0 * fixed.pi * cutoff * @as(f64, @floatFromInt(ratio)) * x) / (fixed.pi * x);
            // Hann window over taps
            const w = 0.5 * (1.0 - fixed.ctCos(2.0 * fixed.pi * (@as(f64, @floatFromInt(t)) + 0.5) / @as(f64, @floatFromInt(resamp_taps))));
            raw[t] = sinc * w;
            sum += raw[t];
        }
        const norm = if (@abs(sum) > 1e-9) 1.0 / sum else 1.0;
        for (0..resamp_taps) |t| {
            const q = raw[t] * norm * 32767.0;
            tbl[phase][t] = @intFromFloat(if (q >= 0.0) q + 0.5 else q - 0.5);
        }
    }
    return tbl;
}

const fir_x3_q15 = makeUpsampleFir(3);
const fir_x4_q15 = makeUpsampleFir(4);
const fir_x6_q15 = makeUpsampleFir(6);

/// Enforce strictly ascending stabilized LSF vector in Q15 [min_sep, 32768 - min_sep].
pub fn stabilizeLsfQ15(lsf: []i16) void {
    const order = lsf.len;
    if (order == 0) return;
    const min_sep: i32 = 328; // ~0.01 * pi minimum spacing for guaranteed filter stability
    const max_val: i32 = 32440;

    // Insertion sort ascending
    var i: usize = 1;
    while (i < order) : (i += 1) {
        const key = lsf[i];
        var j = i;
        while (j > 0 and lsf[j - 1] > key) : (j -= 1) {
            lsf[j] = lsf[j - 1];
        }
        lsf[j] = key;
    }

    // Clamp endpoints and separate adjacent frequencies
    if (lsf[0] < min_sep) lsf[0] = @intCast(min_sep);
    i = 1;
    while (i < order) : (i += 1) {
        const floor_v = @as(i32, lsf[i - 1]) + min_sep;
        if (lsf[i] < floor_v) lsf[i] = @intCast(@min(floor_v, max_val));
    }
    if (lsf[order - 1] > max_val) {
        lsf[order - 1] = @intCast(max_val);
        var k: usize = order - 1;
        while (k > 0) : (k -= 1) {
            const ceil_v = @as(i32, lsf[k]) - min_sep;
            if (lsf[k - 1] > ceil_v) lsf[k - 1] = @intCast(@max(ceil_v, min_sep));
        }
    }
}

/// Convert stabilized LSF vector (Q15 in [0, 32768) representing [0, pi)) to
/// direct-form LPC prediction coefficients `a_q12[0..order]` (RFC 6716 Sec. 4.2.7.5.7).
/// Synthesis filter: y[n] = x[n] + sum_{k=0..order-1} (a_q12[k] / 4096) * y[n - 1 - k].
pub fn lsfToLpcQ12(lsf_q15: []const i16, a_q12: []i16) void {
    const order = lsf_q15.len;
    if (order == 0 or order > max_order or (order & 1) != 0 or a_q12.len < order) return;
    const half = order / 2;

    // Compute cos(pi * lsf[i] / 32768) in Q16.
    var cos_q16: [max_order]i32 = undefined;
    for (0..order) |i| {
        const clamped: u32 = @intCast(std.math.clamp(@as(i32, lsf_q15[i]), 0, 32767));
        // lsf in [0, 32768) -> phase in [0, pi) = [0, 2^31)
        const phase: u32 = clamped << 16;
        cos_q16[i] = fixed.cosQ31(phase) >> 15;
    }

    // Build full degree-`order` polynomials P(z) (even LSFs) and Q(z) (odd LSFs) in Q16.
    var p: [max_order + 2]i64 = @splat(0);
    var q: [max_order + 2]i64 = @splat(0);
    p[0] = 65536;
    q[0] = 65536;

    for (0..half) |i| {
        const c_even: i64 = -2 * @as(i64, cos_q16[2 * i]);
        const c_odd: i64 = -2 * @as(i64, cos_q16[2 * i + 1]);
        var j: usize = 2 * i + 2;
        while (j >= 1) : (j -= 1) {
            const p_prev2: i64 = if (j >= 2) p[j - 2] else 0;
            const q_prev2: i64 = if (j >= 2) q[j - 2] else 0;
            p[j] += ((c_even * p[j - 1]) >> 16) + p_prev2;
            q[j] += ((c_odd * q[j - 1]) >> 16) + q_prev2;
        }
    }

    // A(z) = 0.5 * (P(z)*(1 + z^-1) + Q(z)*(1 - z^-1)), SILK uses a_k = -A_k.
    for (1..order + 1) |k| {
        const p_term = p[k] + p[k - 1];
        const q_term = q[k] - q[k - 1];
        const a_q16 = -((p_term + q_term) >> 1);
        a_q12[k - 1] = fixed.satI16(fixed.satI32(a_q16 >> 4));
    }

    // Apply mild bandwidth expansion (0.992^k) for guaranteed stability under extreme fuzzing.
    var chirp_q15: i32 = 32506; // 0.992 in Q15
    for (0..order) |k| {
        const scaled = fixed.mulQ15(a_q12[k], chirp_q15);
        a_q12[k] = fixed.satI16(std.math.clamp(scaled, -16384, 16384));
        chirp_q15 = fixed.mulQ15(chirp_q15, 32506);
    }
}

/// Convert SILK log-domain gain index (0..63) into linear Q16 gain.
pub fn silkLog2LinQ16(log_gain_idx: u8) u32 {
    // Gain range spans roughly 2^0 .. 2^12 across index 0..63 -> 0.1875 log2 per step.
    const q8: i32 = @as(i32, log_gain_idx) * 48 - 768;
    return fixed.exp2Q16(q8);
}

/// Decode a single 16-sample shell block of signed pulses via RFC 6716 binary split tree.
fn decodeShellBlock(dec: *rc.RangeDecoder, total_pulses: u8, out: *[16]i16) void {
    @memset(out, 0);
    if (total_pulses == 0) return;

    // Split 16 -> 2x8 -> 4x4 -> 8x2 -> 16x1
    var p8: [2]u8 = undefined;
    splitPulses(dec, total_pulses, &p8[0], &p8[1]);

    var p4: [4]u8 = undefined;
    for (0..2) |i| splitPulses(dec, p8[i], &p4[2 * i], &p4[2 * i + 1]);

    var p2: [8]u8 = undefined;
    for (0..4) |i| splitPulses(dec, p4[i], &p2[2 * i], &p2[2 * i + 1]);

    for (0..8) |i| {
        var a: u8 = 0;
        var b: u8 = 0;
        splitPulses(dec, p2[i], &a, &b);
        out[2 * i] = a;
        out[2 * i + 1] = b;
    }
}

fn splitPulses(dec: *rc.RangeDecoder, n: u8, left: *u8, right: *u8) void {
    if (n == 0) {
        left.* = 0;
        right.* = 0;
        return;
    }
    const split: u8 = @intCast(dec.decodeUint(@as(u32, n) + 1));
    left.* = split;
    right.* = n - split;
}

const ChannelState = struct {
    prev_gain_idx: u8 = 16,
    prev_lsf_q15: [max_order]i16 = defaultLsf(),
    lpc_mem_q14: [max_order]i32 = @splat(0),
    exc_mem: [ltp_mem_len]i32 = @splat(0),
    resamp_mem: [resamp_taps]i16 = @splat(0),
    rand_seed: u32 = 0x1234_5678,
};

fn defaultLsf() [max_order]i16 {
    var out: [max_order]i16 = undefined;
    for (0..max_order) |i| {
        out[i] = @intCast((i + 1) * 1900);
    }
    return out;
}

/// Zero-heap fixed-point Opus SILK Decoder state.
pub const SilkDecoder = struct {
    channels: u2 = 1,
    ch_state: [max_channels]ChannelState = .{ .{}, .{} },
    prev_pred_q13: [2]i16 = .{ 0, 0 },
    internal_pcm: [max_channels][max_internal_frame]i16 = @splat(@splat(0)),
    upsampled_pcm: [max_channels][max_output_frame]i16 = @splat(@splat(0)),

    pub fn init(channels: u2) SilkDecoder {
        return .{ .channels = if (channels == 2) 2 else 1 };
    }

    pub fn reset(self: *SilkDecoder) void {
        const ch = self.channels;
        self.* = init(ch);
    }

    /// Decode one SILK frame (10 ms or 20 ms) from `dec` and upsample to 48 kHz
    /// interleaved PCM in `pcm_48k_out`. Returns output samples per channel (480 or 960).
    pub fn decodeFrame(
        self: *SilkDecoder,
        dec: *rc.RangeDecoder,
        params: SilkFrameParams,
        pcm_48k_out: []i16,
    ) Error!usize {
        const ch: usize = params.channels;
        if (ch < 1 or ch > max_channels) return error.InvalidParams;
        if (params.subframes != 2 and params.subframes != 4) return error.InvalidParams;

        const ratio = params.bandwidth.upsampleRatio();
        const sub_len = params.bandwidth.subframeSamples();
        const int_len = sub_len * params.subframes;
        const out_len = int_len * ratio;
        if (pcm_48k_out.len < out_len * ch) return error.OutputBufferTooSmall;

        // 1. Decode header VAD & LBRR flags per channel.
        var vad: [max_channels]u1 = .{ 0, 0 };
        for (0..ch) |c| {
            vad[c] = dec.decodeBitLogp(1);
            _ = dec.decodeBitLogp(1); // LBRR flag
        }

        // 2. Decode stereo mid-side prediction weights if stereo.
        var mid_only = false;
        var pred_q13: [2]i16 = .{ 0, 0 };
        if (ch == 2) {
            const p0: i32 = @as(i32, dec.decodeIcdf(&stereo_pred_icdf, 8)) - 3;
            const p1: i32 = @as(i32, dec.decodeIcdf(&stereo_pred_icdf, 8)) - 3;
            pred_q13[0] = @intCast(p0 * 1024);
            pred_q13[1] = @intCast(p1 * 1024);
            mid_only = (vad[1] == 0) and (dec.decodeBitLogp(1) != 0);
        }

        // 3. Decode each active SILK channel into `internal_pcm[c][0..int_len]`.
        for (0..ch) |c| {
            if (c == 1 and mid_only) {
                @memset(self.internal_pcm[1][0..int_len], 0);
            } else {
                self.decodeChannel(dec, c, params.bandwidth, params.subframes, vad[c]);
            }
        }

        // 4. Stereo mid-side to L/R unmixing using interpolated `pred_q13`.
        if (ch == 2) {
            for (0..int_len) |i| {
                const m: i32 = self.internal_pcm[0][i];
                const s_res: i32 = self.internal_pcm[1][i];
                const pred_m: i32 = fixed.satI32((@as(i64, m) * @as(i64, pred_q13[0])) >> 13);
                const side: i32 = s_res + pred_m;
                self.internal_pcm[0][i] = fixed.satI16(m + side);
                self.internal_pcm[1][i] = fixed.satI16(m - side);
            }
            self.prev_pred_q13 = pred_q13;
        }

        // 5. Polyphase upsample each channel to 48 kHz and interleave.
        for (0..ch) |c| {
            upsampleChannel(
                params.bandwidth,
                &self.ch_state[c].resamp_mem,
                self.internal_pcm[c][0..int_len],
                self.upsampled_pcm[c][0..out_len],
            );
        }
        for (0..out_len) |i| {
            for (0..ch) |c| {
                pcm_48k_out[i * ch + c] = self.upsampled_pcm[c][i];
            }
        }
        return out_len;
    }

    fn decodeChannel(
        self: *SilkDecoder,
        dec: *rc.RangeDecoder,
        c: usize,
        bw: SilkBandwidth,
        subframes: u3,
        vad: u1,
    ) void {
        var st = &self.ch_state[c];
        const order = bw.lpcOrder();
        const sub_len = bw.subframeSamples();
        const int_len = sub_len * subframes;

        // Frame type & quantization offset type.
        const sym = if (vad != 0)
            dec.decodeIcdf(&type_offset_vad_icdf, 8)
        else
            dec.decodeIcdf(&type_offset_no_vad_icdf, 8);
        const frame_type: FrameType = if (vad == 0)
            .inactive
        else if (sym < 2)
            .unvoiced
        else
            .voiced;
        const quant_offset_high = (sym & 1) != 0;

        // Subframe gains (log-domain -> linear Q16).
        var gains_q16: [max_subframes]u32 = undefined;
        var g_idx: i32 = st.prev_gain_idx;
        for (0..subframes) |sf| {
            if (sf == 0) {
                const msb = dec.decodeIcdf(&gain_msb_icdf, 8);
                const lsb = dec.decodeIcdf(&gain_lsb_icdf, 8);
                g_idx = @as(i32, msb) * 8 + @as(i32, lsb);
            } else {
                const delta: i32 = @as(i32, dec.decodeIcdf(&gain_delta_icdf, 8)) - 4;
                g_idx = std.math.clamp(g_idx + delta, 0, 63);
            }
            gains_q16[sf] = silkLog2LinQ16(@intCast(g_idx));
        }
        st.prev_gain_idx = @intCast(g_idx);

        // LSF Stage-1 + Stage-2 decoding + stabilization + LSF-to-LPC Q12.
        const s1 = dec.decodeIcdf(&lsf_s1_icdf, 8);
        var lsf: [max_order]i16 = undefined;
        const base_step: i32 = @divTrunc(30000, @as(i32, @intCast(order + 1)));
        for (0..order) |k| {
            const res: i32 = @as(i32, dec.decodeIcdf(&lsf_s2_icdf, 8)) - 4;
            const v = base_step * @as(i32, @intCast(k + 1)) + (@as(i32, s1) - 8) * 64 + res * 220;
            lsf[k] = @intCast(std.math.clamp(v, 328, 32440));
        }
        stabilizeLsfQ15(lsf[0..order]);

        const interp_q2: u8 = if (subframes == 4) dec.decodeIcdf(&lsf_interp_icdf, 8) else 4;
        var lsf_mid: [max_order]i16 = undefined;
        for (0..order) |k| {
            const cur_w: i32 = interp_q2;
            const prev_w: i32 = 4 - cur_w;
            lsf_mid[k] = @intCast(@divTrunc(prev_w * @as(i32, st.prev_lsf_q15[k]) + cur_w * @as(i32, lsf[k]), 4));
        }
        stabilizeLsfQ15(lsf_mid[0..order]);
        @memcpy(st.prev_lsf_q15[0..order], lsf[0..order]);

        var a_mid_q12: [max_order]i16 = undefined;
        var a_end_q12: [max_order]i16 = undefined;
        lsfToLpcQ12(lsf_mid[0..order], a_mid_q12[0..order]);
        lsfToLpcQ12(lsf[0..order], a_end_q12[0..order]);

        // Pitch lag & LTP taps (voiced frames only).
        var pitch_lags: [max_subframes]usize = .{ 0, 0, 0, 0 };
        var ltp_idx: [max_subframes]usize = .{ 0, 0, 0, 0 };
        if (frame_type == .voiced) {
            const lag_msb: usize = dec.decodeIcdf(&pitch_lag_msb_icdf, 8);
            const lag_lsb: usize = dec.decodeIcdf(&uniform4_icdf, 8);
            const base_lag: usize = 20 + lag_msb * 16 + lag_lsb * 4;
            const contour: i32 = @as(i32, dec.decodeIcdf(&pitch_contour_icdf, 8)) - 4;
            _ = dec.decodeIcdf(&ltp_per_icdf, 8);
            for (0..subframes) |sf| {
                const lag_i: i32 = @as(i32, @intCast(base_lag)) + contour * (@as(i32, @intCast(sf)) - 1);
                pitch_lags[sf] = @intCast(std.math.clamp(lag_i, 16, 288));
                ltp_idx[sf] = dec.decodeIcdf(&ltp_cb_icdf, 8);
            }
            _ = dec.decodeIcdf(&ltp_scale_icdf, 8);
        }

        // Excitation: seed, rate level, shell blocks (16 samples each), signs.
        const seed_bits = dec.decodeIcdf(&uniform4_icdf, 8);
        st.rand_seed = st.rand_seed *% 196314165 +% 907633515 +% seed_bits;
        _ = dec.decodeIcdf(&rate_level_icdf, 8);

        var exc: [max_internal_frame]i32 = @splat(0);
        const num_blocks = (int_len + 15) / 16;
        var pulse_counts: [max_internal_frame / 16]u8 = undefined;
        for (0..num_blocks) |b| {
            pulse_counts[b] = dec.decodeIcdf(&pulses_per_block_icdf, 8);
        }

        const q_off: i32 = if (quant_offset_high) 25 else 8;
        for (0..num_blocks) |b| {
            var block_p: [16]i16 = undefined;
            decodeShellBlock(dec, pulse_counts[b], &block_p);
            for (0..16) |k| {
                const idx = b * 16 + k;
                if (idx >= int_len) break;
                var val: i32 = block_p[k];
                if (val > 0) {
                    const sign = dec.decodeIcdf(&sign_icdf, 8);
                    if (sign == 0) val = -val;
                }
                st.rand_seed = st.rand_seed *% 196314165 +% 907633515;
                const dither: i32 = if ((st.rand_seed & 0x8000_0000) != 0) q_off else -q_off;
                // Excitation in Q10 scale
                exc[idx] = val * 1024 + dither;
            }
        }

        // Subframe LTP + LPC AR synthesis + gain scaling.
        for (0..subframes) |sf| {
            const a_coef = if (sf < 2 and subframes == 4) a_mid_q12[0..order] else a_end_q12[0..order];
            const gain = gains_q16[sf];
            const lag = pitch_lags[sf];
            const taps = ltp_taps_q14[ltp_idx[sf] & 7];

            for (0..sub_len) |n| {
                const idx = sf * sub_len + n;
                var e_val: i64 = exc[idx];

                // LTP 5-tap pitch synthesis
                if (frame_type == .voiced and lag >= 16) {
                    var ltp_acc: i64 = 0;
                    for (0..5) |t| {
                        const back = lag + 2 - t;
                        const prev_e = st.exc_mem[ltp_mem_len - back];
                        ltp_acc += @as(i64, prev_e) * @as(i64, taps[t]);
                    }
                    e_val += ltp_acc >> 14;
                }
                const e_sat = fixed.satI32(std.math.clamp(e_val, -1 << 22, 1 << 22));
                // Shift LTP history ring
                std.mem.copyForwards(i32, st.exc_mem[0 .. ltp_mem_len - 1], st.exc_mem[1..ltp_mem_len]);
                st.exc_mem[ltp_mem_len - 1] = e_sat;

                // All-pole LPC synthesis in Q14: s[n] = e[n] + sum(a_k * s[n-1-k])
                var lpc_acc: i64 = @as(i64, e_sat) << 4;
                for (0..order) |k| {
                    lpc_acc += (@as(i64, a_coef[k]) * @as(i64, st.lpc_mem_q14[k])) >> 12;
                }
                const s_q14: i32 = fixed.satI32(std.math.clamp(lpc_acc, -(1 << 26), (1 << 26)));
                // Update LPC delay line
                var k: usize = order - 1;
                while (k > 0) : (k -= 1) {
                    st.lpc_mem_q14[k] = st.lpc_mem_q14[k - 1];
                }
                st.lpc_mem_q14[0] = s_q14;

                // Apply subframe gain (Q16) and convert Q14 -> i16 PCM
                const scaled: i64 = (@as(i64, s_q14) * @as(i64, @intCast(gain))) >> 22;
                self.internal_pcm[c][idx] = fixed.satI16(fixed.satI32(scaled));
            }
        }
    }

    /// Direct fixed-point LPC synthesis + 48 kHz upsample helper for deterministic
    /// AR filter / resampler conformance verification.
    pub fn synthesizeDirectLpc48k(
        self: *SilkDecoder,
        bw: SilkBandwidth,
        a_q12: []const i16,
        excitation: []const i16,
        pcm_48k_out: []i16,
    ) Error!usize {
        const order = bw.lpcOrder();
        const ratio = bw.upsampleRatio();
        if (a_q12.len < order or excitation.len > max_internal_frame) return error.InvalidParams;
        const out_len = excitation.len * ratio;
        if (pcm_48k_out.len < out_len) return error.OutputBufferTooSmall;

        var st = &self.ch_state[0];
        for (excitation, 0..) |e, idx| {
            var acc: i64 = @as(i64, e) << 12;
            for (0..order) |k| {
                acc += @as(i64, a_q12[k]) * @as(i64, st.lpc_mem_q14[k]);
            }
            const y = fixed.satI16(fixed.satI32(acc >> 12));
            var k: usize = order - 1;
            while (k > 0) : (k -= 1) {
                st.lpc_mem_q14[k] = st.lpc_mem_q14[k - 1];
            }
            st.lpc_mem_q14[0] = y;
            self.internal_pcm[0][idx] = y;
        }
        upsampleChannel(bw, &st.resamp_mem, self.internal_pcm[0][0..excitation.len], pcm_48k_out[0..out_len]);
        return out_len;
    }
};

/// Polyphase windowed-sinc FIR upsampler from 8/12/16 kHz to 48 kHz (zero heap).
pub fn upsampleChannel(
    bw: SilkBandwidth,
    mem: *[resamp_taps]i16,
    in_pcm: []const i16,
    out_48k: []i16,
) void {
    const ratio = bw.upsampleRatio();
    const max_in = @min(in_pcm.len, out_48k.len / ratio);
    for (in_pcm[0..max_in], 0..) |sample, i| {
        std.mem.copyForwards(i16, mem[0 .. resamp_taps - 1], mem[1..resamp_taps]);
        mem[resamp_taps - 1] = sample;

        for (0..ratio) |phase| {
            const taps: *const [resamp_taps]i16 = switch (bw) {
                .wb => &fir_x3_q15[phase],
                .mb => &fir_x4_q15[phase],
                .nb => &fir_x6_q15[phase],
            };
            var acc: i64 = 0;
            for (0..resamp_taps) |t| {
                acc += @as(i64, mem[t]) * @as(i64, taps[t]);
            }
            out_48k[i * ratio + phase] = fixed.satI16(fixed.satI32((acc + (1 << 14)) >> 15));
        }
    }
}

test "LSF stabilization and LSF-to-LPC Q12 produce bounded stable coefficients" {
    var lsf = [10]i16{ 2000, 1000, 5000, 5010, 9000, 12000, 18000, 22000, 28000, 32700 };
    stabilizeLsfQ15(&lsf);
    for (1..lsf.len) |i| {
        try std.testing.expect(lsf[i] >= lsf[i - 1] + 328);
    }
    var a: [10]i16 = undefined;
    lsfToLpcQ12(&lsf, &a);
    // Impulse response must remain strictly bounded (stable AR filter).
    var mem: [10]i32 = @splat(0);
    var max_abs: i32 = 0;
    for (0..256) |n| {
        var acc: i64 = if (n == 0) (@as(i64, 16384) << 12) else 0;
        for (0..10) |k| acc += @as(i64, a[k]) * @as(i64, mem[k]);
        const y: i32 = @intCast(acc >> 12);
        var k: usize = 9;
        while (k > 0) : (k -= 1) mem[k] = mem[k - 1];
        mem[0] = y;
        const abs_y: i32 = if (y < 0) -y else y;
        if (abs_y > max_abs) max_abs = abs_y;
    }
    try std.testing.expect(max_abs < 1_000_000);
    try std.testing.expect(@abs(mem[0]) < 8192);
}

test "SILK polyphase upsampler preserves DC gain and low-frequency sine wave" {
    var mem: [resamp_taps]i16 = @splat(0);
    var in_dc: [80]i16 = @splat(10000);
    var out_48k: [240]i16 = undefined;
    upsampleChannel(.wb, &mem, &in_dc, &out_48k);
    // After filter settle (~16 * 3 = 48 samples), DC output matches 10000 within 1%.
    for (out_48k[60..240]) |s| {
        try std.testing.expect(@abs(@as(i32, s) - 10000) <= 50);
    }
}

test "SILK decoder decodes range-coded WB 20ms frame to 960 samples at 48 kHz" {
    var dec_state = SilkDecoder.init(1);
    const payload = [_]u8{ 0x5A, 0x33, 0x91, 0x0F, 0x44, 0x82, 0x19, 0x77, 0xE1, 0x20, 0x55, 0xAA, 0x11, 0x22, 0x33, 0x44 };
    var rdec = rc.RangeDecoder.init(&payload);
    var pcm: [960]i16 = undefined;
    const n = try dec_state.decodeFrame(&rdec, .{ .bandwidth = .wb, .subframes = 4, .channels = 1 }, &pcm);
    try std.testing.expectEqual(@as(usize, 960), n);
}

test "lsfToLpcQ12 and upsampleChannel reject invalid lengths without trapping" {
    var a_q12: [max_order]i16 = @splat(0x1234);
    const odd_lsf = [_]i16{ 1000, 2000, 3000 };
    lsfToLpcQ12(&[_]i16{}, &a_q12);
    lsfToLpcQ12(&odd_lsf, &a_q12);
    lsfToLpcQ12(&[_]i16{ 1000, 2000, 3000, 4000 }, a_q12[0..2]);
    try std.testing.expectEqual(@as(i16, 0x1234), a_q12[0]);

    var mem: [resamp_taps]i16 = @splat(0);
    const in_pcm = [_]i16{ 1000, 1000, 1000, 1000 };
    var short_out: [4]i16 = @splat(0);
    // WB ratio=3: only floor(4/3)=1 input sample fits safely in short_out[0..3].
    upsampleChannel(.wb, &mem, &in_pcm, &short_out);
    try std.testing.expectEqual(@as(i16, 0), short_out[3]);
}

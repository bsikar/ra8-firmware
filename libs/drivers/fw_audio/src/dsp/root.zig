//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public API root for `fw_audio` audiophile DSP subsystem (RA8FW-1686..1694):
//! - `biquad` (RA8FW-1687): 64-bit f64 & Q31 biquad filter bank, 10-band
//!   parametric EQ, shelves, Butterworth & Linkwitz-Riley crossovers
//! - `mve_kernels` (RA8FW-1688): Cortex-M85 Helium MVE / `@Vector` vectorized
//!   EQ, gain, mix, and FIR MAC kernels with bit-exact scalar parity
//! - `resampler` (RA8FW-1689): Polyphase Kaiser-windowed sinc FIR resampler
//!   (44.1 to 192 kHz, >120 dB stopband attenuation)
//! - `crossfeed` (RA8FW-1690): Bauer (BS2B) & Meier stereo crossfeed DSP
//! - `loudness` (RA8FW-1691): EBU R128 / ITU-R BS.1770-4 / ReplayGain 2.0
//!   track/album loudness analyzer, 4x true-peak detector & limiting pre-amp
//! - `dither` (RA8FW-1692): Bit-perfect TPDF, high-pass TPDF, and F-weighted
//!   noise-shaped dithering for 32/24/16-bit PCM output
//! - `gapless` (RA8FW-1693): Zero-drop gapless playback pipeline & codec-switching
//!   ring buffer with exact MP3/AAC/Opus delay & trailing-padding trim
//! - `bench` (RA8FW-1694): Freestanding THD+N, frequency-response, and throughput
//!   analysis primitives
//!
//! Pure freestanding Zig, zero heap allocation, zero C/ABI shims.

const std = @import("std");

pub const biquad = @import("biquad.zig");
pub const mve_kernels = @import("mve_kernels.zig");
pub const resampler = @import("resampler.zig");
pub const crossfeed = @import("crossfeed.zig");
pub const loudness = @import("loudness.zig");
pub const dither = @import("dither.zig");
pub const gapless = @import("gapless.zig");
pub const bench = @import("bench.zig");

// Top-level convenience re-exports for downstream `fw_audio` wiring.
pub const CoeffsF64 = biquad.CoeffsF64;
pub const CoeffsQ31 = biquad.CoeffsQ31;
pub const BiquadF64 = biquad.BiquadF64;
pub const BiquadQ31 = biquad.BiquadQ31;
pub const StereoBiquadF64 = biquad.StereoBiquadF64;
pub const StereoBiquadQ31 = biquad.StereoBiquadQ31;
pub const ParametricEq10F64 = biquad.ParametricEq10F64;
pub const ParametricEq10Q31 = biquad.ParametricEq10Q31;
pub const CrossoverF64 = biquad.CrossoverF64;
pub const CrossoverQ31 = biquad.CrossoverQ31;

pub const AudiophileResampler = resampler.AudiophileResampler;
pub const CompactResampler = resampler.CompactResampler;
pub const PolyphaseResampler = resampler.PolyphaseResampler;

pub const CrossfeedF64 = crossfeed.CrossfeedF64;
pub const CrossfeedQ31 = crossfeed.CrossfeedQ31;
pub const CrossfeedPreset = crossfeed.Preset;

pub const LoudnessAnalyzer = loudness.LoudnessAnalyzer;
pub const AlbumLoudnessAggregator = loudness.AlbumLoudnessAggregator;
pub const TruePeakDetector = loudness.TruePeakDetector;
pub const ReplayGainPreamp = loudness.ReplayGainPreamp;

pub const StereoDither = dither.StereoDither;
pub const ChannelDither = dither.ChannelDither;
pub const DitherMode = dither.DitherMode;
pub const OutputDepth = dither.OutputDepth;

pub const DefaultGaplessPipeline = gapless.DefaultGaplessPipeline;
pub const GaplessPipeline = gapless.GaplessPipeline;
pub const TrackTrimSpec = gapless.TrackTrimSpec;
pub const CodecKind = gapless.CodecKind;

test {
    std.testing.refAllDecls(@This());
}

const math = std.math;
const dsp = @This();

test "10-band parametric EQ vec matches scalar bit-for-bit across active shelves and peaks" {
    const fs = 48000.0;
    var eq_s = try dsp.ParametricEq10F64.init(fs);
    eq_s.setPreampDb(-3.0);
    try eq_s.setBand(0, .{ .kind = .low_shelf, .freq_hz = 60.0, .q = 0.70710678, .gain_db = 4.5, .enabled = true });
    try eq_s.setBand(2, .{ .kind = .peaking_eq, .freq_hz = 250.0, .q = 1.2, .gain_db = -2.5, .enabled = true });
    try eq_s.setBand(5, .{ .kind = .peaking_eq, .freq_hz = 1000.0, .q = 2.0, .gain_db = 3.0, .enabled = true });
    try eq_s.setBand(7, .{ .kind = .peaking_eq, .freq_hz = 4000.0, .q = 1.5, .gain_db = -1.5, .enabled = true });
    try eq_s.setBand(9, .{ .kind = .high_shelf, .freq_hz = 12000.0, .q = 0.70710678, .gain_db = 2.5, .enabled = true });

    var eq_v = dsp.mve_kernels.ParametricEq10StereoVec.initFromScalar(&eq_s);

    var buf_s: [512][2]f64 = undefined;
    var buf_v: [512][2]f64 = undefined;
    for (0..512) |i| {
        const t = @as(f64, @floatFromInt(i)) / fs;
        const l = 0.3 * @sin(2.0 * math.pi * 80.0 * t) + 0.3 * @sin(2.0 * math.pi * 1000.0 * t);
        const r = 0.3 * @cos(2.0 * math.pi * 4000.0 * t) + 0.3 * @sin(2.0 * math.pi * 11000.0 * t);
        buf_s[i] = .{ l, r };
        buf_v[i] = .{ l, r };
    }

    eq_s.processFrames(&buf_s);
    eq_v.processFrames(&buf_v);

    var flat_s: [1024]f64 = undefined;
    var flat_v: [1024]f64 = undefined;
    for (0..512) |i| {
        flat_s[i * 2] = buf_s[i][0];
        flat_s[i * 2 + 1] = buf_s[i][1];
        flat_v[i * 2] = buf_v[i][0];
        flat_v[i * 2 + 1] = buf_v[i][1];
    }
    const rep = dsp.mve_kernels.verifyParityF64(&flat_s, &flat_v);
    try std.testing.expect(rep.isBitExact());
}

test "polyphase resampler rate matrix (44.1 <-> 48 <-> 96 <-> 192 kHz) exceeds 120 dB stopband" {
    const cases = [_]struct { src: u32, dst: u32, probe_tone: f64, reject_tone: f64 }{
        .{ .src = 44100, .dst = 48000, .probe_tone = 1000.0, .reject_tone = 43100.0 },
        .{ .src = 44100, .dst = 96000, .probe_tone = 2000.0, .reject_tone = 42100.0 },
        .{ .src = 44100, .dst = 192000, .probe_tone = 1000.0, .reject_tone = 43100.0 },
        .{ .src = 48000, .dst = 192000, .probe_tone = 1500.0, .reject_tone = 46500.0 },
    };

    var rs: dsp.CompactResampler = undefined;
    var in_buf: [512][2]f64 = undefined;
    var out_buf: [2560][2]f64 = undefined;
    var mono: [1024]f64 = undefined;

    for (cases) |tc| {
        try rs.initInPlace(tc.src, tc.dst);
        const fs_in: f64 = @floatFromInt(tc.src);
        const fs_out: f64 = @floatFromInt(tc.dst);
        for (0..in_buf.len) |i| {
            const s = 0.7 * @sin(2.0 * math.pi * tc.probe_tone * @as(f64, @floatFromInt(i)) / fs_in);
            in_buf[i] = .{ s, -s };
        }
        const res = rs.processStereo(&in_buf, &out_buf);
        const expected_min = (in_buf.len * tc.dst) / tc.src - 32;
        try std.testing.expect(res.produced >= expected_min);

        // Extract steady-state window after startup transient.
        const win_len = @min(@as(usize, 512), res.produced - 200);
        const start = res.produced - win_len - 16;
        for (0..win_len) |i| mono[i] = out_buf[start + i][0];

        const fund = dsp.bench.measureWindowedToneAmp(mono[0..win_len], tc.probe_tone, fs_out);
        const img = dsp.bench.measureWindowedToneAmp(mono[0..win_len], tc.reject_tone, fs_out);
        const passband_err_db = @abs(20.0 * @log10(@max(fund / 0.7, 1e-20)));
        const rejection_db = 20.0 * @log10(@max(fund, 1e-20) / @max(img, 1e-20));
        try std.testing.expect(passband_err_db < 0.05);
        try std.testing.expect(rejection_db > 120.0);
    }
}

test "crossfeed Q31 matches crossfeed F64 within >115 dB SNR across presets" {
    for ([_]dsp.CrossfeedPreset{ .default, .cmoy, .jmeier, .meier_natural }) |preset| {
        const cfg = dsp.crossfeed.CrossfeedConfig.fromPreset(preset);
        var cf_f = try dsp.CrossfeedF64.init(48000.0, cfg);
        var cf_q = try dsp.CrossfeedQ31.init(48000.0, cfg);

        var err2: f64 = 0.0;
        var sig2: f64 = 0.0;
        for (0..1024) |i| {
            const t = @as(f64, @floatFromInt(i)) / 48000.0;
            const l = 0.5 * @sin(2.0 * math.pi * 220.0 * t);
            const r = 0.5 * @sin(2.0 * math.pi * 1500.0 * t);
            const yf = cf_f.processFrame(.{ l, r });
            const yq = cf_q.processFrame(.{ dsp.biquad.f64ToQ31(l), dsp.biquad.f64ToQ31(r) });
            const dl = yf[0] - dsp.biquad.q31ToF64(yq[0]);
            const dr = yf[1] - dsp.biquad.q31ToF64(yq[1]);
            err2 += dl * dl + dr * dr;
            sig2 += yf[0] * yf[0] + yf[1] * yf[1];
        }
        const snr_db = 10.0 * @log10(sig2 / @max(err2, 1e-30));
        try std.testing.expect(snr_db > 115.0);
    }
}

test "EBU R128 relative gating excludes quiet -40 LUFS intro and tracks multi-rate accuracy" {
    for ([_]u32{ 44100, 48000, 96000 }) |rate| {
        var an = try dsp.LoudnessAnalyzer.init(rate);
        const fs: f64 = @floatFromInt(rate);
        const amp_quiet = math.pow(f64, 10.0, -40.0 / 20.0);
        const amp_main = math.pow(f64, 10.0, -18.0 / 20.0);

        // 2.0 s quiet intro at -40 LUFS (pure quiet blocks must be gated out by -10 LU relative gate).
        const quiet_n: usize = rate * 2;
        for (0..quiet_n) |i| {
            const s = amp_quiet * @sin(2.0 * math.pi * 1000.0 * @as(f64, @floatFromInt(i)) / fs);
            an.pushFrame(.{ s, s });
        }
        // 4.0 s main program at -18 LUFS.
        const main_n: usize = rate * 4;
        for (0..main_n) |i| {
            const s = amp_main * @sin(2.0 * math.pi * 1000.0 * @as(f64, @floatFromInt(i)) / fs);
            an.pushFrame(.{ s, s });
        }

        const sum = an.summary();
        // Without relative gating this would read ~-19.8 LUFS; with gating, ~-18.17 LUFS.
        try std.testing.expectApproxEqAbs(@as(f64, -18.0), sum.integrated_lufs, 0.25);
        try std.testing.expectApproxEqAbs(@as(f64, 0.0), sum.replayGainDb(dsp.loudness.replaygain2_reference_lufs), 0.25);
    }
}

test "end-to-end audiophile chain: gapless codec switch -> ReplayGain -> EQ -> crossfeed -> 24-bit TPDF" {
    var pipe: dsp.DefaultGaplessPipeline = .{};
    var preamp = try dsp.ReplayGainPreamp.init(48000.0, .{
        .replaygain_db = -3.0,
        .ceiling_linear = 0.89125,
    });
    var eq = try dsp.ParametricEq10F64.init(48000.0);
    try eq.setBand(0, .{ .kind = .low_shelf, .freq_hz = 100.0, .q = 0.70710678, .gain_db = 2.0, .enabled = true });
    var cf = try dsp.CrossfeedF64.initPreset(48000.0, .default);
    var dith = dsp.StereoDither.init(.tpdf, 0xC0FFEE);

    // Track 1: 44.1 kHz MP3 (LAME delay + padding) -> Track 2: 48 kHz Opus (pre_skip).
    try pipe.beginTrack(dsp.TrackTrimSpec.mp3Lame(10, 44100, 576, 256, 256));
    var raw1: [576 + 529 + 256 + 256][2]f64 = undefined;
    for (0..raw1.len) |i| {
        const s = 0.4 * @sin(2.0 * math.pi * 440.0 * @as(f64, @floatFromInt(i)) / 44100.0);
        raw1[i] = .{ s, 0.0 };
    }
    _ = try pipe.pushDecodedFrames(&raw1);
    pipe.finishTrack();

    try pipe.beginTrack(dsp.TrackTrimSpec.opus(11, 312, 128, 256));
    var raw2: [312 + 256 + 128][2]f64 = undefined;
    for (0..raw2.len) |i| {
        const s = 0.4 * @sin(2.0 * math.pi * 880.0 * @as(f64, @floatFromInt(i)) / 48000.0);
        raw2[i] = .{ 0.0, s };
    }
    _ = try pipe.pushDecodedFrames(&raw2);
    pipe.finishTrack();

    var pcm_chunk: [512][2]f64 = undefined;
    var packed_24: [512 * 6]u8 = undefined;
    var total_out: usize = 0;
    var saw_rate_change = false;

    while (pipe.bufferedFrames() > 0) {
        const rr = pipe.readFrames(&pcm_chunk);
        if (rr.transition) |tr| {
            if (tr.rate_changed) saw_rate_change = true;
        }
        const slice = pcm_chunk[0..rr.frames_read];
        preamp.processFrames(slice);
        eq.processFrames(slice);
        cf.processFrames(slice);
        const packed_n = dith.quantizeBlock24Le(slice, &packed_24);
        try std.testing.expectEqual(rr.frames_read, packed_n);
        total_out += rr.frames_read;
    }

    try std.testing.expectEqual(@as(usize, 512), total_out);
    try std.testing.expect(saw_rate_change);
    try std.testing.expectEqual(@as(u64, 0), pipe.dropped_frames);
    try std.testing.expectEqual(@as(u64, 2), pipe.transitions_completed);
}

fn nowNs() i96 {
    return std.Io.Clock.awake.now(std.testing.io).nanoseconds;
}

fn elapsedNs(start_ns: i96) u64 {
    const end_ns = nowNs();
    return if (end_ns > start_ns) @intCast(end_ns - start_ns) else 1;
}

test "THD+N verification: 10-band EQ (f64 & Q31), BS2B crossfeed, and 16/24-bit TPDF dither" {
    const fs: f64 = 48000.0;
    const warmup: usize = 8192;
    const n: usize = 4096;
    const bin: usize = 85; // ~996.09 Hz coherent bin
    const amp: f64 = 0.5;

    var eq_f = try dsp.ParametricEq10F64.init(fs);
    var eq_q = try dsp.ParametricEq10Q31.init(fs);
    const b0 = dsp.biquad.BandSpec{ .kind = .low_shelf, .freq_hz = 80.0, .q = 0.70710678, .gain_db = 3.0, .enabled = true };
    const b5 = dsp.biquad.BandSpec{ .kind = .peaking_eq, .freq_hz = 1000.0, .q = 1.4, .gain_db = 3.0, .enabled = true };
    const b9 = dsp.biquad.BandSpec{ .kind = .high_shelf, .freq_hz = 10000.0, .q = 0.70710678, .gain_db = -2.0, .enabled = true };
    try eq_f.setBand(0, b0);
    try eq_q.setBand(0, b0);
    try eq_f.setBand(5, b5);
    try eq_q.setBand(5, b5);
    try eq_f.setBand(9, b9);
    try eq_q.setBand(9, b9);

    var cf_f = try dsp.CrossfeedF64.initPreset(fs, .default);
    var dith_16 = dsp.ChannelDither.init(.tpdf, 777);
    var dith_24 = dsp.ChannelDither.init(.tpdf, 777);

    var out_eq_f: [n]f64 = undefined;
    var out_eq_q: [n]f64 = undefined;
    var out_cf_f: [n]f64 = undefined;
    var out_d16: [n]f64 = undefined;
    var out_d24: [n]f64 = undefined;

    for (0..(warmup + n)) |i| {
        const s = amp * @sin(2.0 * math.pi * @as(f64, @floatFromInt((bin * i) % n)) / @as(f64, @floatFromInt(n)));
        const yf = eq_f.processFrame(.{ s, -s })[0];
        const yq = dsp.biquad.q31ToF64(eq_q.processFrame(.{ dsp.biquad.f64ToQ31(s), dsp.biquad.f64ToQ31(-s) })[0]);
        const ycf = cf_f.processFrame(.{ s, 0.0 })[0];
        if (i >= warmup) {
            const idx = i - warmup;
            out_eq_f[idx] = yf;
            out_eq_q[idx] = yq;
            out_cf_f[idx] = ycf;
            out_d16[idx] = @as(f64, @floatFromInt(dith_16.quantizeSample(s, .pcm16))) / 32768.0;
            out_d24[idx] = @as(f64, @floatFromInt(dith_24.quantizeSample(s, .pcm24))) / 8388608.0;
        }
    }

    const r_eq_f = dsp.bench.measureCoherentThdN(&out_eq_f, bin);
    const r_eq_q = dsp.bench.measureCoherentThdN(&out_eq_q, bin);
    const r_cf_f = dsp.bench.measureCoherentThdN(&out_cf_f, bin);
    const r_d16 = dsp.bench.measureCoherentThdN(&out_d16, bin);
    const r_d24 = dsp.bench.measureCoherentThdN(&out_d24, bin);

    std.debug.print(
        "\n[DSP THD+N] EQ10_f64={d:.2} dB | EQ10_Q31={d:.2} dB | Crossfeed_f64={d:.2} dB | Dither16_TPDF={d:.2} dB (ENOB {d:.2}) | Dither24_TPDF={d:.2} dB (ENOB {d:.2})\n",
        .{ r_eq_f.thd_n_db, r_eq_q.thd_n_db, r_cf_f.thd_n_db, r_d16.thd_n_db, r_d16.enob, r_d24.thd_n_db, r_d24.enob },
    );

    try std.testing.expect(r_eq_f.thd_n_db < -250.0);
    try std.testing.expect(r_eq_q.thd_n_db < -110.0);
    try std.testing.expect(r_cf_f.thd_n_db < -250.0);
    try std.testing.expect(r_d16.thd_n_db < -86.0);
    try std.testing.expect(r_d24.thd_n_db < -134.0);
}

test "frequency-response sweep verification: 10-band EQ & resampler stopband attenuation" {
    const fs: f64 = 48000.0;
    const c_peak = try dsp.CoeffsF64.peakingEq(fs, 1000.0, 1.5, 6.0);
    const c_ls = try dsp.CoeffsF64.lowShelf(fs, 120.0, 0.70710678, 4.5);
    const c_hs = try dsp.CoeffsF64.highShelf(fs, 8000.0, 0.70710678, -5.0);

    var max_err_db: f64 = 0.0;
    for ([_]struct { c: dsp.CoeffsF64, f: f64 }{
        .{ .c = c_peak, .f = 100.0 },
        .{ .c = c_peak, .f = 1000.0 },
        .{ .c = c_peak, .f = 8000.0 },
        .{ .c = c_ls, .f = 40.0 },
        .{ .c = c_ls, .f = 120.0 },
        .{ .c = c_ls, .f = 4000.0 },
        .{ .c = c_hs, .f = 200.0 },
        .{ .c = c_hs, .f = 8000.0 },
        .{ .c = c_hs, .f = 16000.0 },
    }) |tc| {
        const pt = dsp.bench.verifyBiquadFreqPoint(tc.c, fs, tc.f);
        max_err_db = @max(max_err_db, @abs(pt.error_db));
    }

    var rs_up: dsp.CompactResampler = undefined;
    try rs_up.initInPlace(44100, 192000);
    var worst_stopband_db: f64 = -300.0;
    for (0..64) |i| {
        const nf = 0.495 + 0.005 * @as(f64, @floatFromInt(i)) / 63.0;
        const db = rs_up.prototypeMagnitudeDb(nf);
        if (db > worst_stopband_db) worst_stopband_db = db;
    }

    std.debug.print(
        "[DSP FREQ] Max biquad sweep error={d:.4} dB | Resampler 44.1->192kHz worst stopband={d:.2} dB\n",
        .{ max_err_db, worst_stopband_db },
    );
    try std.testing.expect(max_err_db < 0.05);
    try std.testing.expect(worst_stopband_db < -125.0);
}

test "host DSP microbenchmark: MVE @Vector vs scalar parity & real-time headroom" {
    const block: usize = 512;
    const iters: usize = 200;
    const total_frames: u64 = block * iters;

    // 1. Q31 Gain scalar vs @Vector(4, i32)
    var q_src: [block]i32 = undefined;
    var q_dst_s: [block]i32 = undefined;
    var q_dst_v: [block]i32 = undefined;
    for (0..block) |i| q_src[i] = dsp.biquad.f64ToQ31(0.6 * @sin(@as(f64, @floatFromInt(i)) * 0.1));
    const g_q31 = dsp.biquad.f64ToQ31(0.70710678);

    const t0 = nowNs();
    for (0..iters) |_| {
        dsp.mve_kernels.applyGainQ31Scalar(&q_dst_s, &q_src, g_q31);
        std.mem.doNotOptimizeAway(&q_dst_s);
    }
    const m_gain_s = dsp.bench.MicrobenchMetrics.compute(total_frames, elapsedNs(t0));

    const t1 = nowNs();
    for (0..iters) |_| {
        dsp.mve_kernels.applyGainQ31Vec(&q_dst_v, &q_src, g_q31);
        std.mem.doNotOptimizeAway(&q_dst_v);
    }
    const m_gain_v = dsp.bench.MicrobenchMetrics.compute(total_frames, elapsedNs(t1));
    try std.testing.expect(dsp.mve_kernels.verifyParityQ31(&q_dst_s, &q_dst_v).isBitExact());

    // 2. 4-ch Q31 Biquad scalar vs @Vector(4, i32)
    const cq = (try dsp.CoeffsF64.peakingEq(48000.0, 1000.0, 1.5, 6.0)).toQ31();
    var bq_s: [4]dsp.BiquadQ31 = .{
        dsp.BiquadQ31.init(cq),
        dsp.BiquadQ31.init(cq),
        dsp.BiquadQ31.init(cq),
        dsp.BiquadQ31.init(cq),
    };
    var bq_v = dsp.mve_kernels.Biquad4ChQ31Vec.init(cq);
    var f4_s: [block][4]i32 = undefined;
    var f4_v: [block][4]i32 = undefined;
    for (0..block) |i| {
        const s = q_src[i];
        f4_s[i] = .{ s, -s, s >> 1, -(s >> 1) };
        f4_v[i] = f4_s[i];
    }

    const t2 = nowNs();
    for (0..iters) |_| {
        dsp.mve_kernels.biquad4ChQ31Scalar(&bq_s, &f4_s);
        std.mem.doNotOptimizeAway(&f4_s);
    }
    const m_bq_s = dsp.bench.MicrobenchMetrics.compute(total_frames, elapsedNs(t2));

    const t3 = nowNs();
    for (0..iters) |_| {
        bq_v.processBlock(&f4_v);
        std.mem.doNotOptimizeAway(&f4_v);
    }
    const m_bq_v = dsp.bench.MicrobenchMetrics.compute(total_frames, elapsedNs(t3));
    for (0..block) |i| {
        try std.testing.expectEqual(f4_s[i], f4_v[i]);
    }

    // 3. 10-band Stereo Parametric EQ (all 10 bands enabled): scalar vs @Vector(2, f64)
    var eq_s = try dsp.ParametricEq10F64.init(48000.0);
    for (0..10) |band_i| {
        try eq_s.setBand(band_i, .{
            .kind = .peaking_eq,
            .freq_hz = dsp.biquad.default_iso_freqs[band_i],
            .q = 1.4,
            .gain_db = if (band_i % 2 == 0) 2.5 else -2.0,
            .enabled = true,
        });
    }
    var eq_v = dsp.mve_kernels.ParametricEq10StereoVec.initFromScalar(&eq_s);
    var st_s: [block][2]f64 = undefined;
    var st_v: [block][2]f64 = undefined;
    for (0..block) |i| {
        const x = 0.25 * @sin(@as(f64, @floatFromInt(i)) * 0.09);
        st_s[i] = .{ x, -x };
        st_v[i] = .{ x, -x };
    }

    const t4 = nowNs();
    for (0..iters) |_| {
        eq_s.processFrames(&st_s);
        std.mem.doNotOptimizeAway(&st_s);
    }
    const m_eq_s = dsp.bench.MicrobenchMetrics.compute(total_frames, elapsedNs(t4));

    const t5 = nowNs();
    for (0..iters) |_| {
        eq_v.processFrames(&st_v);
        std.mem.doNotOptimizeAway(&st_v);
    }
    const m_eq_v = dsp.bench.MicrobenchMetrics.compute(total_frames, elapsedNs(t5));

    // 4. Polyphase Resampler (44.1 -> 192 kHz), Crossfeed, Loudness, Dither
    var rs: dsp.CompactResampler = undefined;
    try rs.initInPlace(44100, 192000);
    var rs_in: [128][2]f64 = undefined;
    var rs_out: [600][2]f64 = undefined;
    for (0..128) |i| rs_in[i] = .{ 0.3 * @sin(@as(f64, @floatFromInt(i)) * 0.1), 0.3 * @cos(@as(f64, @floatFromInt(i)) * 0.1) };
    var rs_produced: u64 = 0;
    const t6 = nowNs();
    for (0..32) |_| {
        const res = rs.processStereo(&rs_in, &rs_out);
        rs_produced += res.produced;
        std.mem.doNotOptimizeAway(&rs_out);
    }
    const m_rs = dsp.bench.MicrobenchMetrics.compute(rs_produced, elapsedNs(t6));

    var cf = try dsp.CrossfeedF64.initPreset(48000.0, .default);
    const t7 = nowNs();
    for (0..iters) |_| {
        cf.processFrames(&st_s);
        std.mem.doNotOptimizeAway(&st_s);
    }
    const m_cf = dsp.bench.MicrobenchMetrics.compute(total_frames, elapsedNs(t7));

    var an = try dsp.LoudnessAnalyzer.init(48000);
    const t8 = nowNs();
    for (0..iters) |_| {
        an.pushFrames(&st_s);
    }
    const m_r128 = dsp.bench.MicrobenchMetrics.compute(total_frames, elapsedNs(t8));

    var dith = dsp.StereoDither.init(.noise_shaped_f_weighted, 99);
    var out16: [block][2]i16 = undefined;
    const t9 = nowNs();
    for (0..iters) |_| {
        _ = dith.quantizeBlock16(&st_s, &out16);
        std.mem.doNotOptimizeAway(&out16);
    }
    const m_dith = dsp.bench.MicrobenchMetrics.compute(total_frames, elapsedNs(t9));

    std.debug.print(
        "[DSP BENCH HOST]\n" ++
            "  GainQ31     scalar={d:.2} ns/smp  vec={d:.2} ns/smp (speedup {d:.2}x)\n" ++
            "  Biquad4Q31  scalar={d:.2} ns/frm  vec={d:.2} ns/frm (speedup {d:.2}x)\n" ++
            "  EQ10_f64    scalar={d:.2} ns/frm  vec={d:.2} ns/frm (48k RT {d:.1}x, 192k RT {d:.1}x)\n" ++
            "  Resamp192k  out={d:.2} ns/frm (192k RT {d:.1}x)\n" ++
            "  Crossfeed   {d:.2} ns/frm (48k RT {d:.1}x)\n" ++
            "  EBU_R128    {d:.2} ns/frm (48k RT {d:.1}x)\n" ++
            "  Dither16NS  {d:.2} ns/frm (48k RT {d:.1}x)\n",
        .{
            m_gain_s.ns_per_frame,  m_gain_v.ns_per_frame, m_gain_s.ns_per_frame / m_gain_v.ns_per_frame,
            m_bq_s.ns_per_frame,    m_bq_v.ns_per_frame,   m_bq_s.ns_per_frame / m_bq_v.ns_per_frame,
            m_eq_s.ns_per_frame,    m_eq_v.ns_per_frame,   m_eq_v.realtime_x_48k,
            m_eq_v.realtime_x_192k, m_rs.ns_per_frame,     m_rs.realtime_x_192k,
            m_cf.ns_per_frame,      m_cf.realtime_x_48k,   m_r128.ns_per_frame,
            m_r128.realtime_x_48k,  m_dith.ns_per_frame,   m_dith.realtime_x_48k,
        },
    );

    try std.testing.expect(rs_produced > 0);
    try std.testing.expect(m_eq_v.elapsed_ns > 0);
}

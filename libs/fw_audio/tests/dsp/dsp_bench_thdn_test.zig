//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1694: Host DSP microbenchmark & THD+N / frequency-response
//! verification suite. Measures and reports real host throughput (`ns/frame`,
//! real-time headroom at 48 kHz & 192 kHz, `@Vector` vs scalar speedup),
//! real THD+N / SINAD / ENOB, real stopband attenuation, and real swept
//! frequency-response error against analytic transfer functions.

const std = @import("std");
const math = std.math;
const dsp = @import("dsp");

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

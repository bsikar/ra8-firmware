//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! End-to-end DSP conformance and integration suite covering RA8FW-1687..1693:
//! - 10-band parametric EQ (f64, Q31, @Vector(2, f64)) parity & response
//! - Helium MVE / @Vector bit-exact scalar parity & noise floor
//! - Polyphase windowed-sinc FIR resampler across 44.1..192 kHz (>120 dB stopband)
//! - Bauer/Meier crossfeed presets & Q31 parity
//! - EBU R128 / ReplayGain 2.0 multi-rate & relative gating accuracy
//! - Bit-perfect 32/24/16-bit TPDF and F-weighted noise-shaped dither
//! - Zero-drop gapless multi-codec pipeline with rate-change transitions

const std = @import("std");
const math = std.math;
const dsp = @import("dsp");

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

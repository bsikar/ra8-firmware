//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding Cortex-M85 Helium MVE compilation & codegen smoke gate:
//! forces semantic analysis and code generation for every DSP module
//! (`biquad`, `mve_kernels`, `resampler`, `crossfeed`, `loudness`, `dither`,
//! `gapless`, `bench`) under `thumb-freestanding-eabihf` (`-mcpu=cortex_m85`)
//! with zero heap allocation and zero OS/libc dependencies.

const dsp = @import("dsp");

export fn fw_audio_dsp_freestanding_probe(
    resampler_storage: *dsp.CompactResampler,
    analyzer_storage: *dsp.LoudnessAnalyzer,
    pipeline_storage: *dsp.DefaultGaplessPipeline,
    stereo_frames: [*]align(8) [2]f64,
    q31_frames: [*]align(4) [4]i32,
    count: usize,
) callconv(.c) i32 {
    if (count == 0 or count > 64) return -1;
    const frames = stereo_frames[0..count];
    const q4 = q31_frames[0..count];

    // 1. 10-band EQ (f64 + Q31) & crossover.
    var eq_f = dsp.ParametricEq10F64.init(48000.0) catch return -2;
    eq_f.setBand(0, .{ .kind = .low_shelf, .freq_hz = 100.0, .q = 0.70710678, .gain_db = 3.0, .enabled = true }) catch return -3;
    var eq_vec = dsp.mve_kernels.ParametricEq10StereoVec.initFromScalar(&eq_f);
    eq_vec.processFrames(frames);

    var xo = dsp.CrossoverQ31.init(.linkwitz_riley_4, 48000.0, 2000.0) catch return -4;
    const split = xo.processSample(q4[0][0]);
    q4[0][0] = split.low;

    // 2. Helium MVE @Vector 4-ch Q31 biquad & gain.
    const c_q31 = (dsp.CoeffsF64.peakingEq(48000.0, 1000.0, 1.4, 4.0) catch return -5).toQ31();
    var bq4 = dsp.mve_kernels.Biquad4ChQ31Vec.init(c_q31);
    bq4.processBlock(q4);

    // 3. Polyphase windowed-sinc FIR resampler.
    resampler_storage.initInPlace(44100, 192000) catch return -6;
    var rs_out: [16][2]f64 = undefined;
    _ = resampler_storage.processStereo(frames, &rs_out);

    // 4. Bauer/Meier crossfeed.
    var cf = dsp.CrossfeedF64.initPreset(48000.0, .default) catch return -7;
    cf.processFrames(frames);

    // 5. EBU R128 loudness & peak-limiting pre-amp.
    analyzer_storage.* = dsp.LoudnessAnalyzer.init(48000) catch return -8;
    analyzer_storage.pushFrames(frames);
    var preamp = dsp.ReplayGainPreamp.init(48000.0, .{ .replaygain_db = -2.0 }) catch return -9;
    preamp.processFrames(frames);

    // 6. TPDF / noise-shaped dither (16/24/32-bit).
    var dith = dsp.StereoDither.init(.noise_shaped_f_weighted, 42);
    const q16 = dith.quantizeFrame16(frames[0]);

    // 7. Gapless pipeline.
    pipeline_storage.reset();
    pipeline_storage.beginTrack(dsp.TrackTrimSpec.opus(1, 312, 64, count)) catch return -10;
    _ = pipeline_storage.pushDecodedFrames(frames) catch return -11;
    pipeline_storage.finishTrack();

    return @as(i32, q16[0]) + @as(i32, q16[1]);
}

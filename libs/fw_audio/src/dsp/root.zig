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

// --- tests ---

test {
    std.testing.refAllDecls(@This());
}

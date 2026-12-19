//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public entry point for `fw_audio` harness modules (`RA8FW-1702..1707`):
//! - `sink`: hardware-neutral `AudioSink` / `ra8_audio_sink_ops` + `NullSink` (`RA8FW-1703`).
//! - `sink_adapters`: deterministic `PcmCaptureSink`, `WavSink`, and `EmulatorTapSink` (`RA8FW-1703`).
//! - `gapless`: zero-heap multi-codec FLAC -> Opus -> MP3 -> AAC gapless
//!   transition sequencer with active DSP EQ/gain hook (`RA8FW-1704`).
//! - `profiler`: compile-time memory-budget audit, real-time frame deadlines,
//!   DWT `CYCCNT` helpers, and host MVE/`@Vector(4)` vs scalar profiling (`RA8FW-1705`).

pub const sink = @import("sink.zig");
pub const sink_adapters = @import("sink_adapters.zig");
pub const gapless = @import("gapless.zig");
pub const profiler = @import("profiler.zig");

pub const AudioSink = sink.AudioSink;
pub const ra8_audio_sink_ops = sink.ra8_audio_sink_ops;
pub const StreamSpec = sink.StreamSpec;
pub const SampleFormat = sink.SampleFormat;
pub const SinkCapabilities = sink.SinkCapabilities;
pub const SinkStats = sink.SinkStats;
pub const NullSink = sink.NullSink;

pub const PcmCaptureSink = sink_adapters.PcmCaptureSink;
pub const WavSink = sink_adapters.WavSink;
pub const EmulatorTapSink = sink_adapters.EmulatorTapSink;
pub const EmulatorTapHeader = sink_adapters.EmulatorTapHeader;

pub const CodecId = gapless.CodecId;
pub const TrackDescriptor = gapless.TrackDescriptor;
pub const CodecProducer = gapless.CodecProducer;
pub const DspHook = gapless.DspHook;
pub const BiquadEqGainHook = gapless.BiquadEqGainHook;
pub const PhaseContinuousProducer = gapless.PhaseContinuousProducer;
pub const GaplessSequencer = gapless.GaplessSequencer;
pub const ContinuityReport = gapless.ContinuityReport;

pub const MeasurementProvenance = profiler.MeasurementProvenance;
pub const MemoryBudgetReport = profiler.MemoryBudgetReport;
pub const FrameBudget = profiler.FrameBudget;
pub const KernelComparison = profiler.KernelComparison;
pub const ProfileReport = profiler.ProfileReport;

// --- tests ---

test {
    _ = sink;
    _ = sink_adapters;
    _ = gapless;
    _ = profiler;
}

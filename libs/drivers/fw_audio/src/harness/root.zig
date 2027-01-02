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
pub const ra8_ssie_sink = @import("ra8_ssie_sink.zig");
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

pub const Ra8SsieSink = ra8_ssie_sink.Ra8SsieSink;
pub const Ra8SsieConfig = ra8_ssie_sink.Config;
pub const Ra8SsieHwOps = ra8_ssie_sink.HwOps;
pub const Ra8SsieClockFamily = ra8_ssie_sink.ClockFamily;
pub const Ra8SsieClockSwitchHooks = ra8_ssie_sink.ClockSwitchHooks;
pub const Ra8SsieWordAlignment = ra8_ssie_sink.WordAlignment;
pub const Ra8SsiePackingMode = ra8_ssie_sink.PackingMode;
pub const Ra8SsieStreamMode = ra8_ssie_sink.StreamMode;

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

test {
    _ = sink;
    _ = sink_adapters;
    _ = ra8_ssie_sink;
    _ = gapless;
    _ = profiler;
}

const std = @import("std");
const harness = @This();
const sink_mod = harness.sink;
const adapters = harness.sink_adapters;

const TapCaptureCtx = struct {
    packets: u32 = 0,
    total_words: u64 = 0,
    last_seq: u32 = 0,
    last_crc: u32 = 0,
    last_magic: u32 = 0,
};

fn tapListener(ctx: ?*anyopaque, hdr: *const adapters.EmulatorTapHeader, words: []const u32) void {
    const state: *TapCaptureCtx = @ptrCast(@alignCast(ctx.?));
    state.packets += 1;
    state.total_words += words.len;
    state.last_seq = hdr.seq;
    state.last_crc = hdr.payload_crc32;
    state.last_magic = hdr.magic;
}

fn stalledWrite(_: ?*anyopaque, _: ?*const anyopaque, _: u32, out_written: ?*u32) u16 {
    out_written.?.* = 0;
    return sink_mod.err.ok;
}

fn okConfigure(_: ?*anyopaque, _: ?*const sink_mod.StreamSpec) u16 {
    return sink_mod.err.ok;
}

fn okStop(_: ?*anyopaque) u16 {
    return sink_mod.err.ok;
}

const stalled_ops: sink_mod.ra8_audio_sink_ops = .{
    .configure = okConfigure,
    .write_frames = stalledWrite,
    .stop = okStop,
};

test "AudioSink writeAllFrames enforces bounded timeout on stalled backend" {
    var dummy_ctx: u32 = 0;
    var audio_sink = sink_mod.AudioSink{
        .ops = &stalled_ops,
        .ctx = @ptrCast(&dummy_ctx),
    };
    const spec = sink_mod.StreamSpec{ .sample_rate_hz = 48_000, .channels = 2, .bit_depth = 16, .format = 0 };
    try std.testing.expectEqual(sink_mod.err.ok, audio_sink.configure(&spec));

    var samples = [_]i16{ 10, -10, 20, -20 };
    const rc = audio_sink.writeAllFrames(std.mem.sliceAsBytes(&samples), &spec, 2, 3);
    try std.testing.expectEqual(sink_mod.err.hw_timeout, rc);
    try std.testing.expectEqual(sink_mod.err.not_supported, audio_sink.drain());
    try std.testing.expectEqual(sink_mod.err.not_supported, audio_sink.pause(true));
    try std.testing.expectEqual(sink_mod.err.ok, audio_sink.stop());
}

test "PcmCaptureSink tracks rate switches, pause rejection, underruns, and buffer full" {
    var storage: [32]u8 = undefined;
    var pcm = adapters.PcmCaptureSink.init(&storage);
    pcm.inject_underrun_every = 2;
    var audio_sink = pcm.asSink();

    const spec48 = sink_mod.StreamSpec{ .sample_rate_hz = 48_000, .channels = 2, .bit_depth = 16, .format = 0 };
    const spec96 = sink_mod.StreamSpec{ .sample_rate_hz = 96_000, .channels = 2, .bit_depth = 16, .format = 0 };
    try std.testing.expectEqual(sink_mod.err.ok, audio_sink.configure(&spec48));

    // Pause blocks writes until resumed.
    try std.testing.expectEqual(sink_mod.err.ok, audio_sink.pause(true));
    var samples = [_]i16{ 100, -100, 200, -200, 300, -300, 400, -400 };
    var written: u32 = 0;
    try std.testing.expectEqual(sink_mod.err.invalid_state, audio_sink.writeFrames(@ptrCast(&samples), 4, &written));
    try std.testing.expectEqual(sink_mod.err.ok, audio_sink.pause(false));

    // Write 4 frames (16 bytes), switch rate to 96 kHz, write 4 more frames (16 bytes = full).
    try std.testing.expectEqual(sink_mod.err.ok, audio_sink.writeFrames(@ptrCast(&samples), 4, &written));
    try std.testing.expectEqual(@as(u32, 4), written);
    try std.testing.expectEqual(sink_mod.err.ok, audio_sink.configure(&spec96));
    try std.testing.expectEqual(sink_mod.err.ok, audio_sink.writeFrames(@ptrCast(&samples), 4, &written));
    try std.testing.expectEqual(@as(u32, 4), written);

    // Storage is now full; next write returns buffer_full and increments overrun_count.
    try std.testing.expectEqual(sink_mod.err.buffer_full, audio_sink.writeFrames(@ptrCast(&samples), 1, &written));

    var stats: sink_mod.SinkStats = .{};
    try std.testing.expectEqual(sink_mod.err.ok, audio_sink.getStats(&stats));
    try std.testing.expectEqual(@as(u64, 8), stats.frames_written);
    try std.testing.expectEqual(@as(u64, 32), stats.bytes_written);
    try std.testing.expectEqual(@as(u32, 1), stats.rate_switches);
    try std.testing.expectEqual(@as(u32, 1), stats.pause_count);
    try std.testing.expectEqual(@as(u32, 1), stats.underrun_count);
    try std.testing.expectEqual(@as(u32, 1), stats.overrun_count);
}

test "WavSink supports IEEE float32 and rejects mid-stream rate switch" {
    var storage: [256]u8 = undefined;
    var wav = adapters.WavSink.init(&storage);
    var audio_sink = wav.asSink();

    const spec_f32 = sink_mod.StreamSpec{
        .sample_rate_hz = 96_000,
        .channels = 2,
        .bit_depth = 32,
        .format = @backingInt(sink_mod.SampleFormat.pcm_f32le),
    };
    try std.testing.expectEqual(sink_mod.err.ok, audio_sink.configure(&spec_f32));

    var frames = [_]f32{ 0.25, -0.25, 0.5, -0.5, 0.75, -0.75 };
    var written: u32 = 0;
    try std.testing.expectEqual(sink_mod.err.ok, audio_sink.writeFrames(@ptrCast(&frames), 3, &written));
    try std.testing.expectEqual(@as(u32, 3), written);

    // Mid-stream rate change on RIFF/WAVE must be rejected.
    var spec_48 = spec_f32;
    spec_48.sample_rate_hz = 48_000;
    try std.testing.expectEqual(sink_mod.err.not_supported, audio_sink.configure(&spec_48));

    try std.testing.expectEqual(sink_mod.err.ok, audio_sink.stop());
    const img = wav.wavImage();
    try std.testing.expectEqual(@as(usize, 44 + 24), img.len);
    // AudioFormat = 3 (IEEE_FLOAT), channels = 2, sample_rate = 96000, block_align = 8, bits = 32.
    try std.testing.expectEqual(@as(u16, 3), std.mem.readInt(u16, img[20..22], .little));
    try std.testing.expectEqual(@as(u16, 2), std.mem.readInt(u16, img[22..24], .little));
    try std.testing.expectEqual(@as(u32, 96_000), std.mem.readInt(u32, img[24..28], .little));
    try std.testing.expectEqual(@as(u32, 96_000 * 8), std.mem.readInt(u32, img[28..32], .little));
    try std.testing.expectEqual(@as(u16, 8), std.mem.readInt(u16, img[32..34], .little));
    try std.testing.expectEqual(@as(u16, 32), std.mem.readInt(u16, img[34..36], .little));
    try std.testing.expectEqual(@as(u32, 24), std.mem.readInt(u32, img[40..44], .little));
}

test "EmulatorTapSink invokes tap callback with deterministic packet CRC and s32le word layout" {
    var ring: [64]u32 = undefined;
    var tap = adapters.EmulatorTapSink.init(&ring, 0);
    var tap_ctx = TapCaptureCtx{};
    tap.setCallback(tapListener, @ptrCast(&tap_ctx));
    var audio_sink = tap.asSink();

    // Verify capabilities reject f32le while accepting pcm_s24le and bounded multi-channel TDM.
    var caps: sink_mod.SinkCapabilities = .{};
    try std.testing.expectEqual(sink_mod.err.ok, audio_sink.getCaps(&caps));
    try std.testing.expectEqual(adapters.ssie_tx_fifo_words, caps.fifo_frames);
    try std.testing.expectEqual(sink_mod.max_supported_channels, caps.max_channels);

    const spec_bad = sink_mod.StreamSpec{
        .sample_rate_hz = 48_000,
        .channels = 2,
        .bit_depth = 32,
        .format = @backingInt(sink_mod.SampleFormat.pcm_f32le),
    };
    try std.testing.expect(!caps.accepts(&spec_bad));
    try std.testing.expectEqual(sink_mod.err.not_supported, audio_sink.configure(&spec_bad));

    const spec_s24 = sink_mod.StreamSpec{
        .sample_rate_hz = 192_000,
        .channels = 4,
        .bit_depth = 24,
        .format = @backingInt(sink_mod.SampleFormat.pcm_s24le),
    };
    try std.testing.expect(caps.accepts(&spec_s24));

    const spec_s32 = sink_mod.StreamSpec{
        .sample_rate_hz = 192_000,
        .channels = 2,
        .bit_depth = 24,
        .format = @backingInt(sink_mod.SampleFormat.pcm_s32le),
    };
    try std.testing.expect(caps.accepts(&spec_s32));
    try std.testing.expectEqual(sink_mod.err.ok, audio_sink.configure(&spec_s32));

    var s32_samples = [_]i32{ 0x0012_3456, -0x0012_3456, 0x0040_0000, -0x0040_0000 };
    var written: u32 = 0;
    try std.testing.expectEqual(sink_mod.err.ok, audio_sink.writeFrames(@ptrCast(&s32_samples), 2, &written));
    try std.testing.expectEqual(@as(u32, 2), written);
    try std.testing.expectEqual(@as(u32, 1), tap_ctx.packets);
    try std.testing.expectEqual(@as(u64, 4), tap_ctx.total_words);
    try std.testing.expectEqual(adapters.emulator_tap_magic, tap_ctx.last_magic);
    try std.testing.expectEqual(@as(u32, 1), tap_ctx.last_seq);
    try std.testing.expectEqual(tap_ctx.last_crc, tap.streamCrc32());
}

test "end-to-end FLAC -> Opus -> MP3 -> AAC gapless playback into WavSink matches continuous reference" {
    const sr: u32 = 48_000;
    const t0_frames: u64 = 1536;
    const t1_frames: u64 = 1920;
    const t2_frames: u64 = 2304;
    const t3_frames: u64 = 2048;
    const total_frames: u64 = t0_frames + t1_frames + t2_frames + t3_frames;

    var flac = gapless.PhaseContinuousProducer.init(1, .flac, sr, t0_frames, 0, 0);
    var opus = gapless.PhaseContinuousProducer.init(2, .opus, sr, t1_frames, t0_frames, 88);
    var mp3 = gapless.PhaseContinuousProducer.init(3, .mp3, sr, t2_frames, t0_frames + t1_frames, 412);
    var aac = gapless.PhaseContinuousProducer.init(4, .aac, sr, t3_frames, t0_frames + t1_frames + t2_frames, 256);

    const spec = sink_mod.StreamSpec{
        .sample_rate_hz = sr,
        .channels = 2,
        .bit_depth = 16,
        .format = @backingInt(sink_mod.SampleFormat.pcm_s16le),
    };

    // Run 1: Multi-codec gapless pipeline with active Biquad EQ + 0.85x gain into WavSink.
    var wav_storage: [adapters.wav_header_bytes + @as(usize, @intCast(total_frames)) * 4]u8 = undefined;
    var wav_sink = adapters.WavSink.init(&wav_storage);
    var sink_a = wav_sink.asSink();

    var eq_multi = gapless.BiquadEqGainHook.initShelfEq(0.85, 0.30);
    var seq_multi = gapless.GaplessSequencer.init(spec, 1100);
    seq_multi.attachDsp(eq_multi.asHook());
    try seq_multi.enqueue(flac.asProducer());
    try seq_multi.enqueue(opus.asProducer());
    try seq_multi.enqueue(mp3.asProducer());
    try seq_multi.enqueue(aac.asProducer());

    const report = try seq_multi.runToSink(&sink_a);
    try std.testing.expect(report.passed());
    try std.testing.expectEqual(@as(u32, 4), report.tracks_completed);
    try std.testing.expectEqual(@as(u32, 3), report.transitions_count);
    try std.testing.expectEqual(total_frames, report.emitted_frames);
    try std.testing.expectEqual(@as(u64, 0), report.dropped_frames);

    // Check exact transition codec pairs and output sample indices.
    try std.testing.expectEqual(gapless.CodecId.flac, report.transitions[0].from_codec);
    try std.testing.expectEqual(gapless.CodecId.opus, report.transitions[0].to_codec);
    try std.testing.expectEqual(t0_frames, report.transitions[0].output_frame_index);
    try std.testing.expectEqual(@as(u32, 312), report.transitions[0].trimmed_leading_next);
    try std.testing.expect(report.transitions[0].dsp_active);
    try std.testing.expect(report.transitions[0].continuity_ok);

    try std.testing.expectEqual(gapless.CodecId.opus, report.transitions[1].from_codec);
    try std.testing.expectEqual(gapless.CodecId.mp3, report.transitions[1].to_codec);
    try std.testing.expectEqual(t0_frames + t1_frames, report.transitions[1].output_frame_index);
    try std.testing.expectEqual(@as(u32, 88), report.transitions[1].trimmed_trailing_prev);
    try std.testing.expectEqual(@as(u32, 1105), report.transitions[1].trimmed_leading_next);

    try std.testing.expectEqual(gapless.CodecId.mp3, report.transitions[2].from_codec);
    try std.testing.expectEqual(gapless.CodecId.aac, report.transitions[2].to_codec);
    try std.testing.expectEqual(t0_frames + t1_frames + t2_frames, report.transitions[2].output_frame_index);
    try std.testing.expectEqual(@as(u32, 412), report.transitions[2].trimmed_trailing_prev);
    try std.testing.expectEqual(@as(u32, 1024), report.transitions[2].trimmed_leading_next);

    // Run 2: Single uninterrupted reference PCM stream through an identical EQ hook.
    // Because gapless trimming + DSP continuity are exact, the WAV payload CRC-32
    // MUST match bit-for-bit!
    var single_ref = gapless.PhaseContinuousProducer.init(99, .pcm, sr, total_frames, 0, 0);
    var ref_storage: [adapters.wav_header_bytes + @as(usize, @intCast(total_frames)) * 4]u8 = undefined;
    var ref_wav = adapters.WavSink.init(&ref_storage);
    var sink_ref = ref_wav.asSink();

    var eq_ref = gapless.BiquadEqGainHook.initShelfEq(0.85, 0.30);
    var seq_ref = gapless.GaplessSequencer.init(spec, 1100);
    seq_ref.attachDsp(eq_ref.asHook());
    try seq_ref.enqueue(single_ref.asProducer());
    const ref_report = try seq_ref.runToSink(&sink_ref);
    try std.testing.expect(ref_report.passed());

    try std.testing.expectEqual(ref_wav.payloadCrc32(), wav_sink.payloadCrc32());
    try std.testing.expectEqualSlices(u8, ref_wav.wavImage(), wav_sink.wavImage());
    try std.testing.expectEqual(@as(u32, 0), eq_multi.state_resets);
    try std.testing.expectEqual(total_frames, eq_multi.frames_processed);
}

test "gapless multi-codec output streams deterministically through EmulatorTapSink" {
    const sr: u32 = 48_000;
    const per_track: u64 = 512;
    const total_frames: usize = @intCast(per_track * 4);

    var flac = gapless.PhaseContinuousProducer.init(1, .flac, sr, per_track, 0, 0);
    var opus = gapless.PhaseContinuousProducer.init(2, .opus, sr, per_track, per_track, 64);
    var mp3 = gapless.PhaseContinuousProducer.init(3, .mp3, sr, per_track, per_track * 2, 96);
    var aac = gapless.PhaseContinuousProducer.init(4, .aac, sr, per_track, per_track * 3, 128);

    var word_ring: [total_frames]u32 = undefined;
    var tap = adapters.EmulatorTapSink.init(&word_ring, 0);
    var audio_sink = tap.asSink();

    const spec = sink_mod.StreamSpec{
        .sample_rate_hz = sr,
        .channels = 2,
        .bit_depth = 16,
        .format = @backingInt(sink_mod.SampleFormat.pcm_s16le),
    };
    var seq = gapless.GaplessSequencer.init(spec, 1100);
    try seq.enqueue(flac.asProducer());
    try seq.enqueue(opus.asProducer());
    try seq.enqueue(mp3.asProducer());
    try seq.enqueue(aac.asProducer());

    const report = try seq.runToSink(&audio_sink);
    try std.testing.expect(report.passed());
    try std.testing.expectEqual(total_frames, tap.capturedWords().len);
    try std.testing.expectEqual(adapters.ssie_tx_fifo_words, tap.fifo_high_water_words);
    try std.testing.expectEqual(@as(u32, 0), tap.stats.overrun_count);
}

test "GaplessSequencer rejects invalid tracks and sample-rate mismatches" {
    const spec = sink_mod.StreamSpec{ .sample_rate_hz = 48_000, .channels = 2, .bit_depth = 16, .format = 0 };
    var seq = gapless.GaplessSequencer.init(spec, 1000);

    var mismatch = gapless.PhaseContinuousProducer.init(1, .flac, 44_100, 512, 0, 0);
    try std.testing.expectError(error.FormatMismatch, seq.enqueue(mismatch.asProducer()));

    var empty_active = gapless.PhaseContinuousProducer.init(2, .opus, 48_000, 0, 0, 0);
    try std.testing.expectError(error.InvalidTrack, seq.enqueue(empty_active.asProducer()));

    var null_sink = sink_mod.NullSink{};
    var audio_sink = null_sink.asSink();
    try std.testing.expectError(error.EmptyQueue, seq.runToSink(&audio_sink));
}

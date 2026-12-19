//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Integration tests for the gapless multi-codec playback harness (`RA8FW-1704`):
//! verifies FLAC -> Opus -> MP3 -> AAC seamless transitions with active DSP
//! EQ/gain hook, exact padding trims, deterministic WAV & EmulatorTap outputs,
//! and negative fault-injection detection.

const std = @import("std");
const harness = @import("harness");
const sink_mod = harness.sink;
const adapters = harness.sink_adapters;
const gapless = harness.gapless;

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
    var sink = tap.asSink();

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

    const report = try seq.runToSink(&sink);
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
    var sink = null_sink.asSink();
    try std.testing.expectError(error.EmptyQueue, seq.runToSink(&sink));
}

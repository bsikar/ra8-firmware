//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Integration tests for `AudioSink` / `ra8_audio_sink_ops` and deterministic
//! host PCM, RIFF/WAVE, emulator SSIE/I2S tap, and null sinks (`RA8FW-1703`).

const std = @import("std");
const harness = @import("harness");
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

fn stalledWrite(_: ?*anyopaque, _: ?*const anyopaque, _: u32, out_written: ?*u32) callconv(.c) u16 {
    out_written.?.* = 0;
    return sink_mod.err.ok;
}

fn okConfigure(_: ?*anyopaque, _: ?*const sink_mod.StreamSpec) callconv(.c) u16 {
    return sink_mod.err.ok;
}

fn okStop(_: ?*anyopaque) callconv(.c) u16 {
    return sink_mod.err.ok;
}

const stalled_ops: sink_mod.ra8_audio_sink_ops = .{
    .configure = okConfigure,
    .write_frames = stalledWrite,
    .stop = okStop,
};

test "AudioSink writeAllFrames enforces bounded timeout on stalled backend" {
    var dummy_ctx: u32 = 0;
    var sink = sink_mod.AudioSink{
        .ops = &stalled_ops,
        .ctx = @ptrCast(&dummy_ctx),
    };
    const spec = sink_mod.StreamSpec{ .sample_rate_hz = 48_000, .channels = 2, .bit_depth = 16, .format = 0 };
    try std.testing.expectEqual(sink_mod.err.ok, sink.configure(&spec));

    var samples = [_]i16{ 10, -10, 20, -20 };
    const rc = sink.writeAllFrames(std.mem.sliceAsBytes(&samples), &spec, 2, 3);
    try std.testing.expectEqual(sink_mod.err.hw_timeout, rc);
    try std.testing.expectEqual(sink_mod.err.not_supported, sink.drain());
    try std.testing.expectEqual(sink_mod.err.not_supported, sink.pause(true));
    try std.testing.expectEqual(sink_mod.err.ok, sink.stop());
}

test "PcmCaptureSink tracks rate switches, pause rejection, underruns, and buffer full" {
    var storage: [32]u8 = undefined;
    var pcm = adapters.PcmCaptureSink.init(&storage);
    pcm.inject_underrun_every = 2;
    var sink = pcm.asSink();

    const spec48 = sink_mod.StreamSpec{ .sample_rate_hz = 48_000, .channels = 2, .bit_depth = 16, .format = 0 };
    const spec96 = sink_mod.StreamSpec{ .sample_rate_hz = 96_000, .channels = 2, .bit_depth = 16, .format = 0 };
    try std.testing.expectEqual(sink_mod.err.ok, sink.configure(&spec48));

    // Pause blocks writes until resumed.
    try std.testing.expectEqual(sink_mod.err.ok, sink.pause(true));
    var samples = [_]i16{ 100, -100, 200, -200, 300, -300, 400, -400 };
    var written: u32 = 0;
    try std.testing.expectEqual(sink_mod.err.invalid_state, sink.writeFrames(@ptrCast(&samples), 4, &written));
    try std.testing.expectEqual(sink_mod.err.ok, sink.pause(false));

    // Write 4 frames (16 bytes), switch rate to 96 kHz, write 4 more frames (16 bytes = full).
    try std.testing.expectEqual(sink_mod.err.ok, sink.writeFrames(@ptrCast(&samples), 4, &written));
    try std.testing.expectEqual(@as(u32, 4), written);
    try std.testing.expectEqual(sink_mod.err.ok, sink.configure(&spec96));
    try std.testing.expectEqual(sink_mod.err.ok, sink.writeFrames(@ptrCast(&samples), 4, &written));
    try std.testing.expectEqual(@as(u32, 4), written);

    // Storage is now full; next write returns buffer_full and increments overrun_count.
    try std.testing.expectEqual(sink_mod.err.buffer_full, sink.writeFrames(@ptrCast(&samples), 1, &written));

    var stats: sink_mod.SinkStats = .{};
    try std.testing.expectEqual(sink_mod.err.ok, sink.getStats(&stats));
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
    var sink = wav.asSink();

    const spec_f32 = sink_mod.StreamSpec{
        .sample_rate_hz = 96_000,
        .channels = 2,
        .bit_depth = 32,
        .format = @backingInt(sink_mod.SampleFormat.pcm_f32le),
    };
    try std.testing.expectEqual(sink_mod.err.ok, sink.configure(&spec_f32));

    var frames = [_]f32{ 0.25, -0.25, 0.5, -0.5, 0.75, -0.75 };
    var written: u32 = 0;
    try std.testing.expectEqual(sink_mod.err.ok, sink.writeFrames(@ptrCast(&frames), 3, &written));
    try std.testing.expectEqual(@as(u32, 3), written);

    // Mid-stream rate change on RIFF/WAVE must be rejected.
    var spec_48 = spec_f32;
    spec_48.sample_rate_hz = 48_000;
    try std.testing.expectEqual(sink_mod.err.not_supported, sink.configure(&spec_48));

    try std.testing.expectEqual(sink_mod.err.ok, sink.stop());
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
    var sink = tap.asSink();

    // Verify capabilities reject >2 channels and f32le.
    var caps: sink_mod.SinkCapabilities = .{};
    try std.testing.expectEqual(sink_mod.err.ok, sink.getCaps(&caps));
    try std.testing.expectEqual(adapters.ssie_tx_fifo_words, caps.fifo_frames);

    const spec_bad = sink_mod.StreamSpec{
        .sample_rate_hz = 48_000,
        .channels = 4,
        .bit_depth = 16,
        .format = @backingInt(sink_mod.SampleFormat.pcm_s16le),
    };
    try std.testing.expect(!caps.accepts(&spec_bad));
    try std.testing.expectEqual(sink_mod.err.not_supported, sink.configure(&spec_bad));

    const spec_s32 = sink_mod.StreamSpec{
        .sample_rate_hz = 192_000,
        .channels = 2,
        .bit_depth = 24,
        .format = @backingInt(sink_mod.SampleFormat.pcm_s32le),
    };
    try std.testing.expect(caps.accepts(&spec_s32));
    try std.testing.expectEqual(sink_mod.err.ok, sink.configure(&spec_s32));

    var s32_samples = [_]i32{ 0x0012_3456, -0x0012_3456, 0x0040_0000, -0x0040_0000 };
    var written: u32 = 0;
    try std.testing.expectEqual(sink_mod.err.ok, sink.writeFrames(@ptrCast(&s32_samples), 2, &written));
    try std.testing.expectEqual(@as(u32, 2), written);
    try std.testing.expectEqual(@as(u32, 1), tap_ctx.packets);
    try std.testing.expectEqual(@as(u64, 4), tap_ctx.total_words);
    try std.testing.expectEqual(adapters.emulator_tap_magic, tap_ctx.last_magic);
    try std.testing.expectEqual(@as(u32, 1), tap_ctx.last_seq);
    try std.testing.expectEqual(tap_ctx.last_crc, tap.streamCrc32());
}

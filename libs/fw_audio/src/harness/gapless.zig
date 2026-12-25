//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap gapless multi-codec playback harness (`RA8FW-1704`).
//!
//! Coordinates seamless FLAC -> Opus -> MP3 -> AAC (and arbitrary queued)
//! track transitions with exact per-codec encoder-delay and trailing-padding
//! trim, an active DSP EQ/gain hook trait whose filter state persists across
//! same-rate boundaries, and deterministic zero-drop / zero-click continuity
//! verification against any `AudioSink`.

const std = @import("std");
const sink_mod = @import("sink.zig");

pub const AudioSink = sink_mod.AudioSink;
pub const SampleFormat = sink_mod.SampleFormat;
pub const StreamSpec = sink_mod.StreamSpec;

/// Maximum queued tracks in a single zero-heap sequencer run.
pub const max_queued_tracks: usize = 16;
/// Maximum channels handled by the zero-heap stereo staging pipeline.
pub const max_pipeline_channels: usize = 2;
/// Maximum decoded frames returned per producer call (covers MP3 1152 / AAC 1024 / Opus 960).
pub const max_decode_block_frames: usize = 1152;
/// Fixed output chunk size submitted to the active DSP hook and `AudioSink`.
pub const output_chunk_frames: usize = 256;

/// Codec identifiers covering the full `fw_audio` lossless & lossy matrix.
pub const CodecId = enum(u8) {
    pcm = 0,
    flac = 1,
    wav = 2,
    alac = 3,
    dsd = 4,
    opus = 5,
    mp3 = 6,
    aac = 7,

    pub fn name(self: CodecId) []const u8 {
        return switch (self) {
            .pcm => "PCM",
            .flac => "FLAC",
            .wav => "WAV",
            .alac => "ALAC",
            .dsd => "DSD",
            .opus => "Opus",
            .mp3 => "MP3",
            .aac => "AAC-LC",
        };
    }

    /// Standard encoder/decoder priming delay (leading frames to trim) at 48 kHz.
    pub fn standardEncoderDelay(self: CodecId) u32 {
        return switch (self) {
            .pcm, .flac, .wav, .alac, .dsd => 0,
            .opus => 312, // RFC 7845 typical OpusHead pre_skip
            .mp3 => 1105, // LAME encoder delay (576) + Layer III synthesis delay (529)
            .aac => 1024, // ISO/IEC 14496-3 AAC-LC priming frame
        };
    }

    /// Native codec frame granularity in samples per channel.
    pub fn nativeBlockFrames(self: CodecId) u32 {
        return switch (self) {
            .pcm, .wav => 512,
            .flac, .alac, .dsd => 1024,
            .opus => 960,
            .mp3 => 1152,
            .aac => 1024,
        };
    }
};

/// Static framing and gapless-trim metadata for one queued track.
pub const TrackDescriptor = struct {
    track_id: u32 = 0,
    codec: CodecId = .flac,
    sample_rate_hz: u32 = 48_000,
    channels: u8 = 2,
    bit_depth: u8 = 16,
    /// Total raw frames emitted by the decoder before leading/trailing trim.
    total_raw_frames: u64 = 0,
    /// Leading encoder/priming delay frames discarded before active audio begins.
    encoder_delay_frames: u32 = 0,
    /// Trailing padding frames discarded after active audio ends.
    trailing_padding_frames: u32 = 0,
    /// Nominal decoder burst size (must be `<= max_decode_block_frames`).
    native_block_frames: u32 = 1024,

    /// Exact number of active audio frames expected after gapless trim.
    pub fn expectedActiveFrames(self: *const TrackDescriptor) u64 {
        const trim: u64 = @as(u64, self.encoder_delay_frames) + @as(u64, self.trailing_padding_frames);
        if (self.total_raw_frames <= trim) return 0;
        return self.total_raw_frames - trim;
    }

    /// Validate track geometry against pipeline bounds.
    pub fn isValid(self: *const TrackDescriptor) bool {
        if (self.channels == 0 or self.channels > max_pipeline_channels) return false;
        if (self.sample_rate_hz < sink_mod.min_sample_rate_hz or
            self.sample_rate_hz > sink_mod.max_sample_rate_hz) return false;
        if (self.native_block_frames == 0 or self.native_block_frames > max_decode_block_frames) return false;
        return self.expectedActiveFrames() > 0;
    }
};

/// Hardware-neutral decoder producer trait supplying interleaved `i32` PCM blocks
/// (16-bit signed values in `[-32768, 32767]` for s16le output, or full s32le).
pub const CodecProducer = struct {
    ctx: *anyopaque,
    descriptor: TrackDescriptor,
    /// Decode next block into `out_interleaved`, returning frames produced (0 = EOF).
    decode_block_fn: *const fn (ctx: *anyopaque, out_interleaved: []i32) u32,
    reset_fn: ?*const fn (ctx: *anyopaque) void = null,

    pub fn decodeBlock(self: *const CodecProducer, out_interleaved: []i32) u32 {
        return self.decode_block_fn(self.ctx, out_interleaved);
    }

    pub fn reset(self: *const CodecProducer) void {
        if (self.reset_fn) |f| f(self.ctx);
    }
};

/// Active DSP processing hook trait executed on continuous post-splice blocks.
pub const DspHook = struct {
    ctx: *anyopaque,
    /// Process `frames` interleaved samples in-place without heap allocation.
    process_fn: *const fn (
        ctx: *anyopaque,
        interleaved: []i32,
        frames: u32,
        channels: u8,
        sample_rate_hz: u32,
    ) void,
    /// Optional notification invoked when the sequencer transitions codecs.
    on_track_change_fn: ?*const fn (
        ctx: *anyopaque,
        prev_codec: CodecId,
        next_codec: CodecId,
        sample_rate_hz: u32,
    ) void = null,
    active: bool = true,
};

/// Built-in freestanding stereo biquad EQ + linear gain hook.
/// Preserves filter delay lines across same-rate gapless transitions so codec
/// handoffs never introduce transient clicks.
pub const BiquadEqGainHook = struct {
    // Normalized Direct Form II Transposed biquad coefficients (unity default).
    b0: f64 = 1.0,
    b1: f64 = 0.0,
    b2: f64 = 0.0,
    a1: f64 = 0.0,
    a2: f64 = 0.0,
    /// Linear gain stage (e.g., ReplayGain / pre-amp multiplier).
    gain: f64 = 1.0,
    /// Output clamp magnitude (32767 for 16-bit PCM, 2147483647 for 32-bit PCM).
    clamp_max: i32 = 32_767,
    clamp_min: i32 = -32_768,
    // Per-channel DF-II transposed state.
    z1: [max_pipeline_channels]f64 = .{ 0.0, 0.0 },
    z2: [max_pipeline_channels]f64 = .{ 0.0, 0.0 },
    active_sample_rate_hz: u32 = 0,
    blocks_processed: u64 = 0,
    frames_processed: u64 = 0,
    track_transitions_seen: u32 = 0,
    state_resets: u32 = 0,

    /// Construct a gentle low-pass / tonal shelf EQ with linear gain for testing
    /// active DSP continuity across multi-codec transitions.
    pub fn initShelfEq(gain_linear: f64, alpha: f64) BiquadEqGainHook {
        // First-order smoothing embedded in biquad form: y[n] = (1-a)*x[n] + a*y[n-1],
        // guaranteeing DC gain = 1.0 and smooth continuous response across splices.
        const safe_alpha = if (std.math.isFinite(alpha)) alpha else 0.0;
        const safe_gain = if (std.math.isFinite(gain_linear)) gain_linear else 0.0;
        const clamped_a = @max(0.0, @min(0.95, safe_alpha));
        return .{
            .b0 = 1.0 - clamped_a,
            .b1 = 0.0,
            .b2 = 0.0,
            .a1 = -clamped_a,
            .a2 = 0.0,
            .gain = safe_gain,
        };
    }

    pub fn asHook(self: *BiquadEqGainHook) DspHook {
        return .{
            .ctx = @ptrCast(self),
            .process_fn = biquadProcess,
            .on_track_change_fn = biquadTrackChange,
            .active = true,
        };
    }

    pub fn resetState(self: *BiquadEqGainHook) void {
        self.z1 = .{ 0.0, 0.0 };
        self.z2 = .{ 0.0, 0.0 };
        self.state_resets += 1;
    }
};

fn biquadCast(ctx: *anyopaque) *BiquadEqGainHook {
    return @ptrCast(@alignCast(ctx));
}

fn biquadProcess(
    ctx: *anyopaque,
    interleaved: []i32,
    frames: u32,
    channels: u8,
    sample_rate_hz: u32,
) void {
    const self = biquadCast(ctx);
    if (self.active_sample_rate_hz == 0) {
        self.active_sample_rate_hz = sample_rate_hz;
    } else if (self.active_sample_rate_hz != sample_rate_hz) {
        self.active_sample_rate_hz = sample_rate_hz;
        self.resetState();
    }

    const ch_count: usize = @min(@as(usize, channels), max_pipeline_channels);
    var f: usize = 0;
    while (f < frames) : (f += 1) {
        var c: usize = 0;
        while (c < ch_count) : (c += 1) {
            const idx = f * ch_count + c;
            const x: f64 = @as(f64, @floatFromInt(interleaved[idx])) * self.gain;
            const y = self.b0 * x + self.z1[c];
            if (!std.math.isFinite(y)) {
                self.z1[c] = 0.0;
                self.z2[c] = 0.0;
                interleaved[idx] = 0;
                continue;
            }
            const next_z1 = self.b1 * x - self.a1 * y + self.z2[c];
            const next_z2 = self.b2 * x - self.a2 * y;
            self.z1[c] = if (std.math.isFinite(next_z1)) next_z1 else 0.0;
            self.z2[c] = if (std.math.isFinite(next_z2)) next_z2 else 0.0;

            const rounded = @round(y);
            const lo: f64 = @floatFromInt(self.clamp_min);
            const hi: f64 = @floatFromInt(self.clamp_max);
            const clamped = @max(lo, @min(hi, rounded));
            interleaved[idx] = @intFromFloat(clamped);
        }
    }
    self.blocks_processed += 1;
    self.frames_processed += frames;
}

fn biquadTrackChange(
    ctx: *anyopaque,
    _: CodecId,
    _: CodecId,
    sample_rate_hz: u32,
) void {
    const self = biquadCast(ctx);
    self.track_transitions_seen += 1;
    if (self.active_sample_rate_hz != 0 and self.active_sample_rate_hz != sample_rate_hz) {
        self.active_sample_rate_hz = sample_rate_hz;
        self.resetState();
    }
}

/// Deterministic synthetic codec producer emitting a phase-continuous stereo
/// waveform wrapped inside codec-specific encoder-delay and trailing-padding
/// envelopes. Used to verify mathematically exact zero-drop gapless splices.
pub const PhaseContinuousProducer = struct {
    descriptor: TrackDescriptor,
    /// Global active sample index at which this track's active region starts.
    global_active_offset: u64,
    /// Tone frequency in Hz (L = freq_hz, R = freq_hz with 90-degree phase shift).
    tone_hz: f64 = 440.0,
    /// Peak amplitude in sample units (e.g., 16000 for s16le).
    amplitude: f64 = 16_000.0,
    /// Raw frames emitted so far (including leading/trailing envelopes).
    raw_cursor: u64 = 0,
    /// Fault injection: prematurely truncate this many raw frames before EOF.
    inject_drop_frames: u32 = 0,

    pub fn init(
        track_id: u32,
        codec: CodecId,
        sample_rate_hz: u32,
        active_frames: u64,
        global_active_offset: u64,
        trailing_padding: u32,
    ) PhaseContinuousProducer {
        const delay = codec.standardEncoderDelay();
        const block = codec.nativeBlockFrames();
        return .{
            .descriptor = .{
                .track_id = track_id,
                .codec = codec,
                .sample_rate_hz = sample_rate_hz,
                .channels = 2,
                .bit_depth = 16,
                .total_raw_frames = @as(u64, delay) + active_frames + @as(u64, trailing_padding),
                .encoder_delay_frames = delay,
                .trailing_padding_frames = trailing_padding,
                .native_block_frames = block,
            },
            .global_active_offset = global_active_offset,
        };
    }

    pub fn asProducer(self: *PhaseContinuousProducer) CodecProducer {
        return .{
            .ctx = @ptrCast(self),
            .descriptor = self.descriptor,
            .decode_block_fn = phaseDecodeBlock,
            .reset_fn = phaseReset,
        };
    }

    /// Expected stereo sample pair at a global active frame index.
    pub fn sampleAt(self: *const PhaseContinuousProducer, global_frame: u64) [2]i32 {
        const sr: f64 = @floatFromInt(self.descriptor.sample_rate_hz);
        const phase = (2.0 * std.math.pi * self.tone_hz * @as(f64, @floatFromInt(global_frame))) / sr;
        const left: i32 = @intFromFloat(@round(@sin(phase) * self.amplitude));
        const right: i32 = @intFromFloat(@round(@cos(phase) * self.amplitude));
        return .{ left, right };
    }
};

fn phaseCast(ctx: *anyopaque) *PhaseContinuousProducer {
    return @ptrCast(@alignCast(ctx));
}

fn phaseReset(ctx: *anyopaque) void {
    const self = phaseCast(ctx);
    self.raw_cursor = 0;
}

fn phaseDecodeBlock(ctx: *anyopaque, out_interleaved: []i32) u32 {
    const self = phaseCast(ctx);
    const ch: usize = self.descriptor.channels;
    const effective_total = if (self.descriptor.total_raw_frames > self.inject_drop_frames)
        self.descriptor.total_raw_frames - self.inject_drop_frames
    else
        0;
    if (self.raw_cursor >= effective_total) return 0;

    const remaining = effective_total - self.raw_cursor;
    const cap_frames: u64 = @min(
        @as(u64, self.descriptor.native_block_frames),
        @as(u64, out_interleaved.len / ch),
    );
    const to_emit: u32 = @intCast(@min(remaining, cap_frames));

    const delay: u64 = self.descriptor.encoder_delay_frames;
    const active_end: u64 = delay + self.descriptor.expectedActiveFrames();

    var f: u32 = 0;
    while (f < to_emit) : (f += 1) {
        const raw_idx = self.raw_cursor + f;
        const off: usize = @as(usize, f) * ch;
        if (raw_idx < delay) {
            // Deliberate priming sentinel (high-amplitude spike): proves trimmer removed it.
            out_interleaved[off] = -28_000;
            if (ch > 1) out_interleaved[off + 1] = 28_000;
        } else if (raw_idx < active_end) {
            const active_rel = raw_idx - delay;
            const pair = self.sampleAt(self.global_active_offset + active_rel);
            out_interleaved[off] = pair[0];
            if (ch > 1) out_interleaved[off + 1] = pair[1];
        } else {
            // Deliberate trailing padding sentinel: proves trimmer removed it.
            out_interleaved[off] = 29_000;
            if (ch > 1) out_interleaved[off + 1] = -29_000;
        }
    }
    self.raw_cursor += to_emit;
    return to_emit;
}

/// Audit record for one codec-to-codec transition.
pub const TransitionEvent = struct {
    from_codec: CodecId = .pcm,
    to_codec: CodecId = .pcm,
    output_frame_index: u64 = 0,
    trimmed_trailing_prev: u32 = 0,
    trimmed_leading_next: u32 = 0,
    max_channel_delta: u32 = 0,
    dsp_active: bool = false,
    continuity_ok: bool = false,
};

/// End-to-end verification summary returned by `GaplessSequencer.runToSink`.
pub const ContinuityReport = struct {
    tracks_completed: u32 = 0,
    transitions_count: u32 = 0,
    expected_active_frames: u64 = 0,
    emitted_frames: u64 = 0,
    dropped_frames: u64 = 0,
    total_trimmed_leading: u64 = 0,
    total_trimmed_trailing: u64 = 0,
    max_splice_delta: u32 = 0,
    max_allowed_splice_delta: u32 = 0,
    zero_drop_ok: bool = false,
    all_splices_continuous: bool = false,
    transitions: [max_queued_tracks]TransitionEvent = @splat(.{}),

    pub fn passed(self: *const ContinuityReport) bool {
        return self.zero_drop_ok and self.all_splices_continuous and self.dropped_frames == 0;
    }
};

pub const SequencerError = error{
    QueueFull,
    EmptyQueue,
    InvalidTrack,
    FormatMismatch,
    SinkFailed,
};

/// Bounded zero-heap gapless multi-codec sequencer.
pub const GaplessSequencer = struct {
    output_spec: StreamSpec,
    max_allowed_splice_delta: u32,
    queue: [max_queued_tracks]?CodecProducer = @splat(null),
    queue_len: usize = 0,
    dsp_hook: ?DspHook = null,

    // Fixed internal scratch buffers (zero heap allocation).
    decode_buf: [max_decode_block_frames * max_pipeline_channels]i32 = @splat(0),
    stage_buf: [output_chunk_frames * max_pipeline_channels]i32 = @splat(0),
    stage_frames: u32 = 0,
    s16_out_buf: [output_chunk_frames * max_pipeline_channels]i16 = @splat(0),
    s32_out_buf: [output_chunk_frames * max_pipeline_channels]i32 = @splat(0),

    // Post-DSP continuity tracking across track boundaries.
    emitted_total: u64 = 0,
    prev_sample_valid: bool = false,
    prev_sample: [max_pipeline_channels]i32 = .{ 0, 0 },
    pending_boundary: bool = false,
    pending_transition_idx: usize = 0,

    pub fn init(output_spec: StreamSpec, max_allowed_splice_delta: u32) GaplessSequencer {
        return .{
            .output_spec = output_spec,
            .max_allowed_splice_delta = max_allowed_splice_delta,
        };
    }

    pub fn attachDsp(self: *GaplessSequencer, hook: ?DspHook) void {
        self.dsp_hook = hook;
    }

    pub fn enqueue(self: *GaplessSequencer, producer: CodecProducer) SequencerError!void {
        if (self.queue_len >= max_queued_tracks) return error.QueueFull;
        if (!producer.descriptor.isValid()) return error.InvalidTrack;
        if (producer.descriptor.channels != self.output_spec.channels or
            producer.descriptor.sample_rate_hz != self.output_spec.sample_rate_hz)
        {
            return error.FormatMismatch;
        }
        self.queue[self.queue_len] = producer;
        self.queue_len += 1;
    }

    /// Execute the queued playlist seamlessly into `audio_sink`, returning a
    /// complete continuity and zero-drop verification report.
    pub fn runToSink(self: *GaplessSequencer, audio_sink: *AudioSink) SequencerError!ContinuityReport {
        if (self.queue_len == 0) return error.EmptyQueue;
        if (self.output_spec.validate() != sink_mod.err.ok) return error.FormatMismatch;
        if (audio_sink.configure(&self.output_spec) != sink_mod.err.ok) return error.SinkFailed;

        var report = ContinuityReport{
            .max_allowed_splice_delta = self.max_allowed_splice_delta,
            .all_splices_continuous = true,
        };
        self.stage_frames = 0;
        self.emitted_total = 0;
        self.prev_sample_valid = false;
        self.pending_boundary = false;

        const ch: usize = self.output_spec.channels;
        var prev_codec: ?CodecId = null;
        var prev_trailing_trimmed: u32 = 0;

        for (0..self.queue_len) |idx| {
            const prod = self.queue[idx] orelse continue;
            const desc = prod.descriptor;
            const expected_active = desc.expectedActiveFrames();
            report.expected_active_frames += expected_active;

            if (prev_codec) |pc| {
                // Record boundary transition metadata; delta is filled on the first
                // post-DSP sample of the new track.
                const t_idx = report.transitions_count;
                if (t_idx < max_queued_tracks) {
                    report.transitions[t_idx] = .{
                        .from_codec = pc,
                        .to_codec = desc.codec,
                        .output_frame_index = self.emitted_total + self.stage_frames,
                        .trimmed_trailing_prev = prev_trailing_trimmed,
                        .trimmed_leading_next = 0,
                        .max_channel_delta = 0,
                        .dsp_active = if (self.dsp_hook) |h| h.active else false,
                        .continuity_ok = false,
                    };
                    self.pending_boundary = true;
                    self.pending_transition_idx = t_idx;
                    report.transitions_count += 1;
                }
                if (self.dsp_hook) |h| {
                    if (h.active) {
                        if (h.on_track_change_fn) |cb| {
                            cb(h.ctx, pc, desc.codec, desc.sample_rate_hz);
                        }
                    }
                }
            }

            var raw_seen: u64 = 0;
            var active_emitted_track: u64 = 0;
            var leading_trimmed: u32 = 0;
            var trailing_trimmed: u32 = 0;
            const delay: u64 = desc.encoder_delay_frames;
            const active_end: u64 = delay + expected_active;

            while (true) {
                const decoded = @min(
                    prod.decodeBlock(self.decode_buf[0 .. max_decode_block_frames * ch]),
                    @as(u32, max_decode_block_frames),
                );
                if (decoded == 0) break;

                var f: u32 = 0;
                while (f < decoded) : (f += 1) {
                    const global_raw = raw_seen + f;
                    if (global_raw < delay) {
                        leading_trimmed += 1;
                        continue;
                    }
                    if (global_raw >= active_end) {
                        trailing_trimmed += 1;
                        continue;
                    }

                    // Active sample frame: push directly into continuous staging buffer.
                    const src_off = @as(usize, f) * ch;
                    const dst_off = @as(usize, self.stage_frames) * ch;
                    for (0..ch) |c| {
                        self.stage_buf[dst_off + c] = self.decode_buf[src_off + c];
                    }
                    self.stage_frames += 1;
                    active_emitted_track += 1;

                    if (self.pending_boundary and self.pending_transition_idx < max_queued_tracks) {
                        report.transitions[self.pending_transition_idx].trimmed_leading_next = leading_trimmed;
                    }

                    if (self.stage_frames == output_chunk_frames) {
                        try self.flushStageToSink(audio_sink, &report);
                    }
                }
                raw_seen += decoded;
            }

            report.total_trimmed_leading += leading_trimmed;
            report.total_trimmed_trailing += trailing_trimmed;
            if (active_emitted_track < expected_active) {
                report.dropped_frames += (expected_active - active_emitted_track);
            }
            report.tracks_completed += 1;
            prev_codec = desc.codec;
            prev_trailing_trimmed = trailing_trimmed;
        }

        if (self.stage_frames > 0) {
            try self.flushStageToSink(audio_sink, &report);
        }

        const drain_rc = audio_sink.drain();
        if (drain_rc != sink_mod.err.ok and drain_rc != sink_mod.err.not_supported) {
            return error.SinkFailed;
        }

        report.emitted_frames = self.emitted_total;
        report.zero_drop_ok = (report.emitted_frames == report.expected_active_frames) and
            (report.dropped_frames == 0);
        return report;
    }

    fn flushStageToSink(
        self: *GaplessSequencer,
        audio_sink: *AudioSink,
        report: *ContinuityReport,
    ) SequencerError!void {
        const frames = self.stage_frames;
        if (frames == 0) return;
        const ch: usize = self.output_spec.channels;
        const sample_count = @as(usize, frames) * ch;

        // Run active DSP hook over the continuous chunk (may span a track boundary!).
        if (self.dsp_hook) |h| {
            if (h.active) {
                h.process_fn(
                    h.ctx,
                    self.stage_buf[0..sample_count],
                    frames,
                    self.output_spec.channels,
                    self.output_spec.sample_rate_hz,
                );
            }
        }

        // Check splice continuity at exact post-DSP boundary index if inside this chunk.
        const chunk_start = self.emitted_total;
        for (0..frames) |f| {
            const global_out = chunk_start + f;
            const off = f * ch;
            if (self.pending_boundary and self.pending_transition_idx < max_queued_tracks) {
                const tr = &report.transitions[self.pending_transition_idx];
                if (global_out == tr.output_frame_index) {
                    var max_d: u32 = 0;
                    if (self.prev_sample_valid) {
                        for (0..ch) |c| {
                            const diff: i64 = @as(i64, self.stage_buf[off + c]) - @as(i64, self.prev_sample[c]);
                            const mag: u32 = @intCast(@abs(diff));
                            if (mag > max_d) max_d = mag;
                        }
                    }
                    tr.max_channel_delta = max_d;
                    tr.continuity_ok = max_d <= self.max_allowed_splice_delta;
                    if (max_d > report.max_splice_delta) report.max_splice_delta = max_d;
                    if (!tr.continuity_ok) report.all_splices_continuous = false;
                    self.pending_boundary = false;
                }
            }
            for (0..ch) |c| {
                self.prev_sample[c] = self.stage_buf[off + c];
            }
            self.prev_sample_valid = true;
        }

        // Serialize stage_buf into output format and write to AudioSink.
        const fmt = SampleFormat.fromByte(self.output_spec.format) orelse return error.FormatMismatch;
        const rc: u16 = switch (fmt) {
            .pcm_s16le => blk: {
                for (0..sample_count) |i| {
                    const v = @max(-32_768, @min(32_767, self.stage_buf[i]));
                    self.s16_out_buf[i] = @intCast(v);
                }
                const bytes = std.mem.sliceAsBytes(self.s16_out_buf[0..sample_count]);
                break :blk audio_sink.writeAllFrames(bytes, &self.output_spec, frames, 16);
            },
            .pcm_s32le => blk: {
                @memcpy(self.s32_out_buf[0..sample_count], self.stage_buf[0..sample_count]);
                const bytes = std.mem.sliceAsBytes(self.s32_out_buf[0..sample_count]);
                break :blk audio_sink.writeAllFrames(bytes, &self.output_spec, frames, 16);
            },
            else => return error.FormatMismatch,
        };
        if (rc != sink_mod.err.ok) return error.SinkFailed;

        self.emitted_total += frames;
        self.stage_frames = 0;
    }
};

test "FLAC -> Opus -> MP3 -> AAC gapless transition achieves zero drops and smooth splice" {
    const sr: u32 = 48_000;
    const per_track: u64 = 1200;

    var flac = PhaseContinuousProducer.init(1, .flac, sr, per_track, 0, 0);
    var opus = PhaseContinuousProducer.init(2, .opus, sr, per_track, per_track, 120);
    var mp3 = PhaseContinuousProducer.init(3, .mp3, sr, per_track, per_track * 2, 240);
    var aac = PhaseContinuousProducer.init(4, .aac, sr, per_track, per_track * 3, 180);

    var eq = BiquadEqGainHook.initShelfEq(0.9, 0.25);
    var null_sink = sink_mod.NullSink{};
    var sink = null_sink.asSink();

    const spec = StreamSpec{
        .sample_rate_hz = sr,
        .channels = 2,
        .bit_depth = 16,
        .format = @backingInt(SampleFormat.pcm_s16le),
    };
    // At 440 Hz, 48 kHz, amplitude 16000, max single-sample step is ~922 LSB.
    var seq = GaplessSequencer.init(spec, 1100);
    seq.attachDsp(eq.asHook());

    try seq.enqueue(flac.asProducer());
    try seq.enqueue(opus.asProducer());
    try seq.enqueue(mp3.asProducer());
    try seq.enqueue(aac.asProducer());

    const report = try seq.runToSink(&sink);
    try std.testing.expect(report.passed());
    try std.testing.expectEqual(@as(u32, 4), report.tracks_completed);
    try std.testing.expectEqual(@as(u32, 3), report.transitions_count);
    try std.testing.expectEqual(per_track * 4, report.emitted_frames);
    try std.testing.expectEqual(@as(u64, 0), report.dropped_frames);
    try std.testing.expectEqual(@as(u64, 312 + 1105 + 1024), report.total_trimmed_leading);
    try std.testing.expectEqual(@as(u64, 120 + 240 + 180), report.total_trimmed_trailing);
    try std.testing.expectEqual(@as(u32, 0), eq.state_resets);
    try std.testing.expectEqual(@as(u32, 3), eq.track_transitions_seen);
}

test "continuity monitor catches dropped frames and phase discontinuities" {
    const sr: u32 = 48_000;
    var flac = PhaseContinuousProducer.init(1, .flac, sr, 600, 0, 0);
    // Deliberately drop 50 frames from track 1 and jump phase on track 2!
    flac.inject_drop_frames = 50;
    var opus = PhaseContinuousProducer.init(2, .opus, sr, 600, 625, 0);

    var null_sink = sink_mod.NullSink{};
    var sink = null_sink.asSink();

    const spec = StreamSpec{ .sample_rate_hz = sr, .channels = 2, .bit_depth = 16, .format = 0 };
    var seq = GaplessSequencer.init(spec, 1100);
    try seq.enqueue(flac.asProducer());
    try seq.enqueue(opus.asProducer());

    const report = try seq.runToSink(&sink);
    try std.testing.expect(!report.passed());
    try std.testing.expectEqual(@as(u64, 50), report.dropped_frames);
    try std.testing.expect(!report.zero_drop_ok);
    try std.testing.expect(!report.all_splices_continuous);
}

test "adversarial: BiquadEqGainHook sanitizes NaN/Inf coefficients and input without trapping" {
    var eq = BiquadEqGainHook.initShelfEq(std.math.nan(f64), std.math.inf(f64));
    eq.gain = std.math.inf(f64);
    const hook = eq.asHook();
    var buf = [_]i32{ 1000, -1000, 2000, -2000 };
    hook.process_fn(hook.ctx, &buf, 2, 2, 48_000);
    for (buf) |s| try std.testing.expectEqual(@as(i32, 0), s);
}

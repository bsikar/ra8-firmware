//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Real `fw_audio` DSP-backed `AudioPipeline` implementation for `cpu1`.
//!
//! Signal flow per stereo frame (zero heap allocation, freestanding Cortex-M33):
//!   PcmSource -> fw_audio.dsp.GaplessPipeline (delay/padding trim + ring)
//!             -> fw_audio.dsp.ParametricEq10F64 (10-band ISO EQ)
//!             -> fw_audio.dsp.CrossfeedF64 (Bauer/Meier crossfeed)
//!             -> fw_audio.dsp.ReplayGainPreamp (EBU R128/ReplayGain + peak limiter)
//!             -> SoftMuteRamp (0.5 dB volume + clickless hardware/user mute ramp)
//!             -> fw_audio.dsp.StereoDither (TPDF/noise-shaped 16/24/32-bit quantizer)
//!             -> PcmSink (I2S DMA / DAC output buffer).

const std = @import("std");
const dsp = @import("fw_audio_dsp");
const protocol = @import("protocol.zig");
const queue_mod = @import("queue.zig");
const daemon_mod = @import("daemon.zig");

/// Maximum stereo frames processed in a single internal DSP chunk.
pub const chunk_frames: usize = 128;

/// Default de-click ramp length in stereo frames (64 frames = 1.33 ms @ 48 kHz).
pub const default_ramp_frames: u32 = 64;

/// Result of reading decoded floating-point stereo PCM frames from a codec source.
pub const SourceRead = struct {
    frames_read: usize = 0,
    end_of_track: bool = false,
    underrun: bool = false,
    codec_error: bool = false,
};

/// Pure-Zig vtable supplying decoded normalized stereo `[-1.0, 1.0]` PCM frames
/// (implemented by `fw_audio` lossless/lossy decoders or host test generators).
pub const PcmSource = struct {
    ptr: *anyopaque,
    openTrack: *const fn (ctx: *anyopaque, track: *const queue_mod.QueueTrack, start_ms: u32) bool,
    prepareNext: *const fn (ctx: *anyopaque, next_track: *const queue_mod.QueueTrack) bool,
    commitNext: *const fn (ctx: *anyopaque, next_track: *const queue_mod.QueueTrack) bool,
    readFrames: *const fn (ctx: *anyopaque, out: [][2]f64) SourceRead,
    seekMs: *const fn (ctx: *anyopaque, position_ms: u32) bool,
};

/// Pure-Zig vtable receiving quantized stereo PCM frames ready for I2S/DAC DMA.
pub const PcmSink = struct {
    ptr: *anyopaque,
    /// Consumes stereo 24-bit (sign-extended in `i32`), 16-bit, or 32-bit PCM frames.
    /// Returns the number of frames accepted.
    writeFrames: *const fn (ctx: *anyopaque, frames: []const [2]i32, sample_rate_hz: u32, bit_depth: u8) usize,
};

/// Preset 10-band ISO EQ curves in 0.5 dB steps (`31.25 Hz .. 16 kHz`).
pub fn presetBandsHalfDb(preset: protocol.EqPreset) [10]i8 {
    return switch (preset) {
        .flat, .custom => .{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },
        .bass_boost => .{ 8, 7, 5, 2, 0, 0, 0, 0, 1, 2 },
        .vocal => .{ -2, -1, 0, 2, 4, 5, 4, 2, 0, -1 },
        .classical => .{ 2, 1, 0, 0, 0, 0, 1, 2, 3, 3 },
        .jazz => .{ 3, 2, 1, 0, -1, 0, 2, 3, 2, 1 },
        .rock => .{ 5, 4, 2, 0, -2, -1, 2, 4, 5, 4 },
    };
}

/// Clickless linear per-sample volume and soft-mute ramp.
pub const SoftMuteRamp = struct {
    current_gain: f64 = 0.0,
    target_gain: f64 = 0.0,
    step_per_frame: f64 = 0.0,
    remaining_frames: u32 = 0,
    ramp_frames: u32 = default_ramp_frames,

    pub fn setTarget(self: *SoftMuteRamp, target: f64) void {
        const clamped = std.math.clamp(target, 0.0, 2.0);
        self.target_gain = clamped;
        const n = @max(self.ramp_frames, 1);
        self.step_per_frame = (clamped - self.current_gain) / @as(f64, @floatFromInt(n));
        self.remaining_frames = n;
    }

    pub fn snapTo(self: *SoftMuteRamp, gain: f64) void {
        const clamped = std.math.clamp(gain, 0.0, 2.0);
        self.current_gain = clamped;
        self.target_gain = clamped;
        self.step_per_frame = 0.0;
        self.remaining_frames = 0;
    }

    pub fn isSettledSilent(self: *const SoftMuteRamp) bool {
        return self.target_gain == 0.0 and self.current_gain == 0.0 and self.remaining_frames == 0;
    }

    pub inline fn nextGain(self: *SoftMuteRamp) f64 {
        if (self.remaining_frames > 0) {
            self.remaining_frames -= 1;
            if (self.remaining_frames == 0) {
                self.current_gain = self.target_gain;
            } else {
                self.current_gain += self.step_per_frame;
            }
        }
        return self.current_gain;
    }
};

/// Runtime telemetry exposed by `DspAudioPipeline`.
pub const DspMetrics = struct {
    active_sample_rate_hz: u32 = 44_100,
    active_bit_depth: u8 = 24,
    active_codec: protocol.AudioCodec = .unknown,
    frames_output: u64 = 0,
    gapless_transitions_seen: u32 = 0,
    limiter_engaged_frames: u64 = 0,
    hardware_muted: bool = false,
};

/// Real zero-heap `fw_audio` DSP pipeline implementing `daemon.AudioPipeline`.
pub const DspAudioPipeline = struct {
    pub const GaplessBuf = dsp.GaplessPipeline(1024, 512, 8);

    source: PcmSource,
    sink: PcmSink,
    gapless: GaplessBuf = .{},
    eq: dsp.ParametricEq10F64,
    crossfeed: dsp.CrossfeedF64,
    preamp: dsp.ReplayGainPreamp,
    dither: dsp.StereoDither,
    ramp: SoftMuteRamp = .{},

    cfg: daemon_mod.DspConfig = .{},
    sample_rate_hz: u32 = 48_000,
    bit_depth: u8 = 24,
    codec: protocol.AudioCodec = .unknown,
    track_loudness_gain_db: f64 = 0.0,
    hardware_muted: bool = false,
    source_eof_reached: bool = false,
    frames_output: u64 = 0,
    gapless_transitions_seen: u32 = 0,

    pub fn init(
        source: PcmSource,
        sink: PcmSink,
        dither_mode: dsp.DitherMode,
        ramp_frames: u32,
    ) DspAudioPipeline {
        const rate: f64 = 48_000.0;
        var self: DspAudioPipeline = .{
            .source = source,
            .sink = sink,
            .eq = dsp.ParametricEq10F64.init(rate) catch .{
                .sample_rate_hz = rate,
                .specs = @splat(.{
                    .kind = .peaking_eq,
                    .freq_hz = 1000.0,
                    .q = 1.4142135623730951,
                    .gain_db = 0.0,
                    .enabled = false,
                }),
                .bands = @splat(dsp.biquad.StereoBiquadF64.init(dsp.biquad.CoeffsF64.bypass())),
            },
            .crossfeed = dsp.CrossfeedF64.initPreset(rate, .bypass) catch .{
                .sample_rate_hz = rate,
                .cfg = .{ .enabled = false },
                .alpha = 0.0,
                .g_cross = 0.0,
            },
            .preamp = dsp.ReplayGainPreamp.init(rate, .{}) catch .{
                .sample_rate_hz = rate,
                .effective_gain = 1.0,
                .ceiling = 1.0,
                .release_coeff = 0.0,
            },
            .dither = dsp.StereoDither.init(dither_mode, 0x5241_3841_0000_0001),
            .ramp = .{ .ramp_frames = @max(ramp_frames, 1) },
        };
        self.ramp.snapTo(volumeLinear(self.cfg.volume_half_db));
        return self;
    }

    /// Sets per-track ReplayGain / EBU R128 loudness delta in dB (e.g. from track tags).
    pub fn setTrackLoudnessGainDb(self: *DspAudioPipeline, gain_db: f64) void {
        const clean_db = if (std.math.isFinite(gain_db)) gain_db else 0.0;
        self.track_loudness_gain_db = std.math.clamp(clean_db, -24.0, 24.0);
        self.reconfigureLoudness();
    }

    /// Engages or releases hardware break-before-make soft-mute smoothly via `SoftMuteRamp`.
    pub fn setHardwareMute(self: *DspAudioPipeline, muted: bool) void {
        if (self.hardware_muted == muted) return;
        self.hardware_muted = muted;
        self.updateRampTarget();
    }

    pub fn isSoftMuteSettled(self: *const DspAudioPipeline) bool {
        return self.ramp.isSettledSilent();
    }

    pub fn metrics(self: *const DspAudioPipeline) DspMetrics {
        return .{
            .active_sample_rate_hz = self.sample_rate_hz,
            .active_bit_depth = self.bit_depth,
            .active_codec = self.codec,
            .frames_output = self.frames_output,
            .gapless_transitions_seen = self.gapless_transitions_seen,
            .limiter_engaged_frames = self.preamp.limiter_engaged_frames,
            .hardware_muted = self.hardware_muted,
        };
    }

    /// Returns a `daemon.AudioPipeline` vtable bound to this DSP pipeline.
    pub fn audioPipeline(self: *DspAudioPipeline) daemon_mod.AudioPipeline {
        return .{
            .ptr = @ptrCast(self),
            .openTrack = vtableOpenTrack,
            .prepareNext = vtablePrepareNext,
            .commitGapless = vtableCommitGapless,
            .renderFrames = vtableRenderFrames,
            .seekMs = vtableSeekMs,
            .applyDsp = vtableApplyDsp,
        };
    }

    pub fn openTrack(self: *DspAudioPipeline, track: *const queue_mod.QueueTrack, start_ms: u32) bool {
        if (!self.source.openTrack(self.source.ptr, track, start_ms)) return false;

        self.gapless.reset();
        self.source_eof_reached = false;
        self.configureStreamMetadata(track);

        const trim = makeTrimSpec(track);
        self.gapless.beginTrack(trim) catch return false;
        return true;
    }

    pub fn prepareNext(self: *DspAudioPipeline, next_track: *const queue_mod.QueueTrack) bool {
        return self.source.prepareNext(self.source.ptr, next_track);
    }

    pub fn commitGapless(self: *DspAudioPipeline, next_track: *const queue_mod.QueueTrack) bool {
        if (!self.source.commitNext(self.source.ptr, next_track)) return false;
        self.source_eof_reached = false;
        self.configureStreamMetadata(next_track);

        const trim = makeTrimSpec(next_track);
        self.gapless.beginTrack(trim) catch return false;
        return true;
    }

    pub fn seekMs(self: *DspAudioPipeline, position_ms: u32) bool {
        if (!self.source.seekMs(self.source.ptr, position_ms)) return false;
        self.gapless.reset();
        self.eq.reset();
        self.crossfeed.reset();
        self.preamp.reset();
        self.source_eof_reached = false;
        return true;
    }

    pub fn applyDsp(self: *DspAudioPipeline, cfg: *const daemon_mod.DspConfig) void {
        self.cfg = cfg.*;
        self.reconfigureEq();
        self.reconfigureCrossfeed();
        self.reconfigureLoudness();
        self.updateRampTarget();
    }

    pub fn renderFrames(self: *DspAudioPipeline, max_frames: u32) daemon_mod.RenderOutcome {
        if (max_frames == 0) return .{};

        var total_produced: u32 = 0;
        var remaining: usize = max_frames;

        var raw_buf: [chunk_frames][2]f64 = undefined;
        var work_buf: [chunk_frames][2]f64 = undefined;
        var out_buf: [chunk_frames][2]i32 = undefined;

        while (remaining > 0) {
            const want = @min(remaining, chunk_frames);

            // Top up the gapless ring buffer from the codec source until we have
            // enough post-trim frames or hit end-of-track / underrun.
            while (self.gapless.bufferedFrames() < want and !self.source_eof_reached) {
                const need = @min(chunk_frames, self.gapless.ring.freeSpace());
                if (need == 0) break;

                const src_res = self.source.readFrames(self.source.ptr, raw_buf[0..need]);
                if (src_res.codec_error) return .{ .frames_produced = total_produced, .codec_error = true };
                if (src_res.underrun and src_res.frames_read == 0) {
                    if (total_produced > 0) return .{ .frames_produced = total_produced };
                    return .{ .underrun = true };
                }

                const n_read = @min(src_res.frames_read, need);
                if (n_read > 0) {
                    _ = self.gapless.pushDecodedFrames(raw_buf[0..n_read]) catch {
                        return .{ .frames_produced = total_produced, .codec_error = true };
                    };
                }
                if (src_res.end_of_track) {
                    self.gapless.finishTrack();
                    self.source_eof_reached = true;
                    break;
                }
                if (src_res.frames_read == 0) break;
            }

            const read_rep = self.gapless.readFrames(work_buf[0..want]);
            if (read_rep.transition != null) {
                self.gapless_transitions_seen += 1;
            }

            if (read_rep.frames_read == 0) {
                if (self.source_eof_reached) {
                    return .{ .frames_produced = total_produced, .end_of_track = true };
                }
                if (total_produced > 0) return .{ .frames_produced = total_produced };
                return .{ .underrun = true };
            }

            const n = read_rep.frames_read;
            const frames = work_buf[0..n];

            // 1. 10-band ISO parametric EQ (if enabled)
            if (self.cfg.eq_enabled) {
                self.eq.processFrames(frames);
            }

            // 2. Bauer / Meier headphone crossfeed (if enabled)
            if (self.cfg.crossfeed_enabled and self.cfg.crossfeed_preset != .off) {
                self.crossfeed.processFrames(frames);
            }

            // 3. EBU R128 / ReplayGain loudness normalization + peak ceiling limiter
            if (self.cfg.loudness_mode != .off) {
                self.preamp.processFrames(frames);
            }

            // 4. Clickless volume + hardware/user soft-mute ramp
            for (frames) |*f| {
                const g = self.ramp.nextGain();
                f[0] *= g;
                f[1] *= g;
            }

            // 5. Stereo TPDF / noise-shaped dither quantization to target bit depth
            self.quantizeFrames(frames, out_buf[0..n]);

            // 6. Push quantized PCM frames to the output sink
            const raw_written = self.sink.writeFrames(
                self.sink.ptr,
                out_buf[0..n],
                self.sample_rate_hz,
                self.bit_depth,
            );
            const written = @min(raw_written, n);
            total_produced +|= @intCast(written);
            self.frames_output +|= written;
            remaining -= n;

            if (written < n) {
                return .{ .frames_produced = total_produced };
            }
            if (self.source_eof_reached and self.gapless.bufferedFrames() == 0) {
                return .{ .frames_produced = total_produced, .end_of_track = true };
            }
        }

        return .{ .frames_produced = total_produced };
    }

    fn quantizeFrames(self: *DspAudioPipeline, in_frames: []const [2]f64, out_frames: [][2]i32) void {
        switch (self.bit_depth) {
            16 => {
                for (in_frames, out_frames) |f, *dst| {
                    const q = self.dither.quantizeFrame16(f);
                    dst.* = .{ q[0], q[1] };
                }
            },
            32 => {
                _ = self.dither.quantizeBlock32(in_frames, out_frames);
            },
            else => {
                for (in_frames, out_frames) |f, *dst| {
                    dst.* = self.dither.quantizeFrame24(f);
                }
            },
        }
    }

    fn configureStreamMetadata(self: *DspAudioPipeline, track: *const queue_mod.QueueTrack) void {
        const new_rate = if (track.sample_rate_hz == 0) 48_000 else track.sample_rate_hz;
        const rate_changed = new_rate != self.sample_rate_hz;
        self.sample_rate_hz = new_rate;
        self.bit_depth = if (track.bit_depth == 0) 24 else track.bit_depth;
        self.codec = track.codec;

        if (rate_changed) {
            const fs: f64 = @floatFromInt(self.sample_rate_hz);
            self.eq = dsp.ParametricEq10F64.init(fs) catch self.eq;
            self.reconfigureEq();
            self.reconfigureCrossfeed();
            self.reconfigureLoudness();
        }
    }

    fn reconfigureEq(self: *DspAudioPipeline) void {
        const bands = if (self.cfg.eq_preset == .custom)
            self.cfg.eq_bands_half_db
        else
            presetBandsHalfDb(self.cfg.eq_preset);

        const nyquist = @as(f64, @floatFromInt(self.sample_rate_hz)) * 0.48;
        for (0..10) |i| {
            const freq = dsp.biquad.default_iso_freqs[i];
            const gain_db = @as(f64, @floatFromInt(bands[i])) * 0.5;
            const enabled = self.cfg.eq_enabled and bands[i] != 0 and freq < nyquist;
            self.eq.setBand(i, .{
                .kind = .peaking_eq,
                .freq_hz = freq,
                .q = 1.4142135623730951,
                .gain_db = gain_db,
                .enabled = enabled,
            }) catch {};
        }
    }

    fn reconfigureCrossfeed(self: *DspAudioPipeline) void {
        const fs: f64 = @floatFromInt(self.sample_rate_hz);
        const preset: dsp.CrossfeedPreset = if (!self.cfg.crossfeed_enabled)
            .bypass
        else switch (self.cfg.crossfeed_preset) {
            .off => .bypass,
            .subtle => .subtle,
            .meier => .meier_natural,
            .bauer => .default,
            .strong => .cmoy,
        };
        self.crossfeed = dsp.CrossfeedF64.initPreset(fs, preset) catch self.crossfeed;
    }

    fn reconfigureLoudness(self: *DspAudioPipeline) void {
        const fs: f64 = @floatFromInt(self.sample_rate_hz);
        const preamp_db = @as(f64, @floatFromInt(self.cfg.loudness_preamp_tenth_db)) * 0.1;
        const mode_offset_db: f64 = switch (self.cfg.loudness_mode) {
            .off => 0.0,
            .track, .album => self.track_loudness_gain_db,
            .ebu_r128 => self.track_loudness_gain_db,
        };
        self.preamp = dsp.ReplayGainPreamp.init(fs, .{
            .replaygain_db = mode_offset_db,
            .preamp_db = preamp_db,
            .prevent_clipping = true,
        }) catch self.preamp;
    }

    fn updateRampTarget(self: *DspAudioPipeline) void {
        if (self.hardware_muted or self.cfg.muted) {
            self.ramp.setTarget(0.0);
        } else {
            self.ramp.setTarget(volumeLinear(self.cfg.volume_half_db));
        }
    }

    fn vtableOpenTrack(ctx: *anyopaque, track: *const queue_mod.QueueTrack, start_ms: u32) bool {
        const self: *DspAudioPipeline = @ptrCast(@alignCast(ctx));
        return self.openTrack(track, start_ms);
    }

    fn vtablePrepareNext(ctx: *anyopaque, next_track: *const queue_mod.QueueTrack) bool {
        const self: *DspAudioPipeline = @ptrCast(@alignCast(ctx));
        return self.prepareNext(next_track);
    }

    fn vtableCommitGapless(ctx: *anyopaque, next_track: *const queue_mod.QueueTrack) bool {
        const self: *DspAudioPipeline = @ptrCast(@alignCast(ctx));
        return self.commitGapless(next_track);
    }

    fn vtableRenderFrames(ctx: *anyopaque, max_frames: u32) daemon_mod.RenderOutcome {
        const self: *DspAudioPipeline = @ptrCast(@alignCast(ctx));
        return self.renderFrames(max_frames);
    }

    fn vtableSeekMs(ctx: *anyopaque, position_ms: u32) bool {
        const self: *DspAudioPipeline = @ptrCast(@alignCast(ctx));
        return self.seekMs(position_ms);
    }

    fn vtableApplyDsp(ctx: *anyopaque, cfg: *const daemon_mod.DspConfig) void {
        const self: *DspAudioPipeline = @ptrCast(@alignCast(ctx));
        self.applyDsp(cfg);
    }
};

fn volumeLinear(volume_half_db: i16) f64 {
    if (volume_half_db <= protocol.min_volume_half_db) return 0.0;
    const db = @as(f64, @floatFromInt(volume_half_db)) * 0.5;
    return std.math.pow(f64, 10.0, db / 20.0);
}

fn mapCodecKind(codec: protocol.AudioCodec) dsp.CodecKind {
    return switch (codec) {
        .flac => .flac,
        .mp3 => .mp3,
        .aac => .aac_lc,
        .opus => .opus,
        .alac, .pcm, .dsd, .vorbis, .unknown => .pcm,
    };
}

fn makeTrimSpec(track: *const queue_mod.QueueTrack) dsp.TrackTrimSpec {
    const rate = if (track.sample_rate_hz == 0) 48_000 else track.sample_rate_hz;
    return .{
        .track_id = track.track_id,
        .codec = mapCodecKind(track.codec),
        .sample_rate_hz = rate,
        .encoder_delay_frames = track.encoder_delay_samples,
        .padding_frames = @min(@as(u32, track.encoder_padding_samples), 512),
        .total_content_frames = null,
    };
}

test "DspAudioPipeline guards NaN loudness gain and clamps buggy source/sink frame counts" {
    var dummy: u8 = 0;
    const bad_src = PcmSource{
        .ptr = &dummy,
        .openTrack = struct {
            fn f(_: *anyopaque, _: *const queue_mod.QueueTrack, _: u32) bool {
                return true;
            }
        }.f,
        .prepareNext = struct {
            fn f(_: *anyopaque, _: *const queue_mod.QueueTrack) bool {
                return true;
            }
        }.f,
        .commitNext = struct {
            fn f(_: *anyopaque, _: *const queue_mod.QueueTrack) bool {
                return true;
            }
        }.f,
        .seekMs = struct {
            fn f(_: *anyopaque, _: u32) bool {
                return true;
            }
        }.f,
        .readFrames = struct {
            fn f(_: *anyopaque, buf: [][2]f64) SourceRead {
                @memset(buf, .{ 0.0, 0.0 });
                return .{ .frames_read = buf.len + 999, .end_of_track = true };
            }
        }.f,
    };
    const bad_sink = PcmSink{
        .ptr = &dummy,
        .writeFrames = struct {
            fn f(_: *anyopaque, buf: []const [2]i32, _: u32, _: u8) usize {
                return buf.len + 500;
            }
        }.f,
    };
    var pipe = DspAudioPipeline.init(bad_src, bad_sink, .none, 0);
    pipe.setTrackLoudnessGainDb(std.math.nan(f64));
    try std.testing.expectEqual(@as(f64, 0.0), pipe.track_loudness_gain_db);
    var tr = queue_mod.QueueTrack{ .track_id = 1, .sample_rate_hz = 48_000, .bit_depth = 24, .codec = .pcm };
    try std.testing.expect(pipe.openTrack(&tr, 0));
    const out = pipe.renderFrames(16);
    try std.testing.expectEqual(@as(u32, 16), out.frames_produced);
}

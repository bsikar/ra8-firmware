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

const rpc = @import("fw_rpc");
const audio = @import("root.zig");
const proto = audio.protocol;

const SinePcmSource = struct {
    sample_rate_hz: u32 = 48_000,
    freq_hz: f64 = 1_000.0,
    amp_l: f64 = 0.5,
    amp_r: f64 = 0.5,
    total_raw_frames: u64 = 4_800,
    cursor_frame: u64 = 0,
    phase_frame: u64 = 0,
    next_total_raw_frames: u64 = 4_800,
    next_freq_hz: f64 = 1_000.0,
    tracks_committed: u32 = 0,

    fn openTrack(ctx: *anyopaque, track: *const audio.QueueTrack, _: u32) bool {
        const self: *SinePcmSource = @ptrCast(@alignCast(ctx));
        self.sample_rate_hz = if (track.sample_rate_hz == 0) 48_000 else track.sample_rate_hz;
        self.cursor_frame = 0;
        return true;
    }

    fn prepareNext(_: *anyopaque, _: *const audio.QueueTrack) bool {
        return true;
    }

    fn commitNext(ctx: *anyopaque, track: *const audio.QueueTrack) bool {
        const self: *SinePcmSource = @ptrCast(@alignCast(ctx));
        self.sample_rate_hz = if (track.sample_rate_hz == 0) 48_000 else track.sample_rate_hz;
        self.total_raw_frames = self.next_total_raw_frames;
        self.freq_hz = self.next_freq_hz;
        self.cursor_frame = 0;
        self.tracks_committed += 1;
        return true;
    }

    fn readFrames(ctx: *anyopaque, out: [][2]f64) audio.SourceRead {
        const self: *SinePcmSource = @ptrCast(@alignCast(ctx));
        if (self.cursor_frame >= self.total_raw_frames) {
            return .{ .frames_read = 0, .end_of_track = true };
        }
        const avail: usize = @intCast(self.total_raw_frames - self.cursor_frame);
        const n = @min(out.len, avail);
        const fs: f64 = @floatFromInt(self.sample_rate_hz);
        const two_pi_f = 2.0 * std.math.pi * self.freq_hz / fs;

        for (0..n) |i| {
            const p: f64 = @floatFromInt(self.phase_frame);
            const s = @sin(two_pi_f * p);
            out[i] = .{ self.amp_l * s, self.amp_r * s };
            self.cursor_frame += 1;
            self.phase_frame += 1;
        }
        return .{
            .frames_read = n,
            .end_of_track = self.cursor_frame >= self.total_raw_frames,
        };
    }

    fn seekMs(ctx: *anyopaque, pos_ms: u32) bool {
        const self: *SinePcmSource = @ptrCast(@alignCast(ctx));
        self.cursor_frame = (@as(u64, pos_ms) * @as(u64, self.sample_rate_hz)) / 1000;
        return true;
    }

    fn iface(self: *SinePcmSource) audio.PcmSource {
        return .{
            .ptr = @ptrCast(self),
            .openTrack = openTrack,
            .prepareNext = prepareNext,
            .commitNext = commitNext,
            .readFrames = readFrames,
            .seekMs = seekMs,
        };
    }
};

/// Captures quantized PCM output frames into a fixed ring/linear buffer for analysis.
const CaptureSink = struct {
    pub const max_frames: usize = 8192;

    frames: [max_frames][2]i32 = @splat(.{ 0, 0 }),
    len: usize = 0,
    total_written: u64 = 0,
    last_rate_hz: u32 = 0,
    last_bit_depth: u8 = 0,

    fn reset(self: *CaptureSink) void {
        self.len = 0;
        self.total_written = 0;
    }

    fn writeFrames(ctx: *anyopaque, in_frames: []const [2]i32, sample_rate_hz: u32, bit_depth: u8) usize {
        const self: *CaptureSink = @ptrCast(@alignCast(ctx));
        self.last_rate_hz = sample_rate_hz;
        self.last_bit_depth = bit_depth;
        for (in_frames) |f| {
            if (self.len < max_frames) {
                self.frames[self.len] = f;
                self.len += 1;
            }
            self.total_written += 1;
        }
        return in_frames.len;
    }

    fn iface(self: *CaptureSink) audio.PcmSink {
        return .{
            .ptr = @ptrCast(self),
            .writeFrames = writeFrames,
        };
    }

    fn rmsChannel(self: *const CaptureSink, start: usize, end: usize, ch: usize) f64 {
        const hi = @min(end, self.len);
        if (hi <= start) return 0.0;
        var sum_sq: f64 = 0.0;
        for (start..hi) |i| {
            const v: f64 = @floatFromInt(self.frames[i][ch]);
            sum_sq += v * v;
        }
        return @sqrt(sum_sq / @as(f64, @floatFromInt(hi - start)));
    }

    fn maxPeakAbs(self: *const CaptureSink, start: usize, end: usize) i32 {
        const hi = @min(end, self.len);
        var peak: i32 = 0;
        for (start..hi) |i| {
            const l = if (self.frames[i][0] < 0) -self.frames[i][0] else self.frames[i][0];
            const r = if (self.frames[i][1] < 0) -self.frames[i][1] else self.frames[i][1];
            peak = @max(peak, @max(l, r));
        }
        return peak;
    }

    fn maxSampleStep(self: *const CaptureSink, start: usize, end: usize) i32 {
        const hi = @min(end, self.len);
        if (hi <= start + 1) return 0;
        var max_diff: i32 = 0;
        for (start + 1..hi) |i| {
            inline for (0..2) |ch| {
                const diff = self.frames[i][ch] - self.frames[i - 1][ch];
                const ad = if (diff < 0) -diff else diff;
                if (ad > max_diff) max_diff = ad;
            }
        }
        return max_diff;
    }
};

/// Mock DAC + Relay hardware verifying `HardwareSinkAdapter` invariants.
const MockHwSink = struct {
    muted: bool = true,
    atten_half_db: u8 = 40,
    route: proto.OutputRoute = .se_3_5mm,
    rail: proto.AmpRailLevel = .off,
    sample_rate_hz: u32 = 48_000,
    bit_depth: u8 = 24,
    faults: u16 = proto.FaultBits.none,
    relay_switch_frame: ?usize = null,
    relay_switched_while_unmuted: bool = false,
    sink_ref: ?*const CaptureSink = null,

    fn dacMute(ctx: *anyopaque, muted: bool) bool {
        const self: *MockHwSink = @ptrCast(@alignCast(ctx));
        self.muted = muted;
        return true;
    }

    fn dacAtten(ctx: *anyopaque, atten: u8) bool {
        const self: *MockHwSink = @ptrCast(@alignCast(ctx));
        self.atten_half_db = atten;
        return true;
    }

    fn dacFormat(ctx: *anyopaque, rate_hz: u32, bits: u8, _: proto.AudioCodec) bool {
        const self: *MockHwSink = @ptrCast(@alignCast(ctx));
        self.sample_rate_hz = rate_hz;
        self.bit_depth = bits;
        return true;
    }

    fn relayRoute(ctx: *anyopaque, route: proto.OutputRoute) bool {
        const self: *MockHwSink = @ptrCast(@alignCast(ctx));
        if (!self.muted or self.rail != .off) self.relay_switched_while_unmuted = true;
        self.route = route;
        if (self.sink_ref) |s| self.relay_switch_frame = s.len;
        return true;
    }

    fn relayAmp(ctx: *anyopaque, rail: proto.AmpRailLevel) bool {
        const self: *MockHwSink = @ptrCast(@alignCast(ctx));
        self.rail = rail;
        return true;
    }

    fn relayFaults(ctx: *anyopaque) u16 {
        const self: *MockHwSink = @ptrCast(@alignCast(ctx));
        return self.faults;
    }

    fn dacControl(self: *MockHwSink) audio.DacControl {
        return .{
            .ptr = @ptrCast(self),
            .setMute = dacMute,
            .setAttenHalfDb = dacAtten,
            .configureFormat = dacFormat,
        };
    }

    fn relayControl(self: *MockHwSink) audio.RelayControl {
        return .{
            .ptr = @ptrCast(self),
            .setOutputRoute = relayRoute,
            .setAmpRail = relayAmp,
            .readFaultBits = relayFaults,
        };
    }
};

const DspRig = struct {
    wires: [2][8 * proto.Env.max_frame]u8 = undefined,
    loop: rpc.Loopback = undefined,
    client_rx: [proto.Env.max_frame]u8 = undefined,
    client_tx: [proto.Env.max_frame]u8 = undefined,
    server_rx: [proto.Env.max_frame]u8 = undefined,
    server_tx: [proto.Env.max_frame]u8 = undefined,
    shared: audio.SharedSnapshot = .{},
    source: SinePcmSource = .{},
    sink: CaptureSink = .{},
    hw_mock: MockHwSink = .{},
    dsp_pipe: audio.DspAudioPipeline = undefined,
    hw_adapter: audio.HardwareSinkAdapter = undefined,
    daemon: audio.AudioDaemon = undefined,
    client: audio.AudioClient = undefined,
    now_ms: u64 = 0,

    fn init(self: *DspRig, dither_mode: dsp.DitherMode) !void {
        self.* = .{};
        self.hw_mock.sink_ref = &self.sink;
        self.loop = rpc.Loopback.init(&self.wires[0], &self.wires[1]);
        self.dsp_pipe = audio.DspAudioPipeline.init(
            self.source.iface(),
            self.sink.iface(),
            dither_mode,
            64,
        );
        self.hw_adapter = audio.HardwareSinkAdapter.init(
            self.hw_mock.dacControl(),
            self.hw_mock.relayControl(),
            &self.dsp_pipe,
        );
        self.daemon = audio.AudioDaemon.init(
            self.dsp_pipe.audioPipeline(),
            self.hw_adapter.asAmpHardware(),
            .{},
            &self.shared,
        );
        self.daemon.attachRpc(self.loop.b(), &self.server_rx);
        self.client = audio.AudioClient.init(self.loop.a(), &self.client_rx, &self.client_tx, &self.shared);

        try self.client.greet();
        self.step(10, 0);
        try std.testing.expect(self.client.isReady());
    }

    fn step(self: *DspRig, dt_ms: u64, render_frames: u32) void {
        self.now_ms += dt_ms;
        self.daemon.tick(self.now_ms, &self.server_tx, render_frames);
        _ = self.client.poll() catch {};
    }

    fn settleRouting(self: *DspRig) void {
        var i: usize = 0;
        while (i < 12) : (i += 1) {
            self.step(10, 0);
        }
    }
};

test "real PCM volume gain accuracy (0 dB vs -6 dB) and 10-band 1 kHz EQ boost" {
    var rig: DspRig = undefined;
    try rig.init(.none);
    rig.source.freq_hz = 1_000.0;
    rig.source.amp_l = 0.25;
    rig.source.amp_r = 0.25;
    rig.source.total_raw_frames = 20_000;

    const track = [_]proto.QueueTrackWire{
        .{ .track_id = 1, .duration_ms = 5_000, .sample_rate_hz = 48_000, .bit_depth = 24, .codec = .flac },
    };
    _ = try rig.client.setQueue(&track, 0, .off, proto.QueueFlags.autoplay, 0);
    _ = try rig.client.setVolumeHalfDb(0); // 0.0 dB unity
    rig.settleRouting();

    // Render 512 frames @ 0.0 dB (skip initial 64-frame unmute ramp when measuring RMS)
    rig.step(10, 512);
    const rms_unity = rig.sink.rmsChannel(128, 512, 0);
    // Expected 24-bit peak = 0.25 * 8_388_607 -> RMS = peak / sqrt(2) ~= 1_482_910
    try std.testing.expectApproxEqRel(@as(f64, 1_482_910.0), rms_unity, 0.02);
    try std.testing.expectEqual(@as(u32, 48_000), rig.sink.last_rate_hz);
    try std.testing.expectEqual(@as(u8, 24), rig.sink.last_bit_depth);

    // Drop volume by -6.0 dB (-12 half-dB steps -> amplitude ratio 10^(-6/20) ~= 0.5012)
    _ = try rig.client.setVolumeHalfDb(-12);
    rig.step(10, 512);
    const rms_minus6 = rig.sink.rmsChannel(640, 1024, 0);
    try std.testing.expectApproxEqRel(@as(f64, 0.5012), rms_minus6 / rms_unity, 0.02);

    // Enable 10-band EQ with +6.0 dB (+12 half-dB) peaking boost on band 5 (1000 Hz)
    var bands: [10]i8 = @splat(0);
    bands[5] = 12;
    _ = try rig.client.setEq(true, .custom, bands);
    rig.step(10, 1024);
    const rms_eq_boost = rig.sink.rmsChannel(1400, 2048, 0);
    // -6 dB volume + +6 dB 1 kHz EQ ~= unity!
    try std.testing.expectApproxEqRel(@as(f64, 1.0), rms_eq_boost / rms_unity, 0.05);
}

test "real PCM Bauer/Meier crossfeed bleeds low-frequency energy L -> R cleanly" {
    var rig: DspRig = undefined;
    try rig.init(.none);
    rig.source.freq_hz = 250.0;
    rig.source.amp_l = 0.5;
    rig.source.amp_r = 0.0; // Pure left-channel signal
    rig.source.total_raw_frames = 20_000;

    const track = [_]proto.QueueTrackWire{
        .{ .track_id = 2, .duration_ms = 5_000, .sample_rate_hz = 48_000, .bit_depth = 24, .codec = .flac },
    };
    _ = try rig.client.setQueue(&track, 0, .off, proto.QueueFlags.autoplay, 0);
    _ = try rig.client.setVolumeHalfDb(0);
    rig.settleRouting();

    // Crossfeed OFF: right channel must be strictly silent (0 RMS)
    rig.step(10, 512);
    try std.testing.expectEqual(@as(f64, 0.0), rig.sink.rmsChannel(128, 512, 1));
    try std.testing.expect(rig.sink.rmsChannel(128, 512, 0) > 1_000_000.0);

    // Crossfeed ON (.meier): right channel receives substantial low-freq crossfeed bleed
    _ = try rig.client.setCrossfeed(true, .meier);
    rig.step(10, 1024);
    const rms_l = rig.sink.rmsChannel(900, 1536, 0);
    const rms_r = rig.sink.rmsChannel(900, 1536, 1);
    try std.testing.expect(rms_r > rms_l * 0.20);
    try std.testing.expect(rms_r < rms_l);
}

test "EBU R128 loudness normalization + peak limiter prevents clipping" {
    var rig: DspRig = undefined;
    try rig.init(.none);
    rig.source.freq_hz = 1_000.0;
    rig.source.amp_l = 0.8;
    rig.source.amp_r = 0.8;
    rig.source.total_raw_frames = 20_000;

    const track = [_]proto.QueueTrackWire{
        .{ .track_id = 3, .duration_ms = 5_000, .sample_rate_hz = 48_000, .bit_depth = 24, .codec = .flac },
    };
    _ = try rig.client.setQueue(&track, 0, .off, proto.QueueFlags.autoplay, 0);
    _ = try rig.client.setVolumeHalfDb(0);
    rig.dsp_pipe.setTrackLoudnessGainDb(6.0); // Hot +6 dB boost would clip without limiter
    _ = try rig.client.setLoudnessNorm(.ebu_r128, 0);
    rig.settleRouting();

    rig.step(10, 1024);
    // -1.0 dBFS ceiling in 24-bit = 0.89125 * 8_388_607 ~= 7_476_350
    const peak = rig.sink.maxPeakAbs(128, 1024);
    try std.testing.expect(peak <= 7_550_000);
    try std.testing.expect(rig.dsp_pipe.metrics().limiter_engaged_frames > 0);
}

test "gapless PCM transition trims encoder delay/padding with exact sample count" {
    var rig: DspRig = undefined;
    try rig.init(.tpdf);
    rig.source.freq_hz = 500.0;
    rig.source.amp_l = 0.4;
    rig.source.amp_r = 0.4;
    // Track 1 raw = 600 frames, delay = 64, padding = 36 => exact content = 500 frames
    rig.source.total_raw_frames = 600;
    // Track 2 raw = 500 frames, lossless (0 delay, 0 padding) => exact content = 500 frames
    rig.source.next_total_raw_frames = 500;
    rig.source.next_freq_hz = 1_000.0;

    const tracks = [_]proto.QueueTrackWire{
        .{
            .track_id = 10,
            .duration_ms = 0, // Let exact PCM EOF drive boundary
            .encoder_delay_samples = 64,
            .encoder_padding_samples = 36,
            .sample_rate_hz = 48_000,
            .bit_depth = 24,
            .codec = .mp3,
        },
        .{
            .track_id = 11,
            .duration_ms = 0,
            .encoder_delay_samples = 0,
            .encoder_padding_samples = 0,
            .sample_rate_hz = 48_000,
            .bit_depth = 24,
            .codec = .flac,
        },
    };
    _ = try rig.client.setQueue(&tracks, 0, .off, proto.QueueFlags.autoplay, 0);
    _ = try rig.client.setVolumeHalfDb(0);
    rig.settleRouting();

    // Pump enough frames to drain both tracks completely
    rig.step(10, 600);
    rig.step(10, 600);

    try std.testing.expectEqual(@as(u32, 1), rig.daemon.gapless_transitions);
    try std.testing.expectEqual(@as(u32, 1), rig.source.tracks_committed);
    try std.testing.expectEqual(@as(u64, 1_000), rig.sink.total_written);
    try std.testing.expectEqual(proto.PlaybackState.stopped, rig.client.status().state);
}

test "zero-click mute-before-switch relay change ramps smoothly to exact silence" {
    var rig: DspRig = undefined;
    try rig.init(.none);
    rig.source.freq_hz = 400.0;
    rig.source.amp_l = 0.75;
    rig.source.amp_r = 0.75;
    rig.source.total_raw_frames = 40_000;

    const track = [_]proto.QueueTrackWire{
        .{ .track_id = 20, .duration_ms = 5_000, .sample_rate_hz = 48_000, .bit_depth = 24, .codec = .flac },
    };
    _ = try rig.client.setQueue(&track, 0, .off, proto.QueueFlags.autoplay, 0);
    _ = try rig.client.setVolumeHalfDb(0);
    rig.settleRouting();

    // Steady-state playback before switch (256 frames)
    rig.step(5, 256);
    const steady_step = rig.sink.maxSampleStep(128, 256);
    try std.testing.expect(steady_step > 100_000);

    // Initiate output route change 3.5mm SE -> 4.4mm BAL while audio is streaming!
    const switch_start_frame = rig.sink.len;
    _ = try rig.client.setOutputRoute(.bal_4_4mm);

    // Stream 240 frames per 5 ms tick through the entire BBM transition (~65 ms)
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        rig.step(5, 240);
    }

    try std.testing.expectEqual(proto.OutputRoute.bal_4_4mm, rig.client.status().route);
    try std.testing.expect(!rig.hw_mock.relay_switched_while_unmuted);
    const relay_frame = rig.hw_mock.relay_switch_frame.?;

    // At the exact frame window when the physical relay switched, PCM output MUST be exact 0!
    try std.testing.expect(relay_frame > switch_start_frame + 64);
    try std.testing.expectEqual(@as(i32, 0), rig.sink.maxPeakAbs(relay_frame - 32, relay_frame + 32));

    // Zero click invariant: maximum adjacent-sample delta across the entire mute-down,
    // relay switch, and unmute-up window stays strictly bounded by the smooth ramp + sine slope
    // (never a full-scale step jump!).
    const transition_max_step = rig.sink.maxSampleStep(switch_start_frame, rig.sink.len);
    const full_scale_peak_24: i32 = 6_291_455; // 0.75 * 2^23
    try std.testing.expect(transition_max_step < @divTrunc(full_scale_peak_24, 8));

    // Audio cleanly resumed after unmute ramp
    try std.testing.expect(rig.sink.rmsChannel(rig.sink.len - 200, rig.sink.len, 0) > 1_000_000.0);
}

test "HardwareSinkAdapter syncs ES9039Q2M 0.5 dB attenuation, format, and comptime bind" {
    const FakeEs9039 = struct {
        muted: bool = false,
        atten: u8 = 0,
        pub fn mute(self: *@This()) !void {
            self.muted = true;
        }
        pub fn unmute(self: *@This()) !void {
            self.muted = false;
        }
        pub fn setStereoVolumeHalfDb(self: *@This(), atten: u8) !void {
            self.atten = atten;
        }
    };

    var fake_dac: FakeEs9039 = .{};
    const dac_ctl = audio.DacControl.bindEs9039q2m(FakeEs9039, &fake_dac);
    var hw_mock: MockHwSink = .{};
    var adapter = audio.HardwareSinkAdapter.init(dac_ctl, hw_mock.relayControl(), null);

    try std.testing.expectEqual(@as(u8, 0), audio.DacControl.halfDbToAtten(0));
    try std.testing.expectEqual(@as(u8, 35), audio.DacControl.halfDbToAtten(-35));
    try std.testing.expectEqual(@as(u8, 255), audio.DacControl.halfDbToAtten(-300));

    try std.testing.expect(adapter.syncVolumeHalfDb(-42));
    try std.testing.expectEqual(@as(u8, 42), fake_dac.atten);

    const amp_hw = adapter.asAmpHardware();
    try std.testing.expect(amp_hw.setDacMute(amp_hw.ptr, true));
    try std.testing.expect(fake_dac.muted);
    // Refuses desktop HV rail while route is 3.5mm SE
    try std.testing.expect(!amp_hw.setAmpStage(amp_hw.ptr, .desktop_12v));
    try std.testing.expect(amp_hw.setOutputRelay(amp_hw.ptr, .bal_4_4mm));
    try std.testing.expect(amp_hw.setAmpStage(amp_hw.ptr, .desktop_12v));
}

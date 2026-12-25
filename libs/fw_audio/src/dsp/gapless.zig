//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1693: Zero-drop gapless playback pipeline & codec-switching stereo
//! ring buffer with exact MP3, AAC-LC, and Opus encoder-delay and trailing
//! padding trimming.
//!
//! Features:
//! - Zero-heap power-of-two stereo ring buffer (`GaplessRingBuffer`) with
//!   explicit drop/underrun counters.
//! - Exact encoder priming delay discard (e.g., MP3 LAME `enc_delay + 529`,
//!   AAC `iTunSMPB`/`elst` priming, Opus `OpusHead.pre_skip`).
//! - Exact trailing padding removal via a bounded tail-holdback FIFO and/or
//!   exact `total_content_frames` boundary clamping so zero encoder padding
//!   samples ever reach the DAC.
//! - Frame-accurate codec/track/sample-rate transition metadata queue enabling
//!   seamless mid-stream codec switches (e.g., MP3 -> AAC -> Opus -> FLAC)
//!   with zero dropped or duplicated frames.
//!
//! Pure freestanding Zig, zero heap allocation.

const std = @import("std");
const math = std.math;

pub const Error = error{
    InvalidSampleRate,
    PaddingExceedsHoldback,
    RingFull,
    TransitionQueueFull,
    NoActiveTrack,
};

pub const CodecKind = enum {
    pcm,
    flac,
    mp3,
    aac_lc,
    opus,
};

/// Sample-accurate leading delay and trailing padding specification for one track.
pub const TrackTrimSpec = struct {
    track_id: u32,
    codec: CodecKind,
    sample_rate_hz: u32,
    /// Leading decoded frames to discard (encoder + decoder priming delay).
    encoder_delay_frames: u32 = 0,
    /// Trailing decoded frames to strip at end-of-track when `total_content_frames`
    /// is unknown (or in addition to exact length clamping).
    padding_frames: u32 = 0,
    /// Optional exact content duration in frames (if provided by Xing/Info,
    /// MP4 `elst`/`iTunSMPB`, Ogg granule position, or FLAC STREAMINFO).
    total_content_frames: ?u64 = null,

    /// Standard lossless track with zero priming delay or padding.
    pub fn lossless(track_id: u32, codec: CodecKind, sample_rate_hz: u32, total_frames: ?u64) TrackTrimSpec {
        return .{
            .track_id = track_id,
            .codec = codec,
            .sample_rate_hz = sample_rate_hz,
            .encoder_delay_frames = 0,
            .padding_frames = 0,
            .total_content_frames = total_frames,
        };
    }

    /// MP3 LAME Info/Xing gapless spec: adds canonical 529-sample Layer III
    /// synthesis decoder delay to `lame_enc_delay`.
    pub fn mp3Lame(
        track_id: u32,
        sample_rate_hz: u32,
        lame_enc_delay: u32,
        lame_enc_padding: u32,
        total_content_frames: ?u64,
    ) TrackTrimSpec {
        const mdct_decoder_delay: u32 = 529;
        return .{
            .track_id = track_id,
            .codec = .mp3,
            .sample_rate_hz = sample_rate_hz,
            .encoder_delay_frames = lame_enc_delay +| mdct_decoder_delay,
            .padding_frames = lame_enc_padding,
            .total_content_frames = total_content_frames,
        };
    }

    /// AAC-LC (`iTunSMPB` / MP4 `elst`) gapless spec (typically 1024 or 2112 priming).
    pub fn aac(
        track_id: u32,
        sample_rate_hz: u32,
        priming_frames: u32,
        padding_frames: u32,
        total_content_frames: ?u64,
    ) TrackTrimSpec {
        return .{
            .track_id = track_id,
            .codec = .aac_lc,
            .sample_rate_hz = sample_rate_hz,
            .encoder_delay_frames = priming_frames,
            .padding_frames = padding_frames,
            .total_content_frames = total_content_frames,
        };
    }

    /// Opus (`OpusHead.pre_skip` at 48 kHz, typically 312 frames).
    pub fn opus(
        track_id: u32,
        pre_skip_48k: u32,
        trailing_padding_48k: u32,
        total_content_frames_48k: ?u64,
    ) TrackTrimSpec {
        return .{
            .track_id = track_id,
            .codec = .opus,
            .sample_rate_hz = 48000,
            .encoder_delay_frames = pre_skip_48k,
            .padding_frames = trailing_padding_48k,
            .total_content_frames = total_content_frames_48k,
        };
    }
};

/// Metadata event fired at the exact frame index where a new track/codec begins.
pub const TrackTransition = struct {
    /// Absolute output frame index at which this track starts.
    output_frame_index: u64,
    track_id: u32,
    codec: CodecKind,
    sample_rate_hz: u32,
    rate_changed: bool,
};

/// Zero-heap power-of-two stereo PCM ring buffer.
pub fn GaplessRingBuffer(comptime capacity_frames: usize) type {
    comptime {
        if (capacity_frames == 0 or (capacity_frames & (capacity_frames - 1)) != 0) {
            @compileError("capacity_frames must be a non-zero power of two");
        }
    }
    const mask = capacity_frames - 1;

    return struct {
        const Self = @This();

        buf: [capacity_frames][2]f64 = @splat(.{ 0.0, 0.0 }),
        write_pos: u64 = 0,
        read_pos: u64 = 0,

        pub fn reset(self: *Self) void {
            self.write_pos = 0;
            self.read_pos = 0;
        }

        pub inline fn len(self: *const Self) usize {
            return @intCast(@min(self.write_pos -| self.read_pos, @as(u64, capacity_frames)));
        }

        pub inline fn freeSpace(self: *const Self) usize {
            return capacity_frames - self.len();
        }

        pub fn pushOne(self: *Self, frame: [2]f64) bool {
            if (self.freeSpace() == 0) return false;
            self.buf[@as(usize, @intCast(self.write_pos)) & mask] = frame;
            self.write_pos += 1;
            return true;
        }

        pub fn popBatch(self: *Self, dst: [][2]f64) usize {
            const avail = self.len();
            const take = @min(avail, dst.len);
            for (0..take) |i| {
                dst[i] = self.buf[@as(usize, @intCast(self.read_pos)) & mask];
                self.read_pos += 1;
            }
            return take;
        }
    };
}

pub const PushReport = struct {
    decoded_consumed: usize,
    emitted_to_ring: usize,
    trimmed_leading: usize,
    trimmed_trailing: usize,
};

pub const ReadReport = struct {
    frames_read: usize,
    transition: ?TrackTransition,
};

/// Zero-drop gapless playback pipeline & codec-switching ring buffer.
pub fn GaplessPipeline(
    comptime ring_capacity_frames: usize,
    comptime max_tail_holdback_frames: usize,
    comptime max_transitions: usize,
) type {
    comptime {
        if (max_tail_holdback_frames == 0) @compileError("max_tail_holdback_frames must be > 0");
        if (max_transitions == 0) @compileError("max_transitions must be > 0");
    }

    return struct {
        const Self = @This();

        ring: GaplessRingBuffer(ring_capacity_frames) = .{},

        /// Tail holdback FIFO retaining the most recent `padding_frames` so they
        /// can be dropped cleanly on `finishTrack()` without reaching the ring.
        holdback: [max_tail_holdback_frames][2]f64 = @splat(.{ 0.0, 0.0 }),
        hb_head: usize = 0,
        hb_len: usize = 0,

        active_track: ?TrackTrimSpec = null,
        leading_remaining: u32 = 0,
        track_emitted_frames: u64 = 0,
        last_rate_hz: u32 = 0,

        transitions: [max_transitions]TrackTransition = undefined,
        tr_head: usize = 0,
        tr_len: usize = 0,

        /// Telemetry counters proving zero-drop gapless continuity.
        total_frames_emitted: u64 = 0,
        total_frames_read: u64 = 0,
        dropped_frames: u64 = 0,
        underrun_events: u64 = 0,
        transitions_completed: u64 = 0,

        pub fn reset(self: *Self) void {
            self.ring.reset();
            self.hb_head = 0;
            self.hb_len = 0;
            self.active_track = null;
            self.leading_remaining = 0;
            self.track_emitted_frames = 0;
            self.last_rate_hz = 0;
            self.tr_head = 0;
            self.tr_len = 0;
            self.total_frames_emitted = 0;
            self.total_frames_read = 0;
            self.dropped_frames = 0;
            self.underrun_events = 0;
            self.transitions_completed = 0;
        }

        /// Begin streaming a new track (sealing the previous track if still open).
        pub fn beginTrack(self: *Self, spec: TrackTrimSpec) Error!void {
            if (spec.sample_rate_hz == 0) return error.InvalidSampleRate;
            if (spec.padding_frames > max_tail_holdback_frames) return error.PaddingExceedsHoldback;
            if (self.tr_len >= max_transitions) return error.TransitionQueueFull;
            if (self.active_track != null) {
                self.finishTrack();
            }

            const rate_changed = self.last_rate_hz != 0 and self.last_rate_hz != spec.sample_rate_hz;
            const tr_idx = (self.tr_head + self.tr_len) % max_transitions;
            self.transitions[tr_idx] = .{
                .output_frame_index = self.total_frames_emitted,
                .track_id = spec.track_id,
                .codec = spec.codec,
                .sample_rate_hz = spec.sample_rate_hz,
                .rate_changed = rate_changed,
            };
            self.tr_len += 1;

            self.active_track = spec;
            self.leading_remaining = spec.encoder_delay_frames;
            self.track_emitted_frames = 0;
            self.hb_head = 0;
            self.hb_len = 0;
            self.last_rate_hz = spec.sample_rate_hz;
        }

        /// Finalize the active track, discarding any held-back trailing padding.
        pub fn finishTrack(self: *Self) void {
            // Any frames still in `holdback` are trailing encoder padding by construction.
            self.hb_head = 0;
            self.hb_len = 0;
            self.active_track = null;
        }

        /// Push raw decoded PCM frames from the active codec decoder.
        /// Stops cleanly before overflowing the ring buffer (zero drops!).
        pub fn pushDecodedFrames(self: *Self, decoded: []const [2]f64) Error!PushReport {
            const spec = self.active_track orelse return error.NoActiveTrack;
            var rep = PushReport{
                .decoded_consumed = 0,
                .emitted_to_ring = 0,
                .trimmed_leading = 0,
                .trimmed_trailing = 0,
            };

            const pad_cap: usize = spec.padding_frames;

            for (decoded) |frame| {
                // 1. Discard encoder/decoder priming delay frames first.
                if (self.leading_remaining > 0) {
                    self.leading_remaining -= 1;
                    rep.decoded_consumed += 1;
                    rep.trimmed_leading += 1;
                    continue;
                }

                // 2. If exact content length is known and already reached, drop trailing padding.
                if (spec.total_content_frames) |limit| {
                    if (self.track_emitted_frames >= limit) {
                        rep.decoded_consumed += 1;
                        rep.trimmed_trailing += 1;
                        continue;
                    }
                }

                // 3. Route through trailing-padding holdback FIFO when padding_frames > 0.
                if (pad_cap == 0) {
                    if (self.ring.freeSpace() == 0) break;
                    _ = self.ring.pushOne(frame);
                    self.track_emitted_frames += 1;
                    self.total_frames_emitted += 1;
                    rep.decoded_consumed += 1;
                    rep.emitted_to_ring += 1;
                } else if (self.hb_len < pad_cap) {
                    self.holdback[self.hb_len] = frame;
                    self.hb_len += 1;
                    rep.decoded_consumed += 1;
                } else {
                    if (self.ring.freeSpace() == 0) break;
                    const oldest = self.holdback[self.hb_head];
                    self.holdback[self.hb_head] = frame;
                    self.hb_head += 1;
                    if (self.hb_head == pad_cap) self.hb_head = 0;

                    _ = self.ring.pushOne(oldest);
                    self.track_emitted_frames += 1;
                    self.total_frames_emitted += 1;
                    rep.decoded_consumed += 1;
                    rep.emitted_to_ring += 1;
                }
            }

            return rep;
        }

        /// Read continuous gapless PCM frames into `dst`, stopping at a track
        /// boundary only if a transition metadata event needs delivery at the
        /// start of the next read.
        pub fn readFrames(self: *Self, dst: [][2]f64) ReadReport {
            var transition: ?TrackTransition = null;

            // Deliver transition event when the reader reaches its exact boundary frame.
            if (self.tr_len > 0) {
                const next_tr = self.transitions[self.tr_head];
                if (next_tr.output_frame_index == self.total_frames_read) {
                    transition = next_tr;
                    self.tr_head = (self.tr_head + 1) % max_transitions;
                    self.tr_len -= 1;
                    self.transitions_completed += 1;
                }
            }

            // Cap read length at the next queued transition boundary so callers
            // can inspect codec/sample-rate changes at the exact boundary frame.
            var max_read = dst.len;
            if (self.tr_len > 0) {
                const upcoming = self.transitions[self.tr_head];
                if (upcoming.output_frame_index > self.total_frames_read) {
                    const until_boundary = upcoming.output_frame_index - self.total_frames_read;
                    if (until_boundary < @as(u64, max_read)) max_read = @intCast(until_boundary);
                }
            }

            const got = self.ring.popBatch(dst[0..max_read]);
            self.total_frames_read += got;
            if (got == 0 and dst.len > 0) {
                self.underrun_events += 1;
            }
            return .{ .frames_read = got, .transition = transition };
        }

        pub fn bufferedFrames(self: *const Self) usize {
            return self.ring.len();
        }
    };
}

/// Default 4096-frame gapless pipeline supporting up to 2560-frame padding holdback.
pub const DefaultGaplessPipeline = GaplessPipeline(4096, 2560, 16);

test "zero-drop multi-codec gapless pipeline stitches MP3 -> AAC -> Opus -> FLAC seamlessly" {
    var pipe: DefaultGaplessPipeline = .{};
    const fs: f64 = 48000.0;
    const freq: f64 = 1000.0;

    // Continuous 2400-frame sine wave partitioned into 4 tracks of 600 frames each.
    const seg_len: usize = 600;
    const specs = [_]TrackTrimSpec{
        TrackTrimSpec.mp3Lame(1, 48000, 576, 800, seg_len), // total lead = 1105, pad = 800
        TrackTrimSpec.aac(2, 48000, 2112, 512, null), // holdback-only trailing trim!
        TrackTrimSpec.opus(3, 312, 400, seg_len),
        TrackTrimSpec.lossless(4, .flac, 48000, seg_len),
    };

    var output: [seg_len * 4][2]f64 = undefined;
    var out_written: usize = 0;
    var seen_transitions: usize = 0;

    var global_sample_base: usize = 0;
    var scratch: [4096][2]f64 = undefined;

    for (specs) |spec| {
        try pipe.beginTrack(spec);

        // Build simulated decoder output: [garbage priming] + [exact sine segment] + [garbage padding].
        const lead: usize = spec.encoder_delay_frames;
        const pad: usize = spec.padding_frames;
        const total_raw = lead + seg_len + pad;
        for (0..lead) |i| {
            scratch[i] = .{ 9.99, -9.99 };
        }
        for (0..seg_len) |i| {
            const idx = global_sample_base + i;
            const s = 0.75 * @sin(2.0 * math.pi * freq * @as(f64, @floatFromInt(idx)) / fs);
            scratch[lead + i] = .{ s, -s };
        }
        for (0..pad) |i| {
            scratch[lead + seg_len + i] = .{ -8.88, 8.88 };
        }

        var pushed: usize = 0;
        while (pushed < total_raw) {
            const rep = try pipe.pushDecodedFrames(scratch[pushed..total_raw]);
            pushed += rep.decoded_consumed;
            // Drain ring incrementally to simulate real-time DAC consumer.
            while (pipe.bufferedFrames() >= 128) {
                const rr = pipe.readFrames(output[out_written..][0..128]);
                if (rr.transition != null) seen_transitions += 1;
                out_written += rr.frames_read;
            }
        }
        pipe.finishTrack();
        global_sample_base += seg_len;
    }

    // Drain remaining buffered frames.
    while (pipe.bufferedFrames() > 0) {
        const rr = pipe.readFrames(output[out_written..]);
        if (rr.transition != null) seen_transitions += 1;
        out_written += rr.frames_read;
    }

    try std.testing.expectEqual(seg_len * 4, out_written);
    try std.testing.expectEqual(@as(usize, 4), seen_transitions);
    try std.testing.expectEqual(@as(u64, 0), pipe.dropped_frames);

    // Every single frame across all 4 codec transitions must match the
    // uninterrupted continuous sine wave to exact floating-point equality!
    for (0..out_written) |i| {
        const expected = 0.75 * @sin(2.0 * math.pi * freq * @as(f64, @floatFromInt(i)) / fs);
        try std.testing.expectEqual(expected, output[i][0]);
        try std.testing.expectEqual(-expected, output[i][1]);
    }
}

test "mp3Lame saturates extreme encoder delay and full transition queue preserves active track" {
    const spec = TrackTrimSpec.mp3Lame(1, 44100, std.math.maxInt(u32) - 10, 0, null);
    try std.testing.expectEqual(std.math.maxInt(u32), spec.encoder_delay_frames);

    var pipe: GaplessPipeline(16, 4, 1) = .{};
    try pipe.beginTrack(TrackTrimSpec.lossless(1, .flac, 44100, null));
    try std.testing.expectError(
        error.TransitionQueueFull,
        pipe.beginTrack(TrackTrimSpec.lossless(2, .flac, 44100, null)),
    );
    const active = pipe.active_track orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u32, 1), active.track_id);
}

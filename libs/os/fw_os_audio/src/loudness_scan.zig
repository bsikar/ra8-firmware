//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap EBU R128 / ReplayGain 2.0 offline loudness scanner built on
//! `fw_audio` DSP kernels (ITU-R BS.1770-4 K-weighting stage 1+2 biquads,
//! 400 ms momentary & 3 s short-term windows, -70/-10 LU absolute+relative
//! gating, 4x-oversampled true-peak detector, and album loudness aggregation).

const std = @import("std");
const dsp = @import("fw_audio_dsp");
const decoder_mod = @import("decoder.zig");

/// Reference loudness target for ReplayGain offset calculation.
pub const LoudnessTarget = enum(u8) {
    /// ReplayGain 2.0 standard reference (`-18.0 LUFS`).
    replaygain2_minus18 = 0,
    /// EBU R128 broadcast reference (`-23.0 LUFS`).
    ebu_r128_minus23 = 1,

    pub fn referenceLufs(self: LoudnessTarget) f64 {
        return switch (self) {
            .replaygain2_minus18 => dsp.loudness.replaygain2_reference_lufs,
            .ebu_r128_minus23 => dsp.loudness.ebu_r128_reference_lufs,
        };
    }
};

/// Complete offline loudness and true-peak analysis report for a track.
pub const ScanReport = struct {
    sample_rate_hz: u32 = 48_000,
    frames_scanned: u64 = 0,
    gated_block_count: u64 = 0,
    integrated_lufs: f64 = -std.math.inf(f64),
    momentary_max_lufs: f64 = -std.math.inf(f64),
    short_term_max_lufs: f64 = -std.math.inf(f64),
    sample_peak_linear: f64 = 0.0,
    true_peak_linear: f64 = 0.0,
    true_peak_dbtp: f64 = -120.0,
    replaygain_db: f64 = 0.0,
    /// ReplayGain offset rounded to tenths of a dB (`-240..+240`).
    replaygain_tenth_db: i16 = 0,
    /// ReplayGain offset clamped so 4x true peak stays below `-1.0 dBTP`.
    peak_safe_gain_db: f64 = 0.0,
};

/// Zero-heap offline EBU R128 / ReplayGain 2.0 track loudness scanner.
///
/// Store in static/SDRAM/struct storage (embeds the 2000-bin gating histogram
/// with zero heap allocation).
pub const LoudnessScanner = struct {
    pub const default_true_peak_ceiling_dbtp: f64 = -1.0;

    analyzer: dsp.LoudnessAnalyzer,
    target: LoudnessTarget = .replaygain2_minus18,
    momentary_max_lufs: f64 = -std.math.inf(f64),
    short_term_max_lufs: f64 = -std.math.inf(f64),
    frames_scanned: u64 = 0,

    pub fn init(sample_rate_hz: u32, target: LoudnessTarget) dsp.loudness.Error!LoudnessScanner {
        return .{
            .analyzer = try dsp.LoudnessAnalyzer.init(sample_rate_hz),
            .target = target,
        };
    }

    pub fn reset(self: *LoudnessScanner) void {
        self.analyzer.reset();
        self.momentary_max_lufs = -std.math.inf(f64);
        self.short_term_max_lufs = -std.math.inf(f64);
        self.frames_scanned = 0;
    }

    /// Feeds normalized stereo `[-1.0, 1.0]` PCM frames into the EBU R128 analyzer.
    pub fn pushFrames(self: *LoudnessScanner, frames: []const [2]f64) void {
        if (frames.len == 0) return;
        self.analyzer.pushFrames(frames);
        self.frames_scanned += frames.len;

        const m = self.analyzer.momentaryLufs();
        if (std.math.isFinite(m) and m > self.momentary_max_lufs) {
            self.momentary_max_lufs = m;
        }
        const st = self.analyzer.shortTermLufs();
        if (std.math.isFinite(st) and st > self.short_term_max_lufs) {
            self.short_term_max_lufs = st;
        }
    }

    /// Streams an entire `AudioDecoder` offline in fixed 128-frame zero-heap chunks
    /// (capped at `max_frames` if nonzero) and returns the finalized `ScanReport`.
    pub fn scanDecoder(
        self: *LoudnessScanner,
        dec: decoder_mod.AudioDecoder,
        max_frames: u64,
    ) ScanReport {
        self.reset();
        dec.reset(dec.ptr);

        var buf: [128][2]f64 = undefined;
        var remaining: u64 = if (max_frames == 0) std.math.maxInt(u64) else max_frames;

        while (remaining > 0) {
            const want: usize = @intCast(@min(remaining, buf.len));
            const res = dec.readFrames(dec.ptr, buf[0..want]);
            if (res.codec_error) break;
            if (res.frames_read > 0) {
                const n = @min(res.frames_read, want);
                self.pushFrames(buf[0..n]);
                remaining -|= n;
            }
            if (res.end_of_track or res.frames_read == 0) break;
        }
        return self.report();
    }

    /// Finalizes integrated LUFS, 4x true peak, and peak-safe ReplayGain offset.
    pub fn report(self: *const LoudnessScanner) ScanReport {
        const s = self.analyzer.summary();
        const ref = self.target.referenceLufs();
        const raw_gain = s.replayGainDb(ref);
        const tp_dbtp = self.analyzer.true_peak.truePeakDbtp();

        const finite_gain = if (std.math.isFinite(raw_gain)) raw_gain else 0.0;
        const safe_gain = if (s.true_peak > 1e-12 and std.math.isFinite(tp_dbtp)) blk: {
            const max_no_clip = default_true_peak_ceiling_dbtp - tp_dbtp;
            break :blk @min(finite_gain, max_no_clip);
        } else finite_gain;

        const clamped_tenths = std.math.clamp(finite_gain * 10.0, -240.0, 240.0);
        return .{
            .sample_rate_hz = self.analyzer.sample_rate_hz,
            .frames_scanned = self.frames_scanned,
            .gated_block_count = s.gated_block_count,
            .integrated_lufs = s.integrated_lufs,
            .momentary_max_lufs = self.momentary_max_lufs,
            .short_term_max_lufs = self.short_term_max_lufs,
            .sample_peak_linear = s.sample_peak,
            .true_peak_linear = s.true_peak,
            .true_peak_dbtp = tp_dbtp,
            .replaygain_db = finite_gain,
            .replaygain_tenth_db = @intFromFloat(@round(clamped_tenths)),
            .peak_safe_gain_db = safe_gain,
        };
    }
};

/// Zero-heap album-level EBU R128 / ReplayGain 2.0 loudness aggregator.
pub const AlbumScanner = struct {
    aggregator: dsp.AlbumLoudnessAggregator = .{},
    target: LoudnessTarget = .replaygain2_minus18,

    pub fn init(target: LoudnessTarget) AlbumScanner {
        return .{ .target = target };
    }

    pub fn reset(self: *AlbumScanner) void {
        self.aggregator.reset();
    }

    pub fn addTrack(self: *AlbumScanner, track_scanner: *const LoudnessScanner) void {
        self.aggregator.addTrack(&track_scanner.analyzer);
    }

    pub fn albumLufs(self: *const AlbumScanner) f64 {
        return self.aggregator.albumLufs();
    }

    pub fn albumReplayGainDb(self: *const AlbumScanner) f64 {
        return self.aggregator.albumReplayGainDb(self.target.referenceLufs());
    }

    pub fn albumTruePeakLinear(self: *const AlbumScanner) f64 {
        return self.aggregator.max_true_peak;
    }

    pub fn trackCount(self: *const AlbumScanner) u32 {
        return self.aggregator.track_count;
    }
};

test "LoudnessScanner clamps oversized decoder frames_read and handles silent/empty report cleanly" {
    const dsp_pipeline = @import("dsp_pipeline.zig");
    var scanner = try LoudnessScanner.init(48_000, .replaygain2_minus18);
    const empty = scanner.report();
    try std.testing.expectEqual(@as(u64, 0), empty.frames_scanned);
    try std.testing.expect(std.math.isFinite(empty.replaygain_db));

    var dummy: u8 = 0;
    const bad_dec = decoder_mod.AudioDecoder{
        .ptr = &dummy,
        .info = struct {
            fn cb(_: *const anyopaque) decoder_mod.StreamInfo {
                return .{ .sample_rate_hz = 48_000 };
            }
        }.cb,
        .reset = struct {
            fn cb(_: *anyopaque) void {}
        }.cb,
        .seekFrame = struct {
            fn cb(_: *anyopaque, _: u64) bool {
                return false;
            }
        }.cb,
        .readFrames = struct {
            fn cb(_: *anyopaque, out: [][2]f64) dsp_pipeline.SourceRead {
                for (out) |*f| f.* = .{ 0.0, 0.0 };
                return .{ .frames_read = out.len + 50, .end_of_track = true };
            }
        }.cb,
    };
    const rep = scanner.scanDecoder(bad_dec, 16);
    try std.testing.expectEqual(@as(u64, 16), rep.frames_scanned);
}

const audio = @import("root.zig");

test "LoudnessScanner EBU R128 / ReplayGain 2.0 1 kHz sine calibration & album aggregation" {
    // ITU-R BS.1770-4 stereo 1 kHz sine at -18.0 dBFS peak (A = 10^(-18/20) = 0.1258925)
    // yields -18.691 LUFS (-0.691 + 20*log10(A)) and -18.0 dBTP true peak!
    const fs: u32 = 48_000;
    const amp = std.math.pow(f64, 10.0, -18.0 / 20.0);

    var scanner = try audio.LoudnessScanner.init(fs, .replaygain2_minus18);
    var chunk: [256][2]f64 = undefined;
    var sample_idx: u64 = 0;
    const total_frames: u64 = 4 * fs; // 4.0 seconds (> 3 s short-term window)

    while (sample_idx < total_frames) {
        const n: usize = @intCast(@min(total_frames - sample_idx, chunk.len));
        for (0..n) |i| {
            const p: f64 = @floatFromInt(sample_idx + i);
            const s = amp * @sin(2.0 * std.math.pi * 1000.0 * p / @as(f64, @floatFromInt(fs)));
            chunk[i] = .{ s, s };
        }
        scanner.pushFrames(chunk[0..n]);
        sample_idx += n;
    }

    const rep = scanner.report();
    try std.testing.expectEqual(total_frames, rep.frames_scanned);
    try std.testing.expect(rep.gated_block_count >= 30);
    // Integrated, momentary, and short-term LUFS calibrate within +/- 0.15 LU of -18.00 LUFS
    // (K-weighting stage 1 +0.69 dB at 1 kHz cancels ITU-R BS.1770-4 -0.691 offset!).
    try std.testing.expectApproxEqAbs(@as(f64, -18.0), rep.integrated_lufs, 0.15);
    try std.testing.expectApproxEqAbs(@as(f64, -18.0), rep.momentary_max_lufs, 0.15);
    try std.testing.expectApproxEqAbs(@as(f64, -18.0), rep.short_term_max_lufs, 0.15);
    // 4x true peak matches -18.0 dBTP within +/- 0.15 dB
    try std.testing.expectApproxEqAbs(@as(f64, -18.0), rep.true_peak_dbtp, 0.15);
    // ReplayGain 2.0 (-18.0 ref) offset ~= 0.0 dB
    try std.testing.expectApproxEqAbs(@as(f64, 0.0), rep.replaygain_db, 0.15);

    // Album aggregation combining -18 dBFS track with a -12 dBFS track
    var loud_scanner = try audio.LoudnessScanner.init(fs, .ebu_r128_minus23);
    const amp_loud = std.math.pow(f64, 10.0, -12.0 / 20.0);
    sample_idx = 0;
    while (sample_idx < 2 * fs) {
        const n: usize = @intCast(@min(2 * fs - sample_idx, chunk.len));
        for (0..n) |i| {
            const p: f64 = @floatFromInt(sample_idx + i);
            const s = amp_loud * @sin(2.0 * std.math.pi * 1000.0 * p / @as(f64, @floatFromInt(fs)));
            chunk[i] = .{ s, s };
        }
        loud_scanner.pushFrames(chunk[0..n]);
        sample_idx += n;
    }

    var album = audio.AlbumScanner.init(.ebu_r128_minus23);
    album.addTrack(&scanner);
    album.addTrack(&loud_scanner);
    try std.testing.expectEqual(@as(u32, 2), album.trackCount());
    try std.testing.expect(album.albumLufs() > -18.69 and album.albumLufs() < -12.69);
    try std.testing.expect(album.albumReplayGainDb() < -4.0);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! End-to-end host tests proving real PCM audio frames flow through
//! `AudioDaemon` -> `DspAudioPipeline` (`fw_audio` DSP kernels: gapless ring,
//! 10-band ISO EQ, Bauer/Meier crossfeed, EBU R128 loudness/limiter, clickless
//! soft-mute ramp, TPDF dither) -> `PcmSink`, coordinated with
//! `HardwareSinkAdapter` for zero-click mute-before-switch relay transitions.

const std = @import("std");
const rpc = @import("fw_rpc");
const dsp = @import("fw_audio_dsp");
const audio = @import("fw_os_audio");
const proto = audio.protocol;

/// Deterministic stereo sine-wave generator implementing `PcmSource`.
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

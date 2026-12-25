//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! End-to-end host tests for Phase 5 (`loudness_scan` and `session_engine`):
//! - EBU R128 / ReplayGain 2.0 1 kHz sine calibration & album loudness accuracy
//! - Unified `AudioSessionEngine` gapless multi-track transition across
//!   `44.1 kHz -> 48 kHz` (`45.1584 -> 49.152 MHz`) with zero-click soft-mute
//! - DC-offset fault kill firing emergency relay mute through `AudioSessionEngine`
//! - Thermal desktop -> portable demotion, wet-jack emergency mute, unplug
//!   auto-pause, and ReplayGain scaling end-to-end

const std = @import("std");
const rpc = @import("fw_rpc");
const audio = @import("fw_os_audio");
const proto = audio.protocol;

/// Programmable stereo generator supporting per-track rate/amplitude/DC injection.
const SessionSource = struct {
    sample_rate_hz: u32 = 44_100,
    freq_hz: f64 = 500.0,
    amp: f64 = 0.5,
    dc_bias: f64 = 0.0,
    total_frames: u64 = 600,
    cursor: u64 = 0,
    phase: u64 = 0,
    next_rate_hz: u32 = 48_000,
    next_total_frames: u64 = 4_800,
    commits: u32 = 0,

    fn openTrack(ctx: *anyopaque, track: *const audio.QueueTrack, _: u32) bool {
        const self: *SessionSource = @ptrCast(@alignCast(ctx));
        self.sample_rate_hz = if (track.sample_rate_hz == 0) 44_100 else track.sample_rate_hz;
        self.cursor = 0;
        return true;
    }

    fn prepareNext(_: *anyopaque, _: *const audio.QueueTrack) bool {
        return true;
    }

    fn commitNext(ctx: *anyopaque, track: *const audio.QueueTrack) bool {
        const self: *SessionSource = @ptrCast(@alignCast(ctx));
        self.sample_rate_hz = if (track.sample_rate_hz != 0) track.sample_rate_hz else self.next_rate_hz;
        self.total_frames = self.next_total_frames;
        self.cursor = 0;
        self.commits += 1;
        return true;
    }

    fn readFrames(ctx: *anyopaque, out: [][2]f64) audio.SourceRead {
        const self: *SessionSource = @ptrCast(@alignCast(ctx));
        if (self.cursor >= self.total_frames) {
            return .{ .frames_read = 0, .end_of_track = true };
        }
        const avail: usize = @intCast(self.total_frames - self.cursor);
        const n = @min(out.len, avail);
        const fs: f64 = @floatFromInt(self.sample_rate_hz);
        const w = 2.0 * std.math.pi * self.freq_hz / fs;

        for (0..n) |i| {
            const p: f64 = @floatFromInt(self.phase);
            const s = self.amp * @sin(w * p) + self.dc_bias;
            out[i] = .{ s, s };
            self.cursor += 1;
            self.phase += 1;
        }
        return .{
            .frames_read = n,
            .end_of_track = self.cursor >= self.total_frames,
        };
    }

    fn seekMs(_: *anyopaque, _: u32) bool {
        return true;
    }

    fn iface(self: *SessionSource) audio.PcmSource {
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

const CaptureBuf = struct {
    pub const cap: usize = 8192;

    frames: [cap][2]i32 = @splat(.{ 0, 0 }),
    len: usize = 0,
    total_written: u64 = 0,

    fn writeFrames(ctx: *anyopaque, in: []const [2]i32, _: u32, _: u8) usize {
        const self: *CaptureBuf = @ptrCast(@alignCast(ctx));
        for (in) |f| {
            if (self.len < cap) {
                self.frames[self.len] = f;
                self.len += 1;
            }
            self.total_written += 1;
        }
        return in.len;
    }

    fn iface(self: *CaptureBuf) audio.PcmSink {
        return .{ .ptr = @ptrCast(self), .writeFrames = writeFrames };
    }

    fn rms(self: *const CaptureBuf, start: usize, end: usize) f64 {
        const hi = @min(end, self.len);
        if (hi <= start) return 0.0;
        var sum: f64 = 0.0;
        for (start..hi) |i| {
            const v: f64 = @floatFromInt(self.frames[i][0]);
            sum += v * v;
        }
        return @sqrt(sum / @as(f64, @floatFromInt(hi - start)));
    }

    fn maxPeakAbs(self: *const CaptureBuf, start: usize, end: usize) i32 {
        const hi = @min(end, self.len);
        var p: i32 = 0;
        for (start..hi) |i| {
            const l = if (self.frames[i][0] < 0) -self.frames[i][0] else self.frames[i][0];
            p = @max(p, l);
        }
        return p;
    }

    fn maxStep(self: *const CaptureBuf, start: usize, end: usize) i32 {
        const hi = @min(end, self.len);
        if (hi <= start + 1) return 0;
        var m: i32 = 0;
        for (start + 1..hi) |i| {
            const d = self.frames[i][0] - self.frames[i - 1][0];
            const ad = if (d < 0) -d else d;
            if (ad > m) m = ad;
        }
        return m;
    }
};

const MockBoardHw = struct {
    dac_muted: bool = true,
    dac_atten: u8 = 40,
    dac_rate_hz: u32 = 44_100,
    route: proto.OutputRoute = .se_3_5mm,
    rail: proto.AmpRailLevel = .off,
    osc_family: audio.ClockFamily = .family_44k1,
    osc_muted: bool = true,
    osc_locked: bool = true,
    osc_switch_frame: ?usize = null,
    osc_violations: u32 = 0,
    sink_ref: ?*const CaptureBuf = null,

    fn dacMute(ctx: *anyopaque, m: bool) bool {
        const self: *MockBoardHw = @ptrCast(@alignCast(ctx));
        self.dac_muted = m;
        return true;
    }
    fn dacAtten(ctx: *anyopaque, a: u8) bool {
        const self: *MockBoardHw = @ptrCast(@alignCast(ctx));
        self.dac_atten = a;
        return true;
    }
    fn dacFmt(ctx: *anyopaque, sr: u32, _: u8, _: proto.AudioCodec) bool {
        const self: *MockBoardHw = @ptrCast(@alignCast(ctx));
        self.dac_rate_hz = sr;
        return true;
    }
    fn relayRoute(ctx: *anyopaque, r: proto.OutputRoute) bool {
        const self: *MockBoardHw = @ptrCast(@alignCast(ctx));
        self.route = r;
        return true;
    }
    fn relayRail(ctx: *anyopaque, rail: proto.AmpRailLevel) bool {
        const self: *MockBoardHw = @ptrCast(@alignCast(ctx));
        self.rail = rail;
        return true;
    }
    fn relayFaults(_: *anyopaque) u16 {
        return proto.FaultBits.none;
    }

    fn clkMute(ctx: *anyopaque, m: bool) bool {
        const self: *MockBoardHw = @ptrCast(@alignCast(ctx));
        self.osc_muted = m;
        return true;
    }
    fn clkSettled(ctx: *anyopaque) bool {
        const self: *MockBoardHw = @ptrCast(@alignCast(ctx));
        return self.osc_muted;
    }
    fn clkSelect(ctx: *anyopaque, fam: audio.ClockFamily) bool {
        const self: *MockBoardHw = @ptrCast(@alignCast(ctx));
        if (!self.osc_muted) self.osc_violations += 1;
        self.osc_family = fam;
        if (self.sink_ref) |s| self.osc_switch_frame = s.len;
        return true;
    }
    fn clkRate(ctx: *anyopaque, _: u32, _: u16) bool {
        const self: *MockBoardHw = @ptrCast(@alignCast(ctx));
        if (!self.osc_muted) self.osc_violations += 1;
        return true;
    }
    fn clkLocked(ctx: *anyopaque) bool {
        const self: *MockBoardHw = @ptrCast(@alignCast(ctx));
        return self.osc_locked;
    }

    fn dacControl(self: *MockBoardHw) audio.DacControl {
        return .{ .ptr = @ptrCast(self), .setMute = dacMute, .setAttenHalfDb = dacAtten, .configureFormat = dacFmt };
    }
    fn relayControl(self: *MockBoardHw) audio.RelayControl {
        return .{ .ptr = @ptrCast(self), .setOutputRoute = relayRoute, .setAmpRail = relayRail, .readFaultBits = relayFaults };
    }
    fn clockHardware(self: *MockBoardHw) audio.ClockHardware {
        return .{
            .ptr = @ptrCast(self),
            .setSoftMute = clkMute,
            .isMuteSettled = clkSettled,
            .selectOscillator = clkSelect,
            .configureRate = clkRate,
            .isClockLocked = clkLocked,
        };
    }
};

const SessionRig = struct {
    wires: [2][8 * proto.Env.max_frame]u8 = undefined,
    loop: rpc.Loopback = undefined,
    client_rx: [proto.Env.max_frame]u8 = undefined,
    client_tx: [proto.Env.max_frame]u8 = undefined,
    server_rx: [proto.Env.max_frame]u8 = undefined,
    server_tx: [proto.Env.max_frame]u8 = undefined,
    shared: audio.SharedSnapshot = .{},
    source: SessionSource = .{},
    sink: CaptureBuf = .{},
    board: MockBoardHw = .{},
    engine: audio.AudioSessionEngine = .{},
    client: audio.AudioClient = undefined,
    now_ms: u64 = 0,

    fn init(self: *SessionRig, initial_rate_hz: u32) !void {
        self.* = .{};
        self.board.sink_ref = &self.sink;
        self.loop = rpc.Loopback.init(&self.wires[0], &self.wires[1]);
        self.engine.initInPlace(
            self.source.iface(),
            self.sink.iface(),
            self.board.dacControl(),
            self.board.relayControl(),
            self.board.clockHardware(),
            &self.shared,
            .{
                .dither_mode = .none,
                .soft_mute_ramp_frames = 64,
                .initial_sample_rate_hz = initial_rate_hz,
            },
        );
        self.engine.attachRpc(self.loop.b(), &self.server_rx);
        self.client = audio.AudioClient.init(self.loop.a(), &self.client_rx, &self.client_tx, &self.shared);

        try self.client.greet();
        _ = self.step(10, 0);
        try std.testing.expect(self.client.isReady());
    }

    fn step(self: *SessionRig, dt_ms: u64, render_frames: u32) audio.StepSummary {
        self.now_ms += dt_ms;
        const sum = self.engine.step(self.now_ms, &self.server_tx, render_frames);
        _ = self.client.poll() catch {};
        return sum;
    }

    fn settle(self: *SessionRig) void {
        var i: usize = 0;
        while (i < 12) : (i += 1) {
            _ = self.step(10, 0);
        }
    }
};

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

test "AudioSessionEngine gapless 44.1 -> 48 kHz clock-family switch executes with zero-click soft-mute" {
    var rig: SessionRig = undefined;
    try rig.init(44_100);
    rig.source.sample_rate_hz = 44_100;
    rig.source.total_frames = 512;
    rig.source.next_rate_hz = 48_000;
    rig.source.next_total_frames = 4_800;

    const tracks = [_]proto.QueueTrackWire{
        .{ .track_id = 1, .duration_ms = 0, .sample_rate_hz = 44_100, .bit_depth = 24, .codec = .flac },
        .{ .track_id = 2, .duration_ms = 0, .sample_rate_hz = 48_000, .bit_depth = 24, .codec = .flac },
    };
    _ = try rig.client.setQueue(&tracks, 0, .off, proto.QueueFlags.autoplay, 0);
    _ = try rig.client.setVolumeHalfDb(0);
    rig.settle();

    try std.testing.expectEqual(audio.ClockFamily.family_44k1, rig.engine.clock_ctrl.active_family);

    // Stream Track 1 (512 frames @ 44.1 kHz) -> gapless transition into Track 2 (48 kHz)
    // triggers 45.1584 -> 49.152 MHz soft-muted clock-family switch!
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        _ = rig.step(5, 256);
    }

    try std.testing.expectEqual(@as(u32, 1), rig.engine.daemon.gapless_transitions);
    try std.testing.expectEqual(audio.ClockFamily.family_48k, rig.engine.clock_ctrl.active_family);
    try std.testing.expectEqual(@as(u32, 48_000), rig.engine.clock_ctrl.active_rate_hz);
    try std.testing.expectEqual(@as(u32, 1), rig.engine.clock_ctrl.family_switches);
    try std.testing.expectEqual(@as(u32, 0), rig.board.osc_violations);
    try std.testing.expectEqual(@as(u32, 48_000), rig.board.dac_rate_hz);

    // At the exact frame when XU_CLK_SEL switched oscillator banks, PCM was exact 0 (zero click)!
    const sw_frame = rig.board.osc_switch_frame.?;
    try std.testing.expect(sw_frame >= 32);
    try std.testing.expectEqual(@as(i32, 0), rig.sink.maxPeakAbs(sw_frame - 16, sw_frame + 16));
    try std.testing.expect(rig.sink.maxStep(500, rig.sink.len) < 1_000_000);
    // Audio cleanly resumed after PLL lock & unmute ramp
    try std.testing.expect(rig.sink.rms(rig.sink.len - 200, rig.sink.len) > 1_000_000.0);
}

test "AudioSessionEngine DC-offset fault immediately kills amp rails and latches faulted state" {
    var rig: SessionRig = undefined;
    try rig.init(48_000);
    rig.source.sample_rate_hz = 48_000;
    rig.source.total_frames = 10_000;
    rig.source.amp = 0.0;
    rig.source.dc_bias = 0.45; // Dangerous sustained DC fault

    const track = [_]proto.QueueTrackWire{
        .{ .track_id = 9, .duration_ms = 5_000, .sample_rate_hz = 48_000, .bit_depth = 24, .codec = .flac },
    };
    _ = try rig.client.setQueue(&track, 0, .off, proto.QueueFlags.autoplay, 0);
    _ = try rig.client.setVolumeHalfDb(0);
    rig.settle();

    // Render enough frames to cross DC persistence threshold (240 frames)
    var i: usize = 0;
    while (i < 4) : (i += 1) {
        _ = rig.step(10, 128);
    }

    try std.testing.expect(rig.engine.watchdog.isFaulted());
    try std.testing.expectEqual(proto.PlaybackState.faulted, rig.engine.daemon.state);
    try std.testing.expect(rig.board.dac_muted);
    try std.testing.expectEqual(proto.AmpRailLevel.off, rig.board.rail);
    try std.testing.expect((rig.engine.daemon.routing.active_faults & proto.FaultBits.dc_offset) != 0);
}

test "AudioSessionEngine thermal demotion, wet-jack mute, unplug auto-pause, and ReplayGain" {
    var rig: SessionRig = undefined;
    try rig.init(48_000);
    rig.source.sample_rate_hz = 48_000;
    rig.source.total_frames = 40_000;
    rig.source.amp = 0.5;

    const track = [_]proto.QueueTrackWire{
        .{ .track_id = 30, .duration_ms = 10_000, .sample_rate_hz = 48_000, .bit_depth = 24, .codec = .flac },
    };
    _ = try rig.client.setQueue(&track, 0, .off, proto.QueueFlags.autoplay, 0);
    _ = try rig.client.setVolumeHalfDb(0);
    rig.settle();
    _ = try rig.client.setOutputRoute(.bal_4_4mm);
    rig.settle();

    // 1. ReplayGain scaling (-6.0 dB) reduces RMS accurately
    _ = rig.step(10, 512);
    const rms_base = rig.sink.rms(128, 512);
    rig.engine.setTrackReplayGainDb(-6.0);
    _ = try rig.client.setLoudnessNorm(.track, 0);
    _ = rig.step(10, 512);
    const rms_rg = rig.sink.rms(640, 1024);
    try std.testing.expectApproxEqRel(@as(f64, 0.5012), rms_rg / rms_base, 0.03);

    // 2. Engage Desktop +/-12V with PD -> thermal hot tier demotes safely to Portable +/-5V
    _ = rig.engine.updateSafety(.{ .pd_desktop_capable = true, .thermal_tier = .normal }, rig.now_ms);
    _ = try rig.client.setAmpMode(.desktop);
    rig.settle();
    try std.testing.expectEqual(proto.AmpMode.desktop, rig.engine.daemon.routing.active_mode);
    try std.testing.expectEqual(proto.AmpRailLevel.desktop_12v, rig.board.rail);

    _ = rig.engine.updateSafety(.{ .pd_desktop_capable = true, .thermal_tier = .hot_disable_desktop_amp, .temp_deci_c = 630 }, rig.now_ms);
    rig.settle();
    try std.testing.expectEqual(proto.AmpMode.portable, rig.engine.daemon.routing.active_mode);
    try std.testing.expectEqual(proto.AmpRailLevel.portable_5v, rig.board.rail);

    // 3. Headphone jack unplug auto-pauses & soft-mutes cleanly
    const unplug = rig.engine.updateSafety(.{ .jack_unplugged_event = true }, rig.now_ms);
    try std.testing.expect(unplug.unplug_paused);
    try std.testing.expectEqual(proto.PlaybackState.paused, rig.engine.daemon.state);
    try std.testing.expectEqual(@as(u32, 1), rig.engine.unplug_pauses);

    // 4. Wet-jack detection immediately fires emergency relay shutdown!
    const wet = rig.engine.updateSafety(.{ .wet_jack_detected = true }, rig.now_ms);
    try std.testing.expect(wet.wet_jack_tripped);
    try std.testing.expectEqual(proto.PlaybackState.faulted, rig.engine.daemon.state);
    try std.testing.expect(rig.board.dac_muted);
    try std.testing.expectEqual(proto.AmpRailLevel.off, rig.board.rail);
}

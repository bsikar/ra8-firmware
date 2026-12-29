//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified zero-heap `AudioSessionEngine` composing Phases 1-5 on `cpu1`:
//!   AudioDecoder / codec_bridge -> DspAudioPipeline (`fw_audio` DSP)
//!     -> ClockBankController (`45.1584 <-> 49.152 MHz` soft-muted clock switch)
//!     -> DcAndUnderrunWatchdog (DC-offset/rail-stuck emergency relay mute + underrun recovery)
//!     -> HardwareSinkAdapter (`ES9039Q2M` + `AmpRelays`)
//!     -> RouteController (BBM relay/amp safety + PD/thermal lockouts)
//!     -> AudioDaemon (`fw_rpc` server + gapless queue + lock-free `SharedSnapshot`).

const dsp = @import("fw_audio_dsp");
const rpc = @import("fw_rpc");
const protocol = @import("protocol.zig");
const routing = @import("routing.zig");
const snapshot = @import("snapshot.zig");
const daemon_mod = @import("daemon.zig");
const dsp_pipeline = @import("dsp_pipeline.zig");
const hw_adapter = @import("hw_adapter.zig");
const clock_bank = @import("clock_bank.zig");
const dc_watchdog = @import("dc_watchdog.zig");
const loudness_scan = @import("loudness_scan.zig");

/// Combined physical, thermal, PD, and jack safety inputs sampled each tick.
pub const SessionSafety = struct {
    thermal_tier: protocol.ThermalTier = .normal,
    temp_deci_c: i16 = 250,
    pd_desktop_capable: bool = false,
    battery_soc_pct: u8 = 80,
    battery_discharge_ok: bool = true,
    /// Edge-triggered flag when headphones are physically unplugged mid-playback.
    jack_unplugged_event: bool = false,
    /// Active moisture/short detection on the 3.5 mm / 4.4 mm jack.
    wet_jack_detected: bool = false,
};

/// Configuration for initializing an `AudioSessionEngine`.
pub const SessionConfig = struct {
    routing_policy: routing.RoutingPolicy = .{},
    clock_policy: clock_bank.ClockPolicy = .{},
    watchdog_config: dc_watchdog.WatchdogConfig = .{},
    dither_mode: dsp.DitherMode = .tpdf,
    soft_mute_ramp_frames: u32 = dsp_pipeline.default_ramp_frames,
    initial_sample_rate_hz: u32 = 48_000,
};

/// Per-step summary returned by `AudioSessionEngine.step`.
pub const StepSummary = struct {
    clock_switching: bool = false,
    route_transitioning: bool = false,
    dc_fault_tripped: bool = false,
    wet_jack_tripped: bool = false,
    unplug_paused: bool = false,
    active_sample_rate_hz: u32 = 48_000,
    active_clock_family: clock_bank.ClockFamily = .family_48k,
    playback_state: protocol.PlaybackState = .stopped,
};

/// Unified `cpu1` audiophile audio session engine orchestrating all subsystems
/// in a single deterministic zero-heap `step()` loop.
///
/// Must be initialized in place (`initInPlace`) so internal vtable back-pointers
/// remain permanently valid at the engine's final memory address.
pub const AudioSessionEngine = struct {
    downstream_sink: dsp_pipeline.PcmSink = undefined,
    raw_clock_hw: clock_bank.ClockHardware = clock_bank.ClockHardware.noop(),
    dsp_pipe: dsp_pipeline.DspAudioPipeline = undefined,
    hw_sink: hw_adapter.HardwareSinkAdapter = undefined,
    clock_ctrl: clock_bank.ClockBankController = undefined,
    watchdog: dc_watchdog.DcAndUnderrunWatchdog = undefined,
    daemon: daemon_mod.AudioDaemon = undefined,

    last_synced_volume: i16 = -40,
    last_synced_rate: u32 = 48_000,
    last_synced_depth: u8 = 24,
    last_underrun_count: u32 = 0,
    clock_mute_active: bool = false,
    route_mute_active: bool = false,
    watchdog_mute_active: bool = false,

    wet_jack_trips: u32 = 0,
    unplug_pauses: u32 = 0,
    clock_rate_requests: u32 = 0,

    /// Initializes the unified session engine at its final in-memory address.
    pub fn initInPlace(
        self: *AudioSessionEngine,
        pcm_source: dsp_pipeline.PcmSource,
        pcm_sink: dsp_pipeline.PcmSink,
        dac_ctl: hw_adapter.DacControl,
        relay_ctl: hw_adapter.RelayControl,
        clock_hw: clock_bank.ClockHardware,
        shared_snapshot: ?*snapshot.SharedSnapshot,
        cfg: SessionConfig,
    ) void {
        self.* = .{
            .downstream_sink = pcm_sink,
            .raw_clock_hw = clock_hw,
            .last_synced_rate = cfg.initial_sample_rate_hz,
        };

        self.dsp_pipe = dsp_pipeline.DspAudioPipeline.init(
            pcm_source,
            self.guardedPcmSink(),
            cfg.dither_mode,
            cfg.soft_mute_ramp_frames,
        );

        self.hw_sink = hw_adapter.HardwareSinkAdapter.init(
            dac_ctl,
            relay_ctl,
            &self.dsp_pipe,
        );

        self.daemon = daemon_mod.AudioDaemon.init(
            self.dsp_pipe.audioPipeline(),
            self.coordinatedAmpHardware(),
            cfg.routing_policy,
            shared_snapshot,
        );

        self.clock_ctrl = clock_bank.ClockBankController.init(
            self.coordinatedClockHardware(),
            cfg.clock_policy,
            cfg.initial_sample_rate_hz,
        );
        self.clock_ctrl.setUserMute(false);

        self.watchdog = dc_watchdog.DcAndUnderrunWatchdog.init(
            self.coordinatedEmergencyHook(),
            cfg.watchdog_config,
        );
    }

    /// Attaches the `fw_rpc` transport and receive buffer to the inner `AudioDaemon`.
    pub fn attachRpc(self: *AudioSessionEngine, wire: rpc.Transport, rx_buf: []u8) void {
        self.daemon.attachRpc(wire, rx_buf);
    }

    /// Applies an offline `LoudnessScanner` peak-safe ReplayGain offset to the DSP chain.
    pub fn applyReplayGainReport(self: *AudioSessionEngine, rep: loudness_scan.ScanReport) void {
        self.dsp_pipe.setTrackLoudnessGainDb(rep.peak_safe_gain_db);
    }

    /// Applies a direct track ReplayGain / EBU R128 gain delta in dB.
    pub fn setTrackReplayGainDb(self: *AudioSessionEngine, gain_db: f64) void {
        self.dsp_pipe.setTrackLoudnessGainDb(gain_db);
    }

    /// Updates thermal, PD, battery, jack-unplug, and wet-jack safety state.
    pub fn updateSafety(self: *AudioSessionEngine, safety: SessionSafety, now_ms: u64) StepSummary {
        var summary: StepSummary = .{};

        if (safety.wet_jack_detected) {
            self.wet_jack_trips +|= 1;
            self.daemon.routing.emergencyShutdown(protocol.FaultBits.relay_fault);
            self.daemon.state = .faulted;
            self.daemon.fault_dirty = true;
            self.daemon.state_dirty = true;
            self.daemon.publishSnapshot();
            summary.wet_jack_tripped = true;
        } else if (safety.jack_unplugged_event and self.daemon.state == .playing) {
            self.unplug_pauses +|= 1;
            self.dsp_pipe.setHardwareMute(true);
            self.daemon.state = .paused;
            self.daemon.state_dirty = true;
            self.daemon.publishSnapshot();
            summary.unplug_paused = true;
        }

        self.daemon.updateSafety(.{
            .thermal_tier = safety.thermal_tier,
            .temp_deci_c = safety.temp_deci_c,
            .pd_desktop_capable = safety.pd_desktop_capable,
            .battery_soc_pct = safety.battery_soc_pct,
            .battery_discharge_ok = safety.battery_discharge_ok,
        }, now_ms);

        summary.clock_switching = self.clock_ctrl.isSwitching();
        summary.route_transitioning = self.daemon.routing.isTransitioning();
        summary.dc_fault_tripped = self.watchdog.isFaulted();
        summary.active_sample_rate_hz = self.clock_ctrl.active_rate_hz;
        summary.active_clock_family = self.clock_ctrl.active_family;
        summary.playback_state = self.daemon.state;
        return summary;
    }

    /// Single deterministic `cpu1` tick coordinating clock-family transitions,
    /// BBM routing, RPC dispatch, DSP rendering, DC-offset/underrun supervision,
    /// DAC register sync, and lock-free mini-player snapshot publication.
    pub fn step(self: *AudioSessionEngine, now_ms: u64, tx_buf: []u8, render_budget_frames: u32) StepSummary {
        // 1. Check if active track/stream sample rate requires an oscillator/divider switch.
        const desired_rate = self.dsp_pipe.sample_rate_hz;
        if (!self.clock_ctrl.isSwitching() and !self.clock_ctrl.hasFault() and
            desired_rate != self.clock_ctrl.active_rate_hz)
        {
            if (self.clock_ctrl.requestSampleRate(desired_rate, now_ms)) |started| {
                if (started) self.clock_rate_requests +|= 1;
            } else |_| {}
        }

        // 2. Advance dual-oscillator clock-bank switch FSM.
        _ = self.clock_ctrl.tick(now_ms);
        if (self.clock_ctrl.hasFault()) {
            self.daemon.routing.emergencyShutdown(protocol.FaultBits.dac_fault);
            self.daemon.state = .faulted;
            self.daemon.fault_dirty = true;
            self.daemon.state_dirty = true;
        }

        // 3. Advance daemon (BBM relay routing, RPC commands, DSP render, snapshot, events).
        self.daemon.tick(now_ms, tx_buf, render_budget_frames);

        // 4. Immediately re-check sample rate if a gapless boundary switched track rate!
        const post_rate = self.dsp_pipe.sample_rate_hz;
        if (!self.clock_ctrl.isSwitching() and !self.clock_ctrl.hasFault() and
            post_rate != self.clock_ctrl.active_rate_hz)
        {
            if (self.clock_ctrl.requestSampleRate(post_rate, now_ms)) |started| {
                if (started) self.clock_rate_requests +|= 1;
            } else |_| {}
        }

        // 5. Propagate render underrun count changes to DcAndUnderrunWatchdog.
        if (self.daemon.underrun_count > self.last_underrun_count) {
            const delta = self.daemon.underrun_count - self.last_underrun_count;
            self.last_underrun_count = self.daemon.underrun_count;
            var i: u32 = 0;
            while (i < delta) : (i += 1) {
                _ = self.watchdog.onUnderrun();
            }
        } else if (render_budget_frames > 0 and self.daemon.state == .playing and !self.watchdog.isFaulted()) {
            _ = self.watchdog.onHealthyFrames(render_budget_frames);
        }

        // 6. Keep ES9039Q2M attenuation & format registers synced on changes.
        if (self.daemon.dsp.volume_half_db != self.last_synced_volume) {
            _ = self.hw_sink.syncVolumeHalfDb(self.daemon.dsp.volume_half_db);
            self.last_synced_volume = self.daemon.dsp.volume_half_db;
        }
        if (self.dsp_pipe.sample_rate_hz != self.last_synced_rate or
            self.dsp_pipe.bit_depth != self.last_synced_depth)
        {
            _ = self.hw_sink.syncFormat(
                self.dsp_pipe.sample_rate_hz,
                self.dsp_pipe.bit_depth,
                self.dsp_pipe.codec,
            );
            self.last_synced_rate = self.dsp_pipe.sample_rate_hz;
            self.last_synced_depth = self.dsp_pipe.bit_depth;
        }

        return .{
            .clock_switching = self.clock_ctrl.isSwitching(),
            .route_transitioning = self.daemon.routing.isTransitioning(),
            .dc_fault_tripped = self.watchdog.isFaulted(),
            .active_sample_rate_hz = self.clock_ctrl.active_rate_hz,
            .active_clock_family = self.clock_ctrl.active_family,
            .playback_state = self.daemon.state,
        };
    }

    fn applyCombinedHardwareMute(self: *AudioSessionEngine) void {
        const want_mute = self.clock_mute_active or self.route_mute_active or self.watchdog_mute_active;
        self.dsp_pipe.setHardwareMute(want_mute);
        _ = self.hw_sink.dac.setMute(self.hw_sink.dac.ptr, want_mute);
        self.hw_sink.dac_muted = want_mute;
    }

    fn guardedPcmSink(self: *AudioSessionEngine) dsp_pipeline.PcmSink {
        return .{
            .ptr = @ptrCast(self),
            .writeFrames = onGuardedSinkWrite,
        };
    }

    fn onGuardedSinkWrite(ctx: *anyopaque, frames: []const [2]i32, sample_rate_hz: u32, bit_depth: u8) usize {
        const self: *AudioSessionEngine = @ptrCast(@alignCast(ctx));
        // Inspect quantized PCM before forwarding to DAC; kill rails immediately on DC fault!
        if (bit_depth == 24 and !self.watchdog.inspectFrames24(frames)) {
            self.daemon.state = .faulted;
            self.daemon.fault_dirty = true;
            self.daemon.state_dirty = true;
            self.daemon.publishSnapshot();
            return 0;
        }
        return self.downstream_sink.writeFrames(self.downstream_sink.ptr, frames, sample_rate_hz, bit_depth);
    }

    fn coordinatedAmpHardware(self: *AudioSessionEngine) routing.AmpHardware {
        return .{
            .ptr = @ptrCast(self),
            .setDacMute = onRouteMute,
            .setOutputRelay = onRouteRelay,
            .setAmpStage = onRouteAmp,
            .readFaults = onRouteFaults,
        };
    }

    fn onRouteMute(ctx: *anyopaque, muted: bool) bool {
        const self: *AudioSessionEngine = @ptrCast(@alignCast(ctx));
        self.route_mute_active = muted;
        self.applyCombinedHardwareMute();
        return true;
    }

    fn onRouteRelay(ctx: *anyopaque, route: protocol.OutputRoute) bool {
        const self: *AudioSessionEngine = @ptrCast(@alignCast(ctx));
        const hw = self.hw_sink.asAmpHardware();
        return hw.setOutputRelay(hw.ptr, route);
    }

    fn onRouteAmp(ctx: *anyopaque, rail: protocol.AmpRailLevel) bool {
        const self: *AudioSessionEngine = @ptrCast(@alignCast(ctx));
        const hw = self.hw_sink.asAmpHardware();
        return hw.setAmpStage(hw.ptr, rail);
    }

    fn onRouteFaults(ctx: *anyopaque) u16 {
        const self: *AudioSessionEngine = @ptrCast(@alignCast(ctx));
        const hw = self.hw_sink.asAmpHardware();
        return hw.readFaults(hw.ptr);
    }

    fn coordinatedClockHardware(self: *AudioSessionEngine) clock_bank.ClockHardware {
        return .{
            .ptr = @ptrCast(self),
            .setSoftMute = onClockSoftMute,
            .isMuteSettled = onClockMuteSettled,
            .selectOscillator = onClockSelectOsc,
            .configureRate = onClockConfigureRate,
            .isClockLocked = onClockIsLocked,
        };
    }

    fn onClockSoftMute(ctx: *anyopaque, muted: bool) bool {
        const self: *AudioSessionEngine = @ptrCast(@alignCast(ctx));
        self.clock_mute_active = muted;
        self.applyCombinedHardwareMute();
        return self.raw_clock_hw.setSoftMute(self.raw_clock_hw.ptr, muted);
    }

    fn onClockMuteSettled(ctx: *anyopaque) bool {
        const self: *AudioSessionEngine = @ptrCast(@alignCast(ctx));
        return self.dsp_pipe.isSoftMuteSettled() and self.raw_clock_hw.isMuteSettled(self.raw_clock_hw.ptr);
    }

    fn onClockSelectOsc(ctx: *anyopaque, fam: clock_bank.ClockFamily) bool {
        const self: *AudioSessionEngine = @ptrCast(@alignCast(ctx));
        return self.raw_clock_hw.selectOscillator(self.raw_clock_hw.ptr, fam);
    }

    fn onClockConfigureRate(ctx: *anyopaque, rate_hz: u32, div: u16) bool {
        const self: *AudioSessionEngine = @ptrCast(@alignCast(ctx));
        return self.raw_clock_hw.configureRate(self.raw_clock_hw.ptr, rate_hz, div);
    }

    fn onClockIsLocked(ctx: *anyopaque) bool {
        const self: *AudioSessionEngine = @ptrCast(@alignCast(ctx));
        return self.raw_clock_hw.isClockLocked(self.raw_clock_hw.ptr);
    }

    fn coordinatedEmergencyHook(self: *AudioSessionEngine) dc_watchdog.EmergencyRelayHook {
        return .{
            .ptr = @ptrCast(self),
            .emergencyMute = onWatchdogEmergency,
            .softMute = onWatchdogSoftMute,
        };
    }

    fn onWatchdogEmergency(ctx: *anyopaque, fault_bits: u16) void {
        const self: *AudioSessionEngine = @ptrCast(@alignCast(ctx));
        self.watchdog_mute_active = true;
        self.applyCombinedHardwareMute();
        self.daemon.routing.emergencyShutdown(fault_bits);
        self.daemon.state = .faulted;
        self.daemon.fault_dirty = true;
        self.daemon.state_dirty = true;
    }

    fn onWatchdogSoftMute(ctx: *anyopaque, muted: bool) void {
        const self: *AudioSessionEngine = @ptrCast(@alignCast(ctx));
        self.watchdog_mute_active = muted;
        self.applyCombinedHardwareMute();
    }
};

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

const std = @import("std");
const audio = @import("root.zig");
const proto = audio.protocol;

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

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

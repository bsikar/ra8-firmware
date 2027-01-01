//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Always-running Cortex-M33 (`cpu1`) audio Daemon state machine.
//!
//! Coordinates the gapless playback queue, `fw_audio` codec/DSP chain hooks,
//! CUE/playlist/audiobook bookmark resume, safe break-before-make relay/amp
//! transitions, underrun/fault telemetry, lock-free `SharedSnapshot` publishing
//! for the persistent `fw_os` mini-player, and the `fw_rpc` server endpoint.

const std = @import("std");
const rpc = @import("fw_rpc");
const protocol = @import("protocol.zig");
const queue_mod = @import("queue.zig");
const routing_mod = @import("routing.zig");
const snapshot_mod = @import("snapshot.zig");

/// Consecutive audio render underruns before latching `FaultBits.underrun_storm`.
pub const underrun_storm_threshold: u16 = 8;

/// Complete DSP configuration forwarded to the `fw_audio` processing chain.
pub const DspConfig = struct {
    eq_enabled: bool = false,
    eq_preset: protocol.EqPreset = .flat,
    eq_bands_half_db: [10]i8 = @splat(0),
    crossfeed_enabled: bool = false,
    crossfeed_preset: protocol.CrossfeedPreset = .off,
    loudness_mode: protocol.LoudnessNormMode = .off,
    loudness_preamp_tenth_db: i16 = 0,
    volume_half_db: i16 = -40,
    muted: bool = false,
};

/// Result of one `AudioPipeline.renderFrames` call on `cpu1`.
pub const RenderOutcome = struct {
    frames_produced: u32 = 0,
    end_of_track: bool = false,
    underrun: bool = false,
    codec_error: bool = false,
};

/// Zig vtable connecting `AudioDaemon` to the `fw_audio` codec and DSP chain.
pub const AudioPipeline = struct {
    ptr: *anyopaque,
    openTrack: *const fn (ctx: *anyopaque, track: *const queue_mod.QueueTrack, start_ms: u32) bool,
    prepareNext: *const fn (ctx: *anyopaque, next_track: *const queue_mod.QueueTrack) bool,
    commitGapless: *const fn (ctx: *anyopaque, next_track: *const queue_mod.QueueTrack) bool,
    renderFrames: *const fn (ctx: *anyopaque, max_frames: u32) RenderOutcome,
    seekMs: *const fn (ctx: *anyopaque, position_ms: u32) bool,
    applyDsp: *const fn (ctx: *anyopaque, cfg: *const DspConfig) void,

    var noop_ctx: u8 = 0;

    fn noopOpen(_: *anyopaque, _: *const queue_mod.QueueTrack, _: u32) bool {
        return true;
    }
    fn noopPrepare(_: *anyopaque, _: *const queue_mod.QueueTrack) bool {
        return true;
    }
    fn noopCommit(_: *anyopaque, _: *const queue_mod.QueueTrack) bool {
        return true;
    }
    fn noopRender(_: *anyopaque, max_frames: u32) RenderOutcome {
        return .{ .frames_produced = max_frames };
    }
    fn noopSeek(_: *anyopaque, _: u32) bool {
        return true;
    }
    fn noopDsp(_: *anyopaque, _: *const DspConfig) void {}

    pub fn noop() AudioPipeline {
        return .{
            .ptr = @ptrCast(&noop_ctx),
            .openTrack = noopOpen,
            .prepareNext = noopPrepare,
            .commitGapless = noopCommit,
            .renderFrames = noopRender,
            .seekMs = noopSeek,
            .applyDsp = noopDsp,
        };
    }
};

/// Daemon RPC server type bound to `AudioDaemon` and `protocol.Method` routes.
pub const RpcServer = rpc.Server(AudioDaemon, protocol.max_rpc_body, rpc_routes);

/// Always-running `cpu1` audio Daemon.
pub const AudioDaemon = struct {
    pipeline: AudioPipeline,
    routing: routing_mod.RouteController,
    queue: queue_mod.PlaybackQueue = .{},
    bookmarks: queue_mod.BookmarkStore = .{},
    dsp: DspConfig = .{},
    shared_snapshot: ?*snapshot_mod.SharedSnapshot = null,

    state: protocol.PlaybackState = .stopped,
    position_ms: u32 = 0,
    sub_ms_frames: u32 = 0,
    gapless_ready: bool = false,
    preloaded_track_id: u32 = 0,
    now_ms: u64 = 0,

    frames_rendered: u64 = 0,
    underrun_count: u32 = 0,
    consecutive_underruns: u16 = 0,
    gapless_transitions: u32 = 0,
    daemon_faults: u16 = protocol.FaultBits.none,
    daemon_fault_count: u32 = 0,

    state_dirty: bool = true,
    fault_dirty: bool = false,

    server: RpcServer = undefined,
    server_attached: bool = false,

    /// Initializes the daemon state machine. Call `attachRpc` to bind a `fw_rpc`
    /// transport (e.g. `RingTransport` on dual-core SRAM or `Loopback` in host tests).
    pub fn init(
        pipeline: AudioPipeline,
        hw: routing_mod.AmpHardware,
        policy: routing_mod.RoutingPolicy,
        shared_snapshot: ?*snapshot_mod.SharedSnapshot,
    ) AudioDaemon {
        var self: AudioDaemon = .{
            .pipeline = pipeline,
            .routing = routing_mod.RouteController.init(hw, policy),
            .shared_snapshot = shared_snapshot,
        };
        self.pipeline.applyDsp(self.pipeline.ptr, &self.dsp);
        self.publishSnapshot();
        return self;
    }

    /// Attaches an `fw_rpc` transport and receive buffer in place.
    /// Must be called after `self` is at its final address in memory.
    pub fn attachRpc(self: *AudioDaemon, wire: rpc.Transport, rx_buf: []u8) void {
        const caps = protocol.Caps.pack(protocol.protocol_version, protocol.Caps.default_features);
        std.debug.assert(rx_buf.len >= protocol.Env.max_frame);
        self.server.initInPlace(wire, rx_buf, self, caps) catch unreachable;
        self.server_attached = true;
    }

    /// Updates external thermal/PD/battery safety inputs (called by `cpu1` monitor loop).
    pub fn updateSafety(self: *AudioDaemon, safety: routing_mod.SafetyInputs, now_ms: u64) void {
        self.now_ms = now_ms;
        if (self.routing.updateSafety(safety, now_ms)) {
            if (self.routing.hasCriticalFault()) {
                self.saveActiveAudiobookBookmark();
                self.state = .faulted;
            }
            self.fault_dirty = true;
            self.state_dirty = true;
            self.publishSnapshot();
        }
    }

    /// Replaces or appends tracks locally (also invoked by the `set_queue` RPC).
    pub fn loadQueue(
        self: *AudioDaemon,
        tracks: []const queue_mod.QueueTrack,
        start_index: u16,
        repeat: protocol.RepeatMode,
        shuffle: bool,
        seed: u32,
        autoplay: bool,
        resume_bookmark: bool,
    ) queue_mod.QueueError!void {
        self.saveActiveAudiobookBookmark();
        try self.queue.replace(tracks, start_index, repeat, shuffle, seed);
        self.gapless_ready = false;
        self.preloaded_track_id = 0;

        if (self.queue.current()) |track| {
            const start_pos = self.resolveStartPosition(track, resume_bookmark);
            self.openCurrentTrack(track, start_pos);
            if (autoplay) {
                self.startPlaybackInternal();
            } else {
                self.state = .paused;
            }
        } else {
            self.state = .stopped;
            self.position_ms = 0;
        }
        self.state_dirty = true;
        self.publishSnapshot();
    }

    /// Main deterministic `cpu1` daemon tick:
    /// 1. Advances break-before-make relay/amp transitions & checks hardware faults.
    /// 2. Pumps pending `fw_rpc` requests from `cpu0`.
    /// 3. Renders audio frames, handles underruns, CUE bounds, and gapless handoff.
    /// 4. Publishes lock-free mini-player snapshot and pushes `state_event`/`fault_event`.
    pub fn tick(self: *AudioDaemon, now_ms: u64, tx_buf: []u8, render_budget_frames: u32) void {
        self.now_ms = now_ms;

        if (self.routing.tick(now_ms)) {
            if (self.routing.hasCriticalFault()) {
                self.saveActiveAudiobookBookmark();
                self.state = .faulted;
                self.fault_dirty = true;
            }
            self.state_dirty = true;
        }

        if (self.server_attached) {
            var budget: usize = 8;
            while (budget > 0) : (budget -= 1) {
                const step = self.server.poll(tx_buf) catch {
                    break;
                };
                if (step == .idle) break;
                if (step == .greeted) {
                    self.state_dirty = true;
                }
            }
        }

        if (self.state == .playing and !self.routing.hasCriticalFault() and render_budget_frames > 0) {
            self.renderStep(render_budget_frames);
        }

        if (self.state_dirty or self.fault_dirty) {
            self.publishSnapshot();
        }

        if (self.server_attached and self.server.peer_caps != null) {
            if (self.fault_dirty) {
                const fault_ev = self.buildFaultEvent();
                _ = self.server.emit(protocol.FaultEventWire, protocol.Topic.fault_event, fault_ev, tx_buf) catch {};
                self.fault_dirty = false;
            }
            if (self.state_dirty) {
                const state_ev = self.buildStateWire();
                _ = self.server.emit(protocol.StateWire, protocol.Topic.state_event, state_ev, tx_buf) catch {};
                self.state_dirty = false;
            }
        } else {
            self.fault_dirty = false;
            self.state_dirty = false;
        }
    }

    /// Builds a complete `AudioStatus` snapshot aligned with `fw_os`.
    pub fn buildStatus(self: *const AudioDaemon) snapshot_mod.AudioStatus {
        var st: snapshot_mod.AudioStatus = .{
            .state = self.state,
            .volume_half_db = self.dsp.volume_half_db,
            .muted = self.dsp.muted,
            .route = self.routing.active_route,
            .amp_mode = self.routing.active_mode,
            .desktop_lockout_reason = self.routing.currentDesktopLockout(),
            .eq_preset = self.dsp.eq_preset,
            .eq_bands_db = self.dsp.eq_bands_half_db,
            .crossfeed_enabled = self.dsp.crossfeed_enabled,
            .loudness_norm_enabled = self.dsp.loudness_mode != .off,
            .gapless_ready = self.gapless_ready,
            .shuffle = self.queue.shuffle,
            .repeat = self.queue.repeat,
            .position_ms = self.relativeTrackPositionMs(),
            .duration_ms = 0,
            .sample_rate_hz = 44_100,
            .bit_depth = 16,
            .queue_index = self.queue.cursor,
            .queue_len = self.queue.len(),
            .underrun_count = self.underrun_count,
        };
        if (self.queue.current()) |track| {
            st.duration_ms = track.effectiveDurationMs();
            st.sample_rate_hz = track.sample_rate_hz;
            st.bit_depth = track.bit_depth;
            st.setCodecName(track.codec.displayName());
            st.setTitle(track.title());
            st.setArtist(track.artist());
        } else {
            st.setCodecName(protocol.AudioCodec.unknown.displayName());
        }
        return st;
    }

    pub fn buildTelemetry(self: *const AudioDaemon) snapshot_mod.TelemetrySnapshot {
        return .{
            .frames_rendered = self.frames_rendered,
            .underrun_count = self.underrun_count,
            .consecutive_underruns = self.consecutive_underruns,
            .fault_count = self.routing.fault_count + self.daemon_fault_count,
            .active_faults = self.routing.active_faults | self.daemon_faults,
            .gapless_transitions = self.gapless_transitions,
            .relay_switches = self.routing.relay_switches,
            .thermal_foldbacks = self.routing.thermal_foldbacks,
            .pd_foldbacks = self.routing.pd_foldbacks,
            .active_rail = self.routing.active_rail,
            .thermal_tier = self.routing.safety.thermal_tier,
            .transition_active = self.routing.isTransitioning(),
            .track_id = if (self.queue.current()) |t| t.track_id else 0,
        };
    }

    pub fn buildStateWire(self: *const AudioDaemon) protocol.StateWire {
        var flags: u16 = 0;
        if (self.dsp.muted) flags |= protocol.StateFlags.muted;
        if (self.dsp.crossfeed_enabled) flags |= protocol.StateFlags.crossfeed_enabled;
        if (self.dsp.loudness_mode != .off) flags |= protocol.StateFlags.loudness_norm_enabled;
        if (self.gapless_ready) flags |= protocol.StateFlags.gapless_ready;
        if (self.queue.shuffle) flags |= protocol.StateFlags.shuffle;
        if (self.routing.isTransitioning()) flags |= protocol.StateFlags.transition_active;
        if (self.dsp.eq_enabled) flags |= protocol.StateFlags.eq_enabled;

        const current_track = self.queue.current();
        return .{
            .proto_version = protocol.protocol_version,
            .state = self.state,
            .route = self.routing.active_route,
            .amp_mode = self.routing.active_mode,
            .active_rail = self.routing.active_rail,
            .desktop_lockout = self.routing.currentDesktopLockout(),
            .eq_preset = self.dsp.eq_preset,
            .crossfeed_preset = self.dsp.crossfeed_preset,
            .loudness_mode = self.dsp.loudness_mode,
            .repeat = self.queue.repeat,
            .codec = if (current_track) |t| t.codec else .unknown,
            .bit_depth = if (current_track) |t| t.bit_depth else 16,
            .flags = flags,
            .fault_bits = self.routing.active_faults | self.daemon_faults,
            .volume_half_db = self.dsp.volume_half_db,
            .queue_index = self.queue.cursor,
            .queue_len = self.queue.len(),
            .track_id = if (current_track) |t| t.track_id else 0,
            .position_ms = self.relativeTrackPositionMs(),
            .duration_ms = if (current_track) |t| t.effectiveDurationMs() else 0,
            .sample_rate_hz = if (current_track) |t| t.sample_rate_hz else 44_100,
            .underrun_count = self.underrun_count,
            .gapless_transitions = self.gapless_transitions,
            .eq_b0 = self.dsp.eq_bands_half_db[0],
            .eq_b1 = self.dsp.eq_bands_half_db[1],
            .eq_b2 = self.dsp.eq_bands_half_db[2],
            .eq_b3 = self.dsp.eq_bands_half_db[3],
            .eq_b4 = self.dsp.eq_bands_half_db[4],
            .eq_b5 = self.dsp.eq_bands_half_db[5],
            .eq_b6 = self.dsp.eq_bands_half_db[6],
            .eq_b7 = self.dsp.eq_bands_half_db[7],
            .eq_b8 = self.dsp.eq_bands_half_db[8],
            .eq_b9 = self.dsp.eq_bands_half_db[9],
            .title = if (current_track) |t| t.title() else "",
            .artist = if (current_track) |t| t.artist() else "",
        };
    }

    fn buildFaultEvent(self: *const AudioDaemon) protocol.FaultEventWire {
        return .{
            .proto_version = protocol.protocol_version,
            .fault_bits = self.routing.active_faults | self.daemon_faults,
            .desktop_lockout = self.routing.currentDesktopLockout(),
            .thermal_tier = self.routing.safety.thermal_tier,
            .active_rail = self.routing.active_rail,
            .underrun_count = self.underrun_count,
            .fault_count = self.routing.fault_count + self.daemon_fault_count,
        };
    }

    pub fn publishSnapshot(self: *AudioDaemon) void {
        if (self.shared_snapshot) |slot| {
            slot.publish(self.buildStatus(), self.buildTelemetry());
        }
    }

    fn relativeTrackPositionMs(self: *const AudioDaemon) u32 {
        const track = self.queue.current() orelse return 0;
        const start = track.effectiveStartMs();
        return self.position_ms -| start;
    }

    fn resolveStartPosition(self: *const AudioDaemon, track: *const queue_mod.QueueTrack, resume_bookmark: bool) u32 {
        const base_start = track.effectiveStartMs();
        if (resume_bookmark and track.book_id != 0) {
            if (self.bookmarks.resumePositionMs(track.book_id)) |saved_ms| {
                const max_end = track.effectiveEndMs();
                if (max_end > base_start) {
                    return std.math.clamp(saved_ms, base_start, max_end);
                }
                return @max(saved_ms, base_start);
            }
        }
        return base_start;
    }

    fn openCurrentTrack(self: *AudioDaemon, track: *const queue_mod.QueueTrack, start_ms: u32) void {
        self.position_ms = start_ms;
        self.sub_ms_frames = 0;
        self.gapless_ready = false;
        self.preloaded_track_id = 0;
        if (!self.pipeline.openTrack(self.pipeline.ptr, track, start_ms)) {
            self.latchDaemonFault(protocol.FaultBits.codec_error);
            self.state = .faulted;
            return;
        }
        self.prepareGaplessNext();
    }

    fn prepareGaplessNext(self: *AudioDaemon) void {
        const next_track = self.queue.peekGaplessNext() orelse {
            self.gapless_ready = false;
            self.preloaded_track_id = 0;
            return;
        };
        if (self.pipeline.prepareNext(self.pipeline.ptr, next_track)) {
            self.gapless_ready = true;
            self.preloaded_track_id = next_track.track_id;
        } else {
            self.gapless_ready = false;
            self.preloaded_track_id = 0;
        }
    }

    fn startPlaybackInternal(self: *AudioDaemon) void {
        if (self.routing.hasCriticalFault()) {
            self.state = .faulted;
            return;
        }
        self.routing.powerUpDefault(self.now_ms) catch {};
        self.state = .playing;
        self.consecutive_underruns = 0;
        self.daemon_faults &= ~protocol.FaultBits.underrun_storm;
        if (!self.gapless_ready) self.prepareGaplessNext();
    }

    fn saveActiveAudiobookBookmark(self: *AudioDaemon) void {
        const track = self.queue.current() orelse return;
        if (track.book_id == 0) return;
        self.bookmarks.save(track.book_id, self.position_ms, track.chapter_index, 100, self.now_ms);
    }

    fn latchDaemonFault(self: *AudioDaemon, bits: u16) void {
        if ((self.daemon_faults & bits) != bits) {
            self.daemon_fault_count += 1;
        }
        self.daemon_faults |= bits;
        self.fault_dirty = true;
    }

    fn renderStep(self: *AudioDaemon, budget_frames: u32) void {
        const track = self.queue.current() orelse {
            self.state = .stopped;
            self.state_dirty = true;
            return;
        };

        const outcome = self.pipeline.renderFrames(self.pipeline.ptr, budget_frames);
        if (outcome.codec_error) {
            self.saveActiveAudiobookBookmark();
            self.latchDaemonFault(protocol.FaultBits.codec_error);
            self.state = .faulted;
            self.state_dirty = true;
            return;
        }

        if (outcome.underrun) {
            self.underrun_count += 1;
            self.consecutive_underruns +|= 1;
            self.state_dirty = true;
            if (self.consecutive_underruns >= underrun_storm_threshold) {
                self.latchDaemonFault(protocol.FaultBits.underrun_storm);
                self.state = .buffering;
            }
            return;
        }

        self.consecutive_underruns = 0;
        if (outcome.frames_produced > 0) {
            self.frames_rendered += outcome.frames_produced;
            const rate: u64 = if (track.sample_rate_hz == 0) 44_100 else track.sample_rate_hz;
            const total_sub: u64 = @as(u64, self.sub_ms_frames) + @as(u64, outcome.frames_produced) * 1000;
            const delta_ms: u32 = @intCast(total_sub / rate);
            self.sub_ms_frames = @intCast(total_sub % rate);
            self.position_ms +|= delta_ms;
            self.state_dirty = true;
        }

        const reached_cue_end = track.isCueSpan() and self.position_ms >= track.cue_end_ms;
        const reached_duration = !track.isCueSpan() and track.duration_ms > 0 and self.position_ms >= track.duration_ms;

        if (outcome.end_of_track or reached_cue_end or reached_duration) {
            self.handleTrackBoundary();
        }
    }

    fn handleTrackBoundary(self: *AudioDaemon) void {
        self.saveActiveAudiobookBookmark();

        const was_gapless = self.gapless_ready;
        const next_track = self.queue.advanceGapless() orelse {
            self.state = .stopped;
            self.gapless_ready = false;
            self.preloaded_track_id = 0;
            self.state_dirty = true;
            return;
        };

        const next_start = next_track.effectiveStartMs();
        self.position_ms = next_start;
        self.sub_ms_frames = 0;
        self.gapless_ready = false;

        if (was_gapless and self.preloaded_track_id == next_track.track_id and
            self.pipeline.commitGapless(self.pipeline.ptr, next_track))
        {
            self.gapless_transitions += 1;
        } else if (!self.pipeline.openTrack(self.pipeline.ptr, next_track, next_start)) {
            self.latchDaemonFault(protocol.FaultBits.codec_error);
            self.state = .faulted;
            self.state_dirty = true;
            return;
        }

        self.prepareGaplessNext();
        self.state_dirty = true;
    }

    fn checkVersion(ver: u16) ?rpc.Code {
        if (ver != protocol.protocol_version) {
            return protocol.AppError.version_mismatch.toRpcCode();
        }
        return null;
    }

    fn mapRouteError(err: routing_mod.RouteError) rpc.Code {
        return switch (err) {
            error.SeHvLockout => protocol.AppError.se_hv_lockout.toRpcCode(),
            error.ThermalLockout => protocol.AppError.thermal_lockout.toRpcCode(),
            error.PdLockout => protocol.AppError.pd_lockout.toRpcCode(),
            error.RelayBusy => protocol.AppError.relay_busy.toRpcCode(),
            error.HardwareFault => protocol.AppError.hardware_fault.toRpcCode(),
        };
    }

    fn rpcPlay(self: *AudioDaemon, args: protocol.PlayArgs) rpc.Outcome(protocol.StateWire) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        if (self.queue.isEmpty()) return .{ .err = protocol.AppError.empty_queue.toRpcCode() };
        if (self.routing.hasCriticalFault()) return .{ .err = protocol.AppError.hardware_fault.toRpcCode() };

        if (args.track_index_plus_one > 0) {
            self.saveActiveAudiobookBookmark();
            const track = self.queue.selectOrderIndex(args.track_index_plus_one - 1) catch
                return .{ .err = protocol.AppError.invalid_arg.toRpcCode() };
            const start_pos = self.resolveStartPosition(track, true);
            self.openCurrentTrack(track, start_pos);
        } else if (self.state == .stopped) {
            if (self.queue.current()) |track| {
                const start_pos = self.resolveStartPosition(track, true);
                self.openCurrentTrack(track, start_pos);
            }
        }

        self.startPlaybackInternal();
        self.state_dirty = true;
        self.publishSnapshot();
        return .{ .ok = self.buildStateWire() };
    }

    fn rpcPause(self: *AudioDaemon, args: protocol.EmptyArgs) rpc.Outcome(protocol.StateWire) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        if (self.state == .playing or self.state == .buffering) {
            self.saveActiveAudiobookBookmark();
            self.state = .paused;
            self.state_dirty = true;
            self.publishSnapshot();
        }
        return .{ .ok = self.buildStateWire() };
    }

    fn rpcStop(self: *AudioDaemon, args: protocol.EmptyArgs) rpc.Outcome(protocol.StateWire) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        self.saveActiveAudiobookBookmark();
        self.state = .stopped;
        self.position_ms = if (self.queue.current()) |t| t.effectiveStartMs() else 0;
        self.sub_ms_frames = 0;
        self.state_dirty = true;
        self.publishSnapshot();
        return .{ .ok = self.buildStateWire() };
    }

    fn rpcSeek(self: *AudioDaemon, args: protocol.SeekArgs) rpc.Outcome(protocol.StateWire) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        const track = self.queue.current() orelse return .{ .err = protocol.AppError.empty_queue.toRpcCode() };

        const start_ms = track.effectiveStartMs();
        const dur_ms = track.effectiveDurationMs();
        const clamped_rel = if (dur_ms > 0) @min(args.position_ms, dur_ms) else args.position_ms;
        const abs_ms = start_ms +| clamped_rel;

        if (!self.pipeline.seekMs(self.pipeline.ptr, abs_ms)) {
            self.latchDaemonFault(protocol.FaultBits.codec_error);
            return .{ .err = protocol.AppError.hardware_fault.toRpcCode() };
        }
        self.position_ms = abs_ms;
        self.sub_ms_frames = 0;
        self.state_dirty = true;
        self.publishSnapshot();
        return .{ .ok = self.buildStateWire() };
    }

    fn rpcNext(self: *AudioDaemon, args: protocol.EmptyArgs) rpc.Outcome(protocol.StateWire) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        if (self.queue.isEmpty()) return .{ .err = protocol.AppError.empty_queue.toRpcCode() };
        self.saveActiveAudiobookBookmark();

        const next_track = self.queue.advanceManualNext() orelse {
            self.state = .stopped;
            self.state_dirty = true;
            self.publishSnapshot();
            return .{ .ok = self.buildStateWire() };
        };
        const start_pos = self.resolveStartPosition(next_track, true);
        self.openCurrentTrack(next_track, start_pos);
        if (self.state == .playing) {
            self.startPlaybackInternal();
        }
        self.state_dirty = true;
        self.publishSnapshot();
        return .{ .ok = self.buildStateWire() };
    }

    fn rpcPrev(self: *AudioDaemon, args: protocol.PrevArgs) rpc.Outcome(protocol.StateWire) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        if (self.queue.isEmpty()) return .{ .err = protocol.AppError.empty_queue.toRpcCode() };

        const rel_ms = self.relativeTrackPositionMs();
        const force = args.force_previous != 0;
        const outcome = self.queue.stepPrev(rel_ms, force);
        switch (outcome) {
            .empty => return .{ .err = protocol.AppError.empty_queue.toRpcCode() },
            .restarted => {
                if (self.queue.current()) |track| {
                    const start_ms = track.effectiveStartMs();
                    _ = self.pipeline.seekMs(self.pipeline.ptr, start_ms);
                    self.position_ms = start_ms;
                    self.sub_ms_frames = 0;
                }
            },
            .moved => {
                self.saveActiveAudiobookBookmark();
                if (self.queue.current()) |track| {
                    const start_pos = self.resolveStartPosition(track, false);
                    self.openCurrentTrack(track, start_pos);
                }
            },
        }
        self.state_dirty = true;
        self.publishSnapshot();
        return .{ .ok = self.buildStateWire() };
    }

    fn rpcSetQueue(self: *AudioDaemon, args: protocol.SetQueueArgs) rpc.Outcome(protocol.StateWire) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        if (args.tracks_blob.len % protocol.wire_track_entry_bytes != 0) {
            return .{ .err = protocol.AppError.invalid_arg.toRpcCode() };
        }
        const batch_len = args.tracks_blob.len / protocol.wire_track_entry_bytes;
        const is_append = (args.flags & protocol.QueueFlags.append) != 0;

        if (!is_append) {
            self.saveActiveAudiobookBookmark();
            self.queue.clear();
        }
        if (@as(usize, self.queue.len()) + batch_len > queue_mod.max_queue_tracks) {
            return .{ .err = protocol.AppError.invalid_arg.toRpcCode() };
        }

        for (0..batch_len) |i| {
            const chunk = args.tracks_blob[i * protocol.wire_track_entry_bytes ..][0..protocol.wire_track_entry_bytes];
            const wire_track = protocol.QueueTrackWire.unpack(chunk) catch
                return .{ .err = protocol.AppError.invalid_arg.toRpcCode() };
            self.queue.append(queue_mod.QueueTrack.fromWire(wire_track)) catch
                return .{ .err = protocol.AppError.invalid_arg.toRpcCode() };
        }

        self.queue.repeat = args.repeat;
        if (!is_append) {
            if (self.queue.len() > 0) {
                self.queue.cursor = @min(args.start_index, self.queue.len() - 1);
            }
            const want_shuffle = (args.flags & protocol.QueueFlags.shuffle) != 0;
            self.queue.shuffle = false;
            if (want_shuffle) {
                self.queue.setShuffle(true, args.shuffle_seed);
            }
            if (self.queue.current()) |track| {
                const resume_bm = (args.flags & protocol.QueueFlags.resume_bookmark) != 0;
                const start_pos = self.resolveStartPosition(track, resume_bm);
                self.openCurrentTrack(track, start_pos);
                if ((args.flags & protocol.QueueFlags.autoplay) != 0) {
                    self.startPlaybackInternal();
                } else {
                    self.state = .paused;
                }
            } else {
                self.state = .stopped;
            }
        } else {
            self.prepareGaplessNext();
        }

        self.state_dirty = true;
        self.publishSnapshot();
        return .{ .ok = self.buildStateWire() };
    }

    fn rpcSetVolumeDb(self: *AudioDaemon, args: protocol.SetVolumeDbArgs) rpc.Outcome(protocol.StateWire) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        if (args.volume_half_db < protocol.min_volume_half_db or
            args.volume_half_db > protocol.max_volume_half_db)
        {
            return .{ .err = protocol.AppError.invalid_arg.toRpcCode() };
        }
        if (args.mute_action > 2) {
            return .{ .err = protocol.AppError.invalid_arg.toRpcCode() };
        }

        self.dsp.volume_half_db = args.volume_half_db;
        if (args.mute_action == 0) {
            self.dsp.muted = false;
            self.routing.setUserMute(false);
        } else if (args.mute_action == 1) {
            self.dsp.muted = true;
            self.routing.setUserMute(true);
        }
        self.pipeline.applyDsp(self.pipeline.ptr, &self.dsp);
        self.state_dirty = true;
        self.publishSnapshot();
        return .{ .ok = self.buildStateWire() };
    }

    fn rpcSetOutputRoute(self: *AudioDaemon, args: protocol.SetOutputRouteArgs) rpc.Outcome(protocol.StateWire) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        self.routing.requestRoute(args.route, self.now_ms) catch |err| {
            return .{ .err = mapRouteError(err) };
        };
        self.state_dirty = true;
        self.publishSnapshot();
        return .{ .ok = self.buildStateWire() };
    }

    fn rpcSetAmpMode(self: *AudioDaemon, args: protocol.SetAmpModeArgs) rpc.Outcome(protocol.StateWire) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        self.routing.requestAmpMode(args.mode, self.now_ms) catch |err| {
            self.fault_dirty = true;
            return .{ .err = mapRouteError(err) };
        };
        self.state_dirty = true;
        self.publishSnapshot();
        return .{ .ok = self.buildStateWire() };
    }

    fn rpcSetEq(self: *AudioDaemon, args: protocol.SetEqArgs) rpc.Outcome(protocol.StateWire) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        const bands = args.toBands();
        for (bands) |gain| {
            if (gain < protocol.min_eq_band_half_db or gain > protocol.max_eq_band_half_db) {
                return .{ .err = protocol.AppError.invalid_arg.toRpcCode() };
            }
        }
        self.dsp.eq_enabled = args.enabled != 0;
        self.dsp.eq_preset = args.preset;
        self.dsp.eq_bands_half_db = bands;
        self.pipeline.applyDsp(self.pipeline.ptr, &self.dsp);
        self.state_dirty = true;
        self.publishSnapshot();
        return .{ .ok = self.buildStateWire() };
    }

    fn rpcSetCrossfeed(self: *AudioDaemon, args: protocol.SetCrossfeedArgs) rpc.Outcome(protocol.StateWire) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        self.dsp.crossfeed_enabled = args.enabled != 0 and args.preset != .off;
        self.dsp.crossfeed_preset = if (self.dsp.crossfeed_enabled) args.preset else .off;
        self.pipeline.applyDsp(self.pipeline.ptr, &self.dsp);
        self.state_dirty = true;
        self.publishSnapshot();
        return .{ .ok = self.buildStateWire() };
    }

    fn rpcSetLoudnessNorm(self: *AudioDaemon, args: protocol.SetLoudnessNormArgs) rpc.Outcome(protocol.StateWire) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        if (args.preamp_tenth_db < -120 or args.preamp_tenth_db > 120) {
            return .{ .err = protocol.AppError.invalid_arg.toRpcCode() };
        }
        self.dsp.loudness_mode = args.mode;
        self.dsp.loudness_preamp_tenth_db = args.preamp_tenth_db;
        self.pipeline.applyDsp(self.pipeline.ptr, &self.dsp);
        self.state_dirty = true;
        self.publishSnapshot();
        return .{ .ok = self.buildStateWire() };
    }

    fn rpcGetState(self: *AudioDaemon, args: protocol.EmptyArgs) rpc.Outcome(protocol.StateWire) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        return .{ .ok = self.buildStateWire() };
    }

    fn rpcSetPlaybackModes(self: *AudioDaemon, args: protocol.SetPlaybackModesArgs) rpc.Outcome(protocol.StateWire) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        if (args.shuffle_action > 2) return .{ .err = protocol.AppError.invalid_arg.toRpcCode() };
        if (args.apply_repeat != 0) {
            self.queue.repeat = args.repeat;
        }
        if (args.shuffle_action == 0) {
            self.queue.setShuffle(false, args.shuffle_seed);
        } else if (args.shuffle_action == 1) {
            self.queue.setShuffle(true, args.shuffle_seed);
        }
        self.prepareGaplessNext();
        self.state_dirty = true;
        self.publishSnapshot();
        return .{ .ok = self.buildStateWire() };
    }

    fn rpcSaveBookmark(self: *AudioDaemon, args: protocol.SaveBookmarkArgs) rpc.Outcome(protocol.BookmarkReply) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        if (args.book_id == 0) return .{ .err = protocol.AppError.invalid_arg.toRpcCode() };
        self.bookmarks.save(args.book_id, args.position_ms, args.chapter_index, args.speed_x100, self.now_ms);
        return .{ .ok = .{
            .proto_version = protocol.protocol_version,
            .book_id = args.book_id,
            .position_ms = args.position_ms,
            .chapter_index = args.chapter_index,
            .speed_x100 = if (args.speed_x100 == 0) 100 else args.speed_x100,
        } };
    }

    fn rpcRestoreBookmark(self: *AudioDaemon, args: protocol.RestoreBookmarkArgs) rpc.Outcome(protocol.BookmarkReply) {
        if (checkVersion(args.proto_version)) |code| return .{ .err = code };
        const entry = self.bookmarks.lookup(args.book_id) orelse
            return .{ .err = protocol.AppError.bookmark_not_found.toRpcCode() };
        const resume_ms = self.bookmarks.resumePositionMs(args.book_id) orelse entry.position_ms;
        return .{ .ok = .{
            .proto_version = protocol.protocol_version,
            .book_id = entry.book_id,
            .position_ms = resume_ms,
            .chapter_index = entry.chapter_index,
            .speed_x100 = entry.speed_x100,
        } };
    }
};

pub const rpc_routes = .{
    .{ protocol.Method.play, AudioDaemon.rpcPlay },
    .{ protocol.Method.pause, AudioDaemon.rpcPause },
    .{ protocol.Method.stop, AudioDaemon.rpcStop },
    .{ protocol.Method.seek, AudioDaemon.rpcSeek },
    .{ protocol.Method.next, AudioDaemon.rpcNext },
    .{ protocol.Method.prev, AudioDaemon.rpcPrev },
    .{ protocol.Method.set_queue, AudioDaemon.rpcSetQueue },
    .{ protocol.Method.set_volume_db, AudioDaemon.rpcSetVolumeDb },
    .{ protocol.Method.set_output_route, AudioDaemon.rpcSetOutputRoute },
    .{ protocol.Method.set_amp_mode, AudioDaemon.rpcSetAmpMode },
    .{ protocol.Method.set_eq, AudioDaemon.rpcSetEq },
    .{ protocol.Method.set_crossfeed, AudioDaemon.rpcSetCrossfeed },
    .{ protocol.Method.set_loudness_norm, AudioDaemon.rpcSetLoudnessNorm },
    .{ protocol.Method.get_state, AudioDaemon.rpcGetState },
    .{ protocol.Method.set_playback_modes, AudioDaemon.rpcSetPlaybackModes },
    .{ protocol.Method.save_bookmark, AudioDaemon.rpcSaveBookmark },
    .{ protocol.Method.restore_bookmark, AudioDaemon.rpcRestoreBookmark },
};

test "end-to-end gapless playback transition across 3 tracks and lock-free snapshot" {
    var rig: TestRig = undefined;
    try rig.init();

    // 3 short 100 ms tracks @ 48 kHz (4800 frames each)
    const tracks = [_]proto.QueueTrackWire{
        .{ .track_id = 1, .duration_ms = 100, .sample_rate_hz = 48_000, .bit_depth = 24, .codec = .flac },
        .{ .track_id = 2, .duration_ms = 100, .sample_rate_hz = 48_000, .bit_depth = 24, .codec = .flac },
        .{ .track_id = 3, .duration_ms = 100, .sample_rate_hz = 48_000, .bit_depth = 24, .codec = .flac },
    };
    _ = try rig.client.setQueue(&tracks, 0, .off, proto.QueueFlags.autoplay, 0);
    rig.settleRouting();

    try std.testing.expectEqual(proto.PlaybackState.playing, rig.client.status().state);
    try std.testing.expect(rig.client.status().gapless_ready);
    try std.testing.expectEqual(@as(u32, 2), rig.pipeline.last_prepared_track);

    // Render 4800 frames -> exact track 1 boundary -> gapless handoff to track 2!
    rig.pump(4_800);
    try std.testing.expectEqual(@as(u32, 1), rig.pipeline.gapless_commits);
    try std.testing.expectEqual(@as(u32, 1), rig.daemon.gapless_transitions);
    try std.testing.expectEqual(@as(u16, 1), rig.client.status().queue_index);
    try std.testing.expectEqual(@as(u32, 3), rig.pipeline.last_prepared_track);
    try std.testing.expectEqual(proto.PlaybackState.playing, rig.client.status().state);

    // Render track 2 -> gapless handoff to track 3 (last track: gapless_ready becomes false)
    rig.pump(4_800);
    try std.testing.expectEqual(@as(u32, 2), rig.daemon.gapless_transitions);
    try std.testing.expectEqual(@as(u16, 2), rig.client.status().queue_index);
    try std.testing.expect(!rig.client.status().gapless_ready);

    // Verify lock-free SharedSnapshot matches client state for the mini-player
    var snap_status: audio.AudioStatus = undefined;
    var snap_tel: audio.TelemetrySnapshot = undefined;
    try std.testing.expect(rig.shared.read(&snap_status, &snap_tel));
    try std.testing.expectEqual(@as(u16, 2), snap_status.queue_index);
    try std.testing.expectEqual(@as(u32, 2), snap_tel.gapless_transitions);
    try std.testing.expectEqual(@as(u64, 9_600), snap_tel.frames_rendered);

    // Render track 3 -> end of queue cleanly stops playback
    rig.pump(4_800);
    try std.testing.expectEqual(proto.PlaybackState.stopped, rig.client.status().state);
}

const audio = @import("root.zig");
const proto = audio.protocol;

const MockPipeline = struct {
    opened_count: u32 = 0,
    last_opened_track: u32 = 0,
    last_open_start_ms: u32 = 0,
    prepared_count: u32 = 0,
    last_prepared_track: u32 = 0,
    gapless_commits: u32 = 0,
    dsp_updates: u32 = 0,
    last_dsp: audio.DspConfig = .{},
    inject_underrun: bool = false,
    inject_codec_error: bool = false,

    fn openTrack(ctx: *anyopaque, track: *const audio.QueueTrack, start_ms: u32) bool {
        const self: *MockPipeline = @ptrCast(@alignCast(ctx));
        self.opened_count += 1;
        self.last_opened_track = track.track_id;
        self.last_open_start_ms = start_ms;
        return true;
    }

    fn prepareNext(ctx: *anyopaque, track: *const audio.QueueTrack) bool {
        const self: *MockPipeline = @ptrCast(@alignCast(ctx));
        self.prepared_count += 1;
        self.last_prepared_track = track.track_id;
        return true;
    }

    fn commitGapless(ctx: *anyopaque, track: *const audio.QueueTrack) bool {
        const self: *MockPipeline = @ptrCast(@alignCast(ctx));
        self.gapless_commits += 1;
        self.last_opened_track = track.track_id;
        return true;
    }

    fn renderFrames(ctx: *anyopaque, max_frames: u32) audio.RenderOutcome {
        const self: *MockPipeline = @ptrCast(@alignCast(ctx));
        if (self.inject_codec_error) return .{ .codec_error = true };
        if (self.inject_underrun) return .{ .underrun = true };
        return .{ .frames_produced = max_frames };
    }

    fn seekMs(_: *anyopaque, _: u32) bool {
        return true;
    }

    fn applyDsp(ctx: *anyopaque, cfg: *const audio.DspConfig) void {
        const self: *MockPipeline = @ptrCast(@alignCast(ctx));
        self.dsp_updates += 1;
        self.last_dsp = cfg.*;
    }

    fn iface(self: *MockPipeline) audio.AudioPipeline {
        return .{
            .ptr = @ptrCast(self),
            .openTrack = openTrack,
            .prepareNext = prepareNext,
            .commitGapless = commitGapless,
            .renderFrames = renderFrames,
            .seekMs = seekMs,
            .applyDsp = applyDsp,
        };
    }
};

const TestRig = struct {
    wires: [2][8 * proto.Env.max_frame]u8 = undefined,
    loop: rpc.Loopback = undefined,
    client_rx: [proto.Env.max_frame]u8 = undefined,
    client_tx: [proto.Env.max_frame]u8 = undefined,
    server_rx: [proto.Env.max_frame]u8 = undefined,
    server_tx: [proto.Env.max_frame]u8 = undefined,
    shared: audio.SharedSnapshot = .{},
    pipeline: MockPipeline = .{},
    daemon: audio.AudioDaemon = undefined,
    client: audio.AudioClient = undefined,
    now_ms: u64 = 0,

    fn init(self: *TestRig) !void {
        self.* = .{};
        self.loop = rpc.Loopback.init(&self.wires[0], &self.wires[1]);
        self.daemon = audio.AudioDaemon.init(
            self.pipeline.iface(),
            audio.AmpHardware.noop(),
            .{},
            &self.shared,
        );
        self.daemon.attachRpc(self.loop.b(), &self.server_rx);
        self.client = audio.AudioClient.init(self.loop.a(), &self.client_rx, &self.client_tx, &self.shared);

        try self.client.greet();
        self.pump(0);
        try std.testing.expect(self.client.isReady());
    }

    fn pump(self: *TestRig, render_frames: u32) void {
        self.now_ms += 10;
        self.daemon.tick(self.now_ms, &self.server_tx, render_frames);
        _ = self.client.poll() catch {};
    }

    fn settleRouting(self: *TestRig) void {
        var i: usize = 0;
        while (i < 12) : (i += 1) {
            self.pump(0);
        }
    }
};

test "end-to-end audiobook auto-bookmark save on pause and smart-rewind resume" {
    var rig: TestRig = undefined;
    try rig.init();

    const book_track = [_]proto.QueueTrackWire{
        .{
            .track_id = 900,
            .book_id = 777,
            .duration_ms = 600_000,
            .sample_rate_hz = 48_000,
            .bit_depth = 16,
            .codec = .opus,
            .chapter_index = 4,
        },
    };
    _ = try rig.client.setQueue(&book_track, 0, .off, proto.QueueFlags.autoplay, 0);
    rig.settleRouting();

    // Seek to 120 seconds, then pause -> daemon auto-saves audiobook bookmark
    _ = try rig.client.seekMs(120_000);
    rig.pump(0);
    _ = try rig.client.pause();
    rig.pump(0);

    // Verify RPC restore_bookmark returns smart-rewound (120_000 - 2_000 = 118_000 ms)
    _ = try rig.client.restoreBookmark(777);
    rig.pump(0);
    try std.testing.expectEqual(@as(u32, 118_000), rig.client.last_bookmark.?.position_ms);

    // Reload queue with resume_bookmark flag -> automatically opens at 118_000 ms
    _ = try rig.client.setQueue(
        &book_track,
        0,
        .off,
        proto.QueueFlags.autoplay | proto.QueueFlags.resume_bookmark,
        0,
    );
    rig.pump(0);
    try std.testing.expectEqual(@as(u32, 118_000), rig.pipeline.last_open_start_ms);
    try std.testing.expectEqual(@as(u32, 118_000), rig.client.status().position_ms);
}

test "end-to-end RPC routing, SE/PD/thermal desktop lockouts, and DSP controls" {
    var rig: TestRig = undefined;
    try rig.init();

    // DSP: 0.5 dB volume, 10-band EQ, crossfeed, loudness norm
    _ = try rig.client.setVolumeHalfDb(-33);
    rig.pump(0);
    try std.testing.expectEqual(@as(i16, -33), rig.client.status().volume_half_db);

    const eq_bands = [10]i8{ 4, 2, 0, -2, -2, 0, 2, 4, 3, 1 };
    _ = try rig.client.setEq(true, .custom, eq_bands);
    rig.pump(0);
    try std.testing.expectEqual(proto.EqPreset.custom, rig.client.status().eq_preset);
    try std.testing.expectEqualSlices(i8, &eq_bands, &rig.client.status().eq_bands_db);

    _ = try rig.client.setCrossfeed(true, .meier);
    _ = try rig.client.setLoudnessNorm(.ebu_r128, -20);
    rig.pump(0);
    try std.testing.expect(rig.client.status().crossfeed_enabled);
    try std.testing.expect(rig.client.status().loudness_norm_enabled);

    // Desktop mode refused on 3.5mm SE with AppError.se_hv_lockout
    _ = try rig.client.setAmpMode(.desktop);
    rig.pump(0);
    try std.testing.expectEqual(proto.AppError.se_hv_lockout, rig.client.last_error.?);

    // Switch to 4.4mm BAL -> desktop refused without PD
    _ = try rig.client.setOutputRoute(.bal_4_4mm);
    rig.settleRouting();
    try std.testing.expectEqual(proto.OutputRoute.bal_4_4mm, rig.client.status().route);

    _ = try rig.client.setAmpMode(.desktop);
    rig.pump(0);
    try std.testing.expectEqual(proto.AppError.pd_lockout, rig.client.last_error.?);

    // Enable PD -> desktop +/-12V succeeds
    rig.daemon.updateSafety(.{ .pd_desktop_capable = true, .thermal_tier = .normal }, rig.now_ms);
    _ = try rig.client.setAmpMode(.desktop);
    rig.settleRouting();
    try std.testing.expectEqual(proto.AmpMode.desktop, rig.client.status().amp_mode);
    try std.testing.expectEqual(proto.AmpRailLevel.desktop_12v, rig.daemon.routing.active_rail);

    // Thermal trip -> automatic safe foldback + FaultEventWire pushed to cpu0
    rig.daemon.updateSafety(.{ .pd_desktop_capable = true, .thermal_tier = .hot_disable_desktop_amp, .temp_deci_c = 640 }, rig.now_ms);
    rig.settleRouting();
    try std.testing.expectEqual(proto.AmpMode.portable, rig.client.status().amp_mode);
    try std.testing.expectEqual(proto.DesktopLockout.thermal_limit, rig.client.last_fault.?.desktop_lockout);
}

test "underrun storm telemetry transitions to buffering and emits fault event" {
    var rig: TestRig = undefined;
    try rig.init();

    const track = [_]proto.QueueTrackWire{
        .{ .track_id = 55, .duration_ms = 60_000, .sample_rate_hz = 48_000, .codec = .flac },
    };
    _ = try rig.client.setQueue(&track, 0, .off, proto.QueueFlags.autoplay, 0);
    rig.settleRouting();

    rig.pipeline.inject_underrun = true;
    for (0..audio.daemon.underrun_storm_threshold) |_| {
        rig.pump(512);
    }
    try std.testing.expectEqual(proto.PlaybackState.buffering, rig.client.status().state);
    try std.testing.expectEqual(@as(u32, audio.daemon.underrun_storm_threshold), rig.client.status().underrun_count);
    try std.testing.expect((rig.client.last_fault.?.fault_bits & proto.FaultBits.underrun_storm) != 0);
}

test "bindAudioBackend adapts AudioClient to an external fw_os-shaped AudioBackend" {
    // Structural mirror of `fw_os.AudioService` defined as an independent type
    // to prove cross-package binding works at comptime.
    const ExternalState = enum(u8) { stopped, playing, paused, buffering, faulted };
    const ExternalRoute = enum(u8) { se_3_5mm, bal_4_4mm, bluetooth, usb_dac };
    const ExternalAmp = enum(u8) { portable, desktop };
    const ExternalLockout = enum(u8) { none, se_headphone_connected, no_pd_power, thermal_limit };
    const ExternalEq = enum(u8) { flat, bass_boost, vocal, classical, jazz, rock, custom };
    const ExternalRepeat = enum(u8) { off, one, all };

    const ExternalStatus = struct {
        state: ExternalState = .stopped,
        volume_half_db: i16 = -40,
        muted: bool = false,
        route: ExternalRoute = .se_3_5mm,
        amp_mode: ExternalAmp = .portable,
        desktop_lockout_reason: ExternalLockout = .none,
        eq_preset: ExternalEq = .flat,
        eq_bands_db: [10]i8 = @splat(0),
        crossfeed_enabled: bool = false,
        loudness_norm_enabled: bool = false,
        gapless_ready: bool = false,
        shuffle: bool = false,
        repeat: ExternalRepeat = .off,
        position_ms: u32 = 0,
        duration_ms: u32 = 0,
        sample_rate_hz: u32 = 44_100,
        bit_depth: u8 = 16,
        codec_buf: [16]u8 = @splat(0),
        codec_len: u8 = 0,
        title_buf: [64]u8 = @splat(0),
        title_len: u8 = 0,
        artist_buf: [48]u8 = @splat(0),
        artist_len: u8 = 0,
        queue_index: u16 = 0,
        queue_len: u16 = 0,
        underrun_count: u32 = 0,
    };

    const ExternalBackend = struct {
        ptr: *anyopaque,
        play: ?*const fn (*anyopaque) void = null,
        pause: ?*const fn (*anyopaque) void = null,
        stop: ?*const fn (*anyopaque) void = null,
        seekMs: ?*const fn (*anyopaque, u32) void = null,
        next: ?*const fn (*anyopaque) void = null,
        prev: ?*const fn (*anyopaque) void = null,
        setVolumeHalfDb: ?*const fn (*anyopaque, i16) void = null,
        setMuted: ?*const fn (*anyopaque, bool) void = null,
        setOutputRoute: ?*const fn (*anyopaque, ExternalRoute) void = null,
        setAmpMode: ?*const fn (*anyopaque, ExternalAmp) void = null,
        setEq: ?*const fn (*anyopaque, ExternalEq, [10]i8) void = null,
        setCrossfeed: ?*const fn (*anyopaque, bool) void = null,
        setLoudnessNorm: ?*const fn (*anyopaque, bool) void = null,
        setShuffle: ?*const fn (*anyopaque, bool) void = null,
        setRepeat: ?*const fn (*anyopaque, ExternalRepeat) void = null,
        pollStatus: ?*const fn (*anyopaque, *ExternalStatus) bool = null,
    };

    var rig: TestRig = undefined;
    try rig.init();

    const tracks = [_]proto.QueueTrackWire{
        .{ .track_id = 1, .duration_ms = 60_000, .sample_rate_hz = 96_000, .bit_depth = 24, .codec = .flac },
    };
    _ = try rig.client.setQueue(&tracks, 0, .off, 0, 0);
    rig.pump(0);

    const backend = rig.client.bindAudioBackend(ExternalBackend);
    backend.play.?(backend.ptr);
    backend.setVolumeHalfDb.?(backend.ptr, -18);
    backend.setCrossfeed.?(backend.ptr, true);
    backend.setRepeat.?(backend.ptr, .all);
    rig.settleRouting();

    var ext_status: ExternalStatus = .{};
    try std.testing.expect(backend.pollStatus.?(backend.ptr, &ext_status));
    try std.testing.expectEqual(ExternalState.playing, ext_status.state);
    try std.testing.expectEqual(@as(i16, -18), ext_status.volume_half_db);
    try std.testing.expect(ext_status.crossfeed_enabled);
    try std.testing.expectEqual(ExternalRepeat.all, ext_status.repeat);
    try std.testing.expectEqual(@as(u32, 96_000), ext_status.sample_rate_hz);
}

test "CUE span gapless transition advances cleanly at cue_end_ms" {
    var rig: TestRig = undefined;
    try rig.init();

    const cue_tracks = [_]proto.QueueTrackWire{
        .{
            .track_id = 301,
            .duration_ms = 20_000,
            .cue_start_ms = 10_000,
            .cue_end_ms = 10_100,
            .sample_rate_hz = 48_000,
            .bit_depth = 24,
            .codec = .flac,
        },
        .{
            .track_id = 302,
            .duration_ms = 20_000,
            .cue_start_ms = 10_100,
            .cue_end_ms = 10_200,
            .sample_rate_hz = 48_000,
            .bit_depth = 24,
            .codec = .flac,
        },
    };
    _ = try rig.client.setQueue(&cue_tracks, 0, .off, proto.QueueFlags.autoplay, 0);
    rig.settleRouting();

    try std.testing.expectEqual(@as(u32, 10_000), rig.pipeline.last_open_start_ms);
    try std.testing.expectEqual(@as(u32, 0), rig.client.status().position_ms);
    try std.testing.expectEqual(@as(u32, 100), rig.client.status().duration_ms);

    // Render 4800 frames (100 ms @ 48 kHz) -> hits cue_end_ms=10_100 -> gapless to track 302
    rig.pump(4_800);
    try std.testing.expectEqual(@as(u32, 1), rig.daemon.gapless_transitions);
    try std.testing.expectEqual(@as(u16, 1), rig.client.status().queue_index);
    try std.testing.expectEqual(@as(u32, 10_100), rig.daemon.position_ms);
    try std.testing.expectEqual(@as(u32, 0), rig.client.status().position_ms);
}

test "RPC validation refusals: version mismatch, bad args, empty queue, missing bookmark" {
    var rig: TestRig = undefined;
    try rig.init();

    // Empty queue play refusal
    _ = try rig.client.play();
    rig.pump(0);
    try std.testing.expectEqual(proto.AppError.empty_queue, rig.client.last_error.?);

    // Missing audiobook bookmark refusal
    _ = try rig.client.restoreBookmark(9999);
    rig.pump(0);
    try std.testing.expectEqual(proto.AppError.bookmark_not_found, rig.client.last_error.?);

    // Out-of-range EQ band (+25 half-dB > +24 max) refused
    var bad_bands: [10]i8 = @splat(0);
    bad_bands[4] = 25;
    _ = try rig.client.setEq(true, .custom, bad_bands);
    rig.pump(0);
    try std.testing.expectEqual(proto.AppError.invalid_arg, rig.client.last_error.?);

    // Protocol version mismatch refused cleanly
    _ = try rig.client.rpc_client.call(
        proto.EmptyArgs,
        proto.Method.get_state,
        .{ .proto_version = proto.protocol_version + 1 },
        1,
        &rig.client_tx,
    );
    rig.pump(0);
    try std.testing.expectEqual(proto.AppError.version_mismatch, rig.client.last_error.?);

    // Queue append batching builds multi-batch queue cleanly
    const batch1 = [_]proto.QueueTrackWire{.{ .track_id = 1, .duration_ms = 5_000 }};
    const batch2 = [_]proto.QueueTrackWire{.{ .track_id = 2, .duration_ms = 5_000 }};
    _ = try rig.client.setQueue(&batch1, 0, .off, proto.QueueFlags.replace, 0);
    rig.pump(0);
    _ = try rig.client.setQueue(&batch2, 0, .off, proto.QueueFlags.append, 0);
    rig.pump(0);
    try std.testing.expectEqual(@as(u16, 2), rig.client.status().queue_len);
    try std.testing.expect(rig.client.status().gapless_ready);
}

test "RPC prev restart-vs-move and codec error telemetry" {
    var rig: TestRig = undefined;
    try rig.init();

    const tracks = [_]proto.QueueTrackWire{
        .{ .track_id = 10, .duration_ms = 60_000, .sample_rate_hz = 48_000, .codec = .flac },
        .{ .track_id = 11, .duration_ms = 60_000, .sample_rate_hz = 48_000, .codec = .flac },
    };
    _ = try rig.client.setQueue(&tracks, 1, .off, proto.QueueFlags.autoplay, 0);
    rig.settleRouting();

    // Seek to 10 s, non-forced prev restarts track 11 to 0 ms
    _ = try rig.client.seekMs(10_000);
    rig.pump(0);
    _ = try rig.client.prev(false);
    rig.pump(0);
    try std.testing.expectEqual(@as(u16, 1), rig.client.status().queue_index);
    try std.testing.expectEqual(@as(u32, 0), rig.client.status().position_ms);

    // Forced prev jumps to track 10
    _ = try rig.client.prev(true);
    rig.pump(0);
    try std.testing.expectEqual(@as(u16, 0), rig.client.status().queue_index);

    // Codec error latches FaultBits.codec_error and transitions to .faulted
    rig.pipeline.inject_codec_error = true;
    rig.pump(512);
    try std.testing.expectEqual(proto.PlaybackState.faulted, rig.client.status().state);
    try std.testing.expect((rig.client.last_fault.?.fault_bits & proto.FaultBits.codec_error) != 0);
}

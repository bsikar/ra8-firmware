//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Ergonomic zero-allocation `fw_rpc` client wrapper (`AudioClient`) running on
//! `cpu0` (`fw_os` UI, DAP app, and persistent mini-player) talking to the
//! always-running `cpu1` `AudioDaemon`.
//!
//! Implements the `fw_os.AudioService.AudioBackend` contract directly via
//! `asBackend()` and zero-overhead comptime `bindAudioBackend(fw_os.AudioBackend)`.

const std = @import("std");
const rpc = @import("fw_rpc");
const protocol = @import("protocol.zig");
const queue_mod = @import("queue.zig");
const snapshot_mod = @import("snapshot.zig");

/// Maximum concurrent in-flight RPC calls from `cpu0` to `cpu1`.
pub const max_inflight_calls: usize = 8;

/// Underlying `fw_rpc.Client` specialization for `AudioClient`.
pub const RpcClient = rpc.Client(max_inflight_calls, protocol.max_rpc_body);

/// Structural mirror of `fw_os.AudioService.AudioBackend` vtable.
pub const AudioBackend = struct {
    ptr: *anyopaque,
    play: ?*const fn (*anyopaque) void = null,
    pause: ?*const fn (*anyopaque) void = null,
    stop: ?*const fn (*anyopaque) void = null,
    seekMs: ?*const fn (*anyopaque, u32) void = null,
    next: ?*const fn (*anyopaque) void = null,
    prev: ?*const fn (*anyopaque) void = null,
    setVolumeHalfDb: ?*const fn (*anyopaque, i16) void = null,
    setMuted: ?*const fn (*anyopaque, bool) void = null,
    setOutputRoute: ?*const fn (*anyopaque, protocol.OutputRoute) void = null,
    setAmpMode: ?*const fn (*anyopaque, protocol.AmpMode) void = null,
    setEq: ?*const fn (*anyopaque, protocol.EqPreset, [10]i8) void = null,
    setCrossfeed: ?*const fn (*anyopaque, bool) void = null,
    setLoudnessNorm: ?*const fn (*anyopaque, bool) void = null,
    setShuffle: ?*const fn (*anyopaque, bool) void = null,
    setRepeat: ?*const fn (*anyopaque, protocol.RepeatMode) void = null,
    pollStatus: ?*const fn (*anyopaque, *snapshot_mod.AudioStatus) bool = null,
};

/// Waiter tags distinguishing response payload decoders in `AudioClient.poll`.
const WaiterKind = enum(usize) {
    state = 1,
    bookmark = 2,
};

/// Ergonomic `cpu0` audio client communicating with `cpu1` via `fw_rpc` and an
/// optional lock-free `SharedSnapshot` slot for instant mini-player updates.
pub const AudioClient = struct {
    rpc_client: RpcClient,
    tx_buf: []u8,
    shared_snapshot: ?*const snapshot_mod.SharedSnapshot = null,

    cached_status: snapshot_mod.AudioStatus = .{},
    cached_telemetry: snapshot_mod.TelemetrySnapshot = .{},
    has_status: bool = false,
    last_snapshot_count: u32 = 0,

    last_error: ?protocol.AppError = null,
    last_rpc_code: ?rpc.Code = null,
    last_fault: ?protocol.FaultEventWire = null,
    last_bookmark: ?protocol.BookmarkReply = null,
    peer_compatible: bool = false,

    /// Initializes the client. `rx_buf` and `tx_buf` must be at least
    /// `protocol.Env.max_frame` bytes and outlive the client.
    pub fn init(
        wire: rpc.Transport,
        rx_buf: []u8,
        tx_buf: []u8,
        shared_snapshot: ?*const snapshot_mod.SharedSnapshot,
    ) AudioClient {
        const caps = protocol.Caps.pack(protocol.protocol_version, protocol.Caps.default_features);
        std.debug.assert(rx_buf.len >= protocol.Env.max_frame);
        return .{
            .rpc_client = RpcClient.init(wire, rx_buf, caps) catch unreachable,
            .tx_buf = tx_buf,
            .shared_snapshot = shared_snapshot,
        };
    }

    pub fn greet(self: *AudioClient) rpc.Error!void {
        try self.rpc_client.greet(self.tx_buf);
    }

    pub fn isReady(self: *const AudioClient) bool {
        return self.rpc_client.peer_caps != null and self.peer_compatible;
    }

    /// Pumps incoming `fw_rpc` responses and asynchronous daemon events.
    /// Returns the number of frames processed.
    pub fn poll(self: *AudioClient) rpc.Error!usize {
        var handled: usize = 0;
        while (try self.rpc_client.poll(self.tx_buf)) |incoming| {
            handled += 1;
            switch (incoming) {
                .ready => |caps| {
                    self.peer_compatible = protocol.Caps.isCompatible(caps);
                    if (!self.peer_compatible) {
                        self.last_error = .version_mismatch;
                    }
                },
                .response => |resp| self.handleResponse(resp.waiter, resp.result),
                .event => |ev| self.handleEvent(ev),
            }
        }
        return handled;
    }

    fn handleResponse(self: *AudioClient, waiter: usize, result: protocol.Env.Result) void {
        switch (result) {
            .ok => |bytes| {
                self.last_error = null;
                self.last_rpc_code = null;
                if (waiter == @backingInt(WaiterKind.bookmark)) {
                    if (protocol.decodeMessage(protocol.BookmarkReply, bytes)) |bm| {
                        self.last_bookmark = bm;
                    } else |_| {}
                    return;
                }
                if (protocol.decodeMessage(protocol.StateWire, bytes)) |wire| {
                    self.applyStateWire(wire);
                } else |_| {}
            },
            .err => |code| {
                self.last_rpc_code = code;
                self.last_error = protocol.AppError.fromRpcCode(code);
            },
        }
    }

    fn handleEvent(self: *AudioClient, ev: protocol.Env.Event) void {
        switch (ev.topic) {
            protocol.Topic.state_event => {
                if (protocol.decodeMessage(protocol.StateWire, ev.payload)) |wire| {
                    self.applyStateWire(wire);
                } else |_| {}
            },
            protocol.Topic.fault_event => {
                if (protocol.decodeMessage(protocol.FaultEventWire, ev.payload)) |fault| {
                    self.last_fault = fault;
                    self.cached_status.desktop_lockout_reason = fault.desktop_lockout;
                    self.cached_status.underrun_count = fault.underrun_count;
                    self.cached_telemetry.active_faults = fault.fault_bits;
                    self.cached_telemetry.fault_count = fault.fault_count;
                    self.cached_telemetry.thermal_tier = fault.thermal_tier;
                    self.cached_telemetry.active_rail = fault.active_rail;
                } else |_| {}
            },
            else => {},
        }
    }

    fn applyStateWire(self: *AudioClient, wire: protocol.StateWire) void {
        self.cached_status = snapshot_mod.AudioStatus.fromStateWire(wire);
        self.cached_telemetry.active_rail = wire.active_rail;
        self.cached_telemetry.active_faults = wire.fault_bits;
        self.cached_telemetry.underrun_count = wire.underrun_count;
        self.cached_telemetry.gapless_transitions = wire.gapless_transitions;
        self.cached_telemetry.transition_active = (wire.flags & protocol.StateFlags.transition_active) != 0;
        self.cached_telemetry.track_id = wire.track_id;
        self.has_status = true;
    }

    pub fn play(self: *AudioClient) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.PlayArgs,
            protocol.Method.play,
            .{},
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn playTrackIndex(self: *AudioClient, order_index: u16) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.PlayArgs,
            protocol.Method.play,
            .{ .track_index_plus_one = order_index +| 1 },
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn pause(self: *AudioClient) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.EmptyArgs,
            protocol.Method.pause,
            .{},
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn stop(self: *AudioClient) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.EmptyArgs,
            protocol.Method.stop,
            .{},
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn seekMs(self: *AudioClient, position_ms: u32) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.SeekArgs,
            protocol.Method.seek,
            .{ .position_ms = position_ms },
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn next(self: *AudioClient) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.EmptyArgs,
            protocol.Method.next,
            .{},
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn prev(self: *AudioClient, force_previous: bool) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.PrevArgs,
            protocol.Method.prev,
            .{ .force_previous = if (force_previous) 1 else 0 },
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn setQueue(
        self: *AudioClient,
        tracks: []const protocol.QueueTrackWire,
        start_index: u16,
        repeat: protocol.RepeatMode,
        flags: u8,
        shuffle_seed: u32,
    ) rpc.Error!u32 {
        if (tracks.len > protocol.max_wire_batch_tracks) return error.Oversize;
        var blob: [protocol.max_tracks_blob_len]u8 = undefined;
        for (tracks, 0..) |track, i| {
            track.pack(blob[i * protocol.wire_track_entry_bytes ..][0..protocol.wire_track_entry_bytes]);
        }
        return self.rpc_client.call(
            protocol.SetQueueArgs,
            protocol.Method.set_queue,
            .{
                .flags = flags,
                .repeat = repeat,
                .start_index = start_index,
                .shuffle_seed = shuffle_seed,
                .tracks_blob = blob[0 .. tracks.len * protocol.wire_track_entry_bytes],
            },
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn setVolumeHalfDb(self: *AudioClient, volume_half_db: i16) rpc.Error!u32 {
        const clamped = std.math.clamp(volume_half_db, protocol.min_volume_half_db, protocol.max_volume_half_db);
        return self.rpc_client.call(
            protocol.SetVolumeDbArgs,
            protocol.Method.set_volume_db,
            .{ .volume_half_db = clamped, .mute_action = 2 },
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn setMuted(self: *AudioClient, muted: bool) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.SetVolumeDbArgs,
            protocol.Method.set_volume_db,
            .{
                .volume_half_db = self.cached_status.volume_half_db,
                .mute_action = if (muted) 1 else 0,
            },
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn setOutputRoute(self: *AudioClient, route: protocol.OutputRoute) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.SetOutputRouteArgs,
            protocol.Method.set_output_route,
            .{ .route = route },
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn setAmpMode(self: *AudioClient, mode: protocol.AmpMode) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.SetAmpModeArgs,
            protocol.Method.set_amp_mode,
            .{ .mode = mode },
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn setEq(self: *AudioClient, enabled: bool, preset: protocol.EqPreset, bands_half_db: [10]i8) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.SetEqArgs,
            protocol.Method.set_eq,
            protocol.SetEqArgs.fromBands(enabled, preset, bands_half_db),
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn setCrossfeed(self: *AudioClient, enabled: bool, preset: protocol.CrossfeedPreset) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.SetCrossfeedArgs,
            protocol.Method.set_crossfeed,
            .{ .enabled = if (enabled) 1 else 0, .preset = preset },
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn setLoudnessNorm(self: *AudioClient, mode: protocol.LoudnessNormMode, preamp_tenth_db: i16) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.SetLoudnessNormArgs,
            protocol.Method.set_loudness_norm,
            .{ .mode = mode, .preamp_tenth_db = preamp_tenth_db },
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn setShuffle(self: *AudioClient, enabled: bool, seed: u32) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.SetPlaybackModesArgs,
            protocol.Method.set_playback_modes,
            .{
                .shuffle_action = if (enabled) 1 else 0,
                .apply_repeat = 0,
                .shuffle_seed = seed,
            },
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn setRepeat(self: *AudioClient, repeat: protocol.RepeatMode) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.SetPlaybackModesArgs,
            protocol.Method.set_playback_modes,
            .{
                .shuffle_action = 2,
                .repeat = repeat,
                .apply_repeat = 1,
            },
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn getState(self: *AudioClient) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.EmptyArgs,
            protocol.Method.get_state,
            .{},
            @backingInt(WaiterKind.state),
            self.tx_buf,
        );
    }

    pub fn saveBookmark(
        self: *AudioClient,
        book_id: u32,
        position_ms: u32,
        chapter_index: u16,
        speed_x100: u16,
    ) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.SaveBookmarkArgs,
            protocol.Method.save_bookmark,
            .{
                .book_id = book_id,
                .position_ms = position_ms,
                .chapter_index = chapter_index,
                .speed_x100 = speed_x100,
            },
            @backingInt(WaiterKind.bookmark),
            self.tx_buf,
        );
    }

    pub fn restoreBookmark(self: *AudioClient, book_id: u32) rpc.Error!u32 {
        return self.rpc_client.call(
            protocol.RestoreBookmarkArgs,
            protocol.Method.restore_bookmark,
            .{ .book_id = book_id },
            @backingInt(WaiterKind.bookmark),
            self.tx_buf,
        );
    }

    /// Reads the freshest available `AudioStatus` for the `fw_os` mini-player.
    /// Prefers the lock-free `SharedSnapshot` if newer, while also draining RPC.
    pub fn pollStatus(self: *AudioClient, out: *snapshot_mod.AudioStatus) bool {
        _ = self.poll() catch {};
        if (self.shared_snapshot) |slot| {
            const pub_count = slot.publishCount();
            if (pub_count != self.last_snapshot_count) {
                var snap_status: snapshot_mod.AudioStatus = undefined;
                var snap_tel: snapshot_mod.TelemetrySnapshot = undefined;
                if (slot.read(&snap_status, &snap_tel)) {
                    self.cached_status = snap_status;
                    self.cached_telemetry = snap_tel;
                    self.last_snapshot_count = pub_count;
                    self.has_status = true;
                }
            }
        }
        if (!self.has_status) return false;
        out.* = self.cached_status;
        return true;
    }

    pub fn status(self: *const AudioClient) snapshot_mod.AudioStatus {
        return self.cached_status;
    }

    pub fn telemetry(self: *const AudioClient) snapshot_mod.TelemetrySnapshot {
        return self.cached_telemetry;
    }

    /// Returns a local `AudioBackend` vtable wired to this client.
    pub fn asBackend(self: *AudioClient) AudioBackend {
        return self.bindAudioBackend(AudioBackend);
    }

    /// Comptime zero-overhead adapter binding `AudioClient` to `fw_os.AudioBackend`
    /// (or any structurally compatible backend vtable type across package boundaries).
    pub fn bindAudioBackend(self: *AudioClient, comptime TargetBackend: type) TargetBackend {
        const RouteT = ExtractArg1(TargetBackend, "setOutputRoute");
        const AmpT = ExtractArg1(TargetBackend, "setAmpMode");
        const EqPresetT = ExtractArg1(TargetBackend, "setEq");
        const RepeatT = ExtractArg1(TargetBackend, "setRepeat");
        const StatusPtrT = ExtractArg1(TargetBackend, "pollStatus");
        const StatusT = @typeInfo(StatusPtrT).pointer.child;

        const Bridge = struct {
            fn onPlay(ctx: *anyopaque) void {
                const c: *AudioClient = @ptrCast(@alignCast(ctx));
                _ = c.play() catch {};
            }
            fn onPause(ctx: *anyopaque) void {
                const c: *AudioClient = @ptrCast(@alignCast(ctx));
                _ = c.pause() catch {};
            }
            fn onStop(ctx: *anyopaque) void {
                const c: *AudioClient = @ptrCast(@alignCast(ctx));
                _ = c.stop() catch {};
            }
            fn onSeek(ctx: *anyopaque, pos_ms: u32) void {
                const c: *AudioClient = @ptrCast(@alignCast(ctx));
                _ = c.seekMs(pos_ms) catch {};
            }
            fn onNext(ctx: *anyopaque) void {
                const c: *AudioClient = @ptrCast(@alignCast(ctx));
                _ = c.next() catch {};
            }
            fn onPrev(ctx: *anyopaque) void {
                const c: *AudioClient = @ptrCast(@alignCast(ctx));
                _ = c.prev(false) catch {};
            }
            fn onVolume(ctx: *anyopaque, half_db: i16) void {
                const c: *AudioClient = @ptrCast(@alignCast(ctx));
                _ = c.setVolumeHalfDb(half_db) catch {};
            }
            fn onMuted(ctx: *anyopaque, muted: bool) void {
                const c: *AudioClient = @ptrCast(@alignCast(ctx));
                _ = c.setMuted(muted) catch {};
            }
            fn onRoute(ctx: *anyopaque, route: RouteT) void {
                const c: *AudioClient = @ptrCast(@alignCast(ctx));
                _ = c.setOutputRoute(@fromBackingInt(@intCast(@backingInt(route)))) catch {};
            }
            fn onAmp(ctx: *anyopaque, mode: AmpT) void {
                const c: *AudioClient = @ptrCast(@alignCast(ctx));
                _ = c.setAmpMode(@fromBackingInt(@intCast(@backingInt(mode)))) catch {};
            }
            fn onEq(ctx: *anyopaque, preset: EqPresetT, bands: [10]i8) void {
                const c: *AudioClient = @ptrCast(@alignCast(ctx));
                const local_preset: protocol.EqPreset = @fromBackingInt(@intCast(@backingInt(preset)));
                _ = c.setEq(local_preset != .flat or hasNonZeroBand(bands), local_preset, bands) catch {};
            }
            fn onCrossfeed(ctx: *anyopaque, enabled: bool) void {
                const c: *AudioClient = @ptrCast(@alignCast(ctx));
                _ = c.setCrossfeed(enabled, if (enabled) .meier else .off) catch {};
            }
            fn onLoudness(ctx: *anyopaque, enabled: bool) void {
                const c: *AudioClient = @ptrCast(@alignCast(ctx));
                _ = c.setLoudnessNorm(if (enabled) .track else .off, 0) catch {};
            }
            fn onShuffle(ctx: *anyopaque, enabled: bool) void {
                const c: *AudioClient = @ptrCast(@alignCast(ctx));
                _ = c.setShuffle(enabled, 0) catch {};
            }
            fn onRepeat(ctx: *anyopaque, repeat: RepeatT) void {
                const c: *AudioClient = @ptrCast(@alignCast(ctx));
                _ = c.setRepeat(@fromBackingInt(@intCast(@backingInt(repeat)))) catch {};
            }
            fn onPollStatus(ctx: *anyopaque, out: StatusPtrT) bool {
                const c: *AudioClient = @ptrCast(@alignCast(ctx));
                var local: snapshot_mod.AudioStatus = undefined;
                if (!c.pollStatus(&local)) return false;
                copyStatus(StatusT, out, &local);
                return true;
            }
        };

        return .{
            .ptr = @ptrCast(self),
            .play = Bridge.onPlay,
            .pause = Bridge.onPause,
            .stop = Bridge.onStop,
            .seekMs = Bridge.onSeek,
            .next = Bridge.onNext,
            .prev = Bridge.onPrev,
            .setVolumeHalfDb = Bridge.onVolume,
            .setMuted = Bridge.onMuted,
            .setOutputRoute = Bridge.onRoute,
            .setAmpMode = Bridge.onAmp,
            .setEq = Bridge.onEq,
            .setCrossfeed = Bridge.onCrossfeed,
            .setLoudnessNorm = Bridge.onLoudness,
            .setShuffle = Bridge.onShuffle,
            .setRepeat = Bridge.onRepeat,
            .pollStatus = Bridge.onPollStatus,
        };
    }
};

fn ExtractArg1(comptime BackendT: type, comptime field_name: []const u8) type {
    const opt_fn_ptr = @FieldType(BackendT, field_name);
    const fn_ptr = @typeInfo(opt_fn_ptr).optional.child;
    const fn_info = @typeInfo(@typeInfo(fn_ptr).pointer.child).@"fn";
    return fn_info.param_types[1].?;
}

fn hasNonZeroBand(bands: [10]i8) bool {
    for (bands) |b| {
        if (b != 0) return true;
    }
    return false;
}

fn copyStatus(comptime DstT: type, dst: *DstT, src: *const snapshot_mod.AudioStatus) void {
    if (DstT == snapshot_mod.AudioStatus) {
        dst.* = src.*;
        return;
    }
    dst.state = @fromBackingInt(@intCast(@backingInt(src.state)));
    dst.volume_half_db = src.volume_half_db;
    dst.muted = src.muted;
    dst.route = @fromBackingInt(@intCast(@backingInt(src.route)));
    dst.amp_mode = @fromBackingInt(@intCast(@backingInt(src.amp_mode)));
    dst.desktop_lockout_reason = @fromBackingInt(@intCast(@backingInt(src.desktop_lockout_reason)));
    dst.eq_preset = @fromBackingInt(@intCast(@backingInt(src.eq_preset)));
    dst.eq_bands_db = src.eq_bands_db;
    dst.crossfeed_enabled = src.crossfeed_enabled;
    dst.loudness_norm_enabled = src.loudness_norm_enabled;
    dst.gapless_ready = src.gapless_ready;
    dst.shuffle = src.shuffle;
    dst.repeat = @fromBackingInt(@intCast(@backingInt(src.repeat)));
    dst.position_ms = src.position_ms;
    dst.duration_ms = src.duration_ms;
    dst.sample_rate_hz = src.sample_rate_hz;
    dst.bit_depth = src.bit_depth;
    dst.codec_buf = src.codec_buf;
    dst.codec_len = src.codec_len;
    dst.title_buf = src.title_buf;
    dst.title_len = src.title_len;
    dst.artist_buf = src.artist_buf;
    dst.artist_len = src.artist_len;
    dst.queue_index = src.queue_index;
    dst.queue_len = src.queue_len;
    dst.underrun_count = src.underrun_count;
}

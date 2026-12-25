//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! End-to-end host tests linking `cpu0` (`AudioClient`) and `cpu1` (`AudioDaemon`)
//! over `fw_rpc.Loopback` and lock-free `SharedSnapshot`: gapless transitions,
//! audiobook bookmark auto-save/resume, DSP controls, safe routing lockouts,
//! underrun fault telemetry, and `fw_os.AudioBackend` comptime binding.

const std = @import("std");
const rpc = @import("fw_rpc");
const audio = @import("fw_os_audio");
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
    // to prove zero-boilerplate cross-package binding works at comptime.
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

test "SharedSnapshot SeqLock rejects uninitialized and active-writer windows" {
    var slot: audio.SharedSnapshot = .{};
    var st: audio.AudioStatus = .{};
    var tel: audio.TelemetrySnapshot = .{};

    // Uninitialized slot returns false
    try std.testing.expect(!slot.read(&st, &tel));
    try std.testing.expectEqual(@as(u32, 0), slot.publishCount());

    // Published snapshot reads cleanly and increments monotonic publishCount
    var pub_status: audio.AudioStatus = .{ .state = .playing, .volume_half_db = -20 };
    pub_status.setTitle("Test Song");
    slot.publish(pub_status, .{ .gapless_transitions = 3 });
    try std.testing.expectEqual(@as(u32, 1), slot.publishCount());
    try std.testing.expect(slot.read(&st, &tel));
    try std.testing.expectEqualStrings("Test Song", st.title());
    try std.testing.expectEqual(@as(u32, 3), tel.gapless_transitions);

    // Odd sequence (simulated concurrent cpu1 writer in progress) never returns torn data
    slot.seq.store(3, .release);
    try std.testing.expect(!slot.read(&st, &tel));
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

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for Phase 4 modules (`clock_bank`, `codec_bridge`, `dc_watchdog`):
//! - Dual-oscillator `45.1584 MHz` vs `49.152 MHz` `XU_CLK_SEL` family switcher
//!   with mandatory soft-mute before switch and PLL lock timeout safety
//! - Zero-heap `fw_audio` FLAC, MP3, AAC-LC ADTS, and Ogg/Opus codec bridges
//!   feeding `AudioDecoder` & `DspAudioPipeline`
//! - DC-offset & rail-stuck emergency relay mute protector + DMA underrun
//!   recovery & storm escalation wired directly to `RouteController`

const std = @import("std");
const lossless = @import("fw_audio_lossless");
const vectors = @import("fw_audio_lossy_vectors");
const audio = @import("fw_os_audio");

const ClockAction = union(enum) {
    mute: bool,
    osc: audio.ClockFamily,
    rate: u32,
};

const MockClockHw = struct {
    muted: bool = false,
    mute_settled: bool = true,
    family: audio.ClockFamily = .family_48k,
    rate_hz: u32 = 48_000,
    div: u16 = 1024,
    locked: bool = true,
    violations: u32 = 0,
    log: [32]ClockAction = undefined,
    log_len: usize = 0,

    fn record(self: *MockClockHw, act: ClockAction) void {
        if (self.log_len < self.log.len) {
            self.log[self.log_len] = act;
            self.log_len += 1;
        }
    }

    fn setSoftMute(ctx: *anyopaque, muted: bool) bool {
        const self: *MockClockHw = @ptrCast(@alignCast(ctx));
        self.muted = muted;
        self.record(.{ .mute = muted });
        return true;
    }

    fn isMuteSettled(ctx: *anyopaque) bool {
        const self: *MockClockHw = @ptrCast(@alignCast(ctx));
        return self.muted and self.mute_settled;
    }

    fn selectOscillator(ctx: *anyopaque, fam: audio.ClockFamily) bool {
        const self: *MockClockHw = @ptrCast(@alignCast(ctx));
        // Hardware invariant: XU_CLK_SEL must NEVER switch while unmuted!
        if (!self.muted or !self.mute_settled) self.violations += 1;
        self.family = fam;
        self.record(.{ .osc = fam });
        return true;
    }

    fn configureRate(ctx: *anyopaque, rate_hz: u32, div: u16) bool {
        const self: *MockClockHw = @ptrCast(@alignCast(ctx));
        if (!self.muted or !self.mute_settled) self.violations += 1;
        self.rate_hz = rate_hz;
        self.div = div;
        self.record(.{ .rate = rate_hz });
        return true;
    }

    fn isClockLocked(ctx: *anyopaque) bool {
        const self: *MockClockHw = @ptrCast(@alignCast(ctx));
        return self.locked;
    }

    fn iface(self: *MockClockHw) audio.ClockHardware {
        return .{
            .ptr = @ptrCast(self),
            .setSoftMute = setSoftMute,
            .isMuteSettled = isMuteSettled,
            .selectOscillator = selectOscillator,
            .configureRate = configureRate,
            .isClockLocked = isClockLocked,
        };
    }
};

test "ClockBankController enforces soft-mute before 45.1584 / 49.152 MHz switch and PLL lock" {
    try std.testing.expectEqual(audio.ClockFamily.family_44k1, audio.ClockFamily.fromSampleRateHz(44_100).?);
    try std.testing.expectEqual(audio.ClockFamily.family_44k1, audio.ClockFamily.fromSampleRateHz(176_400).?);
    try std.testing.expectEqual(audio.ClockFamily.family_48k, audio.ClockFamily.fromSampleRateHz(96_000).?);
    try std.testing.expectEqual(audio.ClockFamily.family_48k, audio.ClockFamily.fromSampleRateHz(768_000).?);
    try std.testing.expect(audio.ClockFamily.fromSampleRateHz(12_345) == null);
    try std.testing.expectEqual(@as(u16, 1024), audio.ClockFamily.family_44k1.mclkDivider(44_100).?);
    try std.testing.expectEqual(@as(u16, 512), audio.ClockFamily.family_48k.mclkDivider(96_000).?);
    try std.testing.expect(!audio.ClockFamily.family_44k1.xuClkSelHigh());
    try std.testing.expect(audio.ClockFamily.family_48k.xuClkSelHigh());

    var hw: MockClockHw = .{};
    var ctrl = audio.ClockBankController.init(hw.iface(), .{}, 48_000);
    ctrl.setUserMute(false);
    try std.testing.expect(!hw.muted);

    // Same rate is a zero-glitch no-op
    try std.testing.expect(!(try ctrl.requestSampleRate(48_000, 10)));

    // Switch 48 kHz (49.152 MHz) -> 44.1 kHz (45.1584 MHz): must mute & settle first!
    hw.log_len = 0;
    hw.mute_settled = false;
    try std.testing.expect(try ctrl.requestSampleRate(44_100, 100));
    try std.testing.expect(hw.muted);

    // Even after mute_settle_ms, holds in .muting until isMuteSettled() is true!
    _ = ctrl.tick(120);
    try std.testing.expectEqual(audio.ClockSwitchPhase.muting, ctrl.phase);
    try std.testing.expectEqual(audio.ClockFamily.family_48k, hw.family);

    // Release settle gate -> switches oscillator & dividers while strictly muted
    hw.mute_settled = true;
    hw.locked = false;
    try std.testing.expect(ctrl.tick(125));
    try std.testing.expectEqual(audio.ClockSwitchPhase.switching_osc, ctrl.phase);
    try std.testing.expectEqual(audio.ClockFamily.family_44k1, hw.family);
    try std.testing.expectEqual(@as(u32, 44_100), hw.rate_hz);
    try std.testing.expectEqual(@as(u32, 0), hw.violations);

    // Osc settle -> waiting_lock -> stays muted until PLL locks
    try std.testing.expect(ctrl.tick(135));
    try std.testing.expectEqual(audio.ClockSwitchPhase.waiting_lock, ctrl.phase);
    try std.testing.expect(hw.muted);

    hw.locked = true;
    try std.testing.expect(ctrl.tick(140));
    try std.testing.expectEqual(audio.ClockSwitchPhase.unmuting, ctrl.phase);
    try std.testing.expect(!hw.muted);
    try std.testing.expect(ctrl.tick(145));
    try std.testing.expectEqual(audio.ClockSwitchPhase.idle, ctrl.phase);
    try std.testing.expectEqual(@as(u32, 1), ctrl.switches_completed);
    try std.testing.expectEqual(@as(u32, 1), ctrl.family_switches);
    try std.testing.expectEqual(@as(u32, 0), hw.violations);

    // Exact action order: mute(true) -> osc(44k1) -> rate(44100) -> mute(false)
    try std.testing.expectEqual(@as(usize, 4), hw.log_len);
    try std.testing.expectEqual(ClockAction{ .mute = true }, hw.log[0]);
    try std.testing.expectEqual(ClockAction{ .osc = .family_44k1 }, hw.log[1]);
    try std.testing.expectEqual(ClockAction{ .rate = 44_100 }, hw.log[2]);
    try std.testing.expectEqual(ClockAction{ .mute = false }, hw.log[3]);

    // PLL lock timeout latches fault and stays strictly muted!
    hw.locked = false;
    try std.testing.expect(try ctrl.requestSampleRate(96_000, 200));
    _ = ctrl.tick(215); // switching_osc
    _ = ctrl.tick(225); // waiting_lock
    try std.testing.expect(ctrl.tick(300)); // lock timeout
    try std.testing.expect(ctrl.hasFault());
    try std.testing.expect(hw.muted);
    try std.testing.expectEqual(@as(u32, 1), ctrl.lock_failures);
    try std.testing.expectError(error.ClockFault, ctrl.requestSampleRate(48_000, 310));
}

fn buildSyntheticConstantFlac(out: []u8, sample_l: i16, sample_r: i16) []const u8 {
    // Valid minimal FLAC stream: "fLaC" + last STREAMINFO (34B) + 1 stereo 16-bit 192-sample CONSTANT frame
    var p: usize = 0;
    @memcpy(out[p..][0..4], "fLaC");
    p += 4;

    // STREAMINFO block header (is_last=1, type=0, len=34)
    out[p] = 0x80;
    out[p + 1] = 0;
    out[p + 2] = 0;
    out[p + 3] = 34;
    p += 4;
    const si = out[p..][0..34];
    @memset(si, 0);
    std.mem.writeInt(u16, si[0..2], 192, .big); // min_block_size
    std.mem.writeInt(u16, si[2..4], 192, .big); // max_block_size
    const sr: u32 = 48_000;
    const ch_m1: u8 = 1; // 2 channels
    const bps_m1: u8 = 15; // 16-bit
    const total_samples: u64 = 192;
    si[10] = @intCast((sr >> 12) & 0xFF);
    si[11] = @intCast((sr >> 4) & 0xFF);
    si[12] = @intCast(((sr & 0x0F) << 4) | (ch_m1 << 1) | ((bps_m1 >> 4) & 0x01));
    si[13] = @intCast(((bps_m1 & 0x0F) << 4) | @as(u8, @intCast((total_samples >> 32) & 0x0F)));
    std.mem.writeInt(u32, si[14..18], @truncate(total_samples), .big);
    p += 34;

    // Frame header: sync=0xFFF8 (fixed blocksize), bs_code=1 (192), sr_code=10 (48 kHz),
    // ch_assign=1 (independent stereo), bps_code=4 (16-bit), frame_num=0 (1 byte UTF-8)
    const frame_start = p;
    out[p] = 0xFF;
    out[p + 1] = 0xF8;
    out[p + 2] = (0x1 << 4) | 0xA; // 192 samples, 48 kHz
    out[p + 3] = (0x1 << 4) | (0x4 << 1); // stereo, 16-bit
    out[p + 4] = 0x00; // frame number 0
    out[p + 5] = lossless.flac_crc.crc8(out[frame_start .. frame_start + 5]);
    p += 6;

    // Subframe 0 (Left): 1-byte header 0x00 (pad=0, type=CONSTANT 000000, wasted=0) + 16-bit BE sample
    out[p] = 0x00;
    std.mem.writeInt(i16, out[p + 1 ..][0..2], sample_l, .big);
    p += 3;

    // Subframe 1 (Right): 1-byte header 0x00 (CONSTANT) + 16-bit BE sample
    out[p] = 0x00;
    std.mem.writeInt(i16, out[p + 1 ..][0..2], sample_r, .big);
    p += 3;

    // Frame footer: 16-bit BE CRC-16 over entire frame
    const crc16 = lossless.flac_crc.crc16(out[frame_start..p]);
    std.mem.writeInt(u16, out[p..][0..2], crc16, .big);
    p += 2;

    return out[0..p];
}

test "FlacBridge decodes real FLAC bitstream and feeds DspAudioPipeline" {
    var flac_buf: [128]u8 = undefined;
    const flac_bytes = buildSyntheticConstantFlac(&flac_buf, 16_384, -8_192);

    var bridge: audio.FlacBridge = .{};
    try bridge.open(flac_bytes);
    try std.testing.expectEqual(audio.AudioCodec.flac, bridge.info().codec);
    try std.testing.expectEqual(@as(u32, 48_000), bridge.info().sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 16), bridge.info().bit_depth);
    try std.testing.expectEqual(@as(u64, 192), bridge.info().total_frames);

    var frames: [192][2]f64 = undefined;
    const res = bridge.readFrames(&frames);
    try std.testing.expectEqual(@as(usize, 192), res.frames_read);
    try std.testing.expect(res.end_of_track);
    try std.testing.expectApproxEqAbs(@as(f64, 0.5), frames[0][0], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f64, -0.25), frames[0][1], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f64, 0.5), frames[191][0], 1e-4);

    // Plug FlacBridge directly into DspAudioPipeline via DecoderPcmSource!
    bridge.reset();
    var dec_src = audio.DecoderPcmSource.init(bridge.decoder());
    const CountSink = struct {
        frames: u64 = 0,
        fn write(ctx: *anyopaque, in: []const [2]i32, _: u32, _: u8) usize {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.frames += in.len;
            return in.len;
        }
        fn iface(self: *@This()) audio.PcmSink {
            return .{ .ptr = @ptrCast(self), .writeFrames = write };
        }
    };
    var sink: CountSink = .{};
    var pipe = audio.DspAudioPipeline.init(dec_src.pcmSource(), sink.iface(), .none, 1);
    const qt: audio.QueueTrack = .{
        .track_id = 1,
        .sample_rate_hz = 48_000,
        .bit_depth = 16,
        .codec = .flac,
    };
    try std.testing.expect(pipe.openTrack(&qt, 0));
    const render = pipe.renderFrames(256);
    try std.testing.expect(render.end_of_track);
    try std.testing.expectEqual(@as(u64, 192), sink.frames);
}

test "Mp3Bridge, AacBridge, and OpusBridge decode real fw_audio fixture bitstreams" {
    // 1. Real MP3 (ID3v2 + LAME MPEG-1 Layer III)
    var mp3_bridge: audio.Mp3Bridge = .{};
    try mp3_bridge.open(&vectors.mp3_lame_sine);
    try std.testing.expectEqual(audio.AudioCodec.mp3, mp3_bridge.info().codec);
    try std.testing.expectEqual(@as(u16, 576), mp3_bridge.info().encoder_delay_samples);
    var pcm: [256][2]f64 = undefined;
    const mp3_res = mp3_bridge.readFrames(&pcm);
    try std.testing.expectEqual(@as(usize, 256), mp3_res.frames_read);
    try std.testing.expect(!mp3_res.codec_error);

    // 2. Real ADTS AAC-LC
    var aac_bridge: audio.AacBridge = .{};
    try aac_bridge.open(&vectors.adts_aac_sine);
    try std.testing.expectEqual(audio.AudioCodec.aac, aac_bridge.info().codec);
    try std.testing.expectEqual(@as(u16, 1024), aac_bridge.info().encoder_delay_samples);
    const aac_res = aac_bridge.readFrames(&pcm);
    try std.testing.expectEqual(@as(usize, 256), aac_res.frames_read);
    try std.testing.expect(!aac_res.codec_error);

    // 3. Real Ogg/Opus (with RFC 7845 OpusHead pre_skip + OpusTags + audio packets)
    var opus_bridge: audio.OpusBridge = .{};
    try opus_bridge.open(&vectors.ogg_opus_sine);
    try std.testing.expectEqual(audio.AudioCodec.opus, opus_bridge.info().codec);
    try std.testing.expectEqual(@as(u32, 48_000), opus_bridge.info().sample_rate_hz);
    try std.testing.expectEqual(@as(u16, 312), opus_bridge.info().encoder_delay_samples);
    const opus_res = opus_bridge.readFrames(&pcm);
    try std.testing.expectEqual(@as(usize, 256), opus_res.frames_read);
    try std.testing.expect(!opus_res.codec_error);
}

test "DcAndUnderrunWatchdog passes clean AC sine and trips emergency relay mute on DC or rail-stuck" {
    var ctrl = audio.RouteController.init(audio.AmpHardware.noop(), .{});
    try ctrl.powerUpDefault(0);
    var t: u64 = 0;
    while (ctrl.isTransitioning()) {
        t += 10;
        _ = ctrl.tick(t);
    }
    try std.testing.expectEqual(audio.AmpRailLevel.portable_5v, ctrl.active_rail);
    try std.testing.expect(!ctrl.dac_muted);

    var wd = audio.DcAndUnderrunWatchdog.init(
        audio.EmergencyRelayHook.fromRouteController(&ctrl),
        .{ .dc_threshold = 0.15, .dc_persist_frames = 120, .rail_stuck_frames = 64 },
    );

    // 1. Clean 1 kHz AC sine (1000 frames) has zero DC -> stays healthy!
    var sine_chunk: [256][2]f64 = undefined;
    for (0..4) |blk| {
        for (&sine_chunk, 0..) |*f, i| {
            const idx: f64 = @floatFromInt(blk * 256 + i);
            const s = 0.8 * @sin(2.0 * std.math.pi * 1000.0 * idx / 48_000.0);
            f.* = .{ s, -s };
        }
        try std.testing.expect(wd.inspectFramesF64(&sine_chunk));
    }
    try std.testing.expectEqual(audio.WatchdogState.healthy, wd.state);
    try std.testing.expect(!ctrl.hasCriticalFault());

    // 2. Sustained +0.40 DC offset -> trips emergency relay mute directly on RouteController!
    const dc_chunk: [256][2]f64 = @splat(.{ 0.40, 0.0 });
    try std.testing.expect(!wd.inspectFramesF64(&dc_chunk));
    try std.testing.expectEqual(audio.WatchdogState.fault_dc_offset, wd.state);
    try std.testing.expectEqual(@as(u32, 1), wd.telemetry().dc_trip_count);
    try std.testing.expect(ctrl.dac_muted);
    try std.testing.expectEqual(audio.AmpRailLevel.off, ctrl.active_rail);
    try std.testing.expect((ctrl.active_faults & audio.FaultBits.dc_offset) != 0);

    // 3. Clear fault and verify fast rail-stuck trip on 24-bit signed PCM!
    try std.testing.expect(ctrl.clearFaults());
    wd.clearFault();
    const stuck_24: [96][2]i32 = @splat(.{ 8_350_000, 0 });
    try std.testing.expect(!wd.inspectFrames24(&stuck_24));
    try std.testing.expectEqual(audio.WatchdogState.fault_dc_offset, wd.state);
    try std.testing.expect(ctrl.dac_muted);
}

test "DcAndUnderrunWatchdog recovers transient DMA underruns and escalates storm to emergency mute" {
    const SpyHook = struct {
        soft_muted: bool = false,
        emergency_bits: u16 = 0,
        emergency_calls: u32 = 0,

        fn onEmergency(ctx: *anyopaque, bits: u16) void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.emergency_bits |= bits;
            self.emergency_calls += 1;
            self.soft_muted = true;
        }
        fn onSoft(ctx: *anyopaque, muted: bool) void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.soft_muted = muted;
        }
        fn iface(self: *@This()) audio.EmergencyRelayHook {
            return .{
                .ptr = @ptrCast(self),
                .emergencyMute = onEmergency,
                .softMute = onSoft,
            };
        }
    };

    var spy: SpyHook = .{};
    var wd = audio.DcAndUnderrunWatchdog.init(spy.iface(), .{
        .underrun_recovery_threshold = 2,
        .prefill_target_frames = 128,
        .max_recovery_attempts = 2,
    });

    // Transient single underrun -> zero-fill only (no soft-mute)
    try std.testing.expectEqual(audio.RecoveryDecision.zero_fill, wd.onUnderrun());
    try std.testing.expect(!spy.soft_muted);

    // 2nd consecutive underrun -> enters recovering_underrun & asserts soft-mute
    try std.testing.expectEqual(audio.RecoveryDecision.soft_mute_reprime, wd.onUnderrun());
    try std.testing.expect(wd.isRecovering());
    try std.testing.expect(spy.soft_muted);

    // Partial prefill stays muted; reaching prefill_target_frames unmutes cleanly
    try std.testing.expect(!wd.onHealthyFrames(64));
    try std.testing.expect(spy.soft_muted);
    try std.testing.expect(wd.onHealthyFrames(64));
    try std.testing.expect(!spy.soft_muted);
    try std.testing.expectEqual(audio.WatchdogState.healthy, wd.state);
    try std.testing.expectEqual(@as(u32, 1), wd.telemetry().recoveries_succeeded);

    // Recovery attempt #2 succeeds
    _ = wd.onUnderrun();
    try std.testing.expectEqual(audio.RecoveryDecision.soft_mute_reprime, wd.onUnderrun());
    try std.testing.expect(wd.onHealthyFrames(128));

    // Attempt #3 exceeds max_recovery_attempts (2) -> escalates to emergency relay mute!
    _ = wd.onUnderrun();
    try std.testing.expectEqual(audio.RecoveryDecision.emergency_shutdown, wd.onUnderrun());
    try std.testing.expectEqual(audio.WatchdogState.fault_underrun_storm, wd.state);
    try std.testing.expectEqual(@as(u32, 1), spy.emergency_calls);
    try std.testing.expect((spy.emergency_bits & audio.FaultBits.underrun_storm) != 0);
}

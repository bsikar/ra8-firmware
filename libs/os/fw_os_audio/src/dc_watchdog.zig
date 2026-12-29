//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DMA underrun recovery supervisor and real-time stereo DC-offset fault
//! detector for `cpu1` (`AudioDaemon`).
//!
//! Safety invariants:
//! - Sustained DC offset or rail-stuck PCM output immediately fires emergency
//!   relay mute (`RouteController.emergencyShutdown(FaultBits.dc_offset)`) to
//!   protect sensitive low-impedance IEMs and high-power balanced headphones.
//! - Transient DMA underruns trigger clickless soft-mute re-priming; repeated
//!   recovery failures escalate cleanly to emergency relay mute.

const std = @import("std");
const protocol = @import("protocol.zig");
const routing = @import("routing.zig");

/// Hardware safety hook invoked by `DcAndUnderrunWatchdog` on fault or recovery.
pub const EmergencyRelayHook = struct {
    ptr: *anyopaque,
    emergencyMute: *const fn (ctx: *anyopaque, fault_bits: u16) void,
    softMute: *const fn (ctx: *anyopaque, muted: bool) void,

    var noop_ctx: u8 = 0;
    fn noopEmergency(_: *anyopaque, _: u16) void {}
    fn noopSoft(_: *anyopaque, _: bool) void {}

    pub fn noop() EmergencyRelayHook {
        return .{
            .ptr = @ptrCast(&noop_ctx),
            .emergencyMute = noopEmergency,
            .softMute = noopSoft,
        };
    }

    /// Binds directly to a `routing.RouteController` instance.
    pub fn fromRouteController(ctrl: *routing.RouteController) EmergencyRelayHook {
        const Bridge = struct {
            fn onEmergency(ctx: *anyopaque, fault_bits: u16) void {
                const c: *routing.RouteController = @ptrCast(@alignCast(ctx));
                c.emergencyShutdown(fault_bits);
            }
            fn onSoft(ctx: *anyopaque, muted: bool) void {
                const c: *routing.RouteController = @ptrCast(@alignCast(ctx));
                c.setUserMute(muted);
            }
        };
        return .{
            .ptr = @ptrCast(ctrl),
            .emergencyMute = Bridge.onEmergency,
            .softMute = Bridge.onSoft,
        };
    }
};

/// Tuning thresholds for DC-offset protection and DMA underrun recovery.
pub const WatchdogConfig = struct {
    /// Single-pole IIR smoothing factor for per-channel DC estimation.
    dc_alpha: f64 = 0.02,
    /// Normalized DC magnitude threshold (`0.15` = 15% of full scale).
    dc_threshold: f64 = 0.15,
    /// Consecutive frames above `dc_threshold` before tripping emergency mute.
    dc_persist_frames: u32 = 240,
    /// Normalized magnitude considered stuck near positive/negative rail.
    rail_stuck_threshold: f64 = 0.98,
    /// Consecutive same-sign rail-stuck frames before immediate emergency mute.
    rail_stuck_frames: u32 = 96,
    /// Consecutive underruns before entering soft-mute prefill recovery.
    underrun_recovery_threshold: u16 = 3,
    /// Healthy frames required to exit recovery and unmute cleanly.
    prefill_target_frames: u32 = 256,
    /// Recovery attempts allowed before escalating to latched underrun storm.
    max_recovery_attempts: u16 = 4,
};

pub const WatchdogState = enum(u8) {
    healthy = 0,
    recovering_underrun = 1,
    fault_dc_offset = 2,
    fault_underrun_storm = 3,
};

pub const RecoveryDecision = enum(u8) {
    zero_fill = 0,
    soft_mute_reprime = 1,
    emergency_shutdown = 2,
};

pub const WatchdogTelemetry = struct {
    state: WatchdogState = .healthy,
    dc_estimate_l: f64 = 0.0,
    dc_estimate_r: f64 = 0.0,
    peak_dc_observed: f64 = 0.0,
    dc_exceed_streak: u32 = 0,
    rail_stuck_streak: u32 = 0,
    dc_trip_count: u32 = 0,
    underrun_events: u32 = 0,
    recovery_attempts: u16 = 0,
    recoveries_succeeded: u32 = 0,
    emergency_mutes_fired: u32 = 0,
    latched_fault_bits: u16 = protocol.FaultBits.none,
};

/// Real-time DC-offset fault detector and DMA underrun recovery state machine.
pub const DcAndUnderrunWatchdog = struct {
    hook: EmergencyRelayHook,
    cfg: WatchdogConfig,

    state: WatchdogState = .healthy,
    dc_l: f64 = 0.0,
    dc_r: f64 = 0.0,
    peak_dc: f64 = 0.0,
    dc_streak: u32 = 0,
    rail_streak: u32 = 0,
    rail_sign_l: i8 = 0,
    rail_sign_r: i8 = 0,

    consecutive_underruns: u16 = 0,
    recovery_prefill_frames: u32 = 0,
    recovery_attempts: u16 = 0,
    recoveries_succeeded: u32 = 0,
    underrun_events: u32 = 0,
    dc_trip_count: u32 = 0,
    emergency_mutes_fired: u32 = 0,
    latched_faults: u16 = protocol.FaultBits.none,

    pub fn init(hook: EmergencyRelayHook, cfg: WatchdogConfig) DcAndUnderrunWatchdog {
        return .{
            .hook = hook,
            .cfg = cfg,
        };
    }

    pub fn isFaulted(self: *const DcAndUnderrunWatchdog) bool {
        return self.state == .fault_dc_offset or self.state == .fault_underrun_storm;
    }

    pub fn isRecovering(self: *const DcAndUnderrunWatchdog) bool {
        return self.state == .recovering_underrun;
    }

    /// Inspects normalized stereo `[-1.0, 1.0]` PCM frames for dangerous DC offset
    /// or rail-stuck output. Returns `false` if an emergency mute tripped.
    pub fn inspectFramesF64(self: *DcAndUnderrunWatchdog, frames: []const [2]f64) bool {
        if (self.isFaulted()) return false;

        const a = self.cfg.dc_alpha;
        const one_minus_a = 1.0 - a;

        for (frames) |f| {
            const l = f[0];
            const r = f[1];
            // Fail closed immediately on non-finite DSP/decoder output so NaN
            // can never poison the IIR state and blind DC protection.
            if (!std.math.isFinite(l) or !std.math.isFinite(r)) {
                self.tripDcFault();
                return false;
            }

            // 1. Single-pole IIR DC offset tracker per channel.
            self.dc_l = one_minus_a * self.dc_l + a * l;
            self.dc_r = one_minus_a * self.dc_r + a * r;

            const mag = @max(@abs(self.dc_l), @abs(self.dc_r));
            if (mag > self.peak_dc) self.peak_dc = mag;

            if (mag >= self.cfg.dc_threshold) {
                self.dc_streak +|= 1;
                if (self.dc_streak >= self.cfg.dc_persist_frames) {
                    self.tripDcFault();
                    return false;
                }
            } else {
                self.dc_streak = 0;
            }

            // 2. Fast rail-stuck detector (same-polarity near-rail saturation).
            const sl = railSign(l, self.cfg.rail_stuck_threshold);
            const sr = railSign(r, self.cfg.rail_stuck_threshold);
            const stuck_l = sl != 0 and (self.rail_sign_l == 0 or self.rail_sign_l == sl);
            const stuck_r = sr != 0 and (self.rail_sign_r == 0 or self.rail_sign_r == sr);

            if (stuck_l or stuck_r) {
                self.rail_sign_l = sl;
                self.rail_sign_r = sr;
                self.rail_streak +|= 1;
                if (self.rail_streak >= self.cfg.rail_stuck_frames) {
                    self.tripDcFault();
                    return false;
                }
            } else {
                self.rail_streak = 0;
                self.rail_sign_l = 0;
                self.rail_sign_r = 0;
            }
        }
        return true;
    }

    /// Inspects 24-bit signed stereo PCM frames (`[-8388608, 8388607]`) for DC offset.
    pub fn inspectFrames24(self: *DcAndUnderrunWatchdog, frames: []const [2]i32) bool {
        const inv: f64 = 1.0 / 8_388_608.0;
        var norm: [64][2]f64 = undefined;
        var offset: usize = 0;
        while (offset < frames.len) {
            const n = @min(frames.len - offset, norm.len);
            for (0..n) |i| {
                norm[i] = .{
                    @as(f64, @floatFromInt(frames[offset + i][0])) * inv,
                    @as(f64, @floatFromInt(frames[offset + i][1])) * inv,
                };
            }
            if (!self.inspectFramesF64(norm[0..n])) return false;
            offset += n;
        }
        return true;
    }

    /// Reports a DMA/render underrun event and returns the required recovery action.
    pub fn onUnderrun(self: *DcAndUnderrunWatchdog) RecoveryDecision {
        if (self.isFaulted()) return .emergency_shutdown;

        self.underrun_events +|= 1;
        self.consecutive_underruns +|= 1;
        self.recovery_prefill_frames = 0;

        if (self.consecutive_underruns < self.cfg.underrun_recovery_threshold) {
            return .zero_fill;
        }

        if (self.state != .recovering_underrun) {
            self.recovery_attempts +|= 1;
            if (self.recovery_attempts > self.cfg.max_recovery_attempts) {
                self.state = .fault_underrun_storm;
                self.latched_faults |= protocol.FaultBits.underrun_storm;
                self.emergency_mutes_fired +|= 1;
                self.hook.emergencyMute(self.hook.ptr, protocol.FaultBits.underrun_storm);
                return .emergency_shutdown;
            }
            self.state = .recovering_underrun;
            self.hook.softMute(self.hook.ptr, true);
        }
        return .soft_mute_reprime;
    }

    /// Reports healthy rendered frames. When recovering from underrun, unmutes
    /// once `prefill_target_frames` contiguous healthy frames accumulate.
    /// Returns `true` if recovery just completed and audio was unmuted.
    pub fn onHealthyFrames(self: *DcAndUnderrunWatchdog, frame_count: u32) bool {
        if (self.isFaulted() or frame_count == 0) return false;
        self.consecutive_underruns = 0;

        if (self.state == .recovering_underrun) {
            self.recovery_prefill_frames +|= frame_count;
            if (self.recovery_prefill_frames >= self.cfg.prefill_target_frames) {
                self.state = .healthy;
                self.recovery_prefill_frames = 0;
                self.recoveries_succeeded +|= 1;
                self.hook.softMute(self.hook.ptr, false);
                return true;
            }
        }
        return false;
    }

    /// Clears latched faults and resets DC estimators once output hardware is safe.
    pub fn clearFault(self: *DcAndUnderrunWatchdog) void {
        self.state = .healthy;
        self.dc_l = 0.0;
        self.dc_r = 0.0;
        self.dc_streak = 0;
        self.rail_streak = 0;
        self.rail_sign_l = 0;
        self.rail_sign_r = 0;
        self.consecutive_underruns = 0;
        self.recovery_prefill_frames = 0;
        self.recovery_attempts = 0;
        self.latched_faults = protocol.FaultBits.none;
    }

    pub fn telemetry(self: *const DcAndUnderrunWatchdog) WatchdogTelemetry {
        return .{
            .state = self.state,
            .dc_estimate_l = self.dc_l,
            .dc_estimate_r = self.dc_r,
            .peak_dc_observed = self.peak_dc,
            .dc_exceed_streak = self.dc_streak,
            .rail_stuck_streak = self.rail_streak,
            .dc_trip_count = self.dc_trip_count,
            .underrun_events = self.underrun_events,
            .recovery_attempts = self.recovery_attempts,
            .recoveries_succeeded = self.recoveries_succeeded,
            .emergency_mutes_fired = self.emergency_mutes_fired,
            .latched_fault_bits = self.latched_faults,
        };
    }

    fn tripDcFault(self: *DcAndUnderrunWatchdog) void {
        self.state = .fault_dc_offset;
        self.latched_faults |= protocol.FaultBits.dc_offset;
        self.dc_trip_count +|= 1;
        self.emergency_mutes_fired +|= 1;
        self.hook.emergencyMute(self.hook.ptr, protocol.FaultBits.dc_offset);
    }
};

fn railSign(sample: f64, threshold: f64) i8 {
    if (sample >= threshold) return 1;
    if (sample <= -threshold) return -1;
    return 0;
}

test "DcAndUnderrunWatchdog trips emergency mute immediately on NaN or Inf PCM samples" {
    const HookState = struct { mutes: u32 = 0 };
    var hs = HookState{};
    const hook = EmergencyRelayHook{
        .ptr = &hs,
        .emergencyMute = struct {
            fn cb(ctx: *anyopaque, _: u16) void {
                const s: *HookState = @ptrCast(@alignCast(ctx));
                s.mutes += 1;
            }
        }.cb,
        .softMute = struct {
            fn cb(_: *anyopaque, _: bool) void {}
        }.cb,
    };
    var wd = DcAndUnderrunWatchdog.init(hook, .{});
    const bad_nan = [_][2]f64{.{ std.math.nan(f64), 0.0 }};
    try std.testing.expect(!wd.inspectFramesF64(&bad_nan));
    try std.testing.expect(wd.isFaulted());
    try std.testing.expectEqual(@as(u32, 1), hs.mutes);

    wd.clearFault();
    const bad_inf = [_][2]f64{.{ 0.0, std.math.inf(f64) }};
    try std.testing.expect(!wd.inspectFramesF64(&bad_inf));
    try std.testing.expect(wd.isFaulted());
    try std.testing.expectEqual(@as(u32, 2), hs.mutes);
}

const audio = @import("root.zig");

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

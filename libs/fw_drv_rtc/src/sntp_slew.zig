//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Monotonic SNTP clock-slew guard for `fw_drv_rtc`.
//!
//! Protects daily reading streaks and monotonic session logs from backward
//! wall-clock jumps:
//! - Rejects invalid SNTP stratum (0 or >=16), excessive root dispersion, and
//!   implausible/rogue timestamps outside `[min_valid_epoch_utc, max_valid_epoch_utc]`
//!   or exceeding `max_backward_slew_sec`.
//! - Absorbs small/moderate offsets smoothly via hardware `RADJ` drift trim
//!   (`Ra8Rtc.setDriftTrimPpmTenths`) without stepping wall time backwards.
//! - Guarantees `streak_epoch_sec` and `streak_day_index` are strictly
//!   non-decreasing across every SNTP update, backward skew, and DST fall-back.

const std = @import("std");
const bus = @import("bus.zig");
const calendar = @import("calendar.zig");
const dst_engine = @import("dst_engine.zig");
const rtc = @import("rtc.zig");

pub const Error = bus.Error;

/// Default minimum plausible UTC epoch (2025-01-01T00:00:00Z).
pub const default_min_valid_epoch: i64 = 1_735_689_600;

/// SNTP sample validated by the network stack before clock discipline.
pub const SntpSample = struct {
    server_epoch_utc: i64,
    stratum: u8 = 2,
    root_dispersion_ms: u32 = 25,
    round_trip_ms: u32 = 40,
};

/// Tuning bounds for monotonic SNTP discipline.
pub const SlewPolicy = struct {
    min_valid_epoch_utc: i64 = default_min_valid_epoch,
    max_valid_epoch_utc: i64 = calendar.max_epoch,
    max_stratum: u8 = 15,
    max_root_dispersion_ms: u32 = 1_000,
    max_round_trip_ms: u32 = 2_000,
    deadband_sec: u32 = 1,
    max_forward_slew_sec: u32 = 120,
    max_backward_slew_sec: u32 = 3_600,
    max_forward_step_sec: u64 = 10 * 365 * 86_400,
    max_slew_ppm_tenths: i32 = 1_500,
    base_trim_ppm_tenths: i32 = 0,
};

pub const SntpAction = enum(u8) {
    initial_step = 0,
    in_sync = 1,
    slew_forward = 2,
    slew_backward = 3,
    forward_step = 4,
    rejected_stratum = 5,
    rejected_dispersion = 6,
    rejected_implausible = 7,
};

pub const SntpDecision = struct {
    action: SntpAction,
    delta_sec: i64,
    wall_before_utc: i64,
    wall_after_utc: i64,
    applied_trim_ppm_tenths: i32,
    remaining_slew_ms: i64,
    streak_epoch_before: i64,
    streak_epoch_after: i64,
    streak_day_before: u32,
    streak_day_after: u32,
};

/// Monotonic SNTP clock-slew guard maintaining both RTC wall time and a
/// strictly non-decreasing reading-streak timeline.
pub const MonotonicSntpGuard = struct {
    policy: SlewPolicy = .{},
    has_valid_time: bool = false,
    streak_epoch_sec: i64 = 0,
    streak_day_index: u32 = 0,
    remaining_slew_ms: i64 = 0,
    active_slew_ppm_tenths: i32 = 0,
    accepted_samples: u32 = 0,
    rejected_samples: u32 = 0,
    backward_slew_events: u32 = 0,

    pub fn init(policy: SlewPolicy) MonotonicSntpGuard {
        return .{ .policy = policy };
    }

    /// Restores persisted streak floor (e.g., from backup SRAM) without stepping backwards.
    pub fn restoreStreakFloor(self: *MonotonicSntpGuard, epoch_sec: i64, day_index: u32) void {
        if (epoch_sec > self.streak_epoch_sec) self.streak_epoch_sec = epoch_sec;
        if (day_index > self.streak_day_index) self.streak_day_index = day_index;
        if (self.streak_epoch_sec >= self.policy.min_valid_epoch_utc) {
            self.has_valid_time = true;
        }
    }

    /// Reads current wall clock and advances the monotonic streak clock without
    /// ever allowing `streak_epoch_sec` or `streak_day_index` to decrease.
    pub fn sampleMonotonicStreak(
        self: *MonotonicSntpGuard,
        rtc_drv: *const rtc.Ra8Rtc,
        zone: dst_engine.DstZone,
    ) Error!struct { wall_utc: i64, streak_epoch_sec: i64, streak_day_index: u32 } {
        const wall_utc = try rtc_drv.getUnixSeconds();
        try self.advanceStreakMonotonic(wall_utc, zone);
        return .{
            .wall_utc = wall_utc,
            .streak_epoch_sec = self.streak_epoch_sec,
            .streak_day_index = self.streak_day_index,
        };
    }

    fn advanceStreakMonotonic(
        self: *MonotonicSntpGuard,
        candidate_utc: i64,
        zone: dst_engine.DstZone,
    ) Error!void {
        if (candidate_utc > self.streak_epoch_sec) {
            self.streak_epoch_sec = candidate_utc;
        }
        const effective_utc = self.streak_epoch_sec;
        if (effective_utc >= 0 and effective_utc <= dst_engine.ext_max_epoch) {
            const loc = try dst_engine.resolveUtc(effective_utc, zone);
            if (loc.local_day_index > self.streak_day_index) {
                self.streak_day_index = loc.local_day_index;
            }
        }
    }

    fn clampTotalTrim(self: *const MonotonicSntpGuard, slew_ppm_tenths: i32) i32 {
        const clamped_slew = std.math.clamp(
            slew_ppm_tenths,
            -self.policy.max_slew_ppm_tenths,
            self.policy.max_slew_ppm_tenths,
        );
        const total = self.policy.base_trim_ppm_tenths + clamped_slew;
        return std.math.clamp(total, -1_920, 1_920);
    }

    fn rejectDecision(
        self: *MonotonicSntpGuard,
        action: SntpAction,
        wall_utc: i64,
        delta_sec: i64,
    ) SntpDecision {
        self.rejected_samples +|= 1;
        return .{
            .action = action,
            .delta_sec = delta_sec,
            .wall_before_utc = wall_utc,
            .wall_after_utc = wall_utc,
            .applied_trim_ppm_tenths = self.policy.base_trim_ppm_tenths +| self.active_slew_ppm_tenths,
            .remaining_slew_ms = self.remaining_slew_ms,
            .streak_epoch_before = self.streak_epoch_sec,
            .streak_epoch_after = self.streak_epoch_sec,
            .streak_day_before = self.streak_day_index,
            .streak_day_after = self.streak_day_index,
        };
    }

    /// Evaluates an SNTP sample and applies monotonic clock discipline to `rtc_drv`.
    pub fn applySntpSample(
        self: *MonotonicSntpGuard,
        rtc_drv: *rtc.Ra8Rtc,
        sample: SntpSample,
        zone: dst_engine.DstZone,
    ) Error!SntpDecision {
        try zone.validate();
        const wall_before: i64 = rtc_drv.getUnixSeconds() catch |err| switch (err) {
            error.InvalidFormat => if (!self.has_valid_time) 0 else return err,
            else => return err,
        };
        const streak_before = self.streak_epoch_sec;
        const day_before = self.streak_day_index;

        const raw_delta: i64 = sample.server_epoch_utc -| wall_before;
        if (sample.stratum == 0 or sample.stratum > self.policy.max_stratum) {
            return self.rejectDecision(.rejected_stratum, wall_before, raw_delta);
        }
        if (sample.root_dispersion_ms > self.policy.max_root_dispersion_ms or
            sample.round_trip_ms > self.policy.max_round_trip_ms)
        {
            return self.rejectDecision(.rejected_dispersion, wall_before, raw_delta);
        }
        if (sample.server_epoch_utc < self.policy.min_valid_epoch_utc or
            sample.server_epoch_utc > self.policy.max_valid_epoch_utc)
        {
            return self.rejectDecision(.rejected_implausible, wall_before, raw_delta);
        }

        if (!self.has_valid_time) {
            try rtc_drv.setUnixSeconds(sample.server_epoch_utc);
            const enc = try rtc_drv.setDriftTrimPpmTenths(self.clampTotalTrim(0));
            self.has_valid_time = true;
            self.remaining_slew_ms = 0;
            self.active_slew_ppm_tenths = 0;
            self.accepted_samples +|= 1;
            try self.advanceStreakMonotonic(sample.server_epoch_utc, zone);
            return .{
                .action = .initial_step,
                .delta_sec = raw_delta,
                .wall_before_utc = wall_before,
                .wall_after_utc = sample.server_epoch_utc,
                .applied_trim_ppm_tenths = enc.realized_ppm_tenths,
                .remaining_slew_ms = 0,
                .streak_epoch_before = streak_before,
                .streak_epoch_after = self.streak_epoch_sec,
                .streak_day_before = day_before,
                .streak_day_after = self.streak_day_index,
            };
        }

        try self.advanceStreakMonotonic(wall_before, zone);

        const delta_sec = raw_delta;
        const abs_delta: u64 = @abs(delta_sec);

        if (abs_delta <= self.policy.deadband_sec) {
            const enc = try rtc_drv.setDriftTrimPpmTenths(self.clampTotalTrim(0));
            self.remaining_slew_ms = 0;
            self.active_slew_ppm_tenths = 0;
            self.accepted_samples +|= 1;
            return .{
                .action = .in_sync,
                .delta_sec = delta_sec,
                .wall_before_utc = wall_before,
                .wall_after_utc = wall_before,
                .applied_trim_ppm_tenths = enc.realized_ppm_tenths,
                .remaining_slew_ms = 0,
                .streak_epoch_before = streak_before,
                .streak_epoch_after = self.streak_epoch_sec,
                .streak_day_before = day_before,
                .streak_day_after = self.streak_day_index,
            };
        }

        if (delta_sec < 0) {
            if (abs_delta > self.policy.max_backward_slew_sec) {
                return self.rejectDecision(.rejected_implausible, wall_before, delta_sec);
            }
            const total_trim = self.clampTotalTrim(0 -| self.policy.max_slew_ppm_tenths);
            const enc = try rtc_drv.setDriftTrimPpmTenths(total_trim);
            self.active_slew_ppm_tenths = total_trim -| self.policy.base_trim_ppm_tenths;
            self.remaining_slew_ms = delta_sec *| 1_000;
            self.accepted_samples +|= 1;
            self.backward_slew_events +|= 1;
            return .{
                .action = .slew_backward,
                .delta_sec = delta_sec,
                .wall_before_utc = wall_before,
                .wall_after_utc = wall_before,
                .applied_trim_ppm_tenths = enc.realized_ppm_tenths,
                .remaining_slew_ms = self.remaining_slew_ms,
                .streak_epoch_before = streak_before,
                .streak_epoch_after = self.streak_epoch_sec,
                .streak_day_before = day_before,
                .streak_day_after = self.streak_day_index,
            };
        }

        if (abs_delta <= self.policy.max_forward_slew_sec) {
            const total_trim = self.clampTotalTrim(self.policy.max_slew_ppm_tenths);
            const enc = try rtc_drv.setDriftTrimPpmTenths(total_trim);
            self.active_slew_ppm_tenths = total_trim -| self.policy.base_trim_ppm_tenths;
            self.remaining_slew_ms = delta_sec *| 1_000;
            self.accepted_samples +|= 1;
            return .{
                .action = .slew_forward,
                .delta_sec = delta_sec,
                .wall_before_utc = wall_before,
                .wall_after_utc = wall_before,
                .applied_trim_ppm_tenths = enc.realized_ppm_tenths,
                .remaining_slew_ms = self.remaining_slew_ms,
                .streak_epoch_before = streak_before,
                .streak_epoch_after = self.streak_epoch_sec,
                .streak_day_before = day_before,
                .streak_day_after = self.streak_day_index,
            };
        }

        if (abs_delta > self.policy.max_forward_step_sec) {
            return self.rejectDecision(.rejected_implausible, wall_before, delta_sec);
        }

        try rtc_drv.setUnixSeconds(sample.server_epoch_utc);
        const enc = try rtc_drv.setDriftTrimPpmTenths(self.clampTotalTrim(0));
        self.remaining_slew_ms = 0;
        self.active_slew_ppm_tenths = 0;
        self.accepted_samples +|= 1;
        try self.advanceStreakMonotonic(sample.server_epoch_utc, zone);
        return .{
            .action = .forward_step,
            .delta_sec = delta_sec,
            .wall_before_utc = wall_before,
            .wall_after_utc = sample.server_epoch_utc,
            .applied_trim_ppm_tenths = enc.realized_ppm_tenths,
            .remaining_slew_ms = 0,
            .streak_epoch_before = streak_before,
            .streak_epoch_after = self.streak_epoch_sec,
            .streak_day_before = day_before,
            .streak_day_after = self.streak_day_index,
        };
    }

    /// Advances active slew accounting by `elapsed_sec` and restores baseline
    /// crystal trim automatically once slew converges to zero.
    pub fn advanceSlewTick(self: *MonotonicSntpGuard, rtc_drv: *rtc.Ra8Rtc, elapsed_sec: u32) Error!bool {
        if (self.remaining_slew_ms == 0 or self.active_slew_ppm_tenths == 0) return false;
        const rate_abs: i128 = @abs(self.active_slew_ppm_tenths);
        const raw_ms: i128 = @divTrunc(@as(i128, elapsed_sec) * rate_abs, 10_000);
        const corrected_ms: i64 = @intCast(@min(raw_ms, @as(i128, std.math.maxInt(i64))));
        if (corrected_ms == 0) return false;

        if (self.remaining_slew_ms > 0) {
            self.remaining_slew_ms = @max(@as(i64, 0), self.remaining_slew_ms -| corrected_ms);
        } else {
            self.remaining_slew_ms = @min(@as(i64, 0), self.remaining_slew_ms +| corrected_ms);
        }

        if (self.remaining_slew_ms == 0) {
            _ = try rtc_drv.setDriftTrimPpmTenths(self.clampTotalTrim(0));
            self.active_slew_ppm_tenths = 0;
            return true;
        }
        return false;
    }
};

const mock = @import("mock.zig");

test "MonotonicSntpGuard slews backward skew without stepping RTC or reading streaks backwards" {
    var rtc_hw = mock.MockRtcRegs{};
    var sysc_hw = mock.MockSyscRegs{};
    var clk = mock.MockClock{};

    var drv = rtc.Ra8Rtc.initHandle(rtc_hw.busView(), sysc_hw.busView(), clk.clock(), .{});
    _ = try drv.init();

    var guard = MonotonicSntpGuard.init(.{
        .base_trim_ppm_tenths = -100,
        .max_slew_ppm_tenths = 1_000,
    });

    const t0 = try calendar.toUnixSeconds(.{ .year = 2026, .month = 11, .day = 1, .hour = 5, .minute = 30, .second = 0 });
    const d0 = try guard.applySntpSample(&drv, .{ .server_epoch_utc = t0 }, dst_engine.DstZone.us_eastern);
    try std.testing.expectEqual(SntpAction.initial_step, d0.action);
    try std.testing.expectEqual(t0, try drv.getUnixSeconds());
    try std.testing.expectEqual(t0, d0.streak_epoch_after);
    const day_t0 = d0.streak_day_after;

    const d1 = try guard.applySntpSample(&drv, .{ .server_epoch_utc = t0 - 45 }, dst_engine.DstZone.us_eastern);
    try std.testing.expectEqual(SntpAction.slew_backward, d1.action);
    try std.testing.expectEqual(t0, try drv.getUnixSeconds());
    try std.testing.expectEqual(t0, d1.streak_epoch_after);
    try std.testing.expectEqual(day_t0, d1.streak_day_after);
    try std.testing.expect(d1.applied_trim_ppm_tenths < -1_000);
    try std.testing.expectEqual(@as(i64, -45_000), d1.remaining_slew_ms);
    try std.testing.expectEqual(@as(u32, 1), guard.backward_slew_events);

    const done = try guard.advanceSlewTick(&drv, 500_000);
    try std.testing.expect(done);
    try std.testing.expectEqual(@as(i64, 0), guard.remaining_slew_ms);
    const rb = try drv.readDriftTrim();
    try std.testing.expect(rb.realized_ppm_tenths >= -110 and rb.realized_ppm_tenths <= -90);

    const r_back = try guard.applySntpSample(&drv, .{ .server_epoch_utc = t0 - 172_800 }, dst_engine.DstZone.us_eastern);
    try std.testing.expectEqual(SntpAction.rejected_implausible, r_back.action);
    const r_strat = try guard.applySntpSample(&drv, .{ .server_epoch_utc = t0 + 5, .stratum = 0 }, dst_engine.DstZone.us_eastern);
    try std.testing.expectEqual(SntpAction.rejected_stratum, r_strat.action);
    const r_disp = try guard.applySntpSample(&drv, .{ .server_epoch_utc = t0 + 5, .root_dispersion_ms = 5_000 }, dst_engine.DstZone.us_eastern);
    try std.testing.expectEqual(SntpAction.rejected_dispersion, r_disp.action);
    const r_old = try guard.applySntpSample(&drv, .{ .server_epoch_utc = 1_000 }, dst_engine.DstZone.us_eastern);
    try std.testing.expectEqual(SntpAction.rejected_implausible, r_old.action);
    try std.testing.expectEqual(t0, try drv.getUnixSeconds());
    try std.testing.expectEqual(@as(u32, 4), guard.rejected_samples);

    const d_fwd = try guard.applySntpSample(&drv, .{ .server_epoch_utc = t0 + 172_800 }, dst_engine.DstZone.us_eastern);
    try std.testing.expectEqual(SntpAction.forward_step, d_fwd.action);
    try std.testing.expectEqual(t0 + 172_800, try drv.getUnixSeconds());
    try std.testing.expectEqual(day_t0 + 2, d_fwd.streak_day_after);
}

test "MonotonicSntpGuard rejects minInt/maxInt epochs and handles maxInt(u32) slew ticks cleanly" {
    var rtc_hw = mock.MockRtcRegs{};
    var sysc_hw = mock.MockSyscRegs{};
    var clk = mock.MockClock{};

    var drv = rtc.Ra8Rtc.initHandle(rtc_hw.busView(), sysc_hw.busView(), clk.clock(), .{});
    _ = try drv.init();

    var guard = MonotonicSntpGuard.init(.{});
    const t0: i64 = 1_780_000_000;
    _ = try guard.applySntpSample(&drv, .{ .server_epoch_utc = t0 }, dst_engine.DstZone.utc);

    const r_min = try guard.applySntpSample(&drv, .{ .server_epoch_utc = std.math.minInt(i64) }, dst_engine.DstZone.utc);
    try std.testing.expectEqual(SntpAction.rejected_implausible, r_min.action);
    const r_max = try guard.applySntpSample(&drv, .{ .server_epoch_utc = std.math.maxInt(i64), .stratum = 0 }, dst_engine.DstZone.utc);
    try std.testing.expectEqual(SntpAction.rejected_stratum, r_max.action);

    _ = try guard.applySntpSample(&drv, .{ .server_epoch_utc = t0 + 30 }, dst_engine.DstZone.utc);
    try std.testing.expect(try guard.advanceSlewTick(&drv, std.math.maxInt(u32)));
    try std.testing.expectEqual(@as(i64, 0), guard.remaining_slew_ms);
}

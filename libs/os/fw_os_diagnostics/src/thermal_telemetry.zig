//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap multi-zone thermal trend ring, pure-integer OLS slope predictor,
//! fanless skin-temp throttle budget tracker, and rail-droop/brownout
//! histogram. Freestanding Cortex-M85 and Cortex-M33 safe (no floats, no heap).

const std = @import("std");

pub const Error = error{
    NonMonotonicTimestamp,
    InvalidConfig,
};

pub const ThermalZone = enum(u8) {
    soc_die = 0,
    battery_ntc = 1,
    board_skin = 2,
    audio_amp = 3,
    charger_ic = 4,
    epd_panel = 5,
};

pub const zone_count: usize = 6;

pub const ThermalSample = struct {
    timestamp_ms: u64 = 0,
    /// Temperature in milli-Celsius (e.g. 38_500 = 38.5 C).
    temp_mc: i32 = 0,
};

/// Fixed-capacity circular trend ring for a single thermal zone with
/// pure-integer ordinary least-squares slope prediction.
pub fn ZoneTrendRing(comptime depth: usize) type {
    if (depth < 2 or depth > 64) {
        @compileError("ZoneTrendRing depth must be in 2..64");
    }
    return struct {
        const Self = @This();

        samples: [depth]ThermalSample = @splat(.{}),
        head: usize = 0,
        count: usize = 0,
        total_samples: u32 = 0,
        last_timestamp_ms: u64 = 0,
        min_mc: i32 = std.math.maxInt(i32),
        max_mc: i32 = std.math.minInt(i32),
        latest_mc: i32 = 0,

        pub fn push(self: *Self, timestamp_ms: u64, temp_mc: i32) Error!void {
            if (self.count > 0 and timestamp_ms <= self.last_timestamp_ms) {
                return error.NonMonotonicTimestamp;
            }
            self.samples[self.head] = .{
                .timestamp_ms = timestamp_ms,
                .temp_mc = temp_mc,
            };
            self.head = (self.head + 1) % depth;
            if (self.count < depth) self.count += 1;
            self.total_samples +|= 1;
            self.last_timestamp_ms = timestamp_ms;
            self.latest_mc = temp_mc;
            if (temp_mc < self.min_mc) self.min_mc = temp_mc;
            if (temp_mc > self.max_mc) self.max_mc = temp_mc;
        }

        /// Returns sample `i` in chronological order (`0` = oldest in window).
        pub fn getChronological(self: *const Self, i: usize) ?ThermalSample {
            if (i >= self.count) return null;
            const start = if (self.count == depth) self.head else 0;
            return self.samples[(start + i) % depth];
        }

        /// Pure-integer OLS linear regression slope in milli-Celsius per minute
        /// (`mC / 60s`). Positive = heating, negative = cooling.
        pub fn slopeMcPerMinute(self: *const Self) i32 {
            if (self.count < 2) return 0;
            const n: i128 = @intCast(self.count);
            const first = self.getChronological(0).?;
            const y0: i128 = @intCast(first.temp_mc);
            const last = self.getChronological(self.count - 1).?;
            const span_ms = last.timestamp_ms - first.timestamp_ms;
            const shift: u6 = if (span_ms > (1 << 50)) 20 else 0;
            const time_mul: i128 = @as(i128, 60_000) >> shift;

            var sum_x: i128 = 0;
            var sum_y: i128 = 0;
            var sum_xx: i128 = 0;
            var sum_xy: i128 = 0;

            var i: usize = 0;
            while (i < self.count) : (i += 1) {
                const s = self.getChronological(i).?;
                const x: i128 = @intCast((s.timestamp_ms - first.timestamp_ms) >> shift);
                const y: i128 = @as(i128, @intCast(s.temp_mc)) - y0;
                sum_x += x;
                sum_y += y;
                sum_xx += x * x;
                sum_xy += x * y;
            }

            const denom = std.math.sub(i128, std.math.mul(i128, n, sum_xx) catch return 0, std.math.mul(i128, sum_x, sum_x) catch return 0) catch return 0;
            if (denom <= 0) return 0;
            const cov = std.math.sub(i128, std.math.mul(i128, n, sum_xy) catch return 0, std.math.mul(i128, sum_x, sum_y) catch return 0) catch return 0;
            const num = std.math.mul(i128, cov, @max(time_mul, 1)) catch {
                return if (cov > 0) std.math.maxInt(i32) else std.math.minInt(i32);
            };
            const slope = @divTrunc(num, denom);
            return @intCast(std.math.clamp(slope, std.math.minInt(i32), std.math.maxInt(i32)));
        }

        /// Predicts temperature (`mC`) `horizon_sec` seconds ahead using OLS slope.
        pub fn predictTempMc(self: *const Self, horizon_sec: u32) i32 {
            if (self.count == 0) return 0;
            const slope = self.slopeMcPerMinute();
            const delta: i64 = @divTrunc(@as(i64, slope) * @as(i64, horizon_sec), 60);
            const proj = @as(i64, self.latest_mc) + delta;
            return @intCast(std.math.clamp(proj, std.math.minInt(i32), std.math.maxInt(i32)));
        }

        /// Estimates seconds until temperature reaches `limit_mc`.
        /// Returns `0` if already at/above `limit_mc`, or `null` if not rising.
        pub fn secondsUntilLimit(self: *const Self, limit_mc: i32) ?u32 {
            if (self.count == 0) return null;
            if (self.latest_mc >= limit_mc) return 0;
            const slope = self.slopeMcPerMinute();
            if (slope <= 0) return null;
            const gap: i64 = @as(i64, limit_mc) - @as(i64, self.latest_mc);
            const sec = @divTrunc(gap * 60 + slope - 1, slope);
            if (sec <= 0) return 0;
            return @intCast(@min(sec, std.math.maxInt(u32)));
        }
    };
}

pub const ThrottleLevel = enum(u8) {
    none = 0,
    mild_cpu_cap = 1,
    disable_desktop_amp = 2,
    charge_suspend = 3,
    critical_shutdown = 4,
};

pub const SkinBudgetConfig = struct {
    comfort_mc: i32 = 38_000,
    warm_mc: i32 = 42_000,
    hot_mc: i32 = 45_000,
    critical_mc: i32 = 50_000,
    hysteresis_mc: i32 = 1_500,
    /// Total thermal excess budget in `mC * s` before forcing heavy throttle
    /// (default: 4.0 C above comfort sustained for 120 s = 480_000 mC*s).
    max_budget_mcs: i64 = 480_000,
};

pub const SkinStatus = struct {
    level: ThrottleLevel,
    skin_mc: i32,
    budget_remaining_pct: u8,
    budget_spent_mcs: i64,
};

/// Fanless enclosure skin-temperature throttle budget tracker with hysteresis
/// and passive cooling recovery.
pub const SkinThrottleTracker = struct {
    cfg: SkinBudgetConfig = .{},
    budget_spent_mcs: i64 = 0,
    last_timestamp_ms: u64 = 0,
    has_sample: bool = false,
    current_level: ThrottleLevel = .none,
    throttle_transitions: u32 = 0,

    pub fn init(cfg: SkinBudgetConfig) SkinThrottleTracker {
        return .{ .cfg = cfg };
    }

    pub fn update(self: *SkinThrottleTracker, timestamp_ms: u64, skin_mc: i32) Error!SkinStatus {
        if (self.has_sample and timestamp_ms <= self.last_timestamp_ms) {
            return error.NonMonotonicTimestamp;
        }
        const max_budget: i64 = @max(self.cfg.max_budget_mcs, 0);
        if (self.has_sample) {
            const dt_ms = timestamp_ms - self.last_timestamp_ms;
            const excess_mc: i128 = @as(i128, skin_mc) - @as(i128, self.cfg.comfort_mc);
            const delta_mcs: i128 = @divTrunc(excess_mc * @as(i128, dt_ms), 1_000);
            const next_spent = std.math.clamp(
                @as(i128, self.budget_spent_mcs) + delta_mcs,
                0,
                @as(i128, max_budget),
            );
            self.budget_spent_mcs = @intCast(next_spent);
        }
        self.last_timestamp_ms = timestamp_ms;
        self.has_sample = true;

        const rem_pct: u8 = if (max_budget <= 0)
            0
        else blk: {
            const rem: i128 = @as(i128, max_budget) - @as(i128, self.budget_spent_mcs);
            const pct = @divTrunc(rem * 100, @as(i128, max_budget));
            break :blk @intCast(std.math.clamp(pct, 0, 100));
        };

        const next_level = self.evaluateLevel(skin_mc, rem_pct);
        if (next_level != self.current_level) {
            self.throttle_transitions +|= 1;
            self.current_level = next_level;
        }

        return .{
            .level = self.current_level,
            .skin_mc = skin_mc,
            .budget_remaining_pct = rem_pct,
            .budget_spent_mcs = self.budget_spent_mcs,
        };
    }

    fn evaluateLevel(self: *const SkinThrottleTracker, skin_mc: i32, rem_pct: u8) ThrottleLevel {
        if (skin_mc >= self.cfg.critical_mc) return .critical_shutdown;
        if (skin_mc >= self.cfg.hot_mc +| 2_000 or rem_pct == 0) return .charge_suspend;
        if (skin_mc >= self.cfg.hot_mc or rem_pct <= 25) return .disable_desktop_amp;
        if (skin_mc >= self.cfg.warm_mc or rem_pct <= 60) return .mild_cpu_cap;

        // Apply downward hysteresis before dropping back to `.none`.
        if (self.current_level != .none and skin_mc > self.cfg.warm_mc -| self.cfg.hysteresis_mc) {
            return .mild_cpu_cap;
        }
        return .none;
    }
};

pub const RailId = enum(u8) {
    vsys_2s = 0,
    vcc_3v3 = 1,
    vcc_1v8 = 2,
    audio_hv = 3,
    epd_vdd = 4,
};

pub const rail_count: usize = 5;

pub const DroopBucket = enum(u8) {
    ok_nominal = 0, // < 50 mV droop
    minor_50_150mv = 1, // 50..149 mV
    moderate_150_300mv = 2, // 150..299 mV
    severe_300_500mv = 3, // 300..499 mV
    brownout_ge_500mv = 4, // >= 500 mV
};

pub const droop_bucket_count: usize = 5;

pub const RailHistogramEntry = struct {
    buckets: [droop_bucket_count]u32 = @splat(0),
    worst_droop_mv: u16 = 0,
    min_measured_mv: u16 = std.math.maxInt(u16),
    total_samples: u32 = 0,
    brownout_events: u32 = 0,
};

/// Multi-rail voltage droop and brownout histogram tracker.
pub const RailDroopHistogram = struct {
    rails: [rail_count]RailHistogramEntry = @splat(.{}),

    pub fn classifyDroop(nominal_mv: u16, measured_mv: u16) struct { droop_mv: u16, bucket: DroopBucket } {
        const droop: u16 = if (measured_mv < nominal_mv) nominal_mv - measured_mv else 0;
        const bucket: DroopBucket = if (droop >= 500)
            .brownout_ge_500mv
        else if (droop >= 300)
            .severe_300_500mv
        else if (droop >= 150)
            .moderate_150_300mv
        else if (droop >= 50)
            .minor_50_150mv
        else
            .ok_nominal;
        return .{ .droop_mv = droop, .bucket = bucket };
    }

    pub fn record(self: *RailDroopHistogram, rail: RailId, nominal_mv: u16, measured_mv: u16) DroopBucket {
        const idx = @backingInt(rail);
        var entry = &self.rails[idx];
        const res = classifyDroop(nominal_mv, measured_mv);
        entry.buckets[@backingInt(res.bucket)] +|= 1;
        entry.total_samples +|= 1;
        if (res.droop_mv > entry.worst_droop_mv) entry.worst_droop_mv = res.droop_mv;
        if (measured_mv < entry.min_measured_mv) entry.min_measured_mv = measured_mv;
        if (res.bucket == .brownout_ge_500mv) entry.brownout_events +|= 1;
        return res.bucket;
    }

    pub fn totalBrownouts(self: *const RailDroopHistogram) u32 {
        var sum: u32 = 0;
        for (&self.rails) |*r| sum +|= r.brownout_events;
        return sum;
    }
};

/// Unified zero-heap thermal & power-rail telemetry aggregator.
pub const ThermalTelemetry = struct {
    zones: [zone_count]ZoneTrendRing(16) = @splat(.{}),
    skin: SkinThrottleTracker = .{},
    droop: RailDroopHistogram = .{},

    pub fn init(skin_cfg: SkinBudgetConfig) ThermalTelemetry {
        return .{
            .skin = SkinThrottleTracker.init(skin_cfg),
        };
    }

    pub fn recordZone(self: *ThermalTelemetry, zone: ThermalZone, timestamp_ms: u64, temp_mc: i32) Error!void {
        try self.zones[@backingInt(zone)].push(timestamp_ms, temp_mc);
        if (zone == .board_skin) {
            _ = try self.skin.update(timestamp_ms, temp_mc);
        }
    }

    pub fn recordRail(self: *ThermalTelemetry, rail: RailId, nominal_mv: u16, measured_mv: u16) DroopBucket {
        return self.droop.record(rail, nominal_mv, measured_mv);
    }

    pub fn hottestZone(self: *const ThermalTelemetry) struct { zone: ThermalZone, temp_mc: i32 } {
        var best_z: ThermalZone = .soc_die;
        var best_temp: i32 = std.math.minInt(i32);
        for (&self.zones, 0..) |*z, idx| {
            if (z.count > 0 and z.latest_mc > best_temp) {
                best_temp = z.latest_mc;
                best_z = @fromBackingInt(@intCast(idx));
            }
        }
        return .{ .zone = best_z, .temp_mc = best_temp };
    }
};

test "ZoneTrendRing pure-integer OLS slope predicts heating rate and time to limit" {
    var ring = ZoneTrendRing(8){};
    // Exact linear rise: +2.0 C per minute (+2000 mC / 60s => +500 mC every 15s).
    try ring.push(0, 35_000);
    try ring.push(15_000, 35_500);
    try ring.push(30_000, 36_000);
    try ring.push(45_000, 36_500);
    try ring.push(60_000, 37_000);

    try std.testing.expectEqual(@as(i32, 2_000), ring.slopeMcPerMinute());
    try std.testing.expectEqual(@as(i32, 39_000), ring.predictTempMc(60));
    // From 37.0 C to 42.0 C at +2.0 C/min -> 150 seconds.
    try std.testing.expectEqual(@as(?u32, 150), ring.secondsUntilLimit(42_000));

    // Non-monotonic timestamp rejected.
    try std.testing.expectError(error.NonMonotonicTimestamp, ring.push(60_000, 37_100));
}

test "SkinThrottleTracker burns thermal budget under sustained heat and recovers when cooling" {
    var tracker = SkinThrottleTracker.init(.{
        .comfort_mc = 38_000,
        .warm_mc = 42_000,
        .hot_mc = 45_000,
        .critical_mc = 50_000,
        .max_budget_mcs = 100_000,
    });

    const s0 = try tracker.update(0, 38_000);
    try std.testing.expectEqual(ThrottleLevel.none, s0.level);
    try std.testing.expectEqual(@as(u8, 100), s0.budget_remaining_pct);

    // 43.0 C (+5.0 C above comfort) for 16 s -> 80_000 mC*s spent (20% remaining -> disable_desktop_amp).
    const s1 = try tracker.update(16_000, 43_000);
    try std.testing.expectEqual(@as(u8, 20), s1.budget_remaining_pct);
    try std.testing.expectEqual(ThrottleLevel.disable_desktop_amp, s1.level);

    // 50.5 C triggers critical shutdown immediately.
    const s_crit = try tracker.update(17_000, 50_500);
    try std.testing.expectEqual(ThrottleLevel.critical_shutdown, s_crit.level);

    // Passive cooling at 34.0 C (-4.0 C below comfort) for 25 s recovers full budget.
    const s_cool = try tracker.update(42_000, 34_000);
    try std.testing.expectEqual(@as(u8, 100), s_cool.budget_remaining_pct);
    try std.testing.expectEqual(ThrottleLevel.none, s_cool.level);
}

test "RailDroopHistogram classifies droop severities and counts brownout events" {
    var hist = RailDroopHistogram{};
    try std.testing.expectEqual(DroopBucket.ok_nominal, hist.record(.vcc_3v3, 3_300, 3_280));
    try std.testing.expectEqual(DroopBucket.minor_50_150mv, hist.record(.vcc_3v3, 3_300, 3_210));
    try std.testing.expectEqual(DroopBucket.moderate_150_300mv, hist.record(.vsys_2s, 7_400, 7_200));
    try std.testing.expectEqual(DroopBucket.severe_300_500mv, hist.record(.vsys_2s, 7_400, 7_020));
    try std.testing.expectEqual(DroopBucket.brownout_ge_500mv, hist.record(.vsys_2s, 7_400, 6_800));

    try std.testing.expectEqual(@as(u32, 1), hist.totalBrownouts());
    try std.testing.expectEqual(@as(u16, 600), hist.rails[@backingInt(RailId.vsys_2s)].worst_droop_mv);
    try std.testing.expectEqual(@as(u16, 6_800), hist.rails[@backingInt(RailId.vsys_2s)].min_measured_mv);
}

test "thermal_telemetry handles huge u64 timestamp jumps and negative max_budget_mcs without overflow" {
    var ring = ZoneTrendRing(4){};
    try ring.push(1, 30_000);
    try ring.push(std.math.maxInt(u64) - 10, 40_000);
    _ = ring.slopeMcPerMinute();
    _ = ring.predictTempMc(60);
    var tracker = SkinThrottleTracker.init(.{ .max_budget_mcs = -100 });
    const s1 = try tracker.update(1, 41_000);
    try std.testing.expectEqual(@as(u8, 0), s1.budget_remaining_pct);
    const s2 = try tracker.update(std.math.maxInt(u64), 45_000);
    try std.testing.expectEqual(ThrottleLevel.charge_suspend, s2.level);
    var tracker2 = SkinThrottleTracker.init(.{ .max_budget_mcs = std.math.maxInt(i64) });
    _ = try tracker2.update(1, 40_000);
    const s3 = try tracker2.update(std.math.maxInt(u64) - 1, 44_000);
    try std.testing.expect(s3.budget_remaining_pct <= 100);
}

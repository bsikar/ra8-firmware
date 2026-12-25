//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap monotonic boot-stage timing ledger, CRC-32 `'BMR1'` reset-reason
//! NVM counters, and watchdog-margin health scorer for RA8P1 firmware.

const std = @import("std");

pub const Error = error{
    NonMonotonicTimestamp,
    StageNotStarted,
    StageAlreadyStarted,
    StageAlreadyFinished,
    BufferTooSmall,
    BadMagic,
    UnsupportedVersion,
    Truncated,
    CrcMismatch,
    InvalidReason,
    InvalidTimeout,
};

pub const BootStage = enum(u8) {
    rom_to_reset_handler = 0,
    clocks_and_sdram = 1,
    trustzone_and_mpu = 2,
    power_rails_and_pmic = 3,
    storage_and_ospi = 4,
    display_and_epd = 5,
    audio_cpu1_ipc = 6,
    services_and_shell = 7,
};

pub const stage_count: usize = 8;

pub const StageTiming = struct {
    started: bool = false,
    finished: bool = false,
    start_us: u64 = 0,
    end_us: u64 = 0,
    duration_us: u64 = 0,
};

/// Monotonic boot-stage timing ledger tracking start/end microsecond timestamps.
pub const BootTimingLedger = struct {
    stages: [stage_count]StageTiming = @splat(.{}),
    last_timestamp_us: u64 = 0,
    has_timestamp: bool = false,
    boot_start_us: u64 = 0,

    pub fn beginStage(self: *BootTimingLedger, stage: BootStage, timestamp_us: u64) Error!void {
        if (self.has_timestamp and timestamp_us < self.last_timestamp_us) {
            return error.NonMonotonicTimestamp;
        }
        const idx = @backingInt(stage);
        if (self.stages[idx].started) return error.StageAlreadyStarted;
        if (!self.has_timestamp) {
            self.boot_start_us = timestamp_us;
            self.has_timestamp = true;
        }
        self.stages[idx].started = true;
        self.stages[idx].start_us = timestamp_us;
        self.last_timestamp_us = timestamp_us;
    }

    pub fn endStage(self: *BootTimingLedger, stage: BootStage, timestamp_us: u64) Error!u64 {
        if (self.has_timestamp and timestamp_us < self.last_timestamp_us) {
            return error.NonMonotonicTimestamp;
        }
        const idx = @backingInt(stage);
        var st = &self.stages[idx];
        if (!st.started) return error.StageNotStarted;
        if (st.finished) return error.StageAlreadyFinished;
        if (timestamp_us < st.start_us) return error.NonMonotonicTimestamp;

        st.end_us = timestamp_us;
        st.duration_us = timestamp_us - st.start_us;
        st.finished = true;
        self.last_timestamp_us = timestamp_us;
        return st.duration_us;
    }

    pub fn completedCount(self: *const BootTimingLedger) usize {
        var n: usize = 0;
        for (&self.stages) |*s| {
            if (s.finished) n += 1;
        }
        return n;
    }

    pub fn totalBootTimeUs(self: *const BootTimingLedger) u64 {
        if (!self.has_timestamp) return 0;
        return self.last_timestamp_us - self.boot_start_us;
    }

    pub fn slowestStage(self: *const BootTimingLedger) ?struct { stage: BootStage, duration_us: u64 } {
        var best: ?BootStage = null;
        var best_dur: u64 = 0;
        for (&self.stages, 0..) |*s, idx| {
            if (s.finished and (best == null or s.duration_us > best_dur)) {
                best = @fromBackingInt(@intCast(idx));
                best_dur = s.duration_us;
            }
        }
        const b = best orelse return null;
        return .{ .stage = b, .duration_us = best_dur };
    }

    pub fn exceedsBudget(self: *const BootTimingLedger, budget_us: u64) bool {
        return self.totalBootTimeUs() > budget_us;
    }
};

pub const ResetReason = enum(u8) {
    power_on = 0,
    pin_reset = 1,
    software_reboot = 2,
    independent_watchdog = 3,
    window_watchdog = 4,
    brownout_lvd = 5,
    hard_fault_panic = 6,
    thermal_shutdown = 7,

    pub fn fromByte(raw: u8) ?ResetReason {
        return switch (raw) {
            0 => .power_on,
            1 => .pin_reset,
            2 => .software_reboot,
            3 => .independent_watchdog,
            4 => .window_watchdog,
            5 => .brownout_lvd,
            6 => .hard_fault_panic,
            7 => .thermal_shutdown,
            else => null,
        };
    }

    pub fn isAbnormal(self: ResetReason) bool {
        return switch (self) {
            .power_on, .pin_reset, .software_reboot => false,
            .independent_watchdog,
            .window_watchdog,
            .brownout_lvd,
            .hard_fault_panic,
            .thermal_shutdown,
            => true,
        };
    }
};

pub const reset_reason_count: usize = 8;
pub const reset_nvm_magic: u32 = 0x3152_4D42; // "BMR1" LE
pub const reset_nvm_version: u16 = 1;
pub const reset_nvm_bytes: usize = 56;

/// Persistent CRC-32 `'BMR1'` reset-reason counter ledger (56 bytes LE).
pub const ResetReasonCounters = struct {
    counts: [reset_reason_count]u32 = @splat(0),
    total_boots: u32 = 0,
    last_reason: ResetReason = .power_on,
    consecutive_abnormal: u8 = 0,
    last_boot_duration_us: u32 = 0,

    pub fn recordBoot(self: *ResetReasonCounters, reason: ResetReason, boot_duration_us: u32) void {
        self.counts[@backingInt(reason)] +|= 1;
        self.total_boots +|= 1;
        self.last_reason = reason;
        self.last_boot_duration_us = boot_duration_us;
        if (reason.isAbnormal()) {
            self.consecutive_abnormal = self.consecutive_abnormal +| 1;
        } else {
            self.consecutive_abnormal = 0;
        }
    }

    pub fn abnormalTotal(self: *const ResetReasonCounters) u32 {
        var sum: u32 = 0;
        for (0..reset_reason_count) |i| {
            const r: ResetReason = @fromBackingInt(@intCast(i));
            if (r.isAbnormal()) sum +|= self.counts[i];
        }
        return sum;
    }

    pub fn shouldEnterSafeMode(self: *const ResetReasonCounters, threshold: u8) bool {
        return threshold > 0 and self.consecutive_abnormal >= threshold;
    }

    pub fn encode(self: *const ResetReasonCounters, out: *[reset_nvm_bytes]u8) void {
        @memset(out, 0);
        std.mem.writeInt(u32, out[0..4], reset_nvm_magic, .little);
        std.mem.writeInt(u16, out[4..6], reset_nvm_version, .little);
        out[6] = @backingInt(self.last_reason);
        out[7] = self.consecutive_abnormal;
        std.mem.writeInt(u32, out[8..12], self.total_boots, .little);
        std.mem.writeInt(u32, out[12..16], self.last_boot_duration_us, .little);
        for (0..reset_reason_count) |i| {
            const off = 16 + i * 4;
            std.mem.writeInt(u32, out[off..][0..4], self.counts[i], .little);
        }
        std.mem.writeInt(u32, out[48..52], 0, .little);
        const crc = std.hash.Crc32.hash(out[0..52]);
        std.mem.writeInt(u32, out[52..56], crc, .little);
    }

    pub fn decode(raw: []const u8) Error!ResetReasonCounters {
        if (raw.len < reset_nvm_bytes) return error.Truncated;
        const magic = std.mem.readInt(u32, raw[0..4], .little);
        if (magic != reset_nvm_magic) return error.BadMagic;
        const version = std.mem.readInt(u16, raw[4..6], .little);
        if (version != reset_nvm_version) return error.UnsupportedVersion;

        const stored_crc = std.mem.readInt(u32, raw[52..56], .little);
        const calc_crc = std.hash.Crc32.hash(raw[0..52]);
        if (stored_crc != calc_crc) return error.CrcMismatch;

        const last_reason = ResetReason.fromByte(raw[6]) orelse return error.InvalidReason;
        var out = ResetReasonCounters{
            .last_reason = last_reason,
            .consecutive_abnormal = raw[7],
            .total_boots = std.mem.readInt(u32, raw[8..12], .little),
            .last_boot_duration_us = std.mem.readInt(u32, raw[12..16], .little),
        };
        for (0..reset_reason_count) |i| {
            const off = 16 + i * 4;
            out.counts[i] = std.mem.readInt(u32, raw[off..][0..4], .little);
        }
        return out;
    }
};

pub const HealthGrade = enum(u8) {
    healthy = 0,
    degraded = 1,
    critical = 2,
};

pub const WatchdogHealth = struct {
    score_0_100: u8,
    grade: HealthGrade,
    min_margin_permille: u16,
    avg_margin_permille: u16,
    worst_elapsed_ms: u32,
    late_feeds: u32,
    missed_deadlines: u32,
};

/// Tracks IWDT/WDT feed headroom and computes a deterministic 0..100 health score.
pub const WatchdogMarginScorer = struct {
    timeout_ms: u32,
    late_margin_permille: u16 = 200, // < 20% headroom counts as a late feed
    total_feeds: u32 = 0,
    late_feeds: u32 = 0,
    missed_deadlines: u32 = 0,
    worst_elapsed_ms: u32 = 0,
    min_margin_permille: u16 = 1000,
    sum_margin_permille: u64 = 0,

    pub fn init(timeout_ms: u32) Error!WatchdogMarginScorer {
        if (timeout_ms == 0) return error.InvalidTimeout;
        return .{ .timeout_ms = timeout_ms };
    }

    pub fn recordFeed(self: *WatchdogMarginScorer, elapsed_ms: u32) u16 {
        self.total_feeds +|= 1;
        if (elapsed_ms > self.worst_elapsed_ms) self.worst_elapsed_ms = elapsed_ms;

        const margin_permille: u16 = if (elapsed_ms >= self.timeout_ms) blk: {
            self.missed_deadlines +|= 1;
            self.late_feeds +|= 1;
            break :blk 0;
        } else blk: {
            const rem: u64 = @as(u64, self.timeout_ms - elapsed_ms);
            const m: u16 = @intCast((rem * 1000) / @as(u64, self.timeout_ms));
            if (m < self.late_margin_permille) self.late_feeds +|= 1;
            break :blk m;
        };

        if (margin_permille < self.min_margin_permille) self.min_margin_permille = margin_permille;
        if (self.total_feeds < std.math.maxInt(u32)) {
            self.sum_margin_permille +|= margin_permille;
        }
        return margin_permille;
    }

    pub fn health(self: *const WatchdogMarginScorer) WatchdogHealth {
        if (self.total_feeds == 0) {
            return .{
                .score_0_100 = 100,
                .grade = .healthy,
                .min_margin_permille = 1000,
                .avg_margin_permille = 1000,
                .worst_elapsed_ms = 0,
                .late_feeds = 0,
                .missed_deadlines = 0,
            };
        }

        const avg: u16 = @intCast(@min(self.sum_margin_permille / @as(u64, self.total_feeds), 1000));
        // Weighted integer score: 80% average margin + 20% worst-case min margin,
        // minus penalties for late feeds (-5 each, max -30) and missed deadlines (-40 each).
        const base: i32 = @intCast((@as(u32, avg) * 80 + @as(u32, self.min_margin_permille) * 20) / 1000);
        const late_pen: i32 = @intCast(@min(self.late_feeds *| 5, 30));
        const miss_pen: i32 = @intCast(@min(self.missed_deadlines *| 40, 100));
        const score: u8 = @intCast(std.math.clamp(base - late_pen - miss_pen, 0, 100));

        const grade: HealthGrade = if (self.missed_deadlines > 0 or score < 40)
            .critical
        else if (self.late_feeds > 0 or score < 75)
            .degraded
        else
            .healthy;

        return .{
            .score_0_100 = score,
            .grade = grade,
            .min_margin_permille = self.min_margin_permille,
            .avg_margin_permille = avg,
            .worst_elapsed_ms = self.worst_elapsed_ms,
            .late_feeds = self.late_feeds,
            .missed_deadlines = self.missed_deadlines,
        };
    }
};

test "BootTimingLedger enforces monotonic stage order and identifies slowest stage" {
    var ledger = BootTimingLedger{};
    try ledger.beginStage(.rom_to_reset_handler, 0);
    _ = try ledger.endStage(.rom_to_reset_handler, 12_000);

    try ledger.beginStage(.clocks_and_sdram, 12_000);
    _ = try ledger.endStage(.clocks_and_sdram, 55_000);

    try ledger.beginStage(.display_and_epd, 55_000);
    _ = try ledger.endStage(.display_and_epd, 215_000);

    try std.testing.expectEqual(@as(usize, 3), ledger.completedCount());
    try std.testing.expectEqual(@as(u64, 215_000), ledger.totalBootTimeUs());
    try std.testing.expect(!ledger.exceedsBudget(500_000));
    try std.testing.expect(ledger.exceedsBudget(200_000));

    const slow = ledger.slowestStage().?;
    try std.testing.expectEqual(BootStage.display_and_epd, slow.stage);
    try std.testing.expectEqual(@as(u64, 160_000), slow.duration_us);

    // Non-monotonic timestamp and duplicate stage start rejected.
    try std.testing.expectError(error.NonMonotonicTimestamp, ledger.beginStage(.audio_cpu1_ipc, 210_000));
    try std.testing.expectError(error.StageAlreadyStarted, ledger.beginStage(.clocks_and_sdram, 220_000));
}

test "ResetReasonCounters CRC-32 BMR1 codec tracks abnormal streak and Safe Mode trigger" {
    var ctr = ResetReasonCounters{};
    ctr.recordBoot(.power_on, 240_000);
    try std.testing.expect(!ctr.shouldEnterSafeMode(3));

    ctr.recordBoot(.independent_watchdog, 260_000);
    ctr.recordBoot(.brownout_lvd, 190_000);
    ctr.recordBoot(.hard_fault_panic, 120_000);
    try std.testing.expectEqual(@as(u8, 3), ctr.consecutive_abnormal);
    try std.testing.expectEqual(@as(u32, 3), ctr.abnormalTotal());
    try std.testing.expect(ctr.shouldEnterSafeMode(3));

    var nvm: [reset_nvm_bytes]u8 = undefined;
    ctr.encode(&nvm);
    try std.testing.expectEqualStrings("BMR1", nvm[0..4]);

    var restored = try ResetReasonCounters.decode(&nvm);
    try std.testing.expectEqual(@as(u32, 4), restored.total_boots);
    try std.testing.expectEqual(ResetReason.hard_fault_panic, restored.last_reason);
    try std.testing.expectEqual(@as(u8, 3), restored.consecutive_abnormal);

    // Clean reboot clears consecutive abnormal streak.
    restored.recordBoot(.software_reboot, 210_000);
    try std.testing.expectEqual(@as(u8, 0), restored.consecutive_abnormal);
    try std.testing.expect(!restored.shouldEnterSafeMode(3));

    // Bit-flip detected by CRC-32.
    nvm[20] ^= 0x80;
    try std.testing.expectError(error.CrcMismatch, ResetReasonCounters.decode(&nvm));
}

test "WatchdogMarginScorer grades healthy, degraded, and critical feed headroom" {
    var wdt = try WatchdogMarginScorer.init(4_000);
    try std.testing.expectEqual(@as(u16, 750), wdt.recordFeed(1_000));
    try std.testing.expectEqual(@as(u16, 800), wdt.recordFeed(800));
    const h1 = wdt.health();
    try std.testing.expectEqual(HealthGrade.healthy, h1.grade);
    try std.testing.expect(h1.score_0_100 >= 75);

    // Late feed (3_500 / 4_000 ms = 12.5% margin < 20%) degrades health.
    try std.testing.expectEqual(@as(u16, 125), wdt.recordFeed(3_500));
    const h2 = wdt.health();
    try std.testing.expectEqual(HealthGrade.degraded, h2.grade);
    try std.testing.expectEqual(@as(u32, 1), h2.late_feeds);

    // Missed deadline (>= 4_000 ms) marks critical.
    try std.testing.expectEqual(@as(u16, 0), wdt.recordFeed(4_200));
    const h3 = wdt.health();
    try std.testing.expectEqual(HealthGrade.critical, h3.grade);
    try std.testing.expectEqual(@as(u32, 1), h3.missed_deadlines);
}

test "WatchdogMarginScorer remains bounded when total_feeds saturates at maxInt(u32)" {
    var scorer = try WatchdogMarginScorer.init(4_000);
    scorer.total_feeds = std.math.maxInt(u32);
    scorer.sum_margin_permille = @as(u64, std.math.maxInt(u32)) * 1000;
    _ = scorer.recordFeed(500);
    const h = scorer.health();
    try std.testing.expect(h.avg_margin_permille <= 1000);
    try std.testing.expect(h.score_0_100 <= 100);
}

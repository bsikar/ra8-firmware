//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Battery, thermal, Wi-Fi wake, and high-rate audio (DSD512) aware sync
//! scheduler gate. Keeps bulk OPDS downloads off low batteries and hot
//! thermals, eliminates background radio bursts during DSD512 playback, and
//! batches small KOSync deltas onto Wi-Fi wakeups.

const std = @import("std");

/// Mirrors `fw_drv_power.tmp1075` thermal tiers with zero external dependencies.
pub const ThermalTier = enum(u8) {
    normal = 0,
    warm_throttle = 1,
    hot_disable_desktop_amp = 2,
    critical_shutdown = 3,
};

/// Active audio workload on CPU1/DAC subsystem.
pub const AudioWorkload = enum(u8) {
    idle = 0,
    pcm_standard = 1,
    pcm_hires = 2,
    dsd_low = 3,
    dsd256 = 4,
    dsd512 = 5,

    pub fn blocksBackgroundBursts(self: AudioWorkload) bool {
        return self == .dsd512;
    }
};

pub const SyncJobKind = enum(u8) {
    kosync_delta = 0,
    annotation_backup = 1,
    stats_upload = 2,
    opds_catalog_refresh = 3,
    opds_bulk_download = 4,

    pub fn isSmallDelta(self: SyncJobKind) bool {
        return switch (self) {
            .kosync_delta, .annotation_backup, .stats_upload => true,
            .opds_catalog_refresh, .opds_bulk_download => false,
        };
    }

    pub fn isBulk(self: SyncJobKind) bool {
        return self == .opds_bulk_download;
    }
};

pub const SystemState = struct {
    battery_pct: u8 = 100,
    on_external_power: bool = false,
    thermal: ThermalTier = .normal,
    audio: AudioWorkload = .idle,
    wifi_connected: bool = false,
    wifi_just_woke: bool = false,
    user_initiated: bool = false,
    pending_kosync_deltas: u16 = 0,
    now_ms: u64 = 0,
};

pub const SchedulerConfig = struct {
    /// Defer bulk OPDS downloads below 20% battery when not on external power.
    min_battery_bulk_pct: u8 = 20,
    /// Defer non-urgent background sync below 10% battery when not charging.
    min_battery_background_pct: u8 = 10,
    /// Minimum coalesced KOSync deltas to flush immediately outside Wi-Fi wake.
    kosync_batch_min_count: u16 = 3,
    /// Maximum wait before flushing even 1 pending KOSync delta on active Wi-Fi.
    kosync_batch_max_wait_ms: u64 = 30_000,
    /// Maximum entries dispatched in one radio-wake batch.
    max_batch_items: u8 = 8,
    /// Cooldown between non-wake background bursts.
    burst_cooldown_ms: u64 = 15_000,
};

pub const GateAction = enum(u8) {
    run_now = 0,
    run_batched = 1,
    defer_job = 2,
};

pub const GateReason = enum(u8) {
    allowed = 0,
    wifi_wake_batch = 1,
    no_wifi = 2,
    low_battery_bulk_deferred = 3,
    low_battery_background_deferred = 4,
    thermal_warm_bulk_deferred = 5,
    thermal_hot_deferred = 6,
    thermal_critical_blocked = 7,
    dsd512_audio_protected = 8,
    waiting_for_batch_window = 9,
    burst_cooldown = 10,
};

pub const GateDecision = struct {
    action: GateAction,
    reason: GateReason,
    recommended_batch_limit: u8 = 1,
    retry_after_ms: u64 = 0,
};

pub const SyncScheduler = struct {
    cfg: SchedulerConfig = .{},
    last_flush_ms: u64 = 0,
    has_flushed: bool = false,
    deferred_count: u32 = 0,
    batched_flushes: u32 = 0,

    pub fn init(cfg: SchedulerConfig) SyncScheduler {
        return .{ .cfg = cfg };
    }

    pub fn recordFlush(self: *SyncScheduler, now_ms: u64, was_batched: bool) void {
        self.last_flush_ms = now_ms;
        self.has_flushed = true;
        if (was_batched) self.batched_flushes +|= 1;
    }

    /// Evaluates whether `job` should run immediately, run as a Wi-Fi wake batch,
    /// or be deferred based on battery, thermal, DSD512 audio, and batching state.
    pub fn evaluate(self: *SyncScheduler, job: SyncJobKind, st: SystemState) GateDecision {
        if (!st.wifi_connected) {
            return self.deferWith(.no_wifi, 30_000);
        }

        // Critical thermal blocks ALL network/radio activity unconditionally.
        if (st.thermal == .critical_shutdown) {
            return self.deferWith(.thermal_critical_blocked, 120_000);
        }

        // Protect DSD512 audio playback from background Wi-Fi/DMA bursts and bulk transfers.
        if (st.audio.blocksBackgroundBursts()) {
            if (!st.user_initiated or job.isBulk()) {
                return self.deferWith(.dsd512_audio_protected, 60_000);
            }
        }

        // Thermal gating: hot blocks bulk & background; warm defers bulk OPDS downloads.
        if (st.thermal == .hot_disable_desktop_amp) {
            if (job.isBulk() or !st.user_initiated) {
                return self.deferWith(.thermal_hot_deferred, 90_000);
            }
        } else if (st.thermal == .warm_throttle and job.isBulk()) {
            return self.deferWith(.thermal_warm_bulk_deferred, 60_000);
        }

        // Battery gating (bypassed when on external USB-C PD power).
        if (!st.on_external_power) {
            if (job.isBulk() and st.battery_pct < self.cfg.min_battery_bulk_pct) {
                return self.deferWith(.low_battery_bulk_deferred, 300_000);
            }
            if (!st.user_initiated and st.battery_pct < self.cfg.min_battery_background_pct) {
                return self.deferWith(.low_battery_background_deferred, 180_000);
            }
        }

        // Small KOSync / annotation deltas batch aggressively on Wi-Fi wake.
        if (job.isSmallDelta()) {
            const batch_n: u8 = @intCast(@min(
                @max(st.pending_kosync_deltas, 1),
                @as(u16, @max(self.cfg.max_batch_items, 1)),
            ));

            if (st.wifi_just_woke) {
                return .{
                    .action = .run_batched,
                    .reason = .wifi_wake_batch,
                    .recommended_batch_limit = batch_n,
                    .retry_after_ms = 0,
                };
            }

            if (st.user_initiated) {
                return .{
                    .action = .run_batched,
                    .reason = .allowed,
                    .recommended_batch_limit = batch_n,
                    .retry_after_ms = 0,
                };
            }

            const elapsed = if (self.has_flushed) st.now_ms -| self.last_flush_ms else self.cfg.kosync_batch_max_wait_ms;
            if (st.pending_kosync_deltas >= self.cfg.kosync_batch_min_count) {
                if (self.has_flushed and elapsed < self.cfg.burst_cooldown_ms) {
                    return self.deferWith(.burst_cooldown, self.cfg.burst_cooldown_ms - elapsed);
                }
                return .{
                    .action = .run_batched,
                    .reason = .allowed,
                    .recommended_batch_limit = batch_n,
                    .retry_after_ms = 0,
                };
            }

            if (elapsed < self.cfg.kosync_batch_max_wait_ms) {
                return self.deferWith(.waiting_for_batch_window, self.cfg.kosync_batch_max_wait_ms - elapsed);
            }

            return .{
                .action = .run_batched,
                .reason = .allowed,
                .recommended_batch_limit = batch_n,
                .retry_after_ms = 0,
            };
        }

        return .{
            .action = .run_now,
            .reason = .allowed,
            .recommended_batch_limit = 1,
            .retry_after_ms = 0,
        };
    }

    fn deferWith(self: *SyncScheduler, reason: GateReason, retry_after_ms: u64) GateDecision {
        self.deferred_count +|= 1;
        return .{
            .action = .defer_job,
            .reason = reason,
            .recommended_batch_limit = 0,
            .retry_after_ms = retry_after_ms,
        };
    }
};

test "SyncScheduler defers bulk OPDS below 20% battery and on warm/hot thermals" {
    var sched = SyncScheduler.init(.{});

    // 19% battery on battery power -> defer bulk OPDS.
    const d_low = sched.evaluate(.opds_bulk_download, .{
        .battery_pct = 19,
        .on_external_power = false,
        .wifi_connected = true,
    });
    try std.testing.expectEqual(GateAction.defer_job, d_low.action);
    try std.testing.expectEqual(GateReason.low_battery_bulk_deferred, d_low.reason);

    // Same 19% battery but plugged into USB-C PD -> allowed.
    const d_chg = sched.evaluate(.opds_bulk_download, .{
        .battery_pct = 19,
        .on_external_power = true,
        .wifi_connected = true,
    });
    try std.testing.expectEqual(GateAction.run_now, d_chg.action);

    // Warm thermal defers bulk OPDS but permits small KOSync delta on Wi-Fi wake.
    const d_warm_bulk = sched.evaluate(.opds_bulk_download, .{
        .battery_pct = 85,
        .thermal = .warm_throttle,
        .wifi_connected = true,
    });
    try std.testing.expectEqual(GateAction.defer_job, d_warm_bulk.action);
    try std.testing.expectEqual(GateReason.thermal_warm_bulk_deferred, d_warm_bulk.reason);

    const d_warm_delta = sched.evaluate(.kosync_delta, .{
        .battery_pct = 85,
        .thermal = .warm_throttle,
        .wifi_connected = true,
        .wifi_just_woke = true,
        .pending_kosync_deltas = 4,
    });
    try std.testing.expectEqual(GateAction.run_batched, d_warm_delta.action);
    try std.testing.expectEqual(GateReason.wifi_wake_batch, d_warm_delta.reason);
    try std.testing.expectEqual(@as(u8, 4), d_warm_delta.recommended_batch_limit);

    // Critical thermal blocks even user-initiated sync.
    const d_crit = sched.evaluate(.kosync_delta, .{
        .battery_pct = 100,
        .on_external_power = true,
        .thermal = .critical_shutdown,
        .wifi_connected = true,
        .user_initiated = true,
    });
    try std.testing.expectEqual(GateAction.defer_job, d_crit.action);
    try std.testing.expectEqual(GateReason.thermal_critical_blocked, d_crit.reason);
}

test "SyncScheduler skips background bursts during DSD512 playback and batches on Wi-Fi wake" {
    var sched = SyncScheduler.init(.{});

    // Background KOSync and bulk OPDS both deferred during DSD512 playback.
    const d_dsd_bg = sched.evaluate(.kosync_delta, .{
        .battery_pct = 90,
        .audio = .dsd512,
        .wifi_connected = true,
        .wifi_just_woke = true,
        .pending_kosync_deltas = 5,
    });
    try std.testing.expectEqual(GateAction.defer_job, d_dsd_bg.action);
    try std.testing.expectEqual(GateReason.dsd512_audio_protected, d_dsd_bg.reason);

    // Standard PCM audio does NOT block Wi-Fi wake KOSync batching.
    const d_pcm = sched.evaluate(.kosync_delta, .{
        .battery_pct = 90,
        .audio = .pcm_standard,
        .wifi_connected = true,
        .wifi_just_woke = true,
        .pending_kosync_deltas = 6,
    });
    try std.testing.expectEqual(GateAction.run_batched, d_pcm.action);
    try std.testing.expectEqual(@as(u8, 6), d_pcm.recommended_batch_limit);

    // After flushing at t=10s, a single delta at t=15s waits for batch window;
    // at t=45s (> 30s max_wait), it flushes.
    sched.recordFlush(10_000, true);
    const d_wait = sched.evaluate(.kosync_delta, .{
        .battery_pct = 90,
        .wifi_connected = true,
        .pending_kosync_deltas = 1,
        .now_ms = 15_000,
    });
    try std.testing.expectEqual(GateAction.defer_job, d_wait.action);
    try std.testing.expectEqual(GateReason.waiting_for_batch_window, d_wait.reason);

    const d_due = sched.evaluate(.kosync_delta, .{
        .battery_pct = 90,
        .wifi_connected = true,
        .pending_kosync_deltas = 1,
        .now_ms = 45_000,
    });
    try std.testing.expectEqual(GateAction.run_batched, d_due.action);
}

test "SyncScheduler clamps zero max_batch_items to 1 and saturates flush counters" {
    var sched = SyncScheduler.init(.{ .max_batch_items = 0 });
    sched.deferred_count = std.math.maxInt(u32);
    sched.batched_flushes = std.math.maxInt(u32);
    const d_off = sched.evaluate(.kosync_delta, .{ .wifi_connected = false });
    try std.testing.expectEqual(GateAction.defer_job, d_off.action);
    try std.testing.expectEqual(std.math.maxInt(u32), sched.deferred_count);
    const d_wake = sched.evaluate(.kosync_delta, .{ .wifi_connected = true, .wifi_just_woke = true, .pending_kosync_deltas = 5 });
    try std.testing.expectEqual(GateAction.run_batched, d_wake.action);
    try std.testing.expectEqual(@as(u8, 1), d_wake.recommended_batch_limit);
    sched.recordFlush(1000, true);
    try std.testing.expectEqual(std.math.maxInt(u32), sched.batched_flushes);
}

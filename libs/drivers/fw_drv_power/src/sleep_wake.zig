//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deep-sleep wake-source priority arbitrator and Rev 1.1 sleep leak-budget
//! checker. Ensures deterministic wake-IRQ resolution, pocket-lockout &
//! ultra-low-battery wake masking, per-source wake-storm suppression (never
//! masking critical faults or power button), and strict pre-sleep auditing of
//! active rails from `PowerTreeSequencer` against standby microampere budgets.

const std = @import("std");
const power_tree = @import("power_tree.zig");
const power_budget = @import("power_budget.zig");
const mock = @import("mock.zig");
const ltc2954 = @import("ltc2954.zig");

pub const Error = error{
    InvalidConfig,
};

/// Ordered wake sources from highest priority (`0`) to lowest (`9`).
pub const WakeSource = enum(u4) {
    critical_fault = 0,
    power_button = 1,
    usb_pd_attach = 2,
    hall_cover_open = 3,
    rtc_alarm = 4,
    fuel_gauge_alert = 5,
    audio_dac_request = 6,
    wifi_wowlan = 7,
    accelerometer_tap = 8,
    touch_irq = 9,

    pub const count: usize = 10;

    pub fn bit(self: WakeSource) u16 {
        return @as(u16, 1) << @backingInt(self);
    }

    pub fn isNonMaskable(self: WakeSource) bool {
        return self == .critical_fault or self == .power_button;
    }
};

pub const WakeMask = packed struct(u16) {
    critical_fault: bool = false,
    power_button: bool = false,
    usb_pd_attach: bool = false,
    hall_cover_open: bool = false,
    rtc_alarm: bool = false,
    fuel_gauge_alert: bool = false,
    audio_dac_request: bool = false,
    wifi_wowlan: bool = false,
    accelerometer_tap: bool = false,
    touch_irq: bool = false,
    _reserved: u6 = 0,

    pub const none: WakeMask = .{};

    pub fn raw(self: WakeMask) u16 {
        return @bitCast(self);
    }

    pub fn fromRaw(bits: u16) WakeMask {
        return @bitCast(bits & 0x03FF);
    }

    pub fn contains(self: WakeMask, src: WakeSource) bool {
        return (self.raw() & src.bit()) != 0;
    }

    pub fn with(self: WakeMask, src: WakeSource) WakeMask {
        return fromRaw(self.raw() | src.bit());
    }

    pub fn without(self: WakeMask, src: WakeSource) WakeMask {
        return fromRaw(self.raw() & ~src.bit());
    }

    pub fn intersect(a: WakeMask, b: WakeMask) WakeMask {
        return fromRaw(a.raw() & b.raw());
    }

    pub fn countSet(self: WakeMask) u8 {
        return @popCount(self.raw() & 0x03FF);
    }
};

pub const SleepProfile = enum(u8) {
    light_idle,
    eink_standby,
    deep_sleep,
    ultra_low_battery_sleep,

    pub fn defaultAllowedMask(self: SleepProfile) WakeMask {
        return switch (self) {
            .light_idle => WakeMask.fromRaw(0x03FF),
            .eink_standby => .{
                .critical_fault = true,
                .power_button = true,
                .usb_pd_attach = true,
                .hall_cover_open = true,
                .rtc_alarm = true,
                .fuel_gauge_alert = true,
                .audio_dac_request = true,
                .touch_irq = true,
            },
            .deep_sleep => .{
                .critical_fault = true,
                .power_button = true,
                .usb_pd_attach = true,
                .hall_cover_open = true,
                .rtc_alarm = true,
                .fuel_gauge_alert = true,
            },
            .ultra_low_battery_sleep => .{
                .critical_fault = true,
                .power_button = true,
                .usb_pd_attach = true,
            },
        };
    }

    /// Maximum allowed total system standby leakage current in microamperes (uA).
    pub fn leakBudgetUa(self: SleepProfile) u32 {
        return switch (self) {
            .light_idle => 25_000,
            .eink_standby => 5_000,
            .deep_sleep => 2_000,
            .ultra_low_battery_sleep => 1_200,
        };
    }
};

pub const ArbitratorConfig = struct {
    /// Sliding window for wake-storm detection per source (ms).
    storm_window_ms: u32 = 60_000,
    /// Maximum allowed wakes per non-critical source inside `storm_window_ms`.
    max_wakes_per_window: u8 = 5,
    /// Duration a storm-throttled source remains masked (ms).
    storm_cooldown_ms: u32 = 300_000,
    /// SoC threshold (%) below which sleep automatically clamps to ultra-low-battery mask.
    ultra_low_soc_pct: u8 = 5,

    pub fn validate(self: ArbitratorConfig) Error!void {
        if (self.storm_window_ms == 0 or self.max_wakes_per_window == 0 or self.storm_cooldown_ms == 0) {
            return Error.InvalidConfig;
        }
        if (self.ultra_low_soc_pct > 25) return Error.InvalidConfig;
    }
};

pub const ArbitrationResult = struct {
    winner: ?WakeSource,
    permitted_pending: WakeMask,
    suppressed_pending: WakeMask,
    storm_triggered: bool,
    effective_mask: WakeMask,
};

const StormTracker = struct {
    window_start_ms: u64 = 0,
    count: u8 = 0,
    muted_until_ms: u64 = 0,
};

/// Deterministic wake-source priority arbitrator with storm suppression.
pub const WakeArbitrator = struct {
    cfg: ArbitratorConfig,
    trackers: [WakeSource.count]StormTracker = @splat(.{}),
    last_timestamp_ms: u64 = 0,
    total_wakes_accepted: u32 = 0,
    total_storms_suppressed: u32 = 0,

    pub fn init(cfg: ArbitratorConfig) Error!WakeArbitrator {
        try cfg.validate();
        return .{ .cfg = cfg };
    }

    /// Compute the effective hardware wake mask for entering `profile`.
    pub fn effectiveWakeMask(
        self: WakeArbitrator,
        now_ms: u64,
        profile: SleepProfile,
        soc_pct: u8,
        pocket_locked: bool,
        audio_active: bool,
    ) WakeMask {
        const eff_profile: SleepProfile = if (soc_pct <= self.cfg.ultra_low_soc_pct)
            .ultra_low_battery_sleep
        else
            profile;

        var mask = eff_profile.defaultAllowedMask();
        if (pocket_locked) {
            mask = mask.without(.touch_irq).without(.hall_cover_open);
        }
        if (audio_active and eff_profile != .ultra_low_battery_sleep) {
            mask = mask.with(.audio_dac_request);
        }

        // Apply active storm cooldowns (critical_fault & power_button are non-maskable).
        inline for (0..WakeSource.count) |idx| {
            const src: WakeSource = @fromBackingInt(@intCast(idx));
            if (!src.isNonMaskable() and self.trackers[idx].muted_until_ms > now_ms) {
                mask = mask.without(src);
            }
        }
        // Guarantee non-maskable safety wakes are always armed.
        return mask.with(.critical_fault).with(.power_button);
    }

    /// Arbitrate simultaneous pending wake IRQs at `timestamp_ms`.
    pub fn arbitrate(
        self: *WakeArbitrator,
        timestamp_ms: u64,
        pending: WakeMask,
        profile: SleepProfile,
        soc_pct: u8,
        pocket_locked: bool,
        audio_active: bool,
    ) ArbitrationResult {
        const now_ms = @max(self.last_timestamp_ms, timestamp_ms);
        self.last_timestamp_ms = now_ms;

        const eff_mask = self.effectiveWakeMask(now_ms, profile, soc_pct, pocket_locked, audio_active);
        const permitted = WakeMask.intersect(pending, eff_mask);
        const suppressed = WakeMask.fromRaw(pending.raw() & ~eff_mask.raw());

        var winner: ?WakeSource = null;
        inline for (0..WakeSource.count) |idx| {
            const src: WakeSource = @fromBackingInt(@intCast(idx));
            if (winner == null and permitted.contains(src)) {
                winner = src;
            }
        }

        var storm_triggered = false;
        if (winner) |w| {
            const idx = @backingInt(w);
            if (!w.isNonMaskable()) {
                var tr = &self.trackers[idx];
                if (tr.count == 0 or now_ms - tr.window_start_ms > self.cfg.storm_window_ms) {
                    tr.window_start_ms = now_ms;
                    tr.count = 1;
                } else {
                    tr.count +|= 1;
                }
                if (tr.count >= self.cfg.max_wakes_per_window) {
                    tr.muted_until_ms = now_ms +| self.cfg.storm_cooldown_ms;
                    storm_triggered = true;
                    self.total_storms_suppressed +|= 1;
                }
            }
            self.total_wakes_accepted +|= 1;
        }

        return .{
            .winner = winner,
            .permitted_pending = permitted,
            .suppressed_pending = suppressed,
            .storm_triggered = storm_triggered,
            .effective_mask = eff_mask,
        };
    }

    pub fn isSourceStormMuted(self: WakeArbitrator, src: WakeSource, now_ms: u64) bool {
        if (src.isNonMaskable()) return false;
        return self.trackers[@backingInt(src)].muted_until_ms > now_ms;
    }

    pub fn clearStormMutes(self: *WakeArbitrator) void {
        self.trackers = @splat(.{});
    }
};

/// Estimated quiescent/leakage draw (uA) of each Rev 1.1 power rail if left ON in sleep.
pub fn railSleepLeakageUa(id: power_tree.RailId) u32 {
    return switch (id) {
        // Core always-on / deep-sleep retention rails.
        .vsys => 180,
        .v3v3_aon => 120,
        .v3v3_sys => 260,
        .v3v3_mcu => 340,
        .v3v3_usb => 140,
        .v1v8_sys => 180,
        // External memory, storage & display rails.
        .v3v3_flash => 120,
        .v3v3_sd => 1_200,
        .v3v3_epd => 1_800,
        .v3v3_tp => 900,
        .epd_hv_rails => 4_500,
        .fl_led_strings => 15_000,
        // Wireless & host peripherals (forbidden in deep_sleep).
        .v3v3_radio => 18_000,
        .bt_vbat_in => 6_500,
        .v1v8_mipi_host => 2_200,
        .v0v9_xu316 => 4_000,
        .v5v0_periph => 12_000,
        .cam_3v3 => 9_500,
        // Audio analog & headphone amp rails (strictly forbidden in sleep).
        .v3v3_audio_dig => 1_800,
        .v5v5_audio_pre => 4_200,
        .vn5v5_audio_pre => 4_200,
        .v5v0_audio => 3_500,
        .vn5v0_audio => 3_500,
        .v12v0_hp => 45_000,
        .vn12v0_hp => 45_000,
    };
}

/// Returns true if `id` is permitted to remain energized during `profile`.
pub fn isRailAllowedInSleep(id: power_tree.RailId, profile: SleepProfile) bool {
    return switch (id) {
        .vsys, .v3v3_aon, .v3v3_sys, .v3v3_mcu, .v1v8_sys => true,
        .v3v3_usb, .v3v3_flash => profile != .ultra_low_battery_sleep,
        .v3v3_tp => profile == .light_idle or profile == .eink_standby,
        .v3v3_epd => profile == .light_idle,
        else => false,
    };
}

pub const LeakAuditReport = struct {
    allowed: bool,
    total_leak_ua: u32,
    budget_ua: u32,
    excess_ua: u32,
    battery_leak_mw: u32,
    /// Bitmask indexed by `@intFromEnum(power_tree.RailId)` of rails violating `profile`.
    offending_rail_mask: u32,
    offending_rail_count: u8,
    estimated_standby_hours: u32,
};

/// Audit all active rails in `seq` plus extra peripheral leakage before entering `profile`.
pub fn auditSleepLeakBudget(
    seq: power_tree.PowerTreeSequencer,
    profile: SleepProfile,
    extra_peripheral_ua: u32,
    remaining_cap_mah: u32,
    pack_mv: u16,
) LeakAuditReport {
    var total_ua: u32 = extra_peripheral_ua;
    var offending_mask: u32 = 0;
    var offending_count: u8 = 0;

    inline for (0..power_tree.rail_count) |idx| {
        const id: power_tree.RailId = @fromBackingInt(@intCast(idx));
        if (seq.isRailOn(id)) {
            total_ua +|= railSleepLeakageUa(id);
            if (!isRailAllowedInSleep(id, profile)) {
                offending_mask |= (@as(u32, 1) << @intCast(idx));
                offending_count +|= 1;
            }
        }
    }

    const budget_ua = profile.leakBudgetUa();
    const excess_ua = if (total_ua > budget_ua) total_ua - budget_ua else 0;
    const v_mv: u32 = if (pack_mv >= power_budget.limits.pack_min_mv) pack_mv else power_budget.limits.pack_nominal_mv;
    const leak_mw: u32 = @intCast((@as(u64, total_ua) * v_mv + 999_999) / 1_000_000);
    const standby_h: u32 = if (total_ua > 0)
        @intCast(@min(@as(u64, std.math.maxInt(u32)), (@as(u64, remaining_cap_mah) * 1000) / total_ua))
    else
        std.math.maxInt(u32);

    return .{
        .allowed = (offending_count == 0) and (total_ua <= budget_ua),
        .total_leak_ua = total_ua,
        .budget_ua = budget_ua,
        .excess_ua = excess_ua,
        .battery_leak_mw = leak_mw,
        .offending_rail_mask = offending_mask,
        .offending_rail_count = offending_count,
        .estimated_standby_hours = standby_h,
    };
}

test "sleep_wake: priority arbitration, pocket lockout, and ultra-low battery wake masking" {
    try std.testing.expectError(Error.InvalidConfig, WakeArbitrator.init(.{ .max_wakes_per_window = 0 }));

    var arb = try WakeArbitrator.init(.{});

    // Simultaneous touch + rtc + usb_pd_attach -> usb_pd_attach wins by priority.
    const pending = WakeMask.none.with(.touch_irq).with(.rtc_alarm).with(.usb_pd_attach);
    const r1 = arb.arbitrate(1000, pending, .eink_standby, 60, false, false);
    try std.testing.expectEqual(@as(?WakeSource, .usb_pd_attach), r1.winner);
    try std.testing.expectEqual(@as(u8, 3), r1.permitted_pending.countSet());

    // Pocket lockout suppresses touch_irq and hall_cover_open.
    const pocket_pend = WakeMask.none.with(.touch_irq).with(.hall_cover_open);
    const r2 = arb.arbitrate(2000, pocket_pend, .eink_standby, 60, true, false);
    try std.testing.expectEqual(@as(?WakeSource, null), r2.winner);
    try std.testing.expectEqual(@as(u8, 2), r2.suppressed_pending.countSet());

    // Ultra-low SoC (4%) blocks rtc_alarm & hall_cover_open, but keeps power_button.
    const low_pend = WakeMask.none.with(.rtc_alarm).with(.hall_cover_open);
    const r3 = arb.arbitrate(3000, low_pend, .deep_sleep, 4, false, false);
    try std.testing.expectEqual(@as(?WakeSource, null), r3.winner);

    const btn_pend = low_pend.with(.power_button);
    const r4 = arb.arbitrate(4000, btn_pend, .deep_sleep, 4, false, false);
    try std.testing.expectEqual(@as(?WakeSource, .power_button), r4.winner);
}

test "sleep_wake: storm suppression mutes chattering source but never masks critical_fault or power_button" {
    var arb = try WakeArbitrator.init(.{
        .storm_window_ms = 10_000,
        .max_wakes_per_window = 3,
        .storm_cooldown_ms = 60_000,
    });

    const touch_only = WakeMask.none.with(.touch_irq);
    _ = arb.arbitrate(1000, touch_only, .eink_standby, 70, false, false);
    _ = arb.arbitrate(2000, touch_only, .eink_standby, 70, false, false);
    const r3 = arb.arbitrate(3000, touch_only, .eink_standby, 70, false, false);
    try std.testing.expect(r3.storm_triggered);
    try std.testing.expect(arb.isSourceStormMuted(.touch_irq, 4000));

    // Subsequent touch wake during cooldown is suppressed.
    const r4 = arb.arbitrate(5000, touch_only, .eink_standby, 70, false, false);
    try std.testing.expectEqual(@as(?WakeSource, null), r4.winner);

    // Cooldown expires after 63_000 ms.
    const r5 = arb.arbitrate(65_000, touch_only, .eink_standby, 70, false, false);
    try std.testing.expectEqual(@as(?WakeSource, .touch_irq), r5.winner);

    // Critical fault is never storm-muted even across rapid bursts.
    const crit = WakeMask.none.with(.critical_fault);
    for (0..6) |i| {
        const rc = arb.arbitrate(70_000 + @as(u64, @intCast(i)) * 100, crit, .deep_sleep, 70, true, false);
        try std.testing.expectEqual(@as(?WakeSource, .critical_fault), rc.winner);
        try std.testing.expect(!rc.storm_triggered);
    }
}

test "sleep_wake: leak-budget checker catches forbidden rails and verifies clean deep_sleep" {
    var clk = mock.MockClock{};
    var pwr_btn = mock.MockGpio{ .level = .high };
    var pwr_kill = mock.MockGpio{ .level = .low };
    var pwr = try ltc2954.Ltc2954.init(pwr_btn.interface(), pwr_kill.interface(), clk.interface(), .{});
    var main_en = mock.MockGpio{};
    var wifi_en = mock.MockGpio{};

    var seq = power_tree.PowerTreeSequencer.init(.{
        .main_pwr_en = main_en.interface(),
        .wifi_pwr_en = wifi_en.interface(),
    }, clk.interface());

    try seq.bootCoreSequence(&pwr);
    // Core rails only -> well within 2000 uA deep_sleep budget.
    const clean = auditSleepLeakBudget(seq, .deep_sleep, 0, 3500, 7400);
    try std.testing.expect(clean.allowed);
    try std.testing.expectEqual(@as(u8, 0), clean.offending_rail_count);
    try std.testing.expect(clean.total_leak_ua <= 2000);
    try std.testing.expect(clean.estimated_standby_hours >= 1500);

    // Leaving Wi-Fi rail ON violates deep_sleep both by forbidden rail and uA budget.
    try seq.enableRail(.v3v3_radio);
    const dirty = auditSleepLeakBudget(seq, .deep_sleep, 0, 3500, 7400);
    try std.testing.expect(!dirty.allowed);
    try std.testing.expectEqual(@as(u8, 1), dirty.offending_rail_count);
    try std.testing.expect((dirty.offending_rail_mask & (@as(u32, 1) << @backingInt(power_tree.RailId.v3v3_radio))) != 0);
    try std.testing.expect(dirty.excess_ua > 0);
}

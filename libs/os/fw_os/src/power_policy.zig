//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! System power & thermal UX policy: inactivity dim -> screensaver -> sleep ->
//! deep-sleep wake-source routing (buttons, power, touch, USB, RTC, Hall cover),
//! low-battery nag overlay with hysteresis, and thermal frontlight auto-dimming.

const types = @import("types.zig");
const services_mod = @import("services.zig");

const FrontlightState = types.FrontlightState;
const PowerStatus = services_mod.PowerStatus;
const ThermalStatus = services_mod.ThermalStatus;
const ThermalState = services_mod.ThermalState;

pub const PowerMode = enum(u8) {
    active = 0,
    dimmed = 1,
    screensaver = 2,
    sleep = 3,
    deep_sleep = 4,
};

pub const WakeSource = enum(u8) {
    none = 0,
    power_button = 1,
    home_button = 2,
    page_buttons = 3,
    touch = 4,
    usb_vbus = 5,
    rtc_alarm = 6,
    hall_cover = 7,
};

pub const WakeMask = packed struct(u8) {
    power_button: bool = true,
    home_button: bool = false,
    page_buttons: bool = false,
    touch: bool = false,
    usb_vbus: bool = true,
    rtc_alarm: bool = true,
    hall_cover: bool = true,
    _reserved: bool = false,

    pub fn allows(self: WakeMask, src: WakeSource) bool {
        return switch (src) {
            .none => false,
            .power_button => self.power_button,
            .home_button => self.home_button,
            .page_buttons => self.page_buttons,
            .touch => self.touch,
            .usb_vbus => self.usb_vbus,
            .rtc_alarm => self.rtc_alarm,
            .hall_cover => self.hall_cover,
        };
    }

    pub const all_inputs: WakeMask = .{
        .power_button = true,
        .home_button = true,
        .page_buttons = true,
        .touch = true,
        .usb_vbus = true,
        .rtc_alarm = true,
        .hall_cover = true,
    };

    pub const screensaver_default: WakeMask = .{
        .power_button = true,
        .home_button = true,
        .page_buttons = true,
        .touch = false,
        .usb_vbus = true,
        .rtc_alarm = false,
        .hall_cover = true,
    };

    pub const sleep_default: WakeMask = .{
        .power_button = true,
        .home_button = true,
        .page_buttons = false,
        .touch = false,
        .usb_vbus = true,
        .rtc_alarm = true,
        .hall_cover = true,
    };

    /// Hardware deep-standby wake pins only (no touch/page pocket wakes).
    pub const deep_sleep_default: WakeMask = .{
        .power_button = true,
        .home_button = false,
        .page_buttons = false,
        .touch = false,
        .usb_vbus = true,
        .rtc_alarm = true,
        .hall_cover = true,
    };
};

pub const BatteryNag = enum(u8) {
    none = 0,
    low_warning = 1,
    critical_warning = 2,
};

pub const PowerPolicyConfig = struct {
    dim_after_ms: u32 = 30_000,
    screensaver_after_ms: u32 = 120_000,
    sleep_after_ms: u32 = 300_000,
    deep_sleep_after_ms: u32 = 1_800_000,
    dim_factor_pct: u8 = 30,
    low_batt_warn_pct: u8 = 15,
    low_batt_critical_pct: u8 = 8,
    low_batt_hysteresis_pct: u8 = 3,
    thermal_warm_cap: u8 = 160,
    thermal_hot_cap: u8 = 80,
    thermal_critical_cap: u8 = 0,
    inhibit_sleep_while_usb_pd: bool = false,
    audio_blocks_deep_sleep: bool = true,
    screensaver_wake_mask: WakeMask = WakeMask.screensaver_default,
    sleep_wake_mask: WakeMask = WakeMask.sleep_default,
    deep_sleep_wake_mask: WakeMask = WakeMask.deep_sleep_default,
};

pub const EffectiveFrontlight = struct {
    warm: u8 = 0,
    cool: u8 = 0,
    thermally_capped: bool = false,
    inactivity_dimmed: bool = false,
};

pub const PowerDecision = struct {
    mode: PowerMode = .active,
    mode_changed: bool = false,
    nag: BatteryNag = .none,
    nag_changed: bool = false,
    request_screensaver_draw: bool = false,
    request_cpu0_sleep: bool = false,
    request_deep_sleep: bool = false,
    keep_cpu1_audio_awake: bool = false,
    frontlight: EffectiveFrontlight = .{},
};

pub const PowerPolicy = struct {
    cfg: PowerPolicyConfig = .{},
    mode: PowerMode = .active,
    idle_ms: u64 = 0,
    last_wake_source: WakeSource = .none,
    nag: BatteryNag = .none,
    low_nag_dismissed: bool = false,
    low_nag_armed: bool = true,
    thermal_state: ThermalState = .nominal,

    pub fn init(cfg: PowerPolicyConfig) PowerPolicy {
        return .{ .cfg = cfg };
    }

    pub fn wakeMaskForMode(self: *const PowerPolicy, mode: PowerMode) WakeMask {
        return switch (mode) {
            .active, .dimmed => WakeMask.all_inputs,
            .screensaver => self.cfg.screensaver_wake_mask,
            .sleep => self.cfg.sleep_wake_mask,
            .deep_sleep => self.cfg.deep_sleep_wake_mask,
        };
    }

    /// Record user activity; resets inactivity timer and wakes from dimmed/screensaver.
    pub fn recordActivity(self: *PowerPolicy, source: WakeSource) bool {
        if (self.mode == .sleep or self.mode == .deep_sleep) {
            return self.requestWake(source);
        }
        self.idle_ms = 0;
        if (self.mode == .dimmed or self.mode == .screensaver) {
            self.mode = .active;
            self.last_wake_source = source;
            return true;
        }
        return false;
    }

    /// Attempt to wake from current power state using `source`.
    /// Returns `true` if `source` is permitted by the current mode's `WakeMask`.
    pub fn requestWake(self: *PowerPolicy, source: WakeSource) bool {
        if (self.mode == .active) {
            self.idle_ms = 0;
            return false;
        }
        const mask = self.wakeMaskForMode(self.mode);
        if (!mask.allows(source)) return false;
        self.mode = .active;
        self.idle_ms = 0;
        self.last_wake_source = source;
        return true;
    }

    pub fn enterSleep(self: *PowerPolicy) void {
        self.mode = .sleep;
        self.idle_ms = self.cfg.sleep_after_ms;
    }

    pub fn enterDeepSleep(self: *PowerPolicy) void {
        self.mode = .deep_sleep;
        self.idle_ms = self.cfg.deep_sleep_after_ms;
    }

    pub fn dismissLowBatteryNag(self: *PowerPolicy) void {
        if (self.nag == .low_warning) {
            self.low_nag_dismissed = true;
            self.nag = .none;
        }
    }

    /// Compute effective warm/cool frontlight applying both inactivity dim and thermal caps.
    pub fn effectiveFrontlight(self: *const PowerPolicy, user_fl: FrontlightState) EffectiveFrontlight {
        if (!user_fl.enabled or (user_fl.warm == 0 and user_fl.cool == 0)) {
            return .{};
        }

        var warm: u16 = user_fl.warm;
        var cool: u16 = user_fl.cool;
        var dimmed = false;

        switch (self.mode) {
            .active => {},
            .dimmed => {
                const factor: u16 = @min(self.cfg.dim_factor_pct, 100);
                warm = (warm * factor) / 100;
                cool = (cool * factor) / 100;
                dimmed = true;
            },
            .screensaver, .sleep, .deep_sleep => {
                return .{ .warm = 0, .cool = 0, .inactivity_dimmed = true };
            },
        }

        const cap: u8 = switch (self.thermal_state) {
            .nominal => 255,
            .warm => self.cfg.thermal_warm_cap,
            .hot => self.cfg.thermal_hot_cap,
            .critical => self.cfg.thermal_critical_cap,
        };
        const capped = (warm > cap or cool > cap);
        warm = @min(warm, cap);
        cool = @min(cool, cap);

        return .{
            .warm = @intCast(warm),
            .cool = @intCast(cool),
            .thermally_capped = capped,
            .inactivity_dimmed = dimmed,
        };
    }

    /// Advance inactivity timers, evaluate battery nag hysteresis, and update thermal dim cap.
    pub fn tick(
        self: *PowerPolicy,
        dt_ms: u32,
        power: PowerStatus,
        thermal: ThermalStatus,
        user_fl: FrontlightState,
        audio_playing: bool,
    ) PowerDecision {
        self.thermal_state = thermal.state;
        const prev_mode = self.mode;
        const prev_nag = self.nag;

        self.idle_ms +|= dt_ms;

        const usb_inhibit = self.cfg.inhibit_sleep_while_usb_pd and power.pd_desktop_ready;
        if (!usb_inhibit) {
            if (self.cfg.deep_sleep_after_ms > 0 and self.idle_ms >= self.cfg.deep_sleep_after_ms) {
                if (audio_playing and self.cfg.audio_blocks_deep_sleep) {
                    // Keep system in regular sleep so cpu1 audio daemon continues playing.
                    if (@backingInt(self.mode) < @backingInt(PowerMode.sleep)) {
                        self.mode = .sleep;
                    }
                } else {
                    self.mode = .deep_sleep;
                }
            } else if (self.cfg.sleep_after_ms > 0 and self.idle_ms >= self.cfg.sleep_after_ms) {
                if (@backingInt(self.mode) < @backingInt(PowerMode.sleep)) {
                    self.mode = .sleep;
                }
            } else if (self.cfg.screensaver_after_ms > 0 and self.idle_ms >= self.cfg.screensaver_after_ms) {
                if (@backingInt(self.mode) < @backingInt(PowerMode.screensaver)) {
                    self.mode = .screensaver;
                }
            } else if (self.cfg.dim_after_ms > 0 and self.idle_ms >= self.cfg.dim_after_ms) {
                if (self.mode == .active) {
                    self.mode = .dimmed;
                }
            }
        }

        // Low-battery nag evaluation with hysteresis and charging suppression.
        self.updateBatteryNag(power);

        const mode_changed = (self.mode != prev_mode);
        const nag_changed = (self.nag != prev_nag);

        return .{
            .mode = self.mode,
            .mode_changed = mode_changed,
            .nag = self.nag,
            .nag_changed = nag_changed,
            .request_screensaver_draw = mode_changed and (self.mode == .screensaver),
            .request_cpu0_sleep = mode_changed and (self.mode == .sleep),
            .request_deep_sleep = mode_changed and (self.mode == .deep_sleep),
            .keep_cpu1_audio_awake = audio_playing and (self.mode == .sleep),
            .frontlight = self.effectiveFrontlight(user_fl),
        };
    }

    fn updateBatteryNag(self: *PowerPolicy, power: PowerStatus) void {
        if (power.charging) {
            self.nag = .none;
            if (power.battery_pct >= self.cfg.low_batt_warn_pct +| self.cfg.low_batt_hysteresis_pct) {
                self.low_nag_armed = true;
                self.low_nag_dismissed = false;
            }
            return;
        }

        if (power.battery_pct <= self.cfg.low_batt_critical_pct) {
            self.nag = .critical_warning;
            return;
        }

        if (power.battery_pct <= self.cfg.low_batt_warn_pct) {
            if (self.low_nag_armed and !self.low_nag_dismissed) {
                self.nag = .low_warning;
            }
            return;
        }

        if (power.battery_pct >= self.cfg.low_batt_warn_pct +| self.cfg.low_batt_hysteresis_pct) {
            self.low_nag_armed = true;
            self.low_nag_dismissed = false;
            self.nag = .none;
        }
    }
};

test "PowerPolicy inactivity progression: active -> dimmed -> screensaver -> sleep -> deep_sleep" {
    var policy = os.PowerPolicy.init(.{
        .dim_after_ms = 10_000,
        .screensaver_after_ms = 30_000,
        .sleep_after_ms = 60_000,
        .deep_sleep_after_ms = 120_000,
        .dim_factor_pct = 25,
    });
    const pwr = os.PowerStatus{ .battery_pct = 80, .charging = false };
    const thm = os.ThermalStatus.classify(300, 290, 300);
    const fl = os.FrontlightState{ .warm = 200, .cool = 100, .enabled = true };

    // Still active at 9s.
    const d0 = policy.tick(9_000, pwr, thm, fl, false);
    try testing.expectEqual(os.PowerMode.active, d0.mode);
    try testing.expectEqual(@as(u8, 200), d0.frontlight.warm);
    try testing.expect(!d0.frontlight.inactivity_dimmed);

    // Enters dimmed at 10s -> frontlight scaled to 25%.
    const d1 = policy.tick(1_000, pwr, thm, fl, false);
    try testing.expectEqual(os.PowerMode.dimmed, d1.mode);
    try testing.expect(d1.mode_changed);
    try testing.expectEqual(@as(u8, 50), d1.frontlight.warm);
    try testing.expectEqual(@as(u8, 25), d1.frontlight.cool);
    try testing.expect(d1.frontlight.inactivity_dimmed);

    // Enters screensaver at 30s -> frontlight off + screensaver draw requested.
    const d2 = policy.tick(20_000, pwr, thm, fl, false);
    try testing.expectEqual(os.PowerMode.screensaver, d2.mode);
    try testing.expect(d2.request_screensaver_draw);
    try testing.expectEqual(@as(u8, 0), d2.frontlight.warm);

    // Enters sleep at 60s.
    const d3 = policy.tick(30_000, pwr, thm, fl, false);
    try testing.expectEqual(os.PowerMode.sleep, d3.mode);
    try testing.expect(d3.request_cpu0_sleep);

    // Enters deep sleep at 120s when audio is not playing.
    const d4 = policy.tick(60_000, pwr, thm, fl, false);
    try testing.expectEqual(os.PowerMode.deep_sleep, d4.mode);
    try testing.expect(d4.request_deep_sleep);
}

test "PowerPolicy wake-source routing rejects pocket touch in sleep/deep_sleep and preserves cpu1 audio" {
    var policy = os.PowerPolicy.init(.{
        .sleep_after_ms = 10_000,
        .deep_sleep_after_ms = 20_000,
        .audio_blocks_deep_sleep = true,
    });
    const pwr = os.PowerStatus{ .battery_pct = 75 };
    const thm = os.ThermalStatus{};
    const fl = os.FrontlightState{};

    // With background audio playing, system stays in sleep (not deep_sleep) so cpu1 keeps playing!
    const d_audio = policy.tick(30_000, pwr, thm, fl, true);
    try testing.expectEqual(os.PowerMode.sleep, d_audio.mode);
    try testing.expect(d_audio.keep_cpu1_audio_awake);

    // Touch and page buttons do NOT wake from sleep; power/home/USB/Hall DO wake.
    try testing.expect(!policy.requestWake(.touch));
    try testing.expect(!policy.requestWake(.page_buttons));
    try testing.expectEqual(os.PowerMode.sleep, policy.mode);

    try testing.expect(policy.requestWake(.hall_cover));
    try testing.expectEqual(os.PowerMode.active, policy.mode);
    try testing.expectEqual(os.WakeSource.hall_cover, policy.last_wake_source);

    // Deep sleep rejects home_button and touch, accepts power_button / usb_vbus / rtc_alarm.
    policy.enterDeepSleep();
    try testing.expect(!policy.requestWake(.home_button));
    try testing.expect(!policy.requestWake(.touch));
    try testing.expect(policy.requestWake(.rtc_alarm));
    try testing.expectEqual(os.PowerMode.active, policy.mode);
    try testing.expectEqual(os.WakeSource.rtc_alarm, policy.last_wake_source);
}

test "PowerPolicy low-battery nag hysteresis and charging suppression" {
    var policy = os.PowerPolicy.init(.{
        .low_batt_warn_pct = 15,
        .low_batt_critical_pct = 8,
        .low_batt_hysteresis_pct = 3,
    });
    const thm = os.ThermalStatus{};
    const fl = os.FrontlightState{};

    // At 15% discharging -> low_warning fires.
    const d1 = policy.tick(100, .{ .battery_pct = 15, .charging = false }, thm, fl, false);
    try testing.expectEqual(os.BatteryNag.low_warning, d1.nag);
    try testing.expect(d1.nag_changed);

    // Dismissing low warning suppresses it until critical or recharge past 18%.
    policy.dismissLowBatteryNag();
    const d2 = policy.tick(100, .{ .battery_pct = 14, .charging = false }, thm, fl, false);
    try testing.expectEqual(os.BatteryNag.none, d2.nag);

    // Dropping to 8% escalates to non-dismissible critical_warning.
    const d3 = policy.tick(100, .{ .battery_pct = 8, .charging = false }, thm, fl, false);
    try testing.expectEqual(os.BatteryNag.critical_warning, d3.nag);

    // Plugging in charger clears nag immediately and re-arms once >= 18%.
    const d4 = policy.tick(100, .{ .battery_pct = 19, .charging = true }, thm, fl, false);
    try testing.expectEqual(os.BatteryNag.none, d4.nag);
    const d5 = policy.tick(100, .{ .battery_pct = 15, .charging = false }, thm, fl, false);
    try testing.expectEqual(os.BatteryNag.low_warning, d5.nag);
}

test "PowerPolicy thermal auto-dim caps frontlight across warm/hot/critical" {
    var policy = os.PowerPolicy.init(.{
        .thermal_warm_cap = 150,
        .thermal_hot_cap = 70,
        .thermal_critical_cap = 0,
    });
    const pwr = os.PowerStatus{ .battery_pct = 90 };
    const fl = os.FrontlightState{ .warm = 240, .cool = 200, .enabled = true };

    const d_nom = policy.tick(100, pwr, os.ThermalStatus.classify(320, 300, 320), fl, false);
    try testing.expectEqual(@as(u8, 240), d_nom.frontlight.warm);
    try testing.expect(!d_nom.frontlight.thermally_capped);

    const d_warm = policy.tick(100, pwr, os.ThermalStatus.classify(470, 350, 400), fl, false);
    try testing.expectEqual(@as(u8, 150), d_warm.frontlight.warm);
    try testing.expectEqual(@as(u8, 150), d_warm.frontlight.cool);
    try testing.expect(d_warm.frontlight.thermally_capped);

    const d_hot = policy.tick(100, pwr, os.ThermalStatus.classify(570, 400, 560), fl, false);
    try testing.expectEqual(@as(u8, 70), d_hot.frontlight.warm);
    try testing.expectEqual(@as(u8, 70), d_hot.frontlight.cool);

    const d_crit = policy.tick(100, pwr, os.ThermalStatus.classify(670, 450, 620), fl, false);
    try testing.expectEqual(@as(u8, 0), d_crit.frontlight.warm);
    try testing.expectEqual(@as(u8, 0), d_crit.frontlight.cool);
}

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os.zig");

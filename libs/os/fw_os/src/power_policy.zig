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

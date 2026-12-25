//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Real-time Rev 1.1 subsystem power estimator (mW), remaining E-Ink reading
//! and audiophile playback runtime calculator backed by `MAX17261` telemetry,
//! and Rev 1.1 `3.0 A` (`3000 mA`) `J201` (JST B4B-XH-A) continuous battery
//! discharge cap assertion and load-shedding guard. All math is pure integer
//! fixed-point for deterministic Cortex-M85 freestanding execution.

const std = @import("std");
const max17261 = @import("max17261.zig");

/// Rev 1.1 2S1P pack and J201 connector physical limits.
pub const limits = struct {
    /// J201 (JST B4B-XH-A) continuous per-contact current rating (3.0 A).
    pub const j201_max_continuous_discharge_ma: u16 = 3000;
    /// Proactive warning threshold at 90% of J201 continuous rating.
    pub const j201_warning_discharge_ma: u16 = 2700;
    /// Emergency discharge threshold approaching S-8252AAG hardware OCD (~5.0 A).
    pub const emergency_discharge_ma: u16 = 4500;
    pub const pack_nominal_mv: u16 = 7400;
    pub const pack_min_mv: u16 = 6000;
    pub const pack_max_mv: u16 = 8400;
    pub const pack_nominal_capacity_mah: u16 = 3500;
    pub const default_efficiency_permille: u16 = 880;
    pub const frontlight_max_indoor_mw: u32 = 600;
    pub const frontlight_provisional_peak_mw: u32 = 1200;
};

pub const Error = error{
    J201DischargeCapExceeded,
    InvalidEfficiency,
};

pub const McuPowerState = enum {
    deep_sleep,
    reading,
    audio_idle,
    audio_sd,
    wifi_sync,
    camera_csi2,

    pub fn loadMw(self: McuPowerState) u32 {
        return switch (self) {
            .deep_sleep => 9,
            .reading => 314,
            .audio_idle => 210,
            .audio_sd => 363,
            .wifi_sync => 480,
            .camera_csi2 => 780,
        };
    }
};

pub const EpdPowerState = enum {
    off,
    idle,
    reading_20s,
    preview_fast,

    pub fn loadMw(self: EpdPowerState) u32 {
        return switch (self) {
            .off => 0,
            .idle => 40,
            .reading_20s => 45,
            .preview_fast => 450,
        };
    }
};

pub const WifiPowerState = enum {
    off,
    streaming,
    sync_tx,

    pub fn loadMw(self: WifiPowerState) u32 {
        return switch (self) {
            .off => 0,
            .streaming => 380,
            .sync_tx => 462,
        };
    }
};

pub const AudioPowerState = enum {
    off,
    portable_iem,
    balanced_pm8v5_32ohm,
    desktop_pm12v0_300ohm,

    pub fn loadMw(self: AudioPowerState) u32 {
        return switch (self) {
            .off => 0,
            .portable_iem => 499,
            .balanced_pm8v5_32ohm => 4200,
            .desktop_pm12v0_300ohm => 2600,
        };
    }

    pub fn isHighPowerBalanced(self: AudioPowerState) bool {
        return self == .balanced_pm8v5_32ohm or self == .desktop_pm12v0_300ohm;
    }
};

pub const CameraPowerState = enum {
    off,
    viewfinder,
    viewfinder_torch_100ma,
    flash_pulse_500ma,

    pub fn loadMw(self: CameraPowerState) u32 {
        return switch (self) {
            .off => 0,
            .viewfinder => 714,
            .viewfinder_torch_100ma => 1044,
            .flash_pulse_500ma => 2364,
        };
    }
};

/// Canonical Rev 1.1 operating modes from `power_budget.json`.
pub const OperatingMode = enum {
    deep_sleep,
    eink_reading_fl_off,
    eink_reading_fl_50pct,
    wifi_sync,
    portable_iem_local_reading,
    portable_iem_wifi_streaming,
    portable_iem_bt_lossless,
    rear_camera_torch,
    desktop_balanced_32ohm,
    desktop_balanced_300ohm,
};

pub const ActiveState = struct {
    mcu: McuPowerState = .reading,
    epd: EpdPowerState = .reading_20s,
    touch_active: bool = true,
    /// Frontlight brightness in permille (`0..1000`; 500 = 50% indoor ~300 mW).
    frontlight_permille: u16 = 0,
    wifi: WifiPowerState = .off,
    bt_active: bool = false,
    audio: AudioPowerState = .off,
    camera: CameraPowerState = .off,
    sensors_active: bool = true,
    /// Effective DC-DC conversion efficiency in permille (`500..1000`).
    efficiency_permille: u16 = limits.default_efficiency_permille,

    pub fn fromMode(mode: OperatingMode) ActiveState {
        return switch (mode) {
            .deep_sleep => .{
                .mcu = .deep_sleep,
                .epd = .off,
                .touch_active = false,
                .frontlight_permille = 0,
                .wifi = .off,
                .bt_active = false,
                .audio = .off,
                .camera = .off,
                .sensors_active = false,
                .efficiency_permille = 820,
            },
            .eink_reading_fl_off => .{
                .mcu = .reading,
                .epd = .reading_20s,
                .touch_active = true,
                .frontlight_permille = 0,
                .efficiency_permille = 880,
            },
            .eink_reading_fl_50pct => .{
                .mcu = .reading,
                .epd = .reading_20s,
                .touch_active = true,
                .frontlight_permille = 500,
                .efficiency_permille = 870,
            },
            .wifi_sync => .{
                .mcu = .wifi_sync,
                .epd = .idle,
                .touch_active = false,
                .wifi = .sync_tx,
                .efficiency_permille = 890,
            },
            .portable_iem_local_reading => .{
                .mcu = .audio_sd,
                .epd = .reading_20s,
                .touch_active = false,
                .audio = .portable_iem,
                .efficiency_permille = 860,
            },
            .portable_iem_wifi_streaming => .{
                .mcu = .reading,
                .epd = .idle,
                .touch_active = false,
                .wifi = .streaming,
                .audio = .portable_iem,
                .efficiency_permille = 860,
            },
            .portable_iem_bt_lossless => .{
                .mcu = .audio_idle,
                .epd = .idle,
                .touch_active = false,
                .bt_active = true,
                .audio = .portable_iem,
                .efficiency_permille = 850,
            },
            .rear_camera_torch => .{
                .mcu = .camera_csi2,
                .epd = .preview_fast,
                .touch_active = false,
                .camera = .viewfinder_torch_100ma,
                .efficiency_permille = 850,
            },
            .desktop_balanced_32ohm => .{
                .mcu = .audio_sd,
                .epd = .idle,
                .touch_active = false,
                .audio = .balanced_pm8v5_32ohm,
                .efficiency_permille = 870,
            },
            .desktop_balanced_300ohm => .{
                .mcu = .audio_sd,
                .epd = .idle,
                .touch_active = false,
                .audio = .desktop_pm12v0_300ohm,
                .efficiency_permille = 870,
            },
        };
    }
};

pub const PowerBreakdown = struct {
    aon_mw: u32,
    mcu_mw: u32,
    display_touch_mw: u32,
    frontlight_mw: u32,
    radio_mw: u32,
    audio_mw: u32,
    camera_mw: u32,
    load_total_mw: u32,
    battery_draw_mw: u32,

    /// Estimated battery discharge current in mA at `pack_mv` (clamped >= 6000 mV).
    pub fn estimatedBatteryCurrentMa(self: PowerBreakdown, pack_mv: u16) u32 {
        const mv: u64 = @max(pack_mv, limits.pack_min_mv);
        return @intCast(@min((@as(u64, self.battery_draw_mw) * 1000) / mv, std.math.maxInt(u32)));
    }
};

/// Compute real-time per-subsystem and battery-side power draw in mW.
pub fn estimatePower(state: ActiveState) Error!PowerBreakdown {
    if (state.efficiency_permille < 500 or state.efficiency_permille > 1000) {
        return Error.InvalidEfficiency;
    }
    const aon_mw: u32 = if (state.sensors_active) 3 else 2;
    const mcu_mw: u32 = state.mcu.loadMw();
    const display_touch_mw: u32 = state.epd.loadMw() + (if (state.touch_active) @as(u32, 45) else 0);
    const fl_clamped: u32 = @min(state.frontlight_permille, 1000);
    const frontlight_mw: u32 = (fl_clamped * limits.frontlight_max_indoor_mw) / 1000;
    const radio_mw: u32 = state.wifi.loadMw() + (if (state.bt_active) @as(u32, 90) else 0);
    const audio_mw: u32 = state.audio.loadMw();
    const camera_mw: u32 = state.camera.loadMw();

    const load_total_mw = aon_mw + mcu_mw + display_touch_mw + frontlight_mw + radio_mw + audio_mw + camera_mw;
    const battery_draw_mw: u32 = @intCast(@min((@as(u64, load_total_mw) * 1000 + state.efficiency_permille - 1) / state.efficiency_permille, std.math.maxInt(u32)));

    return .{
        .aon_mw = aon_mw,
        .mcu_mw = mcu_mw,
        .display_touch_mw = display_touch_mw,
        .frontlight_mw = frontlight_mw,
        .radio_mw = radio_mw,
        .audio_mw = audio_mw,
        .camera_mw = camera_mw,
        .load_total_mw = load_total_mw,
        .battery_draw_mw = battery_draw_mw,
    };
}

pub const RuntimeEstimate = struct {
    remaining_energy_mwh: u32,
    current_mode_minutes: u32,
    reading_fl_off_minutes: u32,
    reading_fl_50pct_minutes: u32,
    portable_playback_minutes: u32,
    /// Direct hardware TTE from `MAX17261` converted to minutes (null if not discharging).
    gauge_tte_minutes: ?u32,
};

fn minutesForLoad(remaining_mwh: u64, draw_mw: u32) u32 {
    if (draw_mw == 0) return 0;
    const mins: u64 = (remaining_mwh * 60) / draw_mw;
    return @intCast(@min(mins, std.math.maxInt(u32)));
}

/// Estimate remaining reading and audio playback runtime from live `MAX17261`
/// telemetry and the current active subsystem configuration.
pub fn estimateRuntime(telemetry: max17261.Telemetry, state: ActiveState) Error!RuntimeEstimate {
    const pack_mv: u64 = if (telemetry.pack_mv >= limits.pack_min_mv)
        telemetry.pack_mv
    else
        limits.pack_nominal_mv;

    const raw_mwh: u64 = (@as(u64, telemetry.remaining_mah) * pack_mv) / 1000;
    const current_bd = try estimatePower(state);
    const read_off_bd = try estimatePower(ActiveState.fromMode(.eink_reading_fl_off));
    const read_50_bd = try estimatePower(ActiveState.fromMode(.eink_reading_fl_50pct));
    const iem_bd = try estimatePower(ActiveState.fromMode(.portable_iem_local_reading));

    // When actively discharging, use the conservative max of model vs measured draw.
    var effective_draw_mw: u32 = current_bd.battery_draw_mw;
    if (telemetry.avg_current_ma < 0) {
        const meas_ma: u64 = @abs(telemetry.avg_current_ma);
        const meas_mw: u32 = @intCast(@min((meas_ma * pack_mv) / 1000, std.math.maxInt(u32)));
        effective_draw_mw = @max(effective_draw_mw, meas_mw);
    }

    return .{
        .remaining_energy_mwh = @intCast(@min(raw_mwh, std.math.maxInt(u32))),
        .current_mode_minutes = minutesForLoad(raw_mwh, effective_draw_mw),
        .reading_fl_off_minutes = minutesForLoad(raw_mwh, read_off_bd.battery_draw_mw),
        .reading_fl_50pct_minutes = minutesForLoad(raw_mwh, read_50_bd.battery_draw_mw),
        .portable_playback_minutes = minutesForLoad(raw_mwh, iem_bd.battery_draw_mw),
        .gauge_tte_minutes = if (telemetry.tte_seconds) |s| s / 60 else null,
    };
}

pub const J201CapStatus = enum(u8) {
    ok = 0,
    warning = 1,
    exceeded = 2,
};

pub const J201CapAction = enum(u8) {
    none = 0,
    warn_near_cap = 1,
    shed_desktop_amp_to_portable = 2,
    shed_flash_and_frontlight = 3,
    emergency_cutoff = 4,
};

pub const J201Report = struct {
    status: J201CapStatus,
    action: J201CapAction,
    measured_discharge_ma: u32,
    estimated_discharge_ma: u32,
    effective_discharge_ma: u32,
    cap_ma: u16,
    cap_violated: bool,
};

/// Hard assertion enforcing the Rev 1.1 `3.0 A` (`3000 mA`) J201 connector cap.
pub fn assertWithinJ201Cap(discharge_ma: u32) Error!void {
    if (discharge_ma > limits.j201_max_continuous_discharge_ma) {
        return Error.J201DischargeCapExceeded;
    }
}

/// Continuous battery discharge supervisor enforcing the Rev 1.1 `3.0 A` J201 cap.
pub const J201Guard = struct {
    cap_ma: u16 = limits.j201_max_continuous_discharge_ma,
    warn_ma: u16 = limits.j201_warning_discharge_ma,
    consecutive_limit: u8 = 2,
    consecutive_violations: u8 = 0,
    total_violations: u32 = 0,
    peak_discharge_ma: u32 = 0,

    pub fn init(cap_ma: u16, warn_ma: u16) J201Guard {
        const clamped_cap = @min(cap_ma, limits.j201_max_continuous_discharge_ma);
        const clamped_warn = @min(warn_ma, clamped_cap);
        return .{
            .cap_ma = clamped_cap,
            .warn_ma = clamped_warn,
        };
    }

    pub fn evaluate(
        self: *J201Guard,
        telemetry: max17261.Telemetry,
        state: ActiveState,
        on_external_pd: bool,
    ) Error!J201Report {
        const bd = try estimatePower(state);
        const measured_ma: u32 = if (telemetry.current_ma < 0) @abs(telemetry.current_ma) else 0;
        const avg_ma: u32 = if (telemetry.avg_current_ma < 0) @abs(telemetry.avg_current_ma) else 0;
        const measured_peak = @max(measured_ma, avg_ma);
        const estimated_ma: u32 = if (on_external_pd and measured_peak == 0)
            0
        else
            bd.estimatedBatteryCurrentMa(telemetry.pack_mv);

        const effective_ma = if (on_external_pd) measured_peak else @max(measured_peak, estimated_ma);
        if (effective_ma > self.peak_discharge_ma) self.peak_discharge_ma = effective_ma;

        if (effective_ma >= limits.emergency_discharge_ma) {
            self.consecutive_violations +|= 1;
            self.total_violations +|= 1;
            return .{
                .status = .exceeded,
                .action = .emergency_cutoff,
                .measured_discharge_ma = measured_peak,
                .estimated_discharge_ma = estimated_ma,
                .effective_discharge_ma = effective_ma,
                .cap_ma = self.cap_ma,
                .cap_violated = true,
            };
        }

        if (effective_ma > self.cap_ma) {
            self.consecutive_violations +|= 1;
            self.total_violations +|= 1;
            const action: J201CapAction = if (self.consecutive_violations >= self.consecutive_limit)
                (if (state.audio.isHighPowerBalanced())
                    .shed_desktop_amp_to_portable
                else
                    .shed_flash_and_frontlight)
            else
                .warn_near_cap;
            return .{
                .status = .exceeded,
                .action = action,
                .measured_discharge_ma = measured_peak,
                .estimated_discharge_ma = estimated_ma,
                .effective_discharge_ma = effective_ma,
                .cap_ma = self.cap_ma,
                .cap_violated = true,
            };
        }

        self.consecutive_violations = 0;
        if (effective_ma >= self.warn_ma) {
            return .{
                .status = .warning,
                .action = .warn_near_cap,
                .measured_discharge_ma = measured_peak,
                .estimated_discharge_ma = estimated_ma,
                .effective_discharge_ma = effective_ma,
                .cap_ma = self.cap_ma,
                .cap_violated = false,
            };
        }

        return .{
            .status = .ok,
            .action = .none,
            .measured_discharge_ma = measured_peak,
            .estimated_discharge_ma = estimated_ma,
            .effective_discharge_ma = effective_ma,
            .cap_ma = self.cap_ma,
            .cap_violated = false,
        };
    }
};

test "power_budget estimates subsystem mW accurately across Rev 1.1 operating modes" {
    const sleep = try estimatePower(ActiveState.fromMode(.deep_sleep));
    try std.testing.expect(sleep.battery_draw_mw <= 20);

    const read_off = try estimatePower(ActiveState.fromMode(.eink_reading_fl_off));
    try std.testing.expect(read_off.battery_draw_mw >= 450 and read_off.battery_draw_mw <= 490);
    try std.testing.expectEqual(@as(u32, 0), read_off.frontlight_mw);

    const read_50 = try estimatePower(ActiveState.fromMode(.eink_reading_fl_50pct));
    try std.testing.expectEqual(@as(u32, 300), read_50.frontlight_mw);
    try std.testing.expect(read_50.battery_draw_mw >= 790 and read_50.battery_draw_mw <= 840);

    const iem = try estimatePower(ActiveState.fromMode(.portable_iem_local_reading));
    try std.testing.expectEqual(@as(u32, 499), iem.audio_mw);
    try std.testing.expect(iem.battery_draw_mw >= 1000 and iem.battery_draw_mw <= 1150);

    try std.testing.expectError(Error.InvalidEfficiency, estimatePower(.{ .efficiency_permille = 400 }));
}

test "power_budget calculates remaining reading and playback runtime from MAX17261 telemetry" {
    const tel: max17261.Telemetry = .{
        .soc_pct = 80,
        .soc_permille = 800,
        .remaining_mah = 2800,
        .full_cap_mah = 3500,
        .cell_mv = 3700,
        .avg_cell_mv = 3700,
        .pack_mv = 7400,
        .current_ma = -140,
        .avg_current_ma = -140,
        .temp_milli_c = 25_000,
        .tte_seconds = 72_000,
        .ttf_seconds = null,
        .por_detected = false,
    };

    const rt = try estimateRuntime(tel, ActiveState.fromMode(.portable_iem_local_reading));
    // 2800 mAh * 7.4 V = 20,720 mWh usable energy.
    try std.testing.expectEqual(@as(u32, 20_720), rt.remaining_energy_mwh);
    // Reading FL off (~463 mW) -> >40 hours (>2400 min).
    try std.testing.expect(rt.reading_fl_off_minutes >= 2400);
    // Reading FL 50% (~813 mW) -> >24 hours (>1440 min).
    try std.testing.expect(rt.reading_fl_50pct_minutes >= 1440);
    // Portable IEM (~1058 mW) -> >18 hours (>1080 min).
    try std.testing.expect(rt.portable_playback_minutes >= 1080);
    try std.testing.expectEqual(@as(?u32, 1200), rt.gauge_tte_minutes);
}

test "power_budget J201Guard enforces 3.0 A continuous battery discharge cap and allows external PD" {
    try assertWithinJ201Cap(3000);
    try std.testing.expectError(Error.J201DischargeCapExceeded, assertWithinJ201Cap(3001));

    // Constructor clamps any requested cap above 3000 mA back to 3000 mA.
    var guard = J201Guard.init(5000, 2700);
    try std.testing.expectEqual(@as(u16, 3000), guard.cap_ma);

    var tel: max17261.Telemetry = .{
        .soc_pct = 50,
        .soc_permille = 500,
        .remaining_mah = 1750,
        .full_cap_mah = 3500,
        .cell_mv = 3600,
        .avg_cell_mv = 3600,
        .pack_mv = 7200,
        .current_ma = -2800,
        .avg_current_ma = -2750,
        .temp_milli_c = 30_000,
        .tte_seconds = 2000,
        .ttf_seconds = null,
        .por_detected = false,
    };

    const r_warn = try guard.evaluate(tel, ActiveState.fromMode(.portable_iem_local_reading), false);
    try std.testing.expectEqual(J201CapStatus.warning, r_warn.status);
    try std.testing.expect(!r_warn.cap_violated);

    // Exceed 3.0 A on battery during desktop balanced mode -> 1st tick warns, 2nd sheds to portable!
    tel.current_ma = -3250;
    const r_v1 = try guard.evaluate(tel, ActiveState.fromMode(.desktop_balanced_32ohm), false);
    try std.testing.expectEqual(J201CapStatus.exceeded, r_v1.status);
    try std.testing.expect(r_v1.cap_violated);
    try std.testing.expectEqual(J201CapAction.warn_near_cap, r_v1.action);

    const r_v2 = try guard.evaluate(tel, ActiveState.fromMode(.desktop_balanced_32ohm), false);
    try std.testing.expectEqual(J201CapAction.shed_desktop_amp_to_portable, r_v2.action);
    try std.testing.expectEqual(@as(u32, 3250), guard.peak_discharge_ma);

    // On external USB-PD with IBAT = 0 mA -> desktop balanced mode is allowed without violating J201!
    tel.current_ma = 0;
    tel.avg_current_ma = 0;
    const r_pd = try guard.evaluate(tel, ActiveState.fromMode(.desktop_balanced_32ohm), true);
    try std.testing.expectEqual(J201CapStatus.ok, r_pd.status);
    try std.testing.expect(!r_pd.cap_violated);

    // Extreme >= 4.5 A surge -> immediate emergency_cutoff.
    tel.current_ma = -4600;
    const r_em = try guard.evaluate(tel, ActiveState.fromMode(.desktop_balanced_32ohm), false);
    try std.testing.expectEqual(J201CapAction.emergency_cutoff, r_em.action);
}

test "power_budget handles minInt(i32) discharge currents without negation overflow" {
    const tel = max17261.Telemetry{
        .soc_pct = 50,
        .soc_permille = 500,
        .remaining_mah = 2000,
        .full_cap_mah = 4000,
        .cell_mv = 3700,
        .avg_cell_mv = 3700,
        .pack_mv = 7400,
        .current_ma = std.math.minInt(i32),
        .avg_current_ma = std.math.minInt(i32),
        .temp_milli_c = 25_000,
        .tte_seconds = null,
        .ttf_seconds = null,
        .por_detected = false,
    };
    const est = try estimateRuntime(tel, ActiveState.fromMode(.eink_reading_fl_off));
    try std.testing.expect(est.remaining_energy_mwh > 0);
    var guard = J201Guard{};
    const rep = try guard.evaluate(tel, ActiveState.fromMode(.eink_reading_fl_off), false);
    try std.testing.expectEqual(J201CapStatus.exceeded, rep.status);
}

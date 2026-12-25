//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os");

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

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os");

const Probe = struct {
    fires: u32 = 0,
    last_ms: u64 = 0,

    fn onTimer(raw: *anyopaque, now_ms: u64) void {
        const self: *@This() = @ptrCast(@alignCast(raw));
        self.fires += 1;
        self.last_ms = now_ms;
    }
};

test "Scheduler one-shot, periodic, cancel, pause/resume, and generation safety" {
    var sched = os.Scheduler.init();
    var p_once = Probe{};
    var p_per = Probe{};

    const h_once = try sched.scheduleOnce(1000, 250, @ptrCast(&p_once), Probe.onTimer);
    const h_per = try sched.schedulePeriodic(1000, 500, 0, @ptrCast(&p_per), Probe.onTimer);
    try testing.expectEqual(@as(usize, 2), sched.activeCount());
    try testing.expectEqual(@as(?u32, 250), sched.nextWakeMs(1000));

    // Step before any deadline fires nothing.
    try testing.expectEqual(@as(u16, 0), sched.step(1249).fired_count);

    // At 1250ms, one-shot fires and auto-removes itself.
    try testing.expectEqual(@as(u16, 1), sched.step(1250).fired_count);
    try testing.expectEqual(@as(u32, 1), p_once.fires);
    try testing.expectEqual(@as(usize, 1), sched.activeCount());
    try testing.expect(!sched.cancel(h_once)); // already fired / stale handle

    // Periodic fires at 1500 and 2000.
    try testing.expectEqual(@as(u16, 1), sched.step(1500).fired_count);
    try testing.expectEqual(@as(u16, 1), sched.step(2000).fired_count);
    try testing.expectEqual(@as(u32, 2), p_per.fires);

    // Pause suppresses firing; resumeTask reschedules cleanly.
    try testing.expect(sched.pause(h_per));
    try testing.expectEqual(@as(?u32, null), sched.nextWakeMs(2500));
    try testing.expectEqual(@as(u16, 0), sched.step(5000).fired_count);

    try testing.expect(sched.resumeTask(h_per, 5000, 300));
    try testing.expectEqual(@as(?u32, 300), sched.nextWakeMs(5000));
    try testing.expectEqual(@as(u16, 1), sched.step(5300).fired_count);
    try testing.expectEqual(@as(u32, 3), p_per.fires);

    try testing.expect(sched.cancel(h_per));
    try testing.expectEqual(@as(usize, 0), sched.activeCount());
}

test "Scheduler coalesces nearby periodic tasks into one wake window" {
    var sched = os.Scheduler.init();
    var p_ui = Probe{};
    var p_telem = Probe{};
    var p_far = Probe{};

    // UI due at 1000ms; telemetry due at 1040ms with 50ms coalesce window; far task at 1500ms.
    _ = try sched.schedulePeriodic(0, 1000, 0, @ptrCast(&p_ui), Probe.onTimer);
    _ = try sched.schedulePeriodic(0, 1040, 50, @ptrCast(&p_telem), Probe.onTimer);
    _ = try sched.schedulePeriodic(0, 1500, 20, @ptrCast(&p_far), Probe.onTimer);

    // At 1000ms, UI is due and telemetry (40ms away <= 50ms window) coalesces into the same wake!
    const stats = sched.step(1000);
    try testing.expectEqual(@as(u16, 2), stats.fired_count);
    try testing.expectEqual(@as(u16, 1), stats.coalesced_count);
    try testing.expectEqual(@as(u32, 1), p_ui.fires);
    try testing.expectEqual(@as(u32, 1), p_telem.fires);
    try testing.expectEqual(@as(u32, 0), p_far.fires);

    // Next wake is now 500ms away (1500ms), NOT 40ms!
    try testing.expectEqual(@as(?u32, 500), sched.nextWakeMs(1000));
}

test "Scheduler wraparound-safe 64-bit monotonic clock math across u64 overflow" {
    var sched = os.Scheduler.init();
    var p = Probe{};

    const near_max: u64 = std.math.maxInt(u64) - 100;
    _ = try sched.scheduleOnce(near_max, 250, @ptrCast(&p), Probe.onTimer);

    // 100ms before wrap -> remaining is 250ms.
    try testing.expectEqual(@as(?u32, 250), sched.nextWakeMs(near_max));
    // Right after wrap (t = 50) -> 151ms elapsed, 99ms remaining!
    try testing.expectEqual(@as(?u32, 99), sched.nextWakeMs(50));
    try testing.expectEqual(@as(u16, 0), sched.step(50).fired_count);

    // At t = 149 -> exact deadline reached -> fires cleanly!
    try testing.expectEqual(@as(?u32, 0), sched.nextWakeMs(149));
    try testing.expectEqual(@as(u16, 1), sched.step(149).fired_count);
    try testing.expectEqual(@as(u32, 1), p.fires);
}

test "Scheduler planSleep selects stay_awake, light_sleep, or deep_sleep accurately" {
    var sched = os.Scheduler.init();
    var p = Probe{};

    // No timers -> deep_sleep with indefinite wake (`null`) when allowed.
    const idle_deep = sched.planSleep(0, 10, 5000, true);
    try testing.expectEqual(os.SleepKind.deep_sleep, idle_deep.kind);
    try testing.expectEqual(@as(?u32, null), idle_deep.wake_after_ms);

    // Timer in 5ms (< 10ms light sleep threshold) -> stay_awake.
    const h = try sched.scheduleOnce(0, 5, @ptrCast(&p), Probe.onTimer);
    try testing.expectEqual(os.SleepKind.stay_awake, sched.planSleep(0, 10, 5000, true).kind);

    // Reschedule to 500ms -> light_sleep (10 <= 500 < 5000).
    try testing.expect(sched.reschedule(h, 0, 500));
    const light = sched.planSleep(0, 10, 5000, true);
    try testing.expectEqual(os.SleepKind.light_sleep, light.kind);
    try testing.expectEqual(@as(?u32, 500), light.wake_after_ms);

    // Reschedule to 10,000ms -> deep_sleep with 10,000ms RTC wake (or light_sleep if blocked).
    try testing.expect(sched.reschedule(h, 0, 10_000));
    const deep = sched.planSleep(0, 10, 5000, true);
    try testing.expectEqual(os.SleepKind.deep_sleep, deep.kind);
    try testing.expectEqual(@as(?u32, 10_000), deep.wake_after_ms);
    try testing.expectEqual(os.SleepKind.light_sleep, sched.planSleep(0, 10, 5000, false).kind);
}

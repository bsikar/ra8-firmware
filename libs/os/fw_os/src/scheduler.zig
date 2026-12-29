//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic zero-heap cooperative timer wheel & tickless sleep planner:
//! - Periodic and one-shot tasks (UI refresh, autosave, thermal/battery poll)
//! - Deadline coalescing to batch nearby wakeups and extend deep-sleep windows
//! - Wraparound-safe 64-bit monotonic millisecond arithmetic
//! - Exact `nextWakeMs()` and `planSleep()` for tickless Cortex-M85 WFI / deep sleep.

const std = @import("std");

pub const MAX_TASKS: usize = 24;

pub const SchedulerError = error{
    TaskTableFull,
    InvalidInterval,
};

pub const TimerCallback = *const fn (ctx: *anyopaque, now_ms: u64) void;

pub const TaskHandle = struct {
    slot: u8,
    generation: u16,
};

pub const TaskKind = enum(u8) {
    one_shot = 0,
    periodic = 1,
};

pub const SleepKind = enum(u8) {
    stay_awake = 0,
    light_sleep = 1,
    deep_sleep = 2,
};

pub const SleepPlan = struct {
    kind: SleepKind = .stay_awake,
    /// Exact milliseconds to program the RTC/LPTIM wake timer (`null` = indefinite until IRQ).
    wake_after_ms: ?u32 = null,
    active_task_count: u8 = 0,
};

pub const StepStats = struct {
    fired_count: u16 = 0,
    coalesced_count: u16 = 0,
};

const TaskSlot = struct {
    active: bool = false,
    paused: bool = false,
    generation: u16 = 0,
    kind: TaskKind = .one_shot,
    deadline_ms: u64 = 0,
    period_ms: u32 = 0,
    coalesce_window_ms: u32 = 0,
    fire_count: u32 = 0,
    ctx: *anyopaque = undefined,
    callback: TimerCallback = undefined,
};

pub const Scheduler = struct {
    tasks: [MAX_TASKS]TaskSlot = @splat(.{}),
    active_count: usize = 0,
    total_fired: u64 = 0,
    total_coalesced: u64 = 0,

    pub fn init() Scheduler {
        return .{};
    }

    pub fn activeCount(self: *const Scheduler) usize {
        return self.active_count;
    }

    pub fn scheduleOnce(
        self: *Scheduler,
        now_ms: u64,
        delay_ms: u32,
        ctx: *anyopaque,
        callback: TimerCallback,
    ) SchedulerError!TaskHandle {
        return self.insertTask(.one_shot, now_ms +% delay_ms, 0, 0, ctx, callback);
    }

    pub fn schedulePeriodic(
        self: *Scheduler,
        now_ms: u64,
        period_ms: u32,
        coalesce_window_ms: u32,
        ctx: *anyopaque,
        callback: TimerCallback,
    ) SchedulerError!TaskHandle {
        if (period_ms == 0) return SchedulerError.InvalidInterval;
        return self.insertTask(.periodic, now_ms +% period_ms, period_ms, coalesce_window_ms, ctx, callback);
    }

    pub fn cancel(self: *Scheduler, handle: TaskHandle) bool {
        const slot = self.resolveSlot(handle) orelse return false;
        slot.active = false;
        slot.paused = false;
        if (self.active_count > 0) self.active_count -= 1;
        return true;
    }

    pub fn pause(self: *Scheduler, handle: TaskHandle) bool {
        const slot = self.resolveSlot(handle) orelse return false;
        if (slot.paused) return false;
        slot.paused = true;
        return true;
    }

    pub fn resumeTask(self: *Scheduler, handle: TaskHandle, now_ms: u64, delay_ms: u32) bool {
        const slot = self.resolveSlot(handle) orelse return false;
        slot.paused = false;
        slot.deadline_ms = now_ms +% delay_ms;
        return true;
    }

    pub fn reschedule(self: *Scheduler, handle: TaskHandle, now_ms: u64, delay_ms: u32) bool {
        const slot = self.resolveSlot(handle) orelse return false;
        slot.deadline_ms = now_ms +% delay_ms;
        return true;
    }

    /// Fire all due tasks at `now_ms`. Whenever at least one task is strictly due,
    /// also coalesce any non-paused task whose deadline falls within its
    /// `coalesce_window_ms` so nearby background jobs batch into one wake.
    pub fn step(self: *Scheduler, now_ms: u64) StepStats {
        var stats = StepStats{};
        var any_due = false;

        for (self.tasks) |slot| {
            if (slot.active and !slot.paused and isDue(now_ms, slot.deadline_ms)) {
                any_due = true;
                break;
            }
        }
        if (!any_due) return stats;

        for (&self.tasks) |*slot| {
            if (!slot.active or slot.paused) continue;
            const strictly_due = isDue(now_ms, slot.deadline_ms);
            const coalesced_due = !strictly_due and
                slot.coalesce_window_ms > 0 and
                remainingMs(now_ms, slot.deadline_ms) <= slot.coalesce_window_ms;

            if (!strictly_due and !coalesced_due) continue;

            const cb = slot.callback;
            const ctx = slot.ctx;
            slot.fire_count +|= 1;

            if (slot.kind == .one_shot) {
                slot.active = false;
                if (self.active_count > 0) self.active_count -= 1;
            } else {
                // Advance periodic deadline past `now_ms` without unbounded catch-up bursts.
                var next_dl = if (coalesced_due)
                    now_ms +% slot.period_ms
                else
                    slot.deadline_ms +% slot.period_ms;
                if (isDue(now_ms, next_dl)) {
                    next_dl = now_ms +% slot.period_ms;
                }
                slot.deadline_ms = next_dl;
            }

            cb(ctx, now_ms);
            stats.fired_count += 1;
            self.total_fired +|= 1;
            if (coalesced_due) {
                stats.coalesced_count += 1;
                self.total_coalesced +|= 1;
            }
        }

        return stats;
    }

    /// Exact milliseconds until the next active task deadline (`0` if due now,
    /// `null` if no active non-paused timers exist). Clamped to `maxInt(u32)`.
    pub fn nextWakeMs(self: *const Scheduler, now_ms: u64) ?u32 {
        var best: ?u64 = null;
        for (self.tasks) |slot| {
            if (!slot.active or slot.paused) continue;
            const rem = remainingMs(now_ms, slot.deadline_ms);
            if (best) |b| {
                if (rem < b) best = rem;
            } else {
                best = rem;
            }
        }
        const b = best orelse return null;
        return @intCast(@min(b, std.math.maxInt(u32)));
    }

    /// Compute tickless sleep plan given minimum deep-sleep break-even duration.
    pub fn planSleep(
        self: *const Scheduler,
        now_ms: u64,
        min_light_sleep_ms: u32,
        min_deep_sleep_ms: u32,
        deep_sleep_allowed: bool,
    ) SleepPlan {
        const count_u8: u8 = @intCast(@min(self.active_count, 255));
        const w = self.nextWakeMs(now_ms) orelse return .{
            .kind = if (deep_sleep_allowed) .deep_sleep else .light_sleep,
            .wake_after_ms = null,
            .active_task_count = count_u8,
        };
        if (w == 0 or w < min_light_sleep_ms) {
            return .{
                .kind = .stay_awake,
                .wake_after_ms = w,
                .active_task_count = count_u8,
            };
        }
        if (deep_sleep_allowed and w >= min_deep_sleep_ms) {
            return .{
                .kind = .deep_sleep,
                .wake_after_ms = w,
                .active_task_count = count_u8,
            };
        }
        return .{
            .kind = .light_sleep,
            .wake_after_ms = w,
            .active_task_count = count_u8,
        };
    }

    fn insertTask(
        self: *Scheduler,
        kind: TaskKind,
        deadline_ms: u64,
        period_ms: u32,
        coalesce_window_ms: u32,
        ctx: *anyopaque,
        callback: TimerCallback,
    ) SchedulerError!TaskHandle {
        for (&self.tasks, 0..) |*slot, idx| {
            if (!slot.active) {
                slot.generation +%= 1;
                slot.active = true;
                slot.paused = false;
                slot.kind = kind;
                slot.deadline_ms = deadline_ms;
                slot.period_ms = period_ms;
                slot.coalesce_window_ms = coalesce_window_ms;
                slot.fire_count = 0;
                slot.ctx = ctx;
                slot.callback = callback;
                self.active_count += 1;
                return .{ .slot = @intCast(idx), .generation = slot.generation };
            }
        }
        return SchedulerError.TaskTableFull;
    }

    fn resolveSlot(self: *Scheduler, handle: TaskHandle) ?*TaskSlot {
        if (handle.slot >= self.tasks.len) return null;
        const slot = &self.tasks[handle.slot];
        if (!slot.active or slot.generation != handle.generation) return null;
        return slot;
    }
};

/// Signed-delta wraparound-safe check: true when `now_ms >= deadline_ms` modulo 2^64.
pub fn isDue(now_ms: u64, deadline_ms: u64) bool {
    const diff: i64 = @bitCast(now_ms -% deadline_ms);
    return diff >= 0;
}

/// Wraparound-safe remaining milliseconds until `deadline_ms` (`0` if already due).
pub fn remainingMs(now_ms: u64, deadline_ms: u64) u64 {
    if (isDue(now_ms, deadline_ms)) return 0;
    return deadline_ms -% now_ms;
}

test "Scheduler planSleep and nextWakeMs handle empty queue and far deadlines safely" {
    var sched = Scheduler{};
    const empty_plan = sched.planSleep(1_000, 10, 500, true);
    try std.testing.expectEqual(SleepKind.deep_sleep, empty_plan.kind);
    try std.testing.expectEqual(@as(?u32, null), empty_plan.wake_after_ms);
    var dummy: u8 = 0;
    const cb = struct {
        fn f(_: *anyopaque, _: u64) void {}
    }.f;
    _ = try sched.scheduleOnce(1_000, 50, &dummy, cb);
    _ = try sched.scheduleOnce(1_000, 20, &dummy, cb);
    try std.testing.expectEqual(@as(?u32, 20), sched.nextWakeMs(1_000));
}

const testing = std.testing;
const os = @import("fw_os.zig");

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

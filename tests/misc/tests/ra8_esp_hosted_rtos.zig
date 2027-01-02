// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_esp_hosted_rtos`.

const std = @import("std");
const esp = @import("esp_hosted_helpers.zig");
const ep = esp.ep;
const err = @import("fw_core").err;

const t_rtos_exhaustion_period_ms: i32 = 10;
const t_rtos_ticks_pre_wrap: u32 = 0xFFFFFF00;
const t_rtos_ticks_late_pre_wrap: u32 = 0xFFFFFFF0;
const hosted_block_max_int: i32 = -1;

var funcs: ep.types.HostedOsiFuncs = .{};
var timer_hits: u32 = 0;
var thread_arg_seen: ?*const anyopaque = null;

fn resetPort() !void {
    if (ep.rtos.rtosIsReady()) {
        _ = ep.rtos.rtosDeinit();
    }
    esp.rtosShimReset();
    funcs = .{};
    try std.testing.expectEqual(err.ok, ep.rtos.rtosInit());
    try std.testing.expectEqual(err.ok, ep.rtos.rtosBind(&funcs));
    try std.testing.expectEqual(err.ok, ep.rtos_pool.rtosBindPool(&funcs));
    try std.testing.expectEqual(err.ok, ep.rtos_sync.rtosBindSync(&funcs));
    timer_hits = 0;
    thread_arg_seen = null;
}

fn cleanupPort() void {
    if (ep.rtos.rtosIsReady()) {
        _ = ep.rtos.rtosDeinit();
    }
}

fn timerCb(arg: ?*anyopaque) void {
    _ = arg;
    timer_hits += 1;
}

fn threadBody(arg: ?*const anyopaque) void {
    thread_arg_seen = arg;
}

test "ms_to_ticks maps 0 / positive / negative / HOSTED_BLOCK_MAX" {
    try std.testing.expectEqual(@as(u32, 0), ep.rtos.rtosMsToTicks(0));
    try std.testing.expectEqual(@as(u32, 250), ep.rtos.rtosMsToTicks(250));
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), ep.rtos.rtosMsToTicks(-1));
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), ep.rtos.rtosMsToTicks(hosted_block_max_int));
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), ep.rtos.rtosMsToTicks(-100_000));
}

test "queue_words rounds up and rejects over sixteen words" {
    try std.testing.expectEqual(@as(u32, 7), ep.rtos_pool.rtosQueueWords(28));
    try std.testing.expectEqual(@as(u32, 8), ep.rtos_pool.rtosQueueWords(29));
    try std.testing.expectEqual(@as(u32, 1), ep.rtos_pool.rtosQueueWords(1));
    try std.testing.expectEqual(@as(u32, 16), ep.rtos_pool.rtosQueueWords(64));
    try std.testing.expectEqual(@as(u32, 0), ep.rtos_pool.rtosQueueWords(0));
    try std.testing.expectEqual(@as(u32, 0), ep.rtos_pool.rtosQueueWords(65));
    try std.testing.expectEqual(@as(u32, 0), ep.rtos_pool.rtosQueueWords(68));
}

test "us_spin_iters guards zero inputs and clamps long spins" {
    try std.testing.expectEqual(@as(u32, 250), ep.rtos.rtosUsSpinIters(1_000_000_000, 1));
    try std.testing.expectEqual(@as(u32, 0), ep.rtos.rtosUsSpinIters(0, 1));
    try std.testing.expectEqual(@as(u32, 0), ep.rtos.rtosUsSpinIters(1_000_000_000, 0));
    try std.testing.expectEqual(@as(u32, 1), ep.rtos.rtosUsSpinIters(100_000, 1));
    try std.testing.expectEqual(@as(u32, 249_750), ep.rtos.rtosUsSpinIters(1_000_000_000, 999));
    try std.testing.expectEqual(@as(u32, 250_000), ep.rtos.rtosUsSpinIters(1_000_000_000, 5_000));
}

test "slot_take claims free rows then reports the table full" {
    var used: [3]bool = .{ false, false, false };
    try std.testing.expectEqual(@as(u32, 3), ep.rtos.rtosSlotTake(null, 3));
    try std.testing.expectEqual(@as(u32, 0), ep.rtos.rtosSlotTake(&used, 3));
    try std.testing.expectEqual(@as(u32, 1), ep.rtos.rtosSlotTake(&used, 3));
    try std.testing.expectEqual(@as(u32, 2), ep.rtos.rtosSlotTake(&used, 3));
    try std.testing.expectEqual(@as(u32, 3), ep.rtos.rtosSlotTake(&used, 3));
}

test "slot_index resolves only live rows of the named table" {
    var rows: [2]u64 = .{ 0, 0 };
    var used: [2]bool = .{ true, true };
    var elsewhere: u32 = 0;

    try std.testing.expectEqual(@as(u32, 1), ep.rtos.rtosSlotIndex(&rows[1], &rows, @sizeOf(u64), 2, &used));
    try std.testing.expectEqual(@as(u32, 2), ep.rtos.rtosSlotIndex(null, &rows, @sizeOf(u64), 2, &used));
    try std.testing.expectEqual(@as(u32, 2), ep.rtos.rtosSlotIndex(&rows[1], null, @sizeOf(u64), 2, &used));
    try std.testing.expectEqual(@as(u32, 2), ep.rtos.rtosSlotIndex(&rows[1], &rows, @sizeOf(u64), 2, null));
    try std.testing.expectEqual(@as(u32, 2), ep.rtos.rtosSlotIndex(&elsewhere, &rows, @sizeOf(u64), 2, &used));
    used[1] = false;
    try std.testing.expectEqual(@as(u32, 2), ep.rtos.rtosSlotIndex(&rows[1], &rows, @sizeOf(u64), 2, &used));
}

test "init rejects a second call; deinit rejects an uninitialised port" {
    defer cleanupPort();
    cleanupPort();
    esp.rtosShimReset();
    try std.testing.expect(!ep.rtos.rtosIsReady());
    try std.testing.expectEqual(err.not_initialized, ep.rtos.rtosDeinit());
    try std.testing.expectEqual(err.ok, ep.rtos.rtosInit());
    try std.testing.expect(ep.rtos.rtosIsReady());
    try std.testing.expectEqual(err.invalid_state, ep.rtos.rtosInit());
    try std.testing.expectEqual(err.ok, ep.rtos.rtosDeinit());
    try std.testing.expect(!ep.rtos.rtosIsReady());
}

test "init reports a refused byte pool" {
    defer cleanupPort();
    cleanupPort();
    esp.rtosShimReset();
    esp.rtosShimArm(ep.rtos_ops.RtosShimFamily.pool, ep.rtos_ops.status_no_memory);
    try std.testing.expectEqual(err.rtos_error, ep.rtos.rtosInit());
    try std.testing.expect(!ep.rtos.rtosIsReady());
}

test "each binder fills its own rows and rejects a null table" {
    var table: ep.types.HostedOsiFuncs = .{};
    try std.testing.expectEqual(err.null_ptr, ep.rtos.rtosBind(null));
    try std.testing.expectEqual(err.null_ptr, ep.rtos_pool.rtosBindPool(null));
    try std.testing.expectEqual(err.null_ptr, ep.rtos_sync.rtosBindSync(null));

    try std.testing.expectEqual(err.ok, ep.rtos.rtosBind(&table));
    try std.testing.expect(table._h_thread_create != null);
    try std.testing.expect(table._h_get_time_ms != null);
    try std.testing.expect(table._h_malloc == null);
    try std.testing.expect(table._h_create_mutex == null);

    try std.testing.expectEqual(err.ok, ep.rtos_pool.rtosBindPool(&table));
    try std.testing.expect(table._h_malloc != null);
    try std.testing.expect(table._h_create_queue != null);
    try std.testing.expect(table._h_create_mutex == null);

    try std.testing.expectEqual(err.ok, ep.rtos_sync.rtosBindSync(&table));
    try std.testing.expect(table._h_create_mutex != null);
    try std.testing.expect(table._h_post_semaphore_from_isr != null);
}

test "thread create bounds, entry shim, cancel, fixed table" {
    defer cleanupPort();
    try resetPort();
    var marker: i32 = 0;
    try std.testing.expect(funcs._h_thread_create.?("t", esp.DFLT_TASK_PRIO, 4096, null, &marker) == null);
    try std.testing.expect(funcs._h_thread_create.?("t", esp.DFLT_TASK_PRIO, 64, threadBody, &marker) == null);
    try std.testing.expect(funcs._h_thread_create.?("t", esp.DFLT_TASK_PRIO, 8192, threadBody, &marker) == null);

    const t = funcs._h_thread_create.?("spi_trans", esp.DFLT_TASK_PRIO, esp.DFLT_TASK_STACK_SIZE, threadBody, &marker);
    try std.testing.expect(t != null);
    const cb: *const ep.rtos_ops.RtosThread = @ptrCast(@alignCast(t.?));
    try std.testing.expectEqual(@as(u32, esp.DFLT_TASK_PRIO), cb.priority);
    try std.testing.expectEqual(@as(ep.rtos_ops.Word, esp.DFLT_TASK_STACK_SIZE), cb.stack_size);
    cb.entry.?(cb.input);
    try std.testing.expect(thread_arg_seen == @as(?*const anyopaque, &marker));

    const t2 = funcs._h_thread_create.?("an_extremely_long_thread_name", esp.DFLT_TASK_PRIO, esp.DFLT_TASK_STACK_SIZE, threadBody, null);
    try std.testing.expect(t2 != null);
    const t3 = funcs._h_thread_create.?(null, esp.DFLT_TASK_PRIO, esp.DFLT_TASK_STACK_SIZE, threadBody, null);
    try std.testing.expect(t3 != null);
    const t4 = funcs._h_thread_create.?("d", esp.DFLT_TASK_PRIO, esp.DFLT_TASK_STACK_SIZE, threadBody, null);
    try std.testing.expect(t4 != null);
    try std.testing.expect(funcs._h_thread_create.?("e", esp.DFLT_TASK_PRIO, esp.DFLT_TASK_STACK_SIZE, threadBody, null) == null);

    try std.testing.expectEqual(ep.types.RET_INVALID, funcs._h_thread_cancel.?(null));
    try std.testing.expectEqual(ep.types.RET_OK, funcs._h_thread_cancel.?(t));
    try std.testing.expectEqual(ep.types.RET_INVALID, funcs._h_thread_cancel.?(t));
    try std.testing.expectEqual(ep.types.RET_OK, funcs._h_thread_cancel.?(t2));
    try std.testing.expectEqual(ep.types.RET_OK, funcs._h_thread_cancel.?(t3));
    try std.testing.expectEqual(ep.types.RET_OK, funcs._h_thread_cancel.?(t4));

    try std.testing.expectEqual(err.ok, ep.rtos.rtosDeinit());
    try std.testing.expect(funcs._h_thread_create.?("t", esp.DFLT_TASK_PRIO, esp.DFLT_TASK_STACK_SIZE, threadBody, null) == null);
}

test "one-shot timers stop after one expiry; periodic ones repeat" {
    defer cleanupPort();
    try resetPort();
    try std.testing.expect(funcs._h_timer_start.?("t", 50, ep.types.H_TIMER_TYPE_ONESHOT, null, null) == null);
    try std.testing.expect(funcs._h_timer_start.?("t", 0, ep.types.H_TIMER_TYPE_ONESHOT, timerCb, null) == null);
    try std.testing.expect(funcs._h_timer_start.?("t", 50, 99, timerCb, null) == null);

    const one = funcs._h_timer_start.?("once", 50, ep.types.H_TIMER_TYPE_ONESHOT, timerCb, null);
    try std.testing.expect(one != null);
    const one_tm: *ep.rtos_ops.RtosTimer = @ptrCast(@alignCast(one.?));
    try std.testing.expectEqual(@as(ep.rtos_ops.Word, 0), one_tm.reschedule);
    try std.testing.expect(esp.rtosShimFireTimer(one_tm));
    try std.testing.expectEqual(@as(u32, 1), timer_hits);
    try std.testing.expect(!one_tm.active);
    try std.testing.expect(!esp.rtosShimFireTimer(one_tm));

    const rep = funcs._h_timer_start.?("rep", 20, ep.types.H_TIMER_TYPE_PERIODIC, timerCb, null);
    try std.testing.expect(rep != null);
    const rep_tm: *ep.rtos_ops.RtosTimer = @ptrCast(@alignCast(rep.?));
    try std.testing.expectEqual(@as(ep.rtos_ops.Word, 20), rep_tm.reschedule);
    try std.testing.expect(esp.rtosShimFireTimer(rep_tm));
    try std.testing.expect(esp.rtosShimFireTimer(rep_tm));
    try std.testing.expectEqual(@as(u32, 3), timer_hits);
    try std.testing.expect(rep_tm.active);

    try std.testing.expectEqual(ep.types.RET_INVALID, funcs._h_timer_stop.?(null));
    try std.testing.expectEqual(ep.types.RET_OK, funcs._h_timer_stop.?(one));
    try std.testing.expectEqual(ep.types.RET_OK, funcs._h_timer_stop.?(rep));
    try std.testing.expectEqual(ep.types.RET_INVALID, funcs._h_timer_stop.?(rep));
    try std.testing.expectEqual(err.ok, ep.rtos.rtosDeinit());
    try std.testing.expect(funcs._h_timer_start.?("down", 50, ep.types.H_TIMER_TYPE_ONESHOT, timerCb, null) == null);
}

test "timer table refuses beyond its budget and recovers on stop" {
    defer cleanupPort();
    try resetPort();
    var timers: [ep.types.ra8_esp_hosted_max_timers]?*anyopaque = @splat(null);
    for (&timers) |*slot| {
        slot.* = funcs._h_timer_start.?("t", t_rtos_exhaustion_period_ms, ep.types.H_TIMER_TYPE_PERIODIC, timerCb, null);
        try std.testing.expect(slot.* != null);
    }
    try std.testing.expect(funcs._h_timer_start.?("t", t_rtos_exhaustion_period_ms, ep.types.H_TIMER_TYPE_PERIODIC, timerCb, null) == null);
    try std.testing.expectEqual(ep.types.RET_OK, funcs._h_timer_stop.?(timers[0]));
    timers[0] = funcs._h_timer_start.?("t", t_rtos_exhaustion_period_ms, ep.types.H_TIMER_TYPE_PERIODIC, timerCb, null);
    try std.testing.expect(timers[0] != null);
    for (timers) |slot| {
        try std.testing.expectEqual(ep.types.RET_OK, funcs._h_timer_stop.?(slot));
    }
}

test "get_time_ms extends across a 32-bit tick rollover" {
    defer cleanupPort();
    try resetPort();
    esp.rtosShimSetTicks(t_rtos_ticks_pre_wrap);
    const before = funcs._h_get_time_ms.?();
    try std.testing.expectEqual(@as(u64, t_rtos_ticks_pre_wrap), before);

    esp.rtosShimSetTicks(t_rtos_ticks_late_pre_wrap);
    const later = funcs._h_get_time_ms.?();
    try std.testing.expectEqual(@as(u64, t_rtos_ticks_late_pre_wrap), later);

    esp.rtosShimSetTicks(0x00000010);
    const wrapped = funcs._h_get_time_ms.?();
    try std.testing.expectEqual(@as(u64, 0x100000010), wrapped);
    try std.testing.expect(wrapped > later);

    esp.rtosShimSetTicks(0x00000020);
    try std.testing.expectEqual(@as(u64, 0x100000020), funcs._h_get_time_ms.?());

    try std.testing.expectEqual(err.ok, ep.rtos.rtosDeinit());
    try std.testing.expectEqual(@as(u64, 0), funcs._h_get_time_ms.?());
}

test "sleeps advance the kernel clock; usleep splits; delays spin" {
    defer cleanupPort();
    try resetPort();
    esp.rtosShimSetTicks(0);

    try std.testing.expectEqual(@as(u32, 7), funcs._h_msleep.?(7));
    try std.testing.expectEqual(@as(ep.rtos_ops.Word, 7), esp.rtosShim().ticks);
    try std.testing.expectEqual(@as(u32, 2), funcs._h_sleep.?(2));
    try std.testing.expectEqual(@as(ep.rtos_ops.Word, 2007), esp.rtosShim().ticks);

    const sleeps_before = esp.rtosShim().sleeps;
    try std.testing.expectEqual(@as(u32, 0), funcs._h_usleep.?(0));
    try std.testing.expectEqual(@as(u32, 250), funcs._h_usleep.?(250));
    try std.testing.expectEqual(sleeps_before, esp.rtosShim().sleeps);
    try std.testing.expectEqual(@as(ep.rtos_ops.Word, 2007), esp.rtosShim().ticks);

    try std.testing.expectEqual(@as(u32, 2500), funcs._h_usleep.?(2500));
    try std.testing.expectEqual(sleeps_before + 1, esp.rtosShim().sleeps);
    try std.testing.expectEqual(@as(ep.rtos_ops.Word, 2009), esp.rtosShim().ticks);

    try std.testing.expectEqual(@as(u32, 0), esp.rtosShim().relinquishes);
    funcs._h_thread_yield.?();
    try std.testing.expectEqual(@as(u32, 1), esp.rtosShim().relinquishes);

    try std.testing.expectEqual(@as(u32, 100), funcs._h_blocking_delay.?(100));
    try std.testing.expectEqual(@as(u32, 2_000_000), funcs._h_blocking_delay.?(2_000_000));
    try std.testing.expectEqual(@as(ep.rtos_ops.Word, 2009), esp.rtosShim().ticks);

    try std.testing.expectEqual(err.ok, ep.rtos.rtosDeinit());
    try std.testing.expectEqual(@as(u32, 5), funcs._h_msleep.?(5));
    try std.testing.expectEqual(@as(ep.rtos_ops.Word, 2009), esp.rtosShim().ticks);
    funcs._h_thread_yield.?();
    try std.testing.expectEqual(@as(u32, 1), esp.rtosShim().relinquishes);
}

test "deinit releases every outstanding object" {
    defer cleanupPort();
    try resetPort();
    try std.testing.expect(funcs._h_create_queue.?(4, 28) != null);
    try std.testing.expect(funcs._h_create_mutex.?() != null);
    try std.testing.expect(funcs._h_create_semaphore.?(1) != null);
    try std.testing.expect(funcs._h_timer_start.?("t", 10, ep.types.H_TIMER_TYPE_PERIODIC, timerCb, null) != null);
    try std.testing.expect(funcs._h_thread_create.?("t", esp.DFLT_TASK_PRIO, esp.DFLT_TASK_STACK_SIZE, threadBody, null) != null);
    try std.testing.expect(funcs._h_malloc.?(64) != null);

    try std.testing.expectEqual(err.ok, ep.rtos.rtosDeinit());
    try std.testing.expect(!ep.rtos.rtosIsReady());

    try std.testing.expectEqual(err.ok, ep.rtos.rtosInit());
    for (0..ep.types.ra8_esp_hosted_max_mutexes) |_| {
        try std.testing.expect(funcs._h_create_mutex.?() != null);
    }
    for (0..ep.types.ra8_esp_hosted_max_timers) |_| {
        try std.testing.expect(funcs._h_timer_start.?("t", 10, ep.types.H_TIMER_TYPE_PERIODIC, timerCb, null) != null);
    }
    for (0..ep.types.ra8_esp_hosted_max_threads) |_| {
        try std.testing.expect(funcs._h_thread_create.?("t", esp.DFLT_TASK_PRIO, esp.DFLT_TASK_STACK_SIZE, threadBody, null) != null);
    }
    try std.testing.expectEqual(err.ok, ep.rtos.rtosDeinit());
}

test "deinit reports a refused delete" {
    defer cleanupPort();
    try resetPort();
    try std.testing.expect(funcs._h_create_queue.?(4, 28) != null);
    esp.rtosShimArm(ep.rtos_ops.RtosShimFamily.queue, ep.rtos_ops.status_queue_error);
    try std.testing.expectEqual(err.rtos_error, ep.rtos.rtosDeinit());
    try std.testing.expect(!ep.rtos.rtosIsReady());

    try resetPort();
    try std.testing.expect(funcs._h_timer_start.?("t", 10, ep.types.H_TIMER_TYPE_PERIODIC, timerCb, null) != null);
    esp.rtosShimArm(ep.rtos_ops.RtosShimFamily.timer, ep.rtos_ops.status_timer_error);
    try std.testing.expectEqual(err.rtos_error, ep.rtos.rtosDeinit());

    try resetPort();
    try std.testing.expect(funcs._h_thread_create.?("t", esp.DFLT_TASK_PRIO, esp.DFLT_TASK_STACK_SIZE, threadBody, null) != null);
    esp.rtosShimArm(ep.rtos_ops.RtosShimFamily.thread, ep.rtos_ops.status_thread_error);
    try std.testing.expectEqual(err.rtos_error, ep.rtos.rtosDeinit());

    try resetPort();
    try std.testing.expect(funcs._h_create_semaphore.?(1) != null);
    esp.rtosShimArm(ep.rtos_ops.RtosShimFamily.semaphore, ep.rtos_ops.status_semaphore_error);
    try std.testing.expectEqual(err.rtos_error, ep.rtos.rtosDeinit());

    try resetPort();
    try std.testing.expect(funcs._h_create_mutex.?() != null);
    esp.rtosShimArm(ep.rtos_ops.RtosShimFamily.mutex, ep.rtos_ops.status_mutex_error);
    try std.testing.expectEqual(err.rtos_error, ep.rtos.rtosDeinit());
    try std.testing.expect(!ep.rtos.rtosIsReady());
}

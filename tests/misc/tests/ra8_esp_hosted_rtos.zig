// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_esp_hosted_rtos`.

const std = @import("std");
const c = @import("misc_esp_api");

const t_rtos_exhaustion_period_ms: i32 = 10;
const t_rtos_ticks_pre_wrap: u32 = 0xFFFFFF00;
const t_rtos_ticks_late_pre_wrap: u32 = 0xFFFFFFF0;
const hosted_block_max_int: i32 = -1;

var funcs: c.HostedOsiFuncs = std.mem.zeroes(c.HostedOsiFuncs);
var timer_hits: u32 = 0;
var thread_arg_seen: ?*const anyopaque = null;

fn resetPort() !void {
    if (c.priv_ra8_esp_hosted_rtos_is_ready()) {
        _ = c.priv_ra8_esp_hosted_rtos_deinit();
    }
    c.internal_ra8_esp_hosted_tx_shim_reset();
    funcs = std.mem.zeroes(c.HostedOsiFuncs);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_bind(&funcs));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_bind_pool(&funcs));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_bind_sync(&funcs));
    timer_hits = 0;
    thread_arg_seen = null;
}

fn cleanupPort() void {
    if (c.priv_ra8_esp_hosted_rtos_is_ready()) {
        _ = c.priv_ra8_esp_hosted_rtos_deinit();
    }
}

fn timerCb(arg: ?*anyopaque) callconv(.c) void {
    _ = arg;
    timer_hits += 1;
}

fn threadBody(arg: ?*const anyopaque) callconv(.c) void {
    thread_arg_seen = arg;
}

test "ms_to_ticks maps 0 / positive / negative / HOSTED_BLOCK_MAX" {
    try std.testing.expectEqual(@as(u32, 0), c.priv_ra8_esp_hosted_rtos_ms_to_ticks(0));
    try std.testing.expectEqual(@as(u32, 250), c.priv_ra8_esp_hosted_rtos_ms_to_ticks(250));
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), c.priv_ra8_esp_hosted_rtos_ms_to_ticks(-1));
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), c.priv_ra8_esp_hosted_rtos_ms_to_ticks(hosted_block_max_int));
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), c.priv_ra8_esp_hosted_rtos_ms_to_ticks(-100_000));
}

test "queue_words rounds up and rejects over sixteen words" {
    try std.testing.expectEqual(@as(u32, 7), c.priv_ra8_esp_hosted_rtos_queue_words(28));
    try std.testing.expectEqual(@as(u32, 8), c.priv_ra8_esp_hosted_rtos_queue_words(29));
    try std.testing.expectEqual(@as(u32, 1), c.priv_ra8_esp_hosted_rtos_queue_words(1));
    try std.testing.expectEqual(@as(u32, 16), c.priv_ra8_esp_hosted_rtos_queue_words(64));
    try std.testing.expectEqual(@as(u32, 0), c.priv_ra8_esp_hosted_rtos_queue_words(0));
    try std.testing.expectEqual(@as(u32, 0), c.priv_ra8_esp_hosted_rtos_queue_words(65));
    try std.testing.expectEqual(@as(u32, 0), c.priv_ra8_esp_hosted_rtos_queue_words(68));
}

test "us_spin_iters guards zero inputs and clamps long spins" {
    try std.testing.expectEqual(@as(u32, 250), c.priv_ra8_esp_hosted_rtos_us_spin_iters(1_000_000_000, 1));
    try std.testing.expectEqual(@as(u32, 0), c.priv_ra8_esp_hosted_rtos_us_spin_iters(0, 1));
    try std.testing.expectEqual(@as(u32, 0), c.priv_ra8_esp_hosted_rtos_us_spin_iters(1_000_000_000, 0));
    try std.testing.expectEqual(@as(u32, 1), c.priv_ra8_esp_hosted_rtos_us_spin_iters(100_000, 1));
    try std.testing.expectEqual(@as(u32, 249_750), c.priv_ra8_esp_hosted_rtos_us_spin_iters(1_000_000_000, 999));
    try std.testing.expectEqual(@as(u32, 250_000), c.priv_ra8_esp_hosted_rtos_us_spin_iters(1_000_000_000, 5_000));
}

test "slot_take claims free rows then reports the table full" {
    var used: [3]bool = .{ false, false, false };
    try std.testing.expectEqual(@as(u32, 3), c.priv_ra8_esp_hosted_rtos_slot_take(null, 3));
    try std.testing.expectEqual(@as(u32, 0), c.priv_ra8_esp_hosted_rtos_slot_take(&used, 3));
    try std.testing.expectEqual(@as(u32, 1), c.priv_ra8_esp_hosted_rtos_slot_take(&used, 3));
    try std.testing.expectEqual(@as(u32, 2), c.priv_ra8_esp_hosted_rtos_slot_take(&used, 3));
    try std.testing.expectEqual(@as(u32, 3), c.priv_ra8_esp_hosted_rtos_slot_take(&used, 3));
}

test "slot_index resolves only live rows of the named table" {
    var rows: [2]u64 = .{ 0, 0 };
    var used: [2]bool = .{ true, true };
    var elsewhere: u32 = 0;

    try std.testing.expectEqual(@as(u32, 1), c.priv_ra8_esp_hosted_rtos_slot_index(&rows[1], &rows, @sizeOf(u64), 2, &used));
    try std.testing.expectEqual(@as(u32, 2), c.priv_ra8_esp_hosted_rtos_slot_index(null, &rows, @sizeOf(u64), 2, &used));
    try std.testing.expectEqual(@as(u32, 2), c.priv_ra8_esp_hosted_rtos_slot_index(&rows[1], null, @sizeOf(u64), 2, &used));
    try std.testing.expectEqual(@as(u32, 2), c.priv_ra8_esp_hosted_rtos_slot_index(&rows[1], &rows, @sizeOf(u64), 2, null));
    try std.testing.expectEqual(@as(u32, 2), c.priv_ra8_esp_hosted_rtos_slot_index(&elsewhere, &rows, @sizeOf(u64), 2, &used));
    used[1] = false;
    try std.testing.expectEqual(@as(u32, 2), c.priv_ra8_esp_hosted_rtos_slot_index(&rows[1], &rows, @sizeOf(u64), 2, &used));
}

test "init rejects a second call; deinit rejects an uninitialised port" {
    defer cleanupPort();
    cleanupPort();
    c.internal_ra8_esp_hosted_tx_shim_reset();
    try std.testing.expect(!c.priv_ra8_esp_hosted_rtos_is_ready());
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_init());
    try std.testing.expect(c.priv_ra8_esp_hosted_rtos_is_ready());
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.priv_ra8_esp_hosted_rtos_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expect(!c.priv_ra8_esp_hosted_rtos_is_ready());
}

test "init reports a refused byte pool" {
    defer cleanupPort();
    cleanupPort();
    c.internal_ra8_esp_hosted_tx_shim_reset();
    c.internal_ra8_esp_hosted_tx_shim_arm(c.k_ra8_esp_hosted_tx_shim_family_pool, c.TX_NO_MEMORY);
    try std.testing.expectEqual(c.k_ra8_err_rtos_error, c.priv_ra8_esp_hosted_rtos_init());
    try std.testing.expect(!c.priv_ra8_esp_hosted_rtos_is_ready());
}

test "each binder fills its own rows and rejects a null table" {
    var table = std.mem.zeroes(c.HostedOsiFuncs);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_esp_hosted_rtos_bind(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_esp_hosted_rtos_bind_pool(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_esp_hosted_rtos_bind_sync(null));

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_bind(&table));
    try std.testing.expect(table._h_thread_create != null);
    try std.testing.expect(table._h_get_time_ms != null);
    try std.testing.expect(table._h_malloc == null);
    try std.testing.expect(table._h_create_mutex == null);

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_bind_pool(&table));
    try std.testing.expect(table._h_malloc != null);
    try std.testing.expect(table._h_create_queue != null);
    try std.testing.expect(table._h_create_mutex == null);

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_bind_sync(&table));
    try std.testing.expect(table._h_create_mutex != null);
    try std.testing.expect(table._h_post_semaphore_from_isr != null);
}

test "thread create bounds, entry shim, cancel, fixed table" {
    defer cleanupPort();
    try resetPort();
    var marker: i32 = 0;
    try std.testing.expect(funcs._h_thread_create.?("t", c.DFLT_TASK_PRIO, 4096, null, &marker) == null);
    try std.testing.expect(funcs._h_thread_create.?("t", c.DFLT_TASK_PRIO, 64, threadBody, &marker) == null);
    try std.testing.expect(funcs._h_thread_create.?("t", c.DFLT_TASK_PRIO, 8192, threadBody, &marker) == null);

    const t = funcs._h_thread_create.?("spi_trans", c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, threadBody, &marker);
    try std.testing.expect(t != null);
    const cb: *const c.TX_THREAD = @ptrCast(@alignCast(t.?));
    try std.testing.expectEqual(@as(c.UINT, c.DFLT_TASK_PRIO), cb.priority);
    try std.testing.expectEqual(@as(c.ULONG, c.DFLT_TASK_STACK_SIZE), cb.stack_size);
    cb.entry.?(cb.input);
    try std.testing.expect(thread_arg_seen == @as(?*const anyopaque, &marker));

    const t2 = funcs._h_thread_create.?("an_extremely_long_thread_name", c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, threadBody, null);
    try std.testing.expect(t2 != null);
    const t3 = funcs._h_thread_create.?(null, c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, threadBody, null);
    try std.testing.expect(t3 != null);
    const t4 = funcs._h_thread_create.?("d", c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, threadBody, null);
    try std.testing.expect(t4 != null);
    try std.testing.expect(funcs._h_thread_create.?("e", c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, threadBody, null) == null);

    try std.testing.expectEqual(c.RET_INVALID, funcs._h_thread_cancel.?(null));
    try std.testing.expectEqual(c.RET_OK, funcs._h_thread_cancel.?(t));
    try std.testing.expectEqual(c.RET_INVALID, funcs._h_thread_cancel.?(t));
    try std.testing.expectEqual(c.RET_OK, funcs._h_thread_cancel.?(t2));
    try std.testing.expectEqual(c.RET_OK, funcs._h_thread_cancel.?(t3));
    try std.testing.expectEqual(c.RET_OK, funcs._h_thread_cancel.?(t4));

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expect(funcs._h_thread_create.?("t", c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, threadBody, null) == null);
}

test "one-shot timers stop after one expiry; periodic ones repeat" {
    defer cleanupPort();
    try resetPort();
    try std.testing.expect(funcs._h_timer_start.?("t", 50, c.H_TIMER_TYPE_ONESHOT, null, null) == null);
    try std.testing.expect(funcs._h_timer_start.?("t", 0, c.H_TIMER_TYPE_ONESHOT, timerCb, null) == null);
    try std.testing.expect(funcs._h_timer_start.?("t", 50, 99, timerCb, null) == null);

    const one = funcs._h_timer_start.?("once", 50, c.H_TIMER_TYPE_ONESHOT, timerCb, null);
    try std.testing.expect(one != null);
    const one_tm: *c.TX_TIMER = @ptrCast(@alignCast(one.?));
    try std.testing.expectEqual(@as(c.ULONG, 0), one_tm.reschedule);
    try std.testing.expect(c.internal_ra8_esp_hosted_tx_shim_fire_timer(one_tm));
    try std.testing.expectEqual(@as(u32, 1), timer_hits);
    try std.testing.expect(!one_tm.active);
    try std.testing.expect(!c.internal_ra8_esp_hosted_tx_shim_fire_timer(one_tm));

    const rep = funcs._h_timer_start.?("rep", 20, c.H_TIMER_TYPE_PERIODIC, timerCb, null);
    try std.testing.expect(rep != null);
    const rep_tm: *c.TX_TIMER = @ptrCast(@alignCast(rep.?));
    try std.testing.expectEqual(@as(c.ULONG, 20), rep_tm.reschedule);
    try std.testing.expect(c.internal_ra8_esp_hosted_tx_shim_fire_timer(rep_tm));
    try std.testing.expect(c.internal_ra8_esp_hosted_tx_shim_fire_timer(rep_tm));
    try std.testing.expectEqual(@as(u32, 3), timer_hits);
    try std.testing.expect(rep_tm.active);

    try std.testing.expectEqual(c.RET_INVALID, funcs._h_timer_stop.?(null));
    try std.testing.expectEqual(c.RET_OK, funcs._h_timer_stop.?(one));
    try std.testing.expectEqual(c.RET_OK, funcs._h_timer_stop.?(rep));
    try std.testing.expectEqual(c.RET_INVALID, funcs._h_timer_stop.?(rep));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expect(funcs._h_timer_start.?("down", 50, c.H_TIMER_TYPE_ONESHOT, timerCb, null) == null);
}

test "timer table refuses beyond its budget and recovers on stop" {
    defer cleanupPort();
    try resetPort();
    var timers: [c.k_ra8_esp_hosted_max_timers]?*anyopaque = @splat(null);
    for (&timers) |*slot| {
        slot.* = funcs._h_timer_start.?("t", t_rtos_exhaustion_period_ms, c.H_TIMER_TYPE_PERIODIC, timerCb, null);
        try std.testing.expect(slot.* != null);
    }
    try std.testing.expect(funcs._h_timer_start.?("t", t_rtos_exhaustion_period_ms, c.H_TIMER_TYPE_PERIODIC, timerCb, null) == null);
    try std.testing.expectEqual(c.RET_OK, funcs._h_timer_stop.?(timers[0]));
    timers[0] = funcs._h_timer_start.?("t", t_rtos_exhaustion_period_ms, c.H_TIMER_TYPE_PERIODIC, timerCb, null);
    try std.testing.expect(timers[0] != null);
    for (timers) |slot| {
        try std.testing.expectEqual(c.RET_OK, funcs._h_timer_stop.?(slot));
    }
}

test "get_time_ms extends across a 32-bit tick rollover" {
    defer cleanupPort();
    try resetPort();
    c.internal_ra8_esp_hosted_tx_shim_set_ticks(t_rtos_ticks_pre_wrap);
    const before = funcs._h_get_time_ms.?();
    try std.testing.expectEqual(@as(u64, t_rtos_ticks_pre_wrap), before);

    c.internal_ra8_esp_hosted_tx_shim_set_ticks(t_rtos_ticks_late_pre_wrap);
    const later = funcs._h_get_time_ms.?();
    try std.testing.expectEqual(@as(u64, t_rtos_ticks_late_pre_wrap), later);

    c.internal_ra8_esp_hosted_tx_shim_set_ticks(0x00000010);
    const wrapped = funcs._h_get_time_ms.?();
    try std.testing.expectEqual(@as(u64, 0x100000010), wrapped);
    try std.testing.expect(wrapped > later);

    c.internal_ra8_esp_hosted_tx_shim_set_ticks(0x00000020);
    try std.testing.expectEqual(@as(u64, 0x100000020), funcs._h_get_time_ms.?());

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expectEqual(@as(u64, 0), funcs._h_get_time_ms.?());
}

test "sleeps advance the kernel clock; usleep splits; delays spin" {
    defer cleanupPort();
    try resetPort();
    c.internal_ra8_esp_hosted_tx_shim_set_ticks(0);

    try std.testing.expectEqual(@as(u32, 7), funcs._h_msleep.?(7));
    try std.testing.expectEqual(@as(c.ULONG, 7), c.g_ra8_esp_hosted_tx_shim.ticks);
    try std.testing.expectEqual(@as(u32, 2), funcs._h_sleep.?(2));
    try std.testing.expectEqual(@as(c.ULONG, 2007), c.g_ra8_esp_hosted_tx_shim.ticks);

    const sleeps_before = c.g_ra8_esp_hosted_tx_shim.sleeps;
    try std.testing.expectEqual(@as(u32, 0), funcs._h_usleep.?(0));
    try std.testing.expectEqual(@as(u32, 250), funcs._h_usleep.?(250));
    try std.testing.expectEqual(sleeps_before, c.g_ra8_esp_hosted_tx_shim.sleeps);
    try std.testing.expectEqual(@as(c.ULONG, 2007), c.g_ra8_esp_hosted_tx_shim.ticks);

    try std.testing.expectEqual(@as(u32, 2500), funcs._h_usleep.?(2500));
    try std.testing.expectEqual(sleeps_before + 1, c.g_ra8_esp_hosted_tx_shim.sleeps);
    try std.testing.expectEqual(@as(c.ULONG, 2009), c.g_ra8_esp_hosted_tx_shim.ticks);

    try std.testing.expectEqual(@as(u32, 0), c.g_ra8_esp_hosted_tx_shim.relinquishes);
    funcs._h_thread_yield.?();
    try std.testing.expectEqual(@as(u32, 1), c.g_ra8_esp_hosted_tx_shim.relinquishes);

    try std.testing.expectEqual(@as(u32, 100), funcs._h_blocking_delay.?(100));
    try std.testing.expectEqual(@as(u32, 2_000_000), funcs._h_blocking_delay.?(2_000_000));
    try std.testing.expectEqual(@as(c.ULONG, 2009), c.g_ra8_esp_hosted_tx_shim.ticks);

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expectEqual(@as(u32, 5), funcs._h_msleep.?(5));
    try std.testing.expectEqual(@as(c.ULONG, 2009), c.g_ra8_esp_hosted_tx_shim.ticks);
    funcs._h_thread_yield.?();
    try std.testing.expectEqual(@as(u32, 1), c.g_ra8_esp_hosted_tx_shim.relinquishes);
}

test "deinit releases every outstanding object" {
    defer cleanupPort();
    try resetPort();
    try std.testing.expect(funcs._h_create_queue.?(4, 28) != null);
    try std.testing.expect(funcs._h_create_mutex.?() != null);
    try std.testing.expect(funcs._h_create_semaphore.?(1) != null);
    try std.testing.expect(funcs._h_timer_start.?("t", 10, c.H_TIMER_TYPE_PERIODIC, timerCb, null) != null);
    try std.testing.expect(funcs._h_thread_create.?("t", c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, threadBody, null) != null);
    try std.testing.expect(funcs._h_malloc.?(64) != null);

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expect(!c.priv_ra8_esp_hosted_rtos_is_ready());

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_init());
    for (0..c.k_ra8_esp_hosted_max_mutexes) |_| {
        try std.testing.expect(funcs._h_create_mutex.?() != null);
    }
    for (0..c.k_ra8_esp_hosted_max_timers) |_| {
        try std.testing.expect(funcs._h_timer_start.?("t", 10, c.H_TIMER_TYPE_PERIODIC, timerCb, null) != null);
    }
    for (0..c.k_ra8_esp_hosted_max_threads) |_| {
        try std.testing.expect(funcs._h_thread_create.?("t", c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, threadBody, null) != null);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
}

test "deinit reports a refused delete" {
    defer cleanupPort();
    try resetPort();
    try std.testing.expect(funcs._h_create_queue.?(4, 28) != null);
    c.internal_ra8_esp_hosted_tx_shim_arm(c.k_ra8_esp_hosted_tx_shim_family_queue, c.TX_QUEUE_ERROR);
    try std.testing.expectEqual(c.k_ra8_err_rtos_error, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expect(!c.priv_ra8_esp_hosted_rtos_is_ready());

    try resetPort();
    try std.testing.expect(funcs._h_timer_start.?("t", 10, c.H_TIMER_TYPE_PERIODIC, timerCb, null) != null);
    c.internal_ra8_esp_hosted_tx_shim_arm(c.k_ra8_esp_hosted_tx_shim_family_timer, c.TX_TIMER_ERROR);
    try std.testing.expectEqual(c.k_ra8_err_rtos_error, c.priv_ra8_esp_hosted_rtos_deinit());

    try resetPort();
    try std.testing.expect(funcs._h_thread_create.?("t", c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, threadBody, null) != null);
    c.internal_ra8_esp_hosted_tx_shim_arm(c.k_ra8_esp_hosted_tx_shim_family_thread, c.TX_THREAD_ERROR);
    try std.testing.expectEqual(c.k_ra8_err_rtos_error, c.priv_ra8_esp_hosted_rtos_deinit());

    try resetPort();
    try std.testing.expect(funcs._h_create_semaphore.?(1) != null);
    c.internal_ra8_esp_hosted_tx_shim_arm(c.k_ra8_esp_hosted_tx_shim_family_semaphore, c.TX_SEMAPHORE_ERROR);
    try std.testing.expectEqual(c.k_ra8_err_rtos_error, c.priv_ra8_esp_hosted_rtos_deinit());

    try resetPort();
    try std.testing.expect(funcs._h_create_mutex.?() != null);
    c.internal_ra8_esp_hosted_tx_shim_arm(c.k_ra8_esp_hosted_tx_shim_family_mutex, c.TX_MUTEX_ERROR);
    try std.testing.expectEqual(c.k_ra8_err_rtos_error, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expect(!c.priv_ra8_esp_hosted_rtos_is_ready());
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_esp_hosted_rtos.c`.

const std = @import("std");
const c = @import("misc_part2_esp_compat");

const k_t_rtos_exhaustion_period_ms: c_int = 10;
const k_t_rtos_ticks_pre_wrap: u32 = 0xFFFFFF00;
const k_t_rtos_ticks_late_pre_wrap: u32 = 0xFFFFFFF0;
const k_hosted_block_max_int: c_int = -1;

var s_funcs: c.hosted_osi_funcs_t = std.mem.zeroes(c.hosted_osi_funcs_t);
var s_timer_hits: u32 = 0;
var s_thread_arg_seen: ?*const anyopaque = null;

fn internalResetPort() !void {
    if (c.priv_ra8_esp_hosted_rtos_is_ready()) {
        _ = c.priv_ra8_esp_hosted_rtos_deinit();
    }
    c.internal_ra8_esp_hosted_tx_shim_reset();
    s_funcs = std.mem.zeroes(c.hosted_osi_funcs_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_bind(&s_funcs));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_bind_pool(&s_funcs));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_bind_sync(&s_funcs));
    s_timer_hits = 0;
    s_thread_arg_seen = null;
}

fn internalCleanupPort() void {
    if (c.priv_ra8_esp_hosted_rtos_is_ready()) {
        _ = c.priv_ra8_esp_hosted_rtos_deinit();
    }
}

fn internalTimerCb(arg: ?*anyopaque) callconv(.c) void {
    _ = arg;
    s_timer_hits += 1;
}

fn internalThreadBody(arg: ?*const anyopaque) callconv(.c) void {
    s_thread_arg_seen = arg;
}

test "ms_to_ticks maps 0 / positive / negative / HOSTED_BLOCK_MAX" {
    try std.testing.expectEqual(@as(u32, 0), c.priv_ra8_esp_hosted_rtos_ms_to_ticks(0));
    try std.testing.expectEqual(@as(u32, 250), c.priv_ra8_esp_hosted_rtos_ms_to_ticks(250));
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), c.priv_ra8_esp_hosted_rtos_ms_to_ticks(-1));
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), c.priv_ra8_esp_hosted_rtos_ms_to_ticks(k_hosted_block_max_int));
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
    defer internalCleanupPort();
    internalCleanupPort();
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
    defer internalCleanupPort();
    internalCleanupPort();
    c.internal_ra8_esp_hosted_tx_shim_reset();
    c.internal_ra8_esp_hosted_tx_shim_arm(c.k_ra8_esp_hosted_tx_shim_family_pool, c.TX_NO_MEMORY);
    try std.testing.expectEqual(c.k_ra8_err_rtos_error, c.priv_ra8_esp_hosted_rtos_init());
    try std.testing.expect(!c.priv_ra8_esp_hosted_rtos_is_ready());
}

test "each binder fills its own rows and rejects a null table" {
    var table = std.mem.zeroes(c.hosted_osi_funcs_t);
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
    defer internalCleanupPort();
    try internalResetPort();
    var marker: c_int = 0;
    try std.testing.expect(s_funcs._h_thread_create.?("t", c.DFLT_TASK_PRIO, 4096, null, &marker) == null);
    try std.testing.expect(s_funcs._h_thread_create.?("t", c.DFLT_TASK_PRIO, 64, internalThreadBody, &marker) == null);
    try std.testing.expect(s_funcs._h_thread_create.?("t", c.DFLT_TASK_PRIO, 8192, internalThreadBody, &marker) == null);

    const t = s_funcs._h_thread_create.?("spi_trans", c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, internalThreadBody, &marker);
    try std.testing.expect(t != null);
    const cb: *const c.TX_THREAD = @ptrCast(@alignCast(t.?));
    try std.testing.expectEqual(@as(c.UINT, c.DFLT_TASK_PRIO), cb.priority);
    try std.testing.expectEqual(@as(c.ULONG, c.DFLT_TASK_STACK_SIZE), cb.stack_size);
    cb.entry.?(cb.input);
    try std.testing.expect(s_thread_arg_seen == @as(?*const anyopaque, &marker));

    const t2 = s_funcs._h_thread_create.?("an_extremely_long_thread_name", c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, internalThreadBody, null);
    try std.testing.expect(t2 != null);
    const t3 = s_funcs._h_thread_create.?(null, c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, internalThreadBody, null);
    try std.testing.expect(t3 != null);
    const t4 = s_funcs._h_thread_create.?("d", c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, internalThreadBody, null);
    try std.testing.expect(t4 != null);
    try std.testing.expect(s_funcs._h_thread_create.?("e", c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, internalThreadBody, null) == null);

    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_thread_cancel.?(null));
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_thread_cancel.?(t));
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_thread_cancel.?(t));
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_thread_cancel.?(t2));
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_thread_cancel.?(t3));
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_thread_cancel.?(t4));

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expect(s_funcs._h_thread_create.?("t", c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, internalThreadBody, null) == null);
}

test "one-shot timers stop after one expiry; periodic ones repeat" {
    defer internalCleanupPort();
    try internalResetPort();
    try std.testing.expect(s_funcs._h_timer_start.?("t", 50, c.H_TIMER_TYPE_ONESHOT, null, null) == null);
    try std.testing.expect(s_funcs._h_timer_start.?("t", 0, c.H_TIMER_TYPE_ONESHOT, internalTimerCb, null) == null);
    try std.testing.expect(s_funcs._h_timer_start.?("t", 50, 99, internalTimerCb, null) == null);

    const one = s_funcs._h_timer_start.?("once", 50, c.H_TIMER_TYPE_ONESHOT, internalTimerCb, null);
    try std.testing.expect(one != null);
    const one_tm: *c.TX_TIMER = @ptrCast(@alignCast(one.?));
    try std.testing.expectEqual(@as(c.ULONG, 0), one_tm.reschedule);
    try std.testing.expect(c.internal_ra8_esp_hosted_tx_shim_fire_timer(one_tm));
    try std.testing.expectEqual(@as(u32, 1), s_timer_hits);
    try std.testing.expect(!one_tm.active);
    try std.testing.expect(!c.internal_ra8_esp_hosted_tx_shim_fire_timer(one_tm));

    const rep = s_funcs._h_timer_start.?("rep", 20, c.H_TIMER_TYPE_PERIODIC, internalTimerCb, null);
    try std.testing.expect(rep != null);
    const rep_tm: *c.TX_TIMER = @ptrCast(@alignCast(rep.?));
    try std.testing.expectEqual(@as(c.ULONG, 20), rep_tm.reschedule);
    try std.testing.expect(c.internal_ra8_esp_hosted_tx_shim_fire_timer(rep_tm));
    try std.testing.expect(c.internal_ra8_esp_hosted_tx_shim_fire_timer(rep_tm));
    try std.testing.expectEqual(@as(u32, 3), s_timer_hits);
    try std.testing.expect(rep_tm.active);

    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_timer_stop.?(null));
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_timer_stop.?(one));
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_timer_stop.?(rep));
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_timer_stop.?(rep));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expect(s_funcs._h_timer_start.?("down", 50, c.H_TIMER_TYPE_ONESHOT, internalTimerCb, null) == null);
}

test "timer table refuses beyond its budget and recovers on stop" {
    defer internalCleanupPort();
    try internalResetPort();
    var timers: [c.k_ra8_esp_hosted_max_timers]?*anyopaque = @splat(null);
    for (&timers) |*slot| {
        slot.* = s_funcs._h_timer_start.?("t", k_t_rtos_exhaustion_period_ms, c.H_TIMER_TYPE_PERIODIC, internalTimerCb, null);
        try std.testing.expect(slot.* != null);
    }
    try std.testing.expect(s_funcs._h_timer_start.?("t", k_t_rtos_exhaustion_period_ms, c.H_TIMER_TYPE_PERIODIC, internalTimerCb, null) == null);
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_timer_stop.?(timers[0]));
    timers[0] = s_funcs._h_timer_start.?("t", k_t_rtos_exhaustion_period_ms, c.H_TIMER_TYPE_PERIODIC, internalTimerCb, null);
    try std.testing.expect(timers[0] != null);
    for (timers) |slot| {
        try std.testing.expectEqual(c.RET_OK, s_funcs._h_timer_stop.?(slot));
    }
}

test "get_time_ms extends across a 32-bit tick rollover" {
    defer internalCleanupPort();
    try internalResetPort();
    c.internal_ra8_esp_hosted_tx_shim_set_ticks(k_t_rtos_ticks_pre_wrap);
    const before = s_funcs._h_get_time_ms.?();
    try std.testing.expectEqual(@as(u64, k_t_rtos_ticks_pre_wrap), before);

    c.internal_ra8_esp_hosted_tx_shim_set_ticks(k_t_rtos_ticks_late_pre_wrap);
    const later = s_funcs._h_get_time_ms.?();
    try std.testing.expectEqual(@as(u64, k_t_rtos_ticks_late_pre_wrap), later);

    c.internal_ra8_esp_hosted_tx_shim_set_ticks(0x00000010);
    const wrapped = s_funcs._h_get_time_ms.?();
    try std.testing.expectEqual(@as(u64, 0x100000010), wrapped);
    try std.testing.expect(wrapped > later);

    c.internal_ra8_esp_hosted_tx_shim_set_ticks(0x00000020);
    try std.testing.expectEqual(@as(u64, 0x100000020), s_funcs._h_get_time_ms.?());

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expectEqual(@as(u64, 0), s_funcs._h_get_time_ms.?());
}

test "sleeps advance the kernel clock; usleep splits; delays spin" {
    defer internalCleanupPort();
    try internalResetPort();
    c.internal_ra8_esp_hosted_tx_shim_set_ticks(0);

    try std.testing.expectEqual(@as(c_uint, 7), s_funcs._h_msleep.?(7));
    try std.testing.expectEqual(@as(c.ULONG, 7), c.g_ra8_esp_hosted_tx_shim.ticks);
    try std.testing.expectEqual(@as(c_uint, 2), s_funcs._h_sleep.?(2));
    try std.testing.expectEqual(@as(c.ULONG, 2007), c.g_ra8_esp_hosted_tx_shim.ticks);

    const sleeps_before = c.g_ra8_esp_hosted_tx_shim.sleeps;
    try std.testing.expectEqual(@as(c_uint, 0), s_funcs._h_usleep.?(0));
    try std.testing.expectEqual(@as(c_uint, 250), s_funcs._h_usleep.?(250));
    try std.testing.expectEqual(sleeps_before, c.g_ra8_esp_hosted_tx_shim.sleeps);
    try std.testing.expectEqual(@as(c.ULONG, 2007), c.g_ra8_esp_hosted_tx_shim.ticks);

    try std.testing.expectEqual(@as(c_uint, 2500), s_funcs._h_usleep.?(2500));
    try std.testing.expectEqual(sleeps_before + 1, c.g_ra8_esp_hosted_tx_shim.sleeps);
    try std.testing.expectEqual(@as(c.ULONG, 2009), c.g_ra8_esp_hosted_tx_shim.ticks);

    try std.testing.expectEqual(@as(u32, 0), c.g_ra8_esp_hosted_tx_shim.relinquishes);
    s_funcs._h_thread_yield.?();
    try std.testing.expectEqual(@as(u32, 1), c.g_ra8_esp_hosted_tx_shim.relinquishes);

    try std.testing.expectEqual(@as(c_uint, 100), s_funcs._h_blocking_delay.?(100));
    try std.testing.expectEqual(@as(c_uint, 2_000_000), s_funcs._h_blocking_delay.?(2_000_000));
    try std.testing.expectEqual(@as(c.ULONG, 2009), c.g_ra8_esp_hosted_tx_shim.ticks);

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expectEqual(@as(c_uint, 5), s_funcs._h_msleep.?(5));
    try std.testing.expectEqual(@as(c.ULONG, 2009), c.g_ra8_esp_hosted_tx_shim.ticks);
    s_funcs._h_thread_yield.?();
    try std.testing.expectEqual(@as(u32, 1), c.g_ra8_esp_hosted_tx_shim.relinquishes);
}

test "deinit releases every outstanding object" {
    defer internalCleanupPort();
    try internalResetPort();
    try std.testing.expect(s_funcs._h_create_queue.?(4, 28) != null);
    try std.testing.expect(s_funcs._h_create_mutex.?() != null);
    try std.testing.expect(s_funcs._h_create_semaphore.?(1) != null);
    try std.testing.expect(s_funcs._h_timer_start.?("t", 10, c.H_TIMER_TYPE_PERIODIC, internalTimerCb, null) != null);
    try std.testing.expect(s_funcs._h_thread_create.?("t", c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, internalThreadBody, null) != null);
    try std.testing.expect(s_funcs._h_malloc.?(64) != null);

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expect(!c.priv_ra8_esp_hosted_rtos_is_ready());

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_init());
    for (0..c.k_ra8_esp_hosted_max_mutexes) |_| {
        try std.testing.expect(s_funcs._h_create_mutex.?() != null);
    }
    for (0..c.k_ra8_esp_hosted_max_timers) |_| {
        try std.testing.expect(s_funcs._h_timer_start.?("t", 10, c.H_TIMER_TYPE_PERIODIC, internalTimerCb, null) != null);
    }
    for (0..c.k_ra8_esp_hosted_max_threads) |_| {
        try std.testing.expect(s_funcs._h_thread_create.?("t", c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, internalThreadBody, null) != null);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
}

test "deinit reports a refused delete" {
    defer internalCleanupPort();
    try internalResetPort();
    try std.testing.expect(s_funcs._h_create_queue.?(4, 28) != null);
    c.internal_ra8_esp_hosted_tx_shim_arm(c.k_ra8_esp_hosted_tx_shim_family_queue, c.TX_QUEUE_ERROR);
    try std.testing.expectEqual(c.k_ra8_err_rtos_error, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expect(!c.priv_ra8_esp_hosted_rtos_is_ready());

    try internalResetPort();
    try std.testing.expect(s_funcs._h_timer_start.?("t", 10, c.H_TIMER_TYPE_PERIODIC, internalTimerCb, null) != null);
    c.internal_ra8_esp_hosted_tx_shim_arm(c.k_ra8_esp_hosted_tx_shim_family_timer, c.TX_TIMER_ERROR);
    try std.testing.expectEqual(c.k_ra8_err_rtos_error, c.priv_ra8_esp_hosted_rtos_deinit());

    try internalResetPort();
    try std.testing.expect(s_funcs._h_thread_create.?("t", c.DFLT_TASK_PRIO, c.DFLT_TASK_STACK_SIZE, internalThreadBody, null) != null);
    c.internal_ra8_esp_hosted_tx_shim_arm(c.k_ra8_esp_hosted_tx_shim_family_thread, c.TX_THREAD_ERROR);
    try std.testing.expectEqual(c.k_ra8_err_rtos_error, c.priv_ra8_esp_hosted_rtos_deinit());

    try internalResetPort();
    try std.testing.expect(s_funcs._h_create_semaphore.?(1) != null);
    c.internal_ra8_esp_hosted_tx_shim_arm(c.k_ra8_esp_hosted_tx_shim_family_semaphore, c.TX_SEMAPHORE_ERROR);
    try std.testing.expectEqual(c.k_ra8_err_rtos_error, c.priv_ra8_esp_hosted_rtos_deinit());

    try internalResetPort();
    try std.testing.expect(s_funcs._h_create_mutex.?() != null);
    c.internal_ra8_esp_hosted_tx_shim_arm(c.k_ra8_esp_hosted_tx_shim_family_mutex, c.TX_MUTEX_ERROR);
    try std.testing.expectEqual(c.k_ra8_err_rtos_error, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expect(!c.priv_ra8_esp_hosted_rtos_is_ready());
}

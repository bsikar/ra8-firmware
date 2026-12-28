// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `fw_os`.

const std = @import("std");
const c = @import("misc_part1_api");

const test_stack_bytes: u32 = 256;
const test_sleep_ms: u32 = 25;
const test_sem_initial: u32 = 2;

const TestBodyRecord = struct {
    calls: u32 = 0,
    seen: ?*anyopaque = null,
};

var body: TestBodyRecord = .{};

fn bodyHelper(arg: ?*anyopaque) callconv(.c) void {
    body.calls += 1;
    body.seen = arg;
}

const TestThreadPool = struct {
    stacks: [c.k_fw_os_host_test_max_threads + 1][test_stack_bytes / @sizeOf(u64)]u64 = @splat(@splat(0)),
    handles: [c.k_fw_os_host_test_max_threads + 1]c.FwOsThread = undefined,
};

var pool: TestThreadPool = .{};

fn cfgFor(slot: usize) c.FwOsThreadCfg {
    return .{
        .name = "vector",
        .entry = bodyHelper,
        .arg = @ptrCast(&body),
        .stack = @ptrCast(&pool.stacks[slot][0]),
        .stack_bytes = test_stack_bytes,
        .priority = c.k_fw_os_priority_normal,
    };
}

test "fw_os mutex: lock, contention, ownership" {
    var mutex: c.FwOsMutex = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_os_mutex_init(null, false));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_init(&mutex, false));

    var raw: c.FwOsMutex = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_os_mutex_lock(&raw, c.K_FW_OS_NO_WAIT));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.fw_os_mutex_unlock(&mutex));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_lock(&mutex, c.K_FW_OS_WAIT_FOREVER));

    try std.testing.expectEqual(c.k_ra8_err_would_block, c.fw_os_mutex_lock(&mutex, c.K_FW_OS_NO_WAIT));
    try std.testing.expectEqual(c.k_ra8_err_timeout, c.fw_os_mutex_lock(&mutex, test_sleep_ms));
    try std.testing.expectEqual(c.k_ra8_err_timeout, c.fw_os_mutex_lock(&mutex, c.K_FW_OS_WAIT_FOREVER));

    try std.testing.expectEqual(c.k_ra8_err_busy, c.fw_os_mutex_deinit(&mutex));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_unlock(&mutex));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_deinit(&mutex));
}

test "fw_os mutex: recursive depth" {
    var mutex: c.FwOsMutex = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_init(&mutex, true));

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_lock(&mutex, c.K_FW_OS_NO_WAIT));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_lock(&mutex, c.K_FW_OS_NO_WAIT));

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_unlock(&mutex));
    try std.testing.expectEqual(c.k_ra8_err_busy, c.fw_os_mutex_deinit(&mutex));

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_unlock(&mutex));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.fw_os_mutex_unlock(&mutex));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_deinit(&mutex));
}

test "fw_os semaphore: counts and empty waits" {
    var sem: c.FwOsSem = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_os_sem_take(null, c.K_FW_OS_NO_WAIT));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_sem_init(&sem, test_sem_initial));

    var raw: c.FwOsSem = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_os_sem_take(&raw, c.K_FW_OS_NO_WAIT));

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_sem_take(&sem, c.K_FW_OS_NO_WAIT));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_sem_take(&sem, c.K_FW_OS_WAIT_FOREVER));

    try std.testing.expectEqual(c.k_ra8_err_would_block, c.fw_os_sem_take(&sem, c.K_FW_OS_NO_WAIT));
    try std.testing.expectEqual(c.k_ra8_err_timeout, c.fw_os_sem_take(&sem, test_sleep_ms));
    try std.testing.expectEqual(c.k_ra8_err_timeout, c.fw_os_sem_take(&sem, c.K_FW_OS_WAIT_FOREVER));

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_sem_give(&sem));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_sem_take(&sem, c.K_FW_OS_NO_WAIT));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_sem_deinit(&sem));
}

test "fw_os threads: rejected requests" {
    c.fw_os_host_test_reset();
    body = .{};
    pool.handles = @splat(.{});
    const cfg = cfgFor(0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_os_thread_create(null, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_os_thread_create(&pool.handles[0], null));

    var broken = cfg;
    broken.entry = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_os_thread_create(&pool.handles[0], &broken));
    broken = cfg;
    broken.stack = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_os_thread_create(&pool.handles[0], &broken));
    broken = cfg;
    broken.stack_bytes = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_os_thread_create(&pool.handles[0], &broken));

    try std.testing.expectEqual(@as(u32, 0), c.fw_os_host_test_thread_count());
}

test "fw_os threads: capacity, running, delete" {
    c.fw_os_host_test_reset();
    body = .{};
    pool.handles = @splat(.{});

    for (0..c.k_fw_os_host_test_max_threads) |slot| {
        const cfg = cfgFor(slot);
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_thread_create(&pool.handles[slot], &cfg));
    }
    try std.testing.expectEqual(@as(u32, c.k_fw_os_host_test_max_threads), c.fw_os_host_test_thread_count());

    const spare: u32 = c.k_fw_os_host_test_max_threads;
    const spare_cfg = cfgFor(spare);
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.fw_os_thread_create(&pool.handles[spare], &spare_cfg));

    try std.testing.expectEqual(@as(u32, 0), body.calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_host_test_run_thread(0));
    try std.testing.expectEqual(@as(u32, 1), body.calls);
    try std.testing.expect(body.seen == @as(?*anyopaque, @ptrCast(&body)));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.fw_os_host_test_run_thread(spare));

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_thread_delete(&pool.handles[0]));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_os_thread_delete(&pool.handles[0]));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_os_thread_delete(null));

    const reuse = cfgFor(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_thread_create(&pool.handles[0], &reuse));
    for (0..c.k_fw_os_host_test_max_threads) |slot| {
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_thread_delete(&pool.handles[slot]));
    }
    try std.testing.expectEqual(@as(u32, 0), c.fw_os_host_test_thread_count());
}

test "fw_os time: uptime, sleep, tick rate, yield" {
    c.fw_os_host_test_reset();

    try std.testing.expectEqual(@as(u32, 0), c.fw_os_uptime_ms());
    try std.testing.expect(c.fw_os_tick_hz() > 0);

    const before = c.fw_os_uptime_ms();
    c.fw_os_thread_sleep_ms(test_sleep_ms);
    try std.testing.expectEqual(before + test_sleep_ms, c.fw_os_uptime_ms());

    const held = c.fw_os_uptime_ms();
    c.fw_os_thread_sleep_ms(0);
    try std.testing.expectEqual(held, c.fw_os_uptime_ms());

    try std.testing.expectEqual(@as(u32, 0), c.fw_os_host_test_yield_count());
    c.fw_os_thread_yield();
    try std.testing.expectEqual(@as(u32, 1), c.fw_os_host_test_yield_count());
}

test "fw_os host binding: reset" {
    var stack: [test_stack_bytes / @sizeOf(u64)]u64 = @splat(0);
    var thread: c.FwOsThread = .{};
    const cfg: c.FwOsThreadCfg = .{
        .name = "reset",
        .entry = bodyHelper,
        .arg = null,
        .stack = @ptrCast(&stack[0]),
        .stack_bytes = test_stack_bytes,
        .priority = c.k_fw_os_priority_low,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_thread_create(&thread, &cfg));
    c.fw_os_thread_sleep_ms(test_sleep_ms);
    c.fw_os_thread_yield();

    c.fw_os_host_test_reset();
    try std.testing.expectEqual(@as(u32, 0), c.fw_os_host_test_thread_count());
    try std.testing.expectEqual(@as(u32, 0), c.fw_os_uptime_ms());
    try std.testing.expectEqual(@as(u32, 0), c.fw_os_host_test_yield_count());
    try std.testing.expect(!c.fw_os_host_test_irq_is_masked());
    try std.testing.expectEqual(@as(u32, 0), c.fw_os_host_test_irq_lock_count());
    try std.testing.expectEqual(@as(u32, 0), c.fw_os_host_test_irq_unlock_count());
}

test "fw_os irq: lock, nested save/restore, re-entrancy" {
    c.fw_os_host_test_reset();

    try std.testing.expect(!c.fw_os_host_test_irq_is_masked());
    try std.testing.expectEqual(@as(u32, 0), c.fw_os_host_test_irq_lock_count());
    try std.testing.expectEqual(@as(u32, 0), c.fw_os_host_test_irq_unlock_count());

    const single = c.fw_os_irq_lock();
    try std.testing.expectEqual(@as(c.FwOsIrqKey, 0), single);
    try std.testing.expect(c.fw_os_host_test_irq_is_masked());
    try std.testing.expectEqual(@as(u32, 1), c.fw_os_host_test_irq_lock_count());

    c.fw_os_irq_unlock(single);
    try std.testing.expect(!c.fw_os_host_test_irq_is_masked());
    try std.testing.expectEqual(@as(u32, 1), c.fw_os_host_test_irq_unlock_count());

    const outer = c.fw_os_irq_lock();
    const mid = c.fw_os_irq_lock();
    const inner = c.fw_os_irq_lock();
    try std.testing.expectEqual(@as(c.FwOsIrqKey, 0), outer);
    try std.testing.expect(mid != 0);
    try std.testing.expect(inner != 0);
    try std.testing.expect(c.fw_os_host_test_irq_is_masked());
    try std.testing.expectEqual(@as(u32, 4), c.fw_os_host_test_irq_lock_count());

    c.fw_os_irq_unlock(inner);
    try std.testing.expect(c.fw_os_host_test_irq_is_masked());
    c.fw_os_irq_unlock(mid);
    try std.testing.expect(c.fw_os_host_test_irq_is_masked());
    c.fw_os_irq_unlock(outer);
    try std.testing.expect(!c.fw_os_host_test_irq_is_masked());
    try std.testing.expectEqual(@as(u32, 4), c.fw_os_host_test_irq_unlock_count());

    const reenter = c.fw_os_irq_lock();
    try std.testing.expectEqual(@as(c.FwOsIrqKey, 0), reenter);
    try std.testing.expect(c.fw_os_host_test_irq_is_masked());
    c.fw_os_host_test_reset();
    try std.testing.expect(!c.fw_os_host_test_irq_is_masked());
    try std.testing.expectEqual(@as(u32, 0), c.fw_os_host_test_irq_lock_count());
    try std.testing.expectEqual(@as(u32, 0), c.fw_os_host_test_irq_unlock_count());
}

test "fw_os host: a forced failure fires once and clears" {
    c.fw_os_host_test_reset();

    var mutex: c.FwOsMutex = .{};
    try std.testing.expect(!c.fw_os_host_test_failure_armed());
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_os_host_test_fail_next(c.k_fw_os_host_test_call_mutex_init, c.k_ra8_err_rtos_mutex),
    );
    try std.testing.expect(c.fw_os_host_test_failure_armed());

    try std.testing.expectEqual(c.k_ra8_err_rtos_mutex, c.fw_os_mutex_init(&mutex, false));
    try std.testing.expect(!c.fw_os_host_test_failure_armed());
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_init(&mutex, false));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_deinit(&mutex));
}

test "fw_os host: a forced failure hits only the call it names" {
    c.fw_os_host_test_reset();

    var mutex: c.FwOsMutex = .{};
    var sem: c.FwOsSem = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_os_host_test_fail_next(c.k_fw_os_host_test_call_sem_take, c.k_ra8_err_rtos_semaphore),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_init(&mutex, false));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_lock(&mutex, c.K_FW_OS_NO_WAIT));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_unlock(&mutex));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_sem_init(&sem, 1));
    try std.testing.expect(c.fw_os_host_test_failure_armed());

    try std.testing.expectEqual(c.k_ra8_err_rtos_semaphore, c.fw_os_sem_take(&sem, c.K_FW_OS_NO_WAIT));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_sem_take(&sem, c.K_FW_OS_NO_WAIT));

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_sem_deinit(&sem));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_deinit(&mutex));
}

test "fw_os host: a forced failure leaves state untouched" {
    c.fw_os_host_test_reset();

    var stack: [256]u8 = @splat(0);
    const cfg: c.FwOsThreadCfg = .{
        .name = "forced",
        .entry = null,
        .arg = null,
        .stack = &stack,
        .stack_bytes = stack.len,
        .priority = c.k_fw_os_priority_normal,
    };
    var thread: c.FwOsThread = .{};

    try std.testing.expectEqual(@as(u32, 0), c.fw_os_host_test_thread_count());
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_os_host_test_fail_next(
            c.k_fw_os_host_test_call_thread_create,
            c.k_ra8_err_rtos_thread_create,
        ),
    );
    try std.testing.expectEqual(c.k_ra8_err_rtos_thread_create, c.fw_os_thread_create(&thread, &cfg));
    try std.testing.expectEqual(@as(u32, 0), c.fw_os_host_test_thread_count());
}

test "fw_os host: arming refuses k_ra8_ok and an unknown call" {
    c.fw_os_host_test_reset();

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_os_host_test_fail_next(c.k_fw_os_host_test_call_mutex_lock, c.k_ra8_ok),
    );
    try std.testing.expect(!c.fw_os_host_test_failure_armed());

    const past_end: c.FwOsHostTestCall = c.k_fw_os_host_test_call_sem_give + 1;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_os_host_test_fail_next(past_end, c.k_ra8_err_rtos_error),
    );
    try std.testing.expect(!c.fw_os_host_test_failure_armed());
}

test "fw_os host: reset disarms a forced failure" {
    c.fw_os_host_test_reset();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_os_host_test_fail_next(c.k_fw_os_host_test_call_mutex_init, c.k_ra8_err_rtos_mutex),
    );
    c.fw_os_host_test_reset();
    try std.testing.expect(!c.fw_os_host_test_failure_armed());

    var mutex: c.FwOsMutex = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_init(&mutex, false));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_mutex_deinit(&mutex));
}

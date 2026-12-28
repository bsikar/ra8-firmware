// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `fw_os`.

const std = @import("std");
const err_mod = @import("fw_core").err;
const os_host = @import("fw_os_host");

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
    stacks: [os_host.fw_os_host_test_max_threads + 1][test_stack_bytes / @sizeOf(u64)]u64 = @splat(@splat(0)),
    handles: [os_host.fw_os_host_test_max_threads + 1]os_host.FwOsThread = undefined,
};

var pool: TestThreadPool = .{};

fn cfgFor(slot: usize) os_host.FwOsThreadCfg {
    return .{
        .name = "vector",
        .entry = bodyHelper,
        .arg = @ptrCast(&body),
        .stack = @ptrCast(&pool.stacks[slot][0]),
        .stack_bytes = test_stack_bytes,
        .priority = os_host.fw_os_priority_normal,
    };
}

test "fw_os mutex: lock, contention, ownership" {
    var mutex: os_host.FwOsMutex = .{};
    try std.testing.expectEqual(err_mod.invalid_arg, os_host.fw_os_mutex_init(null, false));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_init(&mutex, false));

    var raw: os_host.FwOsMutex = .{};
    try std.testing.expectEqual(err_mod.invalid_state, os_host.fw_os_mutex_lock(&raw, os_host.fw_os_no_wait));
    try std.testing.expectEqual(err_mod.access_denied, os_host.fw_os_mutex_unlock(&mutex));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_lock(&mutex, os_host.fw_os_wait_forever));

    try std.testing.expectEqual(err_mod.would_block, os_host.fw_os_mutex_lock(&mutex, os_host.fw_os_no_wait));
    try std.testing.expectEqual(err_mod.timeout, os_host.fw_os_mutex_lock(&mutex, test_sleep_ms));
    try std.testing.expectEqual(err_mod.timeout, os_host.fw_os_mutex_lock(&mutex, os_host.fw_os_wait_forever));

    try std.testing.expectEqual(err_mod.busy, os_host.fw_os_mutex_deinit(&mutex));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_unlock(&mutex));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_deinit(&mutex));
}

test "fw_os mutex: recursive depth" {
    var mutex: os_host.FwOsMutex = .{};
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_init(&mutex, true));

    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_lock(&mutex, os_host.fw_os_no_wait));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_lock(&mutex, os_host.fw_os_no_wait));

    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_unlock(&mutex));
    try std.testing.expectEqual(err_mod.busy, os_host.fw_os_mutex_deinit(&mutex));

    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_unlock(&mutex));
    try std.testing.expectEqual(err_mod.access_denied, os_host.fw_os_mutex_unlock(&mutex));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_deinit(&mutex));
}

test "fw_os semaphore: counts and empty waits" {
    var sem: os_host.FwOsSem = .{};
    try std.testing.expectEqual(err_mod.invalid_arg, os_host.fw_os_sem_take(null, os_host.fw_os_no_wait));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_sem_init(&sem, test_sem_initial));

    var raw: os_host.FwOsSem = .{};
    try std.testing.expectEqual(err_mod.invalid_state, os_host.fw_os_sem_take(&raw, os_host.fw_os_no_wait));

    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_sem_take(&sem, os_host.fw_os_no_wait));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_sem_take(&sem, os_host.fw_os_wait_forever));

    try std.testing.expectEqual(err_mod.would_block, os_host.fw_os_sem_take(&sem, os_host.fw_os_no_wait));
    try std.testing.expectEqual(err_mod.timeout, os_host.fw_os_sem_take(&sem, test_sleep_ms));
    try std.testing.expectEqual(err_mod.timeout, os_host.fw_os_sem_take(&sem, os_host.fw_os_wait_forever));

    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_sem_give(&sem));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_sem_take(&sem, os_host.fw_os_no_wait));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_sem_deinit(&sem));
}

test "fw_os threads: rejected requests" {
    os_host.fw_os_host_test_reset();
    body = .{};
    pool.handles = @splat(.{});
    const cfg = cfgFor(0);

    try std.testing.expectEqual(err_mod.invalid_arg, os_host.fw_os_thread_create(null, &cfg));
    try std.testing.expectEqual(err_mod.invalid_arg, os_host.fw_os_thread_create(&pool.handles[0], null));

    var broken = cfg;
    broken.entry = null;
    try std.testing.expectEqual(err_mod.invalid_arg, os_host.fw_os_thread_create(&pool.handles[0], &broken));
    broken = cfg;
    broken.stack = null;
    try std.testing.expectEqual(err_mod.invalid_arg, os_host.fw_os_thread_create(&pool.handles[0], &broken));
    broken = cfg;
    broken.stack_bytes = 0;
    try std.testing.expectEqual(err_mod.invalid_arg, os_host.fw_os_thread_create(&pool.handles[0], &broken));

    try std.testing.expectEqual(@as(u32, 0), os_host.fw_os_host_test_thread_count());
}

test "fw_os threads: capacity, running, delete" {
    os_host.fw_os_host_test_reset();
    body = .{};
    pool.handles = @splat(.{});

    for (0..os_host.fw_os_host_test_max_threads) |slot| {
        const cfg = cfgFor(slot);
        try std.testing.expectEqual(err_mod.ok, os_host.fw_os_thread_create(&pool.handles[slot], &cfg));
    }
    try std.testing.expectEqual(@as(u32, os_host.fw_os_host_test_max_threads), os_host.fw_os_host_test_thread_count());

    const spare: u32 = os_host.fw_os_host_test_max_threads;
    const spare_cfg = cfgFor(spare);
    try std.testing.expectEqual(err_mod.no_mem, os_host.fw_os_thread_create(&pool.handles[spare], &spare_cfg));

    try std.testing.expectEqual(@as(u32, 0), body.calls);
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_host_test_run_thread(0));
    try std.testing.expectEqual(@as(u32, 1), body.calls);
    try std.testing.expect(body.seen == @as(?*anyopaque, @ptrCast(&body)));
    try std.testing.expectEqual(err_mod.not_found, os_host.fw_os_host_test_run_thread(spare));

    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_thread_delete(&pool.handles[0]));
    try std.testing.expectEqual(err_mod.invalid_state, os_host.fw_os_thread_delete(&pool.handles[0]));
    try std.testing.expectEqual(err_mod.invalid_arg, os_host.fw_os_thread_delete(null));

    const reuse = cfgFor(0);
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_thread_create(&pool.handles[0], &reuse));
    for (0..os_host.fw_os_host_test_max_threads) |slot| {
        try std.testing.expectEqual(err_mod.ok, os_host.fw_os_thread_delete(&pool.handles[slot]));
    }
    try std.testing.expectEqual(@as(u32, 0), os_host.fw_os_host_test_thread_count());
}

test "fw_os time: uptime, sleep, tick rate, yield" {
    os_host.fw_os_host_test_reset();

    try std.testing.expectEqual(@as(u32, 0), os_host.fw_os_uptime_ms());
    try std.testing.expect(os_host.fw_os_tick_hz() > 0);

    const before = os_host.fw_os_uptime_ms();
    os_host.fw_os_thread_sleep_ms(test_sleep_ms);
    try std.testing.expectEqual(before + test_sleep_ms, os_host.fw_os_uptime_ms());

    const held = os_host.fw_os_uptime_ms();
    os_host.fw_os_thread_sleep_ms(0);
    try std.testing.expectEqual(held, os_host.fw_os_uptime_ms());

    try std.testing.expectEqual(@as(u32, 0), os_host.fw_os_host_test_yield_count());
    os_host.fw_os_thread_yield();
    try std.testing.expectEqual(@as(u32, 1), os_host.fw_os_host_test_yield_count());
}

test "fw_os host binding: reset" {
    var stack: [test_stack_bytes / @sizeOf(u64)]u64 = @splat(0);
    var thread: os_host.FwOsThread = .{};
    const cfg: os_host.FwOsThreadCfg = .{
        .name = "reset",
        .entry = bodyHelper,
        .arg = null,
        .stack = @ptrCast(&stack[0]),
        .stack_bytes = test_stack_bytes,
        .priority = os_host.fw_os_priority_low,
    };
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_thread_create(&thread, &cfg));
    os_host.fw_os_thread_sleep_ms(test_sleep_ms);
    os_host.fw_os_thread_yield();

    os_host.fw_os_host_test_reset();
    try std.testing.expectEqual(@as(u32, 0), os_host.fw_os_host_test_thread_count());
    try std.testing.expectEqual(@as(u32, 0), os_host.fw_os_uptime_ms());
    try std.testing.expectEqual(@as(u32, 0), os_host.fw_os_host_test_yield_count());
    try std.testing.expect(!os_host.fw_os_host_test_irq_is_masked());
    try std.testing.expectEqual(@as(u32, 0), os_host.fw_os_host_test_irq_lock_count());
    try std.testing.expectEqual(@as(u32, 0), os_host.fw_os_host_test_irq_unlock_count());
}

test "fw_os irq: lock, nested save/restore, re-entrancy" {
    os_host.fw_os_host_test_reset();

    try std.testing.expect(!os_host.fw_os_host_test_irq_is_masked());
    try std.testing.expectEqual(@as(u32, 0), os_host.fw_os_host_test_irq_lock_count());
    try std.testing.expectEqual(@as(u32, 0), os_host.fw_os_host_test_irq_unlock_count());

    const single = os_host.fw_os_irq_lock();
    try std.testing.expectEqual(@as(os_host.FwOsIrqKey, 0), single);
    try std.testing.expect(os_host.fw_os_host_test_irq_is_masked());
    try std.testing.expectEqual(@as(u32, 1), os_host.fw_os_host_test_irq_lock_count());

    os_host.fw_os_irq_unlock(single);
    try std.testing.expect(!os_host.fw_os_host_test_irq_is_masked());
    try std.testing.expectEqual(@as(u32, 1), os_host.fw_os_host_test_irq_unlock_count());

    const outer = os_host.fw_os_irq_lock();
    const mid = os_host.fw_os_irq_lock();
    const inner = os_host.fw_os_irq_lock();
    try std.testing.expectEqual(@as(os_host.FwOsIrqKey, 0), outer);
    try std.testing.expect(mid != 0);
    try std.testing.expect(inner != 0);
    try std.testing.expect(os_host.fw_os_host_test_irq_is_masked());
    try std.testing.expectEqual(@as(u32, 4), os_host.fw_os_host_test_irq_lock_count());

    os_host.fw_os_irq_unlock(inner);
    try std.testing.expect(os_host.fw_os_host_test_irq_is_masked());
    os_host.fw_os_irq_unlock(mid);
    try std.testing.expect(os_host.fw_os_host_test_irq_is_masked());
    os_host.fw_os_irq_unlock(outer);
    try std.testing.expect(!os_host.fw_os_host_test_irq_is_masked());
    try std.testing.expectEqual(@as(u32, 4), os_host.fw_os_host_test_irq_unlock_count());

    const reenter = os_host.fw_os_irq_lock();
    try std.testing.expectEqual(@as(os_host.FwOsIrqKey, 0), reenter);
    try std.testing.expect(os_host.fw_os_host_test_irq_is_masked());
    os_host.fw_os_host_test_reset();
    try std.testing.expect(!os_host.fw_os_host_test_irq_is_masked());
    try std.testing.expectEqual(@as(u32, 0), os_host.fw_os_host_test_irq_lock_count());
    try std.testing.expectEqual(@as(u32, 0), os_host.fw_os_host_test_irq_unlock_count());
}

test "fw_os host: a forced failure fires once and clears" {
    os_host.fw_os_host_test_reset();

    var mutex: os_host.FwOsMutex = .{};
    try std.testing.expect(!os_host.fw_os_host_test_failure_armed());
    try std.testing.expectEqual(
        err_mod.ok,
        os_host.fw_os_host_test_fail_next(os_host.fw_os_host_test_call_mutex_init, err_mod.rtos_mutex),
    );
    try std.testing.expect(os_host.fw_os_host_test_failure_armed());

    try std.testing.expectEqual(err_mod.rtos_mutex, os_host.fw_os_mutex_init(&mutex, false));
    try std.testing.expect(!os_host.fw_os_host_test_failure_armed());
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_init(&mutex, false));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_deinit(&mutex));
}

test "fw_os host: a forced failure hits only the call it names" {
    os_host.fw_os_host_test_reset();

    var mutex: os_host.FwOsMutex = .{};
    var sem: os_host.FwOsSem = .{};
    try std.testing.expectEqual(
        err_mod.ok,
        os_host.fw_os_host_test_fail_next(os_host.fw_os_host_test_call_sem_take, err_mod.rtos_semaphore),
    );

    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_init(&mutex, false));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_lock(&mutex, os_host.fw_os_no_wait));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_unlock(&mutex));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_sem_init(&sem, 1));
    try std.testing.expect(os_host.fw_os_host_test_failure_armed());

    try std.testing.expectEqual(err_mod.rtos_semaphore, os_host.fw_os_sem_take(&sem, os_host.fw_os_no_wait));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_sem_take(&sem, os_host.fw_os_no_wait));

    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_sem_deinit(&sem));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_deinit(&mutex));
}

test "fw_os host: a forced failure leaves state untouched" {
    os_host.fw_os_host_test_reset();

    var stack: [256]u8 = @splat(0);
    const cfg: os_host.FwOsThreadCfg = .{
        .name = "forced",
        .entry = null,
        .arg = null,
        .stack = &stack,
        .stack_bytes = stack.len,
        .priority = os_host.fw_os_priority_normal,
    };
    var thread: os_host.FwOsThread = .{};

    try std.testing.expectEqual(@as(u32, 0), os_host.fw_os_host_test_thread_count());
    try std.testing.expectEqual(
        err_mod.ok,
        os_host.fw_os_host_test_fail_next(
            os_host.fw_os_host_test_call_thread_create,
            err_mod.rtos_thread_create,
        ),
    );
    try std.testing.expectEqual(err_mod.rtos_thread_create, os_host.fw_os_thread_create(&thread, &cfg));
    try std.testing.expectEqual(@as(u32, 0), os_host.fw_os_host_test_thread_count());
}

test "fw_os host: arming refuses k_ra8_ok and an unknown call" {
    os_host.fw_os_host_test_reset();

    try std.testing.expectEqual(
        err_mod.invalid_arg,
        os_host.fw_os_host_test_fail_next(os_host.fw_os_host_test_call_mutex_lock, err_mod.ok),
    );
    try std.testing.expect(!os_host.fw_os_host_test_failure_armed());

    const past_end: os_host.FwOsHostTestCall = os_host.fw_os_host_test_call_sem_give + 1;
    try std.testing.expectEqual(
        err_mod.invalid_arg,
        os_host.fw_os_host_test_fail_next(past_end, err_mod.rtos_error),
    );
    try std.testing.expect(!os_host.fw_os_host_test_failure_armed());
}

test "fw_os host: reset disarms a forced failure" {
    os_host.fw_os_host_test_reset();

    try std.testing.expectEqual(
        err_mod.ok,
        os_host.fw_os_host_test_fail_next(os_host.fw_os_host_test_call_mutex_init, err_mod.rtos_mutex),
    );
    os_host.fw_os_host_test_reset();
    try std.testing.expect(!os_host.fw_os_host_test_failure_armed());

    var mutex: os_host.FwOsMutex = .{};
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_init(&mutex, false));
    try std.testing.expectEqual(err_mod.ok, os_host.fw_os_mutex_deinit(&mutex));
}

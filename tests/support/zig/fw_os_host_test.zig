// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Single-threaded host binding of the `fw_os` port.

const std = @import("std");
const c = @import("support_test_compat");

const tick_hz_value: u32 = 1000;
const mutex_magic: u32 = 0x6D7A4F53;
const sem_magic: u32 = 0x736D4F53;

const MutexBlock = extern struct {
    magic: u32,
    depth: u32,
    recursive: bool,
};

const SemBlock = extern struct {
    magic: u32,
    count: u32,
};

const ThreadSlot = struct {
    entry: ?*const fn (?*anyopaque) callconv(.c) void = null,
    arg: ?*anyopaque = null,
    live: bool = false,
};

const State = struct {
    threads: [c.k_fw_os_host_test_max_threads]ThreadSlot = @splat(.{}),
    uptime_ms: u32 = 0,
    yields: u32 = 0,
    irq_mask: c.fw_os_irq_key_t = 0,
    irq_locks: u32 = 0,
    irq_unlocks: u32 = 0,
    forced_call: c.fw_os_host_test_call_t = c.k_fw_os_host_test_call_none,
    forced_err: c.ra8_err_t = c.k_ra8_ok,
};

var s_state: State = .{};

comptime {
    if (@sizeOf(MutexBlock) > @sizeOf(c.fw_os_mutex_t)) {
        @compileError("the mutex control block must fit the caller-owned storage");
    }
    if (@sizeOf(SemBlock) > @sizeOf(c.fw_os_sem_t)) {
        @compileError("the semaphore control block must fit the caller-owned storage");
    }
    if (@alignOf(MutexBlock) > @alignOf(c.fw_os_mutex_t)) {
        @compileError("the caller-owned storage must be aligned for the mutex block");
    }
    if (@alignOf(SemBlock) > @alignOf(c.fw_os_sem_t)) {
        @compileError("the caller-owned storage must be aligned for the semaphore block");
    }
}

fn mutexBlock(mutex: *c.fw_os_mutex_t) *MutexBlock {
    return @ptrCast(@alignCast(&mutex.storage[0]));
}

fn semBlock(sem: *c.fw_os_sem_t) *SemBlock {
    return @ptrCast(@alignCast(&sem.storage[0]));
}

fn internalForced(call: c.fw_os_host_test_call_t, out_err: *c.ra8_err_t) bool {
    if (s_state.forced_call != call) return false;
    s_state.forced_call = c.k_fw_os_host_test_call_none;
    out_err.* = s_state.forced_err;
    return true;
}

fn internalWaitFailed(timeout_ms: u32) c.ra8_err_t {
    return if (timeout_ms == c.K_FW_OS_NO_WAIT) c.k_ra8_err_would_block else c.k_ra8_err_timeout;
}

export fn fw_os_host_test_reset() callconv(.c) void {
    s_state = .{};
}

export fn fw_os_host_test_fail_next(call: c.fw_os_host_test_call_t, err: c.ra8_err_t) callconv(.c) c.ra8_err_t {
    if (err == c.k_ra8_ok) return c.k_ra8_err_invalid_arg;
    if (call > c.k_fw_os_host_test_call_sem_give) return c.k_ra8_err_invalid_arg;
    s_state.forced_call = call;
    s_state.forced_err = err;
    return c.k_ra8_ok;
}

export fn fw_os_host_test_failure_armed() callconv(.c) bool {
    return s_state.forced_call != c.k_fw_os_host_test_call_none;
}

export fn fw_os_host_test_run_thread(index: u32) callconv(.c) c.ra8_err_t {
    if (index >= c.k_fw_os_host_test_max_threads or !s_state.threads[index].live) {
        return c.k_ra8_err_not_found;
    }
    const entry = s_state.threads[index].entry.?;
    entry(s_state.threads[index].arg);
    return c.k_ra8_ok;
}

export fn fw_os_host_test_thread_count() callconv(.c) u32 {
    var live: u32 = 0;
    for (&s_state.threads) |*slot| {
        if (slot.live) live += 1;
    }
    return live;
}

export fn fw_os_host_test_yield_count() callconv(.c) u32 {
    return s_state.yields;
}

export fn fw_os_host_test_irq_is_masked() callconv(.c) bool {
    return s_state.irq_mask != 0;
}

export fn fw_os_host_test_irq_lock_count() callconv(.c) u32 {
    return s_state.irq_locks;
}

export fn fw_os_host_test_irq_unlock_count() callconv(.c) u32 {
    return s_state.irq_unlocks;
}

export fn fw_os_thread_create(thread: ?*c.fw_os_thread_t, cfg: ?*const c.fw_os_thread_cfg_t) callconv(.c) c.ra8_err_t {
    var forced: c.ra8_err_t = c.k_ra8_ok;
    if (internalForced(c.k_fw_os_host_test_call_thread_create, &forced)) return forced;

    const t = thread orelse return c.k_ra8_err_invalid_arg;
    const conf = cfg orelse return c.k_ra8_err_invalid_arg;
    if (conf.entry == null or conf.stack == null or conf.stack_bytes == 0) {
        return c.k_ra8_err_invalid_arg;
    }
    for (&s_state.threads, 0..) |*slot, idx| {
        if (slot.live) continue;
        slot.entry = conf.entry;
        slot.arg = conf.arg;
        slot.live = true;
        t.storage[0] = @as(u64, idx) + 1;
        return c.k_ra8_ok;
    }
    return c.k_ra8_err_no_mem;
}

export fn fw_os_thread_delete(thread: ?*c.fw_os_thread_t) callconv(.c) c.ra8_err_t {
    var forced: c.ra8_err_t = c.k_ra8_ok;
    if (internalForced(c.k_fw_os_host_test_call_thread_delete, &forced)) return forced;

    const t = thread orelse return c.k_ra8_err_invalid_arg;
    const handle = t.storage[0];
    if (handle == 0 or handle > c.k_fw_os_host_test_max_threads) {
        return c.k_ra8_err_invalid_state;
    }
    const slot_idx: usize = @intCast(handle - 1);
    if (!s_state.threads[slot_idx].live) {
        return c.k_ra8_err_invalid_state;
    }
    s_state.threads[slot_idx] = .{};
    t.storage[0] = 0;
    return c.k_ra8_ok;
}

export fn fw_os_thread_sleep_ms(ms: u32) callconv(.c) void {
    s_state.uptime_ms +%= ms;
}

export fn fw_os_thread_yield() callconv(.c) void {
    s_state.yields +%= 1;
}

export fn fw_os_mutex_init(mutex: ?*c.fw_os_mutex_t, recursive: bool) callconv(.c) c.ra8_err_t {
    var forced: c.ra8_err_t = c.k_ra8_ok;
    if (internalForced(c.k_fw_os_host_test_call_mutex_init, &forced)) return forced;

    const m = mutex orelse return c.k_ra8_err_invalid_arg;
    mutexBlock(m).* = .{ .magic = mutex_magic, .depth = 0, .recursive = recursive };
    return c.k_ra8_ok;
}

export fn fw_os_mutex_deinit(mutex: ?*c.fw_os_mutex_t) callconv(.c) c.ra8_err_t {
    var forced: c.ra8_err_t = c.k_ra8_ok;
    if (internalForced(c.k_fw_os_host_test_call_mutex_deinit, &forced)) return forced;

    const m = mutex orelse return c.k_ra8_err_invalid_arg;
    const block = mutexBlock(m);
    if (block.magic != mutex_magic) return c.k_ra8_err_invalid_state;
    if (block.depth != 0) return c.k_ra8_err_busy;
    block.* = .{ .magic = 0, .depth = 0, .recursive = false };
    return c.k_ra8_ok;
}

export fn fw_os_mutex_lock(mutex: ?*c.fw_os_mutex_t, timeout_ms: u32) callconv(.c) c.ra8_err_t {
    var forced: c.ra8_err_t = c.k_ra8_ok;
    if (internalForced(c.k_fw_os_host_test_call_mutex_lock, &forced)) return forced;

    const m = mutex orelse return c.k_ra8_err_invalid_arg;
    const block = mutexBlock(m);
    if (block.magic != mutex_magic) return c.k_ra8_err_invalid_state;
    if (block.depth != 0 and !block.recursive) return internalWaitFailed(timeout_ms);
    block.depth += 1;
    return c.k_ra8_ok;
}

export fn fw_os_mutex_unlock(mutex: ?*c.fw_os_mutex_t) callconv(.c) c.ra8_err_t {
    var forced: c.ra8_err_t = c.k_ra8_ok;
    if (internalForced(c.k_fw_os_host_test_call_mutex_unlock, &forced)) return forced;

    const m = mutex orelse return c.k_ra8_err_invalid_arg;
    const block = mutexBlock(m);
    if (block.magic != mutex_magic) return c.k_ra8_err_invalid_state;
    if (block.depth == 0) return c.k_ra8_err_access_denied;
    block.depth -= 1;
    return c.k_ra8_ok;
}

export fn fw_os_sem_init(sem: ?*c.fw_os_sem_t, initial_count: u32) callconv(.c) c.ra8_err_t {
    var forced: c.ra8_err_t = c.k_ra8_ok;
    if (internalForced(c.k_fw_os_host_test_call_sem_init, &forced)) return forced;

    const s = sem orelse return c.k_ra8_err_invalid_arg;
    semBlock(s).* = .{ .magic = sem_magic, .count = initial_count };
    return c.k_ra8_ok;
}

export fn fw_os_sem_deinit(sem: ?*c.fw_os_sem_t) callconv(.c) c.ra8_err_t {
    var forced: c.ra8_err_t = c.k_ra8_ok;
    if (internalForced(c.k_fw_os_host_test_call_sem_deinit, &forced)) return forced;

    const s = sem orelse return c.k_ra8_err_invalid_arg;
    const block = semBlock(s);
    if (block.magic != sem_magic) return c.k_ra8_err_invalid_state;
    block.* = .{ .magic = 0, .count = 0 };
    return c.k_ra8_ok;
}

export fn fw_os_sem_take(sem: ?*c.fw_os_sem_t, timeout_ms: u32) callconv(.c) c.ra8_err_t {
    var forced: c.ra8_err_t = c.k_ra8_ok;
    if (internalForced(c.k_fw_os_host_test_call_sem_take, &forced)) return forced;

    const s = sem orelse return c.k_ra8_err_invalid_arg;
    const block = semBlock(s);
    if (block.magic != sem_magic) return c.k_ra8_err_invalid_state;
    if (block.count == 0) return internalWaitFailed(timeout_ms);
    block.count -= 1;
    return c.k_ra8_ok;
}

export fn fw_os_sem_give(sem: ?*c.fw_os_sem_t) callconv(.c) c.ra8_err_t {
    var forced: c.ra8_err_t = c.k_ra8_ok;
    if (internalForced(c.k_fw_os_host_test_call_sem_give, &forced)) return forced;

    const s = sem orelse return c.k_ra8_err_invalid_arg;
    const block = semBlock(s);
    if (block.magic != sem_magic) return c.k_ra8_err_invalid_state;
    block.count += 1;
    return c.k_ra8_ok;
}

export fn fw_os_uptime_ms() callconv(.c) u32 {
    return s_state.uptime_ms;
}

export fn fw_os_tick_hz() callconv(.c) u32 {
    return tick_hz_value;
}

export fn fw_os_irq_lock() callconv(.c) c.fw_os_irq_key_t {
    const prev = s_state.irq_mask;
    s_state.irq_mask = 1;
    s_state.irq_locks +%= 1;
    return prev;
}

export fn fw_os_irq_unlock(key: c.fw_os_irq_key_t) callconv(.c) void {
    s_state.irq_mask = if (key != 0) 1 else 0;
    s_state.irq_unlocks +%= 1;
}

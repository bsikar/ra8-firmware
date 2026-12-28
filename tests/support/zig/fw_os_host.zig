// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Single-threaded host binding of the `fw_os` port (pure Zig, zero `export fn`).

const std = @import("std");
const err_mod = @import("fw_core").err;

pub const Ra8Err = err_mod.Err;

pub const fw_os_thread_storage_words: usize = 32;
pub const fw_os_mutex_storage_words: usize = 16;
pub const fw_os_sem_storage_words: usize = 16;
pub const fw_os_queue_storage_words: usize = 16;
pub const fw_os_wait_forever: u32 = 0xFFFF_FFFF;
pub const fw_os_no_wait: u32 = 0;

pub const FwOsPriority = u8;
pub const fw_os_priority_idle: FwOsPriority = 0;
pub const fw_os_priority_low: FwOsPriority = 1;
pub const fw_os_priority_normal: FwOsPriority = 2;
pub const fw_os_priority_high: FwOsPriority = 3;

pub const FwOsThread = extern struct {
    storage: [fw_os_thread_storage_words]u64 = @splat(0),
};

pub const FwOsMutex = extern struct {
    storage: [fw_os_mutex_storage_words]u64 = @splat(0),
};

pub const FwOsSem = extern struct {
    storage: [fw_os_sem_storage_words]u64 = @splat(0),
};

pub const FwOsIrqKey = u32;

pub const FwOsThreadCfg = extern struct {
    name: ?[*:0]const u8 = null,
    entry: ?*const fn (?*anyopaque) callconv(.c) void = null,
    arg: ?*anyopaque = null,
    stack: ?*anyopaque = null,
    stack_bytes: usize = 0,
    priority: FwOsPriority = 0,
};

pub const fw_os_host_test_max_threads: u32 = 4;

pub const FwOsHostTestCall = u32;
pub const fw_os_host_test_call_none: FwOsHostTestCall = 0;
pub const fw_os_host_test_call_thread_create: FwOsHostTestCall = 1;
pub const fw_os_host_test_call_thread_delete: FwOsHostTestCall = 2;
pub const fw_os_host_test_call_mutex_init: FwOsHostTestCall = 3;
pub const fw_os_host_test_call_mutex_deinit: FwOsHostTestCall = 4;
pub const fw_os_host_test_call_mutex_lock: FwOsHostTestCall = 5;
pub const fw_os_host_test_call_mutex_unlock: FwOsHostTestCall = 6;
pub const fw_os_host_test_call_sem_init: FwOsHostTestCall = 7;
pub const fw_os_host_test_call_sem_deinit: FwOsHostTestCall = 8;
pub const fw_os_host_test_call_sem_take: FwOsHostTestCall = 9;
pub const fw_os_host_test_call_sem_give: FwOsHostTestCall = 10;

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
    threads: [fw_os_host_test_max_threads]ThreadSlot = @splat(.{}),
    uptime_ms: u32 = 0,
    yields: u32 = 0,
    irq_mask: FwOsIrqKey = 0,
    irq_locks: u32 = 0,
    irq_unlocks: u32 = 0,
    forced_call: FwOsHostTestCall = fw_os_host_test_call_none,
    forced_err: Ra8Err = err_mod.ok,
};

var s_state: State = .{};

comptime {
    if (@sizeOf(MutexBlock) > @sizeOf(FwOsMutex)) {
        @compileError("the mutex control block must fit the caller-owned storage");
    }
    if (@sizeOf(SemBlock) > @sizeOf(FwOsSem)) {
        @compileError("the semaphore control block must fit the caller-owned storage");
    }
    if (@alignOf(MutexBlock) > @alignOf(FwOsMutex)) {
        @compileError("the caller-owned storage must be aligned for the mutex block");
    }
    if (@alignOf(SemBlock) > @alignOf(FwOsSem)) {
        @compileError("the caller-owned storage must be aligned for the semaphore block");
    }
}

fn mutexBlock(mutex: *FwOsMutex) *MutexBlock {
    return @ptrCast(@alignCast(&mutex.storage[0]));
}

fn semBlock(sem: *FwOsSem) *SemBlock {
    return @ptrCast(@alignCast(&sem.storage[0]));
}

fn internalForced(call: FwOsHostTestCall, out_err: *Ra8Err) bool {
    if (s_state.forced_call != call) return false;
    s_state.forced_call = fw_os_host_test_call_none;
    out_err.* = s_state.forced_err;
    return true;
}

fn internalWaitFailed(timeout_ms: u32) Ra8Err {
    return if (timeout_ms == fw_os_no_wait) err_mod.would_block else err_mod.timeout;
}

pub fn fw_os_host_test_reset() void {
    s_state = .{};
}

pub fn fw_os_host_test_fail_next(call: FwOsHostTestCall, err: Ra8Err) Ra8Err {
    if (err == err_mod.ok) return err_mod.invalid_arg;
    if (call > fw_os_host_test_call_sem_give) return err_mod.invalid_arg;
    s_state.forced_call = call;
    s_state.forced_err = err;
    return err_mod.ok;
}

pub fn fw_os_host_test_failure_armed() bool {
    return s_state.forced_call != fw_os_host_test_call_none;
}

pub fn fw_os_host_test_run_thread(index: u32) Ra8Err {
    if (index >= fw_os_host_test_max_threads or !s_state.threads[index].live) {
        return err_mod.not_found;
    }
    const entry = s_state.threads[index].entry.?;
    entry(s_state.threads[index].arg);
    return err_mod.ok;
}

pub fn fw_os_host_test_thread_count() u32 {
    var live: u32 = 0;
    for (&s_state.threads) |*slot| {
        if (slot.live) live += 1;
    }
    return live;
}

pub fn fw_os_host_test_yield_count() u32 {
    return s_state.yields;
}

pub fn fw_os_host_test_irq_is_masked() bool {
    return s_state.irq_mask != 0;
}

pub fn fw_os_host_test_irq_lock_count() u32 {
    return s_state.irq_locks;
}

pub fn fw_os_host_test_irq_unlock_count() u32 {
    return s_state.irq_unlocks;
}

pub fn fw_os_thread_create(thread: ?*FwOsThread, cfg: ?*const FwOsThreadCfg) Ra8Err {
    var forced: Ra8Err = err_mod.ok;
    if (internalForced(fw_os_host_test_call_thread_create, &forced)) return forced;

    const t = thread orelse return err_mod.invalid_arg;
    const conf = cfg orelse return err_mod.invalid_arg;
    if (conf.entry == null or conf.stack == null or conf.stack_bytes == 0) {
        return err_mod.invalid_arg;
    }
    for (&s_state.threads, 0..) |*slot, idx| {
        if (slot.live) continue;
        slot.entry = conf.entry;
        slot.arg = conf.arg;
        slot.live = true;
        t.storage[0] = @as(u64, idx) + 1;
        return err_mod.ok;
    }
    return err_mod.no_mem;
}

pub fn fw_os_thread_delete(thread: ?*FwOsThread) Ra8Err {
    var forced: Ra8Err = err_mod.ok;
    if (internalForced(fw_os_host_test_call_thread_delete, &forced)) return forced;

    const t = thread orelse return err_mod.invalid_arg;
    const handle = t.storage[0];
    if (handle == 0 or handle > fw_os_host_test_max_threads) {
        return err_mod.invalid_state;
    }
    const slot_idx: usize = @intCast(handle - 1);
    if (!s_state.threads[slot_idx].live) {
        return err_mod.invalid_state;
    }
    s_state.threads[slot_idx] = .{};
    t.storage[0] = 0;
    return err_mod.ok;
}

pub fn fw_os_thread_sleep_ms(ms: u32) void {
    s_state.uptime_ms +%= ms;
}

pub fn fw_os_thread_yield() void {
    s_state.yields +%= 1;
}

pub fn fw_os_mutex_init(mutex: ?*FwOsMutex, recursive: bool) Ra8Err {
    var forced: Ra8Err = err_mod.ok;
    if (internalForced(fw_os_host_test_call_mutex_init, &forced)) return forced;

    const m = mutex orelse return err_mod.invalid_arg;
    mutexBlock(m).* = .{ .magic = mutex_magic, .depth = 0, .recursive = recursive };
    return err_mod.ok;
}

pub fn fw_os_mutex_deinit(mutex: ?*FwOsMutex) Ra8Err {
    var forced: Ra8Err = err_mod.ok;
    if (internalForced(fw_os_host_test_call_mutex_deinit, &forced)) return forced;

    const m = mutex orelse return err_mod.invalid_arg;
    const block = mutexBlock(m);
    if (block.magic != mutex_magic) return err_mod.invalid_state;
    if (block.depth != 0) return err_mod.busy;
    block.* = .{ .magic = 0, .depth = 0, .recursive = false };
    return err_mod.ok;
}

pub fn fw_os_mutex_lock(mutex: ?*FwOsMutex, timeout_ms: u32) Ra8Err {
    var forced: Ra8Err = err_mod.ok;
    if (internalForced(fw_os_host_test_call_mutex_lock, &forced)) return forced;

    const m = mutex orelse return err_mod.invalid_arg;
    const block = mutexBlock(m);
    if (block.magic != mutex_magic) return err_mod.invalid_state;
    if (block.depth != 0 and !block.recursive) return internalWaitFailed(timeout_ms);
    block.depth += 1;
    return err_mod.ok;
}

pub fn fw_os_mutex_unlock(mutex: ?*FwOsMutex) Ra8Err {
    var forced: Ra8Err = err_mod.ok;
    if (internalForced(fw_os_host_test_call_mutex_unlock, &forced)) return forced;

    const m = mutex orelse return err_mod.invalid_arg;
    const block = mutexBlock(m);
    if (block.magic != mutex_magic) return err_mod.invalid_state;
    if (block.depth == 0) return err_mod.access_denied;
    block.depth -= 1;
    return err_mod.ok;
}

pub fn fw_os_sem_init(sem: ?*FwOsSem, initial_count: u32) Ra8Err {
    var forced: Ra8Err = err_mod.ok;
    if (internalForced(fw_os_host_test_call_sem_init, &forced)) return forced;

    const s = sem orelse return err_mod.invalid_arg;
    semBlock(s).* = .{ .magic = sem_magic, .count = initial_count };
    return err_mod.ok;
}

pub fn fw_os_sem_deinit(sem: ?*FwOsSem) Ra8Err {
    var forced: Ra8Err = err_mod.ok;
    if (internalForced(fw_os_host_test_call_sem_deinit, &forced)) return forced;

    const s = sem orelse return err_mod.invalid_arg;
    const block = semBlock(s);
    if (block.magic != sem_magic) return err_mod.invalid_state;
    block.* = .{ .magic = 0, .count = 0 };
    return err_mod.ok;
}

pub fn fw_os_sem_take(sem: ?*FwOsSem, timeout_ms: u32) Ra8Err {
    var forced: Ra8Err = err_mod.ok;
    if (internalForced(fw_os_host_test_call_sem_take, &forced)) return forced;

    const s = sem orelse return err_mod.invalid_arg;
    const block = semBlock(s);
    if (block.magic != sem_magic) return err_mod.invalid_state;
    if (block.count == 0) return internalWaitFailed(timeout_ms);
    block.count -= 1;
    return err_mod.ok;
}

pub fn fw_os_sem_give(sem: ?*FwOsSem) Ra8Err {
    var forced: Ra8Err = err_mod.ok;
    if (internalForced(fw_os_host_test_call_sem_give, &forced)) return forced;

    const s = sem orelse return err_mod.invalid_arg;
    const block = semBlock(s);
    if (block.magic != sem_magic) return err_mod.invalid_state;
    block.count += 1;
    return err_mod.ok;
}

pub fn fw_os_uptime_ms() u32 {
    return s_state.uptime_ms;
}

pub fn fw_os_tick_hz() u32 {
    return tick_hz_value;
}

pub fn fw_os_irq_lock() FwOsIrqKey {
    const prev = s_state.irq_mask;
    s_state.irq_mask = 1;
    s_state.irq_locks +%= 1;
    return prev;
}

pub fn fw_os_irq_unlock(key: FwOsIrqKey) void {
    s_state.irq_mask = if (key != 0) 1 else 0;
    s_state.irq_unlocks +%= 1;
}

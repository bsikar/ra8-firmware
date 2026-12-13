//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Eclipse ThreadX binding of the `libs/if/inc/fw_os.h` port contract.
//!
//! Pure tick, priority-band, and status mappings come from `fw_os_threadx.h`
//! (and are verified against `tx_api.h` at comptime). This file places
//! `TX_THREAD`, `TX_MUTEX`, and `TX_SEMAPHORE` inside caller-owned `fw_os_*_t`
//! storage and forwards lifecycle/synchronization operations to ThreadX.

const std = @import("std");
const c = @import("c");

comptime {
    std.debug.assert(c.K_FW_OS_TX_NO_WAIT == c.TX_NO_WAIT);
    std.debug.assert(c.K_FW_OS_TX_WAIT_FOREVER == c.TX_WAIT_FOREVER);
    std.debug.assert(c.K_FW_OS_TX_MAX_PRIORITIES == c.TX_MAX_PRIORITIES);
    std.debug.assert(@as(u32, c.k_fw_os_tx_success) == c.TX_SUCCESS);
    std.debug.assert(@as(u32, c.k_fw_os_tx_deleted) == c.TX_DELETED);
    std.debug.assert(@as(u32, c.k_fw_os_tx_ptr_error) == c.TX_PTR_ERROR);
    std.debug.assert(@as(u32, c.k_fw_os_tx_wait_error) == c.TX_WAIT_ERROR);
    std.debug.assert(@as(u32, c.k_fw_os_tx_size_error) == c.TX_SIZE_ERROR);
    std.debug.assert(@as(u32, c.k_fw_os_tx_semaphore_error) == c.TX_SEMAPHORE_ERROR);
    std.debug.assert(@as(u32, c.k_fw_os_tx_no_instance) == c.TX_NO_INSTANCE);
    std.debug.assert(@as(u32, c.k_fw_os_tx_thread_error) == c.TX_THREAD_ERROR);
    std.debug.assert(@as(u32, c.k_fw_os_tx_priority_error) == c.TX_PRIORITY_ERROR);
    std.debug.assert(@as(u32, c.k_fw_os_tx_delete_error) == c.TX_DELETE_ERROR);
    std.debug.assert(@as(u32, c.k_fw_os_tx_caller_error) == c.TX_CALLER_ERROR);
    std.debug.assert(@as(u32, c.k_fw_os_tx_wait_aborted) == c.TX_WAIT_ABORTED);
    std.debug.assert(@as(u32, c.k_fw_os_tx_mutex_error) == c.TX_MUTEX_ERROR);
    std.debug.assert(@as(u32, c.k_fw_os_tx_not_available) == c.TX_NOT_AVAILABLE);
    std.debug.assert(@as(u32, c.k_fw_os_tx_not_owned) == c.TX_NOT_OWNED);
    std.debug.assert(@sizeOf(c.ULONG) >= @sizeOf(?*anyopaque));
    std.debug.assert(@sizeOf(c.UINT) <= @sizeOf(c.fw_os_irq_key_t));
}

const k_thread_magic: u32 = 0x7478_4F53; // "txOS"
const k_mutex_magic: u32 = 0x7478_4D58; // "txMX"
const k_sem_magic: u32 = 0x7478_5345; // "txSE"

var s_unnamed: [6:0]c.CHAR = .{ 'f', 'w', '_', 'o', 's', 0 };

const InternalThread = extern struct {
    tx: c.TX_THREAD,
    entry: ?*const fn (?*anyopaque) callconv(.c) void,
    arg: ?*anyopaque,
    magic: u32,
};

const InternalMutex = extern struct {
    tx: c.TX_MUTEX,
    magic: u32,
};

const InternalSem = extern struct {
    tx: c.TX_SEMAPHORE,
    magic: u32,
};

comptime {
    std.debug.assert(@sizeOf(InternalThread) <= @sizeOf(c.fw_os_thread_t));
    std.debug.assert(@sizeOf(InternalMutex) <= @sizeOf(c.fw_os_mutex_t));
    std.debug.assert(@sizeOf(InternalSem) <= @sizeOf(c.fw_os_sem_t));
    std.debug.assert(@alignOf(InternalThread) <= @alignOf(c.fw_os_thread_t));
    std.debug.assert(@alignOf(InternalMutex) <= @alignOf(c.fw_os_mutex_t));
    std.debug.assert(@alignOf(InternalSem) <= @alignOf(c.fw_os_sem_t));
}

fn internalTrampoline(entry_input: c.ULONG) callconv(.c) void {
    const addr: usize = @intCast(entry_input);
    if (addr == 0) return;
    const self: *InternalThread = @ptrFromInt(addr);
    if (self.magic == k_thread_magic) {
        if (self.entry) |entry_fn| {
            entry_fn(self.arg);
        }
    }
}

fn internalCfgOk(cfg_opt: ?*const c.fw_os_thread_cfg_t) bool {
    const cfg = cfg_opt orelse return false;
    return cfg.entry != null and
        cfg.stack != null and
        cfg.stack_bytes >= @as(usize, c.TX_MINIMUM_STACK) and
        cfg.stack_bytes <= @as(usize, std.math.maxInt(u32)) and
        @as(u32, cfg.priority) < @as(u32, c.TX_MAX_PRIORITIES);
}

fn internalNameOrDefault(name: ?[*:0]const u8) [*c]c.CHAR {
    if (name) |n| return @ptrCast(@constCast(n));
    return @ptrCast(&s_unnamed);
}

pub export fn fw_os_thread_create(
    thread: ?*c.fw_os_thread_t,
    cfg: ?*const c.fw_os_thread_cfg_t,
) callconv(.c) c.ra8_err_t {
    const thread_ptr = thread orelse return c.k_ra8_err_invalid_arg;
    if (!internalCfgOk(cfg)) return c.k_ra8_err_invalid_arg;
    const config = cfg.?;

    const self: *InternalThread = @ptrCast(@alignCast(thread_ptr));
    self.entry = config.entry;
    self.arg = config.arg;
    self.magic = k_thread_magic;

    const priority = c.fw_os_threadx_priority_for(@as(u32, config.priority));
    const status = c.tx_thread_create(
        &self.tx,
        internalNameOrDefault(config.name),
        internalTrampoline,
        @as(c.ULONG, @intCast(@intFromPtr(self))),
        config.stack,
        @as(c.ULONG, @intCast(config.stack_bytes)),
        @as(c.UINT, @intCast(priority)),
        @as(c.UINT, @intCast(priority)),
        c.TX_NO_TIME_SLICE,
        c.TX_AUTO_START,
    );

    if (status != c.TX_SUCCESS) {
        self.magic = 0;
        return c.fw_os_threadx_err_for(@as(u32, @intCast(status)), false);
    }
    return c.k_ra8_ok;
}

pub export fn fw_os_thread_delete(thread: ?*c.fw_os_thread_t) callconv(.c) c.ra8_err_t {
    const thread_ptr = thread orelse return c.k_ra8_err_invalid_arg;
    const self: *InternalThread = @ptrCast(@alignCast(thread_ptr));
    if (self.magic != k_thread_magic) return c.k_ra8_err_invalid_state;

    const terminated = c.tx_thread_terminate(&self.tx);
    if (terminated != c.TX_SUCCESS) {
        return c.fw_os_threadx_err_for(@as(u32, @intCast(terminated)), false);
    }

    const status = c.tx_thread_delete(&self.tx);
    if (status != c.TX_SUCCESS) {
        return c.fw_os_threadx_err_for(@as(u32, @intCast(status)), false);
    }
    self.magic = 0;
    return c.k_ra8_ok;
}

pub export fn fw_os_thread_sleep_ms(ms: u32) callconv(.c) void {
    if (ms == 0) {
        _ = c.tx_thread_relinquish();
        return;
    }
    const ticks = c.fw_os_threadx_ticks_for(ms, @as(u32, c.TX_TIMER_TICKS_PER_SECOND));
    _ = c.tx_thread_sleep(@as(c.ULONG, ticks));
}

pub export fn fw_os_thread_yield() callconv(.c) void {
    _ = c.tx_thread_relinquish();
}

pub export fn fw_os_mutex_init(
    mutex: ?*c.fw_os_mutex_t,
    recursive: bool,
) callconv(.c) c.ra8_err_t {
    _ = recursive;
    const mutex_ptr = mutex orelse return c.k_ra8_err_invalid_arg;
    const self: *InternalMutex = @ptrCast(@alignCast(mutex_ptr));
    const status = c.tx_mutex_create(&self.tx, &s_unnamed, c.TX_INHERIT);
    if (status != c.TX_SUCCESS) {
        return c.fw_os_threadx_err_for(@as(u32, @intCast(status)), false);
    }
    self.magic = k_mutex_magic;
    return c.k_ra8_ok;
}

pub export fn fw_os_mutex_deinit(mutex: ?*c.fw_os_mutex_t) callconv(.c) c.ra8_err_t {
    const mutex_ptr = mutex orelse return c.k_ra8_err_invalid_arg;
    const self: *InternalMutex = @ptrCast(@alignCast(mutex_ptr));
    if (self.magic != k_mutex_magic) return c.k_ra8_err_invalid_state;

    var name: [*c]c.CHAR = null;
    var count: c.ULONG = 0;
    var owner: ?*c.TX_THREAD = null;
    var first_suspended: ?*c.TX_THREAD = null;
    var suspended: c.ULONG = 0;
    var next: ?*c.TX_MUTEX = null;
    const queried = c.tx_mutex_info_get(
        &self.tx,
        &name,
        &count,
        &owner,
        &first_suspended,
        &suspended,
        &next,
    );
    if (queried != c.TX_SUCCESS) {
        return c.fw_os_threadx_err_for(@as(u32, @intCast(queried)), false);
    }
    if (count != 0 or suspended != 0) return c.k_ra8_err_busy;

    const status = c.tx_mutex_delete(&self.tx);
    if (status != c.TX_SUCCESS) {
        return c.fw_os_threadx_err_for(@as(u32, @intCast(status)), false);
    }
    self.magic = 0;
    return c.k_ra8_ok;
}

pub export fn fw_os_mutex_lock(
    mutex: ?*c.fw_os_mutex_t,
    timeout_ms: u32,
) callconv(.c) c.ra8_err_t {
    const mutex_ptr = mutex orelse return c.k_ra8_err_invalid_arg;
    const self: *InternalMutex = @ptrCast(@alignCast(mutex_ptr));
    if (self.magic != k_mutex_magic) return c.k_ra8_err_invalid_state;

    const wait = c.fw_os_threadx_ticks_for(timeout_ms, @as(u32, c.TX_TIMER_TICKS_PER_SECOND));
    const status = c.tx_mutex_get(&self.tx, @as(c.ULONG, wait));
    return c.fw_os_threadx_err_for(@as(u32, @intCast(status)), timeout_ms != 0);
}

pub export fn fw_os_mutex_unlock(mutex: ?*c.fw_os_mutex_t) callconv(.c) c.ra8_err_t {
    const mutex_ptr = mutex orelse return c.k_ra8_err_invalid_arg;
    const self: *InternalMutex = @ptrCast(@alignCast(mutex_ptr));
    if (self.magic != k_mutex_magic) return c.k_ra8_err_invalid_state;

    return c.fw_os_threadx_err_for(@as(u32, @intCast(c.tx_mutex_put(&self.tx))), false);
}

pub export fn fw_os_sem_init(
    sem: ?*c.fw_os_sem_t,
    initial_count: u32,
) callconv(.c) c.ra8_err_t {
    const sem_ptr = sem orelse return c.k_ra8_err_invalid_arg;
    const self: *InternalSem = @ptrCast(@alignCast(sem_ptr));
    const status = c.tx_semaphore_create(&self.tx, &s_unnamed, @as(c.ULONG, initial_count));
    if (status != c.TX_SUCCESS) {
        return c.fw_os_threadx_err_for(@as(u32, @intCast(status)), false);
    }
    self.magic = k_sem_magic;
    return c.k_ra8_ok;
}

pub export fn fw_os_sem_deinit(sem: ?*c.fw_os_sem_t) callconv(.c) c.ra8_err_t {
    const sem_ptr = sem orelse return c.k_ra8_err_invalid_arg;
    const self: *InternalSem = @ptrCast(@alignCast(sem_ptr));
    if (self.magic != k_sem_magic) return c.k_ra8_err_invalid_state;

    var name: [*c]c.CHAR = null;
    var current: c.ULONG = 0;
    var first_suspended: ?*c.TX_THREAD = null;
    var suspended: c.ULONG = 0;
    var next: ?*c.TX_SEMAPHORE = null;
    const queried = c.tx_semaphore_info_get(
        &self.tx,
        &name,
        &current,
        &first_suspended,
        &suspended,
        &next,
    );
    if (queried != c.TX_SUCCESS) {
        return c.fw_os_threadx_err_for(@as(u32, @intCast(queried)), false);
    }
    if (suspended != 0) return c.k_ra8_err_busy;

    const status = c.tx_semaphore_delete(&self.tx);
    if (status != c.TX_SUCCESS) {
        return c.fw_os_threadx_err_for(@as(u32, @intCast(status)), false);
    }
    self.magic = 0;
    return c.k_ra8_ok;
}

pub export fn fw_os_sem_take(
    sem: ?*c.fw_os_sem_t,
    timeout_ms: u32,
) callconv(.c) c.ra8_err_t {
    const sem_ptr = sem orelse return c.k_ra8_err_invalid_arg;
    const self: *InternalSem = @ptrCast(@alignCast(sem_ptr));
    if (self.magic != k_sem_magic) return c.k_ra8_err_invalid_state;

    const wait = c.fw_os_threadx_ticks_for(timeout_ms, @as(u32, c.TX_TIMER_TICKS_PER_SECOND));
    const status = c.tx_semaphore_get(&self.tx, @as(c.ULONG, wait));
    return c.fw_os_threadx_err_for(@as(u32, @intCast(status)), timeout_ms != 0);
}

pub export fn fw_os_sem_give(sem: ?*c.fw_os_sem_t) callconv(.c) c.ra8_err_t {
    const sem_ptr = sem orelse return c.k_ra8_err_invalid_arg;
    const self: *InternalSem = @ptrCast(@alignCast(sem_ptr));
    if (self.magic != k_sem_magic) return c.k_ra8_err_invalid_state;

    return c.fw_os_threadx_err_for(@as(u32, @intCast(c.tx_semaphore_put(&self.tx))), false);
}

pub export fn fw_os_uptime_ms() callconv(.c) u32 {
    return c.fw_os_threadx_ms_for(@as(u32, @intCast(c.tx_time_get())), @as(u32, c.TX_TIMER_TICKS_PER_SECOND));
}

pub export fn fw_os_tick_hz() callconv(.c) u32 {
    return @as(u32, c.TX_TIMER_TICKS_PER_SECOND);
}

pub export fn fw_os_irq_lock() callconv(.c) c.fw_os_irq_key_t {
    return @as(c.fw_os_irq_key_t, @intCast(c.tx_interrupt_control(c.TX_INT_DISABLE)));
}

pub export fn fw_os_irq_unlock(key: c.fw_os_irq_key_t) callconv(.c) void {
    _ = c.tx_interrupt_control(@as(c.UINT, @intCast(key)));
}

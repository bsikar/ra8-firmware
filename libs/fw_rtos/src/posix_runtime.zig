//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! POSIX pthread ThreadX C-ABI compatibility layer for host test harnesses
//! (`zig build tcpip-host`, alias `netxduo-host`, `RA8FW-1621`). Mirrors the ABI of `libs/fw_rtos/inc/tx_api.h`
//! on 64-bit Linux hosts with zero Eclipse ThreadX code.

pub const std = @import("std");
pub const c = std.c;
extern "c" fn pthread_exit(retval: ?*anyopaque) callconv(.c) noreturn;

pub const ULONG = usize;
pub const UINT = u32;
pub const CHAR = u8;
pub const UCHAR = u8;

pub const TX_SUCCESS: UINT = 0x00;
pub const TX_POOL_ERROR: UINT = 0x02;
pub const TX_PTR_ERROR: UINT = 0x03;
pub const TX_SIZE_ERROR: UINT = 0x05;
pub const TX_GROUP_ERROR: UINT = 0x06;
pub const TX_NO_EVENTS: UINT = 0x07;
pub const TX_OPTION_ERROR: UINT = 0x08;
pub const TX_QUEUE_ERROR: UINT = 0x09;
pub const TX_QUEUE_EMPTY: UINT = 0x0A;
pub const TX_QUEUE_FULL: UINT = 0x0B;
pub const TX_SEMAPHORE_ERROR: UINT = 0x0C;
pub const TX_NO_INSTANCE: UINT = 0x0D;
pub const TX_THREAD_ERROR: UINT = 0x0E;
pub const TX_NO_MEMORY: UINT = 0x10;
pub const TX_WAIT_ABORTED: UINT = 0x1A;
pub const TX_MUTEX_ERROR: UINT = 0x1C;
pub const TX_NOT_AVAILABLE: UINT = 0x1D;
pub const TX_NOT_OWNED: UINT = 0x1E;

pub const TX_NO_WAIT: ULONG = 0;
pub const TX_WAIT_FOREVER: ULONG = 0xFFFFFFFF;
pub const TX_AND: UINT = 2;
pub const TX_AND_CLEAR: UINT = 3;
pub const TX_OR: UINT = 0;
pub const TX_OR_CLEAR: UINT = 1;
pub const TX_AUTO_START: UINT = 1;
pub const TX_AUTO_ACTIVATE: UINT = 1;

pub const TX_READY: UINT = 0;
pub const TX_COMPLETED: UINT = 1;
pub const TX_TERMINATED: UINT = 2;
pub const TX_SUSPENDED: UINT = 3;
pub const TX_SLEEP: UINT = 4;

pub const TX_THREAD_ID: ULONG = 0x54485244;
pub const TX_SEMAPHORE_ID: ULONG = 0x53454D41;
pub const TX_MUTEX_ID: ULONG = 0x4D555445;
pub const TX_EVENT_FLAGS_ID: ULONG = 0x44564E54;
pub const TX_QUEUE_ID: ULONG = 0x51554555;
pub const TX_TIMER_ID: ULONG = 0x4154494D;
pub const TX_BYTE_POOL_ID: ULONG = 0x42595445;
pub const TX_BLOCK_POOL_ID: ULONG = 0x424C4F43;
pub const RA8_MAGIC: ULONG = 0x5A525458;

pub const TxTimerInternal = extern struct {
    tx_timer_internal_remaining_ticks: ULONG = 0,
    tx_timer_internal_re_initialize_ticks: ULONG = 0,
    tx_timer_internal_timeout_function: ?*const fn (ULONG) callconv(.c) void = null,
    tx_timer_internal_timeout_param: ULONG = 0,
    tx_timer_internal_active_next: ?*TxTimerInternal = null,
    tx_timer_internal_active_previous: ?*TxTimerInternal = null,
};

pub const TxTimer = extern struct {
    tx_timer_id: ULONG = 0,
    tx_timer_name: ?[*:0]u8 = null,
    tx_timer_internal: TxTimerInternal = .{},
    tx_timer_created_next: ?*TxTimer = null,
    tx_timer_created_previous: ?*TxTimer = null,
    ra8_slot: ULONG = 0,
    ra8_magic: ULONG = 0,
};

pub const TxThread = extern struct {
    tx_thread_id: ULONG = 0,
    tx_thread_run_count: ULONG = 0,
    tx_thread_stack_ptr: ?*anyopaque = null,
    tx_thread_stack_start: ?*anyopaque = null,
    tx_thread_stack_end: ?*anyopaque = null,
    tx_thread_stack_size: ULONG = 0,
    tx_thread_time_slice: ULONG = 0,
    tx_thread_new_time_slice: ULONG = 0,
    tx_thread_ready_next: ?*TxThread = null,
    tx_thread_ready_previous: ?*TxThread = null,
    tx_thread_name: ?[*:0]u8 = null,
    tx_thread_priority: UINT = 0,
    tx_thread_state: UINT = 0,
    tx_thread_delayed_suspend: UINT = 0,
    tx_thread_suspending: UINT = 0,
    tx_thread_preempt_threshold: UINT = 0,
    tx_thread_entry: ?*const fn (ULONG) callconv(.c) void = null,
    tx_thread_entry_parameter: ULONG = 0,
    tx_thread_timer: TxTimerInternal = .{},
    tx_thread_suspend_cleanup: ?*const fn (*TxThread, ULONG) callconv(.c) void = null,
    tx_thread_suspend_control_block: ?*anyopaque = null,
    tx_thread_suspended_next: ?*TxThread = null,
    tx_thread_suspended_previous: ?*TxThread = null,
    tx_thread_suspend_info: ULONG = 0,
    tx_thread_additional_suspend_info: ?*anyopaque = null,
    tx_thread_suspend_option: UINT = 0,
    tx_thread_suspend_status: UINT = 0,
    tx_thread_created_next: ?*TxThread = null,
    tx_thread_created_previous: ?*TxThread = null,
    tx_thread_filex_ptr: ?*anyopaque = null,
    tx_thread_user_priority: UINT = 0,
    tx_thread_user_preempt_threshold: UINT = 0,
    tx_thread_inherit_priority: UINT = 0,
    tx_thread_owned_mutex_count: UINT = 0,
    tx_thread_owned_mutex_list: ?*TxMutex = null,
    ra8_tid: ULONG = 0,
    ra8_magic: ULONG = 0,
    ra8_suspend_seq: ULONG = 0,
    ra8_reserved: ULONG = 0,
};

pub const TxSemaphore = extern struct {
    tx_semaphore_id: ULONG = 0,
    tx_semaphore_name: ?[*:0]u8 = null,
    tx_semaphore_count: ULONG = 0,
    tx_semaphore_suspension_list: ?*TxThread = null,
    tx_semaphore_suspended_count: UINT = 0,
    ra8_slot: ULONG = 0,
    ra8_magic: ULONG = 0,
};

pub const TxMutex = extern struct {
    tx_mutex_id: ULONG = 0,
    tx_mutex_name: ?[*:0]u8 = null,
    tx_mutex_ownership_count: UINT = 0,
    tx_mutex_owner: ?*TxThread = null,
    tx_mutex_inherit: UINT = 0,
    tx_mutex_original_priority: UINT = 0,
    tx_mutex_suspension_list: ?*TxThread = null,
    tx_mutex_suspended_count: UINT = 0,
    tx_mutex_created_next: ?*TxMutex = null,
    tx_mutex_created_previous: ?*TxMutex = null,
    tx_mutex_owned_next: ?*TxMutex = null,
    tx_mutex_owned_previous: ?*TxMutex = null,
    ra8_slot: ULONG = 0,
};

pub const TxEventFlagsGroup = extern struct {
    tx_event_flags_group_id: ULONG = 0,
    tx_event_flags_group_name: ?[*:0]u8 = null,
    tx_event_flags_group_current: ULONG = 0,
    tx_event_flags_group_reset_search: UINT = 0,
    tx_event_flags_group_suspension_list: ?*TxThread = null,
    tx_event_flags_group_suspended_count: UINT = 0,
    tx_event_flags_group_created_next: ?*TxEventFlagsGroup = null,
    tx_event_flags_group_created_previous: ?*TxEventFlagsGroup = null,
    ra8_slot: ULONG = 0,
};

pub const TxQueue = extern struct {
    tx_queue_id: ULONG = 0,
    tx_queue_name: ?[*:0]u8 = null,
    tx_queue_message_size: UINT = 0,
    tx_queue_capacity: UINT = 0,
    tx_queue_enqueued: UINT = 0,
    tx_queue_available_storage: UINT = 0,
    tx_queue_start: ?[*]ULONG = null,
    tx_queue_end: ?[*]ULONG = null,
    tx_queue_read: ?[*]ULONG = null,
    tx_queue_write: ?[*]ULONG = null,
    tx_queue_suspension_list: ?*TxThread = null,
    tx_queue_suspended_count: UINT = 0,
    ra8_slot: ULONG = 0,
    ra8_magic: ULONG = 0,
};

pub const TxBytePool = extern struct {
    tx_byte_pool_id: ULONG = 0,
    tx_byte_pool_name: ?[*:0]u8 = null,
    tx_byte_pool_available: ULONG = 0,
    tx_byte_pool_fragments: UINT = 0,
    tx_byte_pool_list: ?[*]u8 = null,
    tx_byte_pool_search: ?[*]u8 = null,
    tx_byte_pool_start: ?[*]u8 = null,
    tx_byte_pool_size: ULONG = 0,
    tx_byte_pool_owner: ?*TxThread = null,
    tx_byte_pool_suspension_list: ?*TxThread = null,
    tx_byte_pool_suspended_count: UINT = 0,
    tx_byte_pool_created_next: ?*TxBytePool = null,
    ra8_magic: ULONG = 0,
};

pub const TxBlockPool = extern struct {
    tx_block_pool_id: ULONG = 0,
    tx_block_pool_name: ?[*:0]u8 = null,
    tx_block_pool_available: UINT = 0,
    tx_block_pool_total: UINT = 0,
    tx_block_pool_available_list: ?[*]u8 = null,
    tx_block_pool_start: ?[*]u8 = null,
    tx_block_pool_size: ULONG = 0,
    tx_block_pool_block_size: UINT = 0,
    tx_block_pool_suspension_list: ?*TxThread = null,
    tx_block_pool_suspended_count: UINT = 0,
    tx_block_pool_created_next: ?*TxBlockPool = null,
    ra8_magic: ULONG = 0,
};

var s_lock: c.pthread_mutex_t = c.PTHREAD_MUTEX_INITIALIZER;
var s_cond: c.pthread_cond_t = c.PTHREAD_COND_INITIALIZER;
threadlocal var tl_lock_depth: usize = 0;

var s_kernel_started: bool = false;
pub var s_ticks: u64 = 0;
pub var s_unused_mem: [64]u8 align(8) = @splat(0);

pub const ThreadSlot = struct {
    in_use: bool = false,
    exited: bool = false,
    tp: ?*TxThread = null,
    pthread: c.pthread_t = undefined,
    wait_aborted: bool = false,
    sleep_until: u64 = 0,
    sleeping: bool = false,
    suspend_timeout_armed: bool = false,
    suspend_until: u64 = 0,
};

pub const max_threads: usize = 32;
pub const max_timers: usize = 32;
pub var s_threads: [max_threads]ThreadSlot = @splat(.{});
pub var s_timers: [max_timers]?*TxTimer = @splat(null);
threadlocal var tl_self_thread: ?*TxThread = null;

pub export var _tx_thread_current_ptr: ?*TxThread = null;
pub export var _tx_thread_preempt_disable: UINT = 0;
pub export var _tx_thread_system_state: ULONG = 0;
pub export var _tx_timer_thread: TxThread = .{};
pub export var _tx_timer_system_clock: ULONG = 0;

pub fn lockAcquire() usize {
    const prev = tl_lock_depth;
    if (prev > 0) {
        tl_lock_depth = prev + 1;
        return prev;
    }
    _ = c.pthread_mutex_lock(&s_lock);
    tl_lock_depth = 1;
    return 0;
}

pub fn lockRestore(prev_depth: usize) void {
    if (tl_lock_depth <= prev_depth) return;
    tl_lock_depth = prev_depth;
    if (prev_depth == 0) {
        _ = c.pthread_mutex_unlock(&s_lock);
    }
}

fn exitSelfIfTerminated(tp: *TxThread) void {
    if (tp.tx_thread_state == TX_TERMINATED) {
        if (tp.ra8_magic == RA8_MAGIC and tp.ra8_tid < max_threads) {
            s_threads[@intCast(tp.ra8_tid)].exited = true;
        }
        _ = c.pthread_cond_broadcast(&s_cond);
        tl_lock_depth = 0;
        _ = c.pthread_mutex_unlock(&s_lock);
        pthread_exit(null);
    }
}

pub fn lockWait() void {
    if (tl_self_thread) |tp| exitSelfIfTerminated(tp);
    const saved = tl_lock_depth;
    tl_lock_depth = 0;
    _ = c.pthread_cond_wait(&s_cond, &s_lock);
    tl_lock_depth = saved;
    if (tl_self_thread) |tp| exitSelfIfTerminated(tp);
}

pub fn lockNotify() void {
    _ = c.pthread_cond_broadcast(&s_cond);
}

pub fn deadlineFrom(wait_option: ULONG) ?u64 {
    if (wait_option == TX_WAIT_FOREVER) return null;
    if (wait_option == TX_NO_WAIT) return s_ticks;
    return s_ticks + @as(u64, @intCast(wait_option));
}

pub fn timedOut(deadline: ?u64) bool {
    return if (deadline) |d| s_ticks >= d else false;
}

fn threadEntryWrapper(arg: ?*anyopaque) callconv(.c) ?*anyopaque {
    const tp: *TxThread = @ptrCast(@alignCast(arg.?));
    tl_self_thread = tp;
    const prev = lockAcquire();
    while (!s_kernel_started or tp.tx_thread_state == TX_SUSPENDED) {
        if (tp.tx_thread_state == TX_TERMINATED) {
            if (tp.ra8_magic == RA8_MAGIC and tp.ra8_tid < max_threads) {
                s_threads[@intCast(tp.ra8_tid)].exited = true;
            }
            lockNotify();
            lockRestore(prev);
            return null;
        }
        lockWait();
    }
    _tx_thread_current_ptr = tp;
    lockRestore(prev);
    if (tp.tx_thread_entry) |entry_fn| {
        entry_fn(tp.tx_thread_entry_parameter);
    }
    const prev2 = lockAcquire();
    if (tp.ra8_magic == RA8_MAGIC and tp.ra8_tid < max_threads) {
        s_threads[@intCast(tp.ra8_tid)].exited = true;
    }
    if (tp.tx_thread_state != TX_TERMINATED) tp.tx_thread_state = TX_COMPLETED;
    lockNotify();
    lockRestore(prev2);
    return null;
}

fn tickThreadLoop(_: ?*anyopaque) callconv(.c) ?*anyopaque {
    const ts = c.timespec{ .sec = 0, .nsec = 1_000_000 };
    while (true) {
        _ = c.nanosleep(&ts, null);
        const prev = lockAcquire();
        s_ticks += 1;
        _tx_timer_system_clock +%= 1;

        const TimerDue = struct { cb: *const fn (ULONG) callconv(.c) void, param: ULONG };
        const ThreadDue = struct {
            tp: *TxThread,
            cleanup: ?*const fn (*TxThread, ULONG) callconv(.c) void,
            seq: ULONG,
            tcb: ?*const fn (ULONG) callconv(.c) void,
            param: ULONG,
        };
        var due_timers: [max_timers]TimerDue = undefined;
        var due_timer_n: usize = 0;
        var due_threads: [max_threads]ThreadDue = undefined;
        var due_thread_n: usize = 0;

        for (s_timers) |tm_opt| {
            const tm = tm_opt orelse continue;
            if (tm.tx_timer_id != TX_TIMER_ID or tm.ra8_slot == 0) continue;
            if (tm.tx_timer_internal.tx_timer_internal_remaining_ticks > 0) {
                tm.tx_timer_internal.tx_timer_internal_remaining_ticks -= 1;
            }
            if (tm.tx_timer_internal.tx_timer_internal_remaining_ticks == 0) {
                const cb = tm.tx_timer_internal.tx_timer_internal_timeout_function;
                const param = tm.tx_timer_internal.tx_timer_internal_timeout_param;
                if (tm.tx_timer_internal.tx_timer_internal_re_initialize_ticks != 0) {
                    tm.tx_timer_internal.tx_timer_internal_remaining_ticks = tm.tx_timer_internal.tx_timer_internal_re_initialize_ticks;
                } else {
                    tm.ra8_slot = 0;
                }
                if (cb) |f| {
                    due_timers[due_timer_n] = .{ .cb = f, .param = param };
                    due_timer_n += 1;
                }
            }
        }

        for (&s_threads) |*sl| {
            if (!sl.in_use) continue;
            const tp = sl.tp orelse continue;
            if (sl.suspend_timeout_armed and s_ticks >= sl.suspend_until) {
                sl.suspend_timeout_armed = false;
                tp.tx_thread_timer.tx_timer_internal_remaining_ticks = 0;
                const cleanup = tp.tx_thread_suspend_cleanup;
                if (cleanup != null) tp.tx_thread_suspend_cleanup = null;
                due_threads[due_thread_n] = .{
                    .tp = tp,
                    .cleanup = cleanup,
                    .seq = tp.ra8_suspend_seq,
                    .tcb = tp.tx_thread_timer.tx_timer_internal_timeout_function,
                    .param = tp.tx_thread_timer.tx_timer_internal_timeout_param,
                };
                due_thread_n += 1;
            }
        }

        lockNotify();
        lockRestore(prev);

        for (due_timers[0..due_timer_n]) |dt| {
            dt.cb(dt.param);
        }
        for (due_threads[0..due_thread_n]) |dt| {
            if (dt.cleanup) |cleanup| cleanup(dt.tp, dt.seq);
            if (dt.tcb) |tcb| tcb(dt.param);
        }
    }
}

pub export fn _tx_thread_interrupt_disable() callconv(.c) UINT {
    return @intCast(lockAcquire());
}

pub export fn _tx_thread_interrupt_restore(prev: UINT) callconv(.c) void {
    lockRestore(@intCast(prev));
}

pub export fn _tx_thread_interrupt_control(new_posture: UINT) callconv(.c) UINT {
    if (new_posture != 0) return @intCast(lockAcquire());
    const prev = lockAcquire();
    lockRestore(0);
    return @intCast(prev);
}

pub export fn _tx_thread_get_system_state() callconv(.c) ULONG {
    return _tx_thread_system_state;
}

pub export fn _tx_time_get() callconv(.c) ULONG {
    const prev = lockAcquire();
    defer lockRestore(prev);
    return @truncate(s_ticks);
}

pub export fn _tx_time_set(new_time: ULONG) callconv(.c) void {
    const prev = lockAcquire();
    defer lockRestore(prev);
    s_ticks = @intCast(new_time);
    _tx_timer_system_clock = new_time;
}

pub export fn _tx_initialize_kernel_enter() callconv(.c) void {
    _tx_thread_system_state = 1;
    if (@extern(?*const fn (?*anyopaque) callconv(.c) void, .{ .name = "tx_application_define", .linkage = .weak })) |app_def| {
        app_def(&s_unused_mem);
    }
    const prev = lockAcquire();
    _tx_thread_system_state = 0;
    s_kernel_started = true;
    var tick_pt: c.pthread_t = undefined;
    _ = c.pthread_create(&tick_pt, null, &tickThreadLoop, null);
    _ = c.pthread_detach(tick_pt);
    lockNotify();
    lockRestore(prev);
    const ts = c.timespec{ .sec = 1, .nsec = 0 };
    while (true) _ = c.nanosleep(&ts, null);
}

// Threads
pub export fn _tx_thread_identify() callconv(.c) ?*TxThread {
    return tl_self_thread orelse _tx_thread_current_ptr;
}

pub export fn _tx_thread_create(
    thread_opt: ?*TxThread,
    name_ptr: ?[*:0]u8,
    entry_function: ?*const fn (ULONG) callconv(.c) void,
    entry_input: ULONG,
    stack_start: ?*anyopaque,
    stack_size: ULONG,
    priority: UINT,
    preempt_threshold: UINT,
    time_slice: ULONG,
    auto_start: UINT,
) callconv(.c) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    const entry_fn = entry_function orelse return TX_PTR_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    var slot_idx: ?usize = null;
    for (&s_threads, 0..) |*sl, i| {
        if (!sl.in_use) {
            sl.* = .{ .in_use = true, .tp = tp };
            slot_idx = i;
            break;
        }
    }
    const idx = slot_idx orelse return TX_NO_MEMORY;
    tp.* = .{};
    tp.tx_thread_id = TX_THREAD_ID;
    tp.tx_thread_name = name_ptr;
    tp.tx_thread_stack_start = stack_start;
    tp.tx_thread_stack_size = stack_size;
    tp.tx_thread_priority = priority;
    tp.tx_thread_user_priority = priority;
    tp.tx_thread_preempt_threshold = preempt_threshold;
    tp.tx_thread_user_preempt_threshold = preempt_threshold;
    tp.tx_thread_time_slice = time_slice;
    tp.tx_thread_state = if (auto_start == TX_AUTO_START) TX_READY else TX_SUSPENDED;
    tp.tx_thread_entry = entry_fn;
    tp.tx_thread_entry_parameter = entry_input;
    tp.ra8_tid = @intCast(idx);
    tp.ra8_magic = RA8_MAGIC;
    _ = c.pthread_create(&s_threads[idx].pthread, null, &threadEntryWrapper, tp);
    _ = c.pthread_detach(s_threads[idx].pthread);
    lockNotify();
    return TX_SUCCESS;
}

pub export fn _txe_thread_create(
    thread_opt: ?*TxThread,
    name_ptr: ?[*:0]u8,
    entry_function: ?*const fn (ULONG) callconv(.c) void,
    entry_input: ULONG,
    stack_start: ?*anyopaque,
    stack_size: ULONG,
    priority: UINT,
    preempt_threshold: UINT,
    time_slice: ULONG,
    auto_start: UINT,
    thread_cb_size: UINT,
) callconv(.c) UINT {
    if (thread_cb_size != @sizeOf(TxThread)) return TX_THREAD_ERROR;
    return _tx_thread_create(thread_opt, name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start);
}

pub export fn _tx_thread_delete(thread_opt: ?*TxThread) callconv(.c) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (tp.ra8_magic != RA8_MAGIC or tp.ra8_tid >= max_threads) return TX_THREAD_ERROR;
    s_threads[@intCast(tp.ra8_tid)] = .{};
    tp.tx_thread_id = 0;
    tp.ra8_magic = 0;
    lockNotify();
    return TX_SUCCESS;
}
pub export fn _txe_thread_delete(thread_opt: ?*TxThread) callconv(.c) UINT {
    return _tx_thread_delete(thread_opt);
}

pub export fn _tx_thread_sleep(timer_ticks: ULONG) callconv(.c) UINT {
    const prev = lockAcquire();
    defer lockRestore(prev);
    const self = _tx_thread_identify();
    if (timer_ticks == 0) {
        _ = std.c.nanosleep(&c.timespec{ .sec = 0, .nsec = 1000 }, null);
        return TX_SUCCESS;
    }
    const deadline = s_ticks + @as(u64, @intCast(timer_ticks));
    if (self) |tp| {
        if (tp.ra8_magic == RA8_MAGIC and tp.ra8_tid < max_threads) {
            s_threads[@intCast(tp.ra8_tid)].wait_aborted = false;
        }
    }
    while (s_ticks < deadline) {
        if (self) |tp| {
            if (tp.ra8_magic == RA8_MAGIC and tp.ra8_tid < max_threads and s_threads[@intCast(tp.ra8_tid)].wait_aborted) {
                s_threads[@intCast(tp.ra8_tid)].wait_aborted = false;
                return TX_WAIT_ABORTED;
            }
        }
        lockWait();
    }
    return TX_SUCCESS;
}

pub export fn _tx_thread_relinquish() callconv(.c) void {
    const ts = c.timespec{ .sec = 0, .nsec = 100_000 };
    _ = c.nanosleep(&ts, null);
}

pub export fn _tx_thread_resume(thread_opt: ?*TxThread) callconv(.c) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (tp.ra8_magic != RA8_MAGIC) return TX_THREAD_ERROR;
    tp.tx_thread_state = TX_READY;
    lockNotify();
    return TX_SUCCESS;
}
pub export fn _txe_thread_resume(thread_opt: ?*TxThread) callconv(.c) UINT {
    return _tx_thread_resume(thread_opt);
}

pub export fn _tx_thread_suspend(thread_opt: ?*TxThread) callconv(.c) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (tp.ra8_magic != RA8_MAGIC) return TX_THREAD_ERROR;
    tp.tx_thread_state = TX_SUSPENDED;
    if (_tx_thread_identify() == tp) {
        while (tp.tx_thread_state == TX_SUSPENDED) lockWait();
    }
    return TX_SUCCESS;
}
pub export fn _txe_thread_suspend(thread_opt: ?*TxThread) callconv(.c) UINT {
    return _tx_thread_suspend(thread_opt);
}

pub export fn _tx_thread_terminate(thread_opt: ?*TxThread) callconv(.c) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (tp.ra8_magic != RA8_MAGIC) return TX_THREAD_ERROR;
    tp.tx_thread_state = TX_TERMINATED;
    lockNotify();
    if (_tx_thread_identify() == tp) {
        exitSelfIfTerminated(tp);
    }
    if (tp.ra8_tid < max_threads) {
        const idx: usize = @intCast(tp.ra8_tid);
        while (s_threads[idx].in_use and !s_threads[idx].exited) {
            lockWait();
        }
    }
    return TX_SUCCESS;
}
pub export fn _txe_thread_terminate(thread_opt: ?*TxThread) callconv(.c) UINT {
    return _tx_thread_terminate(thread_opt);
}

pub export fn _tx_thread_reset(thread_opt: ?*TxThread) callconv(.c) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (tp.ra8_magic != RA8_MAGIC) return TX_THREAD_ERROR;
    tp.tx_thread_state = TX_SUSPENDED;
    lockNotify();
    return TX_SUCCESS;
}
pub export fn _txe_thread_reset(thread_opt: ?*TxThread) callconv(.c) UINT {
    return _tx_thread_reset(thread_opt);
}

pub export fn _tx_thread_wait_abort(thread_opt: ?*TxThread) callconv(.c) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (tp.ra8_magic != RA8_MAGIC or tp.ra8_tid >= max_threads) return TX_THREAD_ERROR;
    s_threads[@intCast(tp.ra8_tid)].wait_aborted = true;
    s_threads[@intCast(tp.ra8_tid)].suspend_timeout_armed = false;
    if (tp.tx_thread_suspend_cleanup) |cleanup| {
        tp.tx_thread_suspend_cleanup = null;
        cleanup(tp, tp.ra8_suspend_seq);
    }
    if (tp.tx_thread_state == TX_SUSPENDED) tp.tx_thread_state = TX_READY;
    lockNotify();
    return TX_SUCCESS;
}
pub export fn _txe_thread_wait_abort(thread_opt: ?*TxThread) callconv(.c) UINT {
    return _tx_thread_wait_abort(thread_opt);
}

pub export fn _tx_thread_info_get(
    thread_opt: ?*TxThread,
    name: ?*?[*:0]u8,
    state: ?*UINT,
    run_count: ?*ULONG,
    priority: ?*UINT,
    preemption_threshold: ?*UINT,
    time_slice: ?*ULONG,
    next_thread: ?*?*TxThread,
    next_suspended_thread: ?*?*TxThread,
) callconv(.c) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    if (tp.ra8_magic != RA8_MAGIC) return TX_THREAD_ERROR;
    if (name) |p| p.* = tp.tx_thread_name;
    if (state) |p| p.* = tp.tx_thread_state;
    if (run_count) |p| p.* = tp.tx_thread_run_count;
    if (priority) |p| p.* = tp.tx_thread_priority;
    if (preemption_threshold) |p| p.* = tp.tx_thread_preempt_threshold;
    if (time_slice) |p| p.* = tp.tx_thread_time_slice;
    if (next_thread) |p| p.* = tp.tx_thread_created_next;
    if (next_suspended_thread) |p| p.* = tp.tx_thread_suspended_next;
    return TX_SUCCESS;
}
pub export fn _txe_thread_info_get(
    thread_opt: ?*TxThread,
    name: ?*?[*:0]u8,
    state: ?*UINT,
    run_count: ?*ULONG,
    priority: ?*UINT,
    preemption_threshold: ?*UINT,
    time_slice: ?*ULONG,
    next_thread: ?*?*TxThread,
    next_suspended_thread: ?*?*TxThread,
) callconv(.c) UINT {
    return _tx_thread_info_get(thread_opt, name, state, run_count, priority, preemption_threshold, time_slice, next_thread, next_suspended_thread);
}

pub export fn _tx_thread_priority_change(thread_opt: ?*TxThread, new_priority: UINT, old_priority: ?*UINT) callconv(.c) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    if (old_priority) |p| p.* = tp.tx_thread_priority;
    tp.tx_thread_priority = new_priority;
    return TX_SUCCESS;
}
pub export fn _txe_thread_priority_change(thread_opt: ?*TxThread, new_priority: UINT, old_priority: ?*UINT) callconv(.c) UINT {
    return _tx_thread_priority_change(thread_opt, new_priority, old_priority);
}
pub export fn _tx_thread_preemption_change(thread_opt: ?*TxThread, new_t: UINT, old_t: ?*UINT) callconv(.c) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    if (old_t) |p| p.* = tp.tx_thread_preempt_threshold;
    tp.tx_thread_preempt_threshold = new_t;
    return TX_SUCCESS;
}
pub export fn _txe_thread_preemption_change(thread_opt: ?*TxThread, new_t: UINT, old_t: ?*UINT) callconv(.c) UINT {
    return _tx_thread_preemption_change(thread_opt, new_t, old_t);
}
pub export fn _tx_thread_time_slice_change(thread_opt: ?*TxThread, new_s: ULONG, old_s: ?*ULONG) callconv(.c) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    if (old_s) |p| p.* = tp.tx_thread_time_slice;
    tp.tx_thread_time_slice = new_s;
    return TX_SUCCESS;
}

pub export fn _tx_thread_system_suspend(thread_opt: ?*TxThread) callconv(.c) void {
    const tp = thread_opt orelse return;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (tp.ra8_magic != RA8_MAGIC or tp.ra8_tid >= max_threads) return;
    const idx: usize = @intCast(tp.ra8_tid);
    const ticks = tp.tx_thread_timer.tx_timer_internal_remaining_ticks;
    if (ticks > 0 and ticks < TX_WAIT_FOREVER) {
        s_threads[idx].suspend_timeout_armed = true;
        s_threads[idx].suspend_until = s_ticks + @as(u64, @intCast(ticks));
    } else {
        s_threads[idx].suspend_timeout_armed = false;
    }
    tp.tx_thread_state = TX_SUSPENDED;
    if (_tx_thread_identify() == tp) {
        while (tp.tx_thread_state == TX_SUSPENDED) lockWait();
    }
}

pub export fn _tx_thread_system_resume(thread_opt: ?*TxThread) callconv(.c) void {
    const tp = thread_opt orelse return;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (tp.ra8_magic != RA8_MAGIC or tp.ra8_tid >= max_threads) return;
    s_threads[@intCast(tp.ra8_tid)].suspend_timeout_armed = false;
    tp.tx_thread_state = TX_READY;
    lockNotify();
}

pub export fn _tx_thread_system_preempt_check() callconv(.c) void {}
pub export fn _tx_thread_timeout(_: ULONG) callconv(.c) void {}

comptime {
    _ = @import("posix_sync.zig");
}

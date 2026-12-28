//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary W5A `_tx_*` compatibility bridge for the standalone `tx_types`
//! module (to be deleted in W5C once `build/workspace/ra8_pkgs.zig` wires
//! `fw_rtos` directly into `tx_types`).

/// Temporary `_tx_*` link-time fallback for `tx_types.zig` (delete in W5C).
pub const tx = struct {
    const t = @import("tx_types.zig");

    fn sym(comptime Fn: type, comptime name: []const u8) Fn {
        return @extern(Fn, .{ .name = name });
    }

    pub fn threadCreate(
        thread_ptr: ?*t.TxThread,
        name_ptr: ?[*:0]t.CHAR,
        entry_function: ?*const fn (t.ULONG) callconv(.c) void,
        entry_input: t.ULONG,
        stack_start: ?*anyopaque,
        stack_size: t.ULONG,
        priority: t.UINT,
        preempt_threshold: t.UINT,
        time_slice: t.ULONG,
        auto_start: t.UINT,
    ) t.UINT {
        const Fn = *const fn (?*t.TxThread, ?[*:0]t.CHAR, ?*const fn (t.ULONG) callconv(.c) void, t.ULONG, ?*anyopaque, t.ULONG, t.UINT, t.UINT, t.ULONG, t.UINT) callconv(.c) t.UINT;
        return sym(Fn, "_tx_thread_create")(thread_ptr, name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start);
    }

    pub fn txeThreadCreate(
        thread_ptr: ?*t.TxThread,
        name_ptr: ?[*:0]t.CHAR,
        entry_function: ?*const fn (t.ULONG) callconv(.c) void,
        entry_input: t.ULONG,
        stack_start: ?*anyopaque,
        stack_size: t.ULONG,
        priority: t.UINT,
        preempt_threshold: t.UINT,
        time_slice: t.ULONG,
        auto_start: t.UINT,
        cb_size: t.UINT,
    ) t.UINT {
        const Fn = *const fn (?*t.TxThread, ?[*:0]t.CHAR, ?*const fn (t.ULONG) callconv(.c) void, t.ULONG, ?*anyopaque, t.ULONG, t.UINT, t.UINT, t.ULONG, t.UINT, t.UINT) callconv(.c) t.UINT;
        return sym(Fn, "_txe_thread_create")(thread_ptr, name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start, cb_size);
    }

    pub fn threadTerminate(thread_ptr: ?*t.TxThread) t.UINT {
        return sym(*const fn (?*t.TxThread) callconv(.c) t.UINT, "_tx_thread_terminate")(thread_ptr);
    }

    pub fn threadDelete(thread_ptr: ?*t.TxThread) t.UINT {
        return sym(*const fn (?*t.TxThread) callconv(.c) t.UINT, "_tx_thread_delete")(thread_ptr);
    }

    pub fn threadSleep(timer_ticks: t.ULONG) t.UINT {
        return sym(*const fn (t.ULONG) callconv(.c) t.UINT, "_tx_thread_sleep")(timer_ticks);
    }

    pub fn threadRelinquish() void {
        sym(*const fn () callconv(.c) void, "_tx_thread_relinquish")();
    }

    pub fn threadIdentify() ?*t.TxThread {
        return sym(*const fn () callconv(.c) ?*t.TxThread, "_tx_thread_identify")();
    }

    pub fn mutexCreate(mutex_ptr: ?*t.TxMutex, name_ptr: ?[*:0]t.CHAR, inherit: t.UINT) t.UINT {
        return sym(*const fn (?*t.TxMutex, ?[*:0]t.CHAR, t.UINT) callconv(.c) t.UINT, "_tx_mutex_create")(mutex_ptr, name_ptr, inherit);
    }

    pub fn txeMutexCreate(mutex_ptr: ?*t.TxMutex, name_ptr: ?[*:0]t.CHAR, inherit: t.UINT, cb_size: t.UINT) t.UINT {
        return sym(*const fn (?*t.TxMutex, ?[*:0]t.CHAR, t.UINT, t.UINT) callconv(.c) t.UINT, "_txe_mutex_create")(mutex_ptr, name_ptr, inherit, cb_size);
    }

    pub fn mutexDelete(mutex_ptr: ?*t.TxMutex) t.UINT {
        return sym(*const fn (?*t.TxMutex) callconv(.c) t.UINT, "_tx_mutex_delete")(mutex_ptr);
    }

    pub fn mutexGet(mutex_ptr: ?*t.TxMutex, wait_option: t.ULONG) t.UINT {
        return sym(*const fn (?*t.TxMutex, t.ULONG) callconv(.c) t.UINT, "_tx_mutex_get")(mutex_ptr, wait_option);
    }

    pub fn mutexPut(mutex_ptr: ?*t.TxMutex) t.UINT {
        return sym(*const fn (?*t.TxMutex) callconv(.c) t.UINT, "_tx_mutex_put")(mutex_ptr);
    }

    pub fn semaphoreCreate(sem_ptr: ?*t.TxSemaphore, name_ptr: ?[*:0]t.CHAR, initial_count: t.ULONG) t.UINT {
        return sym(*const fn (?*t.TxSemaphore, ?[*:0]t.CHAR, t.ULONG) callconv(.c) t.UINT, "_tx_semaphore_create")(sem_ptr, name_ptr, initial_count);
    }

    pub fn semaphoreDelete(sem_ptr: ?*t.TxSemaphore) t.UINT {
        return sym(*const fn (?*t.TxSemaphore) callconv(.c) t.UINT, "_tx_semaphore_delete")(sem_ptr);
    }

    pub fn semaphoreGet(sem_ptr: ?*t.TxSemaphore, wait_option: t.ULONG) t.UINT {
        return sym(*const fn (?*t.TxSemaphore, t.ULONG) callconv(.c) t.UINT, "_tx_semaphore_get")(sem_ptr, wait_option);
    }

    pub fn semaphorePut(sem_ptr: ?*t.TxSemaphore) t.UINT {
        return sym(*const fn (?*t.TxSemaphore) callconv(.c) t.UINT, "_tx_semaphore_put")(sem_ptr);
    }

    pub fn semaphoreCeilingPut(sem_ptr: ?*t.TxSemaphore, ceiling: t.ULONG) t.UINT {
        return sym(*const fn (?*t.TxSemaphore, t.ULONG) callconv(.c) t.UINT, "_tx_semaphore_ceiling_put")(sem_ptr, ceiling);
    }

    pub fn queueCreate(q_ptr: ?*t.TxQueue, name_ptr: ?[*:0]t.CHAR, message_size: t.UINT, queue_start: ?*anyopaque, queue_size: t.ULONG) t.UINT {
        return sym(*const fn (?*t.TxQueue, ?[*:0]t.CHAR, t.UINT, ?*anyopaque, t.ULONG) callconv(.c) t.UINT, "_tx_queue_create")(q_ptr, name_ptr, message_size, queue_start, queue_size);
    }

    pub fn queueDelete(q_ptr: ?*t.TxQueue) t.UINT {
        return sym(*const fn (?*t.TxQueue) callconv(.c) t.UINT, "_tx_queue_delete")(q_ptr);
    }

    pub fn queueSend(q_ptr: ?*t.TxQueue, source_ptr: ?*anyopaque, wait_option: t.ULONG) t.UINT {
        return sym(*const fn (?*t.TxQueue, ?*anyopaque, t.ULONG) callconv(.c) t.UINT, "_tx_queue_send")(q_ptr, source_ptr, wait_option);
    }

    pub fn queueReceive(q_ptr: ?*t.TxQueue, dest_ptr: ?*anyopaque, wait_option: t.ULONG) t.UINT {
        return sym(*const fn (?*t.TxQueue, ?*anyopaque, t.ULONG) callconv(.c) t.UINT, "_tx_queue_receive")(q_ptr, dest_ptr, wait_option);
    }

    pub fn queueFlush(q_ptr: ?*t.TxQueue) t.UINT {
        return sym(*const fn (?*t.TxQueue) callconv(.c) t.UINT, "_tx_queue_flush")(q_ptr);
    }

    pub fn timerCreate(
        timer_ptr: ?*t.TxTimer,
        name_ptr: ?[*:0]t.CHAR,
        expiration_function: ?*const fn (t.ULONG) callconv(.c) void,
        expiration_input: t.ULONG,
        initial_ticks: t.ULONG,
        reschedule_ticks: t.ULONG,
        auto_activate: t.UINT,
    ) t.UINT {
        const Fn = *const fn (?*t.TxTimer, ?[*:0]t.CHAR, ?*const fn (t.ULONG) callconv(.c) void, t.ULONG, t.ULONG, t.ULONG, t.UINT) callconv(.c) t.UINT;
        return sym(Fn, "_tx_timer_create")(timer_ptr, name_ptr, expiration_function, expiration_input, initial_ticks, reschedule_ticks, auto_activate);
    }

    pub fn timerDelete(timer_ptr: ?*t.TxTimer) t.UINT {
        return sym(*const fn (?*t.TxTimer) callconv(.c) t.UINT, "_tx_timer_delete")(timer_ptr);
    }

    pub fn timerActivate(timer_ptr: ?*t.TxTimer) t.UINT {
        return sym(*const fn (?*t.TxTimer) callconv(.c) t.UINT, "_tx_timer_activate")(timer_ptr);
    }

    pub fn timerDeactivate(timer_ptr: ?*t.TxTimer) t.UINT {
        return sym(*const fn (?*t.TxTimer) callconv(.c) t.UINT, "_tx_timer_deactivate")(timer_ptr);
    }

    pub fn timerChange(timer_ptr: ?*t.TxTimer, initial_ticks: t.ULONG, reschedule_ticks: t.ULONG) t.UINT {
        return sym(*const fn (?*t.TxTimer, t.ULONG, t.ULONG) callconv(.c) t.UINT, "_tx_timer_change")(timer_ptr, initial_ticks, reschedule_ticks);
    }

    pub fn timeGet() t.ULONG {
        return sym(*const fn () callconv(.c) t.ULONG, "_tx_time_get")();
    }

    pub fn bytePoolCreate(pool: ?*t.TxBytePool, name: ?[*:0]t.CHAR, start: ?*anyopaque, size: t.ULONG) t.UINT {
        return sym(*const fn (?*t.TxBytePool, ?[*:0]t.CHAR, ?*anyopaque, t.ULONG) callconv(.c) t.UINT, "_tx_byte_pool_create")(pool, name, start, size);
    }

    pub fn bytePoolDelete(pool: ?*t.TxBytePool) t.UINT {
        return sym(*const fn (?*t.TxBytePool) callconv(.c) t.UINT, "_tx_byte_pool_delete")(pool);
    }

    pub fn byteAllocate(pool: ?*t.TxBytePool, out: ?*?*anyopaque, size: t.ULONG, wait: t.ULONG) t.UINT {
        return sym(*const fn (?*t.TxBytePool, ?*?*anyopaque, t.ULONG, t.ULONG) callconv(.c) t.UINT, "_tx_byte_allocate")(pool, out, size, wait);
    }

    pub fn byteRelease(mem: ?*anyopaque) t.UINT {
        return sym(*const fn (?*anyopaque) callconv(.c) t.UINT, "_tx_byte_release")(mem);
    }

    pub fn bytePoolInfoGet(
        pool: ?*t.TxBytePool,
        name: ?*?[*:0]t.CHAR,
        avail: ?*t.ULONG,
        frags: ?*t.ULONG,
        first_s: ?*anyopaque,
        susp: ?*t.ULONG,
        next_p: ?*?*t.TxBytePool,
    ) t.UINT {
        const Fn = *const fn (?*t.TxBytePool, ?*?[*:0]t.CHAR, ?*t.ULONG, ?*t.ULONG, ?*anyopaque, ?*t.ULONG, ?*?*t.TxBytePool) callconv(.c) t.UINT;
        return sym(Fn, "_tx_byte_pool_info_get")(pool, name, avail, frags, first_s, susp, next_p);
    }

    pub fn threadInterruptControl(new_posture: t.UINT) t.UINT {
        return sym(*const fn (t.UINT) callconv(.c) t.UINT, "_tx_thread_interrupt_control")(new_posture);
    }

    pub fn initializeKernelEnter() void {
        sym(*const fn () callconv(.c) void, "_tx_initialize_kernel_enter")();
    }

    pub fn semaphoreInfoGet(
        semaphore_ptr: ?*t.TxSemaphore,
        name: ?*?[*:0]t.CHAR,
        current_value: ?*t.ULONG,
        first_suspended: ?*?*t.TxThread,
        suspended_count: ?*t.ULONG,
        next_semaphore: ?*?*t.TxSemaphore,
    ) t.UINT {
        const Fn = *const fn (?*t.TxSemaphore, ?*?[*:0]t.CHAR, ?*t.ULONG, ?*?*t.TxThread, ?*t.ULONG, ?*?*t.TxSemaphore) callconv(.c) t.UINT;
        return sym(Fn, "_tx_semaphore_info_get")(semaphore_ptr, name, current_value, first_suspended, suspended_count, next_semaphore);
    }

    pub fn queueInfoGet(
        queue_ptr: ?*t.TxQueue,
        name: ?*?[*:0]t.CHAR,
        enqueued: ?*t.ULONG,
        available_storage: ?*t.ULONG,
        first_suspended: ?*?*t.TxThread,
        suspended_count: ?*t.ULONG,
        next_queue: ?*?*t.TxQueue,
    ) t.UINT {
        const Fn = *const fn (?*t.TxQueue, ?*?[*:0]t.CHAR, ?*t.ULONG, ?*t.ULONG, ?*?*t.TxThread, ?*t.ULONG, ?*?*t.TxQueue) callconv(.c) t.UINT;
        return sym(Fn, "_tx_queue_info_get")(queue_ptr, name, enqueued, available_storage, first_suspended, suspended_count, next_queue);
    }

    pub fn timerInfoGet(
        timer_ptr: ?*t.TxTimer,
        name: ?*?[*:0]t.CHAR,
        active: ?*t.UINT,
        remaining_ticks: ?*t.ULONG,
        reschedule_ticks: ?*t.ULONG,
        next_timer: ?*?*t.TxTimer,
    ) t.UINT {
        const Fn = *const fn (?*t.TxTimer, ?*?[*:0]t.CHAR, ?*t.UINT, ?*t.ULONG, ?*t.ULONG, ?*?*t.TxTimer) callconv(.c) t.UINT;
        return sym(Fn, "_tx_timer_info_get")(timer_ptr, name, active, remaining_ticks, reschedule_ticks, next_timer);
    }
};

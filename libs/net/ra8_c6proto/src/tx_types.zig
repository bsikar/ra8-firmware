//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Single canonical `fw_rtos` (`_tx_*` ThreadX ABI) type, constant, and pure-Zig
//! dependency-injection seam shared across `ra8_c6proto`, `ra8_ble_host`, and
//! `ra8_tcpip`.

const builtin = @import("builtin");
const tx_opts = @import("tx_types_options");

const compat = struct {
    const t = @This();
    const use_rtos = tx_opts.rtos_backend == 1;
    const use_posix = tx_opts.rtos_backend == 2;

    fn rt() type {
        return if (use_rtos) @import("rtos_runtime") else @import("posix_runtime");
    }

    pub fn threadCreate(
        thread_ptr: ?*TxThread,
        name_ptr: ?[*:0]CHAR,
        entry_function: ?*const fn (ULONG) callconv(.c) void,
        entry_input: ULONG,
        stack_start: ?*anyopaque,
        stack_size: ULONG,
        priority: UINT,
        preempt_threshold: UINT,
        time_slice: ULONG,
        auto_start: UINT,
    ) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt()._tx_thread_create(@ptrCast(@alignCast(thread_ptr)), name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start);
    }
    pub fn txeThreadCreate(
        thread_ptr: ?*TxThread,
        name_ptr: ?[*:0]CHAR,
        entry_function: ?*const fn (ULONG) callconv(.c) void,
        entry_input: ULONG,
        stack_start: ?*anyopaque,
        stack_size: ULONG,
        priority: UINT,
        preempt_threshold: UINT,
        time_slice: ULONG,
        auto_start: UINT,
        cb_size: UINT,
    ) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt()._txe_thread_create(@ptrCast(@alignCast(thread_ptr)), name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start, cb_size);
    }
    pub fn threadTerminate(thread_ptr: ?*TxThread) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt()._tx_thread_terminate(@ptrCast(@alignCast(thread_ptr)));
    }
    pub fn threadDelete(thread_ptr: ?*TxThread) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt()._tx_thread_delete(@ptrCast(@alignCast(thread_ptr)));
    }
    pub fn threadSleep(timer_ticks: ULONG) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt()._tx_thread_sleep(timer_ticks);
    }
    pub fn threadRelinquish() void {
        if (comptime !use_rtos and !use_posix) return;
        rt()._tx_thread_relinquish();
    }
    pub fn threadIdentify() ?*TxThread {
        if (comptime !use_rtos and !use_posix) return null;
        return @ptrCast(@alignCast(rt()._tx_thread_identify()));
    }
    pub fn mutexCreate(mutex_ptr: ?*TxMutex, name_ptr: ?[*:0]CHAR, inherit: UINT) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_mutex_create(@ptrCast(@alignCast(mutex_ptr)), name_ptr, inherit);
    }
    pub fn txeMutexCreate(mutex_ptr: ?*TxMutex, name_ptr: ?[*:0]CHAR, inherit: UINT, cb_size: UINT) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._txe_mutex_create(@ptrCast(@alignCast(mutex_ptr)), name_ptr, inherit, cb_size);
    }
    pub fn mutexDelete(mutex_ptr: ?*TxMutex) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_mutex_delete(@ptrCast(@alignCast(mutex_ptr)));
    }
    pub fn mutexGet(mutex_ptr: ?*TxMutex, wait_option: ULONG) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_mutex_get(@ptrCast(@alignCast(mutex_ptr)), wait_option);
    }
    pub fn mutexPut(mutex_ptr: ?*TxMutex) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_mutex_put(@ptrCast(@alignCast(mutex_ptr)));
    }
    pub fn semaphoreCreate(sem_ptr: ?*TxSemaphore, name_ptr: ?[*:0]CHAR, initial_count: ULONG) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_semaphore_create(@ptrCast(@alignCast(sem_ptr)), name_ptr, initial_count);
    }
    pub fn semaphoreDelete(sem_ptr: ?*TxSemaphore) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_semaphore_delete(@ptrCast(@alignCast(sem_ptr)));
    }
    pub fn semaphoreGet(sem_ptr: ?*TxSemaphore, wait_option: ULONG) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_semaphore_get(@ptrCast(@alignCast(sem_ptr)), wait_option);
    }
    pub fn semaphorePut(sem_ptr: ?*TxSemaphore) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_semaphore_put(@ptrCast(@alignCast(sem_ptr)));
    }
    pub fn semaphoreCeilingPut(sem_ptr: ?*TxSemaphore, ceiling: ULONG) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_semaphore_ceiling_put(@ptrCast(@alignCast(sem_ptr)), ceiling);
    }
    pub fn queueCreate(q_ptr: ?*TxQueue, name_ptr: ?[*:0]CHAR, message_size: UINT, queue_start: ?*anyopaque, queue_size: ULONG) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_queue_create(@ptrCast(@alignCast(q_ptr)), name_ptr, message_size, queue_start, queue_size);
    }
    pub fn queueDelete(q_ptr: ?*TxQueue) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_queue_delete(@ptrCast(@alignCast(q_ptr)));
    }
    pub fn queueSend(q_ptr: ?*TxQueue, source_ptr: ?*anyopaque, wait_option: ULONG) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_queue_send(@ptrCast(@alignCast(q_ptr)), source_ptr, wait_option);
    }
    pub fn queueReceive(q_ptr: ?*TxQueue, dest_ptr: ?*anyopaque, wait_option: ULONG) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_queue_receive(@ptrCast(@alignCast(q_ptr)), dest_ptr, wait_option);
    }
    pub fn queueFlush(q_ptr: ?*TxQueue) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_queue_flush(@ptrCast(@alignCast(q_ptr)));
    }
    pub fn timerCreate(
        timer_ptr: ?*TxTimer,
        name_ptr: ?[*:0]CHAR,
        expiration_function: ?*const fn (ULONG) callconv(.c) void,
        expiration_input: ULONG,
        initial_ticks: ULONG,
        reschedule_ticks: ULONG,
        auto_activate: UINT,
    ) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_timer_create(@ptrCast(@alignCast(timer_ptr)), name_ptr, expiration_function, expiration_input, initial_ticks, reschedule_ticks, auto_activate);
    }
    pub fn timerDelete(timer_ptr: ?*TxTimer) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_timer_delete(@ptrCast(@alignCast(timer_ptr)));
    }
    pub fn timerActivate(timer_ptr: ?*TxTimer) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_timer_activate(@ptrCast(@alignCast(timer_ptr)));
    }
    pub fn timerDeactivate(timer_ptr: ?*TxTimer) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_timer_deactivate(@ptrCast(@alignCast(timer_ptr)));
    }
    pub fn timerChange(timer_ptr: ?*TxTimer, initial_ticks: ULONG, reschedule_ticks: ULONG) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_timer_change(@ptrCast(@alignCast(timer_ptr)), initial_ticks, reschedule_ticks);
    }
    pub fn timeGet() ULONG {
        if (comptime !use_rtos and !use_posix) return 0;
        return rt()._tx_time_get();
    }
    pub fn bytePoolCreate(pool: ?*TxBytePool, name: ?[*:0]CHAR, start: ?*anyopaque, size: ULONG) UINT {
        if (comptime use_rtos) return @import("rtos_runtime").pool._tx_byte_pool_create(@ptrCast(@alignCast(pool)), name, start, size);
        if (comptime use_posix) return @import("posix_runtime").sync._tx_byte_pool_create(@ptrCast(@alignCast(pool)), name, start, size);
        return TX_SUCCESS;
    }
    pub fn bytePoolDelete(pool: ?*TxBytePool) UINT {
        if (comptime use_rtos) return @import("rtos_runtime").pool._tx_byte_pool_delete(@ptrCast(@alignCast(pool)));
        if (comptime use_posix) return @import("posix_runtime").sync._tx_byte_pool_delete(@ptrCast(@alignCast(pool)));
        return TX_SUCCESS;
    }
    pub fn byteAllocate(pool: ?*TxBytePool, out: ?*?*anyopaque, size: ULONG, wait: ULONG) UINT {
        if (comptime use_rtos) return @import("rtos_runtime").pool._tx_byte_allocate(@ptrCast(@alignCast(pool)), out, size, wait);
        if (comptime use_posix) return @import("posix_runtime").sync._tx_byte_allocate(@ptrCast(@alignCast(pool)), out, size, wait);
        return TX_NO_MEMORY;
    }
    pub fn byteRelease(mem: ?*anyopaque) UINT {
        if (comptime use_rtos) return @import("rtos_runtime").pool._tx_byte_release(mem);
        if (comptime use_posix) return @import("posix_runtime").sync._tx_byte_release(mem);
        return TX_SUCCESS;
    }
    pub fn bytePoolInfoGet(pool: ?*TxBytePool, name: ?*?[*:0]CHAR, avail: ?*ULONG, frags: ?*ULONG, first_s: ?*anyopaque, susp: ?*ULONG, next_p: ?*?*TxBytePool) UINT {
        if (comptime use_rtos) return @import("rtos_runtime").pool._tx_byte_pool_info_get(@ptrCast(@alignCast(pool)), name, avail, frags, @ptrCast(@alignCast(first_s)), susp, @ptrCast(@alignCast(next_p)));
        if (comptime use_posix) return @import("posix_runtime").sync._tx_byte_pool_info_get(@ptrCast(@alignCast(pool)), name, avail, frags, @ptrCast(@alignCast(first_s)), susp, @ptrCast(@alignCast(next_p)));
        return TX_SUCCESS;
    }
    pub fn threadInterruptControl(new_posture: UINT) UINT {
        if (comptime !use_rtos and !use_posix) return 0;
        return rt()._tx_thread_interrupt_control(new_posture);
    }
    pub fn initializeKernelEnter() void {
        if (comptime !use_rtos and !use_posix) return;
        rt()._tx_initialize_kernel_enter();
    }
    pub fn semaphoreInfoGet(semaphore_ptr: ?*TxSemaphore, name: ?*?[*:0]CHAR, current_value: ?*ULONG, first_suspended: ?*?*TxThread, suspended_count: ?*ULONG, next_semaphore: ?*?*TxSemaphore) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_semaphore_info_get(@ptrCast(@alignCast(semaphore_ptr)), name, current_value, @ptrCast(@alignCast(first_suspended)), suspended_count, @ptrCast(@alignCast(next_semaphore)));
    }
    pub fn queueInfoGet(queue_ptr: ?*TxQueue, name: ?*?[*:0]CHAR, enqueued: ?*ULONG, available_storage: ?*ULONG, first_suspended: ?*?*TxThread, suspended_count: ?*ULONG, next_queue: ?*?*TxQueue) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_queue_info_get(@ptrCast(@alignCast(queue_ptr)), name, enqueued, available_storage, @ptrCast(@alignCast(first_suspended)), suspended_count, @ptrCast(@alignCast(next_queue)));
    }
    pub fn timerInfoGet(timer_ptr: ?*TxTimer, name: ?*?[*:0]CHAR, active: ?*UINT, remaining_ticks: ?*ULONG, reschedule_ticks: ?*ULONG, next_timer: ?*?*TxTimer) UINT {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_timer_info_get(@ptrCast(@alignCast(timer_ptr)), name, active, remaining_ticks, reschedule_ticks, @ptrCast(@alignCast(next_timer)));
    }
};

pub const ULONG = usize;
pub const UINT = u32;
pub const CHAR = u8;
pub const UCHAR = u8;

pub const TX_SUCCESS: UINT = 0x00;
pub const TX_POOL_ERROR: UINT = 0x02;
pub const TX_PTR_ERROR: UINT = 0x03;
pub const TX_SIZE_ERROR: UINT = 0x05;
pub const TX_QUEUE_ERROR: UINT = 0x09;
pub const TX_QUEUE_EMPTY: UINT = 0x0A;
pub const TX_QUEUE_FULL: UINT = 0x0B;
pub const TX_SEMAPHORE_ERROR: UINT = 0x0C;
pub const TX_NO_INSTANCE: UINT = 0x0D;
pub const TX_THREAD_ERROR: UINT = 0x0E;
pub const TX_NO_MEMORY: UINT = 0x10;
pub const TX_TIMER_ERROR: UINT = 0x15;
pub const TX_TICK_ERROR: UINT = 0x16;
pub const TX_MUTEX_ERROR: UINT = 0x1C;
pub const TX_NOT_AVAILABLE: UINT = 0x1D;
pub const TX_NOT_OWNED: UINT = 0x1E;

pub const TX_NO_WAIT: ULONG = 0;
pub const TX_WAIT_FOREVER: ULONG = 0xFFFFFFFF;
pub const TX_1_ULONG: UINT = 1;
pub const TX_16_ULONG: UINT = 16;
pub const TX_NO_ACTIVATE: UINT = 0;
pub const TX_AUTO_START: UINT = 1;
pub const TX_AUTO_ACTIVATE: UINT = 1;
pub const TX_INHERIT: UINT = 1;
pub const TX_INT_DISABLE: UINT = 1;
pub const TX_NO_TIME_SLICE: ULONG = 0;
pub const TX_MINIMUM_STACK: u32 = 512;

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
    tx_timer_name: ?[*:0]CHAR = null,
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
    tx_thread_name: ?[*:0]CHAR = null,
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
    tx_semaphore_name: ?[*:0]CHAR = null,
    tx_semaphore_count: ULONG = 0,
    tx_semaphore_suspension_list: ?*TxThread = null,
    tx_semaphore_suspended_count: UINT = 0,
    ra8_slot: ULONG = 0,
    ra8_magic: ULONG = 0,
    ra8_reserved: [4]ULONG = @splat(0),
};

pub const TxMutex = extern struct {
    tx_mutex_id: ULONG = 0,
    tx_mutex_name: ?[*:0]CHAR = null,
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
    ra8_magic: ULONG = 0,
    ra8_reserved: [2]ULONG = @splat(0),
};

pub const TxQueue = extern struct {
    tx_queue_id: ULONG = 0,
    tx_queue_name: ?[*:0]CHAR = null,
    tx_queue_message_size: UINT = 0,
    tx_queue_capacity: ULONG = 0,
    tx_queue_enqueued: ULONG = 0,
    tx_queue_available_storage: ULONG = 0,
    tx_queue_start: ?*ULONG = null,
    tx_queue_end: ?*ULONG = null,
    tx_queue_read: ?*ULONG = null,
    tx_queue_write: ?*ULONG = null,
    tx_queue_suspension_list: ?*TxThread = null,
    tx_queue_suspended_count: UINT = 0,
    tx_queue_created_next: ?*TxQueue = null,
    tx_queue_created_previous: ?*TxQueue = null,
    ra8_slot: ULONG = 0,
    ra8_magic: ULONG = 0,
    ra8_reserved: [2]ULONG = @splat(0),
};

pub const TxBytePool = extern struct {
    tx_byte_pool_id: ULONG = 0,
    tx_byte_pool_name: ?[*:0]CHAR = null,
    tx_byte_pool_available: ULONG = 0,
    tx_byte_pool_fragments: UINT = 0,
    tx_byte_pool_list: ?*UCHAR = null,
    tx_byte_pool_search: ?*UCHAR = null,
    tx_byte_pool_start: ?*UCHAR = null,
    tx_byte_pool_size: ULONG = 0,
    tx_byte_pool_owner: ?*TxThread = null,
    tx_byte_pool_suspension_list: ?*TxThread = null,
    tx_byte_pool_suspended_count: UINT = 0,
    tx_byte_pool_created_next: ?*TxBytePool = null,
    tx_byte_pool_created_previous: ?*TxBytePool = null,
    ra8_slot: ULONG = 0,
    ra8_magic: ULONG = 0,
    ra8_reserved: [2]ULONG = @splat(0),
};

/// Pure-Zig dependency-injection vtable replacing link-time `_tx_*` symbols.
/// Host unit tests inject mock backends via `setOps`; non-test targets fall
/// back to `compat_exports.tx` until `ra8_pkgs.zig` wires `fw_rtos` directly.
pub const Ops = struct {
    thread_create: ?*const fn (
        ?*TxThread,
        ?[*:0]CHAR,
        ?*const fn (ULONG) callconv(.c) void,
        ULONG,
        ?*anyopaque,
        ULONG,
        UINT,
        UINT,
        ULONG,
        UINT,
    ) UINT = null,
    txe_thread_create: ?*const fn (
        ?*TxThread,
        ?[*:0]CHAR,
        ?*const fn (ULONG) callconv(.c) void,
        ULONG,
        ?*anyopaque,
        ULONG,
        UINT,
        UINT,
        ULONG,
        UINT,
        UINT,
    ) UINT = null,
    thread_terminate: ?*const fn (?*TxThread) UINT = null,
    thread_delete: ?*const fn (?*TxThread) UINT = null,
    thread_sleep: ?*const fn (ULONG) UINT = null,
    thread_relinquish: ?*const fn () void = null,
    thread_identify: ?*const fn () ?*TxThread = null,
    mutex_create: ?*const fn (?*TxMutex, ?[*:0]CHAR, UINT) UINT = null,
    txe_mutex_create: ?*const fn (?*TxMutex, ?[*:0]CHAR, UINT, UINT) UINT = null,
    mutex_delete: ?*const fn (?*TxMutex) UINT = null,
    mutex_get: ?*const fn (?*TxMutex, ULONG) UINT = null,
    mutex_put: ?*const fn (?*TxMutex) UINT = null,
    semaphore_create: ?*const fn (?*TxSemaphore, ?[*:0]CHAR, ULONG) UINT = null,
    semaphore_delete: ?*const fn (?*TxSemaphore) UINT = null,
    semaphore_get: ?*const fn (?*TxSemaphore, ULONG) UINT = null,
    semaphore_put: ?*const fn (?*TxSemaphore) UINT = null,
    semaphore_ceiling_put: ?*const fn (?*TxSemaphore, ULONG) UINT = null,
    queue_create: ?*const fn (?*TxQueue, ?[*:0]CHAR, UINT, ?*anyopaque, ULONG) UINT = null,
    queue_delete: ?*const fn (?*TxQueue) UINT = null,
    queue_send: ?*const fn (?*TxQueue, ?*anyopaque, ULONG) UINT = null,
    queue_receive: ?*const fn (?*TxQueue, ?*anyopaque, ULONG) UINT = null,
    queue_flush: ?*const fn (?*TxQueue) UINT = null,
    timer_create: ?*const fn (
        ?*TxTimer,
        ?[*:0]CHAR,
        ?*const fn (ULONG) callconv(.c) void,
        ULONG,
        ULONG,
        ULONG,
        UINT,
    ) UINT = null,
    timer_delete: ?*const fn (?*TxTimer) UINT = null,
    timer_activate: ?*const fn (?*TxTimer) UINT = null,
    timer_deactivate: ?*const fn (?*TxTimer) UINT = null,
    timer_change: ?*const fn (?*TxTimer, ULONG, ULONG) UINT = null,
    time_get: ?*const fn () ULONG = null,
    byte_pool_create: ?*const fn (?*TxBytePool, ?[*:0]CHAR, ?*anyopaque, ULONG) UINT = null,
    byte_pool_delete: ?*const fn (?*TxBytePool) UINT = null,
    byte_allocate: ?*const fn (?*TxBytePool, ?*?*anyopaque, ULONG, ULONG) UINT = null,
    byte_release: ?*const fn (?*anyopaque) UINT = null,
    byte_pool_info_get: ?*const fn (
        ?*TxBytePool,
        ?*?[*:0]CHAR,
        ?*ULONG,
        ?*ULONG,
        ?*anyopaque,
        ?*ULONG,
        ?*?*TxBytePool,
    ) UINT = null,
    thread_interrupt_control: ?*const fn (UINT) UINT = null,
    initialize_kernel_enter: ?*const fn () void = null,
    semaphore_info_get: ?*const fn (
        ?*TxSemaphore,
        ?*?[*:0]CHAR,
        ?*ULONG,
        ?*?*TxThread,
        ?*ULONG,
        ?*?*TxSemaphore,
    ) UINT = null,
    queue_info_get: ?*const fn (
        ?*TxQueue,
        ?*?[*:0]CHAR,
        ?*ULONG,
        ?*ULONG,
        ?*?*TxThread,
        ?*ULONG,
        ?*?*TxQueue,
    ) UINT = null,
    timer_info_get: ?*const fn (
        ?*TxTimer,
        ?*?[*:0]CHAR,
        ?*UINT,
        ?*ULONG,
        ?*ULONG,
        ?*?*TxTimer,
    ) UINT = null,
};

var active_ops: Ops = .{};

pub fn setOps(next: Ops) void {
    active_ops = next;
}

pub fn getOps() Ops {
    return active_ops;
}

pub fn resetOps() void {
    active_ops = .{};
}

pub fn _tx_thread_create(
    thread_ptr: ?*TxThread,
    name_ptr: ?[*:0]CHAR,
    entry_function: ?*const fn (ULONG) callconv(.c) void,
    entry_input: ULONG,
    stack_start: ?*anyopaque,
    stack_size: ULONG,
    priority: UINT,
    preempt_threshold: UINT,
    time_slice: ULONG,
    auto_start: UINT,
) UINT {
    if (active_ops.thread_create) |f| {
        return f(thread_ptr, name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start);
    }
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.threadCreate(thread_ptr, name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start);
}

pub fn _txe_thread_create(
    thread_ptr: ?*TxThread,
    name_ptr: ?[*:0]CHAR,
    entry_function: ?*const fn (ULONG) callconv(.c) void,
    entry_input: ULONG,
    stack_start: ?*anyopaque,
    stack_size: ULONG,
    priority: UINT,
    preempt_threshold: UINT,
    time_slice: ULONG,
    auto_start: UINT,
    cb_size: UINT,
) UINT {
    if (active_ops.txe_thread_create) |f| {
        return f(thread_ptr, name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start, cb_size);
    }
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.txeThreadCreate(thread_ptr, name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start, cb_size);
}

pub fn _tx_thread_terminate(thread_ptr: ?*TxThread) UINT {
    if (active_ops.thread_terminate) |f| return f(thread_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.threadTerminate(thread_ptr);
}

pub fn _tx_thread_delete(thread_ptr: ?*TxThread) UINT {
    if (active_ops.thread_delete) |f| return f(thread_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.threadDelete(thread_ptr);
}

pub fn _tx_thread_sleep(timer_ticks: ULONG) UINT {
    if (active_ops.thread_sleep) |f| return f(timer_ticks);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.threadSleep(timer_ticks);
}

pub fn _tx_thread_relinquish() void {
    if (active_ops.thread_relinquish) |f| {
        f();
        return;
    }
    if (comptime builtin.is_test) return;
    compat.threadRelinquish();
}

pub fn _tx_thread_identify() ?*TxThread {
    if (active_ops.thread_identify) |f| return f();
    if (comptime builtin.is_test) return null;
    return compat.threadIdentify();
}

pub fn _tx_mutex_create(mutex_ptr: ?*TxMutex, name_ptr: ?[*:0]CHAR, inherit: UINT) UINT {
    if (active_ops.mutex_create) |f| return f(mutex_ptr, name_ptr, inherit);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.mutexCreate(mutex_ptr, name_ptr, inherit);
}

pub fn _txe_mutex_create(mutex_ptr: ?*TxMutex, name_ptr: ?[*:0]CHAR, inherit: UINT, cb_size: UINT) UINT {
    if (active_ops.txe_mutex_create) |f| return f(mutex_ptr, name_ptr, inherit, cb_size);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.txeMutexCreate(mutex_ptr, name_ptr, inherit, cb_size);
}

pub fn _tx_mutex_delete(mutex_ptr: ?*TxMutex) UINT {
    if (active_ops.mutex_delete) |f| return f(mutex_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.mutexDelete(mutex_ptr);
}

pub fn _tx_mutex_get(mutex_ptr: ?*TxMutex, wait_option: ULONG) UINT {
    if (active_ops.mutex_get) |f| return f(mutex_ptr, wait_option);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.mutexGet(mutex_ptr, wait_option);
}

pub fn _tx_mutex_put(mutex_ptr: ?*TxMutex) UINT {
    if (active_ops.mutex_put) |f| return f(mutex_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.mutexPut(mutex_ptr);
}

pub fn _tx_semaphore_create(sem_ptr: ?*TxSemaphore, name_ptr: ?[*:0]CHAR, initial_count: ULONG) UINT {
    if (active_ops.semaphore_create) |f| return f(sem_ptr, name_ptr, initial_count);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.semaphoreCreate(sem_ptr, name_ptr, initial_count);
}

pub fn _tx_semaphore_delete(sem_ptr: ?*TxSemaphore) UINT {
    if (active_ops.semaphore_delete) |f| return f(sem_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.semaphoreDelete(sem_ptr);
}

pub fn _tx_semaphore_get(sem_ptr: ?*TxSemaphore, wait_option: ULONG) UINT {
    if (active_ops.semaphore_get) |f| return f(sem_ptr, wait_option);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.semaphoreGet(sem_ptr, wait_option);
}

pub fn _tx_semaphore_put(sem_ptr: ?*TxSemaphore) UINT {
    if (active_ops.semaphore_put) |f| return f(sem_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.semaphorePut(sem_ptr);
}

pub fn _tx_semaphore_ceiling_put(sem_ptr: ?*TxSemaphore, ceiling: ULONG) UINT {
    if (active_ops.semaphore_ceiling_put) |f| return f(sem_ptr, ceiling);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.semaphoreCeilingPut(sem_ptr, ceiling);
}

pub fn _tx_queue_create(
    q_ptr: ?*TxQueue,
    name_ptr: ?[*:0]CHAR,
    message_size: UINT,
    queue_start: ?*anyopaque,
    queue_size: ULONG,
) UINT {
    if (active_ops.queue_create) |f| return f(q_ptr, name_ptr, message_size, queue_start, queue_size);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.queueCreate(q_ptr, name_ptr, message_size, queue_start, queue_size);
}

pub fn _tx_queue_delete(q_ptr: ?*TxQueue) UINT {
    if (active_ops.queue_delete) |f| return f(q_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.queueDelete(q_ptr);
}

pub fn _tx_queue_send(q_ptr: ?*TxQueue, source_ptr: ?*anyopaque, wait_option: ULONG) UINT {
    if (active_ops.queue_send) |f| return f(q_ptr, source_ptr, wait_option);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.queueSend(q_ptr, source_ptr, wait_option);
}

pub fn _tx_queue_receive(q_ptr: ?*TxQueue, dest_ptr: ?*anyopaque, wait_option: ULONG) UINT {
    if (active_ops.queue_receive) |f| return f(q_ptr, dest_ptr, wait_option);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.queueReceive(q_ptr, dest_ptr, wait_option);
}

pub fn _tx_queue_flush(q_ptr: ?*TxQueue) UINT {
    if (active_ops.queue_flush) |f| return f(q_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.queueFlush(q_ptr);
}

pub fn _tx_timer_create(
    timer_ptr: ?*TxTimer,
    name_ptr: ?[*:0]CHAR,
    expiration_function: ?*const fn (ULONG) callconv(.c) void,
    expiration_input: ULONG,
    initial_ticks: ULONG,
    reschedule_ticks: ULONG,
    auto_activate: UINT,
) UINT {
    if (active_ops.timer_create) |f| {
        return f(timer_ptr, name_ptr, expiration_function, expiration_input, initial_ticks, reschedule_ticks, auto_activate);
    }
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.timerCreate(timer_ptr, name_ptr, expiration_function, expiration_input, initial_ticks, reschedule_ticks, auto_activate);
}

pub fn _tx_timer_delete(timer_ptr: ?*TxTimer) UINT {
    if (active_ops.timer_delete) |f| return f(timer_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.timerDelete(timer_ptr);
}

pub fn _tx_timer_activate(timer_ptr: ?*TxTimer) UINT {
    if (active_ops.timer_activate) |f| return f(timer_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.timerActivate(timer_ptr);
}

pub fn _tx_timer_deactivate(timer_ptr: ?*TxTimer) UINT {
    if (active_ops.timer_deactivate) |f| return f(timer_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.timerDeactivate(timer_ptr);
}

pub fn _tx_timer_change(timer_ptr: ?*TxTimer, initial_ticks: ULONG, reschedule_ticks: ULONG) UINT {
    if (active_ops.timer_change) |f| return f(timer_ptr, initial_ticks, reschedule_ticks);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.timerChange(timer_ptr, initial_ticks, reschedule_ticks);
}

pub fn _tx_time_get() ULONG {
    if (active_ops.time_get) |f| return f();
    if (comptime builtin.is_test) return 0;
    return compat.timeGet();
}

pub fn _tx_byte_pool_create(pool: ?*TxBytePool, name: ?[*:0]CHAR, start: ?*anyopaque, size: ULONG) UINT {
    if (active_ops.byte_pool_create) |f| return f(pool, name, start, size);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.bytePoolCreate(pool, name, start, size);
}

pub fn _tx_byte_pool_delete(pool: ?*TxBytePool) UINT {
    if (active_ops.byte_pool_delete) |f| return f(pool);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.bytePoolDelete(pool);
}

pub fn _tx_byte_allocate(pool: ?*TxBytePool, out: ?*?*anyopaque, size: ULONG, wait: ULONG) UINT {
    if (active_ops.byte_allocate) |f| return f(pool, out, size, wait);
    if (comptime builtin.is_test) return TX_NO_MEMORY;
    return compat.byteAllocate(pool, out, size, wait);
}

pub fn _tx_byte_release(mem: ?*anyopaque) UINT {
    if (active_ops.byte_release) |f| return f(mem);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.byteRelease(mem);
}

pub fn _tx_byte_pool_info_get(
    pool: ?*TxBytePool,
    name: ?*?[*:0]CHAR,
    avail: ?*ULONG,
    frags: ?*ULONG,
    first_s: ?*anyopaque,
    susp: ?*ULONG,
    next_p: ?*?*TxBytePool,
) UINT {
    if (active_ops.byte_pool_info_get) |f| return f(pool, name, avail, frags, first_s, susp, next_p);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.bytePoolInfoGet(pool, name, avail, frags, first_s, susp, next_p);
}

pub fn _tx_thread_interrupt_control(new_posture: UINT) UINT {
    if (active_ops.thread_interrupt_control) |f| return f(new_posture);
    if (comptime builtin.is_test) return 0;
    return compat.threadInterruptControl(new_posture);
}

pub fn setAppDefine(cb: ?*const fn (?*anyopaque) void) void {
    if (comptime compat.use_rtos or compat.use_posix) {
        compat.rt().setAppDefine(cb);
    }
}

pub fn _tx_initialize_kernel_enter() void {
    if (active_ops.initialize_kernel_enter) |f| {
        f();
        return;
    }
    if (comptime builtin.is_test) return;
    compat.initializeKernelEnter();
}

pub fn _tx_semaphore_info_get(
    semaphore_ptr: ?*TxSemaphore,
    name: ?*?[*:0]CHAR,
    current_value: ?*ULONG,
    first_suspended: ?*?*TxThread,
    suspended_count: ?*ULONG,
    next_semaphore: ?*?*TxSemaphore,
) UINT {
    if (active_ops.semaphore_info_get) |f| {
        return f(semaphore_ptr, name, current_value, first_suspended, suspended_count, next_semaphore);
    }
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.semaphoreInfoGet(semaphore_ptr, name, current_value, first_suspended, suspended_count, next_semaphore);
}

pub fn _tx_queue_info_get(
    queue_ptr: ?*TxQueue,
    name: ?*?[*:0]CHAR,
    enqueued: ?*ULONG,
    available_storage: ?*ULONG,
    first_suspended: ?*?*TxThread,
    suspended_count: ?*ULONG,
    next_queue: ?*?*TxQueue,
) UINT {
    if (active_ops.queue_info_get) |f| {
        return f(queue_ptr, name, enqueued, available_storage, first_suspended, suspended_count, next_queue);
    }
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.queueInfoGet(queue_ptr, name, enqueued, available_storage, first_suspended, suspended_count, next_queue);
}

pub fn _tx_timer_info_get(
    timer_ptr: ?*TxTimer,
    name: ?*?[*:0]CHAR,
    active: ?*UINT,
    remaining_ticks: ?*ULONG,
    reschedule_ticks: ?*ULONG,
    next_timer: ?*?*TxTimer,
) UINT {
    if (active_ops.timer_info_get) |f| {
        return f(timer_ptr, name, active, remaining_ticks, reschedule_ticks, next_timer);
    }
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.timerInfoGet(timer_ptr, name, active, remaining_ticks, reschedule_ticks, next_timer);
}

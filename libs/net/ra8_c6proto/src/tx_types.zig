//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Single canonical `fw_rtos` (`_tx_*` ThreadX ABI) type, constant, and pure-Zig
//! dependency-injection seam shared across `ra8_c6proto`, `ra8_ble_host`, and
//! `ra8_tcpip`.

const builtin = @import("builtin");
const tx_opts = @import("tx_types_options");

const compat = struct {
    const use_rtos = tx_opts.rtos_backend == 1;
    const use_posix = tx_opts.rtos_backend == 2;

    fn rt() type {
        return if (use_rtos) @import("rtos_runtime") else @import("posix_runtime");
    }

    pub fn threadCreate(
        thread_ptr: ?*TxThread,
        name_ptr: ?[*:0]u8,
        entry_function: ?*const fn (usize) void,
        entry_input: usize,
        stack_start: ?*anyopaque,
        stack_size: usize,
        priority: u32,
        preempt_threshold: u32,
        time_slice: usize,
        auto_start: u32,
    ) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt()._tx_thread_create(@ptrCast(@alignCast(thread_ptr)), name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start);
    }
    pub fn txeThreadCreate(
        thread_ptr: ?*TxThread,
        name_ptr: ?[*:0]u8,
        entry_function: ?*const fn (usize) void,
        entry_input: usize,
        stack_start: ?*anyopaque,
        stack_size: usize,
        priority: u32,
        preempt_threshold: u32,
        time_slice: usize,
        auto_start: u32,
        cb_size: u32,
    ) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt()._txe_thread_create(@ptrCast(@alignCast(thread_ptr)), name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start, cb_size);
    }
    pub fn threadTerminate(thread_ptr: ?*TxThread) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt()._tx_thread_terminate(@ptrCast(@alignCast(thread_ptr)));
    }
    pub fn threadDelete(thread_ptr: ?*TxThread) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt()._tx_thread_delete(@ptrCast(@alignCast(thread_ptr)));
    }
    pub fn threadSleep(timer_ticks: usize) u32 {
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
    pub fn mutexCreate(mutex_ptr: ?*TxMutex, name_ptr: ?[*:0]u8, inherit: u32) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_mutex_create(@ptrCast(@alignCast(mutex_ptr)), name_ptr, inherit);
    }
    pub fn txeMutexCreate(mutex_ptr: ?*TxMutex, name_ptr: ?[*:0]u8, inherit: u32, cb_size: u32) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._txe_mutex_create(@ptrCast(@alignCast(mutex_ptr)), name_ptr, inherit, cb_size);
    }
    pub fn mutexDelete(mutex_ptr: ?*TxMutex) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_mutex_delete(@ptrCast(@alignCast(mutex_ptr)));
    }
    pub fn mutexGet(mutex_ptr: ?*TxMutex, wait_option: usize) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_mutex_get(@ptrCast(@alignCast(mutex_ptr)), wait_option);
    }
    pub fn mutexPut(mutex_ptr: ?*TxMutex) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_mutex_put(@ptrCast(@alignCast(mutex_ptr)));
    }
    pub fn semaphoreCreate(sem_ptr: ?*TxSemaphore, name_ptr: ?[*:0]u8, initial_count: usize) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_semaphore_create(@ptrCast(@alignCast(sem_ptr)), name_ptr, initial_count);
    }
    pub fn semaphoreDelete(sem_ptr: ?*TxSemaphore) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_semaphore_delete(@ptrCast(@alignCast(sem_ptr)));
    }
    pub fn semaphoreGet(sem_ptr: ?*TxSemaphore, wait_option: usize) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_semaphore_get(@ptrCast(@alignCast(sem_ptr)), wait_option);
    }
    pub fn semaphorePut(sem_ptr: ?*TxSemaphore) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_semaphore_put(@ptrCast(@alignCast(sem_ptr)));
    }
    pub fn semaphoreCeilingPut(sem_ptr: ?*TxSemaphore, ceiling: usize) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_semaphore_ceiling_put(@ptrCast(@alignCast(sem_ptr)), ceiling);
    }
    pub fn queueCreate(q_ptr: ?*TxQueue, name_ptr: ?[*:0]u8, message_size: u32, queue_start: ?*anyopaque, queue_size: usize) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_queue_create(@ptrCast(@alignCast(q_ptr)), name_ptr, message_size, queue_start, queue_size);
    }
    pub fn queueDelete(q_ptr: ?*TxQueue) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_queue_delete(@ptrCast(@alignCast(q_ptr)));
    }
    pub fn queueSend(q_ptr: ?*TxQueue, source_ptr: ?*anyopaque, wait_option: usize) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_queue_send(@ptrCast(@alignCast(q_ptr)), source_ptr, wait_option);
    }
    pub fn queueReceive(q_ptr: ?*TxQueue, dest_ptr: ?*anyopaque, wait_option: usize) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_queue_receive(@ptrCast(@alignCast(q_ptr)), dest_ptr, wait_option);
    }
    pub fn queueFlush(q_ptr: ?*TxQueue) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_queue_flush(@ptrCast(@alignCast(q_ptr)));
    }
    pub fn timerCreate(
        timer_ptr: ?*TxTimer,
        name_ptr: ?[*:0]u8,
        expiration_function: ?*const fn (usize) void,
        expiration_input: usize,
        initial_ticks: usize,
        reschedule_ticks: usize,
        auto_activate: u32,
    ) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_timer_create(@ptrCast(@alignCast(timer_ptr)), name_ptr, expiration_function, expiration_input, initial_ticks, reschedule_ticks, auto_activate);
    }
    pub fn timerDelete(timer_ptr: ?*TxTimer) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_timer_delete(@ptrCast(@alignCast(timer_ptr)));
    }
    pub fn timerActivate(timer_ptr: ?*TxTimer) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_timer_activate(@ptrCast(@alignCast(timer_ptr)));
    }
    pub fn timerDeactivate(timer_ptr: ?*TxTimer) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_timer_deactivate(@ptrCast(@alignCast(timer_ptr)));
    }
    pub fn timerChange(timer_ptr: ?*TxTimer, initial_ticks: usize, reschedule_ticks: usize) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_timer_change(@ptrCast(@alignCast(timer_ptr)), initial_ticks, reschedule_ticks);
    }
    pub fn timeGet() usize {
        if (comptime !use_rtos and !use_posix) return 0;
        return rt()._tx_time_get();
    }
    pub fn bytePoolCreate(pool: ?*TxBytePool, name: ?[*:0]u8, start: ?*anyopaque, size: usize) u32 {
        if (comptime use_rtos) return @import("rtos_runtime").pool._tx_byte_pool_create(@ptrCast(@alignCast(pool)), name, start, size);
        if (comptime use_posix) return @import("posix_runtime").sync._tx_byte_pool_create(@ptrCast(@alignCast(pool)), name, start, size);
        return TX_SUCCESS;
    }
    pub fn bytePoolDelete(pool: ?*TxBytePool) u32 {
        if (comptime use_rtos) return @import("rtos_runtime").pool._tx_byte_pool_delete(@ptrCast(@alignCast(pool)));
        if (comptime use_posix) return @import("posix_runtime").sync._tx_byte_pool_delete(@ptrCast(@alignCast(pool)));
        return TX_SUCCESS;
    }
    pub fn byteAllocate(pool: ?*TxBytePool, out: ?*?*anyopaque, size: usize, wait: usize) u32 {
        if (comptime use_rtos) return @import("rtos_runtime").pool._tx_byte_allocate(@ptrCast(@alignCast(pool)), out, size, wait);
        if (comptime use_posix) return @import("posix_runtime").sync._tx_byte_allocate(@ptrCast(@alignCast(pool)), out, size, wait);
        return TX_NO_MEMORY;
    }
    pub fn byteRelease(mem: ?*anyopaque) u32 {
        if (comptime use_rtos) return @import("rtos_runtime").pool._tx_byte_release(mem);
        if (comptime use_posix) return @import("posix_runtime").sync._tx_byte_release(mem);
        return TX_SUCCESS;
    }
    pub fn bytePoolInfoGet(pool: ?*TxBytePool, name: ?*?[*:0]u8, avail: ?*usize, frags: ?*usize, first_s: ?*anyopaque, susp: ?*usize, next_p: ?*?*TxBytePool) u32 {
        if (comptime use_rtos) return @import("rtos_runtime").pool._tx_byte_pool_info_get(@ptrCast(@alignCast(pool)), name, avail, frags, @ptrCast(@alignCast(first_s)), susp, @ptrCast(@alignCast(next_p)));
        if (comptime use_posix) return @import("posix_runtime").sync._tx_byte_pool_info_get(@ptrCast(@alignCast(pool)), name, avail, frags, @ptrCast(@alignCast(first_s)), susp, @ptrCast(@alignCast(next_p)));
        return TX_SUCCESS;
    }
    pub fn threadInterruptControl(new_posture: u32) u32 {
        if (comptime !use_rtos and !use_posix) return 0;
        return rt()._tx_thread_interrupt_control(new_posture);
    }
    pub fn initializeKernelEnter() void {
        if (comptime !use_rtos and !use_posix) return;
        rt()._tx_initialize_kernel_enter();
    }
    pub fn semaphoreInfoGet(semaphore_ptr: ?*TxSemaphore, name: ?*?[*:0]u8, current_value: ?*usize, first_suspended: ?*?*TxThread, suspended_count: ?*usize, next_semaphore: ?*?*TxSemaphore) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_semaphore_info_get(@ptrCast(@alignCast(semaphore_ptr)), name, current_value, @ptrCast(@alignCast(first_suspended)), suspended_count, @ptrCast(@alignCast(next_semaphore)));
    }
    pub fn queueInfoGet(queue_ptr: ?*TxQueue, name: ?*?[*:0]u8, enqueued: ?*usize, available_storage: ?*usize, first_suspended: ?*?*TxThread, suspended_count: ?*usize, next_queue: ?*?*TxQueue) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_queue_info_get(@ptrCast(@alignCast(queue_ptr)), name, enqueued, available_storage, @ptrCast(@alignCast(first_suspended)), suspended_count, @ptrCast(@alignCast(next_queue)));
    }
    pub fn timerInfoGet(timer_ptr: ?*TxTimer, name: ?*?[*:0]u8, active: ?*u32, remaining_ticks: ?*usize, reschedule_ticks: ?*usize, next_timer: ?*?*TxTimer) u32 {
        if (comptime !use_rtos and !use_posix) return TX_SUCCESS;
        return rt().sync._tx_timer_info_get(@ptrCast(@alignCast(timer_ptr)), name, active, remaining_ticks, reschedule_ticks, @ptrCast(@alignCast(next_timer)));
    }
};

// External compatibility aliases (used by `ra8_ble_host` and `ra8_tcpip`).
pub const ULONG = usize;
pub const UINT = u32;
pub const CHAR = u8;

pub const TX_SUCCESS: u32 = 0x00;
pub const TX_POOL_ERROR: u32 = 0x02;
pub const TX_PTR_ERROR: u32 = 0x03;
pub const TX_SIZE_ERROR: u32 = 0x05;
pub const TX_QUEUE_ERROR: u32 = 0x09;
pub const TX_QUEUE_EMPTY: u32 = 0x0A;
pub const TX_QUEUE_FULL: u32 = 0x0B;
pub const TX_SEMAPHORE_ERROR: u32 = 0x0C;
pub const TX_NO_INSTANCE: u32 = 0x0D;
pub const TX_THREAD_ERROR: u32 = 0x0E;
pub const TX_NO_MEMORY: u32 = 0x10;
pub const TX_TIMER_ERROR: u32 = 0x15;
pub const TX_TICK_ERROR: u32 = 0x16;
pub const TX_MUTEX_ERROR: u32 = 0x1C;
pub const TX_NOT_AVAILABLE: u32 = 0x1D;
pub const TX_NOT_OWNED: u32 = 0x1E;

pub const TX_NO_WAIT: usize = 0;
pub const TX_WAIT_FOREVER: usize = 0xFFFFFFFF;
pub const TX_1_ULONG: u32 = 1;
pub const TX_16_ULONG: u32 = 16;
pub const TX_NO_ACTIVATE: u32 = 0;
pub const TX_AUTO_START: u32 = 1;
pub const TX_AUTO_ACTIVATE: u32 = 1;
pub const TX_INHERIT: u32 = 1;
pub const TX_INT_DISABLE: u32 = 1;
pub const TX_NO_TIME_SLICE: usize = 0;
pub const TX_MINIMUM_STACK: u32 = 512;

pub const TxTimerInternal = extern struct {
    tx_timer_internal_remaining_ticks: usize = 0,
    tx_timer_internal_re_initialize_ticks: usize = 0,
    tx_timer_internal_timeout_function: ?*const fn (usize) void = null,
    tx_timer_internal_timeout_param: usize = 0,
    tx_timer_internal_active_next: ?*TxTimerInternal = null,
    tx_timer_internal_active_previous: ?*TxTimerInternal = null,
};

pub const TxTimer = extern struct {
    tx_timer_id: usize = 0,
    tx_timer_name: ?[*:0]u8 = null,
    tx_timer_internal: TxTimerInternal = .{},
    tx_timer_created_next: ?*TxTimer = null,
    tx_timer_created_previous: ?*TxTimer = null,
    ra8_slot: usize = 0,
    ra8_magic: usize = 0,
};

pub const TxThread = extern struct {
    tx_thread_id: usize = 0,
    tx_thread_run_count: usize = 0,
    tx_thread_stack_ptr: ?*anyopaque = null,
    tx_thread_stack_start: ?*anyopaque = null,
    tx_thread_stack_end: ?*anyopaque = null,
    tx_thread_stack_size: usize = 0,
    tx_thread_time_slice: usize = 0,
    tx_thread_new_time_slice: usize = 0,
    tx_thread_ready_next: ?*TxThread = null,
    tx_thread_ready_previous: ?*TxThread = null,
    tx_thread_name: ?[*:0]u8 = null,
    tx_thread_priority: u32 = 0,
    tx_thread_state: u32 = 0,
    tx_thread_delayed_suspend: u32 = 0,
    tx_thread_suspending: u32 = 0,
    tx_thread_preempt_threshold: u32 = 0,
    tx_thread_entry: ?*const fn (usize) void = null,
    tx_thread_entry_parameter: usize = 0,
    tx_thread_timer: TxTimerInternal = .{},
    tx_thread_suspend_cleanup: ?*const fn (*TxThread, usize) void = null,
    tx_thread_suspend_control_block: ?*anyopaque = null,
    tx_thread_suspended_next: ?*TxThread = null,
    tx_thread_suspended_previous: ?*TxThread = null,
    tx_thread_suspend_info: usize = 0,
    tx_thread_additional_suspend_info: ?*anyopaque = null,
    tx_thread_suspend_option: u32 = 0,
    tx_thread_suspend_status: u32 = 0,
    tx_thread_created_next: ?*TxThread = null,
    tx_thread_created_previous: ?*TxThread = null,
    tx_thread_filex_ptr: ?*anyopaque = null,
    tx_thread_user_priority: u32 = 0,
    tx_thread_user_preempt_threshold: u32 = 0,
    tx_thread_inherit_priority: u32 = 0,
    tx_thread_owned_mutex_count: u32 = 0,
    tx_thread_owned_mutex_list: ?*TxMutex = null,
    ra8_tid: usize = 0,
    ra8_magic: usize = 0,
    ra8_suspend_seq: usize = 0,
    ra8_reserved: usize = 0,
};

pub const TxSemaphore = extern struct {
    tx_semaphore_id: usize = 0,
    tx_semaphore_name: ?[*:0]u8 = null,
    tx_semaphore_count: usize = 0,
    tx_semaphore_suspension_list: ?*TxThread = null,
    tx_semaphore_suspended_count: u32 = 0,
    ra8_slot: usize = 0,
    ra8_magic: usize = 0,
    ra8_reserved: [4]usize = @splat(0),
};

pub const TxMutex = extern struct {
    tx_mutex_id: usize = 0,
    tx_mutex_name: ?[*:0]u8 = null,
    tx_mutex_ownership_count: u32 = 0,
    tx_mutex_owner: ?*TxThread = null,
    tx_mutex_inherit: u32 = 0,
    tx_mutex_original_priority: u32 = 0,
    tx_mutex_suspension_list: ?*TxThread = null,
    tx_mutex_suspended_count: u32 = 0,
    tx_mutex_created_next: ?*TxMutex = null,
    tx_mutex_created_previous: ?*TxMutex = null,
    tx_mutex_owned_next: ?*TxMutex = null,
    tx_mutex_owned_previous: ?*TxMutex = null,
    ra8_slot: usize = 0,
    ra8_magic: usize = 0,
    ra8_reserved: [2]usize = @splat(0),
};

pub const TxQueue = extern struct {
    tx_queue_id: usize = 0,
    tx_queue_name: ?[*:0]u8 = null,
    tx_queue_message_size: u32 = 0,
    tx_queue_capacity: usize = 0,
    tx_queue_enqueued: usize = 0,
    tx_queue_available_storage: usize = 0,
    tx_queue_start: ?*usize = null,
    tx_queue_end: ?*usize = null,
    tx_queue_read: ?*usize = null,
    tx_queue_write: ?*usize = null,
    tx_queue_suspension_list: ?*TxThread = null,
    tx_queue_suspended_count: u32 = 0,
    tx_queue_created_next: ?*TxQueue = null,
    tx_queue_created_previous: ?*TxQueue = null,
    ra8_slot: usize = 0,
    ra8_magic: usize = 0,
    ra8_reserved: [2]usize = @splat(0),
};

pub const TxBytePool = extern struct {
    tx_byte_pool_id: usize = 0,
    tx_byte_pool_name: ?[*:0]u8 = null,
    tx_byte_pool_available: usize = 0,
    tx_byte_pool_fragments: u32 = 0,
    tx_byte_pool_list: ?*u8 = null,
    tx_byte_pool_search: ?*u8 = null,
    tx_byte_pool_start: ?*u8 = null,
    tx_byte_pool_size: usize = 0,
    tx_byte_pool_owner: ?*TxThread = null,
    tx_byte_pool_suspension_list: ?*TxThread = null,
    tx_byte_pool_suspended_count: u32 = 0,
    tx_byte_pool_created_next: ?*TxBytePool = null,
    tx_byte_pool_created_previous: ?*TxBytePool = null,
    ra8_slot: usize = 0,
    ra8_magic: usize = 0,
    ra8_reserved: [2]usize = @splat(0),
};

/// Pure-Zig dependency-injection vtable replacing link-time `_tx_*` symbols.
/// Host unit tests inject mock backends via `setOps`; non-test targets fall
/// back to `compat_exports.tx` until `ra8_pkgs.zig` wires `fw_rtos` directly.
pub const Ops = struct {
    thread_create: ?*const fn (
        ?*TxThread,
        ?[*:0]u8,
        ?*const fn (usize) void,
        usize,
        ?*anyopaque,
        usize,
        u32,
        u32,
        usize,
        u32,
    ) u32 = null,
    txe_thread_create: ?*const fn (
        ?*TxThread,
        ?[*:0]u8,
        ?*const fn (usize) void,
        usize,
        ?*anyopaque,
        usize,
        u32,
        u32,
        usize,
        u32,
        u32,
    ) u32 = null,
    thread_terminate: ?*const fn (?*TxThread) u32 = null,
    thread_delete: ?*const fn (?*TxThread) u32 = null,
    thread_sleep: ?*const fn (usize) u32 = null,
    thread_relinquish: ?*const fn () void = null,
    thread_identify: ?*const fn () ?*TxThread = null,
    mutex_create: ?*const fn (?*TxMutex, ?[*:0]u8, u32) u32 = null,
    txe_mutex_create: ?*const fn (?*TxMutex, ?[*:0]u8, u32, u32) u32 = null,
    mutex_delete: ?*const fn (?*TxMutex) u32 = null,
    mutex_get: ?*const fn (?*TxMutex, usize) u32 = null,
    mutex_put: ?*const fn (?*TxMutex) u32 = null,
    semaphore_create: ?*const fn (?*TxSemaphore, ?[*:0]u8, usize) u32 = null,
    semaphore_delete: ?*const fn (?*TxSemaphore) u32 = null,
    semaphore_get: ?*const fn (?*TxSemaphore, usize) u32 = null,
    semaphore_put: ?*const fn (?*TxSemaphore) u32 = null,
    semaphore_ceiling_put: ?*const fn (?*TxSemaphore, usize) u32 = null,
    queue_create: ?*const fn (?*TxQueue, ?[*:0]u8, u32, ?*anyopaque, usize) u32 = null,
    queue_delete: ?*const fn (?*TxQueue) u32 = null,
    queue_send: ?*const fn (?*TxQueue, ?*anyopaque, usize) u32 = null,
    queue_receive: ?*const fn (?*TxQueue, ?*anyopaque, usize) u32 = null,
    queue_flush: ?*const fn (?*TxQueue) u32 = null,
    timer_create: ?*const fn (
        ?*TxTimer,
        ?[*:0]u8,
        ?*const fn (usize) void,
        usize,
        usize,
        usize,
        u32,
    ) u32 = null,
    timer_delete: ?*const fn (?*TxTimer) u32 = null,
    timer_activate: ?*const fn (?*TxTimer) u32 = null,
    timer_deactivate: ?*const fn (?*TxTimer) u32 = null,
    timer_change: ?*const fn (?*TxTimer, usize, usize) u32 = null,
    time_get: ?*const fn () usize = null,
    byte_pool_create: ?*const fn (?*TxBytePool, ?[*:0]u8, ?*anyopaque, usize) u32 = null,
    byte_pool_delete: ?*const fn (?*TxBytePool) u32 = null,
    byte_allocate: ?*const fn (?*TxBytePool, ?*?*anyopaque, usize, usize) u32 = null,
    byte_release: ?*const fn (?*anyopaque) u32 = null,
    byte_pool_info_get: ?*const fn (
        ?*TxBytePool,
        ?*?[*:0]u8,
        ?*usize,
        ?*usize,
        ?*anyopaque,
        ?*usize,
        ?*?*TxBytePool,
    ) u32 = null,
    thread_interrupt_control: ?*const fn (u32) u32 = null,
    initialize_kernel_enter: ?*const fn () void = null,
    semaphore_info_get: ?*const fn (
        ?*TxSemaphore,
        ?*?[*:0]u8,
        ?*usize,
        ?*?*TxThread,
        ?*usize,
        ?*?*TxSemaphore,
    ) u32 = null,
    queue_info_get: ?*const fn (
        ?*TxQueue,
        ?*?[*:0]u8,
        ?*usize,
        ?*usize,
        ?*?*TxThread,
        ?*usize,
        ?*?*TxQueue,
    ) u32 = null,
    timer_info_get: ?*const fn (
        ?*TxTimer,
        ?*?[*:0]u8,
        ?*u32,
        ?*usize,
        ?*usize,
        ?*?*TxTimer,
    ) u32 = null,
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
    name_ptr: ?[*:0]u8,
    entry_function: ?*const fn (usize) void,
    entry_input: usize,
    stack_start: ?*anyopaque,
    stack_size: usize,
    priority: u32,
    preempt_threshold: u32,
    time_slice: usize,
    auto_start: u32,
) u32 {
    if (active_ops.thread_create) |f| {
        return f(thread_ptr, name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start);
    }
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.threadCreate(thread_ptr, name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start);
}

pub fn _txe_thread_create(
    thread_ptr: ?*TxThread,
    name_ptr: ?[*:0]u8,
    entry_function: ?*const fn (usize) void,
    entry_input: usize,
    stack_start: ?*anyopaque,
    stack_size: usize,
    priority: u32,
    preempt_threshold: u32,
    time_slice: usize,
    auto_start: u32,
    cb_size: u32,
) u32 {
    if (active_ops.txe_thread_create) |f| {
        return f(thread_ptr, name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start, cb_size);
    }
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.txeThreadCreate(thread_ptr, name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start, cb_size);
}

pub fn _tx_thread_terminate(thread_ptr: ?*TxThread) u32 {
    if (active_ops.thread_terminate) |f| return f(thread_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.threadTerminate(thread_ptr);
}

pub fn _tx_thread_delete(thread_ptr: ?*TxThread) u32 {
    if (active_ops.thread_delete) |f| return f(thread_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.threadDelete(thread_ptr);
}

pub fn _tx_thread_sleep(timer_ticks: usize) u32 {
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

pub fn _tx_mutex_create(mutex_ptr: ?*TxMutex, name_ptr: ?[*:0]u8, inherit: u32) u32 {
    if (active_ops.mutex_create) |f| return f(mutex_ptr, name_ptr, inherit);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.mutexCreate(mutex_ptr, name_ptr, inherit);
}

pub fn _txe_mutex_create(mutex_ptr: ?*TxMutex, name_ptr: ?[*:0]u8, inherit: u32, cb_size: u32) u32 {
    if (active_ops.txe_mutex_create) |f| return f(mutex_ptr, name_ptr, inherit, cb_size);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.txeMutexCreate(mutex_ptr, name_ptr, inherit, cb_size);
}

pub fn _tx_mutex_delete(mutex_ptr: ?*TxMutex) u32 {
    if (active_ops.mutex_delete) |f| return f(mutex_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.mutexDelete(mutex_ptr);
}

pub fn _tx_mutex_get(mutex_ptr: ?*TxMutex, wait_option: usize) u32 {
    if (active_ops.mutex_get) |f| return f(mutex_ptr, wait_option);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.mutexGet(mutex_ptr, wait_option);
}

pub fn _tx_mutex_put(mutex_ptr: ?*TxMutex) u32 {
    if (active_ops.mutex_put) |f| return f(mutex_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.mutexPut(mutex_ptr);
}

pub fn _tx_semaphore_create(sem_ptr: ?*TxSemaphore, name_ptr: ?[*:0]u8, initial_count: usize) u32 {
    if (active_ops.semaphore_create) |f| return f(sem_ptr, name_ptr, initial_count);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.semaphoreCreate(sem_ptr, name_ptr, initial_count);
}

pub fn _tx_semaphore_delete(sem_ptr: ?*TxSemaphore) u32 {
    if (active_ops.semaphore_delete) |f| return f(sem_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.semaphoreDelete(sem_ptr);
}

pub fn _tx_semaphore_get(sem_ptr: ?*TxSemaphore, wait_option: usize) u32 {
    if (active_ops.semaphore_get) |f| return f(sem_ptr, wait_option);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.semaphoreGet(sem_ptr, wait_option);
}

pub fn _tx_semaphore_put(sem_ptr: ?*TxSemaphore) u32 {
    if (active_ops.semaphore_put) |f| return f(sem_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.semaphorePut(sem_ptr);
}

pub fn _tx_semaphore_ceiling_put(sem_ptr: ?*TxSemaphore, ceiling: usize) u32 {
    if (active_ops.semaphore_ceiling_put) |f| return f(sem_ptr, ceiling);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.semaphoreCeilingPut(sem_ptr, ceiling);
}

pub fn _tx_queue_create(
    q_ptr: ?*TxQueue,
    name_ptr: ?[*:0]u8,
    message_size: u32,
    queue_start: ?*anyopaque,
    queue_size: usize,
) u32 {
    if (active_ops.queue_create) |f| return f(q_ptr, name_ptr, message_size, queue_start, queue_size);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.queueCreate(q_ptr, name_ptr, message_size, queue_start, queue_size);
}

pub fn _tx_queue_delete(q_ptr: ?*TxQueue) u32 {
    if (active_ops.queue_delete) |f| return f(q_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.queueDelete(q_ptr);
}

pub fn _tx_queue_send(q_ptr: ?*TxQueue, source_ptr: ?*anyopaque, wait_option: usize) u32 {
    if (active_ops.queue_send) |f| return f(q_ptr, source_ptr, wait_option);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.queueSend(q_ptr, source_ptr, wait_option);
}

pub fn _tx_queue_receive(q_ptr: ?*TxQueue, dest_ptr: ?*anyopaque, wait_option: usize) u32 {
    if (active_ops.queue_receive) |f| return f(q_ptr, dest_ptr, wait_option);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.queueReceive(q_ptr, dest_ptr, wait_option);
}

pub fn _tx_queue_flush(q_ptr: ?*TxQueue) u32 {
    if (active_ops.queue_flush) |f| return f(q_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.queueFlush(q_ptr);
}

pub fn _tx_timer_create(
    timer_ptr: ?*TxTimer,
    name_ptr: ?[*:0]u8,
    expiration_function: ?*const fn (usize) void,
    expiration_input: usize,
    initial_ticks: usize,
    reschedule_ticks: usize,
    auto_activate: u32,
) u32 {
    if (active_ops.timer_create) |f| {
        return f(timer_ptr, name_ptr, expiration_function, expiration_input, initial_ticks, reschedule_ticks, auto_activate);
    }
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.timerCreate(timer_ptr, name_ptr, expiration_function, expiration_input, initial_ticks, reschedule_ticks, auto_activate);
}

pub fn _tx_timer_delete(timer_ptr: ?*TxTimer) u32 {
    if (active_ops.timer_delete) |f| return f(timer_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.timerDelete(timer_ptr);
}

pub fn _tx_timer_activate(timer_ptr: ?*TxTimer) u32 {
    if (active_ops.timer_activate) |f| return f(timer_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.timerActivate(timer_ptr);
}

pub fn _tx_timer_deactivate(timer_ptr: ?*TxTimer) u32 {
    if (active_ops.timer_deactivate) |f| return f(timer_ptr);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.timerDeactivate(timer_ptr);
}

pub fn _tx_timer_change(timer_ptr: ?*TxTimer, initial_ticks: usize, reschedule_ticks: usize) u32 {
    if (active_ops.timer_change) |f| return f(timer_ptr, initial_ticks, reschedule_ticks);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.timerChange(timer_ptr, initial_ticks, reschedule_ticks);
}

pub fn _tx_time_get() usize {
    if (active_ops.time_get) |f| return f();
    if (comptime builtin.is_test) return 0;
    return compat.timeGet();
}

pub fn _tx_byte_pool_create(pool: ?*TxBytePool, name: ?[*:0]u8, start: ?*anyopaque, size: usize) u32 {
    if (active_ops.byte_pool_create) |f| return f(pool, name, start, size);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.bytePoolCreate(pool, name, start, size);
}

pub fn _tx_byte_pool_delete(pool: ?*TxBytePool) u32 {
    if (active_ops.byte_pool_delete) |f| return f(pool);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.bytePoolDelete(pool);
}

pub fn _tx_byte_allocate(pool: ?*TxBytePool, out: ?*?*anyopaque, size: usize, wait: usize) u32 {
    if (active_ops.byte_allocate) |f| return f(pool, out, size, wait);
    if (comptime builtin.is_test) return TX_NO_MEMORY;
    return compat.byteAllocate(pool, out, size, wait);
}

pub fn _tx_byte_release(mem: ?*anyopaque) u32 {
    if (active_ops.byte_release) |f| return f(mem);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.byteRelease(mem);
}

pub fn _tx_byte_pool_info_get(
    pool: ?*TxBytePool,
    name: ?*?[*:0]u8,
    avail: ?*usize,
    frags: ?*usize,
    first_s: ?*anyopaque,
    susp: ?*usize,
    next_p: ?*?*TxBytePool,
) u32 {
    if (active_ops.byte_pool_info_get) |f| return f(pool, name, avail, frags, first_s, susp, next_p);
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.bytePoolInfoGet(pool, name, avail, frags, first_s, susp, next_p);
}

pub fn _tx_thread_interrupt_control(new_posture: u32) u32 {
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
    name: ?*?[*:0]u8,
    current_value: ?*usize,
    first_suspended: ?*?*TxThread,
    suspended_count: ?*usize,
    next_semaphore: ?*?*TxSemaphore,
) u32 {
    if (active_ops.semaphore_info_get) |f| {
        return f(semaphore_ptr, name, current_value, first_suspended, suspended_count, next_semaphore);
    }
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.semaphoreInfoGet(semaphore_ptr, name, current_value, first_suspended, suspended_count, next_semaphore);
}

pub fn _tx_queue_info_get(
    queue_ptr: ?*TxQueue,
    name: ?*?[*:0]u8,
    enqueued: ?*usize,
    available_storage: ?*usize,
    first_suspended: ?*?*TxThread,
    suspended_count: ?*usize,
    next_queue: ?*?*TxQueue,
) u32 {
    if (active_ops.queue_info_get) |f| {
        return f(queue_ptr, name, enqueued, available_storage, first_suspended, suspended_count, next_queue);
    }
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.queueInfoGet(queue_ptr, name, enqueued, available_storage, first_suspended, suspended_count, next_queue);
}

pub fn _tx_timer_info_get(
    timer_ptr: ?*TxTimer,
    name: ?*?[*:0]u8,
    active: ?*u32,
    remaining_ticks: ?*usize,
    reschedule_ticks: ?*usize,
    next_timer: ?*?*TxTimer,
) u32 {
    if (active_ops.timer_info_get) |f| {
        return f(timer_ptr, name, active, remaining_ticks, reschedule_ticks, next_timer);
    }
    if (comptime builtin.is_test) return TX_SUCCESS;
    return compat.timerInfoGet(timer_ptr, name, active, remaining_ticks, reschedule_ticks, next_timer);
}

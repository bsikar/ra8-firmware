//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! COMPAT(W5C): isolated C-ABI compatibility export wrappers and legacy weak
//! `@extern` hook fallbacks for `fw_rtos`.
//!
//! - `hooks_compat`: Armv8-M weak `@extern` fallbacks for `RtosHooks` until
//!   apps inject explicit hooks.
//! - `exportFwOsSymbols`: 16 `fw_os_*` C-ABI symbols for `tests/support/zig/*`
//!   and legacy C-ABI callers.
//! - `tx_exports`: 48 ThreadX-compat `_tx_*`/`_txe_*`/`ra8_rtos_timer_tick`
//!   C-ABI symbols for middleware (`usbx`, `netxduo`, `levelx`, `esp_hosted`,
//!   `nimble`) and examples until W5B/W5C complete pure-Zig migration.
//!
//! Delete in W5C once all callers use pure-Zig `fw_rtos` directly.

const cfg_mod = @import("config.zig");
const fw_os_rtos = @import("fw_os_rtos.zig");

pub const hooks_compat = struct {
    pub fn invokeTickFallback() void {
        if (comptime cfg_mod.is_armv8m_target) {
            if (@extern(?*const fn () callconv(.c) void, .{ .name = "ra8_time_on_tick", .linkage = .weak })) |tick_fn| {
                tick_fn();
            }
        }
    }

    pub fn invokeUsbIrqReenableFallback() void {
        if (comptime cfg_mod.is_armv8m_target) {
            if (@extern(?*const fn () callconv(.c) void, .{ .name = "ux_dcd_ra8_usb_irq_reenable", .linkage = .weak })) |usb_fn| {
                usb_fn();
            }
        }
    }

    pub fn resolveCpuClkHzFallback() ?u32 {
        if (comptime cfg_mod.is_armv8m_target) {
            if (@extern(?*const fn (u8, *u32) callconv(.c) u16, .{ .name = "ra8_cgc_get_clock_hz", .linkage = .weak })) |get_clk| {
                var hz: u32 = 0;
                if (get_clk(0, &hz) == 0 and hz != 0) return hz;
            }
        }
        return null;
    }

    pub fn invokeAppDefineFallback(first_unused_memory: *anyopaque) void {
        if (comptime cfg_mod.is_armv8m_target) {
            if (@extern(?*const fn (?*anyopaque) callconv(.c) void, .{ .name = "tx_application_define", .linkage = .weak })) |app_def| {
                app_def(first_unused_memory);
            }
        }
    }
};

pub fn exportFwOsSymbols(comptime FwOs: type) void {
    const ThreadStorage = fw_os_rtos.ThreadStorage;
    const MutexStorage = fw_os_rtos.MutexStorage;
    const SemStorage = fw_os_rtos.SemStorage;
    const ThreadCfgC = fw_os_rtos.ThreadCfgC;

    const S = struct {
        export fn fw_os_thread_create(t: ?*ThreadStorage, c: ?*const ThreadCfgC) callconv(.c) u16 {
            return FwOs.threadCreate(t, c);
        }
        export fn fw_os_thread_delete(t: ?*ThreadStorage) callconv(.c) u16 {
            return FwOs.threadDelete(t);
        }
        export fn fw_os_thread_sleep_ms(ms: u32) callconv(.c) void {
            FwOs.threadSleepMs(ms);
        }
        export fn fw_os_thread_yield() callconv(.c) void {
            FwOs.threadYield();
        }
        export fn fw_os_mutex_init(m: ?*MutexStorage, r: bool) callconv(.c) u16 {
            return FwOs.mutexInit(m, r);
        }
        export fn fw_os_mutex_deinit(m: ?*MutexStorage) callconv(.c) u16 {
            return FwOs.mutexDeinit(m);
        }
        export fn fw_os_mutex_lock(m: ?*MutexStorage, ms: u32) callconv(.c) u16 {
            return FwOs.mutexLock(m, ms);
        }
        export fn fw_os_mutex_unlock(m: ?*MutexStorage) callconv(.c) u16 {
            return FwOs.mutexUnlock(m);
        }
        export fn fw_os_sem_init(s: ?*SemStorage, init_cnt: u32) callconv(.c) u16 {
            return FwOs.semInit(s, init_cnt);
        }
        export fn fw_os_sem_deinit(s: ?*SemStorage) callconv(.c) u16 {
            return FwOs.semDeinit(s);
        }
        export fn fw_os_sem_take(s: ?*SemStorage, ms: u32) callconv(.c) u16 {
            return FwOs.semTake(s, ms);
        }
        export fn fw_os_sem_give(s: ?*SemStorage) callconv(.c) u16 {
            return FwOs.semGive(s);
        }
        export fn fw_os_uptime_ms() callconv(.c) u32 {
            return FwOs.uptimeMs();
        }
        export fn fw_os_tick_hz() callconv(.c) u32 {
            return FwOs.tickHz();
        }
        export fn fw_os_irq_lock() callconv(.c) u32 {
            return FwOs.irqLock();
        }
        export fn fw_os_irq_unlock(key: u32) callconv(.c) void {
            FwOs.irqUnlock(key);
        }
    };
    _ = S;
}

pub const tx_exports = struct {
    const rt = @import("runtime.zig");
    const sync = @import("runtime_sync.zig");
    const pool = @import("runtime_pool.zig");

    const UINT = rt.UINT;
    const ULONG = rt.ULONG;
    const TxThread = rt.TxThread;
    const TxMutex = rt.TxMutex;
    const TxSemaphore = rt.TxSemaphore;
    const TxQueue = rt.TxQueue;
    const TxTimer = rt.TxTimer;
    const TxBytePool = rt.TxBytePool;

    // ---- Kernel / Thread exports ----
    export fn _tx_thread_interrupt_control(new_posture: UINT) callconv(.c) UINT {
        return rt._tx_thread_interrupt_control(new_posture);
    }
    export fn _tx_initialize_kernel_enter() callconv(.c) void {
        rt._tx_initialize_kernel_enter();
    }
    export fn _tx_timer_interrupt() callconv(.c) void {
        rt._tx_timer_interrupt();
    }
    export fn ra8_rtos_timer_tick() callconv(.c) void {
        rt.ra8_rtos_timer_tick();
    }
    export fn _tx_time_get() callconv(.c) ULONG {
        return rt._tx_time_get();
    }
    export fn _tx_thread_create(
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
        return rt._tx_thread_create(
            thread_opt,
            name_ptr,
            entry_function,
            entry_input,
            stack_start,
            stack_size,
            priority,
            preempt_threshold,
            time_slice,
            auto_start,
        );
    }
    export fn _txe_thread_create(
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
        cb_size: UINT,
    ) callconv(.c) UINT {
        return rt._txe_thread_create(
            thread_opt,
            name_ptr,
            entry_function,
            entry_input,
            stack_start,
            stack_size,
            priority,
            preempt_threshold,
            time_slice,
            auto_start,
            cb_size,
        );
    }
    export fn _tx_thread_terminate(thread_opt: ?*TxThread) callconv(.c) UINT {
        return rt._tx_thread_terminate(thread_opt);
    }
    export fn _tx_thread_delete(thread_opt: ?*TxThread) callconv(.c) UINT {
        return rt._tx_thread_delete(thread_opt);
    }
    export fn _tx_thread_identify() callconv(.c) ?*TxThread {
        return rt._tx_thread_identify();
    }
    export fn _tx_thread_sleep(timer_ticks: ULONG) callconv(.c) UINT {
        return rt._tx_thread_sleep(timer_ticks);
    }
    export fn _tx_thread_relinquish() callconv(.c) void {
        rt._tx_thread_relinquish();
    }
    export fn _txe_thread_resume(thread_opt: ?*TxThread) callconv(.c) UINT {
        return rt._txe_thread_resume(thread_opt);
    }

    // ---- Sync exports (mutex / semaphore / queue / timer) ----
    export fn _tx_mutex_create(mutex_opt: ?*TxMutex, name_ptr: ?[*:0]u8, inherit: UINT) callconv(.c) UINT {
        return sync._tx_mutex_create(mutex_opt, name_ptr, inherit);
    }
    export fn _txe_mutex_create(mutex_opt: ?*TxMutex, name_ptr: ?[*:0]u8, inherit: UINT, mutex_cb_size: UINT) callconv(.c) UINT {
        return sync._txe_mutex_create(mutex_opt, name_ptr, inherit, mutex_cb_size);
    }
    export fn _tx_mutex_delete(mutex_opt: ?*TxMutex) callconv(.c) UINT {
        return sync._tx_mutex_delete(mutex_opt);
    }
    export fn _tx_mutex_get(mutex_opt: ?*TxMutex, wait_option: ULONG) callconv(.c) UINT {
        return sync._tx_mutex_get(mutex_opt, wait_option);
    }
    export fn _txe_mutex_get(mutex_opt: ?*TxMutex, wait_option: ULONG) callconv(.c) UINT {
        return sync._txe_mutex_get(mutex_opt, wait_option);
    }
    export fn _tx_mutex_put(mutex_opt: ?*TxMutex) callconv(.c) UINT {
        return sync._tx_mutex_put(mutex_opt);
    }
    export fn _txe_mutex_put(mutex_opt: ?*TxMutex) callconv(.c) UINT {
        return sync._txe_mutex_put(mutex_opt);
    }
    export fn _tx_semaphore_create(sem_opt: ?*TxSemaphore, name_ptr: ?[*:0]u8, initial_count: ULONG) callconv(.c) UINT {
        return sync._tx_semaphore_create(sem_opt, name_ptr, initial_count);
    }
    export fn _txe_semaphore_create(sem_opt: ?*TxSemaphore, name_ptr: ?[*:0]u8, initial_count: ULONG, sem_cb_size: UINT) callconv(.c) UINT {
        return sync._txe_semaphore_create(sem_opt, name_ptr, initial_count, sem_cb_size);
    }
    export fn _tx_semaphore_delete(sem_opt: ?*TxSemaphore) callconv(.c) UINT {
        return sync._tx_semaphore_delete(sem_opt);
    }
    export fn _tx_semaphore_get(sem_opt: ?*TxSemaphore, wait_option: ULONG) callconv(.c) UINT {
        return sync._tx_semaphore_get(sem_opt, wait_option);
    }
    export fn _txe_semaphore_get(sem_opt: ?*TxSemaphore, wait_option: ULONG) callconv(.c) UINT {
        return sync._txe_semaphore_get(sem_opt, wait_option);
    }
    export fn _tx_semaphore_put(sem_opt: ?*TxSemaphore) callconv(.c) UINT {
        return sync._tx_semaphore_put(sem_opt);
    }
    export fn _txe_semaphore_put(sem_opt: ?*TxSemaphore) callconv(.c) UINT {
        return sync._txe_semaphore_put(sem_opt);
    }
    export fn _tx_semaphore_info_get(
        sem_opt: ?*TxSemaphore,
        name: ?*?[*:0]u8,
        current_value: ?*ULONG,
        first_suspended: ?*?*TxThread,
        suspended_count: ?*ULONG,
        next_semaphore: ?*?*TxSemaphore,
    ) callconv(.c) UINT {
        return sync._tx_semaphore_info_get(sem_opt, name, current_value, first_suspended, suspended_count, next_semaphore);
    }
    export fn _tx_queue_create(
        queue_opt: ?*TxQueue,
        name_ptr: ?[*:0]u8,
        message_size: UINT,
        queue_start: ?*anyopaque,
        queue_size: ULONG,
    ) callconv(.c) UINT {
        return sync._tx_queue_create(queue_opt, name_ptr, message_size, queue_start, queue_size);
    }
    export fn _tx_queue_delete(queue_opt: ?*TxQueue) callconv(.c) UINT {
        return sync._tx_queue_delete(queue_opt);
    }
    export fn _tx_queue_send(queue_opt: ?*TxQueue, source_ptr: ?*anyopaque, wait_option: ULONG) callconv(.c) UINT {
        return sync._tx_queue_send(queue_opt, source_ptr, wait_option);
    }
    export fn _tx_queue_receive(queue_opt: ?*TxQueue, dest_opt: ?*anyopaque, wait_option: ULONG) callconv(.c) UINT {
        return sync._tx_queue_receive(queue_opt, dest_opt, wait_option);
    }
    export fn _tx_queue_flush(queue_opt: ?*TxQueue) callconv(.c) UINT {
        return sync._tx_queue_flush(queue_opt);
    }
    export fn _tx_queue_info_get(
        queue_opt: ?*TxQueue,
        name: ?*?[*:0]u8,
        enqueued: ?*ULONG,
        available_storage: ?*ULONG,
        first_suspended: ?*?*TxThread,
        suspended_count: ?*ULONG,
        next_queue: ?*?*TxQueue,
    ) callconv(.c) UINT {
        return sync._tx_queue_info_get(queue_opt, name, enqueued, available_storage, first_suspended, suspended_count, next_queue);
    }
    export fn _tx_timer_create(
        timer_opt: ?*TxTimer,
        name_ptr: ?[*:0]u8,
        expiration_function: ?*const fn (ULONG) callconv(.c) void,
        expiration_input: ULONG,
        initial_ticks: ULONG,
        reschedule_ticks: ULONG,
        auto_activate: UINT,
    ) callconv(.c) UINT {
        return sync._tx_timer_create(timer_opt, name_ptr, expiration_function, expiration_input, initial_ticks, reschedule_ticks, auto_activate);
    }
    export fn _tx_timer_delete(timer_opt: ?*TxTimer) callconv(.c) UINT {
        return sync._tx_timer_delete(timer_opt);
    }
    export fn _tx_timer_activate(timer_opt: ?*TxTimer) callconv(.c) UINT {
        return sync._tx_timer_activate(timer_opt);
    }
    export fn _tx_timer_deactivate(timer_opt: ?*TxTimer) callconv(.c) UINT {
        return sync._tx_timer_deactivate(timer_opt);
    }
    export fn _tx_timer_change(timer_opt: ?*TxTimer, initial_ticks: ULONG, reschedule_ticks: ULONG) callconv(.c) UINT {
        return sync._tx_timer_change(timer_opt, initial_ticks, reschedule_ticks);
    }
    export fn _tx_timer_info_get(
        timer_opt: ?*TxTimer,
        name: ?*?[*:0]u8,
        active: ?*UINT,
        remaining_ticks: ?*ULONG,
        reschedule_ticks: ?*ULONG,
        next_timer: ?*?*TxTimer,
    ) callconv(.c) UINT {
        return sync._tx_timer_info_get(timer_opt, name, active, remaining_ticks, reschedule_ticks, next_timer);
    }

    // ---- Byte-pool exports ----
    export fn _tx_byte_pool_create(
        pool_opt: ?*TxBytePool,
        name_ptr: ?[*:0]u8,
        pool_start: ?*anyopaque,
        pool_size: ULONG,
    ) callconv(.c) UINT {
        return pool._tx_byte_pool_create(pool_opt, name_ptr, pool_start, pool_size);
    }
    export fn _txe_byte_pool_create(
        pool_opt: ?*TxBytePool,
        name_ptr: ?[*:0]u8,
        pool_start: ?*anyopaque,
        pool_size: ULONG,
        pool_cb_size: UINT,
    ) callconv(.c) UINT {
        return pool._txe_byte_pool_create(pool_opt, name_ptr, pool_start, pool_size, pool_cb_size);
    }
    export fn _tx_byte_pool_delete(pool_opt: ?*TxBytePool) callconv(.c) UINT {
        return pool._tx_byte_pool_delete(pool_opt);
    }
    export fn _tx_byte_allocate(
        pool_opt: ?*TxBytePool,
        memory_opt: ?*?*anyopaque,
        memory_size: ULONG,
        wait_option: ULONG,
    ) callconv(.c) UINT {
        return pool._tx_byte_allocate(pool_opt, memory_opt, memory_size, wait_option);
    }
    export fn _txe_byte_allocate(
        pool_opt: ?*TxBytePool,
        memory_opt: ?*?*anyopaque,
        memory_size: ULONG,
        wait_option: ULONG,
    ) callconv(.c) UINT {
        return pool._txe_byte_allocate(pool_opt, memory_opt, memory_size, wait_option);
    }
    export fn _tx_byte_release(memory_opt: ?*anyopaque) callconv(.c) UINT {
        return pool._tx_byte_release(memory_opt);
    }
    export fn _txe_byte_release(memory_opt: ?*anyopaque) callconv(.c) UINT {
        return pool._txe_byte_release(memory_opt);
    }
    export fn _tx_byte_pool_info_get(
        pool_opt: ?*TxBytePool,
        name: ?*?[*:0]u8,
        available_bytes: ?*ULONG,
        fragments: ?*ULONG,
        first_suspended: ?*?*TxThread,
        suspended_count: ?*ULONG,
        next_pool: ?*?*TxBytePool,
    ) callconv(.c) UINT {
        return pool._tx_byte_pool_info_get(pool_opt, name, available_bytes, fragments, first_suspended, suspended_count, next_pool);
    }
};

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig ThreadX C-ABI types, constants, and `_tx_*` bindings for `ra8_ble_host`.
//! Matches `libs/fw_rtos/src/tx_compat.zig` and `libs/fw_rtos/inc/tx_api.h.in`.

pub const ULONG = c_ulong;
pub const UINT = c_uint;
pub const CHAR = u8;

pub const TX_SUCCESS: UINT = 0x00;
pub const TX_NO_INSTANCE: UINT = 0x0D;
pub const TX_NOT_AVAILABLE: UINT = 0x1D;

pub const TX_NO_WAIT: ULONG = 0;
pub const TX_WAIT_FOREVER: ULONG = 0xFFFFFFFF;
pub const TX_1_ULONG: UINT = 1;
pub const TX_NO_ACTIVATE: UINT = 0;
pub const TX_INHERIT: UINT = 1;
pub const TX_INT_DISABLE: UINT = 1;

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
};

pub const TxQueue = extern struct {
    tx_queue_id: ULONG = 0,
    tx_queue_name: ?[*:0]CHAR = null,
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

pub extern fn _tx_thread_identify() callconv(.c) ?*TxThread;
pub extern fn _tx_thread_sleep(timer_ticks: ULONG) callconv(.c) UINT;
pub extern fn _tx_thread_interrupt_control(new_posture: UINT) callconv(.c) UINT;
pub extern fn _tx_time_get() callconv(.c) ULONG;

pub extern fn _tx_mutex_create(mutex_ptr: *TxMutex, name_ptr: ?[*:0]CHAR, inherit: UINT) callconv(.c) UINT;
pub extern fn _tx_mutex_get(mutex_ptr: *TxMutex, wait_option: ULONG) callconv(.c) UINT;
pub extern fn _tx_mutex_put(mutex_ptr: *TxMutex) callconv(.c) UINT;

pub extern fn _tx_semaphore_create(semaphore_ptr: *TxSemaphore, name_ptr: ?[*:0]CHAR, initial_count: ULONG) callconv(.c) UINT;
pub extern fn _tx_semaphore_get(semaphore_ptr: *TxSemaphore, wait_option: ULONG) callconv(.c) UINT;
pub extern fn _tx_semaphore_put(semaphore_ptr: *TxSemaphore) callconv(.c) UINT;
pub extern fn _tx_semaphore_info_get(
    semaphore_ptr: *TxSemaphore,
    name: ?*?[*:0]CHAR,
    current_value: ?*ULONG,
    first_suspended: ?*?*TxThread,
    suspended_count: ?*ULONG,
    next_semaphore: ?*?*TxSemaphore,
) callconv(.c) UINT;

pub extern fn _tx_queue_create(
    queue_ptr: *TxQueue,
    name_ptr: ?[*:0]CHAR,
    message_size: UINT,
    queue_start: *anyopaque,
    queue_size: ULONG,
) callconv(.c) UINT;
pub extern fn _tx_queue_send(queue_ptr: *TxQueue, source_ptr: *anyopaque, wait_option: ULONG) callconv(.c) UINT;
pub extern fn _tx_queue_receive(queue_ptr: *TxQueue, destination_ptr: *anyopaque, wait_option: ULONG) callconv(.c) UINT;
pub extern fn _tx_queue_info_get(
    queue_ptr: *TxQueue,
    name: ?*?[*:0]CHAR,
    enqueued: ?*ULONG,
    available_storage: ?*ULONG,
    first_suspended: ?*?*TxThread,
    suspended_count: ?*ULONG,
    next_queue: ?*?*TxQueue,
) callconv(.c) UINT;

pub extern fn _tx_timer_create(
    timer_ptr: *TxTimer,
    name_ptr: ?[*:0]CHAR,
    expiration_function: ?*const fn (ULONG) callconv(.c) void,
    expiration_input: ULONG,
    initial_ticks: ULONG,
    reschedule_ticks: ULONG,
    auto_activate: UINT,
) callconv(.c) UINT;
pub extern fn _tx_timer_deactivate(timer_ptr: *TxTimer) callconv(.c) UINT;
pub extern fn _tx_timer_delete(timer_ptr: *TxTimer) callconv(.c) UINT;
pub extern fn _tx_timer_change(timer_ptr: *TxTimer, initial_ticks: ULONG, reschedule_ticks: ULONG) callconv(.c) UINT;
pub extern fn _tx_timer_activate(timer_ptr: *TxTimer) callconv(.c) UINT;
pub extern fn _tx_timer_info_get(
    timer_ptr: *TxTimer,
    name: ?*?[*:0]CHAR,
    active: ?*UINT,
    remaining_ticks: ?*ULONG,
    reschedule_ticks: ?*ULONG,
    next_timer: ?*?*TxTimer,
) callconv(.c) UINT;

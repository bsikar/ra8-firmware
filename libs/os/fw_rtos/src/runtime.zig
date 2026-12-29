//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! First-party ThreadX C-ABI compatibility layer backed by `fw_rtos`
//! (`RA8FW-1621`). Allows remaining C middleware stacks (`usbx`, `netxduo`,
//! `levelx`, `esp_hosted`, `nimble`) to execute deterministically on the
//! first-party Zig RTOS kernel with zero Eclipse ThreadX source or binaries.

pub const std = @import("std");
const builtin = @import("builtin");
pub const rtos = @import("fw_rtos");
const rtos_options = @import("rtos_options");

pub const cfg_mod = rtos.config;
pub const sync = @import("runtime_sync.zig");
pub const pool = @import("runtime_pool.zig");
const is_arm = (builtin.cpu.arch == .thumb or builtin.cpu.arch == .arm) and builtin.os.tag == .freestanding;

pub const compat_cfg = rtos.KernelConfig{
    .max_threads = 24,
    .max_timers = 16,
    .timer_wheel_slots = 32,
    .max_mutexes = 24,
    .max_held_mutexes_per_thread = 8,
    .max_mpu_regions = 4,
    .max_grants_per_module = 0,
    .max_modules = 1,
    .tick_hz = 1000,
};

pub const Kernel = rtos.Kernel(compat_cfg);
pub const Port = rtos.Armv8mPort(compat_cfg);
pub const FwOs = rtos.FwOsRuntime(compat_cfg);
pub const Sem = rtos.Semaphore(compat_cfg);
pub const EvFlags = rtos.EventFlags(compat_cfg);

pub const ULONG = usize;
pub const UINT = u32;
pub const CHAR = u8;
pub const UCHAR = u8;

pub const TX_SUCCESS: UINT = 0x00;
pub const TX_DELETED: UINT = 0x01;
pub const TX_POOL_ERROR: UINT = 0x02;
pub const TX_PTR_ERROR: UINT = 0x03;
pub const TX_WAIT_ERROR: UINT = 0x04;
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
pub const TX_PRIORITY_ERROR: UINT = 0x0F;
pub const TX_NO_MEMORY: UINT = 0x10;
pub const TX_DELETE_ERROR: UINT = 0x11;
pub const TX_RESUME_ERROR: UINT = 0x12;
pub const TX_CALLER_ERROR: UINT = 0x13;
pub const TX_SUSPEND_ERROR: UINT = 0x14;
pub const TX_TIMER_ERROR: UINT = 0x15;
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
pub const TX_DONT_START: UINT = 0;
pub const TX_AUTO_ACTIVATE: UINT = 1;
pub const TX_NO_ACTIVATE: UINT = 0;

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
    tx_timer_internal_timeout_function: ?*const fn (ULONG) void = null,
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
    tx_thread_entry: ?*const fn (ULONG) void = null,
    tx_thread_entry_parameter: ULONG = 0,
    tx_thread_timer: TxTimerInternal = .{},
    tx_thread_suspend_cleanup: ?*const fn (*TxThread, ULONG) void = null,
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

comptime {
    if (is_arm) {
        std.debug.assert(@sizeOf(TxThread) == 176);
        std.debug.assert(@sizeOf(TxMutex) == 52);
        std.debug.assert(@sizeOf(TxSemaphore) == 28);
        std.debug.assert(@sizeOf(TxEventFlagsGroup) == 36);
        std.debug.assert(@sizeOf(TxQueue) == 56);
        std.debug.assert(@sizeOf(TxTimer) == 48);
        std.debug.assert(@sizeOf(TxBytePool) == 52);
        std.debug.assert(@sizeOf(TxBlockPool) == 48);
    }
}

pub const max_sems: usize = 24;
pub const max_flags: usize = 16;
pub const max_queues: usize = 16;
pub const max_timers: usize = 16;

pub const QueueSlot = struct {
    in_use: bool = false,
    msg_words: u32 = 0,
    capacity: u32 = 0,
    enqueued: u32 = 0,
    read_idx: u32 = 0,
    write_idx: u32 = 0,
    storage: ?[*]u8 = null,
    send_wait_head: cfg_mod.ThreadId = cfg_mod.invalid_tid,
    recv_wait_head: cfg_mod.ThreadId = cfg_mod.invalid_tid,
};

pub const TimerSlot = struct {
    in_use: bool = false,
    active: bool = false,
    remaining: u32 = 0,
    reschedule: u32 = 0,
    cb: ?*const fn (ULONG) void = null,
    param: ULONG = 0,
    ptr: ?*TxTimer = null,
};

pub const ChunkHdr = extern struct {
    magic: usize,
    size: usize,
    pool: ?*TxBytePool,
    used: usize,
};

pub const chunk_magic: usize = 0x5A42_5954;
pub const min_chunk_split: usize = @sizeOf(ChunkHdr) + 16;

pub var kernel: Kernel = undefined;
pub var kernel_inited: bool = false;
pub var unused_mem: [64]u8 align(8) = @splat(0);

pub var tx_by_tid: [compat_cfg.max_threads]?*TxThread = @splat(null);
pub var wait_head_by_tid: [compat_cfg.max_threads]cfg_mod.ThreadId = @splat(cfg_mod.invalid_tid);

pub var mutex_objs: [compat_cfg.max_mutexes]rtos.Mutex(compat_cfg) = undefined;
pub var mutex_used: [compat_cfg.max_mutexes]bool = @splat(false);

pub var sem_objs: [max_sems]Sem = undefined;
pub var sem_used: [max_sems]bool = @splat(false);

pub var flag_objs: [max_flags]EvFlags = undefined;
pub var flag_used: [max_flags]bool = @splat(false);

pub var queue_objs: [max_queues]QueueSlot = @splat(.{});
pub var timer_objs: [max_timers]TimerSlot = @splat(.{});
pub var active_timer_count: u8 = 0;

pub fn setTimerActive(slot: *TimerSlot, active: bool) void {
    if (slot.active == active) return;
    slot.active = active;
    if (active) active_timer_count += 1 else active_timer_count -= 1;
}

pub var _tx_thread_current_ptr: ?*TxThread = null;
pub var _tx_thread_preempt_disable: UINT = 0;
pub var _tx_thread_system_state: ULONG = 0;
pub var _tx_timer_system_clock: ULONG = 0;
pub var _tx_timer_thread: TxThread = .{};
/// Idiomatic Zig SysTick readiness flag; updated via `setSystickReady`.
pub var systick_ready: bool = false;

pub fn isSystickReady() bool {
    return systick_ready;
}

pub fn setAppDefine(cb: ?*const fn (first_unused_memory: ?*anyopaque) void) void {
    rtos.hooks.setAppDefine(cb);
}

pub fn setSystickReady(ready: bool) void {
    systick_ready = ready;
    if (comptime rtos_options.has_fw_core) {
        @import("fw_core").time.setRtosTickHook(if (ready) &ra8_rtos_timer_tick else null);
    }
    rtos.hooks.notifySystickReady(ready);
}

comptime {
    if (is_arm) {
        Port.exportContextHandlers();
        FwOs.exportCSymbols();
    }
}

pub fn ensureInit() void {
    if (kernel_inited) return;
    kernel.initInPlace();
    Port.bind(&kernel);
    FwOs.bind(&kernel);
    Port.switch_notify_hook = &onThreadSwitch;
    kernel_inited = true;
}

pub fn resetForTest() void {
    kernel_inited = false;
    tx_by_tid = @splat(null);
    wait_head_by_tid = @splat(cfg_mod.invalid_tid);
    mutex_used = @splat(false);
    sem_used = @splat(false);
    flag_used = @splat(false);
    queue_objs = @splat(.{});
    timer_objs = @splat(.{});
    active_timer_count = 0;
    _tx_thread_current_ptr = null;
    _tx_thread_preempt_disable = 0;
    _tx_thread_system_state = 0;
    setSystickReady(false);
    _tx_timer_system_clock = 0;
    ensureInit();
}

pub fn onThreadSwitch(new_tid: cfg_mod.ThreadId) void {
    if (new_tid < compat_cfg.max_threads) {
        const tp = tx_by_tid[new_tid];
        _tx_thread_current_ptr = tp;
        if (tp) |t| t.tx_thread_run_count +%= 1;
    } else {
        _tx_thread_current_ptr = null;
    }
}

pub fn clampPriority(prio: UINT) cfg_mod.Priority {
    if (prio >= cfg_mod.prio_idle) return cfg_mod.prio_idle - 1;
    return @intCast(prio);
}

pub fn waitTicks(wait_option: ULONG) u32 {
    if (wait_option == TX_WAIT_FOREVER) return cfg_mod.wait_forever;
    if (wait_option == TX_NO_WAIT) return cfg_mod.no_wait;
    if (wait_option >= cfg_mod.wait_forever) return cfg_mod.wait_forever - 1;
    return @intCast(wait_option);
}

fn txThreadTrampoline(arg_word: usize) void {
    if (arg_word == 0) return;
    const tp: *TxThread = @ptrFromInt(arg_word);
    if (tp.tx_thread_entry) |entry_fn| {
        entry_fn(tp.tx_thread_entry_parameter);
    }
}

fn readCpuClkHz() u32 {
    return rtos.hooks.resolveCpuClkHz();
}

pub fn _tx_thread_interrupt_disable() UINT {
    return @intCast(cfg_mod.enterCritical());
}

pub fn _tx_thread_interrupt_restore(prev: UINT) void {
    cfg_mod.exitCritical(@intCast(prev));
}

pub fn _tx_thread_interrupt_control(new_posture: UINT) UINT {
    if (new_posture != 0) {
        return @intCast(cfg_mod.enterCritical());
    }
    const prev: u32 = cfg_mod.enterCritical();
    cfg_mod.exitCritical(0);
    return @intCast(prev);
}

pub fn _tx_initialize_kernel_enter() void {
    ensureInit();
    _tx_thread_system_state = 1;
    if (comptime is_arm) {
        Port.initLowLevel(readCpuClkHz(), compat_cfg.tick_hz) catch while (true) asm volatile ("wfi");
    }
    rtos.hooks.invokeAppDefine(&unused_mem);
    _tx_thread_system_state = 0;
    setSystickReady(true);
    _ = kernel.start() catch {};
    onThreadSwitch(kernel.current_tid);
    if (comptime is_arm) {
        Port.startFirstThread();
    }
}

fn advanceTimers() void {
    // Fast-path idle 1 kHz ticks: skip critical section and 128 B stack frame.
    if (@atomicLoad(u8, &active_timer_count, .monotonic) == 0) return;
    advanceTimersSlow();
}

noinline fn advanceTimersSlow() void {
    const Due = struct { cb: *const fn (ULONG) void, param: ULONG };
    var due: [max_timers]Due = undefined;
    var due_n: usize = 0;

    const irq = cfg_mod.enterCritical();
    for (&timer_objs) |*slot| {
        if (!slot.in_use or !slot.active) continue;
        if (slot.remaining > 0) slot.remaining -= 1;
        if (slot.remaining == 0) {
            if (slot.reschedule != 0) {
                slot.remaining = slot.reschedule;
            } else {
                setTimerActive(slot, false);
            }
            if (slot.ptr) |tp| {
                tp.tx_timer_internal.tx_timer_internal_remaining_ticks = slot.remaining;
            }
            if (slot.cb) |f| {
                due[due_n] = .{ .cb = f, .param = slot.param };
                due_n += 1;
            }
        } else if (slot.ptr) |tp| {
            tp.tx_timer_internal.tx_timer_internal_remaining_ticks = slot.remaining;
        }
    }
    cfg_mod.exitCritical(irq);

    for (due[0..due_n]) |d| d.cb(d.param);
}

pub fn _tx_timer_interrupt() void {
    if (!kernel_inited) return;
    _tx_timer_system_clock +%= 1;
    advanceTimers();
    if (kernel.started) kernel.tick();
}

pub fn ra8_rtos_timer_tick() void {
    _tx_timer_interrupt();
}

pub fn _tx_thread_get_system_state() ULONG {
    return _tx_thread_system_state;
}

pub fn _tx_time_get() ULONG {
    if (!kernel_inited) return 0;
    return @truncate(kernel.ticks);
}

pub fn _tx_time_set(new_time: ULONG) void {
    ensureInit();
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    kernel.ticks = @intCast(new_time);
    _tx_timer_system_clock = new_time;
}

pub fn _tx_thread_create(
    thread_opt: ?*TxThread,
    name_ptr: ?[*:0]u8,
    entry_function: ?*const fn (ULONG) void,
    entry_input: ULONG,
    stack_start: ?*anyopaque,
    stack_size: ULONG,
    priority: UINT,
    preempt_threshold: UINT,
    time_slice: ULONG,
    auto_start: UINT,
) UINT {
    ensureInit();
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    const entry_fn = entry_function orelse return TX_PTR_ERROR;
    const st_ptr = stack_start orelse return TX_PTR_ERROR;
    if (stack_size < 128) return TX_SIZE_ERROR;

    // Populate TxThread control block before auto-starting so a higher-priority
    // child created from a running thread never enters txThreadTrampoline with
    // uninitialized fields.
    tp.* = .{};
    tp.tx_thread_id = TX_THREAD_ID;
    tp.tx_thread_name = name_ptr;
    tp.tx_thread_entry = entry_fn;
    tp.tx_thread_entry_parameter = entry_input;
    tp.tx_thread_stack_start = stack_start;
    tp.tx_thread_stack_end = @ptrFromInt(@intFromPtr(st_ptr) + @as(usize, @intCast(stack_size)));
    tp.tx_thread_stack_size = stack_size;
    tp.tx_thread_priority = priority;
    tp.tx_thread_user_priority = priority;
    tp.tx_thread_preempt_threshold = preempt_threshold;
    tp.tx_thread_user_preempt_threshold = preempt_threshold;
    tp.tx_thread_time_slice = time_slice;
    tp.tx_thread_new_time_slice = time_slice;
    tp.tx_thread_state = if (auto_start == TX_AUTO_START) TX_READY else TX_SUSPENDED;
    tp.ra8_magic = RA8_MAGIC;

    const stack_bytes: [*]u8 = @ptrCast(st_ptr);
    const tid = kernel.createThread(.{
        .name = if (name_ptr) |np| std.mem.span(np) else "tx",
        .entry = &txThreadTrampoline,
        .arg = @intFromPtr(tp),
        .priority = clampPriority(priority),
        .stack = stack_bytes[0..@intCast(stack_size)],
        .time_slice_ticks = @intCast(@min(time_slice, std.math.maxInt(u32))),
        .auto_start = false,
        .use_fp = true,
    }) catch |err| {
        tp.* = .{};
        return switch (err) {
            error.OutOfSlots => TX_NO_MEMORY,
            else => TX_THREAD_ERROR,
        };
    };

    tp.ra8_tid = tid;
    tx_by_tid[tid] = tp;
    if (auto_start == TX_AUTO_START) {
        _ = kernel.resumeThread(tid) catch {};
    }
    return TX_SUCCESS;
}

pub fn _txe_thread_create(
    thread_opt: ?*TxThread,
    name_ptr: ?[*:0]u8,
    entry_function: ?*const fn (ULONG) void,
    entry_input: ULONG,
    stack_start: ?*anyopaque,
    stack_size: ULONG,
    priority: UINT,
    preempt_threshold: UINT,
    time_slice: ULONG,
    auto_start: UINT,
    cb_size: UINT,
) UINT {
    if (cb_size != @sizeOf(TxThread)) return TX_THREAD_ERROR;
    return _tx_thread_create(thread_opt, name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start);
}

pub fn _tx_thread_terminate(thread_opt: ?*TxThread) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    if (tp.ra8_magic != RA8_MAGIC or tp.tx_thread_id != TX_THREAD_ID) return TX_THREAD_ERROR;
    const tid: cfg_mod.ThreadId = @intCast(tp.ra8_tid);
    kernel.terminateThread(tid) catch return TX_THREAD_ERROR;
    tp.tx_thread_state = TX_TERMINATED;
    return TX_SUCCESS;
}

pub fn _txe_thread_terminate(thread_opt: ?*TxThread) UINT {
    return _tx_thread_terminate(thread_opt);
}

pub fn _tx_thread_delete(thread_opt: ?*TxThread) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    if (tp.ra8_magic != RA8_MAGIC or tp.tx_thread_id != TX_THREAD_ID) return TX_THREAD_ERROR;
    const tid: cfg_mod.ThreadId = @intCast(tp.ra8_tid);
    if (tid < compat_cfg.max_threads) {
        if (kernel.tcbs[tid].state != .terminated) {
            kernel.terminateThread(tid) catch {};
        }
        tx_by_tid[tid] = null;
    }
    tp.tx_thread_id = 0;
    tp.ra8_magic = 0;
    return TX_SUCCESS;
}

pub fn _txe_thread_delete(thread_opt: ?*TxThread) UINT {
    return _tx_thread_delete(thread_opt);
}

pub fn _tx_thread_identify() ?*TxThread {
    if (!kernel_inited or !kernel.started) return null;
    const tid = kernel.currentThread() orelse return null;
    return tx_by_tid[tid];
}

pub fn _tx_thread_sleep(timer_ticks: ULONG) UINT {
    if (!kernel_inited or !kernel.started) return TX_CALLER_ERROR;
    const ticks: u32 = @intCast(@min(timer_ticks, std.math.maxInt(u32)));
    kernel.sleep(ticks) catch return TX_CALLER_ERROR;
    return TX_SUCCESS;
}

pub fn _tx_thread_relinquish() void {
    if (!kernel_inited or !kernel.started) return;
    kernel.yield() catch {};
}

pub fn _tx_thread_resume(thread_opt: ?*TxThread) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    if (tp.ra8_magic != RA8_MAGIC or tp.tx_thread_id != TX_THREAD_ID) return TX_THREAD_ERROR;
    kernel.resumeThread(@intCast(tp.ra8_tid)) catch return TX_RESUME_ERROR;
    tp.tx_thread_state = TX_READY;
    return TX_SUCCESS;
}

pub fn _txe_thread_resume(thread_opt: ?*TxThread) UINT {
    return _tx_thread_resume(thread_opt);
}

pub fn _tx_thread_suspend(thread_opt: ?*TxThread) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    if (tp.ra8_magic != RA8_MAGIC or tp.tx_thread_id != TX_THREAD_ID) return TX_THREAD_ERROR;
    const prev_state = tp.tx_thread_state;
    tp.tx_thread_state = TX_SUSPENDED;
    kernel.suspendThread(@intCast(tp.ra8_tid)) catch {
        tp.tx_thread_state = prev_state;
        return TX_SUSPEND_ERROR;
    };
    return TX_SUCCESS;
}

pub fn _txe_thread_suspend(thread_opt: ?*TxThread) UINT {
    return _tx_thread_suspend(thread_opt);
}

pub fn _tx_thread_priority_change(thread_opt: ?*TxThread, new_priority: UINT, old_priority_opt: ?*UINT) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    if (tp.ra8_magic != RA8_MAGIC) return TX_THREAD_ERROR;
    if (old_priority_opt) |out| out.* = tp.tx_thread_priority;
    kernel.setPriority(@intCast(tp.ra8_tid), clampPriority(new_priority)) catch return TX_PRIORITY_ERROR;
    tp.tx_thread_priority = new_priority;
    return TX_SUCCESS;
}

pub fn _txe_thread_priority_change(thread_opt: ?*TxThread, new_priority: UINT, old_priority_opt: ?*UINT) UINT {
    return _tx_thread_priority_change(thread_opt, new_priority, old_priority_opt);
}

pub fn _tx_thread_preemption_change(thread_opt: ?*TxThread, new_threshold: UINT, old_threshold_opt: ?*UINT) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    if (old_threshold_opt) |out| out.* = tp.tx_thread_preempt_threshold;
    tp.tx_thread_preempt_threshold = new_threshold;
    return TX_SUCCESS;
}

pub fn _txe_thread_preemption_change(thread_opt: ?*TxThread, new_threshold: UINT, old_threshold_opt: ?*UINT) UINT {
    return _tx_thread_preemption_change(thread_opt, new_threshold, old_threshold_opt);
}

pub fn _tx_thread_time_slice_change(thread_opt: ?*TxThread, new_slice: ULONG, old_slice_opt: ?*ULONG) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    if (tp.ra8_magic != RA8_MAGIC or tp.tx_thread_id != TX_THREAD_ID) return TX_THREAD_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (old_slice_opt) |out| out.* = tp.tx_thread_time_slice;
    tp.tx_thread_time_slice = new_slice;
    tp.tx_thread_new_time_slice = new_slice;
    const tid: cfg_mod.ThreadId = @intCast(tp.ra8_tid);
    if (tid < compat_cfg.max_threads) {
        const clamped: u32 = @intCast(@min(new_slice, std.math.maxInt(u32)));
        kernel.tcbs[tid].time_slice_ticks = clamped;
        kernel.tcbs[tid].slice_remaining = clamped;
    }
    return TX_SUCCESS;
}

pub fn _tx_thread_info_get(
    thread_opt: ?*TxThread,
    name: ?*?[*]u8,
    state: ?*UINT,
    run_count: ?*ULONG,
    priority: ?*UINT,
    preempt_threshold: ?*UINT,
    time_slice: ?*ULONG,
    next_thread: ?*?*TxThread,
    next_suspended_thread: ?*?*TxThread,
) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    if (tp.ra8_magic != RA8_MAGIC) return TX_THREAD_ERROR;
    if (name) |p| p.* = tp.tx_thread_name;
    if (state) |p| p.* = tp.tx_thread_state;
    if (run_count) |p| p.* = tp.tx_thread_run_count;
    if (priority) |p| p.* = tp.tx_thread_priority;
    if (preempt_threshold) |p| p.* = tp.tx_thread_preempt_threshold;
    if (time_slice) |p| p.* = tp.tx_thread_time_slice;
    if (next_thread) |p| p.* = tp.tx_thread_created_next;
    if (next_suspended_thread) |p| p.* = tp.tx_thread_suspended_next;
    return TX_SUCCESS;
}

pub fn _txe_thread_info_get(
    thread_opt: ?*TxThread,
    name: ?*?[*]u8,
    state: ?*UINT,
    run_count: ?*ULONG,
    priority: ?*UINT,
    preempt_threshold: ?*UINT,
    time_slice: ?*ULONG,
    next_thread: ?*?*TxThread,
    next_suspended_thread: ?*?*TxThread,
) UINT {
    return _tx_thread_info_get(thread_opt, name, state, run_count, priority, preempt_threshold, time_slice, next_thread, next_suspended_thread);
}

pub fn _tx_thread_reset(thread_opt: ?*TxThread) UINT {
    _ = thread_opt;
    return TX_SUCCESS;
}

pub fn _txe_thread_reset(thread_opt: ?*TxThread) UINT {
    return _tx_thread_reset(thread_opt);
}

pub fn _tx_thread_wait_abort(thread_opt: ?*TxThread) UINT {
    const tp = thread_opt orelse return TX_THREAD_ERROR;
    if (tp.ra8_magic != RA8_MAGIC) return TX_THREAD_ERROR;
    const tid: cfg_mod.ThreadId = @intCast(tp.ra8_tid);
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (tp.tx_thread_suspend_cleanup) |cleanup| {
        const seq = tp.ra8_suspend_seq;
        cfg_mod.exitCritical(irq);
        cleanup(tp, seq);
        _ = cfg_mod.enterCritical();
    }
    if (tid < compat_cfg.max_threads) {
        kernel.abortWait(tid) catch {
            kernel.wakeSpecificFrom(&wait_head_by_tid[tid], tid, .aborted);
        };
    }
    return TX_SUCCESS;
}

pub fn _txe_thread_wait_abort(thread_opt: ?*TxThread) UINT {
    return _tx_thread_wait_abort(thread_opt);
}

pub fn _tx_thread_system_suspend(thread_opt: ?*TxThread) void {
    const tp = thread_opt orelse return;
    const tid: cfg_mod.ThreadId = @intCast(tp.ra8_tid);
    const irq = cfg_mod.enterCritical();
    if (_tx_thread_preempt_disable > 0) _tx_thread_preempt_disable -= 1;
    if (tp.tx_thread_suspending == 0) {
        cfg_mod.exitCritical(irq);
        return;
    }
    tp.tx_thread_suspending = 0;
    const ticks = waitTicks(tp.tx_thread_timer.tx_timer_internal_remaining_ticks);
    if (ticks == cfg_mod.no_wait or irq != 0) {
        cfg_mod.exitCritical(irq);
        if (tp.tx_thread_suspend_cleanup) |cleanup| {
            cleanup(tp, tp.ra8_suspend_seq);
        }
        return;
    }
    tp.ra8_suspend_seq +%= 1;
    const seq = tp.ra8_suspend_seq;
    wait_head_by_tid[tid] = cfg_mod.invalid_tid;
    kernel.blockCurrentOn(.blocked_event_flags, &wait_head_by_tid[tid], ticks) catch {
        cfg_mod.exitCritical(irq);
        return;
    };
    cfg_mod.exitCritical(irq);
    const wr = kernel.tcbs[tid].wait_result;
    if (wr == .timed_out or wr == .aborted) {
        if (tp.tx_thread_suspend_cleanup) |cleanup| {
            cleanup(tp, seq);
        }
    }
}

pub fn _tx_thread_system_resume(thread_opt: ?*TxThread) void {
    const tp = thread_opt orelse return;
    const tid: cfg_mod.ThreadId = @intCast(tp.ra8_tid);
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    tp.tx_thread_suspending = 0;
    tp.tx_thread_state = TX_READY;
    if (tid < compat_cfg.max_threads) {
        if (kernel.tcbs[tid].state == .suspended) {
            kernel.resumeThread(tid) catch {};
        } else {
            kernel.wakeSpecificFrom(&wait_head_by_tid[tid], tid, .ok);
        }
    }
}

pub fn _tx_thread_system_preempt_check() void {}

pub fn _tx_thread_timeout(_: ULONG) void {}

const sync_impl = @import("runtime_sync.zig");
const pool_impl = @import("runtime_pool.zig");

comptime {
    _ = sync_impl;
    _ = pool_impl;
}

pub const _txe_mutex_create = sync_impl._txe_mutex_create;
pub const _tx_mutex_delete = sync_impl._tx_mutex_delete;
pub const _tx_mutex_get = sync_impl._tx_mutex_get;
pub const _tx_mutex_put = sync_impl._tx_mutex_put;
pub const _txe_semaphore_create = sync_impl._txe_semaphore_create;
pub const _tx_semaphore_delete = sync_impl._tx_semaphore_delete;
pub const _tx_semaphore_get = sync_impl._tx_semaphore_get;
pub const _tx_semaphore_ceiling_put = sync_impl._tx_semaphore_ceiling_put;
pub const _tx_semaphore_info_get = sync_impl._tx_semaphore_info_get;
pub const _txe_event_flags_create = sync_impl._txe_event_flags_create;
pub const _tx_event_flags_delete = sync_impl._tx_event_flags_delete;
pub const _tx_event_flags_set = sync_impl._tx_event_flags_set;
pub const _tx_event_flags_get = sync_impl._tx_event_flags_get;
pub const _txe_queue_create = sync_impl._txe_queue_create;
pub const _tx_queue_delete = sync_impl._tx_queue_delete;
pub const _tx_queue_send = sync_impl._tx_queue_send;
pub const _tx_queue_front_send = sync_impl._tx_queue_front_send;
pub const _tx_queue_receive = sync_impl._tx_queue_receive;
pub const _tx_queue_flush = sync_impl._tx_queue_flush;
pub const _txe_timer_create = sync_impl._txe_timer_create;
pub const _tx_timer_delete = sync_impl._tx_timer_delete;
pub const _tx_timer_deactivate = sync_impl._tx_timer_deactivate;
pub const _txe_byte_pool_create = pool_impl._txe_byte_pool_create;
pub const _tx_byte_pool_delete = pool_impl._tx_byte_pool_delete;
pub const _tx_byte_allocate = pool_impl._tx_byte_allocate;
pub const _tx_byte_release = pool_impl._tx_byte_release;
pub const _txe_block_pool_create = pool_impl._txe_block_pool_create;
pub const _tx_block_pool_delete = pool_impl._tx_block_pool_delete;
pub const _tx_block_allocate = pool_impl._tx_block_allocate;
pub const _tx_block_release = pool_impl._tx_block_release;

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const tx = @import("runtime.zig");

    test "rtos_runtime mutex recursive pre-scheduler and started" {
        tx.resetForTest();
        var m: tx.TxMutex = .{};
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_mutex_create(&m, null, 1, @sizeOf(tx.TxMutex)));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_mutex_get(&m, tx.TX_WAIT_FOREVER));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_mutex_get(&m, tx.TX_WAIT_FOREVER));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_mutex_put(&m));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_mutex_put(&m));
        try std.testing.expectEqual(tx.TX_NOT_OWNED, tx._tx_mutex_put(&m));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_mutex_delete(&m));
    }

    test "rtos_runtime semaphore ceiling put and info" {
        tx.resetForTest();
        var s: tx.TxSemaphore = .{};
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_semaphore_create(&s, null, 1, @sizeOf(tx.TxSemaphore)));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_semaphore_ceiling_put(&s, 2));
        var cur: tx.ULONG = 0;
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_semaphore_info_get(&s, null, &cur, null, null, null));
        try std.testing.expectEqual(@as(tx.ULONG, 2), cur);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_semaphore_ceiling_put(&s, 2));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_semaphore_info_get(&s, null, &cur, null, null, null));
        try std.testing.expectEqual(@as(tx.ULONG, 2), cur);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_semaphore_get(&s, tx.TX_NO_WAIT));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_semaphore_get(&s, tx.TX_NO_WAIT));
        try std.testing.expectEqual(tx.TX_NO_INSTANCE, tx._tx_semaphore_get(&s, tx.TX_NO_WAIT));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_semaphore_delete(&s));
    }

    test "rtos_runtime event flags AND/OR set/clear" {
        tx.resetForTest();
        var g: tx.TxEventFlagsGroup = .{};
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_event_flags_create(&g, null, @sizeOf(tx.TxEventFlagsGroup)));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_event_flags_set(&g, 0x05, tx.TX_OR));
        var actual: tx.ULONG = 0;
        try std.testing.expectEqual(tx.TX_NO_EVENTS, tx._tx_event_flags_get(&g, 0x03, tx.TX_AND_CLEAR, &actual, tx.TX_NO_WAIT));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_event_flags_get(&g, 0x05, tx.TX_AND_CLEAR, &actual, tx.TX_NO_WAIT));
        try std.testing.expectEqual(@as(tx.ULONG, 0x05), actual);
        try std.testing.expectEqual(tx.TX_NO_EVENTS, tx._tx_event_flags_get(&g, 0x01, tx.TX_OR, &actual, tx.TX_NO_WAIT));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_event_flags_set(&g, 0x0F, tx.TX_OR));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_event_flags_set(&g, 0x03, tx.TX_AND));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_event_flags_get(&g, 0x03, tx.TX_AND, &actual, tx.TX_NO_WAIT));
        try std.testing.expectEqual(@as(tx.ULONG, 0x03), actual);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_event_flags_delete(&g));
    }

    test "rtos_runtime queue send front_send receive flush" {
        tx.resetForTest();
        var q: tx.TxQueue = .{};
        var buf: [6]tx.ULONG = @splat(0);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_queue_create(&q, null, 2, &buf, @sizeOf(@TypeOf(buf)), @sizeOf(tx.TxQueue)));

        var m1: [2]tx.ULONG = .{ 11, 22 };
        var m2: [2]tx.ULONG = .{ 33, 44 };
        var m3: [2]tx.ULONG = .{ 55, 66 };
        var m4: [2]tx.ULONG = .{ 77, 88 };
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_send(&q, &m1, tx.TX_NO_WAIT));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_send(&q, &m2, tx.TX_NO_WAIT));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_front_send(&q, &m3, tx.TX_NO_WAIT));
        try std.testing.expectEqual(tx.TX_QUEUE_FULL, tx._tx_queue_send(&q, &m4, tx.TX_NO_WAIT));

        var out: [2]tx.ULONG = .{ 0, 0 };
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_receive(&q, &out, tx.TX_NO_WAIT));
        try std.testing.expectEqualSlices(tx.ULONG, &m3, &out);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_receive(&q, &out, tx.TX_NO_WAIT));
        try std.testing.expectEqualSlices(tx.ULONG, &m1, &out);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_flush(&q));
        try std.testing.expectEqual(tx.TX_QUEUE_EMPTY, tx._tx_queue_receive(&q, &out, tx.TX_NO_WAIT));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_delete(&q));
    }

    var timer_hits: u32 = 0;
    fn onTestTimer(arg: tx.ULONG) void {
        timer_hits += @intCast(arg);
    }

    test "rtos_runtime timers periodic and deactivate" {
        tx.resetForTest();
        timer_hits = 0;
        var t: tx.TxTimer = .{};
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_timer_create(&t, null, &onTestTimer, 2, 3, 2, tx.TX_AUTO_ACTIVATE, @sizeOf(tx.TxTimer)));
        tx._tx_timer_interrupt();
        tx._tx_timer_interrupt();
        try std.testing.expectEqual(@as(u32, 0), timer_hits);
        tx._tx_timer_interrupt();
        try std.testing.expectEqual(@as(u32, 2), timer_hits);
        tx._tx_timer_interrupt();
        tx._tx_timer_interrupt();
        try std.testing.expectEqual(@as(u32, 4), timer_hits);
        try std.testing.expectEqual(@as(u8, 1), tx.active_timer_count);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_timer_deactivate(&t));
        try std.testing.expectEqual(@as(u8, 0), tx.active_timer_count);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_timer_deactivate(&t));
        try std.testing.expectEqual(@as(u8, 0), tx.active_timer_count);
        tx._tx_timer_interrupt();
        tx._tx_timer_interrupt();
        try std.testing.expectEqual(@as(u32, 4), timer_hits);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_timer_delete(&t));

        var oneshot: tx.TxTimer = .{};
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_timer_create(&oneshot, null, &onTestTimer, 7, 1, 0, tx.TX_NO_ACTIVATE, @sizeOf(tx.TxTimer)));
        try std.testing.expectEqual(@as(u8, 0), tx.active_timer_count);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx.sync_impl._tx_timer_activate(&oneshot));
        try std.testing.expectEqual(@as(u8, 1), tx.active_timer_count);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx.sync_impl._tx_timer_activate(&oneshot));
        try std.testing.expectEqual(@as(u8, 1), tx.active_timer_count);
        tx._tx_timer_interrupt();
        try std.testing.expectEqual(@as(u32, 11), timer_hits);
        try std.testing.expectEqual(@as(u8, 0), tx.active_timer_count);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_timer_delete(&oneshot));
        try std.testing.expectEqual(@as(u8, 0), tx.active_timer_count);
    }

    test "rtos_runtime byte pool coalesce and block pool" {
        tx.resetForTest();
        var heap: [2048]u8 align(16) = @splat(0);
        var bp: tx.TxBytePool = .{};
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_byte_pool_create(&bp, null, &heap, heap.len, @sizeOf(tx.TxBytePool)));

        var p1: ?*anyopaque = null;
        var p2: ?*anyopaque = null;
        var p3: ?*anyopaque = null;
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_byte_allocate(&bp, &p1, 512, tx.TX_NO_WAIT));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_byte_allocate(&bp, &p2, 512, tx.TX_NO_WAIT));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_byte_release(p1));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_byte_release(p2));
        // Re-allocating 1024 requires coalescing p1+p2.
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_byte_allocate(&bp, &p3, 1024, tx.TX_NO_WAIT));
        try std.testing.expect(p3 != null);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_byte_release(p3));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_byte_pool_delete(&bp));

        var blk_mem: [512]u8 align(16) = @splat(0);
        var blkp: tx.TxBlockPool = .{};
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_block_pool_create(&blkp, null, 32, &blk_mem, blk_mem.len, @sizeOf(tx.TxBlockPool)));
        var b1: ?*anyopaque = null;
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_block_allocate(&blkp, &b1, tx.TX_NO_WAIT));
        try std.testing.expect(b1 != null);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_block_release(b1));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_block_pool_delete(&blkp));
    }

    test "rtos_runtime rejects busy mutex delete, unaligned byte release, and unaligned queue buffers" {
        tx.resetForTest();
        var stack: [512]u8 align(8) = @splat(0);
        var th: tx.TxThread = .{};
        const dummyEntry = struct {
            fn run(_: tx.ULONG) void {}
        }.run;
        try std.testing.expectEqual(
            tx.TX_SUCCESS,
            tx._tx_thread_create(&th, null, &dummyEntry, 0, &stack, stack.len, 10, 10, 4, tx.TX_AUTO_START),
        );
        _ = try tx.kernel.start();
        tx.onThreadSwitch(tx.kernel.current_tid);

        // Busy mutex delete must fail with TX_DELETE_ERROR rather than leaking kernel slot.
        var m: tx.TxMutex = .{};
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_mutex_create(&m, null, 1, @sizeOf(tx.TxMutex)));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_mutex_get(&m, tx.TX_NO_WAIT));
        try std.testing.expectEqual(tx.TX_DELETE_ERROR, tx._tx_mutex_delete(&m));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_mutex_put(&m));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_mutex_delete(&m));

        // Time slice change propagates to kernel TCB.
        var old_slice: tx.ULONG = 0;
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_thread_time_slice_change(&th, 9, &old_slice));
        try std.testing.expectEqual(@as(tx.ULONG, 4), old_slice);
        try std.testing.expectEqual(@as(u32, 9), tx.kernel.tcbs[@intCast(th.ra8_tid)].time_slice_ticks);

        // Unaligned byte release must return TX_PTR_ERROR without alignment panic.
        var raw_bytes: [64]u8 align(16) = @splat(0);
        try std.testing.expectEqual(tx.TX_PTR_ERROR, tx._tx_byte_release(&raw_bytes[33]));

        // Unaligned queue send/receive buffers must copy safely without @alignCast panic.
        var q: tx.TxQueue = .{};
        var q_storage: [4 * @sizeOf(tx.ULONG) + 3]u8 = @splat(0);
        try std.testing.expectEqual(
            tx.TX_SUCCESS,
            tx._txe_queue_create(&q, null, 1, &q_storage[1], 4 * @sizeOf(tx.ULONG), @sizeOf(tx.TxQueue)),
        );
        var src_bytes: [@sizeOf(tx.ULONG) + 1]u8 = @splat(0x5A);
        var dst_bytes: [@sizeOf(tx.ULONG) + 1]u8 = @splat(0);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_send(&q, &src_bytes[1], tx.TX_NO_WAIT));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_receive(&q, &dst_bytes[1], tx.TX_NO_WAIT));
        try std.testing.expectEqualSlices(u8, src_bytes[1..], dst_bytes[1..]);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_delete(&q));

        // Full-width ULONG mask in event flags must truncate safely on 64-bit host.
        var ev: tx.TxEventFlagsGroup = .{};
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_event_flags_create(&ev, null, @sizeOf(tx.TxEventFlagsGroup)));
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_event_flags_set(&ev, ~@as(tx.ULONG, 0), tx.TX_OR));
        var got_flags: tx.ULONG = 0;
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_event_flags_get(&ev, ~@as(tx.ULONG, 0), tx.TX_AND_CLEAR, &got_flags, tx.TX_NO_WAIT));
        try std.testing.expectEqual(@as(tx.ULONG, 0xFFFF_FFFF), got_flags);
        try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_event_flags_delete(&ev));
    }

    test "rtos_runtime dispatches RtosHooks and tracks systick_ready bool" {
        const Probe = struct {
            var app_defined: bool = false;
            var ready_events: u32 = 0;
            var tick_events: u32 = 0;
            var usb_events: u32 = 0;
            fn onApp(_: *anyopaque) void {
                app_defined = true;
            }
            fn onReady(ready: bool) void {
                if (ready) ready_events += 1;
            }
            fn onTick() void {
                tick_events += 1;
            }
            fn onUsb() void {
                usb_events += 1;
            }
            fn readClk() u32 {
                return 240_000_000;
            }
        };

        tx.resetForTest();
        rtos.hooks.reset();
        defer rtos.hooks.reset();

        try std.testing.expect(!tx.isSystickReady());

        rtos.hooks.set(.{
            .on_app_define = &Probe.onApp,
            .on_systick_ready = &Probe.onReady,
            .on_tick = &Probe.onTick,
            .on_usb_irq_reenable = &Probe.onUsb,
            .read_cpu_clk_hz = &Probe.readClk,
        });

        try std.testing.expectEqual(@as(u32, 240_000_000), rtos.hooks.resolveCpuClkHz());
        tx._tx_initialize_kernel_enter();
        try std.testing.expect(Probe.app_defined);
        try std.testing.expect(tx.isSystickReady());
        try std.testing.expectEqual(@as(u32, 1), Probe.ready_events);

        tx.Port.systickHandler();
        try std.testing.expectEqual(@as(u32, 1), Probe.tick_events);
        try std.testing.expectEqual(@as(u32, 1), Probe.usb_events);
    }
};

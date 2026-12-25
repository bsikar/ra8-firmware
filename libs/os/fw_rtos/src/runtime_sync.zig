//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ThreadX C-ABI compatibility sync, queue, and timer primitives (`rtos_runtime`).

const root = @import("runtime.zig");
const EvFlags = root.EvFlags;
const QueueSlot = root.QueueSlot;
const RA8_MAGIC = root.RA8_MAGIC;
const Sem = root.Sem;
const TX_AND = root.TX_AND;
const TX_AND_CLEAR = root.TX_AND_CLEAR;
const TX_AUTO_ACTIVATE = root.TX_AUTO_ACTIVATE;
const TX_DELETE_ERROR = root.TX_DELETE_ERROR;
const TX_EVENT_FLAGS_ID = root.TX_EVENT_FLAGS_ID;
const TX_GROUP_ERROR = root.TX_GROUP_ERROR;
const TX_MUTEX_ERROR = root.TX_MUTEX_ERROR;
const TX_MUTEX_ID = root.TX_MUTEX_ID;
const TX_NOT_AVAILABLE = root.TX_NOT_AVAILABLE;
const TX_NOT_OWNED = root.TX_NOT_OWNED;
const TX_NO_EVENTS = root.TX_NO_EVENTS;
const TX_NO_INSTANCE = root.TX_NO_INSTANCE;
const TX_NO_MEMORY = root.TX_NO_MEMORY;
const TX_NO_WAIT = root.TX_NO_WAIT;
const TX_OPTION_ERROR = root.TX_OPTION_ERROR;
const TX_OR = root.TX_OR;
const TX_OR_CLEAR = root.TX_OR_CLEAR;
const TX_PTR_ERROR = root.TX_PTR_ERROR;
const TX_QUEUE_EMPTY = root.TX_QUEUE_EMPTY;
const TX_QUEUE_ERROR = root.TX_QUEUE_ERROR;
const TX_QUEUE_FULL = root.TX_QUEUE_FULL;
const TX_QUEUE_ID = root.TX_QUEUE_ID;
const TX_SEMAPHORE_ERROR = root.TX_SEMAPHORE_ERROR;
const TX_SEMAPHORE_ID = root.TX_SEMAPHORE_ID;
const TX_SIZE_ERROR = root.TX_SIZE_ERROR;
const TX_SUCCESS = root.TX_SUCCESS;
const TX_TIMER_ERROR = root.TX_TIMER_ERROR;
const TX_TIMER_ID = root.TX_TIMER_ID;
const TX_WAIT_ABORTED = root.TX_WAIT_ABORTED;
const TxEventFlagsGroup = root.TxEventFlagsGroup;
const TxMutex = root.TxMutex;
const TxQueue = root.TxQueue;
const TxSemaphore = root.TxSemaphore;
const TxThread = root.TxThread;
const TxTimer = root.TxTimer;
const UINT = root.UINT;
const ULONG = root.ULONG;
const cfg_mod = root.cfg_mod;
const compat_cfg = root.compat_cfg;
const ensureInit = root.ensureInit;
const max_flags = root.max_flags;
const max_queues = root.max_queues;
const max_sems = root.max_sems;
const max_timers = root.max_timers;
const rtos = root.rtos;
const std = root.std;
const waitTicks = root.waitTicks;

// Mutexes

fn mutexValid(mp: *TxMutex) bool {
    return mp.tx_mutex_id == TX_MUTEX_ID and
        mp.ra8_slot < compat_cfg.max_mutexes and
        root.s_mutex_used[mp.ra8_slot];
}

fn syncMutexFields(mp: *TxMutex, idx: usize) void {
    const slot = &root.s_kernel.mutexes[root.s_mutex_objs[idx].id];
    mp.tx_mutex_ownership_count = slot.lock_count;
    mp.tx_mutex_owner = if (slot.owner < compat_cfg.max_threads) root.s_tx_by_tid[slot.owner] else null;
}

pub export fn _tx_mutex_create(
    mutex_opt: ?*TxMutex,
    name_ptr: ?[*:0]u8,
    inherit: UINT,
) callconv(.c) UINT {
    ensureInit();
    const mp = mutex_opt orelse return TX_MUTEX_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);

    var found: ?usize = null;
    for (&root.s_mutex_used, 0..) |*used, i| {
        if (!used.*) {
            root.s_mutex_objs[i] = rtos.Mutex(compat_cfg).init(&root.s_kernel, true) catch |err| {
                return if (err == error.OutOfSlots) TX_NO_MEMORY else TX_MUTEX_ERROR;
            };
            used.* = true;
            found = i;
            break;
        }
    }
    const idx = found orelse return TX_NO_MEMORY;

    mp.* = .{};
    mp.tx_mutex_id = TX_MUTEX_ID;
    mp.tx_mutex_name = name_ptr;
    mp.tx_mutex_inherit = inherit;
    mp.ra8_slot = @intCast(idx);
    return TX_SUCCESS;
}

pub export fn _txe_mutex_create(
    mutex_opt: ?*TxMutex,
    name_ptr: ?[*:0]u8,
    inherit: UINT,
    mutex_cb_size: UINT,
) callconv(.c) UINT {
    if (mutex_cb_size != @sizeOf(TxMutex)) return TX_MUTEX_ERROR;
    return _tx_mutex_create(mutex_opt, name_ptr, inherit);
}

pub export fn _tx_mutex_delete(mutex_opt: ?*TxMutex) callconv(.c) UINT {
    const mp = mutex_opt orelse return TX_MUTEX_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (!mutexValid(mp)) return TX_MUTEX_ERROR;
    const idx: usize = @intCast(mp.ra8_slot);
    root.s_mutex_objs[idx].deinit() catch return TX_DELETE_ERROR;
    root.s_mutex_used[idx] = false;
    mp.tx_mutex_id = 0;
    mp.tx_mutex_ownership_count = 0;
    mp.tx_mutex_owner = null;
    return TX_SUCCESS;
}

pub fn _txe_mutex_delete(mutex_opt: ?*TxMutex) callconv(.c) UINT {
    return _tx_mutex_delete(mutex_opt);
}

pub export fn _tx_mutex_get(mutex_opt: ?*TxMutex, wait_option: ULONG) callconv(.c) UINT {
    const mp = mutex_opt orelse return TX_MUTEX_ERROR;
    if (!mutexValid(mp)) return TX_MUTEX_ERROR;
    if (!root.s_kernel.started or root.s_kernel.currentThread() == null) {
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        mp.tx_mutex_ownership_count += 1;
        mp.tx_mutex_owner = root._tx_thread_current_ptr;
        return TX_SUCCESS;
    }
    const idx: usize = @intCast(mp.ra8_slot);
    root.s_mutex_objs[idx].lock(waitTicks(wait_option)) catch |err| return switch (err) {
        error.WouldBlock, error.TimedOut => TX_NOT_AVAILABLE,
        error.WaitAborted => TX_WAIT_ABORTED,
        else => TX_MUTEX_ERROR,
    };
    syncMutexFields(mp, idx);
    return TX_SUCCESS;
}

pub export fn _txe_mutex_get(mutex_opt: ?*TxMutex, wait_option: ULONG) callconv(.c) UINT {
    return _tx_mutex_get(mutex_opt, wait_option);
}

pub export fn _tx_mutex_put(mutex_opt: ?*TxMutex) callconv(.c) UINT {
    const mp = mutex_opt orelse return TX_MUTEX_ERROR;
    if (!mutexValid(mp)) return TX_MUTEX_ERROR;
    if (!root.s_kernel.started or root.s_kernel.currentThread() == null) {
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        if (mp.tx_mutex_ownership_count == 0) return TX_NOT_OWNED;
        mp.tx_mutex_ownership_count -= 1;
        if (mp.tx_mutex_ownership_count == 0) mp.tx_mutex_owner = null;
        return TX_SUCCESS;
    }
    const idx: usize = @intCast(mp.ra8_slot);
    root.s_mutex_objs[idx].unlock() catch |err| return switch (err) {
        error.NotOwner => TX_NOT_OWNED,
        else => TX_MUTEX_ERROR,
    };
    syncMutexFields(mp, idx);
    return TX_SUCCESS;
}

pub export fn _txe_mutex_put(mutex_opt: ?*TxMutex) callconv(.c) UINT {
    return _tx_mutex_put(mutex_opt);
}

pub fn _tx_mutex_info_get(
    mutex_opt: ?*TxMutex,
    name: ?*?[*:0]u8,
    count: ?*ULONG,
    owner: ?*?*TxThread,
    first_suspended: ?*?*TxThread,
    suspended_count: ?*ULONG,
    next_mutex: ?*?*TxMutex,
) callconv(.c) UINT {
    const mp = mutex_opt orelse return TX_MUTEX_ERROR;
    if (!mutexValid(mp)) return TX_MUTEX_ERROR;
    const idx: usize = @intCast(mp.ra8_slot);
    syncMutexFields(mp, idx);
    if (name) |p| p.* = if (mp.tx_mutex_name) |n| @ptrCast(n) else null;
    if (count) |p| p.* = mp.tx_mutex_ownership_count;
    if (owner) |p| p.* = mp.tx_mutex_owner;
    if (first_suspended) |p| p.* = null;
    if (suspended_count) |p| p.* = 0;
    if (next_mutex) |p| p.* = mp.tx_mutex_created_next;
    return TX_SUCCESS;
}

pub fn _tx_mutex_prioritize(mutex_opt: ?*TxMutex) callconv(.c) UINT {
    const mp = mutex_opt orelse return TX_MUTEX_ERROR;
    return if (mutexValid(mp)) TX_SUCCESS else TX_MUTEX_ERROR;
}

// Semaphores

fn semValid(sp: *TxSemaphore) bool {
    return sp.tx_semaphore_id == TX_SEMAPHORE_ID and
        sp.ra8_magic == RA8_MAGIC and
        sp.ra8_slot < max_sems and
        root.s_sem_used[sp.ra8_slot];
}

pub export fn _tx_semaphore_create(
    sem_opt: ?*TxSemaphore,
    name_ptr: ?[*:0]u8,
    initial_count: ULONG,
) callconv(.c) UINT {
    ensureInit();
    const sp = sem_opt orelse return TX_SEMAPHORE_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);

    const init_u32 = std.math.cast(u32, initial_count) orelse return TX_SEMAPHORE_ERROR;
    var found: ?usize = null;
    for (&root.s_sem_used, 0..) |*used, i| {
        if (!used.*) {
            root.s_sem_objs[i] = Sem.init(&root.s_kernel, init_u32, std.math.maxInt(u32)) catch return TX_SEMAPHORE_ERROR;
            used.* = true;
            found = i;
            break;
        }
    }
    const idx = found orelse return TX_NO_MEMORY;

    sp.* = .{};
    sp.tx_semaphore_id = TX_SEMAPHORE_ID;
    sp.tx_semaphore_name = name_ptr;
    sp.tx_semaphore_count = initial_count;
    sp.ra8_slot = @intCast(idx);
    sp.ra8_magic = RA8_MAGIC;
    return TX_SUCCESS;
}

pub export fn _txe_semaphore_create(
    sem_opt: ?*TxSemaphore,
    name_ptr: ?[*:0]u8,
    initial_count: ULONG,
    sem_cb_size: UINT,
) callconv(.c) UINT {
    if (sem_cb_size != @sizeOf(TxSemaphore)) return TX_SEMAPHORE_ERROR;
    return _tx_semaphore_create(sem_opt, name_ptr, initial_count);
}

pub export fn _tx_semaphore_delete(sem_opt: ?*TxSemaphore) callconv(.c) UINT {
    const sp = sem_opt orelse return TX_SEMAPHORE_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (!semValid(sp)) return TX_SEMAPHORE_ERROR;
    const idx: usize = @intCast(sp.ra8_slot);
    root.s_sem_objs[idx].deinit() catch return TX_DELETE_ERROR;
    root.s_sem_used[idx] = false;
    sp.tx_semaphore_id = 0;
    sp.ra8_magic = 0;
    return TX_SUCCESS;
}

pub fn _txe_semaphore_delete(sem_opt: ?*TxSemaphore) callconv(.c) UINT {
    return _tx_semaphore_delete(sem_opt);
}

pub export fn _tx_semaphore_get(sem_opt: ?*TxSemaphore, wait_option: ULONG) callconv(.c) UINT {
    const sp = sem_opt orelse return TX_SEMAPHORE_ERROR;
    if (!semValid(sp)) return TX_SEMAPHORE_ERROR;
    const idx: usize = @intCast(sp.ra8_slot);

    if (!root.s_kernel.started or root.s_kernel.currentThread() == null or wait_option == TX_NO_WAIT) {
        root.s_sem_objs[idx].tryAcquire() catch return TX_NO_INSTANCE;
        sp.tx_semaphore_count = root.s_sem_objs[idx].count();
        return TX_SUCCESS;
    }

    root.s_sem_objs[idx].acquire(waitTicks(wait_option)) catch |err| return switch (err) {
        error.WouldBlock, error.TimedOut => TX_NO_INSTANCE,
        error.WaitAborted => TX_WAIT_ABORTED,
        else => TX_SEMAPHORE_ERROR,
    };
    sp.tx_semaphore_count = root.s_sem_objs[idx].count();
    return TX_SUCCESS;
}

pub export fn _txe_semaphore_get(sem_opt: ?*TxSemaphore, wait_option: ULONG) callconv(.c) UINT {
    return _tx_semaphore_get(sem_opt, wait_option);
}

pub export fn _tx_semaphore_put(sem_opt: ?*TxSemaphore) callconv(.c) UINT {
    const sp = sem_opt orelse return TX_SEMAPHORE_ERROR;
    if (!semValid(sp)) return TX_SEMAPHORE_ERROR;
    const idx: usize = @intCast(sp.ra8_slot);
    root.s_sem_objs[idx].release() catch return TX_SEMAPHORE_ERROR;
    sp.tx_semaphore_count = root.s_sem_objs[idx].count();
    return TX_SUCCESS;
}

pub export fn _txe_semaphore_put(sem_opt: ?*TxSemaphore) callconv(.c) UINT {
    return _tx_semaphore_put(sem_opt);
}

pub fn _tx_semaphore_ceiling_put(sem_opt: ?*TxSemaphore, ceiling: ULONG) callconv(.c) UINT {
    const sp = sem_opt orelse return TX_SEMAPHORE_ERROR;
    if (!semValid(sp)) return TX_SEMAPHORE_ERROR;
    const idx: usize = @intCast(sp.ra8_slot);
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (root.s_sem_objs[idx].wait_head == cfg_mod.invalid_tid and root.s_sem_objs[idx].count_val >= ceiling) {
        return TX_SUCCESS;
    }
    root.s_sem_objs[idx].release() catch return TX_SEMAPHORE_ERROR;
    sp.tx_semaphore_count = root.s_sem_objs[idx].count();
    return TX_SUCCESS;
}

pub export fn _tx_semaphore_info_get(
    sem_opt: ?*TxSemaphore,
    name: ?*?[*:0]u8,
    current_value: ?*ULONG,
    first_suspended: ?*?*TxThread,
    suspended_count: ?*ULONG,
    next_semaphore: ?*?*TxSemaphore,
) callconv(.c) UINT {
    const sp = sem_opt orelse return TX_SEMAPHORE_ERROR;
    if (!semValid(sp)) return TX_SEMAPHORE_ERROR;
    const idx: usize = @intCast(sp.ra8_slot);
    if (name) |p| p.* = sp.tx_semaphore_name;
    if (current_value) |p| p.* = root.s_sem_objs[idx].count();
    if (first_suspended) |p| p.* = null;
    if (suspended_count) |p| p.* = 0;
    if (next_semaphore) |p| p.* = null;
    return TX_SUCCESS;
}

pub fn _txe_semaphore_info_get(
    sem_opt: ?*TxSemaphore,
    name: ?*?[*:0]u8,
    current_value: ?*ULONG,
    first_suspended: ?*?*TxThread,
    suspended_count: ?*ULONG,
    next_semaphore: ?*?*TxSemaphore,
) callconv(.c) UINT {
    return _tx_semaphore_info_get(sem_opt, name, current_value, first_suspended, suspended_count, next_semaphore);
}

pub fn _tx_semaphore_prioritize(sem_opt: ?*TxSemaphore) callconv(.c) UINT {
    const sp = sem_opt orelse return TX_SEMAPHORE_ERROR;
    return if (semValid(sp)) TX_SUCCESS else TX_SEMAPHORE_ERROR;
}

// Event Flags

fn flagValid(gp: *TxEventFlagsGroup) bool {
    return gp.tx_event_flags_group_id == TX_EVENT_FLAGS_ID and
        gp.tx_event_flags_group_reset_search == RA8_MAGIC and
        gp.ra8_slot < max_flags and
        root.s_flag_used[gp.ra8_slot];
}

pub fn _tx_event_flags_create(
    group_opt: ?*TxEventFlagsGroup,
    name_ptr: ?[*:0]u8,
) callconv(.c) UINT {
    ensureInit();
    const gp = group_opt orelse return TX_GROUP_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);

    var found: ?usize = null;
    for (&root.s_flag_used, 0..) |*used, i| {
        if (!used.*) {
            root.s_flag_objs[i] = EvFlags.init(&root.s_kernel, 0);
            used.* = true;
            found = i;
            break;
        }
    }
    const idx = found orelse return TX_NO_MEMORY;

    gp.* = .{};
    gp.tx_event_flags_group_id = TX_EVENT_FLAGS_ID;
    gp.tx_event_flags_group_name = name_ptr;
    gp.ra8_slot = @intCast(idx);
    gp.tx_event_flags_group_reset_search = RA8_MAGIC;
    return TX_SUCCESS;
}

pub fn _txe_event_flags_create(
    group_opt: ?*TxEventFlagsGroup,
    name_ptr: ?[*:0]u8,
    group_cb_size: UINT,
) callconv(.c) UINT {
    if (group_cb_size != @sizeOf(TxEventFlagsGroup)) return TX_GROUP_ERROR;
    return _tx_event_flags_create(group_opt, name_ptr);
}

pub fn _tx_event_flags_delete(group_opt: ?*TxEventFlagsGroup) callconv(.c) UINT {
    const gp = group_opt orelse return TX_GROUP_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (!flagValid(gp)) return TX_GROUP_ERROR;
    root.s_flag_used[@intCast(gp.ra8_slot)] = false;
    gp.tx_event_flags_group_id = 0;
    gp.tx_event_flags_group_reset_search = 0;
    return TX_SUCCESS;
}

pub fn _txe_event_flags_delete(group_opt: ?*TxEventFlagsGroup) callconv(.c) UINT {
    return _tx_event_flags_delete(group_opt);
}

pub fn _tx_event_flags_get(
    group_opt: ?*TxEventFlagsGroup,
    requested_flags: ULONG,
    get_option: UINT,
    actual_flags_opt: ?*ULONG,
    wait_option: ULONG,
) callconv(.c) UINT {
    const gp = group_opt orelse return TX_GROUP_ERROR;
    if (!flagValid(gp)) return TX_GROUP_ERROR;
    if (get_option > TX_AND_CLEAR) return TX_OPTION_ERROR;

    const idx: usize = @intCast(gp.ra8_slot);
    if (requested_flags == 0) {
        if (actual_flags_opt) |p| p.* = root.s_flag_objs[idx].get();
        return TX_SUCCESS;
    }

    const mode: rtos.sync.EventWaitMode = if (get_option == TX_AND or get_option == TX_AND_CLEAR) .all else .any;
    const auto_clear = (get_option == TX_AND_CLEAR or get_option == TX_OR_CLEAR);
    const mask: u32 = @truncate(requested_flags);

    if (!root.s_kernel.started or root.s_kernel.currentThread() == null or wait_option == TX_NO_WAIT) {
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        const cur = root.s_flag_objs[idx].get();
        const matched = root.s_flag_objs[idx].tryWait(mask, mode, auto_clear) catch {
            if (actual_flags_opt) |p| p.* = cur;
            return TX_NO_EVENTS;
        };
        _ = matched;
        if (actual_flags_opt) |p| p.* = cur;
        gp.tx_event_flags_group_current = root.s_flag_objs[idx].get();
        return TX_SUCCESS;
    }

    const matched = root.s_flag_objs[idx].wait(mask, mode, auto_clear, waitTicks(wait_option)) catch |err| {
        if (actual_flags_opt) |p| p.* = root.s_flag_objs[idx].get();
        return switch (err) {
            error.WouldBlock, error.TimedOut => TX_NO_EVENTS,
            error.WaitAborted => TX_WAIT_ABORTED,
            else => TX_GROUP_ERROR,
        };
    };
    if (actual_flags_opt) |p| p.* = matched;
    gp.tx_event_flags_group_current = root.s_flag_objs[idx].get();
    return TX_SUCCESS;
}

pub fn _txe_event_flags_get(
    group_opt: ?*TxEventFlagsGroup,
    requested_flags: ULONG,
    get_option: UINT,
    actual_flags_opt: ?*ULONG,
    wait_option: ULONG,
) callconv(.c) UINT {
    return _tx_event_flags_get(group_opt, requested_flags, get_option, actual_flags_opt, wait_option);
}

pub fn _tx_event_flags_set(
    group_opt: ?*TxEventFlagsGroup,
    flags_to_set: ULONG,
    set_option: UINT,
) callconv(.c) UINT {
    const gp = group_opt orelse return TX_GROUP_ERROR;
    if (!flagValid(gp)) return TX_GROUP_ERROR;
    const idx: usize = @intCast(gp.ra8_slot);

    if (set_option == TX_OR) {
        _ = root.s_flag_objs[idx].set(@truncate(flags_to_set));
    } else if (set_option == TX_AND) {
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        root.s_flag_objs[idx].clear(~@as(u32, @truncate(flags_to_set)));
    } else {
        return TX_OPTION_ERROR;
    }
    gp.tx_event_flags_group_current = root.s_flag_objs[idx].get();
    return TX_SUCCESS;
}

pub fn _txe_event_flags_set(
    group_opt: ?*TxEventFlagsGroup,
    flags_to_set: ULONG,
    set_option: UINT,
) callconv(.c) UINT {
    return _tx_event_flags_set(group_opt, flags_to_set, set_option);
}

pub fn _tx_event_flags_info_get(
    group_opt: ?*TxEventFlagsGroup,
    name: ?*?[*:0]u8,
    current_flags: ?*ULONG,
    first_suspended: ?*?*TxThread,
    suspended_count: ?*ULONG,
    next_group: ?*?*TxEventFlagsGroup,
) callconv(.c) UINT {
    const gp = group_opt orelse return TX_GROUP_ERROR;
    if (!flagValid(gp)) return TX_GROUP_ERROR;
    const idx: usize = @intCast(gp.ra8_slot);
    if (name) |p| p.* = gp.tx_event_flags_group_name;
    if (current_flags) |p| p.* = root.s_flag_objs[idx].get();
    if (first_suspended) |p| p.* = null;
    if (suspended_count) |p| p.* = 0;
    if (next_group) |p| p.* = gp.tx_event_flags_group_created_next;
    return TX_SUCCESS;
}

// Queues

fn queueValid(qp: *TxQueue) bool {
    return qp.tx_queue_id == TX_QUEUE_ID and
        qp.ra8_magic == RA8_MAGIC and
        qp.ra8_slot < max_queues and
        root.s_queue_objs[qp.ra8_slot].in_use;
}

fn syncQueueFields(qp: *TxQueue, slot: *const QueueSlot) void {
    qp.tx_queue_enqueued = slot.enqueued;
    qp.tx_queue_available_storage = slot.capacity - slot.enqueued;
}

pub export fn _tx_queue_create(
    queue_opt: ?*TxQueue,
    name_ptr: ?[*:0]u8,
    message_size: UINT,
    queue_start: ?*anyopaque,
    queue_size: ULONG,
) callconv(.c) UINT {
    ensureInit();
    const qp = queue_opt orelse return TX_QUEUE_ERROR;
    const start_ptr = queue_start orelse return TX_PTR_ERROR;
    if (message_size == 0 or message_size > 16) return TX_SIZE_ERROR;
    const msg_bytes: usize = @as(usize, message_size) * @sizeOf(ULONG);
    if (queue_size < msg_bytes) return TX_SIZE_ERROR;
    const cap: u32 = std.math.cast(u32, @as(usize, @intCast(queue_size)) / msg_bytes) orelse return TX_SIZE_ERROR;

    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    var found: ?usize = null;
    for (&root.s_queue_objs, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .msg_words = @intCast(message_size),
                .capacity = cap,
                .storage = @ptrCast(start_ptr),
            };
            found = i;
            break;
        }
    }
    const idx = found orelse return TX_NO_MEMORY;

    qp.* = .{};
    qp.tx_queue_id = TX_QUEUE_ID;
    qp.tx_queue_name = name_ptr;
    qp.tx_queue_message_size = message_size;
    qp.tx_queue_capacity = cap;
    qp.tx_queue_available_storage = cap;
    qp.tx_queue_start = if ((@intFromPtr(start_ptr) % @alignOf(ULONG)) == 0) @ptrCast(@alignCast(start_ptr)) else null;
    qp.ra8_slot = @intCast(idx);
    qp.ra8_magic = RA8_MAGIC;
    return TX_SUCCESS;
}

pub fn _txe_queue_create(
    queue_opt: ?*TxQueue,
    name_ptr: ?[*:0]u8,
    message_size: UINT,
    queue_start: ?*anyopaque,
    queue_size: ULONG,
    queue_cb_size: UINT,
) callconv(.c) UINT {
    if (queue_cb_size != @sizeOf(TxQueue)) return TX_QUEUE_ERROR;
    return _tx_queue_create(queue_opt, name_ptr, message_size, queue_start, queue_size);
}

pub export fn _tx_queue_delete(queue_opt: ?*TxQueue) callconv(.c) UINT {
    const qp = queue_opt orelse return TX_QUEUE_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (!queueValid(qp)) return TX_QUEUE_ERROR;
    const slot = &root.s_queue_objs[@intCast(qp.ra8_slot)];
    while (root.s_kernel.wakeOneFrom(&slot.send_wait_head, .aborted) != null) {}
    while (root.s_kernel.wakeOneFrom(&slot.recv_wait_head, .aborted) != null) {}
    slot.* = .{};
    qp.tx_queue_id = 0;
    qp.ra8_magic = 0;
    return TX_SUCCESS;
}

pub fn _txe_queue_delete(queue_opt: ?*TxQueue) callconv(.c) UINT {
    return _tx_queue_delete(queue_opt);
}

fn queueSendCommon(qp: *TxQueue, src_opt: ?*anyopaque, wait_option: ULONG, front: bool) UINT {
    if (!queueValid(qp)) return TX_QUEUE_ERROR;
    const src_ptr = src_opt orelse return TX_PTR_ERROR;
    const src: [*]const u8 = @ptrCast(src_ptr);
    const slot = &root.s_queue_objs[@intCast(qp.ra8_slot)];
    const wait_ticks = waitTicks(wait_option);
    var deadline: ?u64 = null;

    while (true) {
        const irq = cfg_mod.enterCritical();
        if (!slot.in_use) {
            cfg_mod.exitCritical(irq);
            return TX_QUEUE_ERROR;
        }
        if (slot.enqueued < slot.capacity) {
            const stor = slot.storage orelse {
                cfg_mod.exitCritical(irq);
                return TX_QUEUE_ERROR;
            };
            const bytes: usize = @as(usize, slot.msg_words) * @sizeOf(ULONG);
            const idx_slot: usize = if (front) blk: {
                slot.read_idx = if (slot.read_idx == 0) slot.capacity - 1 else slot.read_idx - 1;
                break :blk slot.read_idx;
            } else blk: {
                const wi = slot.write_idx;
                slot.write_idx = (slot.write_idx + 1) % slot.capacity;
                break :blk wi;
            };
            const dst = stor + idx_slot * bytes;
            @memcpy(dst[0..bytes], src[0..bytes]);
            slot.enqueued += 1;
            syncQueueFields(qp, slot);
            _ = root.s_kernel.wakeOneFrom(&slot.recv_wait_head, .ok);
            cfg_mod.exitCritical(irq);
            return TX_SUCCESS;
        }
        if (irq != 0 or wait_option == TX_NO_WAIT or !root.s_kernel.started or root.s_kernel.currentThread() == null) {
            cfg_mod.exitCritical(irq);
            return TX_QUEUE_FULL;
        }
        const tid = root.s_kernel.currentThread().?;
        const wait_rem: u32 = if (wait_ticks == cfg_mod.wait_forever)
            cfg_mod.wait_forever
        else blk: {
            const dl = deadline orelse dblk: {
                const d = root.s_kernel.ticks + @as(u64, wait_ticks);
                deadline = d;
                break :dblk d;
            };
            if (root.s_kernel.ticks >= dl) {
                cfg_mod.exitCritical(irq);
                return TX_QUEUE_FULL;
            }
            break :blk @intCast(dl - root.s_kernel.ticks);
        };
        root.s_kernel.blockCurrentOn(.blocked_queue_send, &slot.send_wait_head, wait_rem) catch |err| {
            cfg_mod.exitCritical(irq);
            return if (err == error.WouldBlock) TX_QUEUE_FULL else TX_QUEUE_ERROR;
        };
        cfg_mod.exitCritical(irq);
        if (root.s_kernel.pend_switch_hook == null) return TX_QUEUE_FULL;
        const wr = root.s_kernel.tcbs[tid].wait_result;
        if (wr == .timed_out) return TX_QUEUE_FULL;
        if (wr == .aborted) return TX_WAIT_ABORTED;
        if (wr == .none) return TX_QUEUE_ERROR;
    }
}

pub export fn _tx_queue_send(queue_opt: ?*TxQueue, source_ptr: ?*anyopaque, wait_option: ULONG) callconv(.c) UINT {
    const qp = queue_opt orelse return TX_QUEUE_ERROR;
    return queueSendCommon(qp, source_ptr, wait_option, false);
}

pub fn _txe_queue_send(queue_opt: ?*TxQueue, source_ptr: ?*anyopaque, wait_option: ULONG) callconv(.c) UINT {
    return _tx_queue_send(queue_opt, source_ptr, wait_option);
}

pub fn _tx_queue_front_send(queue_opt: ?*TxQueue, source_ptr: ?*anyopaque, wait_option: ULONG) callconv(.c) UINT {
    const qp = queue_opt orelse return TX_QUEUE_ERROR;
    return queueSendCommon(qp, source_ptr, wait_option, true);
}

pub fn _txe_queue_front_send(queue_opt: ?*TxQueue, source_ptr: ?*anyopaque, wait_option: ULONG) callconv(.c) UINT {
    return _tx_queue_front_send(queue_opt, source_ptr, wait_option);
}

pub export fn _tx_queue_receive(queue_opt: ?*TxQueue, dest_opt: ?*anyopaque, wait_option: ULONG) callconv(.c) UINT {
    const qp = queue_opt orelse return TX_QUEUE_ERROR;
    if (!queueValid(qp)) return TX_QUEUE_ERROR;
    const dst_ptr = dest_opt orelse return TX_PTR_ERROR;
    const dst: [*]u8 = @ptrCast(dst_ptr);
    const slot = &root.s_queue_objs[@intCast(qp.ra8_slot)];
    const wait_ticks = waitTicks(wait_option);
    var deadline: ?u64 = null;

    while (true) {
        const irq = cfg_mod.enterCritical();
        if (!slot.in_use) {
            cfg_mod.exitCritical(irq);
            return TX_QUEUE_ERROR;
        }
        if (slot.enqueued > 0) {
            const stor = slot.storage orelse {
                cfg_mod.exitCritical(irq);
                return TX_QUEUE_ERROR;
            };
            const bytes: usize = @as(usize, slot.msg_words) * @sizeOf(ULONG);
            const src = stor + @as(usize, slot.read_idx) * bytes;
            @memcpy(dst[0..bytes], src[0..bytes]);
            slot.read_idx = (slot.read_idx + 1) % slot.capacity;
            slot.enqueued -= 1;
            syncQueueFields(qp, slot);
            _ = root.s_kernel.wakeOneFrom(&slot.send_wait_head, .ok);
            cfg_mod.exitCritical(irq);
            return TX_SUCCESS;
        }
        if (irq != 0 or wait_option == TX_NO_WAIT or !root.s_kernel.started or root.s_kernel.currentThread() == null) {
            cfg_mod.exitCritical(irq);
            return TX_QUEUE_EMPTY;
        }
        const tid = root.s_kernel.currentThread().?;
        const wait_rem: u32 = if (wait_ticks == cfg_mod.wait_forever)
            cfg_mod.wait_forever
        else blk: {
            const dl = deadline orelse dblk: {
                const d = root.s_kernel.ticks + @as(u64, wait_ticks);
                deadline = d;
                break :dblk d;
            };
            if (root.s_kernel.ticks >= dl) {
                cfg_mod.exitCritical(irq);
                return TX_QUEUE_EMPTY;
            }
            break :blk @intCast(dl - root.s_kernel.ticks);
        };
        root.s_kernel.blockCurrentOn(.blocked_queue_recv, &slot.recv_wait_head, wait_rem) catch |err| {
            cfg_mod.exitCritical(irq);
            return if (err == error.WouldBlock) TX_QUEUE_EMPTY else TX_QUEUE_ERROR;
        };
        cfg_mod.exitCritical(irq);
        if (root.s_kernel.pend_switch_hook == null) return TX_QUEUE_EMPTY;
        const wr = root.s_kernel.tcbs[tid].wait_result;
        if (wr == .timed_out) return TX_QUEUE_EMPTY;
        if (wr == .aborted) return TX_WAIT_ABORTED;
        if (wr == .none) return TX_QUEUE_ERROR;
    }
}

pub fn _txe_queue_receive(queue_opt: ?*TxQueue, dest_opt: ?*anyopaque, wait_option: ULONG) callconv(.c) UINT {
    return _tx_queue_receive(queue_opt, dest_opt, wait_option);
}

pub export fn _tx_queue_flush(queue_opt: ?*TxQueue) callconv(.c) UINT {
    const qp = queue_opt orelse return TX_QUEUE_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (!queueValid(qp)) return TX_QUEUE_ERROR;
    const slot = &root.s_queue_objs[@intCast(qp.ra8_slot)];
    slot.enqueued = 0;
    slot.read_idx = 0;
    slot.write_idx = 0;
    syncQueueFields(qp, slot);
    while (root.s_kernel.wakeOneFrom(&slot.send_wait_head, .ok) != null) {}
    return TX_SUCCESS;
}

pub fn _txe_queue_flush(queue_opt: ?*TxQueue) callconv(.c) UINT {
    return _tx_queue_flush(queue_opt);
}

pub export fn _tx_queue_info_get(
    queue_opt: ?*TxQueue,
    name: ?*?[*:0]u8,
    enqueued: ?*ULONG,
    available_storage: ?*ULONG,
    first_suspended: ?*?*TxThread,
    suspended_count: ?*ULONG,
    next_queue: ?*?*TxQueue,
) callconv(.c) UINT {
    const qp = queue_opt orelse return TX_QUEUE_ERROR;
    if (!queueValid(qp)) return TX_QUEUE_ERROR;
    const slot = &root.s_queue_objs[@intCast(qp.ra8_slot)];
    if (name) |p| p.* = qp.tx_queue_name;
    if (enqueued) |p| p.* = slot.enqueued;
    if (available_storage) |p| p.* = slot.capacity - slot.enqueued;
    if (first_suspended) |p| p.* = null;
    if (suspended_count) |p| p.* = 0;
    if (next_queue) |p| p.* = null;
    return TX_SUCCESS;
}

pub fn _txe_queue_info_get(
    queue_opt: ?*TxQueue,
    name: ?*?[*:0]u8,
    enqueued: ?*ULONG,
    available_storage: ?*ULONG,
    first_suspended: ?*?*TxThread,
    suspended_count: ?*ULONG,
    next_queue: ?*?*TxQueue,
) callconv(.c) UINT {
    return _tx_queue_info_get(queue_opt, name, enqueued, available_storage, first_suspended, suspended_count, next_queue);
}

pub fn _tx_queue_prioritize(queue_opt: ?*TxQueue) callconv(.c) UINT {
    const qp = queue_opt orelse return TX_QUEUE_ERROR;
    return if (queueValid(qp)) TX_SUCCESS else TX_QUEUE_ERROR;
}

// Timers

fn timerValid(tp: *TxTimer) bool {
    return tp.tx_timer_id == TX_TIMER_ID and
        tp.ra8_magic == RA8_MAGIC and
        tp.ra8_slot < max_timers and
        root.s_timer_objs[tp.ra8_slot].in_use;
}

pub export fn _tx_timer_create(
    timer_opt: ?*TxTimer,
    name_ptr: ?[*:0]u8,
    expiration_function: ?*const fn (ULONG) callconv(.c) void,
    expiration_input: ULONG,
    initial_ticks: ULONG,
    reschedule_ticks: ULONG,
    auto_activate: UINT,
) callconv(.c) UINT {
    ensureInit();
    const tp = timer_opt orelse return TX_TIMER_ERROR;
    if (initial_ticks == 0) return TX_TIMER_ERROR;
    const init_u32 = std.math.cast(u32, initial_ticks) orelse return TX_TIMER_ERROR;
    const resch_u32 = std.math.cast(u32, reschedule_ticks) orelse return TX_TIMER_ERROR;

    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    var found: ?usize = null;
    for (&root.s_timer_objs, 0..) |*slot, i| {
        if (!slot.in_use) {
            slot.* = .{
                .in_use = true,
                .active = (auto_activate == TX_AUTO_ACTIVATE),
                .remaining = init_u32,
                .reschedule = resch_u32,
                .cb = expiration_function,
                .param = expiration_input,
                .ptr = tp,
            };
            found = i;
            break;
        }
    }
    const idx = found orelse return TX_NO_MEMORY;

    tp.* = .{};
    tp.tx_timer_id = TX_TIMER_ID;
    tp.tx_timer_name = name_ptr;
    tp.tx_timer_internal = .{
        .tx_timer_internal_remaining_ticks = initial_ticks,
        .tx_timer_internal_re_initialize_ticks = reschedule_ticks,
        .tx_timer_internal_timeout_function = expiration_function,
        .tx_timer_internal_timeout_param = expiration_input,
    };
    tp.ra8_slot = @intCast(idx);
    tp.ra8_magic = RA8_MAGIC;
    return TX_SUCCESS;
}

pub fn _txe_timer_create(
    timer_opt: ?*TxTimer,
    name_ptr: ?[*:0]u8,
    expiration_function: ?*const fn (ULONG) callconv(.c) void,
    expiration_input: ULONG,
    initial_ticks: ULONG,
    reschedule_ticks: ULONG,
    auto_activate: UINT,
    timer_cb_size: UINT,
) callconv(.c) UINT {
    if (timer_cb_size != @sizeOf(TxTimer)) return TX_TIMER_ERROR;
    return _tx_timer_create(timer_opt, name_ptr, expiration_function, expiration_input, initial_ticks, reschedule_ticks, auto_activate);
}

pub export fn _tx_timer_delete(timer_opt: ?*TxTimer) callconv(.c) UINT {
    const tp = timer_opt orelse return TX_TIMER_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (!timerValid(tp)) return TX_TIMER_ERROR;
    root.s_timer_objs[@intCast(tp.ra8_slot)] = .{};
    tp.tx_timer_id = 0;
    tp.ra8_magic = 0;
    return TX_SUCCESS;
}

pub fn _txe_timer_delete(timer_opt: ?*TxTimer) callconv(.c) UINT {
    return _tx_timer_delete(timer_opt);
}

pub export fn _tx_timer_activate(timer_opt: ?*TxTimer) callconv(.c) UINT {
    const tp = timer_opt orelse return TX_TIMER_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (!timerValid(tp)) return TX_TIMER_ERROR;
    const slot = &root.s_timer_objs[@intCast(tp.ra8_slot)];
    if (slot.remaining == 0) {
        slot.remaining = if (slot.reschedule != 0) slot.reschedule else 1;
    }
    slot.active = true;
    return TX_SUCCESS;
}

pub fn _txe_timer_activate(timer_opt: ?*TxTimer) callconv(.c) UINT {
    return _tx_timer_activate(timer_opt);
}

pub export fn _tx_timer_deactivate(timer_opt: ?*TxTimer) callconv(.c) UINT {
    const tp = timer_opt orelse return TX_TIMER_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (!timerValid(tp)) return TX_TIMER_ERROR;
    root.s_timer_objs[@intCast(tp.ra8_slot)].active = false;
    return TX_SUCCESS;
}

pub fn _txe_timer_deactivate(timer_opt: ?*TxTimer) callconv(.c) UINT {
    return _tx_timer_deactivate(timer_opt);
}

pub export fn _tx_timer_change(timer_opt: ?*TxTimer, initial_ticks: ULONG, reschedule_ticks: ULONG) callconv(.c) UINT {
    const tp = timer_opt orelse return TX_TIMER_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (!timerValid(tp)) return TX_TIMER_ERROR;
    if (initial_ticks == 0) return TX_TIMER_ERROR;
    const init_u32 = std.math.cast(u32, initial_ticks) orelse return TX_TIMER_ERROR;
    const resch_u32 = std.math.cast(u32, reschedule_ticks) orelse return TX_TIMER_ERROR;
    const slot = &root.s_timer_objs[@intCast(tp.ra8_slot)];
    slot.remaining = init_u32;
    slot.reschedule = resch_u32;
    tp.tx_timer_internal.tx_timer_internal_remaining_ticks = initial_ticks;
    tp.tx_timer_internal.tx_timer_internal_re_initialize_ticks = reschedule_ticks;
    return TX_SUCCESS;
}

pub fn _txe_timer_change(timer_opt: ?*TxTimer, initial_ticks: ULONG, reschedule_ticks: ULONG) callconv(.c) UINT {
    return _tx_timer_change(timer_opt, initial_ticks, reschedule_ticks);
}

pub export fn _tx_timer_info_get(
    timer_opt: ?*TxTimer,
    name: ?*?[*:0]u8,
    active: ?*UINT,
    remaining_ticks: ?*ULONG,
    reschedule_ticks: ?*ULONG,
    next_timer: ?*?*TxTimer,
) callconv(.c) UINT {
    const tp = timer_opt orelse return TX_TIMER_ERROR;
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (!timerValid(tp)) return TX_TIMER_ERROR;
    const slot = &root.s_timer_objs[@intCast(tp.ra8_slot)];
    if (name) |p| p.* = tp.tx_timer_name;
    if (active) |p| p.* = if (slot.active) 1 else 0;
    if (remaining_ticks) |p| p.* = slot.remaining;
    if (reschedule_ticks) |p| p.* = slot.reschedule;
    if (next_timer) |p| p.* = tp.tx_timer_created_next;
    return TX_SUCCESS;
}

pub fn _txe_timer_info_get(
    timer_opt: ?*TxTimer,
    name: ?*?[*:0]u8,
    active: ?*UINT,
    remaining_ticks: ?*ULONG,
    reschedule_ticks: ?*ULONG,
    next_timer: ?*?*TxTimer,
) callconv(.c) UINT {
    return _tx_timer_info_get(timer_opt, name, active, remaining_ticks, reschedule_ticks, next_timer);
}

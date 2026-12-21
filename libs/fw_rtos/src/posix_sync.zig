//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! POSIX ThreadX C-ABI compatibility sync, queue, timer, and pool primitives.

const std = @import("std");
const root = @import("posix_runtime.zig");
const RA8_MAGIC = root.RA8_MAGIC;
const TX_AND = root.TX_AND;
const TX_AND_CLEAR = root.TX_AND_CLEAR;
const TX_AUTO_ACTIVATE = root.TX_AUTO_ACTIVATE;
const TX_BLOCK_POOL_ID = root.TX_BLOCK_POOL_ID;
const TX_BYTE_POOL_ID = root.TX_BYTE_POOL_ID;
const TX_EVENT_FLAGS_ID = root.TX_EVENT_FLAGS_ID;
const TX_GROUP_ERROR = root.TX_GROUP_ERROR;
const TX_MUTEX_ERROR = root.TX_MUTEX_ERROR;
const TX_MUTEX_ID = root.TX_MUTEX_ID;
const TX_NOT_AVAILABLE = root.TX_NOT_AVAILABLE;
const TX_NOT_OWNED = root.TX_NOT_OWNED;
const TX_NO_EVENTS = root.TX_NO_EVENTS;
const TX_NO_INSTANCE = root.TX_NO_INSTANCE;
const TX_NO_MEMORY = root.TX_NO_MEMORY;
const TX_OPTION_ERROR = root.TX_OPTION_ERROR;
const TX_OR = root.TX_OR;
const TX_OR_CLEAR = root.TX_OR_CLEAR;
const TX_POOL_ERROR = root.TX_POOL_ERROR;
const TX_PTR_ERROR = root.TX_PTR_ERROR;
const TX_QUEUE_EMPTY = root.TX_QUEUE_EMPTY;
const TX_QUEUE_ERROR = root.TX_QUEUE_ERROR;
const TX_QUEUE_FULL = root.TX_QUEUE_FULL;
const TX_QUEUE_ID = root.TX_QUEUE_ID;
const TX_SEMAPHORE_ERROR = root.TX_SEMAPHORE_ERROR;
const TX_SEMAPHORE_ID = root.TX_SEMAPHORE_ID;
const TX_SIZE_ERROR = root.TX_SIZE_ERROR;
const TX_SUCCESS = root.TX_SUCCESS;
const TX_TIMER_ID = root.TX_TIMER_ID;
const TxBlockPool = root.TxBlockPool;
const TxBytePool = root.TxBytePool;
const TxEventFlagsGroup = root.TxEventFlagsGroup;
const TxMutex = root.TxMutex;
const TxQueue = root.TxQueue;
const TxSemaphore = root.TxSemaphore;
const TxThread = root.TxThread;
const TxTimer = root.TxTimer;
const UINT = root.UINT;
const ULONG = root.ULONG;
const _tx_thread_identify = root._tx_thread_identify;
const c = root.c;
const deadlineFrom = root.deadlineFrom;
const lockAcquire = root.lockAcquire;
const lockNotify = root.lockNotify;
const lockRestore = root.lockRestore;
const lockWait = root.lockWait;
const timedOut = root.timedOut;

// Mutexes
pub export fn _tx_mutex_create(mutex_opt: ?*TxMutex, name_ptr: ?[*:0]u8, inherit: UINT) callconv(.c) UINT {
    const mp = mutex_opt orelse return TX_MUTEX_ERROR;
    mp.* = .{};
    mp.tx_mutex_id = TX_MUTEX_ID;
    mp.tx_mutex_name = name_ptr;
    mp.tx_mutex_inherit = inherit;
    return TX_SUCCESS;
}
pub export fn _txe_mutex_create(mutex_opt: ?*TxMutex, name_ptr: ?[*:0]u8, inherit: UINT, sz: UINT) callconv(.c) UINT {
    if (sz != @sizeOf(TxMutex)) return TX_MUTEX_ERROR;
    return _tx_mutex_create(mutex_opt, name_ptr, inherit);
}
pub export fn _tx_mutex_delete(mutex_opt: ?*TxMutex) callconv(.c) UINT {
    const mp = mutex_opt orelse return TX_MUTEX_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (mp.tx_mutex_id != TX_MUTEX_ID) return TX_MUTEX_ERROR;
    mp.tx_mutex_id = 0;
    lockNotify();
    return TX_SUCCESS;
}
pub export fn _txe_mutex_delete(mutex_opt: ?*TxMutex) callconv(.c) UINT {
    return _tx_mutex_delete(mutex_opt);
}
pub export fn _tx_mutex_get(mutex_opt: ?*TxMutex, wait_option: ULONG) callconv(.c) UINT {
    const mp = mutex_opt orelse return TX_MUTEX_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (mp.tx_mutex_id != TX_MUTEX_ID) return TX_MUTEX_ERROR;
    const self = _tx_thread_identify();
    const deadline = deadlineFrom(wait_option);
    while (mp.tx_mutex_ownership_count != 0 and mp.tx_mutex_owner != self) {
        if (timedOut(deadline)) return TX_NOT_AVAILABLE;
        lockWait();
        if (mp.tx_mutex_id != TX_MUTEX_ID) return TX_MUTEX_ERROR;
    }
    mp.tx_mutex_owner = self;
    mp.tx_mutex_ownership_count += 1;
    return TX_SUCCESS;
}
pub export fn _txe_mutex_get(mutex_opt: ?*TxMutex, wait_option: ULONG) callconv(.c) UINT {
    return _tx_mutex_get(mutex_opt, wait_option);
}
pub export fn _tx_mutex_put(mutex_opt: ?*TxMutex) callconv(.c) UINT {
    const mp = mutex_opt orelse return TX_MUTEX_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (mp.tx_mutex_id != TX_MUTEX_ID) return TX_MUTEX_ERROR;
    if (mp.tx_mutex_ownership_count == 0 or mp.tx_mutex_owner != _tx_thread_identify()) return TX_NOT_OWNED;
    mp.tx_mutex_ownership_count -= 1;
    if (mp.tx_mutex_ownership_count == 0) {
        mp.tx_mutex_owner = null;
        lockNotify();
    }
    return TX_SUCCESS;
}
pub export fn _txe_mutex_put(mutex_opt: ?*TxMutex) callconv(.c) UINT {
    return _tx_mutex_put(mutex_opt);
}
pub export fn _tx_mutex_info_get(mutex_opt: ?*TxMutex, name: ?*?[*:0]u8, count: ?*ULONG, owner: ?*?*TxThread, first_s: ?*?*TxThread, susp_cnt: ?*ULONG, next_m: ?*?*TxMutex) callconv(.c) UINT {
    const mp = mutex_opt orelse return TX_MUTEX_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (mp.tx_mutex_id != TX_MUTEX_ID) return TX_MUTEX_ERROR;
    if (name) |p| p.* = mp.tx_mutex_name;
    if (count) |p| p.* = mp.tx_mutex_ownership_count;
    if (owner) |p| p.* = mp.tx_mutex_owner;
    if (first_s) |p| p.* = null;
    if (susp_cnt) |p| p.* = 0;
    if (next_m) |p| p.* = null;
    return TX_SUCCESS;
}
pub export fn _tx_mutex_prioritize(mutex_opt: ?*TxMutex) callconv(.c) UINT {
    const mp = mutex_opt orelse return TX_MUTEX_ERROR;
    return if (mp.tx_mutex_id == TX_MUTEX_ID) TX_SUCCESS else TX_MUTEX_ERROR;
}

// Semaphores
pub export fn _tx_semaphore_create(sem_opt: ?*TxSemaphore, name_ptr: ?[*:0]u8, initial_count: ULONG) callconv(.c) UINT {
    const sp = sem_opt orelse return TX_SEMAPHORE_ERROR;
    sp.* = .{};
    sp.tx_semaphore_id = TX_SEMAPHORE_ID;
    sp.tx_semaphore_name = name_ptr;
    sp.tx_semaphore_count = initial_count;
    return TX_SUCCESS;
}
pub export fn _txe_semaphore_create(sem_opt: ?*TxSemaphore, name_ptr: ?[*:0]u8, initial_count: ULONG, sz: UINT) callconv(.c) UINT {
    if (sz != @sizeOf(TxSemaphore)) return TX_SEMAPHORE_ERROR;
    return _tx_semaphore_create(sem_opt, name_ptr, initial_count);
}
pub export fn _tx_semaphore_delete(sem_opt: ?*TxSemaphore) callconv(.c) UINT {
    const sp = sem_opt orelse return TX_SEMAPHORE_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (sp.tx_semaphore_id != TX_SEMAPHORE_ID) return TX_SEMAPHORE_ERROR;
    sp.tx_semaphore_id = 0;
    lockNotify();
    return TX_SUCCESS;
}
pub export fn _txe_semaphore_delete(sem_opt: ?*TxSemaphore) callconv(.c) UINT {
    return _tx_semaphore_delete(sem_opt);
}
pub export fn _tx_semaphore_get(sem_opt: ?*TxSemaphore, wait_option: ULONG) callconv(.c) UINT {
    const sp = sem_opt orelse return TX_SEMAPHORE_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (sp.tx_semaphore_id != TX_SEMAPHORE_ID) return TX_SEMAPHORE_ERROR;
    const deadline = deadlineFrom(wait_option);
    while (sp.tx_semaphore_count == 0) {
        if (timedOut(deadline)) return TX_NO_INSTANCE;
        lockWait();
        if (sp.tx_semaphore_id != TX_SEMAPHORE_ID) return TX_SEMAPHORE_ERROR;
    }
    sp.tx_semaphore_count -= 1;
    return TX_SUCCESS;
}
pub export fn _txe_semaphore_get(sem_opt: ?*TxSemaphore, wait_option: ULONG) callconv(.c) UINT {
    return _tx_semaphore_get(sem_opt, wait_option);
}
pub export fn _tx_semaphore_put(sem_opt: ?*TxSemaphore) callconv(.c) UINT {
    const sp = sem_opt orelse return TX_SEMAPHORE_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (sp.tx_semaphore_id != TX_SEMAPHORE_ID) return TX_SEMAPHORE_ERROR;
    sp.tx_semaphore_count += 1;
    lockNotify();
    return TX_SUCCESS;
}
pub export fn _txe_semaphore_put(sem_opt: ?*TxSemaphore) callconv(.c) UINT {
    return _tx_semaphore_put(sem_opt);
}
pub export fn _tx_semaphore_ceiling_put(sem_opt: ?*TxSemaphore, ceiling: ULONG) callconv(.c) UINT {
    const sp = sem_opt orelse return TX_SEMAPHORE_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (sp.tx_semaphore_id != TX_SEMAPHORE_ID) return TX_SEMAPHORE_ERROR;
    if (sp.tx_semaphore_count < ceiling) sp.tx_semaphore_count += 1;
    lockNotify();
    return TX_SUCCESS;
}
pub export fn _tx_semaphore_info_get(sem_opt: ?*TxSemaphore, name: ?*?[*:0]u8, cur: ?*ULONG, first_s: ?*?*TxThread, susp: ?*ULONG, next_s: ?*?*TxSemaphore) callconv(.c) UINT {
    const sp = sem_opt orelse return TX_SEMAPHORE_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (sp.tx_semaphore_id != TX_SEMAPHORE_ID) return TX_SEMAPHORE_ERROR;
    if (name) |p| p.* = sp.tx_semaphore_name;
    if (cur) |p| p.* = sp.tx_semaphore_count;
    if (first_s) |p| p.* = null;
    if (susp) |p| p.* = 0;
    if (next_s) |p| p.* = null;
    return TX_SUCCESS;
}
pub export fn _txe_semaphore_info_get(sem_opt: ?*TxSemaphore, name: ?*?[*:0]u8, cur: ?*ULONG, first_s: ?*?*TxThread, susp: ?*ULONG, next_s: ?*?*TxSemaphore) callconv(.c) UINT {
    return _tx_semaphore_info_get(sem_opt, name, cur, first_s, susp, next_s);
}
pub export fn _tx_semaphore_prioritize(sem_opt: ?*TxSemaphore) callconv(.c) UINT {
    const sp = sem_opt orelse return TX_SEMAPHORE_ERROR;
    return if (sp.tx_semaphore_id == TX_SEMAPHORE_ID) TX_SUCCESS else TX_SEMAPHORE_ERROR;
}

// Event Flags
pub export fn _tx_event_flags_create(group_opt: ?*TxEventFlagsGroup, name_ptr: ?[*:0]u8) callconv(.c) UINT {
    const gp = group_opt orelse return TX_GROUP_ERROR;
    gp.* = .{};
    gp.tx_event_flags_group_id = TX_EVENT_FLAGS_ID;
    gp.tx_event_flags_group_name = name_ptr;
    return TX_SUCCESS;
}
pub export fn _txe_event_flags_create(group_opt: ?*TxEventFlagsGroup, name_ptr: ?[*:0]u8, sz: UINT) callconv(.c) UINT {
    if (sz != @sizeOf(TxEventFlagsGroup)) return TX_GROUP_ERROR;
    return _tx_event_flags_create(group_opt, name_ptr);
}
pub export fn _tx_event_flags_delete(group_opt: ?*TxEventFlagsGroup) callconv(.c) UINT {
    const gp = group_opt orelse return TX_GROUP_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (gp.tx_event_flags_group_id != TX_EVENT_FLAGS_ID) return TX_GROUP_ERROR;
    gp.tx_event_flags_group_id = 0;
    lockNotify();
    return TX_SUCCESS;
}
pub export fn _txe_event_flags_delete(group_opt: ?*TxEventFlagsGroup) callconv(.c) UINT {
    return _tx_event_flags_delete(group_opt);
}
pub export fn _tx_event_flags_get(group_opt: ?*TxEventFlagsGroup, req: ULONG, opt: UINT, actual_opt: ?*ULONG, wait_option: ULONG) callconv(.c) UINT {
    const gp = group_opt orelse return TX_GROUP_ERROR;
    if (opt > TX_AND_CLEAR) return TX_OPTION_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (gp.tx_event_flags_group_id != TX_EVENT_FLAGS_ID) return TX_GROUP_ERROR;
    const need_all = (opt == TX_AND or opt == TX_AND_CLEAR);
    const auto_clear = (opt == TX_AND_CLEAR or opt == TX_OR_CLEAR);
    const deadline = deadlineFrom(wait_option);
    while (true) {
        const cur = gp.tx_event_flags_group_current;
        const ok = if (req == 0) true else if (need_all) ((cur & req) == req) else ((cur & req) != 0);
        if (ok) {
            if (actual_opt) |p| p.* = cur;
            if (auto_clear) gp.tx_event_flags_group_current &= ~req;
            return TX_SUCCESS;
        }
        if (timedOut(deadline)) {
            if (actual_opt) |p| p.* = cur;
            return TX_NO_EVENTS;
        }
        lockWait();
        if (gp.tx_event_flags_group_id != TX_EVENT_FLAGS_ID) return TX_GROUP_ERROR;
    }
}
pub export fn _txe_event_flags_get(group_opt: ?*TxEventFlagsGroup, req: ULONG, opt: UINT, actual_opt: ?*ULONG, wait_option: ULONG) callconv(.c) UINT {
    return _tx_event_flags_get(group_opt, req, opt, actual_opt, wait_option);
}
pub export fn _tx_event_flags_set(group_opt: ?*TxEventFlagsGroup, flags_to_set: ULONG, opt: UINT) callconv(.c) UINT {
    const gp = group_opt orelse return TX_GROUP_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (gp.tx_event_flags_group_id != TX_EVENT_FLAGS_ID) return TX_GROUP_ERROR;
    if (opt == TX_OR) {
        gp.tx_event_flags_group_current |= flags_to_set;
    } else if (opt == TX_AND) {
        gp.tx_event_flags_group_current &= flags_to_set;
    } else return TX_OPTION_ERROR;
    lockNotify();
    return TX_SUCCESS;
}
pub export fn _txe_event_flags_set(group_opt: ?*TxEventFlagsGroup, flags_to_set: ULONG, opt: UINT) callconv(.c) UINT {
    return _tx_event_flags_set(group_opt, flags_to_set, opt);
}
pub export fn _tx_event_flags_info_get(group_opt: ?*TxEventFlagsGroup, name: ?*?[*:0]u8, cur: ?*ULONG, first_s: ?*?*TxThread, susp: ?*ULONG, next_g: ?*?*TxEventFlagsGroup) callconv(.c) UINT {
    const gp = group_opt orelse return TX_GROUP_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (gp.tx_event_flags_group_id != TX_EVENT_FLAGS_ID) return TX_GROUP_ERROR;
    if (name) |p| p.* = gp.tx_event_flags_group_name;
    if (cur) |p| p.* = gp.tx_event_flags_group_current;
    if (first_s) |p| p.* = null;
    if (susp) |p| p.* = 0;
    if (next_g) |p| p.* = null;
    return TX_SUCCESS;
}

// Queues (using TxQueue's embedded ring indices)
pub export fn _tx_queue_create(qp_opt: ?*TxQueue, name_ptr: ?[*:0]u8, msg_sz: UINT, q_start: ?*anyopaque, q_bytes: ULONG) callconv(.c) UINT {
    const qp = qp_opt orelse return TX_QUEUE_ERROR;
    const sp = q_start orelse return TX_PTR_ERROR;
    if (msg_sz == 0 or msg_sz > 16) return TX_SIZE_ERROR;
    const cap: UINT = @intCast(@as(usize, @intCast(q_bytes)) / (@as(usize, msg_sz) * @sizeOf(ULONG)));
    if (cap == 0) return TX_SIZE_ERROR;
    qp.* = .{};
    qp.tx_queue_id = TX_QUEUE_ID;
    qp.tx_queue_name = name_ptr;
    qp.tx_queue_message_size = msg_sz;
    qp.tx_queue_capacity = cap;
    qp.tx_queue_available_storage = cap;
    qp.tx_queue_start = @ptrCast(@alignCast(sp));
    qp.ra8_slot = 0; // read_idx
    qp.ra8_magic = 0; // write_idx
    return TX_SUCCESS;
}
pub export fn _txe_queue_create(qp_opt: ?*TxQueue, name_ptr: ?[*:0]u8, msg_sz: UINT, q_start: ?*anyopaque, q_bytes: ULONG, sz: UINT) callconv(.c) UINT {
    if (sz != @sizeOf(TxQueue)) return TX_QUEUE_ERROR;
    return _tx_queue_create(qp_opt, name_ptr, msg_sz, q_start, q_bytes);
}
pub export fn _tx_queue_delete(qp_opt: ?*TxQueue) callconv(.c) UINT {
    const qp = qp_opt orelse return TX_QUEUE_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (qp.tx_queue_id != TX_QUEUE_ID) return TX_QUEUE_ERROR;
    qp.tx_queue_id = 0;
    lockNotify();
    return TX_SUCCESS;
}
pub export fn _txe_queue_delete(qp_opt: ?*TxQueue) callconv(.c) UINT {
    return _tx_queue_delete(qp_opt);
}
fn qSend(qp: *TxQueue, src_opt: ?*anyopaque, wait_option: ULONG, front: bool) UINT {
    const src_p = src_opt orelse return TX_PTR_ERROR;
    const src: [*]const ULONG = @ptrCast(@alignCast(src_p));
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (qp.tx_queue_id != TX_QUEUE_ID) return TX_QUEUE_ERROR;
    const deadline = deadlineFrom(wait_option);
    while (qp.tx_queue_enqueued >= qp.tx_queue_capacity) {
        if (timedOut(deadline)) return TX_QUEUE_FULL;
        lockWait();
        if (qp.tx_queue_id != TX_QUEUE_ID) return TX_QUEUE_ERROR;
    }
    const stor = qp.tx_queue_start.?;
    const words: usize = qp.tx_queue_message_size;
    const idx: usize = if (front) blk: {
        const r = if (qp.ra8_slot == 0) qp.tx_queue_capacity - 1 else @as(UINT, @intCast(qp.ra8_slot)) - 1;
        qp.ra8_slot = r;
        break :blk r;
    } else blk: {
        const w: usize = @intCast(qp.ra8_magic);
        qp.ra8_magic = @intCast((w + 1) % qp.tx_queue_capacity);
        break :blk w;
    };
    @memcpy((stor + idx * words)[0..words], src[0..words]);
    qp.tx_queue_enqueued += 1;
    qp.tx_queue_available_storage = qp.tx_queue_capacity - qp.tx_queue_enqueued;
    lockNotify();
    return TX_SUCCESS;
}
pub export fn _tx_queue_send(qp_opt: ?*TxQueue, src: ?*anyopaque, wait_option: ULONG) callconv(.c) UINT {
    return qSend(qp_opt orelse return TX_QUEUE_ERROR, src, wait_option, false);
}
pub export fn _txe_queue_send(qp_opt: ?*TxQueue, src: ?*anyopaque, wait_option: ULONG) callconv(.c) UINT {
    return _tx_queue_send(qp_opt, src, wait_option);
}
pub export fn _tx_queue_front_send(qp_opt: ?*TxQueue, src: ?*anyopaque, wait_option: ULONG) callconv(.c) UINT {
    return qSend(qp_opt orelse return TX_QUEUE_ERROR, src, wait_option, true);
}
pub export fn _txe_queue_front_send(qp_opt: ?*TxQueue, src: ?*anyopaque, wait_option: ULONG) callconv(.c) UINT {
    return _tx_queue_front_send(qp_opt, src, wait_option);
}
pub export fn _tx_queue_receive(qp_opt: ?*TxQueue, dst_opt: ?*anyopaque, wait_option: ULONG) callconv(.c) UINT {
    const qp = qp_opt orelse return TX_QUEUE_ERROR;
    const dst_p = dst_opt orelse return TX_PTR_ERROR;
    const dst: [*]ULONG = @ptrCast(@alignCast(dst_p));
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (qp.tx_queue_id != TX_QUEUE_ID) return TX_QUEUE_ERROR;
    const deadline = deadlineFrom(wait_option);
    while (qp.tx_queue_enqueued == 0) {
        if (timedOut(deadline)) return TX_QUEUE_EMPTY;
        lockWait();
        if (qp.tx_queue_id != TX_QUEUE_ID) return TX_QUEUE_ERROR;
    }
    const stor = qp.tx_queue_start.?;
    const words: usize = qp.tx_queue_message_size;
    const r: usize = @intCast(qp.ra8_slot);
    @memcpy(dst[0..words], (stor + r * words)[0..words]);
    qp.ra8_slot = @intCast((r + 1) % qp.tx_queue_capacity);
    qp.tx_queue_enqueued -= 1;
    qp.tx_queue_available_storage = qp.tx_queue_capacity - qp.tx_queue_enqueued;
    lockNotify();
    return TX_SUCCESS;
}
pub export fn _txe_queue_receive(qp_opt: ?*TxQueue, dst: ?*anyopaque, wait_option: ULONG) callconv(.c) UINT {
    return _tx_queue_receive(qp_opt, dst, wait_option);
}
pub export fn _tx_queue_flush(qp_opt: ?*TxQueue) callconv(.c) UINT {
    const qp = qp_opt orelse return TX_QUEUE_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (qp.tx_queue_id != TX_QUEUE_ID) return TX_QUEUE_ERROR;
    qp.tx_queue_enqueued = 0;
    qp.tx_queue_available_storage = qp.tx_queue_capacity;
    qp.ra8_slot = 0;
    qp.ra8_magic = 0;
    lockNotify();
    return TX_SUCCESS;
}
pub export fn _txe_queue_flush(qp_opt: ?*TxQueue) callconv(.c) UINT {
    return _tx_queue_flush(qp_opt);
}
pub export fn _tx_queue_info_get(qp_opt: ?*TxQueue, name: ?*?[*:0]u8, enq: ?*ULONG, avail: ?*ULONG, first_s: ?*?*TxThread, susp: ?*ULONG, next_q: ?*?*TxQueue) callconv(.c) UINT {
    const qp = qp_opt orelse return TX_QUEUE_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (qp.tx_queue_id != TX_QUEUE_ID) return TX_QUEUE_ERROR;
    if (name) |p| p.* = qp.tx_queue_name;
    if (enq) |p| p.* = qp.tx_queue_enqueued;
    if (avail) |p| p.* = qp.tx_queue_available_storage;
    if (first_s) |p| p.* = null;
    if (susp) |p| p.* = 0;
    if (next_q) |p| p.* = null;
    return TX_SUCCESS;
}
pub export fn _txe_queue_info_get(qp_opt: ?*TxQueue, name: ?*?[*:0]u8, enq: ?*ULONG, avail: ?*ULONG, first_s: ?*?*TxThread, susp: ?*ULONG, next_q: ?*?*TxQueue) callconv(.c) UINT {
    return _tx_queue_info_get(qp_opt, name, enq, avail, first_s, susp, next_q);
}
pub export fn _tx_queue_prioritize(qp_opt: ?*TxQueue) callconv(.c) UINT {
    const qp = qp_opt orelse return TX_QUEUE_ERROR;
    return if (qp.tx_queue_id == TX_QUEUE_ID) TX_SUCCESS else TX_QUEUE_ERROR;
}

// Timers
pub export fn _tx_timer_create(tm_opt: ?*TxTimer, name_ptr: ?[*:0]u8, cb: ?*const fn (ULONG) callconv(.c) void, param: ULONG, init_t: ULONG, resch_t: ULONG, auto_act: UINT) callconv(.c) UINT {
    const tm = tm_opt orelse return 0x15;
    if (init_t == 0) return 0x15;
    const prev = lockAcquire();
    defer lockRestore(prev);
    var placed = false;
    for (&root.s_timers) |*slot| {
        if (slot.* == null) {
            slot.* = tm;
            placed = true;
            break;
        }
    }
    if (!placed) return TX_NO_MEMORY;
    tm.* = .{};
    tm.tx_timer_id = TX_TIMER_ID;
    tm.tx_timer_name = name_ptr;
    tm.tx_timer_internal = .{
        .tx_timer_internal_remaining_ticks = init_t,
        .tx_timer_internal_re_initialize_ticks = resch_t,
        .tx_timer_internal_timeout_function = cb,
        .tx_timer_internal_timeout_param = param,
    };
    tm.ra8_slot = if (auto_act == TX_AUTO_ACTIVATE) 1 else 0;
    tm.ra8_magic = RA8_MAGIC;
    return TX_SUCCESS;
}
pub export fn _txe_timer_create(tm_opt: ?*TxTimer, name_ptr: ?[*:0]u8, cb: ?*const fn (ULONG) callconv(.c) void, param: ULONG, init_t: ULONG, resch_t: ULONG, auto_act: UINT, sz: UINT) callconv(.c) UINT {
    if (sz != @sizeOf(TxTimer)) return 0x15;
    return _tx_timer_create(tm_opt, name_ptr, cb, param, init_t, resch_t, auto_act);
}
pub export fn _tx_timer_delete(tm_opt: ?*TxTimer) callconv(.c) UINT {
    const tm = tm_opt orelse return 0x15;
    const prev = lockAcquire();
    defer lockRestore(prev);
    for (&root.s_timers) |*slot| {
        if (slot.* == tm) slot.* = null;
    }
    tm.tx_timer_id = 0;
    return TX_SUCCESS;
}
pub export fn _txe_timer_delete(tm_opt: ?*TxTimer) callconv(.c) UINT {
    return _tx_timer_delete(tm_opt);
}
pub export fn _tx_timer_activate(tm_opt: ?*TxTimer) callconv(.c) UINT {
    const tm = tm_opt orelse return 0x15;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (tm.tx_timer_id != TX_TIMER_ID) return 0x15;
    if (tm.tx_timer_internal.tx_timer_internal_remaining_ticks == 0) {
        tm.tx_timer_internal.tx_timer_internal_remaining_ticks = if (tm.tx_timer_internal.tx_timer_internal_re_initialize_ticks != 0) tm.tx_timer_internal.tx_timer_internal_re_initialize_ticks else 1;
    }
    tm.ra8_slot = 1;
    return TX_SUCCESS;
}
pub export fn _txe_timer_activate(tm_opt: ?*TxTimer) callconv(.c) UINT {
    return _tx_timer_activate(tm_opt);
}
pub export fn _tx_timer_deactivate(tm_opt: ?*TxTimer) callconv(.c) UINT {
    const tm = tm_opt orelse return 0x15;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (tm.tx_timer_id != TX_TIMER_ID) return 0x15;
    tm.ra8_slot = 0;
    return TX_SUCCESS;
}
pub export fn _txe_timer_deactivate(tm_opt: ?*TxTimer) callconv(.c) UINT {
    return _tx_timer_deactivate(tm_opt);
}
pub export fn _tx_timer_change(tm_opt: ?*TxTimer, init_t: ULONG, resch_t: ULONG) callconv(.c) UINT {
    const tm = tm_opt orelse return 0x15;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (tm.tx_timer_id != TX_TIMER_ID or init_t == 0) return 0x15;
    tm.tx_timer_internal.tx_timer_internal_remaining_ticks = init_t;
    tm.tx_timer_internal.tx_timer_internal_re_initialize_ticks = resch_t;
    return TX_SUCCESS;
}
pub export fn _txe_timer_change(tm_opt: ?*TxTimer, init_t: ULONG, resch_t: ULONG) callconv(.c) UINT {
    return _tx_timer_change(tm_opt, init_t, resch_t);
}
pub export fn _tx_timer_info_get(tm_opt: ?*TxTimer, name: ?*?[*:0]u8, active: ?*UINT, rem: ?*ULONG, resch: ?*ULONG, next_t: ?*?*TxTimer) callconv(.c) UINT {
    const tm = tm_opt orelse return 0x15;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (tm.tx_timer_id != TX_TIMER_ID) return 0x15;
    if (name) |p| p.* = tm.tx_timer_name;
    if (active) |p| p.* = @intCast(tm.ra8_slot);
    if (rem) |p| p.* = tm.tx_timer_internal.tx_timer_internal_remaining_ticks;
    if (resch) |p| p.* = tm.tx_timer_internal.tx_timer_internal_re_initialize_ticks;
    if (next_t) |p| p.* = null;
    return TX_SUCCESS;
}
pub export fn _txe_timer_info_get(tm_opt: ?*TxTimer, name: ?*?[*:0]u8, active: ?*UINT, rem: ?*ULONG, resch: ?*ULONG, next_t: ?*?*TxTimer) callconv(.c) UINT {
    return _tx_timer_info_get(tm_opt, name, active, rem, resch, next_t);
}

// Byte & Block Pools (via libc malloc/free behind TX_*_POOL tracking)
const ByteHdr = extern struct { magic: usize, pool: ?*TxBytePool, used: usize };
const BlockHdr = extern struct { magic: usize, pool: ?*TxBlockPool, used: usize };
const byte_magic: usize = 0x5A48_4259;
const block_magic: usize = 0x5A48_424C;

pub export fn _tx_byte_pool_create(bp_opt: ?*TxBytePool, name_ptr: ?[*:0]u8, start_p: ?*anyopaque, sz: ULONG) callconv(.c) UINT {
    const bp = bp_opt orelse return TX_POOL_ERROR;
    _ = start_p;
    bp.* = .{};
    bp.tx_byte_pool_id = TX_BYTE_POOL_ID;
    bp.tx_byte_pool_name = name_ptr;
    bp.tx_byte_pool_available = sz;
    bp.tx_byte_pool_size = sz;
    return TX_SUCCESS;
}
pub export fn _txe_byte_pool_create(bp_opt: ?*TxBytePool, name_ptr: ?[*:0]u8, start_p: ?*anyopaque, sz: ULONG, cb_sz: UINT) callconv(.c) UINT {
    if (cb_sz != @sizeOf(TxBytePool)) return TX_POOL_ERROR;
    return _tx_byte_pool_create(bp_opt, name_ptr, start_p, sz);
}
pub export fn _tx_byte_pool_delete(bp_opt: ?*TxBytePool) callconv(.c) UINT {
    const bp = bp_opt orelse return TX_POOL_ERROR;
    bp.tx_byte_pool_id = 0;
    return TX_SUCCESS;
}
pub export fn _txe_byte_pool_delete(bp_opt: ?*TxBytePool) callconv(.c) UINT {
    return _tx_byte_pool_delete(bp_opt);
}
pub export fn _tx_byte_allocate(bp_opt: ?*TxBytePool, mem_opt: ?*?*anyopaque, sz: ULONG, wait_opt: ULONG) callconv(.c) UINT {
    _ = wait_opt;
    const bp = bp_opt orelse return TX_POOL_ERROR;
    const out = mem_opt orelse return TX_PTR_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (bp.tx_byte_pool_id != TX_BYTE_POOL_ID or sz == 0) return TX_POOL_ERROR;
    const sz_usize = std.math.cast(usize, sz) orelse return TX_NO_MEMORY;
    const alloc_sz = std.math.add(usize, @sizeOf(ByteHdr), sz_usize) catch return TX_NO_MEMORY;
    const raw = c.malloc(alloc_sz) orelse return TX_NO_MEMORY;
    const hdr: *ByteHdr = @ptrCast(@alignCast(raw));
    hdr.* = .{ .magic = byte_magic, .pool = bp, .used = sz_usize };
    out.* = @ptrFromInt(@intFromPtr(raw) + @sizeOf(ByteHdr));
    return TX_SUCCESS;
}
pub export fn _txe_byte_allocate(bp_opt: ?*TxBytePool, mem_opt: ?*?*anyopaque, sz: ULONG, wait_opt: ULONG) callconv(.c) UINT {
    return _tx_byte_allocate(bp_opt, mem_opt, sz, wait_opt);
}
pub export fn _tx_byte_release(ptr_opt: ?*anyopaque) callconv(.c) UINT {
    const ptr = ptr_opt orelse return TX_PTR_ERROR;
    const addr = @intFromPtr(ptr);
    if (addr < @sizeOf(ByteHdr)) return TX_PTR_ERROR;
    const raw_addr = addr - @sizeOf(ByteHdr);
    if ((raw_addr % @alignOf(ByteHdr)) != 0) return TX_PTR_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    const raw: *anyopaque = @ptrFromInt(raw_addr);
    const hdr: *ByteHdr = @ptrCast(@alignCast(raw));
    if (hdr.magic != byte_magic) return TX_PTR_ERROR;
    hdr.magic = 0;
    c.free(raw);
    return TX_SUCCESS;
}
pub export fn _txe_byte_release(ptr_opt: ?*anyopaque) callconv(.c) UINT {
    return _tx_byte_release(ptr_opt);
}
pub export fn _tx_byte_pool_info_get(bp_opt: ?*TxBytePool, name: ?*?[*:0]u8, avail: ?*ULONG, frags: ?*ULONG, first_s: ?*?*TxThread, susp: ?*ULONG, next_p: ?*?*TxBytePool) callconv(.c) UINT {
    const bp = bp_opt orelse return TX_POOL_ERROR;
    if (name) |p| p.* = bp.tx_byte_pool_name;
    if (avail) |p| p.* = bp.tx_byte_pool_available;
    if (frags) |p| p.* = 1;
    if (first_s) |p| p.* = null;
    if (susp) |p| p.* = 0;
    if (next_p) |p| p.* = null;
    return TX_SUCCESS;
}
pub export fn _tx_byte_pool_prioritize(_: ?*TxBytePool) callconv(.c) UINT {
    return TX_SUCCESS;
}

pub export fn _tx_block_pool_create(bp_opt: ?*TxBlockPool, name_ptr: ?[*:0]u8, blk_sz: ULONG, _: ?*anyopaque, sz: ULONG) callconv(.c) UINT {
    const bp = bp_opt orelse return TX_POOL_ERROR;
    bp.* = .{};
    bp.tx_block_pool_id = TX_BLOCK_POOL_ID;
    bp.tx_block_pool_name = name_ptr;
    bp.tx_block_pool_block_size = @intCast(blk_sz);
    bp.tx_block_pool_size = sz;
    const cnt: UINT = if (blk_sz != 0) @intCast(sz / blk_sz) else 0;
    bp.tx_block_pool_total = cnt;
    bp.tx_block_pool_available = cnt;
    return TX_SUCCESS;
}
pub export fn _txe_block_pool_create(bp_opt: ?*TxBlockPool, name_ptr: ?[*:0]u8, blk_sz: ULONG, start_p: ?*anyopaque, sz: ULONG, cb_sz: UINT) callconv(.c) UINT {
    if (cb_sz != @sizeOf(TxBlockPool)) return TX_POOL_ERROR;
    return _tx_block_pool_create(bp_opt, name_ptr, blk_sz, start_p, sz);
}
pub export fn _tx_block_pool_delete(bp_opt: ?*TxBlockPool) callconv(.c) UINT {
    const bp = bp_opt orelse return TX_POOL_ERROR;
    bp.tx_block_pool_id = 0;
    return TX_SUCCESS;
}
pub export fn _txe_block_pool_delete(bp_opt: ?*TxBlockPool) callconv(.c) UINT {
    return _tx_block_pool_delete(bp_opt);
}
pub export fn _tx_block_allocate(bp_opt: ?*TxBlockPool, out_opt: ?*?*anyopaque, _: ULONG) callconv(.c) UINT {
    const bp = bp_opt orelse return TX_POOL_ERROR;
    const out = out_opt orelse return TX_PTR_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    if (bp.tx_block_pool_id != TX_BLOCK_POOL_ID or bp.tx_block_pool_available == 0) return TX_NO_MEMORY;
    const blk_sz: usize = bp.tx_block_pool_block_size;
    const alloc_sz = std.math.add(usize, @sizeOf(BlockHdr), blk_sz) catch return TX_NO_MEMORY;
    const raw = c.malloc(alloc_sz) orelse return TX_NO_MEMORY;
    const hdr: *BlockHdr = @ptrCast(@alignCast(raw));
    hdr.* = .{ .magic = block_magic, .pool = bp, .used = blk_sz };
    bp.tx_block_pool_available -= 1;
    out.* = @ptrFromInt(@intFromPtr(raw) + @sizeOf(BlockHdr));
    return TX_SUCCESS;
}
pub export fn _txe_block_allocate(bp_opt: ?*TxBlockPool, out_opt: ?*?*anyopaque, wait_opt: ULONG) callconv(.c) UINT {
    return _tx_block_allocate(bp_opt, out_opt, wait_opt);
}
pub export fn _tx_block_release(ptr_opt: ?*anyopaque) callconv(.c) UINT {
    const ptr = ptr_opt orelse return TX_PTR_ERROR;
    const addr = @intFromPtr(ptr);
    if (addr < @sizeOf(BlockHdr)) return TX_PTR_ERROR;
    const raw_addr = addr - @sizeOf(BlockHdr);
    if ((raw_addr % @alignOf(BlockHdr)) != 0) return TX_PTR_ERROR;
    const prev = lockAcquire();
    defer lockRestore(prev);
    const raw: *anyopaque = @ptrFromInt(raw_addr);
    const hdr: *BlockHdr = @ptrCast(@alignCast(raw));
    if (hdr.magic != block_magic) return TX_PTR_ERROR;
    const bp = hdr.pool orelse return TX_PTR_ERROR;
    if (bp.tx_block_pool_id != TX_BLOCK_POOL_ID) return TX_PTR_ERROR;
    if (bp.tx_block_pool_available < bp.tx_block_pool_total) {
        bp.tx_block_pool_available += 1;
    }
    hdr.magic = 0;
    c.free(raw);
    return TX_SUCCESS;
}
pub export fn _txe_block_release(ptr_opt: ?*anyopaque) callconv(.c) UINT {
    return _tx_block_release(ptr_opt);
}
pub export fn _tx_block_pool_info_get(bp_opt: ?*TxBlockPool, name: ?*?[*:0]u8, avail: ?*ULONG, total: ?*ULONG, first_s: ?*?*TxThread, susp: ?*ULONG, next_p: ?*?*TxBlockPool) callconv(.c) UINT {
    const bp = bp_opt orelse return TX_POOL_ERROR;
    if (name) |p| p.* = bp.tx_block_pool_name;
    if (avail) |p| p.* = bp.tx_block_pool_available;
    if (total) |p| p.* = bp.tx_block_pool_total;
    if (first_s) |p| p.* = null;
    if (susp) |p| p.* = 0;
    if (next_p) |p| p.* = null;
    return TX_SUCCESS;
}

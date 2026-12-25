//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig `fw_rtos` (`_tx_*` ABI) substrate for `ra8_esp_hosted_*` units: routes to `_tx_*`
//! on freestanding ARM targets and to the injectable `g_ra8_esp_hosted_tx_shim`
//! model on host unit-test builds.

const builtin = @import("builtin");
const std = @import("std");

pub const is_freestanding = builtin.os.tag == .freestanding;

pub const ULONG = if (is_freestanding) usize else u32;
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
pub const TX_NOT_OWNED: UINT = 0x1E;

pub const TX_NO_WAIT: ULONG = 0;
pub const TX_WAIT_FOREVER: ULONG = 0xFFFFFFFF;
pub const TX_16_ULONG: UINT = 16;
pub const TX_AUTO_START: UINT = 1;
pub const TX_AUTO_ACTIVATE: UINT = 1;
pub const TX_INHERIT: UINT = 1;
pub const TX_NO_TIME_SLICE: ULONG = 0;
pub const TX_MINIMUM_STACK: u32 = 512;

const shim_pool_align: u32 = 8;
const shim_pool_hdr: u32 = 8;
const shim_queue_cap_max: u32 = 64;
const shim_family_count: usize = 7;
const shim_magic: u32 = 0x54585348;

pub const TxShimFamily = enum(u32) {
    pool = 0,
    queue = 1,
    semaphore = 2,
    mutex = 3,
    thread = 4,
    timer = 5,
    time = 6,
};

pub const TxShimState = extern struct {
    ticks: ULONG = 0,
    status: [shim_family_count]UINT = @splat(0),
    armed: [shim_family_count]bool = @splat(false),
    calls: [shim_family_count]u32 = @splat(0),
    sleeps: u32 = 0,
    last_sleep: ULONG = 0,
    relinquishes: u32 = 0,
};

const TargetTypes = struct {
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
        tx_timer_created_next: ?*@This() = null,
        tx_timer_created_previous: ?*@This() = null,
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
        tx_thread_ready_next: ?*@This() = null,
        tx_thread_ready_previous: ?*@This() = null,
        tx_thread_name: ?[*:0]CHAR = null,
        tx_thread_priority: UINT = 0,
        tx_thread_state: UINT = 0,
        tx_thread_delayed_suspend: UINT = 0,
        tx_thread_suspending: UINT = 0,
        tx_thread_preempt_threshold: UINT = 0,
        tx_thread_entry: ?*const fn (ULONG) callconv(.c) void = null,
        tx_thread_entry_parameter: ULONG = 0,
        tx_thread_timer: TxTimerInternal = .{},
        tx_thread_suspend_cleanup: ?*const fn (*@This(), ULONG) callconv(.c) void = null,
        tx_thread_suspend_control_block: ?*anyopaque = null,
        tx_thread_suspended_next: ?*@This() = null,
        tx_thread_suspended_previous: ?*@This() = null,
        tx_thread_suspend_info: ULONG = 0,
        tx_thread_additional_suspend_info: ?*anyopaque = null,
        tx_thread_suspend_option: UINT = 0,
        tx_thread_suspend_status: UINT = 0,
        tx_thread_created_next: ?*@This() = null,
        tx_thread_created_previous: ?*@This() = null,
        tx_thread_filex_ptr: ?*anyopaque = null,
        tx_thread_user_priority: UINT = 0,
        tx_thread_user_preempt_threshold: UINT = 0,
        tx_thread_inherit_priority: UINT = 0,
        tx_thread_owned_mutex_count: UINT = 0,
        tx_thread_owned_mutex_list: ?*TargetTypes.TxMutex = null,
        ra8_tid: ULONG = 0,
        ra8_magic: ULONG = 0,
        ra8_suspend_seq: ULONG = 0,
        ra8_reserved: ULONG = 0,
    };

    pub const TxSemaphore = extern struct {
        tx_semaphore_id: ULONG = 0,
        tx_semaphore_name: ?[*:0]CHAR = null,
        tx_semaphore_count: ULONG = 0,
        tx_semaphore_suspension_list: ?*TargetTypes.TxThread = null,
        tx_semaphore_suspended_count: UINT = 0,
        ra8_slot: ULONG = 0,
        ra8_magic: ULONG = 0,
    };

    pub const TxMutex = extern struct {
        tx_mutex_id: ULONG = 0,
        tx_mutex_name: ?[*:0]CHAR = null,
        tx_mutex_ownership_count: UINT = 0,
        tx_mutex_owner: ?*TargetTypes.TxThread = null,
        tx_mutex_inherit: UINT = 0,
        tx_mutex_original_priority: UINT = 0,
        tx_mutex_suspension_list: ?*TargetTypes.TxThread = null,
        tx_mutex_suspended_count: UINT = 0,
        tx_mutex_created_next: ?*@This() = null,
        tx_mutex_created_previous: ?*@This() = null,
        tx_mutex_owned_next: ?*@This() = null,
        tx_mutex_owned_previous: ?*@This() = null,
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
        tx_queue_suspension_list: ?*TargetTypes.TxThread = null,
        tx_queue_suspended_count: UINT = 0,
        ra8_slot: ULONG = 0,
        ra8_magic: ULONG = 0,
    };

    pub const TxBytePool = extern struct {
        tx_byte_pool_id: ULONG = 0,
        tx_byte_pool_name: ?[*:0]CHAR = null,
        tx_byte_pool_available: ULONG = 0,
        tx_byte_pool_fragments: UINT = 0,
        tx_byte_pool_list: ?[*]UCHAR = null,
        tx_byte_pool_search: ?[*]UCHAR = null,
        tx_byte_pool_start: ?[*]UCHAR = null,
        tx_byte_pool_size: ULONG = 0,
        tx_byte_pool_owner: ?*TargetTypes.TxThread = null,
        tx_byte_pool_suspension_list: ?*TargetTypes.TxThread = null,
        tx_byte_pool_suspended_count: UINT = 0,
        tx_byte_pool_created_next: ?*@This() = null,
        ra8_magic: ULONG = 0,
    };
};

const HostTypes = struct {
    pub const TxBytePool = extern struct {
        magic: u32 = 0,
        start: ?[*]UCHAR = null,
        size: u32 = 0,
        cursor: u32 = 0,
        live: u32 = 0,
    };

    pub const TxQueue = extern struct {
        magic: u32 = 0,
        storage: ?[*]ULONG = null,
        words: u32 = 0,
        capacity: u32 = 0,
        count: u32 = 0,
        head: u32 = 0,
        last_wait: ULONG = 0,
    };

    pub const TxSemaphore = extern struct {
        magic: u32 = 0,
        count: ULONG = 0,
        last_wait: ULONG = 0,
    };

    pub const TxMutex = extern struct {
        magic: u32 = 0,
        owned: ULONG = 0,
        inherit: UINT = 0,
    };

    pub const TxThread = extern struct {
        magic: u32 = 0,
        entry: ?*const fn (ULONG) callconv(.c) void = null,
        input: ULONG = 0,
        priority: UINT = 0,
        stack_size: ULONG = 0,
        terminated: bool = false,
    };

    pub const TxTimer = extern struct {
        magic: u32 = 0,
        expiry: ?*const fn (ULONG) callconv(.c) void = null,
        input: ULONG = 0,
        initial: ULONG = 0,
        reschedule: ULONG = 0,
        active: bool = false,
    };
};

const Active = if (is_freestanding) TargetTypes else HostTypes;

pub const TxTimer = Active.TxTimer;
pub const TxThread = Active.TxThread;
pub const TxSemaphore = Active.TxSemaphore;
pub const TxMutex = Active.TxMutex;
pub const TxQueue = Active.TxQueue;
pub const TxBytePool = Active.TxBytePool;

const TargetExtern = if (is_freestanding) struct {
    pub extern fn _tx_byte_pool_create(pool: *TxBytePool, name: ?[*:0]CHAR, start: *anyopaque, size: ULONG) callconv(.c) UINT;
    pub extern fn _tx_byte_pool_delete(pool: *TxBytePool) callconv(.c) UINT;
    pub extern fn _tx_byte_allocate(pool: *TxBytePool, out: *?*anyopaque, size: ULONG, wait: ULONG) callconv(.c) UINT;
    pub extern fn _tx_byte_release(mem: ?*anyopaque) callconv(.c) UINT;
    pub extern fn _tx_byte_pool_info_get(
        pool: *TxBytePool,
        name: ?*?[*:0]CHAR,
        avail: ?*ULONG,
        frags: ?*ULONG,
        first_s: ?*anyopaque,
        susp: ?*ULONG,
        next_p: ?*?*TxBytePool,
    ) callconv(.c) UINT;
    pub extern fn _tx_queue_create(q: *TxQueue, name: ?[*:0]CHAR, words: UINT, start: ?*anyopaque, size: ULONG) callconv(.c) UINT;
    pub extern fn _tx_queue_delete(q: *TxQueue) callconv(.c) UINT;
    pub extern fn _tx_queue_flush(q: *TxQueue) callconv(.c) UINT;
    pub extern fn _tx_queue_send(q: *TxQueue, src: ?*anyopaque, wait: ULONG) callconv(.c) UINT;
    pub extern fn _tx_queue_receive(q: *TxQueue, dst: ?*anyopaque, wait: ULONG) callconv(.c) UINT;
    pub extern fn _tx_mutex_create(m: *TxMutex, name: ?[*:0]CHAR, inherit: UINT) callconv(.c) UINT;
    pub extern fn _tx_mutex_delete(m: *TxMutex) callconv(.c) UINT;
    pub extern fn _tx_mutex_get(m: *TxMutex, wait: ULONG) callconv(.c) UINT;
    pub extern fn _tx_mutex_put(m: *TxMutex) callconv(.c) UINT;
    pub extern fn _tx_semaphore_create(s: *TxSemaphore, name: ?[*:0]CHAR, init_cnt: ULONG) callconv(.c) UINT;
    pub extern fn _tx_semaphore_delete(s: *TxSemaphore) callconv(.c) UINT;
    pub extern fn _tx_semaphore_get(s: *TxSemaphore, wait: ULONG) callconv(.c) UINT;
    pub extern fn _tx_semaphore_put(s: *TxSemaphore) callconv(.c) UINT;
    pub extern fn _tx_thread_create(
        t: *TxThread,
        name: ?[*:0]CHAR,
        entry: ?*const fn (ULONG) callconv(.c) void,
        input: ULONG,
        stack: *anyopaque,
        stack_size: ULONG,
        prio: UINT,
        thresh: UINT,
        slice: ULONG,
        auto_start: UINT,
    ) callconv(.c) UINT;
    pub extern fn _tx_thread_terminate(t: *TxThread) callconv(.c) UINT;
    pub extern fn _tx_thread_delete(t: *TxThread) callconv(.c) UINT;
    pub extern fn _tx_thread_sleep(ticks: ULONG) callconv(.c) UINT;
    pub extern fn _tx_thread_relinquish() callconv(.c) void;
    pub extern fn _tx_timer_create(
        tmr: *TxTimer,
        name: ?[*:0]CHAR,
        expiry: ?*const fn (ULONG) callconv(.c) void,
        input: ULONG,
        init_ticks: ULONG,
        resched: ULONG,
        auto_act: UINT,
    ) callconv(.c) UINT;
    pub extern fn _tx_timer_deactivate(tmr: *TxTimer) callconv(.c) UINT;
    pub extern fn _tx_timer_delete(tmr: *TxTimer) callconv(.c) UINT;
    pub extern fn _tx_time_get() callconv(.c) ULONG;
} else struct {
    pub extern var g_ra8_esp_hosted_tx_shim: TxShimState;
};

fn shimEnter(family: TxShimFamily) ?UINT {
    const idx = @backingInt(family);
    TargetExtern.g_ra8_esp_hosted_tx_shim.calls[idx] += 1;
    if (!TargetExtern.g_ra8_esp_hosted_tx_shim.armed[idx]) return null;
    TargetExtern.g_ra8_esp_hosted_tx_shim.armed[idx] = false;
    return TargetExtern.g_ra8_esp_hosted_tx_shim.status[idx];
}

pub fn bytePoolCreate(pool: *TxBytePool, name: ?[*:0]CHAR, start: *anyopaque, size: ULONG) UINT {
    if (is_freestanding) return TargetExtern._tx_byte_pool_create(pool, name, start, size);
    if (shimEnter(.pool)) |inj| return inj;
    pool.* = .{ .magic = shim_magic, .start = @ptrCast(start), .size = size };
    return TX_SUCCESS;
}

pub fn bytePoolDelete(pool: *TxBytePool) UINT {
    if (is_freestanding) return TargetExtern._tx_byte_pool_delete(pool);
    if (shimEnter(.pool)) |inj| return inj;
    if (pool.magic != shim_magic) return TX_POOL_ERROR;
    pool.* = .{};
    return TX_SUCCESS;
}

pub fn byteAllocate(pool: *TxBytePool, out: *?*anyopaque, size: ULONG, wait: ULONG) UINT {
    if (is_freestanding) return TargetExtern._tx_byte_allocate(pool, out, size, wait);
    if (shimEnter(.pool)) |inj| {
        out.* = null;
        return inj;
    }
    if (pool.magic != shim_magic) return TX_POOL_ERROR;
    out.* = null;
    const align_mask = shim_pool_align - 1;
    const need: u32 = ((size + align_mask) & ~align_mask) + shim_pool_hdr;
    const cursor: u32 = (pool.cursor + align_mask) & ~align_mask;
    if (need > pool.size or cursor > pool.size - need) return TX_NO_MEMORY;
    const start = pool.start orelse return TX_POOL_ERROR;
    pool.cursor = cursor + need;
    pool.live += 1;
    out.* = @ptrCast(start + cursor + shim_pool_hdr);
    return TX_SUCCESS;
}

pub fn byteRelease(mem: ?*anyopaque) UINT {
    if (is_freestanding) return TargetExtern._tx_byte_release(mem);
    if (shimEnter(.pool)) |inj| return inj;
    return if (mem == null) TX_PTR_ERROR else TX_SUCCESS;
}

pub fn bytePoolInfoGet(pool: *TxBytePool, avail: ?*ULONG, frags: ?*ULONG) UINT {
    if (is_freestanding) return TargetExtern._tx_byte_pool_info_get(pool, null, avail, frags, null, null, null);
    if (shimEnter(.pool)) |inj| return inj;
    if (pool.magic != shim_magic) return TX_POOL_ERROR;
    if (avail) |a| a.* = pool.size - pool.cursor;
    if (frags) |f| f.* = pool.live + 1;
    return TX_SUCCESS;
}

pub fn queueCreate(q: *TxQueue, name: ?[*:0]CHAR, words: UINT, start: ?*anyopaque, size: ULONG) UINT {
    if (is_freestanding) return TargetExtern._tx_queue_create(q, name, words, start, size);
    if (shimEnter(.queue)) |inj| return inj;
    const raw_start = start orelse return TX_QUEUE_ERROR;
    if (words == 0 or words > TX_16_ULONG) return TX_SIZE_ERROR;
    const cap: u32 = size / (words * @sizeOf(ULONG));
    if (cap == 0 or cap > shim_queue_cap_max) return TX_SIZE_ERROR;
    q.* = .{ .magic = shim_magic, .storage = @ptrCast(@alignCast(raw_start)), .words = words, .capacity = cap };
    return TX_SUCCESS;
}

pub fn queueDelete(q: *TxQueue) UINT {
    if (is_freestanding) return TargetExtern._tx_queue_delete(q);
    if (shimEnter(.queue)) |inj| return inj;
    if (q.magic != shim_magic) return TX_QUEUE_ERROR;
    q.* = .{};
    return TX_SUCCESS;
}

pub fn queueFlush(q: *TxQueue) UINT {
    if (is_freestanding) return TargetExtern._tx_queue_flush(q);
    if (shimEnter(.queue)) |inj| return inj;
    if (q.magic != shim_magic) return TX_QUEUE_ERROR;
    q.count = 0;
    q.head = 0;
    return TX_SUCCESS;
}

pub fn queueSend(q: *TxQueue, src: ?*anyopaque, wait: ULONG) UINT {
    if (is_freestanding) return TargetExtern._tx_queue_send(q, src, wait);
    if (shimEnter(.queue)) |inj| return inj;
    if (q.magic != shim_magic) return TX_QUEUE_ERROR;
    q.last_wait = wait;
    const s = src orelse return TX_PTR_ERROR;
    if (q.count >= q.capacity) return TX_QUEUE_FULL;
    const storage = q.storage orelse return TX_QUEUE_ERROR;
    const slot = (q.head + q.count) % q.capacity;
    const nbytes = @as(usize, q.words) * @sizeOf(ULONG);
    @memcpy(@as([*]u8, @ptrCast(storage + @as(usize, slot) * q.words))[0..nbytes], @as([*]const u8, @ptrCast(s))[0..nbytes]);
    q.count += 1;
    return TX_SUCCESS;
}

pub fn queueReceive(q: *TxQueue, dst: ?*anyopaque, wait: ULONG) UINT {
    if (is_freestanding) return TargetExtern._tx_queue_receive(q, dst, wait);
    if (shimEnter(.queue)) |inj| return inj;
    if (q.magic != shim_magic) return TX_QUEUE_ERROR;
    q.last_wait = wait;
    const d = dst orelse return TX_PTR_ERROR;
    if (q.count == 0) return TX_QUEUE_EMPTY;
    const storage = q.storage orelse return TX_QUEUE_ERROR;
    const nbytes = @as(usize, q.words) * @sizeOf(ULONG);
    @memcpy(@as([*]u8, @ptrCast(d))[0..nbytes], @as([*]const u8, @ptrCast(storage + @as(usize, q.head) * q.words))[0..nbytes]);
    q.head = (q.head + 1) % q.capacity;
    q.count -= 1;
    return TX_SUCCESS;
}

pub fn mutexCreate(m: *TxMutex, name: ?[*:0]CHAR, inherit: UINT) UINT {
    if (is_freestanding) return TargetExtern._tx_mutex_create(m, name, inherit);
    if (shimEnter(.mutex)) |inj| return inj;
    m.* = .{ .magic = shim_magic, .owned = 0, .inherit = inherit };
    return TX_SUCCESS;
}

pub fn mutexDelete(m: *TxMutex) UINT {
    if (is_freestanding) return TargetExtern._tx_mutex_delete(m);
    if (shimEnter(.mutex)) |inj| return inj;
    if (m.magic != shim_magic) return TX_MUTEX_ERROR;
    m.* = .{};
    return TX_SUCCESS;
}

pub fn mutexGet(m: *TxMutex, wait: ULONG) UINT {
    if (is_freestanding) return TargetExtern._tx_mutex_get(m, wait);
    if (shimEnter(.mutex)) |inj| return inj;
    if (m.magic != shim_magic) return TX_MUTEX_ERROR;
    m.owned += 1;
    return TX_SUCCESS;
}

pub fn mutexPut(m: *TxMutex) UINT {
    if (is_freestanding) return TargetExtern._tx_mutex_put(m);
    if (shimEnter(.mutex)) |inj| return inj;
    if (m.magic != shim_magic) return TX_MUTEX_ERROR;
    if (m.owned == 0) return TX_NOT_OWNED;
    m.owned -= 1;
    return TX_SUCCESS;
}

pub fn semaphoreCreate(s: *TxSemaphore, name: ?[*:0]CHAR, init_cnt: ULONG) UINT {
    if (is_freestanding) return TargetExtern._tx_semaphore_create(s, name, init_cnt);
    if (shimEnter(.semaphore)) |inj| return inj;
    s.* = .{ .magic = shim_magic, .count = init_cnt, .last_wait = 0 };
    return TX_SUCCESS;
}

pub fn semaphoreDelete(s: *TxSemaphore) UINT {
    if (is_freestanding) return TargetExtern._tx_semaphore_delete(s);
    if (shimEnter(.semaphore)) |inj| return inj;
    if (s.magic != shim_magic) return TX_SEMAPHORE_ERROR;
    s.* = .{};
    return TX_SUCCESS;
}

pub fn semaphoreGet(s: *TxSemaphore, wait: ULONG) UINT {
    if (is_freestanding) return TargetExtern._tx_semaphore_get(s, wait);
    if (shimEnter(.semaphore)) |inj| return inj;
    if (s.magic != shim_magic) return TX_SEMAPHORE_ERROR;
    s.last_wait = wait;
    if (s.count == 0) return TX_NO_INSTANCE;
    s.count -= 1;
    return TX_SUCCESS;
}

pub fn semaphorePut(s: *TxSemaphore) UINT {
    if (is_freestanding) return TargetExtern._tx_semaphore_put(s);
    if (shimEnter(.semaphore)) |inj| return inj;
    if (s.magic != shim_magic) return TX_SEMAPHORE_ERROR;
    s.count += 1;
    return TX_SUCCESS;
}

pub fn threadCreate(
    t: *TxThread,
    name: ?[*:0]CHAR,
    entry: ?*const fn (ULONG) callconv(.c) void,
    input: ULONG,
    stack: *anyopaque,
    stack_size: ULONG,
    prio: UINT,
    thresh: UINT,
    slice: ULONG,
    auto_start: UINT,
) UINT {
    if (is_freestanding) {
        return TargetExtern._tx_thread_create(t, name, entry, input, stack, stack_size, prio, thresh, slice, auto_start);
    }
    if (shimEnter(.thread)) |inj| return inj;
    if (entry == null) return TX_THREAD_ERROR;
    t.* = .{ .magic = shim_magic, .entry = entry, .input = input, .priority = prio, .stack_size = stack_size };
    return TX_SUCCESS;
}

pub fn threadTerminate(t: *TxThread) UINT {
    if (is_freestanding) return TargetExtern._tx_thread_terminate(t);
    if (shimEnter(.thread)) |inj| return inj;
    if (t.magic != shim_magic) return TX_THREAD_ERROR;
    t.terminated = true;
    return TX_SUCCESS;
}

pub fn threadDelete(t: *TxThread) UINT {
    if (is_freestanding) return TargetExtern._tx_thread_delete(t);
    if (shimEnter(.thread)) |inj| return inj;
    if (t.magic != shim_magic) return TX_THREAD_ERROR;
    t.* = .{};
    return TX_SUCCESS;
}

pub fn threadSleep(ticks: ULONG) UINT {
    if (is_freestanding) return TargetExtern._tx_thread_sleep(ticks);
    if (shimEnter(.thread)) |inj| return inj;
    TargetExtern.g_ra8_esp_hosted_tx_shim.sleeps += 1;
    TargetExtern.g_ra8_esp_hosted_tx_shim.last_sleep = ticks;
    TargetExtern.g_ra8_esp_hosted_tx_shim.ticks +%= ticks;
    return TX_SUCCESS;
}

pub fn threadRelinquish() void {
    if (is_freestanding) {
        TargetExtern._tx_thread_relinquish();
        return;
    }
    TargetExtern.g_ra8_esp_hosted_tx_shim.relinquishes += 1;
}

pub fn timerCreate(
    tmr: *TxTimer,
    name: ?[*:0]CHAR,
    expiry: ?*const fn (ULONG) callconv(.c) void,
    input: ULONG,
    init_ticks: ULONG,
    resched: ULONG,
    auto_act: UINT,
) UINT {
    if (is_freestanding) return TargetExtern._tx_timer_create(tmr, name, expiry, input, init_ticks, resched, auto_act);
    if (shimEnter(.timer)) |inj| return inj;
    if (expiry == null) return TX_TIMER_ERROR;
    if (init_ticks == 0) return TX_TICK_ERROR;
    tmr.* = .{
        .magic = shim_magic,
        .expiry = expiry,
        .input = input,
        .initial = init_ticks,
        .reschedule = resched,
        .active = (auto_act == TX_AUTO_ACTIVATE),
    };
    return TX_SUCCESS;
}

pub fn timerDeactivate(tmr: *TxTimer) UINT {
    if (is_freestanding) return TargetExtern._tx_timer_deactivate(tmr);
    if (shimEnter(.timer)) |inj| return inj;
    if (tmr.magic != shim_magic) return TX_TIMER_ERROR;
    tmr.active = false;
    return TX_SUCCESS;
}

pub fn timerDelete(tmr: *TxTimer) UINT {
    if (is_freestanding) return TargetExtern._tx_timer_delete(tmr);
    if (shimEnter(.timer)) |inj| return inj;
    if (tmr.magic != shim_magic) return TX_TIMER_ERROR;
    tmr.* = .{};
    return TX_SUCCESS;
}

pub fn timeGet() ULONG {
    if (is_freestanding) return TargetExtern._tx_time_get();
    _ = shimEnter(.time);
    return TargetExtern.g_ra8_esp_hosted_tx_shim.ticks;
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig `fw_rtos` (`_tx_*` ABI) substrate for `ra8_esp_hosted_*` units: routes to `_tx_*`
//! on freestanding ARM targets and to the injectable `g_ra8_esp_hosted_tx_shim`
//! model on host unit-test builds.

const builtin = @import("builtin");
const std = @import("std");

pub const is_freestanding = builtin.os.tag == .freestanding;

const shared_tx = @import("tx_types");

pub const TxWord = if (is_freestanding) usize else u32;

// External compatibility aliases (used by `tests/misc/tests/ra8_esp_hosted_*`).
pub const ULONG = TxWord;
pub const UINT = u32;

pub const TxError = error{
    PoolError,
    PtrError,
    SizeError,
    QueueError,
    QueueEmpty,
    QueueFull,
    SemaphoreError,
    NoInstance,
    ThreadError,
    NoMemory,
    TimerError,
    TickError,
    MutexError,
    NotOwned,
    Other,
};

pub fn checkStatus(status: u32) TxError!void {
    return switch (status) {
        TX_SUCCESS => {},
        TX_POOL_ERROR => error.PoolError,
        TX_PTR_ERROR => error.PtrError,
        TX_SIZE_ERROR => error.SizeError,
        TX_QUEUE_ERROR => error.QueueError,
        TX_QUEUE_EMPTY => error.QueueEmpty,
        TX_QUEUE_FULL => error.QueueFull,
        TX_SEMAPHORE_ERROR => error.SemaphoreError,
        TX_NO_INSTANCE => error.NoInstance,
        TX_THREAD_ERROR => error.ThreadError,
        TX_NO_MEMORY => error.NoMemory,
        TX_TIMER_ERROR => error.TimerError,
        TX_TICK_ERROR => error.TickError,
        TX_MUTEX_ERROR => error.MutexError,
        TX_NOT_OWNED => error.NotOwned,
        else => error.Other,
    };
}

pub const TX_SUCCESS = shared_tx.TX_SUCCESS;
pub const TX_POOL_ERROR = shared_tx.TX_POOL_ERROR;
pub const TX_PTR_ERROR = shared_tx.TX_PTR_ERROR;
pub const TX_SIZE_ERROR = shared_tx.TX_SIZE_ERROR;
pub const TX_QUEUE_ERROR = shared_tx.TX_QUEUE_ERROR;
pub const TX_QUEUE_EMPTY = shared_tx.TX_QUEUE_EMPTY;
pub const TX_QUEUE_FULL = shared_tx.TX_QUEUE_FULL;
pub const TX_SEMAPHORE_ERROR = shared_tx.TX_SEMAPHORE_ERROR;
pub const TX_NO_INSTANCE = shared_tx.TX_NO_INSTANCE;
pub const TX_THREAD_ERROR = shared_tx.TX_THREAD_ERROR;
pub const TX_NO_MEMORY = shared_tx.TX_NO_MEMORY;
pub const TX_TIMER_ERROR = shared_tx.TX_TIMER_ERROR;
pub const TX_TICK_ERROR = shared_tx.TX_TICK_ERROR;
pub const TX_MUTEX_ERROR = shared_tx.TX_MUTEX_ERROR;
pub const TX_NOT_OWNED = shared_tx.TX_NOT_OWNED;

pub const TX_NO_WAIT: TxWord = 0;
pub const TX_WAIT_FOREVER: TxWord = 0xFFFFFFFF;
pub const TX_16_ULONG = shared_tx.TX_16_ULONG;
pub const TX_AUTO_START = shared_tx.TX_AUTO_START;
pub const TX_AUTO_ACTIVATE = shared_tx.TX_AUTO_ACTIVATE;
pub const TX_INHERIT = shared_tx.TX_INHERIT;
pub const TX_NO_TIME_SLICE: TxWord = 0;
pub const TX_MINIMUM_STACK = shared_tx.TX_MINIMUM_STACK;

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
    ticks: TxWord = 0,
    status: [shim_family_count]u32 = @splat(0),
    armed: [shim_family_count]bool = @splat(false),
    calls: [shim_family_count]u32 = @splat(0),
    sleeps: u32 = 0,
    last_sleep: TxWord = 0,
    relinquishes: u32 = 0,
};

const TargetTypes = shared_tx;

const HostTypes = struct {
    pub const TxBytePool = extern struct {
        magic: u32 = 0,
        start: ?[*]u8 = null,
        size: u32 = 0,
        cursor: u32 = 0,
        live: u32 = 0,
    };

    pub const TxQueue = extern struct {
        magic: u32 = 0,
        storage: ?[*]TxWord = null,
        words: u32 = 0,
        capacity: u32 = 0,
        count: u32 = 0,
        head: u32 = 0,
        last_wait: TxWord = 0,
    };

    pub const TxSemaphore = extern struct {
        magic: u32 = 0,
        count: TxWord = 0,
        last_wait: TxWord = 0,
    };

    pub const TxMutex = extern struct {
        magic: u32 = 0,
        owned: TxWord = 0,
        inherit: u32 = 0,
    };

    pub const TxThread = extern struct {
        magic: u32 = 0,
        entry: ?*const fn (TxWord) void = null,
        input: TxWord = 0,
        priority: u32 = 0,
        stack_size: TxWord = 0,
        terminated: bool = false,
    };

    pub const TxTimer = extern struct {
        magic: u32 = 0,
        expiry: ?*const fn (TxWord) void = null,
        input: TxWord = 0,
        initial: TxWord = 0,
        reschedule: TxWord = 0,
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

pub const TargetExtern = if (is_freestanding) shared_tx else struct {
    pub var g_ra8_esp_hosted_tx_shim: TxShimState = .{};
};

fn shimEnter(family: TxShimFamily) ?u32 {
    const idx = @backingInt(family);
    TargetExtern.g_ra8_esp_hosted_tx_shim.calls[idx] += 1;
    if (!TargetExtern.g_ra8_esp_hosted_tx_shim.armed[idx]) return null;
    TargetExtern.g_ra8_esp_hosted_tx_shim.armed[idx] = false;
    return TargetExtern.g_ra8_esp_hosted_tx_shim.status[idx];
}

pub fn bytePoolCreate(pool: *TxBytePool, name: ?[*:0]u8, start: *anyopaque, size: TxWord) u32 {
    if (is_freestanding) return TargetExtern._tx_byte_pool_create(pool, name, start, size);
    if (shimEnter(.pool)) |inj| return inj;
    pool.* = .{ .magic = shim_magic, .start = @ptrCast(start), .size = size };
    return TX_SUCCESS;
}

pub fn bytePoolDelete(pool: *TxBytePool) u32 {
    if (is_freestanding) return TargetExtern._tx_byte_pool_delete(pool);
    if (shimEnter(.pool)) |inj| return inj;
    if (pool.magic != shim_magic) return TX_POOL_ERROR;
    pool.* = .{};
    return TX_SUCCESS;
}

pub fn byteAllocate(pool: *TxBytePool, out: *?*anyopaque, size: TxWord, wait: TxWord) u32 {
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

pub fn byteRelease(mem: ?*anyopaque) u32 {
    if (is_freestanding) return TargetExtern._tx_byte_release(mem);
    if (shimEnter(.pool)) |inj| return inj;
    return if (mem == null) TX_PTR_ERROR else TX_SUCCESS;
}

pub fn bytePoolInfoGet(pool: *TxBytePool, avail: ?*TxWord, frags: ?*TxWord) u32 {
    if (is_freestanding) return TargetExtern._tx_byte_pool_info_get(pool, null, avail, frags, null, null, null);
    if (shimEnter(.pool)) |inj| return inj;
    if (pool.magic != shim_magic) return TX_POOL_ERROR;
    if (avail) |a| a.* = pool.size - pool.cursor;
    if (frags) |f| f.* = pool.live + 1;
    return TX_SUCCESS;
}

pub fn queueCreate(q: *TxQueue, name: ?[*:0]u8, words: u32, start: ?*anyopaque, size: TxWord) u32 {
    if (is_freestanding) return TargetExtern._tx_queue_create(q, name, words, start, size);
    if (shimEnter(.queue)) |inj| return inj;
    const raw_start = start orelse return TX_QUEUE_ERROR;
    if (words == 0 or words > TX_16_ULONG) return TX_SIZE_ERROR;
    const cap: u32 = size / (words * @sizeOf(TxWord));
    if (cap == 0 or cap > shim_queue_cap_max) return TX_SIZE_ERROR;
    q.* = .{ .magic = shim_magic, .storage = @ptrCast(@alignCast(raw_start)), .words = words, .capacity = cap };
    return TX_SUCCESS;
}

pub fn queueDelete(q: *TxQueue) u32 {
    if (is_freestanding) return TargetExtern._tx_queue_delete(q);
    if (shimEnter(.queue)) |inj| return inj;
    if (q.magic != shim_magic) return TX_QUEUE_ERROR;
    q.* = .{};
    return TX_SUCCESS;
}

pub fn queueFlush(q: *TxQueue) u32 {
    if (is_freestanding) return TargetExtern._tx_queue_flush(q);
    if (shimEnter(.queue)) |inj| return inj;
    if (q.magic != shim_magic) return TX_QUEUE_ERROR;
    q.count = 0;
    q.head = 0;
    return TX_SUCCESS;
}

pub fn queueSend(q: *TxQueue, src: ?*anyopaque, wait: TxWord) u32 {
    if (is_freestanding) return TargetExtern._tx_queue_send(q, src, wait);
    if (shimEnter(.queue)) |inj| return inj;
    if (q.magic != shim_magic) return TX_QUEUE_ERROR;
    q.last_wait = wait;
    const s = src orelse return TX_PTR_ERROR;
    if (q.count >= q.capacity) return TX_QUEUE_FULL;
    const storage = q.storage orelse return TX_QUEUE_ERROR;
    const slot = (q.head + q.count) % q.capacity;
    const nbytes = @as(usize, q.words) * @sizeOf(TxWord);
    @memcpy(@as([*]u8, @ptrCast(storage + @as(usize, slot) * q.words))[0..nbytes], @as([*]const u8, @ptrCast(s))[0..nbytes]);
    q.count += 1;
    return TX_SUCCESS;
}

pub fn queueReceive(q: *TxQueue, dst: ?*anyopaque, wait: TxWord) u32 {
    if (is_freestanding) return TargetExtern._tx_queue_receive(q, dst, wait);
    if (shimEnter(.queue)) |inj| return inj;
    if (q.magic != shim_magic) return TX_QUEUE_ERROR;
    q.last_wait = wait;
    const d = dst orelse return TX_PTR_ERROR;
    if (q.count == 0) return TX_QUEUE_EMPTY;
    const storage = q.storage orelse return TX_QUEUE_ERROR;
    const nbytes = @as(usize, q.words) * @sizeOf(TxWord);
    @memcpy(@as([*]u8, @ptrCast(d))[0..nbytes], @as([*]const u8, @ptrCast(storage + @as(usize, q.head) * q.words))[0..nbytes]);
    q.head = (q.head + 1) % q.capacity;
    q.count -= 1;
    return TX_SUCCESS;
}

pub fn mutexCreate(m: *TxMutex, name: ?[*:0]u8, inherit: u32) u32 {
    if (is_freestanding) return TargetExtern._tx_mutex_create(m, name, inherit);
    if (shimEnter(.mutex)) |inj| return inj;
    m.* = .{ .magic = shim_magic, .owned = 0, .inherit = inherit };
    return TX_SUCCESS;
}

pub fn mutexDelete(m: *TxMutex) u32 {
    if (is_freestanding) return TargetExtern._tx_mutex_delete(m);
    if (shimEnter(.mutex)) |inj| return inj;
    if (m.magic != shim_magic) return TX_MUTEX_ERROR;
    m.* = .{};
    return TX_SUCCESS;
}

pub fn mutexGet(m: *TxMutex, wait: TxWord) u32 {
    if (is_freestanding) return TargetExtern._tx_mutex_get(m, wait);
    if (shimEnter(.mutex)) |inj| return inj;
    if (m.magic != shim_magic) return TX_MUTEX_ERROR;
    m.owned += 1;
    return TX_SUCCESS;
}

pub fn mutexPut(m: *TxMutex) u32 {
    if (is_freestanding) return TargetExtern._tx_mutex_put(m);
    if (shimEnter(.mutex)) |inj| return inj;
    if (m.magic != shim_magic) return TX_MUTEX_ERROR;
    if (m.owned == 0) return TX_NOT_OWNED;
    m.owned -= 1;
    return TX_SUCCESS;
}

pub fn semaphoreCreate(s: *TxSemaphore, name: ?[*:0]u8, init_cnt: TxWord) u32 {
    if (is_freestanding) return TargetExtern._tx_semaphore_create(s, name, init_cnt);
    if (shimEnter(.semaphore)) |inj| return inj;
    s.* = .{ .magic = shim_magic, .count = init_cnt, .last_wait = 0 };
    return TX_SUCCESS;
}

pub fn semaphoreDelete(s: *TxSemaphore) u32 {
    if (is_freestanding) return TargetExtern._tx_semaphore_delete(s);
    if (shimEnter(.semaphore)) |inj| return inj;
    if (s.magic != shim_magic) return TX_SEMAPHORE_ERROR;
    s.* = .{};
    return TX_SUCCESS;
}

pub fn semaphoreGet(s: *TxSemaphore, wait: TxWord) u32 {
    if (is_freestanding) return TargetExtern._tx_semaphore_get(s, wait);
    if (shimEnter(.semaphore)) |inj| return inj;
    if (s.magic != shim_magic) return TX_SEMAPHORE_ERROR;
    s.last_wait = wait;
    if (s.count == 0) return TX_NO_INSTANCE;
    s.count -= 1;
    return TX_SUCCESS;
}

pub fn semaphorePut(s: *TxSemaphore) u32 {
    if (is_freestanding) return TargetExtern._tx_semaphore_put(s);
    if (shimEnter(.semaphore)) |inj| return inj;
    if (s.magic != shim_magic) return TX_SEMAPHORE_ERROR;
    s.count += 1;
    return TX_SUCCESS;
}

pub fn threadCreate(
    t: *TxThread,
    name: ?[*:0]u8,
    entry: ?*const fn (TxWord) void,
    input: TxWord,
    stack: *anyopaque,
    stack_size: TxWord,
    prio: u32,
    thresh: u32,
    slice: TxWord,
    auto_start: u32,
) u32 {
    if (is_freestanding) {
        return TargetExtern._tx_thread_create(t, name, entry, input, stack, stack_size, prio, thresh, slice, auto_start);
    }
    if (shimEnter(.thread)) |inj| return inj;
    if (entry == null) return TX_THREAD_ERROR;
    t.* = .{ .magic = shim_magic, .entry = entry, .input = input, .priority = prio, .stack_size = stack_size };
    return TX_SUCCESS;
}

pub fn threadTerminate(t: *TxThread) u32 {
    if (is_freestanding) return TargetExtern._tx_thread_terminate(t);
    if (shimEnter(.thread)) |inj| return inj;
    if (t.magic != shim_magic) return TX_THREAD_ERROR;
    t.terminated = true;
    return TX_SUCCESS;
}

pub fn threadDelete(t: *TxThread) u32 {
    if (is_freestanding) return TargetExtern._tx_thread_delete(t);
    if (shimEnter(.thread)) |inj| return inj;
    if (t.magic != shim_magic) return TX_THREAD_ERROR;
    t.* = .{};
    return TX_SUCCESS;
}

pub fn threadSleep(ticks: TxWord) u32 {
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
    name: ?[*:0]u8,
    expiry: ?*const fn (TxWord) void,
    input: TxWord,
    init_ticks: TxWord,
    resched: TxWord,
    auto_act: u32,
) u32 {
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

pub fn timerDeactivate(tmr: *TxTimer) u32 {
    if (is_freestanding) return TargetExtern._tx_timer_deactivate(tmr);
    if (shimEnter(.timer)) |inj| return inj;
    if (tmr.magic != shim_magic) return TX_TIMER_ERROR;
    tmr.active = false;
    return TX_SUCCESS;
}

pub fn timerDelete(tmr: *TxTimer) u32 {
    if (is_freestanding) return TargetExtern._tx_timer_delete(tmr);
    if (shimEnter(.timer)) |inj| return inj;
    if (tmr.magic != shim_magic) return TX_TIMER_ERROR;
    tmr.* = .{};
    return TX_SUCCESS;
}

pub fn timeGet() TxWord {
    if (is_freestanding) return TargetExtern._tx_time_get();
    _ = shimEnter(.time);
    return TargetExtern.g_ra8_esp_hosted_tx_shim.ticks;
}

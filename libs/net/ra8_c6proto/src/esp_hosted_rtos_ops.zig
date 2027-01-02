//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native `fw_rtos` substrate for `ra8_esp_hosted_*` units:
//! - `rtos_backend == 1` (freestanding ARM): binds directly to `rtos_runtime`
//! - `rtos_backend == 2` (Linux host): binds directly to `posix_runtime`
//! - `rtos_backend == 0` (host unit tests): uses the injectable `g_ra8_esp_hosted_rtos_shim` model.

const builtin = @import("builtin");
const std = @import("std");
const rtos_opts = @import("c6proto_rtos_options");

pub const use_rtos = !builtin.is_test and rtos_opts.rtos_backend == 1 and builtin.os.tag == .freestanding;
pub const use_posix = false;
pub const use_shim = !use_rtos and !use_posix;

pub const Word = if (use_rtos) usize else u32;
pub const StatusCode = u32;

pub const status_ok: StatusCode = 0x00;
pub const status_pool_error: StatusCode = 0x02;
pub const status_ptr_error: StatusCode = 0x03;
pub const status_size_error: StatusCode = 0x05;
pub const status_queue_error: StatusCode = 0x09;
pub const status_queue_empty: StatusCode = 0x0A;
pub const status_queue_full: StatusCode = 0x0B;
pub const status_semaphore_error: StatusCode = 0x0C;
pub const status_no_instance: StatusCode = 0x0D;
pub const status_thread_error: StatusCode = 0x0E;
pub const status_no_memory: StatusCode = 0x10;
pub const status_timer_error: StatusCode = 0x15;
pub const status_tick_error: StatusCode = 0x16;
pub const status_mutex_error: StatusCode = 0x1C;
pub const status_not_owned: StatusCode = 0x1E;

pub const wait_none: Word = 0;
pub const wait_forever: Word = 0xFFFF_FFFF;
pub const min_stack_bytes: u32 = 200;

pub const RtosError = error{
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

pub fn checkStatus(status: StatusCode) RtosError!void {
    return switch (status) {
        status_ok => {},
        status_pool_error => error.PoolError,
        status_ptr_error => error.PtrError,
        status_size_error => error.SizeError,
        status_queue_error => error.QueueError,
        status_queue_empty => error.QueueEmpty,
        status_queue_full => error.QueueFull,
        status_semaphore_error => error.SemaphoreError,
        status_no_instance => error.NoInstance,
        status_thread_error => error.ThreadError,
        status_no_memory => error.NoMemory,
        status_timer_error => error.TimerError,
        status_tick_error => error.TickError,
        status_mutex_error => error.MutexError,
        status_not_owned => error.NotOwned,
        else => error.Other,
    };
}

pub const shim_magic: u32 = 0x5254_5348; // "RTSH"

pub const RtosShimFamily = enum(u8) {
    pool = 0,
    queue = 1,
    mutex = 2,
    semaphore = 3,
    thread = 4,
    timer = 5,
    time = 6,
};

pub const rtos_shim_family_count: usize = 7;

pub const RtosShimState = struct {
    calls: [rtos_shim_family_count]u32 = @splat(0),
    status: [rtos_shim_family_count]StatusCode = @splat(status_ok),
    armed: [rtos_shim_family_count]bool = @splat(false),
    ticks: Word = 0,
    sleeps: u32 = 0,
    last_sleep: Word = 0,
    relinquishes: u32 = 0,
};

pub var g_ra8_esp_hosted_rtos_shim: RtosShimState = .{};

fn shimEnter(family: RtosShimFamily) ?StatusCode {
    const idx = @backingInt(family);
    g_ra8_esp_hosted_rtos_shim.calls[idx] +%= 1;
    if (g_ra8_esp_hosted_rtos_shim.armed[idx]) {
        g_ra8_esp_hosted_rtos_shim.armed[idx] = false;
        return g_ra8_esp_hosted_rtos_shim.status[idx];
    }
    return null;
}

const ShimChunkHdr = extern struct {
    size: usize,
    used: u8,
};

const shim_hdr_bytes: usize = 16;

comptime {
    std.debug.assert(@sizeOf(ShimChunkHdr) <= shim_hdr_bytes);
}

fn alignUp(v: usize, a: usize) usize {
    return (v + a - 1) & ~(a - 1);
}

pub const RtosBytePool = if (use_rtos)
    @import("rtos_runtime").BytePool
else if (use_posix)
    @import("posix_runtime").BytePool
else
    struct {
        magic: u32 = 0,
        start: ?[*]u8 = null,
        size: usize = 0,
        used: usize = 0,
        allocs: u32 = 0,
    };

pub const RtosQueue = if (use_rtos)
    @import("rtos_runtime").RtQueue
else if (use_posix)
    @import("posix_runtime").RtQueue
else
    struct {
        magic: u32 = 0,
        msg_bytes: u32 = 0,
        capacity: u32 = 0,
        head: u32 = 0,
        tail: u32 = 0,
        count: u32 = 0,
        storage: ?[*]u8 = null,
        last_wait: Word = 0,
    };

pub const RtosMutex = if (use_rtos)
    @import("rtos_runtime").RtMutex
else if (use_posix)
    @import("posix_runtime").RtMutex
else
    struct {
        magic: u32 = 0,
        priority_inherit: bool = false,
        owned: u32 = 0,
    };

pub const RtosSemaphore = if (use_rtos)
    @import("rtos_runtime").RtSemaphore
else if (use_posix)
    @import("posix_runtime").RtSemaphore
else
    struct {
        magic: u32 = 0,
        count: Word = 0,
        last_wait: Word = 0,
    };

pub const RtosThread = if (use_rtos)
    @import("rtos_runtime").Thread
else if (use_posix)
    @import("posix_runtime").Thread
else
    struct {
        magic: u32 = 0,
        entry: ?*const fn (Word) void = null,
        input: Word = 0,
        priority: u32 = 0,
        stack_size: Word = 0,
        terminated: bool = false,
    };

pub const RtosTimer = if (use_rtos)
    @import("rtos_runtime").RtTimer
else if (use_posix)
    @import("posix_runtime").RtTimer
else
    struct {
        magic: u32 = 0,
        expiry: ?*const fn (Word) void = null,
        input: Word = 0,
        initial: Word = 0,
        reschedule: Word = 0,
        active: bool = false,
    };

fn mapRuntimeError(err: anyerror) StatusCode {
    return switch (err) {
        error.OutOfMemory, error.OutOfSlots => status_no_memory,
        error.QueueFull => status_queue_full,
        error.QueueEmpty => status_queue_empty,
        error.WouldBlock, error.Timeout => status_no_instance,
        error.NotOwned => status_not_owned,
        error.InvalidPointer => status_ptr_error,
        error.InvalidBuffer => status_size_error,
        else => status_pool_error,
    };
}

pub fn bytePoolCreate(pool: *RtosBytePool, start: *anyopaque, size: Word) StatusCode {
    if (comptime use_rtos or use_posix) {
        const ptr: [*]u8 = @ptrCast(start);
        pool.init(ptr[0..@intCast(size)]) catch |e| return mapRuntimeError(e);
        return status_ok;
    }
    if (shimEnter(.pool)) |inj| return inj;
    if (size < shim_hdr_bytes + 16) return status_size_error;
    const base: [*]u8 = @ptrCast(start);
    const aligned = alignUp(@intFromPtr(base), shim_hdr_bytes);
    const end = @intFromPtr(base) + @as(usize, @intCast(size));
    if (end <= aligned + shim_hdr_bytes) return status_size_error;
    const usable = (end - aligned) & ~@as(usize, shim_hdr_bytes - 1);
    const hdr: *ShimChunkHdr = @ptrFromInt(aligned);
    hdr.* = .{ .size = usable, .used = 0 };
    pool.* = .{
        .magic = shim_magic,
        .start = @ptrFromInt(aligned),
        .size = usable,
        .used = 0,
        .allocs = 0,
    };
    return status_ok;
}

pub fn bytePoolDelete(pool: *RtosBytePool) StatusCode {
    if (comptime use_rtos or use_posix) {
        pool.deinit() catch return status_pool_error;
        return status_ok;
    }
    if (shimEnter(.pool)) |inj| return inj;
    if (pool.magic != shim_magic) return status_pool_error;
    pool.* = .{};
    return status_ok;
}

pub fn byteAllocate(pool: *RtosBytePool, out: *?*anyopaque, size: Word, wait: Word) StatusCode {
    _ = wait;
    if (comptime use_rtos or use_posix) {
        out.* = pool.allocate(@intCast(size)) catch |e| return mapRuntimeError(e);
        return status_ok;
    }
    if (shimEnter(.pool)) |inj| return inj;
    if (pool.magic != shim_magic or pool.start == null) return status_pool_error;
    if (size == 0) return status_size_error;
    const req = alignUp(@as(usize, @intCast(size)), shim_hdr_bytes);
    const need = req + shim_hdr_bytes;
    const base = @intFromPtr(pool.start.?);
    const end = base + pool.size;
    var cur = base;
    while (cur + shim_hdr_bytes <= end) {
        const hdr: *ShimChunkHdr = @ptrFromInt(cur);
        if (hdr.size < shim_hdr_bytes or cur + hdr.size > end) break;
        if (hdr.used == 0 and hdr.size >= need) {
            const rem = hdr.size - need;
            if (rem >= shim_hdr_bytes + 16) {
                const split: *ShimChunkHdr = @ptrFromInt(cur + need);
                split.* = .{ .size = rem, .used = 0 };
                hdr.size = need;
            }
            hdr.used = 1;
            pool.used += hdr.size;
            pool.allocs += 1;
            out.* = @ptrFromInt(cur + shim_hdr_bytes);
            return status_ok;
        }
        cur += hdr.size;
    }
    return status_no_memory;
}

pub fn byteRelease(ptr: ?*anyopaque) StatusCode {
    if (comptime use_rtos) {
        const p = ptr orelse return status_ptr_error;
        @import("rtos_runtime").BytePool.release(p) catch return status_ptr_error;
        return status_ok;
    }
    if (comptime use_posix) {
        const p = ptr orelse return status_ptr_error;
        @import("posix_runtime").BytePool.release(p) catch return status_ptr_error;
        return status_ok;
    }
    if (shimEnter(.pool)) |inj| return inj;
    const p = ptr orelse return status_ptr_error;
    const addr = @intFromPtr(p);
    if (addr < shim_hdr_bytes) return status_ptr_error;
    const hdr: *ShimChunkHdr = @ptrFromInt(addr - shim_hdr_bytes);
    if (hdr.used == 0) return status_ptr_error;
    hdr.used = 0;
    return status_ok;
}

pub fn bytePoolInfoGet(pool: *RtosBytePool, available: *Word, fragments: *Word) StatusCode {
    if (comptime use_rtos or use_posix) {
        const info = pool.info() catch return status_pool_error;
        available.* = @intCast(info.available);
        fragments.* = @intCast(info.fragments);
        return status_ok;
    }
    if (shimEnter(.pool)) |inj| return inj;
    if (pool.magic != shim_magic or pool.start == null) return status_pool_error;
    const base = @intFromPtr(pool.start.?);
    const end = base + pool.size;
    var cur = base;
    var avail: usize = 0;
    var frags: usize = 0;
    while (cur + shim_hdr_bytes <= end) {
        const hdr: *ShimChunkHdr = @ptrFromInt(cur);
        if (hdr.size < shim_hdr_bytes or cur + hdr.size > end) break;
        if (hdr.used == 0) avail += hdr.size - shim_hdr_bytes;
        frags += 1;
        cur += hdr.size;
    }
    available.* = @intCast(avail);
    fragments.* = @intCast(frags);
    return status_ok;
}

pub fn queueCreate(q: *RtosQueue, msg_words: u32, start: ?*anyopaque, total_bytes: Word) StatusCode {
    if (comptime use_rtos or use_posix) {
        const s = start orelse return status_ptr_error;
        const ptr: [*]u8 = @ptrCast(s);
        q.init(msg_words, ptr[0..@intCast(total_bytes)]) catch |e| return mapRuntimeError(e);
        return status_ok;
    }
    if (shimEnter(.queue)) |inj| return inj;
    const s = start orelse return status_ptr_error;
    if (msg_words == 0 or msg_words > 16) return status_size_error;
    const msg_bytes = msg_words * 4;
    if (total_bytes < msg_bytes) return status_size_error;
    q.* = .{
        .magic = shim_magic,
        .msg_bytes = msg_bytes,
        .capacity = @intCast(@as(usize, @intCast(total_bytes)) / msg_bytes),
        .head = 0,
        .tail = 0,
        .count = 0,
        .storage = @ptrCast(s),
        .last_wait = 0,
    };
    return status_ok;
}

pub fn queueDelete(q: *RtosQueue) StatusCode {
    if (comptime use_rtos or use_posix) {
        q.deinit() catch return status_queue_error;
        return status_ok;
    }
    if (shimEnter(.queue)) |inj| return inj;
    if (q.magic != shim_magic) return status_queue_error;
    q.* = .{};
    return status_ok;
}

pub fn queueSend(q: *RtosQueue, src: ?*anyopaque, wait: Word) StatusCode {
    if (comptime use_rtos or use_posix) {
        const s = src orelse return status_ptr_error;
        const bytes: [*]const u8 = @ptrCast(s);
        q.send(bytes[0..64], @intCast(wait)) catch |e| return mapRuntimeError(e);
        return status_ok;
    }
    if (shimEnter(.queue)) |inj| return inj;
    if (q.magic != shim_magic or q.storage == null) return status_queue_error;
    const s = src orelse return status_ptr_error;
    q.last_wait = wait;
    if (q.count >= q.capacity) return status_queue_full;
    const dst = q.storage.? + @as(usize, q.tail) * q.msg_bytes;
    const src_bytes: [*]const u8 = @ptrCast(s);
    @memcpy(dst[0..q.msg_bytes], src_bytes[0..q.msg_bytes]);
    q.tail = (q.tail + 1) % q.capacity;
    q.count += 1;
    return status_ok;
}

pub fn queueReceive(q: *RtosQueue, dst: ?*anyopaque, wait: Word) StatusCode {
    if (comptime use_rtos or use_posix) {
        const d = dst orelse return status_ptr_error;
        const bytes: [*]u8 = @ptrCast(d);
        q.receive(bytes[0..64], @intCast(wait)) catch |e| return mapRuntimeError(e);
        return status_ok;
    }
    if (shimEnter(.queue)) |inj| return inj;
    if (q.magic != shim_magic or q.storage == null) return status_queue_error;
    const d = dst orelse return status_ptr_error;
    q.last_wait = wait;
    if (q.count == 0) return status_queue_empty;
    const src = q.storage.? + @as(usize, q.head) * q.msg_bytes;
    const dst_bytes: [*]u8 = @ptrCast(d);
    @memcpy(dst_bytes[0..q.msg_bytes], src[0..q.msg_bytes]);
    q.head = (q.head + 1) % q.capacity;
    q.count -= 1;
    return status_ok;
}

pub fn queueFlush(q: *RtosQueue) StatusCode {
    if (comptime use_rtos or use_posix) {
        q.flush() catch return status_queue_error;
        return status_ok;
    }
    if (shimEnter(.queue)) |inj| return inj;
    if (q.magic != shim_magic) return status_queue_error;
    q.head = 0;
    q.tail = 0;
    q.count = 0;
    return status_ok;
}

pub fn mutexCreate(m: *RtosMutex, priority_inherit: bool) StatusCode {
    if (comptime use_rtos or use_posix) {
        m.init(priority_inherit) catch |e| return mapRuntimeError(e);
        return status_ok;
    }
    if (shimEnter(.mutex)) |inj| return inj;
    m.* = .{ .magic = shim_magic, .priority_inherit = priority_inherit, .owned = 0 };
    return status_ok;
}

pub fn mutexDelete(m: *RtosMutex) StatusCode {
    if (comptime use_rtos or use_posix) {
        m.deinit() catch return status_mutex_error;
        return status_ok;
    }
    if (shimEnter(.mutex)) |inj| return inj;
    if (m.magic != shim_magic) return status_mutex_error;
    m.* = .{};
    return status_ok;
}

pub fn mutexLock(m: *RtosMutex, wait: Word) StatusCode {
    if (comptime use_rtos or use_posix) {
        m.lock(@intCast(wait)) catch |e| return mapRuntimeError(e);
        return status_ok;
    }
    if (shimEnter(.mutex)) |inj| return inj;
    if (m.magic != shim_magic) return status_mutex_error;
    m.owned += 1;
    return status_ok;
}

pub fn mutexUnlock(m: *RtosMutex) StatusCode {
    if (comptime use_rtos or use_posix) {
        m.unlock() catch |e| return mapRuntimeError(e);
        return status_ok;
    }
    if (shimEnter(.mutex)) |inj| return inj;
    if (m.magic != shim_magic) return status_mutex_error;
    if (m.owned == 0) return status_not_owned;
    m.owned -= 1;
    return status_ok;
}

pub fn semaphoreCreate(s: *RtosSemaphore, init_cnt: Word) StatusCode {
    if (comptime use_rtos or use_posix) {
        s.init(@intCast(init_cnt)) catch |e| return mapRuntimeError(e);
        return status_ok;
    }
    if (shimEnter(.semaphore)) |inj| return inj;
    s.* = .{ .magic = shim_magic, .count = init_cnt, .last_wait = 0 };
    return status_ok;
}

pub fn semaphoreDelete(s: *RtosSemaphore) StatusCode {
    if (comptime use_rtos or use_posix) {
        s.deinit() catch return status_semaphore_error;
        return status_ok;
    }
    if (shimEnter(.semaphore)) |inj| return inj;
    if (s.magic != shim_magic) return status_semaphore_error;
    s.* = .{};
    return status_ok;
}

pub fn semaphoreAcquire(s: *RtosSemaphore, wait: Word) StatusCode {
    if (comptime use_rtos or use_posix) {
        s.acquire(@intCast(wait)) catch |e| return mapRuntimeError(e);
        return status_ok;
    }
    if (shimEnter(.semaphore)) |inj| return inj;
    if (s.magic != shim_magic) return status_semaphore_error;
    s.last_wait = wait;
    if (s.count == 0) return status_no_instance;
    s.count -= 1;
    return status_ok;
}

pub fn semaphoreRelease(s: *RtosSemaphore) StatusCode {
    if (comptime use_rtos or use_posix) {
        s.release() catch return status_semaphore_error;
        return status_ok;
    }
    if (shimEnter(.semaphore)) |inj| return inj;
    if (s.magic != shim_magic) return status_semaphore_error;
    s.count += 1;
    return status_ok;
}

pub fn threadCreate(
    t: *RtosThread,
    name: []const u8,
    entry: ?*const fn (Word) void,
    input: Word,
    stack: []u8,
    prio: u32,
) StatusCode {
    if (comptime use_rtos) {
        const e = entry orelse return status_thread_error;
        t.spawn(.{
            .name = name,
            .entry = e,
            .arg = input,
            .stack = stack,
            .priority = prio,
            .auto_start = true,
        }) catch |err| return switch (err) {
            error.OutOfSlots => status_no_memory,
            else => status_thread_error,
        };
        return status_ok;
    }
    if (comptime use_posix) {
        const e = entry orelse return status_thread_error;
        t.spawn(.{
            .name = name,
            .entry = @ptrCast(e),
            .arg = input,
            .stack = stack,
            .priority = prio,
            .auto_start = true,
        }) catch return status_thread_error;
        return status_ok;
    }
    if (shimEnter(.thread)) |inj| return inj;
    if (entry == null) return status_thread_error;
    t.* = .{ .magic = shim_magic, .entry = entry, .input = input, .priority = prio, .stack_size = @intCast(stack.len) };
    return status_ok;
}

pub fn threadTerminate(t: *RtosThread) StatusCode {
    if (comptime use_rtos or use_posix) {
        t.terminate() catch return status_thread_error;
        return status_ok;
    }
    if (shimEnter(.thread)) |inj| return inj;
    if (t.magic != shim_magic) return status_thread_error;
    t.terminated = true;
    return status_ok;
}

pub fn threadDelete(t: *RtosThread) StatusCode {
    if (comptime use_rtos or use_posix) {
        t.delete() catch return status_thread_error;
        return status_ok;
    }
    if (shimEnter(.thread)) |inj| return inj;
    if (t.magic != shim_magic) return status_thread_error;
    t.* = .{};
    return status_ok;
}

pub fn threadSleep(ticks: Word) StatusCode {
    if (comptime use_rtos) {
        @import("rtos_runtime").sleepTicks(@intCast(ticks));
        return status_ok;
    }
    if (comptime use_posix) {
        @import("posix_runtime").sleepTicks(@intCast(ticks));
        return status_ok;
    }
    if (shimEnter(.thread)) |inj| return inj;
    g_ra8_esp_hosted_rtos_shim.sleeps += 1;
    g_ra8_esp_hosted_rtos_shim.last_sleep = ticks;
    g_ra8_esp_hosted_rtos_shim.ticks +%= ticks;
    return status_ok;
}

pub fn threadYield() void {
    if (comptime use_rtos) {
        @import("rtos_runtime").yield();
        return;
    }
    if (comptime use_posix) {
        @import("posix_runtime").yield();
        return;
    }
    g_ra8_esp_hosted_rtos_shim.relinquishes += 1;
}

pub fn timerCreate(
    tmr: *RtosTimer,
    expiry: ?*const fn (Word) void,
    input: Word,
    init_ticks: Word,
    resched: Word,
    auto_activate: bool,
) StatusCode {
    if (comptime use_rtos) {
        const cb = expiry orelse return status_timer_error;
        if (init_ticks == 0) return status_tick_error;
        tmr.init(cb, input, @intCast(init_ticks), @intCast(resched), auto_activate) catch |e| return mapRuntimeError(e);
        return status_ok;
    }
    if (comptime use_posix) {
        const cb = expiry orelse return status_timer_error;
        if (init_ticks == 0) return status_tick_error;
        tmr.init(@ptrCast(cb), input, @intCast(init_ticks), @intCast(resched), auto_activate) catch |e| return mapRuntimeError(e);
        return status_ok;
    }
    if (shimEnter(.timer)) |inj| return inj;
    if (expiry == null) return status_timer_error;
    if (init_ticks == 0) return status_tick_error;
    tmr.* = .{
        .magic = shim_magic,
        .expiry = expiry,
        .input = input,
        .initial = init_ticks,
        .reschedule = resched,
        .active = auto_activate,
    };
    return status_ok;
}

pub fn timerDeactivate(tmr: *RtosTimer) StatusCode {
    if (comptime use_rtos or use_posix) {
        tmr.deactivate() catch return status_timer_error;
        return status_ok;
    }
    if (shimEnter(.timer)) |inj| return inj;
    if (tmr.magic != shim_magic) return status_timer_error;
    tmr.active = false;
    return status_ok;
}

pub fn timerDelete(tmr: *RtosTimer) StatusCode {
    if (comptime use_rtos or use_posix) {
        tmr.deinit() catch return status_timer_error;
        return status_ok;
    }
    if (shimEnter(.timer)) |inj| return inj;
    if (tmr.magic != shim_magic) return status_timer_error;
    tmr.* = .{};
    return status_ok;
}

pub fn timeGet() Word {
    if (comptime use_rtos) {
        return @import("rtos_runtime").currentTicks();
    }
    if (comptime use_posix) {
        return @import("posix_runtime").currentTicks();
    }
    _ = shimEnter(.time);
    return g_ra8_esp_hosted_rtos_shim.ticks;
}

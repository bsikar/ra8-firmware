//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig POSIX host runtime for `fw_rtos` host integration tests
//! (`tcpip-host`, `esp_hosted` host harnesses). Mirrors the `rtos_runtime`
//! API surface over `std.c` pthreads with zero `@cImport`.

pub const std = @import("std");
pub const c = std.c;

pub const wait_none: u32 = 0;
pub const wait_forever: u32 = 0xFFFF_FFFF;
pub const min_stack_bytes: usize = 200;
pub const tick_hz: u32 = 1000;

pub const ThreadEntry = *const fn (usize) void;
pub const TimerCallback = *const fn (usize) void;

pub const RuntimeError = error{
    InvalidObject,
    InvalidArg,
    InvalidBuffer,
    InvalidPointer,
    OutOfSlots,
    OutOfMemory,
    WouldBlock,
    Timeout,
    NotOwned,
    Busy,
    CeilingExceeded,
    QueueEmpty,
    QueueFull,
    CallerError,
};

pub const ThreadConfig = struct {
    name: []const u8 = "posix",
    entry: ThreadEntry,
    arg: usize = 0,
    stack: []u8 = &.{},
    priority: u32 = 8,
    time_slice_ticks: u32 = 0,
    auto_start: bool = true,
    use_fp: bool = true,
};

pub const Thread = struct {
    active: bool = false,
    tid: c.pthread_t = undefined,
    has_pthread: bool = false,
    entry: ?ThreadEntry = null,
    arg: usize = 0,
    priority: u32 = 8,
    suspended: bool = false,
    terminated: bool = false,
    exited: bool = false,
    created_next: ?*Thread = null,
    created_prev: ?*Thread = null,

    pub fn spawn(self: *Thread, cfg: ThreadConfig) RuntimeError!void {
        return spawnThread(self, cfg);
    }

    pub fn resumeThread(self: *Thread) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        const prev = lockAcquire();
        defer lockRestore(prev);
        self.suspended = false;
        lockNotify();
    }

    pub fn suspendThread(self: *Thread) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        const prev = lockAcquire();
        defer lockRestore(prev);
        self.suspended = true;
    }

    pub fn terminate(self: *Thread) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        const prev = lockAcquire();
        defer lockRestore(prev);
        self.terminated = true;
        self.suspended = false;
        lockNotify();
    }

    pub fn delete(self: *Thread) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        self.terminate() catch {};
        if (self.has_pthread) {
            _ = c.pthread_join(self.tid, null);
            self.has_pthread = false;
        }
        const prev = lockAcquire();
        defer lockRestore(prev);
        self.active = false;
        if (g_fw_rtos_created_count > 0) g_fw_rtos_created_count -= 1;
        if (g_fw_rtos_created_threads == self) g_fw_rtos_created_threads = self.created_next;
    }
};

pub var g_fw_rtos_current_thread: ?*Thread = null;
pub var g_fw_rtos_created_threads: ?*Thread = null;
pub var g_fw_rtos_created_count: u32 = 0;

threadlocal var tl_self_thread: ?*Thread = null;
threadlocal var tl_lock_depth: usize = 0;

pub var s_lock: c.pthread_mutex_t = c.PTHREAD_MUTEX_INITIALIZER;
pub var s_cond: c.pthread_cond_t = c.PTHREAD_COND_INITIALIZER;
pub var s_ticks: u64 = 0;
pub var s_kernel_started: bool = false;
var s_tick_started: bool = false;
var s_tick_tid: c.pthread_t = undefined;
var app_define_cb: ?*const fn (?*anyopaque) void = null;
var unused_mem: [64]u8 align(8) = @splat(0);

pub fn lockAcquire() usize {
    const prev = tl_lock_depth;
    if (prev > 0) {
        tl_lock_depth = prev + 1;
        return prev;
    }
    _ = c.pthread_mutex_lock(&s_lock);
    tl_lock_depth = 1;
    return 0;
}

pub fn lockRestore(prev_depth: usize) void {
    if (tl_lock_depth <= prev_depth) return;
    tl_lock_depth = prev_depth;
    if (prev_depth == 0) {
        _ = c.pthread_mutex_unlock(&s_lock);
    }
}

pub fn lockWait() void {
    const saved = tl_lock_depth;
    tl_lock_depth = 0;
    _ = c.pthread_cond_wait(&s_cond, &s_lock);
    tl_lock_depth = saved;
}

pub fn lockNotify() void {
    _ = c.pthread_cond_broadcast(&s_cond);
}

pub fn deadlineFrom(wait_ticks: u32) ?u64 {
    if (wait_ticks == wait_forever) return null;
    if (wait_ticks == wait_none) return s_ticks;
    return s_ticks +| @as(u64, wait_ticks);
}

pub fn timedOut(deadline: ?u64) bool {
    return if (deadline) |d| s_ticks >= d else false;
}

fn tickThreadLoop(_: ?*anyopaque) callconv(.c) ?*anyopaque {
    const ts = c.timespec{ .sec = 0, .nsec = 1_000_000 };
    while (true) {
        _ = c.nanosleep(&ts, null);
        const prev = lockAcquire();
        s_ticks +%= 1;
        sync.tickTimersLocked();
        lockNotify();
        lockRestore(prev);
    }
}

pub fn ensureTickThread() void {
    if (s_tick_started) return;
    s_tick_started = true;
    _ = c.pthread_create(&s_tick_tid, null, &tickThreadLoop, null);
}

pub fn setAppDefine(cb: ?*const fn (?*anyopaque) void) void {
    app_define_cb = cb;
}

pub fn enterKernel() void {
    ensureTickThread();
    if (app_define_cb) |cb| cb(&unused_mem);
    const prev = lockAcquire();
    s_kernel_started = true;
    lockNotify();
    lockRestore(prev);
    // Keep main thread alive while worker threads run (mirrors freestanding kernel enter).
    while (true) {
        const ts = c.timespec{ .sec = 0, .nsec = 10_000_000 };
        _ = c.nanosleep(&ts, null);
    }
}

pub fn currentTicks() u32 {
    const prev = lockAcquire();
    defer lockRestore(prev);
    return @truncate(s_ticks);
}

pub fn setTicks(new_ticks: u32) void {
    const prev = lockAcquire();
    defer lockRestore(prev);
    s_ticks = new_ticks;
}

pub fn sleepTicks(ticks: u32) void {
    if (ticks == 0) {
        _ = c.sched_yield();
        return;
    }
    const ts = c.timespec{
        .sec = @intCast(ticks / 1000),
        .nsec = @intCast(@as(u64, ticks % 1000) * 1_000_000),
    };
    _ = c.nanosleep(&ts, null);
}

pub fn sleepMs(ms: u32) void {
    sleepTicks(ms);
}

pub fn yield() void {
    _ = c.sched_yield();
}

pub fn currentThread() ?*Thread {
    return tl_self_thread orelse g_fw_rtos_current_thread;
}

fn posixThreadMain(raw: ?*anyopaque) callconv(.c) ?*anyopaque {
    const tp: *Thread = @ptrCast(@alignCast(raw orelse return null));
    tl_self_thread = tp;
    const prev = lockAcquire();
    while ((!s_kernel_started or tp.suspended) and !tp.terminated) {
        lockWait();
    }
    g_fw_rtos_current_thread = tp;
    const stop = tp.terminated;
    lockRestore(prev);
    if (!stop) {
        if (tp.entry) |entry_fn| entry_fn(tp.arg);
    }
    const prev2 = lockAcquire();
    tp.exited = true;
    lockNotify();
    lockRestore(prev2);
    return null;
}

pub fn spawnThread(thread: *Thread, cfg: ThreadConfig) RuntimeError!void {
    ensureTickThread();
    const prev = lockAcquire();
    thread.* = .{
        .active = true,
        .entry = cfg.entry,
        .arg = cfg.arg,
        .priority = cfg.priority,
        .suspended = !cfg.auto_start,
    };
    if (c.pthread_create(&thread.tid, null, &posixThreadMain, thread) != .SUCCESS) {
        thread.active = false;
        lockRestore(prev);
        return error.OutOfMemory;
    }
    thread.has_pthread = true;
    thread.created_next = g_fw_rtos_created_threads;
    g_fw_rtos_created_threads = thread;
    g_fw_rtos_created_count +%= 1;
    lockNotify();
    lockRestore(prev);
}

pub const sync = @import("posix_sync.zig");
pub const RtMutex = sync.RtMutex;
pub const RtSemaphore = sync.RtSemaphore;
pub const EventFlagsMode = sync.EventFlagsMode;
pub const RtEventFlags = sync.RtEventFlags;
pub const RtQueue = sync.RtQueue;
pub const RtQueueInfo = sync.RtQueueInfo;
pub const RtTimer = sync.RtTimer;
pub const BytePool = sync.BytePool;
pub const BytePoolInfo = sync.BytePoolInfo;
pub const BlockPool = sync.BlockPool;
pub const BlockPoolInfo = sync.BlockPoolInfo;

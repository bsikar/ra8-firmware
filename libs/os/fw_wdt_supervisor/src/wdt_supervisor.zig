//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig watchdog supervisor state machine and RTOS kernel DI seam.
//!
//! Callers inject explicit pure-Zig `RtosHooks` via `setRtosHooks`.
//! On host targets (`os.tag != .freestanding`), built-in host stand-ins with a
//! one-shot failure injection hook back the mutex and thread operations when no
//! hooks are installed.

const std = @import("std");
const builtin = @import("builtin");
const core = @import("internal/root.zig");

/// True on host builds where the freestanding RTOS is not linked.
const off_target = builtin.os.tag != .freestanding;

/// Errors returned by the watchdog supervisor API.
pub const Error = error{
    NoMem,
    InvalidArg,
    NotFound,
    Busy,
    NotInitialized,
    RtosThreadCreate,
    RtosMutex,
};

/// Monotonic millisecond clock hook.
pub const NowFn = *const fn () u32;
/// Hardware watchdog refresh hook.
pub const RefreshFn = *const fn () void;

/// Pure-Zig dependency-injection hooks for RTOS kernel operations.
pub const RtosHooks = struct {
    mutex_init: *const fn (mutex: *anyopaque, recursive: bool) u16,
    mutex_deinit: *const fn (mutex: *anyopaque) u16,
    mutex_lock: *const fn (mutex: *anyopaque, timeout_ms: u32) u16,
    mutex_unlock: *const fn (mutex: *anyopaque) u16,
    thread_create: *const fn (thread: *anyopaque, entry: *const fn () void, stack: []u8, priority: u32) u16,
    thread_delete: *const fn (thread: *anyopaque) u16,
    thread_sleep_ms: *const fn (ms: u32) void,
    uptime_ms: *const fn () u32,
    /// Optional forceful thread termination hook used only if cooperative stop times out.
    thread_terminate: ?*const fn (thread: *anyopaque) u16 = null,
    /// Milliseconds per unit returned by `uptime_ms` (default 1 = already ms; set
    /// to `1000 / tick_hz` when binding a raw tick counter).
    ms_per_tick: u32 = core.default_tick_ms,
};

/// Supervisor configuration passed to `init`.
pub const Cfg = struct {
    stack: []u8,
    priority: u32,
    refresh_period_ms: u32,
    refresh: ?RefreshFn = null,
};

/// Host-only one-shot RTOS failure injection target.
pub const RtosCall = enum(u32) {
    none = 0,
    mutex_create = 1,
    mutex_get = 2,
    thread_create = 3,
};

/// RTOS kernel seam (explicit `RtosHooks`, host stand-ins, or freestanding W5C compat).
const rtos_seam = struct {
    const success: u32 = 0;
    const no_wait: u32 = 0;
    const wait_forever: u32 = 0xFFFFFFFF;
    const mutex_canary: u32 = 0xA5A5A5A5;
    const thread_canary: u32 = 0x5A5A5A5A;
    const forced_error: u32 = 0xFF;

    var forced_call: RtosCall = .none;
    var active_hooks: ?RtosHooks = null;

    pub fn arm(call: RtosCall) void {
        forced_call = call;
    }

    pub fn setHooks(hooks: ?RtosHooks) void {
        active_hooks = hooks;
    }

    pub fn getHooks() ?RtosHooks {
        return active_hooks;
    }

    fn forcedStatus(call: RtosCall) u32 {
        if (forced_call != call) return success;
        forced_call = .none;
        return forced_error;
    }

    pub const MutexBlock = if (off_target)
        struct { magic: u32 = 0 }
    else
        extern struct { words: [16]u64 = @splat(0) };

    pub const ThreadBlock = if (off_target)
        struct { magic: u32 = 0 }
    else
        extern struct { words: [32]u64 = @splat(0) };

    pub fn mutexWaitOption(has_current_thread: bool) u32 {
        return if (has_current_thread) wait_forever else no_wait;
    }

    pub fn mutexCreate(mutex: *MutexBlock) u32 {
        if (active_hooks) |h| return h.mutex_init(@ptrCast(mutex), false);
        if (off_target) {
            const rc = forcedStatus(.mutex_create);
            if (rc != success) return rc;
            mutex.magic = mutex_canary;
            return success;
        }
        return 1;
    }

    pub fn mutexGet(mutex: *MutexBlock) u32 {
        if (active_hooks) |h| return h.mutex_lock(@ptrCast(mutex), wait_forever);
        if (off_target) return forcedStatus(.mutex_get);
        return 1;
    }

    pub fn mutexPut(mutex: *MutexBlock) u32 {
        if (active_hooks) |h| return h.mutex_unlock(@ptrCast(mutex));
        if (off_target) return success;
        return 1;
    }

    pub fn mutexDelete(mutex: *MutexBlock) u32 {
        if (active_hooks) |h| return h.mutex_deinit(@ptrCast(mutex));
        if (off_target) return success;
        return 1;
    }

    pub fn threadCreate(
        thread: *ThreadBlock,
        entry: *const fn () void,
        stack: []u8,
        priority: u32,
    ) u32 {
        if (active_hooks) |h| return h.thread_create(@ptrCast(thread), entry, stack, priority);
        if (off_target) {
            const rc = forcedStatus(.thread_create);
            if (rc != success) return rc;
            thread.magic = thread_canary;
            return success;
        }
        return 1;
    }

    pub fn threadTerminate(thread: *ThreadBlock) u32 {
        if (active_hooks) |h| {
            if (h.thread_terminate) |term| return term(@ptrCast(thread));
            return success;
        }
        if (off_target) return success;
        return 1;
    }

    pub fn msPerTick() u32 {
        if (active_hooks) |h| {
            return if (h.ms_per_tick == 0) 1 else h.ms_per_tick;
        }
        return core.default_tick_ms;
    }

    pub fn threadDelete(thread: *ThreadBlock) u32 {
        if (active_hooks) |h| return h.thread_delete(@ptrCast(thread));
        if (off_target) return success;
        return 1;
    }

    pub fn threadSleep(ms: u32) u32 {
        if (active_hooks) |h| {
            h.thread_sleep_ms(ms);
            return success;
        }
        if (off_target) return success;
        return 1;
    }

    pub fn timeGet() u32 {
        if (active_hooks) |h| return h.uptime_ms();
        if (off_target) return 0;
        return 0;
    }
};

const deinit_quiesce_polls: u32 = 200;

const State = struct {
    initialized: bool = false,
    started: bool = false,
    stop_requested: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    thread_running: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    in_flight_ops: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    cfg: Cfg = .{ .stack = &.{}, .priority = 0, .refresh_period_ms = 0, .refresh = null },
    registry: core.Registry = .{},
    mutex: rtos_seam.MutexBlock = .{},
    thread: rtos_seam.ThreadBlock = .{},
    now: ?NowFn = null,
    refresh: ?RefreshFn = null,
};

var state: State = .{};

/// Install pure-Zig RTOS hooks (pass `null` to restore default seam).
pub fn setRtosHooks(hooks: ?RtosHooks) void {
    rtos_seam.setHooks(hooks);
}

/// Read back the currently installed RTOS hooks.
pub fn getRtosHooks() ?RtosHooks {
    return rtos_seam.getHooks();
}

/// Host-only test seam: arm a one-shot RTOS failure on the next matching call.
pub fn forceRtosFailure(call: RtosCall) void {
    if (off_target) {
        rtos_seam.arm(call);
    }
}

fn defaultNow() u32 {
    return rtos_seam.timeGet() *% rtos_seam.msPerTick();
}

fn nowMs() u32 {
    const hook = state.now orelse defaultNow;
    return hook();
}

fn threadEntry() void {
    state.thread_running.store(true, .release);
    defer state.thread_running.store(false, .release);
    while (!state.stop_requested.load(.acquire)) {
        _ = tick() catch {};
        if (state.stop_requested.load(.acquire)) break;
        const sleep_ms = @atomicLoad(u32, &state.cfg.refresh_period_ms, .acquire);
        _ = rtos_seam.threadSleep(if (sleep_ms == 0) 1 else sleep_ms);
    }
}

pub const max_threads = core.max_threads;
pub const min_stack_bytes = core.min_stack_bytes;
pub const max_priority = core.max_priority;
pub const handle_invalid = core.handle_invalid;

pub fn init(cfg: Cfg) Error!void {
    const view: core.CfgView = .{
        .has_stack = cfg.stack.len > 0,
        .stack_size_bytes = std.math.cast(u32, cfg.stack.len) orelse return error.InvalidArg,
        .priority = cfg.priority,
        .refresh_period_ms = cfg.refresh_period_ms,
    };
    if (core.validateCfg(view)) |fault| {
        return switch (fault) {
            .null_ptr, .invalid_arg => error.InvalidArg,
        };
    }
    if (@atomicLoad(bool, &state.initialized, .acquire)) return error.Busy;

    state.registry.clear();
    state.cfg = cfg;
    state.now = defaultNow;
    state.refresh = cfg.refresh;
    state.started = false;
    state.stop_requested.store(false, .release);
    state.thread_running.store(false, .release);
    state.in_flight_ops.store(0, .release);

    if (rtos_seam.mutexCreate(&state.mutex) != rtos_seam.success) return error.RtosMutex;

    @atomicStore(bool, &state.initialized, true, .release);
}

pub fn deinit() void {
    if (@atomicLoad(bool, &state.initialized, .acquire)) {
        // 1. Signal cooperative stop and reject new callers before teardown.
        state.stop_requested.store(true, .release);
        @atomicStore(bool, &state.initialized, false, .release);

        // 2. Quiesce the supervisor thread and any in-flight mutex holders
        //    cooperatively before delete so `mutexDelete` never races a live lock.
        if (state.started) {
            var polls: u32 = 0;
            while ((state.thread_running.load(.acquire) or state.in_flight_ops.load(.acquire) != 0) and
                polls < deinit_quiesce_polls) : (polls += 1)
            {
                _ = rtos_seam.threadSleep(1);
            }
            if (state.thread_running.load(.acquire)) {
                _ = rtos_seam.threadTerminate(&state.thread);
            }
            _ = rtos_seam.threadDelete(&state.thread);
        } else {
            var polls: u32 = 0;
            while (state.in_flight_ops.load(.acquire) != 0 and polls < deinit_quiesce_polls) : (polls += 1) {
                _ = rtos_seam.threadSleep(1);
            }
        }

        // 3. Delete the mutex only after the supervisor thread and in-flight ops exit.
        _ = rtos_seam.mutexDelete(&state.mutex);
    }
    state = .{};
}

pub fn registerThread(name: []const u8, deadline_ms: u32) Error!u8 {
    if (deadline_ms == 0) return error.InvalidArg;
    _ = state.in_flight_ops.fetchAdd(1, .acq_rel);
    defer _ = state.in_flight_ops.fetchSub(1, .acq_rel);
    if (!@atomicLoad(bool, &state.initialized, .acquire) or state.stop_requested.load(.acquire)) {
        return error.NotInitialized;
    }
    if (rtos_seam.mutexGet(&state.mutex) != rtos_seam.success) return error.RtosMutex;
    defer _ = rtos_seam.mutexPut(&state.mutex);
    if (!@atomicLoad(bool, &state.initialized, .acquire) or state.stop_requested.load(.acquire)) {
        return error.NotInitialized;
    }

    const idx = state.registry.findFree() orelse return error.NoMem;
    state.registry.fill(idx, name, deadline_ms, nowMs());
    return idx;
}

pub fn checkin(handle: u8) Error!void {
    if (handle >= core.max_threads) return error.InvalidArg;
    _ = state.in_flight_ops.fetchAdd(1, .acq_rel);
    defer _ = state.in_flight_ops.fetchSub(1, .acq_rel);
    if (!@atomicLoad(bool, &state.initialized, .acquire) or state.stop_requested.load(.acquire)) {
        return error.NotInitialized;
    }
    if (rtos_seam.mutexGet(&state.mutex) != rtos_seam.success) return error.RtosMutex;
    defer _ = rtos_seam.mutexPut(&state.mutex);
    if (!@atomicLoad(bool, &state.initialized, .acquire) or state.stop_requested.load(.acquire)) {
        return error.NotInitialized;
    }

    if (!state.registry.isRegistered(handle)) return error.NotFound;
    state.registry.slots[handle].last_checkin_ms = nowMs();
}

pub fn start() Error!void {
    if (!@atomicLoad(bool, &state.initialized, .acquire) or state.stop_requested.load(.acquire)) {
        return error.NotInitialized;
    }
    if (state.started) return error.Busy;

    state.stop_requested.store(false, .release);
    const rc = rtos_seam.threadCreate(
        &state.thread,
        threadEntry,
        state.cfg.stack,
        state.cfg.priority,
    );
    if (rc != rtos_seam.success) return error.RtosThreadCreate;

    state.started = true;
}

pub fn tick() Error!bool {
    _ = state.in_flight_ops.fetchAdd(1, .acq_rel);
    defer _ = state.in_flight_ops.fetchSub(1, .acq_rel);
    if (!@atomicLoad(bool, &state.initialized, .acquire) or state.stop_requested.load(.acquire)) {
        return error.NotInitialized;
    }
    if (rtos_seam.mutexGet(&state.mutex) != rtos_seam.success) return error.RtosMutex;

    if (!@atomicLoad(bool, &state.initialized, .acquire) or state.stop_requested.load(.acquire)) {
        _ = rtos_seam.mutexPut(&state.mutex);
        return error.NotInitialized;
    }
    const verdict = state.registry.verdict(nowMs());
    const refresh_hook = state.refresh;
    _ = rtos_seam.mutexPut(&state.mutex);

    const will_refresh = verdict.willRefresh();
    if (will_refresh and !state.stop_requested.load(.acquire)) {
        if (refresh_hook) |hook| hook();
    }
    return will_refresh;
}

pub fn setNowHook(now: ?NowFn) void {
    state.now = now orelse defaultNow;
}

pub fn setRefreshHook(refresh: ?RefreshFn) void {
    state.refresh = refresh orelse state.cfg.refresh;
}

pub fn mutexWaitOptionForThread(has_current_thread: bool) u32 {
    return rtos_seam.mutexWaitOption(has_current_thread);
}

test "wdt_supervisor scales tick-based uptime_ms consistently via ms_per_tick" {
    const TickClock = struct {
        var ticks: u32 = 0;
        var refreshes: u32 = 0;
        fn mutexInit(_: *anyopaque, _: bool) u16 {
            return 0;
        }
        fn mutexDeinit(_: *anyopaque) u16 {
            return 0;
        }
        fn mutexLock(_: *anyopaque, _: u32) u16 {
            return 0;
        }
        fn mutexUnlock(_: *anyopaque) u16 {
            return 0;
        }
        fn threadCreate(_: *anyopaque, _: *const fn () void, _: []u8, _: u32) u16 {
            return 0;
        }
        fn threadDelete(_: *anyopaque) u16 {
            return 0;
        }
        fn threadSleep(_: u32) void {}
        fn uptimeTicks() u32 {
            return ticks;
        }
        fn onRefresh() void {
            refreshes += 1;
        }
    };

    deinit();
    TickClock.ticks = 10; // 100 ms at 10 ms/tick (100 Hz)
    TickClock.refreshes = 0;
    setRtosHooks(.{
        .mutex_init = TickClock.mutexInit,
        .mutex_deinit = TickClock.mutexDeinit,
        .mutex_lock = TickClock.mutexLock,
        .mutex_unlock = TickClock.mutexUnlock,
        .thread_create = TickClock.threadCreate,
        .thread_delete = TickClock.threadDelete,
        .thread_sleep_ms = TickClock.threadSleep,
        .uptime_ms = TickClock.uptimeTicks,
        .ms_per_tick = 10,
    });
    defer {
        deinit();
        setRtosHooks(null);
    }

    var stack: [512]u8 align(8) = @splat(0);
    try init(.{ .stack = &stack, .priority = 8, .refresh_period_ms = 50, .refresh = TickClock.onRefresh });
    _ = try registerThread("t100hz", 200);

    // At tick 30 (300 ms): elapsed = 200 ms <= 200 ms deadline -> refresh allowed.
    TickClock.ticks = 30;
    try std.testing.expect(try tick());
    try std.testing.expectEqual(@as(u32, 1), TickClock.refreshes);

    // At tick 31 (310 ms): elapsed = 210 ms > 200 ms deadline -> refresh withheld.
    TickClock.ticks = 31;
    try std.testing.expect(!try tick());
    try std.testing.expectEqual(@as(u32, 1), TickClock.refreshes);
}

test "wdt_supervisor deinit quiesces supervisor thread before threadDelete and mutexDelete" {
    const ThreadedRtos = struct {
        var lock = std.atomic.Value(bool).init(false);
        var lock_depth = std.atomic.Value(u32).init(0);
        var worker: ?std.Thread = null;
        var delete_order = std.atomic.Value(u32).init(0);
        var thread_delete_seq = std.atomic.Value(u32).init(0);
        var mutex_delete_seq = std.atomic.Value(u32).init(0);
        var mutex_locked_at_delete = std.atomic.Value(bool).init(false);
        var terminate_called = std.atomic.Value(bool).init(false);
        var refresh_hits = std.atomic.Value(u32).init(0);

        fn runEntry(entry: *const fn () void) void {
            entry();
        }
        fn mutexInit(_: *anyopaque, _: bool) u16 {
            lock.store(false, .release);
            lock_depth.store(0, .release);
            return 0;
        }
        fn mutexDeinit(_: *anyopaque) u16 {
            if (lock_depth.load(.acquire) != 0) {
                mutex_locked_at_delete.store(true, .release);
            }
            mutex_delete_seq.store(delete_order.fetchAdd(1, .acq_rel) + 1, .release);
            return 0;
        }
        fn mutexLock(_: *anyopaque, _: u32) u16 {
            while (lock.cmpxchgWeak(false, true, .acquire, .monotonic) != null) {
                std.Thread.yield() catch {};
            }
            _ = lock_depth.fetchAdd(1, .acq_rel);
            return 0;
        }
        fn mutexUnlock(_: *anyopaque) u16 {
            _ = lock_depth.fetchSub(1, .acq_rel);
            lock.store(false, .release);
            return 0;
        }
        fn threadCreate(_: *anyopaque, entry: *const fn () void, _: []u8, _: u32) u16 {
            worker = std.Thread.spawn(.{}, runEntry, .{entry}) catch return 1;
            return 0;
        }
        fn threadTerminate(_: *anyopaque) u16 {
            terminate_called.store(true, .release);
            return 0;
        }
        fn threadDelete(_: *anyopaque) u16 {
            if (worker) |t| {
                t.join();
                worker = null;
            }
            thread_delete_seq.store(delete_order.fetchAdd(1, .acq_rel) + 1, .release);
            return 0;
        }
        fn threadSleep(ms: u32) void {
            _ = ms;
            std.Thread.yield() catch {};
        }
        fn uptime() u32 {
            return 100;
        }
        fn onRefresh() void {
            _ = refresh_hits.fetchAdd(1, .monotonic);
        }
    };

    deinit();
    ThreadedRtos.delete_order.store(0, .release);
    ThreadedRtos.thread_delete_seq.store(0, .release);
    ThreadedRtos.mutex_delete_seq.store(0, .release);
    ThreadedRtos.mutex_locked_at_delete.store(false, .release);
    ThreadedRtos.terminate_called.store(false, .release);
    ThreadedRtos.refresh_hits.store(0, .release);

    setRtosHooks(.{
        .mutex_init = ThreadedRtos.mutexInit,
        .mutex_deinit = ThreadedRtos.mutexDeinit,
        .mutex_lock = ThreadedRtos.mutexLock,
        .mutex_unlock = ThreadedRtos.mutexUnlock,
        .thread_create = ThreadedRtos.threadCreate,
        .thread_delete = ThreadedRtos.threadDelete,
        .thread_terminate = ThreadedRtos.threadTerminate,
        .thread_sleep_ms = ThreadedRtos.threadSleep,
        .uptime_ms = ThreadedRtos.uptime,
    });
    defer {
        deinit();
        setRtosHooks(null);
    }

    var stack: [512]u8 align(8) = @splat(0);
    try init(.{ .stack = &stack, .priority = 8, .refresh_period_ms = 1, .refresh = ThreadedRtos.onRefresh });
    const h = try registerThread("worker", 500);
    try start();

    // Wait until the supervisor thread has entered its loop and refreshed at least once.
    var spins: u32 = 0;
    while (ThreadedRtos.refresh_hits.load(.monotonic) == 0 and spins < 10_000) : (spins += 1) {
        try checkin(h);
        std.Thread.yield() catch {};
    }

    deinit();
    try std.testing.expect(!ThreadedRtos.mutex_locked_at_delete.load(.acquire));
    try std.testing.expect(!ThreadedRtos.terminate_called.load(.acquire));
    try std.testing.expectEqual(@as(u32, 1), ThreadedRtos.thread_delete_seq.load(.acquire));
    try std.testing.expectEqual(@as(u32, 2), ThreadedRtos.mutex_delete_seq.load(.acquire));
}

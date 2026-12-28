//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig watchdog supervisor state machine and RTOS kernel seam.
//!
//! On host targets (`os.tag != .freestanding`), built-in host stand-ins with a
//! one-shot failure injection hook back the mutex and thread operations. On
//! freestanding targets, the supervisor binds to the RTOS kernel symbols.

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

/// RTOS kernel seam (host stand-ins on host, freestanding kernel bindings on MCU).
const rtos_seam = struct {
    const success: u32 = 0;
    const no_wait: u32 = 0;
    const wait_forever: u32 = 0xFFFFFFFF;
    const mutex_canary: u32 = 0xA5A5A5A5;
    const thread_canary: u32 = 0x5A5A5A5A;
    const object_name: [*:0]const u8 = "ra8_wdt_sup";
    const forced_error: u32 = 0xFF;

    var forced_call: RtosCall = .none;

    pub fn arm(call: RtosCall) void {
        forced_call = call;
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

    const FwOsThreadCfg = extern struct {
        name: ?[*:0]const u8 = null,
        entry: ?*const fn (?*anyopaque) callconv(.c) void = null,
        arg: ?*anyopaque = null,
        stack: ?*anyopaque = null,
        stack_bytes: usize = 0,
        priority: u32 = 2,
    };

    const native = if (!off_target) struct {
        extern fn fw_os_mutex_init(mutex: *anyopaque, recursive: bool) callconv(.c) u16;
        extern fn fw_os_mutex_deinit(mutex: *anyopaque) callconv(.c) u16;
        extern fn fw_os_mutex_lock(mutex: *anyopaque, timeout_ms: u32) callconv(.c) u16;
        extern fn fw_os_mutex_unlock(mutex: *anyopaque) callconv(.c) u16;
        extern fn fw_os_thread_create(thread: *anyopaque, cfg: *const FwOsThreadCfg) callconv(.c) u16;
        extern fn fw_os_thread_delete(thread: *anyopaque) callconv(.c) u16;
        extern fn fw_os_thread_sleep_ms(ms: u32) callconv(.c) void;
        extern fn fw_os_uptime_ms() callconv(.c) u32;
    } else struct {};

    fn fwOsPriority(priority: u32) u32 {
        if (priority <= 8) return 3;
        if (priority <= 16) return 2;
        if (priority < 31) return 1;
        return 0;
    }

    pub fn mutexWaitOption(has_current_thread: bool) u32 {
        return if (has_current_thread) wait_forever else no_wait;
    }

    pub fn mutexCreate(mutex: *MutexBlock) u32 {
        if (off_target) {
            const rc = forcedStatus(.mutex_create);
            if (rc != success) return rc;
            mutex.magic = mutex_canary;
            return success;
        }
        return native.fw_os_mutex_init(@ptrCast(mutex), false);
    }

    pub fn mutexGet(mutex: *MutexBlock) u32 {
        if (off_target) return forcedStatus(.mutex_get);
        return native.fw_os_mutex_lock(@ptrCast(mutex), wait_forever);
    }

    pub fn mutexPut(mutex: *MutexBlock) u32 {
        if (off_target) return success;
        return native.fw_os_mutex_unlock(@ptrCast(mutex));
    }

    pub fn mutexDelete(mutex: *MutexBlock) u32 {
        if (off_target) return success;
        return native.fw_os_mutex_deinit(@ptrCast(mutex));
    }

    fn fwThreadTrampoline(arg: ?*anyopaque) callconv(.c) void {
        if (arg) |fn_ptr| {
            const entry: *const fn () void = @ptrCast(@alignCast(fn_ptr));
            entry();
        }
    }

    pub fn threadCreate(
        thread: *ThreadBlock,
        entry: *const fn () void,
        stack: []u8,
        priority: u32,
    ) u32 {
        if (off_target) {
            const rc = forcedStatus(.thread_create);
            if (rc != success) return rc;
            thread.magic = thread_canary;
            return success;
        }
        const tcfg: FwOsThreadCfg = .{
            .name = object_name,
            .entry = &fwThreadTrampoline,
            .arg = @ptrCast(@constCast(entry)),
            .stack = stack.ptr,
            .stack_bytes = stack.len,
            .priority = fwOsPriority(priority),
        };
        return native.fw_os_thread_create(@ptrCast(thread), &tcfg);
    }

    pub fn threadTerminate(thread: *ThreadBlock) u32 {
        _ = thread;
        return success;
    }

    pub fn threadDelete(thread: *ThreadBlock) u32 {
        if (off_target) return success;
        return native.fw_os_thread_delete(@ptrCast(thread));
    }

    pub fn threadSleep(ms: u32) u32 {
        if (off_target) return success;
        native.fw_os_thread_sleep_ms(ms);
        return success;
    }

    pub fn timeGet() u32 {
        if (off_target) return 0;
        return native.fw_os_uptime_ms();
    }
};

const State = struct {
    initialized: bool = false,
    started: bool = false,
    cfg: Cfg = .{ .stack = &.{}, .priority = 0, .refresh_period_ms = 0, .refresh = null },
    registry: core.Registry = .{},
    mutex: rtos_seam.MutexBlock = .{},
    thread: rtos_seam.ThreadBlock = .{},
    now: ?NowFn = null,
    refresh: ?RefreshFn = null,
};

var state: State = .{};

/// Host-only test seam: arm a one-shot RTOS failure on the next matching call.
pub fn forceRtosFailure(call: RtosCall) void {
    if (off_target) {
        rtos_seam.arm(call);
    }
}

fn defaultNow() u32 {
    return if (off_target) rtos_seam.timeGet() *% core.default_tick_ms else rtos_seam.timeGet();
}

fn nowMs() u32 {
    const hook = state.now orelse defaultNow;
    return hook();
}

fn threadEntry() void {
    while (true) {
        _ = tick() catch {};
        _ = rtos_seam.threadSleep(state.cfg.refresh_period_ms);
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
    if (state.initialized) return error.Busy;

    state.registry.clear();
    state.cfg = cfg;
    state.now = defaultNow;
    state.refresh = cfg.refresh;
    state.started = false;

    if (rtos_seam.mutexCreate(&state.mutex) != rtos_seam.success) return error.RtosMutex;

    state.initialized = true;
}

pub fn deinit() void {
    if (state.initialized) {
        if (state.started) {
            _ = rtos_seam.threadTerminate(&state.thread);
            _ = rtos_seam.threadDelete(&state.thread);
        }
        _ = rtos_seam.mutexDelete(&state.mutex);
    }
    state = .{};
}

pub fn registerThread(name: []const u8, deadline_ms: u32) Error!u8 {
    if (deadline_ms == 0) return error.InvalidArg;
    if (!state.initialized) return error.NotInitialized;
    if (rtos_seam.mutexGet(&state.mutex) != rtos_seam.success) return error.RtosMutex;
    defer _ = rtos_seam.mutexPut(&state.mutex);

    const idx = state.registry.findFree() orelse return error.NoMem;
    state.registry.fill(idx, name, deadline_ms, nowMs());
    return idx;
}

pub fn checkin(handle: u8) Error!void {
    if (handle >= core.max_threads) return error.InvalidArg;
    if (!state.initialized) return error.NotInitialized;
    if (rtos_seam.mutexGet(&state.mutex) != rtos_seam.success) return error.RtosMutex;
    defer _ = rtos_seam.mutexPut(&state.mutex);

    if (!state.registry.isRegistered(handle)) return error.NotFound;
    state.registry.slots[handle].last_checkin_ms = nowMs();
}

pub fn start() Error!void {
    if (!state.initialized) return error.NotInitialized;
    if (state.started) return error.Busy;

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
    if (!state.initialized) return error.NotInitialized;
    if (rtos_seam.mutexGet(&state.mutex) != rtos_seam.success) return error.RtosMutex;

    const verdict = state.registry.verdict(nowMs());
    _ = rtos_seam.mutexPut(&state.mutex);

    const will_refresh = verdict.willRefresh();
    if (will_refresh) {
        if (state.refresh) |hook| hook();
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

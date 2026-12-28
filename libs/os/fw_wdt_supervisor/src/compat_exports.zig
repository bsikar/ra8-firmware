//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! COMPAT(W5C): temporary freestanding weak C-ABI fallback for `fw_wdt_supervisor`
//! when a caller has not yet injected pure-Zig `RtosHooks` via `setRtosHooks`.
//! Delete in W5C once `examples/ek_ra8d2/wdt_supervisor_demo` binds `RtosHooks`.

const builtin = @import("builtin");

const off_target = builtin.os.tag != .freestanding;

const FwOsThreadCfg = extern struct {
    name: ?[*:0]const u8 = null,
    entry: ?*const fn (?*anyopaque) callconv(.c) void = null,
    arg: ?*anyopaque = null,
    stack: ?*anyopaque = null,
    stack_bytes: usize = 0,
    priority: u32 = 2,
};

const status_unsupported: u16 = 0x107;
const object_name: [*:0]const u8 = "ra8_wdt_sup";

fn fwOsPriority(priority: u32) u32 {
    if (priority <= 8) return 3;
    if (priority <= 16) return 2;
    if (priority < 31) return 1;
    return 0;
}

fn fwThreadTrampoline(arg: ?*anyopaque) callconv(.c) void {
    if (arg) |fn_ptr| {
        const entry: *const fn () void = @ptrCast(@alignCast(fn_ptr));
        entry();
    }
}

pub fn mutexInit(mutex: *anyopaque, recursive: bool) u16 {
    if (comptime off_target) return status_unsupported;
    if (@extern(?*const fn (*anyopaque, bool) callconv(.c) u16, .{ .name = "fw_os_mutex_init", .linkage = .weak })) |f| {
        return f(mutex, recursive);
    }
    return status_unsupported;
}

pub fn mutexDeinit(mutex: *anyopaque) u16 {
    if (comptime off_target) return status_unsupported;
    if (@extern(?*const fn (*anyopaque) callconv(.c) u16, .{ .name = "fw_os_mutex_deinit", .linkage = .weak })) |f| {
        return f(mutex);
    }
    return status_unsupported;
}

pub fn mutexLock(mutex: *anyopaque, timeout_ms: u32) u16 {
    if (comptime off_target) return status_unsupported;
    if (@extern(?*const fn (*anyopaque, u32) callconv(.c) u16, .{ .name = "fw_os_mutex_lock", .linkage = .weak })) |f| {
        return f(mutex, timeout_ms);
    }
    return status_unsupported;
}

pub fn mutexUnlock(mutex: *anyopaque) u16 {
    if (comptime off_target) return status_unsupported;
    if (@extern(?*const fn (*anyopaque) callconv(.c) u16, .{ .name = "fw_os_mutex_unlock", .linkage = .weak })) |f| {
        return f(mutex);
    }
    return status_unsupported;
}

pub fn threadCreate(thread: *anyopaque, entry: *const fn () void, stack: []u8, priority: u32) u16 {
    if (comptime off_target) return status_unsupported;
    if (@extern(?*const fn (*anyopaque, *const FwOsThreadCfg) callconv(.c) u16, .{ .name = "fw_os_thread_create", .linkage = .weak })) |f| {
        const tcfg: FwOsThreadCfg = .{
            .name = object_name,
            .entry = &fwThreadTrampoline,
            .arg = @ptrCast(@constCast(entry)),
            .stack = stack.ptr,
            .stack_bytes = stack.len,
            .priority = fwOsPriority(priority),
        };
        return f(thread, &tcfg);
    }
    return status_unsupported;
}

pub fn threadDelete(thread: *anyopaque) u16 {
    if (comptime off_target) return status_unsupported;
    if (@extern(?*const fn (*anyopaque) callconv(.c) u16, .{ .name = "fw_os_thread_delete", .linkage = .weak })) |f| {
        return f(thread);
    }
    return status_unsupported;
}

pub fn threadSleepMs(ms: u32) void {
    if (comptime off_target) return;
    if (@extern(?*const fn (u32) callconv(.c) void, .{ .name = "fw_os_thread_sleep_ms", .linkage = .weak })) |f| {
        f(ms);
    }
}

pub fn uptimeMs() u32 {
    if (comptime off_target) return 0;
    if (@extern(?*const fn () callconv(.c) u32, .{ .name = "fw_os_uptime_ms", .linkage = .weak })) |f| {
        return f();
    }
    return 0;
}

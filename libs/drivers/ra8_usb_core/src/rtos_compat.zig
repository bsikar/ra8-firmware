//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig DI seam for `fw_rtos` ThreadX semaphore/thread primitives used by
//! `ra8_usb_core_runtime`, with temporary weak `@extern` fallback.
//!
//! W5C wiring note: add `.{ .name = "fw_rtos", .module = pb.depMod("fw_rtos", "fw_rtos") }`
//! to `usb_types` / `ra8_usb_core_runtime` in `build/workspace/ra8_pkgs.zig`
//! and `libs/drivers/ra8_usb_core/build.zig`, then route directly to `fw_rtos`
//! and delete this file.

const t = @import("usb_types.zig");

pub const ThreadEntryFn = *const fn (usize) callconv(.c) void;

pub const RtosOps = struct {
    semaphore_create: ?*const fn (*t.TxSemaphore, [*:0]u8, usize) u32 = null,
    semaphore_delete: ?*const fn (*t.TxSemaphore) u32 = null,
    semaphore_put: ?*const fn (*t.TxSemaphore) u32 = null,
    semaphore_get: ?*const fn (*t.TxSemaphore, usize) u32 = null,
    thread_create: ?*const fn (
        *t.TxThread,
        [*:0]u8,
        ThreadEntryFn,
        usize,
        ?*anyopaque,
        usize,
        u32,
        u32,
        usize,
        u32,
    ) u32 = null,
    thread_terminate: ?*const fn (*t.TxThread) u32 = null,
    thread_delete: ?*const fn (*t.TxThread) u32 = null,
    thread_sleep: ?*const fn (usize) u32 = null,
};

var ops: RtosOps = .{};

pub fn setRtosOps(next: RtosOps) void {
    ops = next;
}

pub fn resetRtosOps() void {
    ops = .{};
}

const SemCreateExtern = fn (*t.TxSemaphore, [*:0]u8, usize) callconv(.c) u32;
const SemDeleteExtern = fn (*t.TxSemaphore) callconv(.c) u32;
const SemPutExtern = fn (*t.TxSemaphore) callconv(.c) u32;
const SemGetExtern = fn (*t.TxSemaphore, usize) callconv(.c) u32;
const ThreadCreateExtern = fn (
    *t.TxThread,
    [*:0]u8,
    ThreadEntryFn,
    usize,
    ?*anyopaque,
    usize,
    u32,
    u32,
    usize,
    u32,
) callconv(.c) u32;
const ThreadTerminateExtern = fn (*t.TxThread) callconv(.c) u32;
const ThreadDeleteExtern = fn (*t.TxThread) callconv(.c) u32;
const ThreadSleepExtern = fn (usize) callconv(.c) u32;

pub fn semaphoreCreate(sem: *t.TxSemaphore, name: [*:0]u8, initial_count: usize) u32 {
    if (ops.semaphore_create) |f| return f(sem, name, initial_count);
    if (@extern(?*const SemCreateExtern, .{ .name = "_tx_semaphore_create", .linkage = .weak })) |f| {
        return f(sem, name, initial_count);
    }
    return t.UX_ERROR;
}

pub fn semaphoreDelete(sem: *t.TxSemaphore) u32 {
    if (ops.semaphore_delete) |f| return f(sem);
    if (@extern(?*const SemDeleteExtern, .{ .name = "_tx_semaphore_delete", .linkage = .weak })) |f| {
        return f(sem);
    }
    return t.UX_ERROR;
}

pub fn semaphorePut(sem: *t.TxSemaphore) u32 {
    if (ops.semaphore_put) |f| return f(sem);
    if (@extern(?*const SemPutExtern, .{ .name = "_tx_semaphore_put", .linkage = .weak })) |f| {
        return f(sem);
    }
    return t.UX_ERROR;
}

pub fn semaphoreGet(sem: *t.TxSemaphore, wait_option: usize) u32 {
    if (ops.semaphore_get) |f| return f(sem, wait_option);
    if (@extern(?*const SemGetExtern, .{ .name = "_tx_semaphore_get", .linkage = .weak })) |f| {
        return f(sem, wait_option);
    }
    return t.UX_ERROR;
}

pub fn threadCreate(
    thread_ptr: *t.TxThread,
    name_ptr: [*:0]u8,
    entry_function: ThreadEntryFn,
    entry_input: usize,
    stack_start: ?*anyopaque,
    stack_size: usize,
    priority: u32,
    preempt_threshold: u32,
    time_slice: usize,
    auto_start: u32,
) u32 {
    if (ops.thread_create) |f| {
        return f(thread_ptr, name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start);
    }
    if (@extern(?*const ThreadCreateExtern, .{ .name = "_tx_thread_create", .linkage = .weak })) |f| {
        return f(thread_ptr, name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start);
    }
    return t.UX_ERROR;
}

pub fn threadTerminate(thread_ptr: *t.TxThread) u32 {
    if (ops.thread_terminate) |f| return f(thread_ptr);
    if (@extern(?*const ThreadTerminateExtern, .{ .name = "_tx_thread_terminate", .linkage = .weak })) |f| {
        return f(thread_ptr);
    }
    return t.UX_ERROR;
}

pub fn threadDelete(thread_ptr: *t.TxThread) u32 {
    if (ops.thread_delete) |f| return f(thread_ptr);
    if (@extern(?*const ThreadDeleteExtern, .{ .name = "_tx_thread_delete", .linkage = .weak })) |f| {
        return f(thread_ptr);
    }
    return t.UX_ERROR;
}

pub fn threadSleep(ticks: usize) u32 {
    if (ops.thread_sleep) |f| return f(ticks);
    if (@extern(?*const ThreadSleepExtern, .{ .name = "_tx_thread_sleep", .linkage = .weak })) |f| {
        return f(ticks);
    }
    return t.UX_ERROR;
}

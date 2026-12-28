//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Architecture-neutral OS port contract (`fw_os`): threads, mutexes,
//! semaphores, IRQ critical sections, time, and optional message queues.

const std = @import("std");

pub const Ra8Err = u16;
pub const IrqKey = u32;

pub const threadStorageWords: usize = 32;
pub const mutexStorageWords: usize = 16;
pub const semStorageWords: usize = 16;
pub const queueStorageWords: usize = 16;

pub const noWait: u32 = 0;
pub const waitForever: u32 = std.math.maxInt(u32);

pub const priorityIdle: u8 = 0;
pub const priorityLow: u8 = 1;
pub const priorityNormal: u8 = 2;
pub const priorityHigh: u8 = 3;

// Compatibility aliases for external test suites until final integration.
pub const K_FW_OS_THREAD_STORAGE_WORDS = threadStorageWords;
pub const K_FW_OS_MUTEX_STORAGE_WORDS = mutexStorageWords;
pub const K_FW_OS_SEM_STORAGE_WORDS = semStorageWords;
pub const K_FW_OS_QUEUE_STORAGE_WORDS = queueStorageWords;
pub const K_FW_OS_NO_WAIT = noWait;
pub const K_FW_OS_WAIT_FOREVER = waitForever;
pub const k_fw_os_priority_idle = priorityIdle;
pub const k_fw_os_priority_low = priorityLow;
pub const k_fw_os_priority_normal = priorityNormal;
pub const k_fw_os_priority_high = priorityHigh;

pub const Priority = enum(u8) {
    idle = priorityIdle,
    low = priorityLow,
    normal = priorityNormal,
    high = priorityHigh,
};

pub const Thread = extern struct {
    storage: [threadStorageWords]u64 = @splat(0),
};

pub const Mutex = extern struct {
    storage: [mutexStorageWords]u64 = @splat(0),
};

pub const Sem = extern struct {
    storage: [semStorageWords]u64 = @splat(0),
};

pub const Queue = extern struct {
    storage: [queueStorageWords]u64 = @splat(0),
};

pub extern fn fw_os_irq_lock() callconv(.c) IrqKey;
pub extern fn fw_os_irq_unlock(key: IrqKey) callconv(.c) void;
pub extern fn fw_os_uptime_ms() callconv(.c) u32;
pub extern fn fw_os_tick_hz() callconv(.c) u32;

/// Parameterised contract view for the `FW_OS_HAS_QUEUE` capability flag:
/// when `has_queue` is false, `Queue` resolves to `void`.
pub fn Contract(comptime has_queue: bool) type {
    return struct {
        pub const hasQueue: bool = has_queue;
        pub const FW_OS_HAS_QUEUE: bool = has_queue;
        pub const threadStorageWords = parent.threadStorageWords;
        pub const mutexStorageWords = parent.mutexStorageWords;
        pub const semStorageWords = parent.semStorageWords;
        pub const queueStorageWords = parent.queueStorageWords;
        pub const noWait = parent.noWait;
        pub const waitForever = parent.waitForever;
        pub const priorityIdle = parent.priorityIdle;
        pub const priorityLow = parent.priorityLow;
        pub const priorityNormal = parent.priorityNormal;
        pub const priorityHigh = parent.priorityHigh;
        pub const Priority = parent.Priority;
        pub const IrqKey = parent.IrqKey;
        pub const Thread = parent.Thread;
        pub const Mutex = parent.Mutex;
        pub const Sem = parent.Sem;
        pub const Queue = if (has_queue) parent.Queue else void;
        pub const fw_os_irq_lock = parent.fw_os_irq_lock;
        pub const fw_os_irq_unlock = parent.fw_os_irq_unlock;
        const parent = @import("fw_os.zig");
    };
}

comptime {
    if (noWait == waitForever) @compileError("sentinels must differ");
    if (threadStorageWords == 0) @compileError("thread storage cannot be zero");
    if (mutexStorageWords == 0) @compileError("mutex storage cannot be zero");
    if (semStorageWords == 0) @compileError("sem storage cannot be zero");
    if (@sizeOf(IrqKey) != @sizeOf(u32)) @compileError("IrqKey must be 32 bits");
}

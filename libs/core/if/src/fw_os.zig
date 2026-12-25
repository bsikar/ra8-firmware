//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Architecture-neutral OS port contract (`fw_os`): threads, mutexes,
//! semaphores, IRQ critical sections, time, and optional message queues.

const std = @import("std");

pub const ra8_err_t = u16;
pub const fw_os_irq_key_t = u32;

pub const K_FW_OS_THREAD_STORAGE_WORDS: usize = 32;
pub const K_FW_OS_MUTEX_STORAGE_WORDS: usize = 16;
pub const K_FW_OS_SEM_STORAGE_WORDS: usize = 16;
pub const K_FW_OS_QUEUE_STORAGE_WORDS: usize = 16;

pub const K_FW_OS_NO_WAIT: u32 = 0;
pub const K_FW_OS_WAIT_FOREVER: u32 = std.math.maxInt(u32);

pub const k_fw_os_priority_idle: u8 = 0;
pub const k_fw_os_priority_low: u8 = 1;
pub const k_fw_os_priority_normal: u8 = 2;
pub const k_fw_os_priority_high: u8 = 3;

pub const fw_os_priority_t = enum(u8) {
    idle = k_fw_os_priority_idle,
    low = k_fw_os_priority_low,
    normal = k_fw_os_priority_normal,
    high = k_fw_os_priority_high,
};

pub const fw_os_thread_t = extern struct {
    storage: [K_FW_OS_THREAD_STORAGE_WORDS]u64 = @splat(0),
};

pub const fw_os_mutex_t = extern struct {
    storage: [K_FW_OS_MUTEX_STORAGE_WORDS]u64 = @splat(0),
};

pub const fw_os_sem_t = extern struct {
    storage: [K_FW_OS_SEM_STORAGE_WORDS]u64 = @splat(0),
};

pub const fw_os_queue_t = extern struct {
    storage: [K_FW_OS_QUEUE_STORAGE_WORDS]u64 = @splat(0),
};

pub extern fn fw_os_irq_lock() callconv(.c) fw_os_irq_key_t;
pub extern fn fw_os_irq_unlock(key: fw_os_irq_key_t) callconv(.c) void;
pub extern fn fw_os_uptime_ms() callconv(.c) u32;
pub extern fn fw_os_tick_hz() callconv(.c) u32;

/// Parameterised contract view matching the historical `FW_OS_HAS_QUEUE`
/// capability flag: when `has_queue` is false, `fw_os_queue_t` is omitted.
pub fn Contract(comptime has_queue: bool) type {
    if (has_queue) {
        return struct {
            pub const FW_OS_HAS_QUEUE: u8 = 1;
            pub const K_FW_OS_THREAD_STORAGE_WORDS = @This().parent.K_FW_OS_THREAD_STORAGE_WORDS;
            pub const K_FW_OS_MUTEX_STORAGE_WORDS = @This().parent.K_FW_OS_MUTEX_STORAGE_WORDS;
            pub const K_FW_OS_SEM_STORAGE_WORDS = @This().parent.K_FW_OS_SEM_STORAGE_WORDS;
            pub const K_FW_OS_QUEUE_STORAGE_WORDS = @This().parent.K_FW_OS_QUEUE_STORAGE_WORDS;
            pub const K_FW_OS_NO_WAIT = @This().parent.K_FW_OS_NO_WAIT;
            pub const K_FW_OS_WAIT_FOREVER = @This().parent.K_FW_OS_WAIT_FOREVER;
            pub const k_fw_os_priority_idle = @This().parent.k_fw_os_priority_idle;
            pub const k_fw_os_priority_low = @This().parent.k_fw_os_priority_low;
            pub const k_fw_os_priority_normal = @This().parent.k_fw_os_priority_normal;
            pub const k_fw_os_priority_high = @This().parent.k_fw_os_priority_high;
            pub const fw_os_irq_key_t = @This().parent.fw_os_irq_key_t;
            pub const fw_os_thread_t = @This().parent.fw_os_thread_t;
            pub const fw_os_mutex_t = @This().parent.fw_os_mutex_t;
            pub const fw_os_sem_t = @This().parent.fw_os_sem_t;
            pub const fw_os_queue_t = @This().parent.fw_os_queue_t;
            pub const fw_os_irq_lock = @This().parent.fw_os_irq_lock;
            pub const fw_os_irq_unlock = @This().parent.fw_os_irq_unlock;
            const parent = @import("fw_os.zig");
        };
    }
    return struct {
        pub const FW_OS_HAS_QUEUE: u8 = 0;
        pub const K_FW_OS_THREAD_STORAGE_WORDS = @This().parent.K_FW_OS_THREAD_STORAGE_WORDS;
        pub const K_FW_OS_MUTEX_STORAGE_WORDS = @This().parent.K_FW_OS_MUTEX_STORAGE_WORDS;
        pub const K_FW_OS_SEM_STORAGE_WORDS = @This().parent.K_FW_OS_SEM_STORAGE_WORDS;
        pub const K_FW_OS_QUEUE_STORAGE_WORDS = @This().parent.K_FW_OS_QUEUE_STORAGE_WORDS;
        pub const K_FW_OS_NO_WAIT = @This().parent.K_FW_OS_NO_WAIT;
        pub const K_FW_OS_WAIT_FOREVER = @This().parent.K_FW_OS_WAIT_FOREVER;
        pub const k_fw_os_priority_idle = @This().parent.k_fw_os_priority_idle;
        pub const k_fw_os_priority_low = @This().parent.k_fw_os_priority_low;
        pub const k_fw_os_priority_normal = @This().parent.k_fw_os_priority_normal;
        pub const k_fw_os_priority_high = @This().parent.k_fw_os_priority_high;
        pub const fw_os_irq_key_t = @This().parent.fw_os_irq_key_t;
        pub const fw_os_thread_t = @This().parent.fw_os_thread_t;
        pub const fw_os_mutex_t = @This().parent.fw_os_mutex_t;
        pub const fw_os_sem_t = @This().parent.fw_os_sem_t;
        pub const fw_os_irq_lock = @This().parent.fw_os_irq_lock;
        pub const fw_os_irq_unlock = @This().parent.fw_os_irq_unlock;
        const parent = @import("fw_os.zig");
    };
}

comptime {
    if (K_FW_OS_NO_WAIT == K_FW_OS_WAIT_FOREVER) @compileError("sentinels must differ");
    if (K_FW_OS_THREAD_STORAGE_WORDS == 0) @compileError("thread storage cannot be zero");
    if (K_FW_OS_MUTEX_STORAGE_WORDS == 0) @compileError("mutex storage cannot be zero");
    if (K_FW_OS_SEM_STORAGE_WORDS == 0) @compileError("sem storage cannot be zero");
    if (@sizeOf(fw_os_irq_key_t) != @sizeOf(u32)) @compileError("fw_os_irq_key_t must be 32 bits");
}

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
pub const fw_os_priority_idle = priorityIdle;
pub const fw_os_priority_low = priorityLow;
pub const fw_os_priority_normal = priorityNormal;
pub const fw_os_priority_high = priorityHigh;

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

/// Pure-Zig DI hook table for OS critical section and clock services.
pub const Hooks = struct {
    irqLock: *const fn () IrqKey = defaultIrqLock,
    irqUnlock: *const fn (IrqKey) void = defaultIrqUnlock,
    uptimeMs: *const fn () u32 = defaultUptimeMs,
    tickHz: *const fn () u32 = defaultTickHz,

    fn defaultIrqLock() IrqKey {
        return 0;
    }

    fn defaultIrqUnlock(_: IrqKey) void {}

    fn defaultUptimeMs() u32 {
        return 0;
    }

    fn defaultTickHz() u32 {
        return 1000;
    }
};

var hooks: Hooks = .{};

pub fn registerHooks(next: Hooks) void {
    hooks = next;
}

pub fn resetHooks() void {
    hooks = .{};
}

pub fn fw_os_irq_lock() IrqKey {
    return hooks.irqLock();
}

pub fn fw_os_irq_unlock(key: IrqKey) void {
    hooks.irqUnlock(key);
}

pub fn fw_os_uptime_ms() u32 {
    return hooks.uptimeMs();
}

pub fn fw_os_tick_hz() u32 {
    return hooks.tickHz();
}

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

test "every handle is 8-byte aligned and exactly as large as its caps constant" {
    try expectStorage(os.Thread, os.threadStorageWords);
    try expectStorage(os.Mutex, os.mutexStorageWords);
    try expectStorage(os.Sem, os.semStorageWords);
}

test "the queue handle obeys the same rule when a binding enables queues" {
    try std.testing.expect(os_queue.hasQueue);
    try std.testing.expect(os_queue.FW_OS_HAS_QUEUE);
    try expectStorage(os_queue.Queue, os_queue.queueStorageWords);
}

test "the queue block stays disabled by default" {
    try std.testing.expect(!os.hasQueue);
    try std.testing.expect(!os.FW_OS_HAS_QUEUE);
    try std.testing.expectEqual(void, os.Queue);
}

test "the priority band starts at zero and is contiguous" {
    try std.testing.expectEqual(@as(u8, 0), os.priorityIdle);
    try std.testing.expectEqual(os.priorityIdle + 1, os.priorityLow);
    try std.testing.expectEqual(os.priorityLow + 1, os.priorityNormal);
    try std.testing.expectEqual(os.priorityNormal + 1, os.priorityHigh);
}

test "no-wait is the zero duration and wait-forever tops the millisecond range" {
    try std.testing.expectEqual(@as(u32, 0), os.noWait);
    try std.testing.expectEqual(std.math.maxInt(u32), os.waitForever);
}

test "irq critical section exposes a 32-bit key and lock/unlock declarations" {
    try std.testing.expectEqual(@sizeOf(u32), @sizeOf(os.IrqKey));
    try std.testing.expect(@hasDecl(os, "fw_os_irq_lock"));
    try std.testing.expect(@hasDecl(os, "fw_os_irq_unlock"));
}

const fw_os = @This();
const os = fw_os.Contract(false);
const os_queue = fw_os.Contract(true);

const word_bytes = @sizeOf(u64);

fn expectStorage(comptime Handle: type, comptime words: comptime_int) !void {
    try std.testing.expect(@alignOf(Handle) >= @alignOf(u64));
    try std.testing.expectEqual(words * word_bytes, @sizeOf(Handle));
}

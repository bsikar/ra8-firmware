//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Conformance of the pure-Zig `fw_os` port contract in `src/fw_os.zig`.

const std = @import("std");

comptime {
    _ = @import("abi_fake.zig");
}

const fw_os = @import("fw_os");
const os = fw_os.Contract(false);
const os_queue = fw_os.Contract(true);

const word_bytes = @sizeOf(u64);

fn expectStorage(comptime Handle: type, comptime words: comptime_int) !void {
    try std.testing.expect(@alignOf(Handle) >= @alignOf(u64));
    try std.testing.expectEqual(words * word_bytes, @sizeOf(Handle));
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

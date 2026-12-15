//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host deterministic tests for first-party ThreadX C-ABI compat (`tx_compat.zig`).

const std = @import("std");
const tx = @import("tx_compat");

test "tx_compat mutex recursive pre-scheduler and started" {
    tx.resetForTest();
    var m: tx.TxMutex = .{};
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_mutex_create(&m, null, 1, @sizeOf(tx.TxMutex)));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_mutex_get(&m, tx.TX_WAIT_FOREVER));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_mutex_get(&m, tx.TX_WAIT_FOREVER));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_mutex_put(&m));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_mutex_put(&m));
    try std.testing.expectEqual(tx.TX_NOT_OWNED, tx._tx_mutex_put(&m));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_mutex_delete(&m));
}

test "tx_compat semaphore ceiling put and info" {
    tx.resetForTest();
    var s: tx.TxSemaphore = .{};
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_semaphore_create(&s, null, 1, @sizeOf(tx.TxSemaphore)));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_semaphore_ceiling_put(&s, 2));
    var cur: tx.ULONG = 0;
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_semaphore_info_get(&s, null, &cur, null, null, null));
    try std.testing.expectEqual(@as(tx.ULONG, 2), cur);
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_semaphore_ceiling_put(&s, 2));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_semaphore_info_get(&s, null, &cur, null, null, null));
    try std.testing.expectEqual(@as(tx.ULONG, 2), cur);
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_semaphore_get(&s, tx.TX_NO_WAIT));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_semaphore_get(&s, tx.TX_NO_WAIT));
    try std.testing.expectEqual(tx.TX_NO_INSTANCE, tx._tx_semaphore_get(&s, tx.TX_NO_WAIT));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_semaphore_delete(&s));
}

test "tx_compat event flags AND/OR set/clear" {
    tx.resetForTest();
    var g: tx.TxEventFlagsGroup = .{};
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_event_flags_create(&g, null, @sizeOf(tx.TxEventFlagsGroup)));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_event_flags_set(&g, 0x05, tx.TX_OR));
    var actual: tx.ULONG = 0;
    try std.testing.expectEqual(tx.TX_NO_EVENTS, tx._tx_event_flags_get(&g, 0x03, tx.TX_AND_CLEAR, &actual, tx.TX_NO_WAIT));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_event_flags_get(&g, 0x05, tx.TX_AND_CLEAR, &actual, tx.TX_NO_WAIT));
    try std.testing.expectEqual(@as(tx.ULONG, 0x05), actual);
    try std.testing.expectEqual(tx.TX_NO_EVENTS, tx._tx_event_flags_get(&g, 0x01, tx.TX_OR, &actual, tx.TX_NO_WAIT));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_event_flags_set(&g, 0x0F, tx.TX_OR));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_event_flags_set(&g, 0x03, tx.TX_AND));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_event_flags_get(&g, 0x03, tx.TX_AND, &actual, tx.TX_NO_WAIT));
    try std.testing.expectEqual(@as(tx.ULONG, 0x03), actual);
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_event_flags_delete(&g));
}

test "tx_compat queue send front_send receive flush" {
    tx.resetForTest();
    var q: tx.TxQueue = .{};
    var buf: [6]tx.ULONG = @splat(0);
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_queue_create(&q, null, 2, &buf, @sizeOf(@TypeOf(buf)), @sizeOf(tx.TxQueue)));

    var m1: [2]tx.ULONG = .{ 11, 22 };
    var m2: [2]tx.ULONG = .{ 33, 44 };
    var m3: [2]tx.ULONG = .{ 55, 66 };
    var m4: [2]tx.ULONG = .{ 77, 88 };
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_send(&q, &m1, tx.TX_NO_WAIT));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_send(&q, &m2, tx.TX_NO_WAIT));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_front_send(&q, &m3, tx.TX_NO_WAIT));
    try std.testing.expectEqual(tx.TX_QUEUE_FULL, tx._tx_queue_send(&q, &m4, tx.TX_NO_WAIT));

    var out: [2]tx.ULONG = .{ 0, 0 };
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_receive(&q, &out, tx.TX_NO_WAIT));
    try std.testing.expectEqualSlices(tx.ULONG, &m3, &out);
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_receive(&q, &out, tx.TX_NO_WAIT));
    try std.testing.expectEqualSlices(tx.ULONG, &m1, &out);
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_flush(&q));
    try std.testing.expectEqual(tx.TX_QUEUE_EMPTY, tx._tx_queue_receive(&q, &out, tx.TX_NO_WAIT));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_queue_delete(&q));
}

var g_timer_hits: u32 = 0;
fn onTestTimer(arg: tx.ULONG) callconv(.c) void {
    g_timer_hits += @intCast(arg);
}

test "tx_compat timers periodic and deactivate" {
    tx.resetForTest();
    g_timer_hits = 0;
    var t: tx.TxTimer = .{};
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_timer_create(&t, null, &onTestTimer, 2, 3, 2, tx.TX_AUTO_ACTIVATE, @sizeOf(tx.TxTimer)));
    tx._tx_timer_interrupt();
    tx._tx_timer_interrupt();
    try std.testing.expectEqual(@as(u32, 0), g_timer_hits);
    tx._tx_timer_interrupt();
    try std.testing.expectEqual(@as(u32, 2), g_timer_hits);
    tx._tx_timer_interrupt();
    tx._tx_timer_interrupt();
    try std.testing.expectEqual(@as(u32, 4), g_timer_hits);
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_timer_deactivate(&t));
    tx._tx_timer_interrupt();
    tx._tx_timer_interrupt();
    try std.testing.expectEqual(@as(u32, 4), g_timer_hits);
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_timer_delete(&t));
}

test "tx_compat byte pool coalesce and block pool" {
    tx.resetForTest();
    var heap: [2048]u8 align(16) = @splat(0);
    var bp: tx.TxBytePool = .{};
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_byte_pool_create(&bp, null, &heap, heap.len, @sizeOf(tx.TxBytePool)));

    var p1: ?*anyopaque = null;
    var p2: ?*anyopaque = null;
    var p3: ?*anyopaque = null;
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_byte_allocate(&bp, &p1, 512, tx.TX_NO_WAIT));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_byte_allocate(&bp, &p2, 512, tx.TX_NO_WAIT));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_byte_release(p1));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_byte_release(p2));
    // Re-allocating 1024 requires coalescing p1+p2.
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_byte_allocate(&bp, &p3, 1024, tx.TX_NO_WAIT));
    try std.testing.expect(p3 != null);
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_byte_release(p3));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_byte_pool_delete(&bp));

    var blk_mem: [512]u8 align(16) = @splat(0);
    var blkp: tx.TxBlockPool = .{};
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._txe_block_pool_create(&blkp, null, 32, &blk_mem, blk_mem.len, @sizeOf(tx.TxBlockPool)));
    var b1: ?*anyopaque = null;
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_block_allocate(&blkp, &b1, tx.TX_NO_WAIT));
    try std.testing.expect(b1 != null);
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_block_release(b1));
    try std.testing.expectEqual(tx.TX_SUCCESS, tx._tx_block_pool_delete(&blkp));
}

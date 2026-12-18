// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_esp_hosted_rtos_pool.c`.

const std = @import("std");
const c = @import("misc_part2_esp_compat");

const k_t_pool_foreign_bytes: usize = 64;
const k_t_pool_grow_bytes: usize = 128;
const k_t_pool_calloc_bytes: usize = 128;
const k_t_pool_drain_attempts: u32 = 64;
const k_t_pool_drain_chunk: usize = 8192;
const k_t_pool_stat_poison: u32 = 0xFFFFFFFF;
const k_t_pool_msg_bytes: u32 = 28;
const k_t_pool_msg_over_bytes: u32 = 68;
const k_t_pool_depth_over: u32 = 65;
const k_t_pool_msg_seed: u8 = 0xA0;
const k_t_pool_fill_byte: u8 = 0xAB;
const k_hosted_block_max_int: c_int = -1;

var s_funcs: c.hosted_osi_funcs_t = std.mem.zeroes(c.hosted_osi_funcs_t);

fn internalResetPort() !void {
    if (c.priv_ra8_esp_hosted_rtos_is_ready()) {
        _ = c.priv_ra8_esp_hosted_rtos_deinit();
    }
    c.internal_ra8_esp_hosted_tx_shim_reset();
    s_funcs = std.mem.zeroes(c.hosted_osi_funcs_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_bind(&s_funcs));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_bind_pool(&s_funcs));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_bind_sync(&s_funcs));
}

fn internalCleanupPort() void {
    if (c.priv_ra8_esp_hosted_rtos_is_ready()) {
        _ = c.priv_ra8_esp_hosted_rtos_deinit();
    }
}

test "malloc_align returns a genuinely aligned block that frees" {
    defer internalCleanupPort();
    try internalResetPort();
    const p = s_funcs._h_malloc_align.?(100, c.HOSTED_MEM_ALIGNMENT_64);
    try std.testing.expect(p != null);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(p.?) % c.HOSTED_MEM_ALIGNMENT_64);

    var recorded: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_block_size(p, &recorded));
    try std.testing.expectEqual(@as(usize, 100), recorded);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_release(p));

    try std.testing.expect(s_funcs._h_malloc_align.?(100, 0) == null);
    try std.testing.expect(s_funcs._h_malloc_align.?(100, 128) == null);
    try std.testing.expect(s_funcs._h_malloc_align.?(100, 24) == null);
    try std.testing.expect(s_funcs._h_malloc.?(0) == null);
    try std.testing.expect(s_funcs._h_malloc.?(8193) == null);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_esp_hosted_rtos_release(null));
    var foreign: [k_t_pool_foreign_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_esp_hosted_rtos_release(&foreign[32]));
}

test "realloc preserves contents growing and shrinking" {
    defer internalCleanupPort();
    try internalResetPort();
    const small_ptr = s_funcs._h_realloc.?(null, 32);
    try std.testing.expect(small_ptr != null);
    const small: [*]u8 = @ptrCast(small_ptr.?);
    for (0..32) |i| {
        small[i] = @intCast(i + 1);
    }

    const grown_ptr = s_funcs._h_realloc.?(small_ptr, k_t_pool_grow_bytes);
    try std.testing.expect(grown_ptr != null);
    const grown: [*]const u8 = @ptrCast(grown_ptr.?);
    for (0..32) |i| {
        try std.testing.expectEqual(@as(u8, @intCast(i + 1)), grown[i]);
    }
    var recorded: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_block_size(grown_ptr, &recorded));
    try std.testing.expectEqual(k_t_pool_grow_bytes, recorded);

    const shrunk_ptr = s_funcs._h_realloc.?(grown_ptr, 16);
    try std.testing.expect(shrunk_ptr != null);
    const shrunk: [*]const u8 = @ptrCast(shrunk_ptr.?);
    for (0..16) |i| {
        try std.testing.expectEqual(@as(u8, @intCast(i + 1)), shrunk[i]);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_block_size(shrunk_ptr, &recorded));
    try std.testing.expectEqual(@as(usize, 16), recorded);

    try std.testing.expect(s_funcs._h_realloc.?(shrunk_ptr, 0) == null);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_esp_hosted_rtos_block_size(null, &recorded));
}

test "calloc zeroes its block and refuses an overflowing product" {
    defer internalCleanupPort();
    try internalResetPort();
    const p_raw = s_funcs._h_calloc.?(8, 16);
    try std.testing.expect(p_raw != null);
    const p: [*]const u8 = @ptrCast(p_raw.?);
    for (0..k_t_pool_calloc_bytes) |i| {
        try std.testing.expectEqual(@as(u8, 0), p[i]);
    }
    try std.testing.expect(s_funcs._h_calloc.?(0, 16) == null);
    try std.testing.expect(s_funcs._h_calloc.?(8, 0) == null);
    try std.testing.expect(s_funcs._h_calloc.?(0x40000000, 16) == null);
    s_funcs._h_free.?(p_raw);
    s_funcs._h_free.?(null);
}

test "pool exhaustion reports null" {
    defer internalCleanupPort();
    try internalResetPort();
    c.internal_ra8_esp_hosted_tx_shim_arm(c.k_ra8_esp_hosted_tx_shim_family_pool, c.TX_NO_MEMORY);
    try std.testing.expect(s_funcs._h_malloc.?(64) == null);
    c.internal_ra8_esp_hosted_tx_shim_arm(c.k_ra8_esp_hosted_tx_shim_family_pool, c.TX_SUCCESS);
    try std.testing.expect(s_funcs._h_malloc.?(64) == null);
    try std.testing.expect(s_funcs._h_malloc.?(64) != null);

    var exhausted = false;
    for (0..k_t_pool_drain_attempts) |_| {
        if (s_funcs._h_malloc.?(k_t_pool_drain_chunk) == null) {
            exhausted = true;
            break;
        }
    }
    try std.testing.expect(exhausted);
}

test "pool stats report live ThreadX byte-pool numbers" {
    defer internalCleanupPort();
    try internalResetPort();
    var before_avail: u32 = 0;
    var before_frags: u32 = 0;
    c.priv_ra8_esp_hosted_rtos_pool_stats(&before_avail, &before_frags);
    try std.testing.expect(before_avail > 0);

    try std.testing.expect(s_funcs._h_malloc.?(1600) != null);
    var after_avail: u32 = 0;
    var after_frags: u32 = 0;
    c.priv_ra8_esp_hosted_rtos_pool_stats(&after_avail, &after_frags);
    try std.testing.expect(after_avail < before_avail);
    try std.testing.expect(after_frags > before_frags);

    c.priv_ra8_esp_hosted_rtos_pool_stats(null, null);

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
    var down_avail: u32 = k_t_pool_stat_poison;
    var down_frags: u32 = k_t_pool_stat_poison;
    c.priv_ra8_esp_hosted_rtos_pool_stats(&down_avail, &down_frags);
    try std.testing.expectEqual(@as(u32, 0), down_avail);
    try std.testing.expectEqual(@as(u32, 0), down_frags);
}

test "memcpy and memset rows work and guard null arguments" {
    defer internalCleanupPort();
    try internalResetPort();
    const src: [8]u8 = .{ 1, 2, 3, 4, 5, 6, 7, 8 };
    var dst: [8]u8 = @splat(0);
    try std.testing.expect(s_funcs._h_memcpy.?(&dst, &src, src.len) == @as(?*anyopaque, &dst));
    try std.testing.expectEqualSlices(u8, &src, &dst);
    try std.testing.expect(s_funcs._h_memcpy.?(null, &src, src.len) == null);
    try std.testing.expect(s_funcs._h_memcpy.?(&dst, null, src.len) == null);

    try std.testing.expect(s_funcs._h_memset.?(&dst, k_t_pool_fill_byte, dst.len) == @as(?*anyopaque, &dst));
    for (dst) |b| {
        try std.testing.expectEqual(k_t_pool_fill_byte, b);
    }
    try std.testing.expect(s_funcs._h_memset.?(null, 0, dst.len) == null);
}

test "queue round-trip; empty dequeue fails without blocking" {
    defer internalCleanupPort();
    try internalResetPort();
    const q = s_funcs._h_create_queue.?(2, k_t_pool_msg_bytes);
    try std.testing.expect(q != null);
    try std.testing.expectEqual(@as(c_int, 0), s_funcs._h_queue_msg_waiting.?(q));

    var sent: [k_t_pool_msg_bytes]u8 = undefined;
    var got: [k_t_pool_msg_bytes]u8 = @splat(0);
    for (0..k_t_pool_msg_bytes) |i| {
        sent[i] = k_t_pool_msg_seed +% @as(u8, @truncate(i));
    }
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_queue_item.?(q, &sent, k_hosted_block_max_int));
    try std.testing.expectEqual(@as(c_int, 1), s_funcs._h_queue_msg_waiting.?(q));
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_dequeue_item.?(q, &got, 0));
    try std.testing.expectEqualSlices(u8, &sent, &got);
    try std.testing.expectEqual(@as(c_int, 0), s_funcs._h_queue_msg_waiting.?(q));

    try std.testing.expectEqual(c.RET_FAIL_TIMEOUT, s_funcs._h_dequeue_item.?(q, &got, 0));

    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_queue_item.?(null, &sent, 0));
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_queue_item.?(q, null, 0));
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_dequeue_item.?(null, &got, 0));
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_dequeue_item.?(q, null, 0));
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_queue_msg_waiting.?(null));
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_reset_queue.?(null));
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_destroy_queue.?(null));

    try std.testing.expectEqual(c.RET_OK, s_funcs._h_destroy_queue.?(q));
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_queue_msg_waiting.?(q));
}

test "full queue reports a timeout after asking to block forever" {
    defer internalCleanupPort();
    try internalResetPort();
    const q = s_funcs._h_create_queue.?(2, k_t_pool_msg_bytes);
    try std.testing.expect(q != null);
    var msg: [k_t_pool_msg_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_queue_item.?(q, &msg, k_hosted_block_max_int));
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_queue_item.?(q, &msg, k_hosted_block_max_int));
    try std.testing.expectEqual(c.RET_FAIL_TIMEOUT, s_funcs._h_queue_item.?(q, &msg, k_hosted_block_max_int));
    const tq: *const c.TX_QUEUE = @ptrCast(@alignCast(q.?));
    try std.testing.expectEqual(c.TX_WAIT_FOREVER, tq.last_wait);

    try std.testing.expectEqual(@as(c_int, 2), s_funcs._h_queue_msg_waiting.?(q));
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_reset_queue.?(q));
    try std.testing.expectEqual(@as(c_int, 0), s_funcs._h_queue_msg_waiting.?(q));
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_destroy_queue.?(q));
}

test "queue create bounds and fixed-table exhaustion" {
    defer internalCleanupPort();
    try internalResetPort();
    try std.testing.expect(s_funcs._h_create_queue.?(4, 0) == null);
    try std.testing.expect(s_funcs._h_create_queue.?(4, k_t_pool_msg_over_bytes) == null);
    try std.testing.expect(s_funcs._h_create_queue.?(0, k_t_pool_msg_bytes) == null);
    try std.testing.expect(s_funcs._h_create_queue.?(k_t_pool_depth_over, k_t_pool_msg_bytes) == null);

    var queues: [c.k_ra8_esp_hosted_max_queues]?*anyopaque = @splat(null);
    for (&queues) |*slot| {
        slot.* = s_funcs._h_create_queue.?(4, k_t_pool_msg_bytes);
        try std.testing.expect(slot.* != null);
    }
    try std.testing.expect(s_funcs._h_create_queue.?(4, k_t_pool_msg_bytes) == null);
    for (queues) |slot| {
        try std.testing.expectEqual(c.RET_OK, s_funcs._h_destroy_queue.?(slot));
    }
    const survivor = s_funcs._h_create_queue.?(4, k_t_pool_msg_bytes);
    try std.testing.expect(survivor != null);

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expect(s_funcs._h_create_queue.?(4, k_t_pool_msg_bytes) == null);
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_queue_msg_waiting.?(survivor));
}

test "semaphore create + one try-take leaves it empty" {
    defer internalCleanupPort();
    try internalResetPort();
    const sem = s_funcs._h_create_semaphore.?(3);
    try std.testing.expect(sem != null);
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_get_semaphore.?(sem, 0));
    try std.testing.expectEqual(c.RET_FAIL_TIMEOUT, s_funcs._h_get_semaphore.?(sem, 0));

    try std.testing.expectEqual(c.RET_OK, s_funcs._h_post_semaphore.?(sem));
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_get_semaphore.?(sem, 0));
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_post_semaphore_from_isr.?(sem));
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_get_semaphore.?(sem, k_hosted_block_max_int));
    const ts: *const c.TX_SEMAPHORE = @ptrCast(@alignCast(sem.?));
    try std.testing.expectEqual(c.TX_WAIT_FOREVER, ts.last_wait);

    try std.testing.expect(s_funcs._h_create_semaphore.?(0) == null);
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_get_semaphore.?(null, 0));
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_post_semaphore.?(null));
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_post_semaphore_from_isr.?(null));
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_destroy_semaphore.?(null));
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_destroy_semaphore.?(sem));
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_get_semaphore.?(sem, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expect(s_funcs._h_create_semaphore.?(3) == null);
}

test "semaphore table refuses beyond its fixed budget" {
    defer internalCleanupPort();
    try internalResetPort();
    var sems: [c.k_ra8_esp_hosted_max_semaphores]?*anyopaque = @splat(null);
    for (&sems) |*slot| {
        slot.* = s_funcs._h_create_semaphore.?(1);
        try std.testing.expect(slot.* != null);
    }
    try std.testing.expect(s_funcs._h_create_semaphore.?(1) == null);
    for (sems) |slot| {
        try std.testing.expectEqual(c.RET_OK, s_funcs._h_destroy_semaphore.?(slot));
    }
    try std.testing.expect(s_funcs._h_create_semaphore.?(1) != null);
}

test "mutex lock/unlock, unbalanced release, fixed table" {
    defer internalCleanupPort();
    try internalResetPort();
    const m = s_funcs._h_create_mutex.?();
    try std.testing.expect(m != null);
    const tm: *const c.TX_MUTEX = @ptrCast(@alignCast(m.?));
    try std.testing.expectEqual(@as(c.UINT, c.TX_INHERIT), tm.inherit);
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_lock_mutex.?(m, k_hosted_block_max_int));
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_unlock_mutex.?(m));
    try std.testing.expectEqual(c.RET_FAIL, s_funcs._h_unlock_mutex.?(m));

    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_lock_mutex.?(null, 0));
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_unlock_mutex.?(null));
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_destroy_mutex.?(null));
    try std.testing.expectEqual(c.RET_OK, s_funcs._h_destroy_mutex.?(m));
    try std.testing.expectEqual(c.RET_INVALID, s_funcs._h_lock_mutex.?(m, 0));

    var mutexes: [c.k_ra8_esp_hosted_max_mutexes]?*anyopaque = @splat(null);
    for (&mutexes) |*slot| {
        slot.* = s_funcs._h_create_mutex.?();
        try std.testing.expect(slot.* != null);
    }
    try std.testing.expect(s_funcs._h_create_mutex.?() == null);
    for (mutexes) |slot| {
        try std.testing.expectEqual(c.RET_OK, s_funcs._h_destroy_mutex.?(slot));
    }

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_esp_hosted_rtos_deinit());
    try std.testing.expect(s_funcs._h_create_mutex.?() == null);
}

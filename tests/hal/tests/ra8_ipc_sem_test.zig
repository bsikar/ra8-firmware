//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_ipc hardware-semaphore family.

const std = @import("std");
const c = @import("hal_part1_compat");

const k_ra8_ipc_test_sem_bad: u8 = 16;
const k_ipc_sem_test_idx_a: u8 = 5;
const k_ipc_sem_test_idx_b: u8 = 7;

var s_sem_hook_polls: u32 = 0;
var s_sem_hook_target: [*c]volatile u32 = null;
var s_sem_hook_release_at: u32 = 0;

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_isr_init();
    _ = c.ra8_ipc_attach_handler(null, null);
    _ = c.ra8_ipc_attach_nmi_handler(null, null);
}

fn hookReleaseSemAtNthPoll() callconv(.c) void {
    s_sem_hook_polls += 1;
    if (s_sem_hook_target == null) {
        return;
    }
    if (s_sem_hook_polls >= s_sem_hook_release_at) {
        s_sem_hook_target.* = 0;
    }
}

test "ipc semaphore accessor" {
    prep();
    const sem0 = c.ra8_ipc_sem(0);
    const sem15 = c.ra8_ipc_sem(@intCast(c.k_ra8_ipc_sem_count - 1));
    try std.testing.expect(sem0 != null);
    try std.testing.expect(sem15 != null);
    try std.testing.expectEqual(
        @as(usize, c.k_ra8_ipc_sem_count - 1) * @sizeOf(u32),
        @intFromPtr(sem15) - @intFromPtr(sem0),
    );
    try std.testing.expect(c.ra8_ipc_sem(@intCast(c.k_ra8_ipc_sem_count)) == null);
}

test "ipc sem try_take / release" {
    prep();
    const sem = c.ra8_ipc_sem(3);
    try std.testing.expect(sem != null);
    sem.?.* = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_sem_try_take(3));
    try std.testing.expect((sem.?.* & @as(u32, c.k_ra8_ipc_sem_mask_lock)) != 0);
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_ipc_sem_try_take(3));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_sem_release(3));
    try std.testing.expect((sem.?.* & @as(u32, c.k_ra8_ipc_sem_mask_lock)) == 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_sem_try_take(3));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_sem_release(3));

    sem.?.* = c.k_ra8_ipc_sem_mask_lock;
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_ipc_sem_try_take(3));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_sem_try_take(k_ra8_ipc_test_sem_bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_sem_release(k_ra8_ipc_test_sem_bad));
}

test "ipc sem take_timeout succeeds" {
    prep();
    const sem = c.ra8_ipc_sem(k_ipc_sem_test_idx_b);
    sem.?.* = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_sem_take_timeout(7, 16));
}

test "ipc sem take_timeout spins then acquires" {
    prep();
    const sem = c.ra8_ipc_sem(k_ipc_sem_test_idx_a);
    try std.testing.expect(sem != null);
    sem.?.* = c.k_ra8_ipc_sem_mask_lock;
    s_sem_hook_polls = 0;
    s_sem_hook_target = sem;
    s_sem_hook_release_at = 3;
    c.ra8_fake_mmio_set_poll_hook(hookReleaseSemAtNthPoll);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_sem_take_timeout(5, 8));
    c.ra8_fake_mmio_set_poll_hook(null);
    s_sem_hook_target = null;
    try std.testing.expectEqual(@as(u32, 3), s_sem_hook_polls);
    try std.testing.expect((sem.?.* & @as(u32, c.k_ra8_ipc_sem_mask_lock)) != 0);
}

test "ipc sem take_timeout fails" {
    prep();
    const sem = c.ra8_ipc_sem(8);
    sem.?.* = c.k_ra8_ipc_sem_mask_lock;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_ipc_sem_take_timeout(8, 4));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_sem_take_timeout(8, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_sem_take_timeout(k_ra8_ipc_test_sem_bad, 4));
}

test "ipc sem is_locked" {
    prep();
    const sem = c.ra8_ipc_sem(1);
    sem.?.* = 0;
    var locked: bool = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_sem_is_locked(1, &locked));
    try std.testing.expect(!locked);
    try std.testing.expectEqual(@as(u32, 0), sem.?.*);

    sem.?.* = c.k_ra8_ipc_sem_mask_lock;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_sem_is_locked(1, &locked));
    try std.testing.expect(locked);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ipc_sem_is_locked(1, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ipc_sem_is_locked(k_ra8_ipc_test_sem_bad, &locked));
}

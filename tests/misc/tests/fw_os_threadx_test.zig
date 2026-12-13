// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_fw_os_threadx.c`.

const std = @import("std");
const c = @import("c");

const k_test_rate_1khz: u32 = 1000;
const k_test_rate_100hz: u32 = 100;
const k_test_rate_10khz: u32 = 10000;
const k_test_bound_ms: u32 = 25;
const k_test_odd_bound_ms: u32 = 5;

test "fw_os threadx: a 1 kHz tick makes ms and ticks the same number" {
    try std.testing.expectEqual(k_test_bound_ms, c.fw_os_threadx_ticks_for(k_test_bound_ms, k_test_rate_1khz));
    try std.testing.expectEqual(@as(u32, 1), c.fw_os_threadx_ticks_for(1, k_test_rate_1khz));
    try std.testing.expectEqual(
        @as(u32, c.K_FW_OS_TX_NO_WAIT),
        c.fw_os_threadx_ticks_for(0, k_test_rate_1khz),
    );
    try std.testing.expectEqual(
        @as(u32, c.K_FW_OS_TX_WAIT_FOREVER),
        c.fw_os_threadx_ticks_for(std.math.maxInt(u32), k_test_rate_1khz),
    );
}

test "fw_os threadx: a sub-tick bound still costs a whole tick" {
    try std.testing.expectEqual(@as(u32, 1), c.fw_os_threadx_ticks_for(k_test_odd_bound_ms, k_test_rate_100hz));
    try std.testing.expectEqual(@as(u32, 1), c.fw_os_threadx_ticks_for(10, k_test_rate_100hz));
    try std.testing.expectEqual(@as(u32, 2), c.fw_os_threadx_ticks_for(11, k_test_rate_100hz));
    try std.testing.expectEqual(@as(u32, 3), c.fw_os_threadx_ticks_for(k_test_bound_ms, k_test_rate_100hz));
    try std.testing.expectEqual(@as(u32, 250), c.fw_os_threadx_ticks_for(k_test_bound_ms, k_test_rate_10khz));
}

test "fw_os threadx: an overflowing finite bound never becomes wait-forever" {
    const huge = c.fw_os_threadx_ticks_for(std.math.maxInt(u32) - 1, k_test_rate_10khz);
    try std.testing.expect(huge < c.K_FW_OS_TX_WAIT_FOREVER);
    try std.testing.expectEqual(@as(u32, c.K_FW_OS_TX_WAIT_FOREVER - 1), huge);
    try std.testing.expectEqual(@as(u32, c.K_FW_OS_TX_NO_WAIT), c.fw_os_threadx_ticks_for(k_test_bound_ms, 0));
}

test "fw_os threadx: ticks convert back to ms and wrap rather than saturate" {
    try std.testing.expectEqual(k_test_bound_ms, c.fw_os_threadx_ms_for(k_test_bound_ms, k_test_rate_1khz));
    try std.testing.expectEqual(@as(u32, 250), c.fw_os_threadx_ms_for(25, k_test_rate_100hz));
    try std.testing.expectEqual(@as(u32, 25), c.fw_os_threadx_ms_for(250, k_test_rate_10khz));
    try std.testing.expectEqual(@as(u32, 0), c.fw_os_threadx_ms_for(k_test_bound_ms, 0));
    try std.testing.expectEqual(@as(u32, 0), c.fw_os_threadx_ms_for(0, k_test_rate_1khz));
    try std.testing.expectEqual(
        std.math.maxInt(u32),
        c.fw_os_threadx_ms_for(std.math.maxInt(u32), k_test_rate_1khz),
    );
}

test "fw_os threadx: four bands map onto the ThreadX scale in order" {
    const idle = c.fw_os_threadx_priority_for(0);
    const low = c.fw_os_threadx_priority_for(1);
    const normal = c.fw_os_threadx_priority_for(2);
    const high = c.fw_os_threadx_priority_for(3);

    try std.testing.expect(high < normal);
    try std.testing.expect(normal < low);
    try std.testing.expect(low < idle);
    try std.testing.expect(idle < c.K_FW_OS_TX_MAX_PRIORITIES);
    try std.testing.expect(high < c.K_FW_OS_TX_MAX_PRIORITIES);
    try std.testing.expect(high > 0);
    try std.testing.expectEqual(normal, c.fw_os_threadx_priority_for(99));
}

test "fw_os threadx: no-wait and timeout are told apart by the caller's bound" {
    try std.testing.expectEqual(
        c.k_ra8_err_would_block,
        c.fw_os_threadx_err_for(@intCast(c.k_fw_os_tx_not_available), false),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_timeout,
        c.fw_os_threadx_err_for(@intCast(c.k_fw_os_tx_not_available), true),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_would_block,
        c.fw_os_threadx_err_for(@intCast(c.k_fw_os_tx_no_instance), false),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_timeout,
        c.fw_os_threadx_err_for(@intCast(c.k_fw_os_tx_no_instance), true),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_timeout,
        c.fw_os_threadx_err_for(@intCast(c.k_fw_os_tx_deleted), true),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_timeout,
        c.fw_os_threadx_err_for(@intCast(c.k_fw_os_tx_wait_aborted), true),
    );
}

test "fw_os threadx: every other status maps to what fw_os.h documents" {
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_threadx_err_for(@intCast(c.k_fw_os_tx_success), false));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_os_threadx_err_for(@intCast(c.k_fw_os_tx_success), true));
    try std.testing.expectEqual(
        c.k_ra8_err_access_denied,
        c.fw_os_threadx_err_for(@intCast(c.k_fw_os_tx_not_owned), false),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.fw_os_threadx_err_for(@intCast(c.k_fw_os_tx_delete_error), false),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.fw_os_threadx_err_for(@intCast(c.k_fw_os_tx_caller_error), false),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_os_threadx_err_for(@intCast(c.k_fw_os_tx_ptr_error), false),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_os_threadx_err_for(@intCast(c.k_fw_os_tx_priority_error), false),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_os_threadx_err_for(@intCast(c.k_fw_os_tx_size_error), false),
    );
    try std.testing.expectEqual(c.k_ra8_err_rtos_error, c.fw_os_threadx_err_for(0x21, false));
    try std.testing.expectEqual(c.k_ra8_err_rtos_error, c.fw_os_threadx_err_for(0xFF, true));
}

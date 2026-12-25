//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for `libs/hal/ra8_hal/src/ethosu.zig` (`ethosu_reserve_driver`,
//! `ethosu_invoke_v3`, `ethosu_release_driver`) with mocked `ra8_npu_*` seams.

const std = @import("std");
const ethosu = @import("ra8_ethosu");

const Job = extern struct {
    cmd_stream: ?*const anyopaque = null,
    cmd_stream_bytes: u32 = 0,
    region_count: u8 = 0,
    region_base: [8]u64 = @splat(0),
};

const k_ok: u16 = 0;
const k_err_hw: u16 = 0x0201;

var g_init_rc: u16 = k_ok;
var g_submit_rc: u16 = k_ok;
var g_run_rc: u16 = k_ok;
var g_wait_rc: u16 = k_ok;

var g_init_calls: u32 = 0;
var g_submit_calls: u32 = 0;
var g_run_calls: u32 = 0;
var g_wait_calls: u32 = 0;
var g_log_errors: u32 = 0;
var g_last_job: Job = .{};

fn resetMocks() void {
    g_init_rc = k_ok;
    g_submit_rc = k_ok;
    g_run_rc = k_ok;
    g_wait_rc = k_ok;
    g_init_calls = 0;
    g_submit_calls = 0;
    g_run_calls = 0;
    g_wait_calls = 0;
    g_log_errors = 0;
    g_last_job = .{};
}

export fn ra8_npu_init() callconv(.c) u16 {
    g_init_calls += 1;
    return g_init_rc;
}

export fn ra8_npu_submit(job: *const Job) callconv(.c) u16 {
    g_submit_calls += 1;
    g_last_job = job.*;
    return g_submit_rc;
}

export fn ra8_npu_run() callconv(.c) u16 {
    g_run_calls += 1;
    return g_run_rc;
}

export fn ra8_npu_wait() callconv(.c) u16 {
    g_wait_calls += 1;
    return g_wait_rc;
}

export fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {
    g_log_errors += 1;
}

test "ethosu_reserve_driver propagates npu_init failure before latching ready" {
    resetMocks();
    g_init_rc = k_err_hw;
    try std.testing.expect(ethosu.ethosu_reserve_driver() == null);
    try std.testing.expectEqual(@as(u32, 1), g_init_calls);
    try std.testing.expectEqual(@as(u32, 1), g_log_errors);

    // Retry succeeds and initializes NPU once; second reserve does not re-init.
    g_init_rc = k_ok;
    const drv1 = ethosu.ethosu_reserve_driver() orelse return error.TestUnexpectedResult;
    try std.testing.expect(drv1.reserved);
    try std.testing.expectEqual(@as(u32, 2), g_init_calls);

    ethosu.ethosu_release_driver(drv1);
    try std.testing.expect(!drv1.reserved);

    const drv2 = ethosu.ethosu_reserve_driver() orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(drv1, drv2);
    try std.testing.expect(drv2.reserved);
    try std.testing.expectEqual(@as(u32, 2), g_init_calls);
    ethosu.ethosu_release_driver(drv2);
}

test "ethosu_invoke_v3 submits valid jobs and handles 0..8 base regions" {
    resetMocks();
    const drv = ethosu.ethosu_reserve_driver() orelse return error.TestUnexpectedResult;
    defer ethosu.ethosu_release_driver(drv);

    const cmd = [_]u32{ 0x5E55_0002, 1, 2, 64, 0x11 };
    const bases = [_]u64{ 0x2200_0000, 0x2201_0000, 0x2202_0000 };
    const rc = ethosu.ethosu_invoke_v3(drv, &cmd, @sizeOf(@TypeOf(cmd)), &bases, null, 3, null);
    try std.testing.expectEqual(@as(i32, 0), rc);
    try std.testing.expectEqual(@as(u32, 1), g_submit_calls);
    try std.testing.expectEqual(@as(u32, 1), g_run_calls);
    try std.testing.expectEqual(@as(u32, 1), g_wait_calls);
    try std.testing.expectEqual(@as(?*const anyopaque, &cmd), g_last_job.cmd_stream);
    try std.testing.expectEqual(@as(u32, @sizeOf(@TypeOf(cmd))), g_last_job.cmd_stream_bytes);
    try std.testing.expectEqual(@as(u8, 3), g_last_job.region_count);
    try std.testing.expectEqualSlices(u64, &bases, g_last_job.region_base[0..3]);
    try std.testing.expectEqual(@as(u64, 0), g_last_job.region_base[3]);

    // Zero regions with null base_addr array is allowed.
    try std.testing.expectEqual(@as(i32, 0), ethosu.ethosu_invoke_v3(drv, &cmd, 8, null, null, 0, null));
    try std.testing.expectEqual(@as(u8, 0), g_last_job.region_count);

    // Maximum 8 base regions.
    const eight = [_]u64{ 1, 2, 3, 4, 5, 6, 7, 8 };
    try std.testing.expectEqual(@as(i32, 0), ethosu.ethosu_invoke_v3(drv, &cmd, 8, &eight, null, 8, null));
    try std.testing.expectEqual(@as(u8, 8), g_last_job.region_count);
    try std.testing.expectEqualSlices(u64, &eight, &g_last_job.region_base);
}

test "ethosu_invoke_v3 rejects invalid arguments and propagates NPU failures" {
    resetMocks();
    const drv = ethosu.ethosu_reserve_driver() orelse return error.TestUnexpectedResult;
    defer ethosu.ethosu_release_driver(drv);

    const cmd = [_]u32{ 1, 2 };
    const bases = [_]u64{0x2200_0000};

    // Argument validation rejections must not invoke ra8_npu_submit.
    try std.testing.expectEqual(@as(i32, -1), ethosu.ethosu_invoke_v3(null, &cmd, 8, &bases, null, 1, null));
    try std.testing.expectEqual(@as(i32, -1), ethosu.ethosu_invoke_v3(drv, null, 8, &bases, null, 1, null));
    try std.testing.expectEqual(@as(i32, -1), ethosu.ethosu_invoke_v3(drv, &cmd, 0, &bases, null, 1, null));
    try std.testing.expectEqual(@as(i32, -1), ethosu.ethosu_invoke_v3(drv, &cmd, -4, &bases, null, 1, null));
    try std.testing.expectEqual(@as(i32, -1), ethosu.ethosu_invoke_v3(drv, &cmd, 8, &bases, null, -1, null));
    try std.testing.expectEqual(@as(i32, -1), ethosu.ethosu_invoke_v3(drv, &cmd, 8, &bases, null, 9, null));
    try std.testing.expectEqual(@as(i32, -1), ethosu.ethosu_invoke_v3(drv, &cmd, 8, null, null, 1, null));
    try std.testing.expectEqual(@as(u32, 0), g_submit_calls);

    // Release null driver logs and does not crash.
    const logs_before = g_log_errors;
    ethosu.ethosu_release_driver(null);
    try std.testing.expectEqual(logs_before + 1, g_log_errors);

    // Hardware stage failures short-circuit remaining stages.
    resetMocks();
    g_submit_rc = k_err_hw;
    try std.testing.expectEqual(@as(i32, -1), ethosu.ethosu_invoke_v3(drv, &cmd, 8, &bases, null, 1, null));
    try std.testing.expectEqual(@as(u32, 1), g_submit_calls);
    try std.testing.expectEqual(@as(u32, 0), g_run_calls);
    try std.testing.expectEqual(@as(u32, 0), g_wait_calls);

    resetMocks();
    g_run_rc = k_err_hw;
    try std.testing.expectEqual(@as(i32, -1), ethosu.ethosu_invoke_v3(drv, &cmd, 8, &bases, null, 1, null));
    try std.testing.expectEqual(@as(u32, 1), g_submit_calls);
    try std.testing.expectEqual(@as(u32, 1), g_run_calls);
    try std.testing.expectEqual(@as(u32, 0), g_wait_calls);

    resetMocks();
    g_wait_rc = k_err_hw;
    try std.testing.expectEqual(@as(i32, -1), ethosu.ethosu_invoke_v3(drv, &cmd, 8, &bases, null, 1, null));
    try std.testing.expectEqual(@as(u32, 1), g_submit_calls);
    try std.testing.expectEqual(@as(u32, 1), g_run_calls);
    try std.testing.expectEqual(@as(u32, 1), g_wait_calls);
}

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

const ok: u16 = 0;
const err_hw: u16 = 0x0201;

var init_rc: u16 = ok;
var submit_rc: u16 = ok;
var run_rc: u16 = ok;
var wait_rc: u16 = ok;

var init_calls: u32 = 0;
var submit_calls: u32 = 0;
var run_calls: u32 = 0;
var wait_calls: u32 = 0;
var log_errors: u32 = 0;
var last_job: Job = .{};

fn resetMocks() void {
    init_rc = ok;
    submit_rc = ok;
    run_rc = ok;
    wait_rc = ok;
    init_calls = 0;
    submit_calls = 0;
    run_calls = 0;
    wait_calls = 0;
    log_errors = 0;
    last_job = .{};
}

export fn ra8_npu_init() callconv(.c) u16 {
    init_calls += 1;
    return init_rc;
}

export fn ra8_npu_submit(job: *const Job) callconv(.c) u16 {
    submit_calls += 1;
    last_job = job.*;
    return submit_rc;
}

export fn ra8_npu_run() callconv(.c) u16 {
    run_calls += 1;
    return run_rc;
}

export fn ra8_npu_wait() callconv(.c) u16 {
    wait_calls += 1;
    return wait_rc;
}

export fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {
    log_errors += 1;
}

test "ethosu_reserve_driver propagates npu_init failure before latching ready" {
    resetMocks();
    init_rc = err_hw;
    try std.testing.expect(ethosu.ethosu_reserve_driver() == null);
    try std.testing.expectEqual(@as(u32, 1), init_calls);
    try std.testing.expectEqual(@as(u32, 1), log_errors);

    // Retry succeeds and initializes NPU once; second reserve does not re-init.
    init_rc = ok;
    const drv1 = ethosu.ethosu_reserve_driver() orelse return error.TestUnexpectedResult;
    try std.testing.expect(drv1.reserved);
    try std.testing.expectEqual(@as(u32, 2), init_calls);

    ethosu.ethosu_release_driver(drv1);
    try std.testing.expect(!drv1.reserved);

    const drv2 = ethosu.ethosu_reserve_driver() orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(drv1, drv2);
    try std.testing.expect(drv2.reserved);
    try std.testing.expectEqual(@as(u32, 2), init_calls);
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
    try std.testing.expectEqual(@as(u32, 1), submit_calls);
    try std.testing.expectEqual(@as(u32, 1), run_calls);
    try std.testing.expectEqual(@as(u32, 1), wait_calls);
    try std.testing.expectEqual(@as(?*const anyopaque, &cmd), last_job.cmd_stream);
    try std.testing.expectEqual(@as(u32, @sizeOf(@TypeOf(cmd))), last_job.cmd_stream_bytes);
    try std.testing.expectEqual(@as(u8, 3), last_job.region_count);
    try std.testing.expectEqualSlices(u64, &bases, last_job.region_base[0..3]);
    try std.testing.expectEqual(@as(u64, 0), last_job.region_base[3]);

    // Zero regions with null base_addr array is allowed.
    try std.testing.expectEqual(@as(i32, 0), ethosu.ethosu_invoke_v3(drv, &cmd, 8, null, null, 0, null));
    try std.testing.expectEqual(@as(u8, 0), last_job.region_count);

    // Maximum 8 base regions.
    const eight = [_]u64{ 1, 2, 3, 4, 5, 6, 7, 8 };
    try std.testing.expectEqual(@as(i32, 0), ethosu.ethosu_invoke_v3(drv, &cmd, 8, &eight, null, 8, null));
    try std.testing.expectEqual(@as(u8, 8), last_job.region_count);
    try std.testing.expectEqualSlices(u64, &eight, &last_job.region_base);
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
    try std.testing.expectEqual(@as(u32, 0), submit_calls);

    // Release null driver logs and does not crash.
    const logs_before = log_errors;
    ethosu.ethosu_release_driver(null);
    try std.testing.expectEqual(logs_before + 1, log_errors);

    // Hardware stage failures short-circuit remaining stages.
    resetMocks();
    submit_rc = err_hw;
    try std.testing.expectEqual(@as(i32, -1), ethosu.ethosu_invoke_v3(drv, &cmd, 8, &bases, null, 1, null));
    try std.testing.expectEqual(@as(u32, 1), submit_calls);
    try std.testing.expectEqual(@as(u32, 0), run_calls);
    try std.testing.expectEqual(@as(u32, 0), wait_calls);

    resetMocks();
    run_rc = err_hw;
    try std.testing.expectEqual(@as(i32, -1), ethosu.ethosu_invoke_v3(drv, &cmd, 8, &bases, null, 1, null));
    try std.testing.expectEqual(@as(u32, 1), submit_calls);
    try std.testing.expectEqual(@as(u32, 1), run_calls);
    try std.testing.expectEqual(@as(u32, 0), wait_calls);

    resetMocks();
    wait_rc = err_hw;
    try std.testing.expectEqual(@as(i32, -1), ethosu.ethosu_invoke_v3(drv, &cmd, 8, &bases, null, 1, null));
    try std.testing.expectEqual(@as(u32, 1), submit_calls);
    try std.testing.expectEqual(@as(u32, 1), run_calls);
    try std.testing.expectEqual(@as(u32, 1), wait_calls);
}

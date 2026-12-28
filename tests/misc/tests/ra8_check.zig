// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_check`.

const std = @import("std");
const fw_core = @import("fw_core");

const guard_fixture_success: i32 = 41;
const guard_fixture_failure: i32 = -73;
const guard_log_capture_cap: usize = 128;

var failure_value_calls: i32 = 0;
var pointer_value_calls: i32 = 0;
var log_capture: [guard_log_capture_cap]u8 = @splat(0);
var log_capture_len: u32 = 0;
var log_line_count: u32 = 0;
var log_overflowed: bool = false;

fn failureStatus() i32 {
    failure_value_calls += 1;
    return guard_fixture_failure;
}

fn pointerValue(input: ?*const anyopaque) ?*const anyopaque {
    pointer_value_calls += 1;
    return input;
}

fn logByteSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    if (byte == '\n') {
        log_line_count += 1;
    }
    if (log_capture_len >= (guard_log_capture_cap - 1)) {
        log_overflowed = true;
        return;
    }
    log_capture[log_capture_len] = byte;
    log_capture_len += 1;
    log_capture[log_capture_len] = 0;
}

fn resetLogCapture() void {
    log_capture[0] = 0;
    log_capture_len = 0;
    log_line_count = 0;
    log_overflowed = false;
}

fn foreignCallback(input: ?*const anyopaque) i32 {
    if (pointerValue(input) == null) {
        fw_core.log.emitError("CHECK_TEST", "input must not be nullptr");
        return failureStatus();
    }
    return guard_fixture_success;
}

fn foreignCallbackCollision(ra8_checked_ptr: ?*const anyopaque) i32 {
    if (ra8_checked_ptr == null) {
        fw_core.log.emitError("CHECK_TEST", "collision input must not be nullptr");
        return failureStatus();
    }
    return guard_fixture_success;
}

test "log capture remains bounded after overflow" {
    resetLogCapture();

    for (0..guard_log_capture_cap) |_| {
        logByteSink(null, 'x');
    }
    logByteSink(null, '\n');

    try std.testing.expect(log_overflowed);
    try std.testing.expectEqual(@as(u32, guard_log_capture_cap - 1), log_capture_len);
    try std.testing.expectEqual(@as(u8, 0), log_capture[guard_log_capture_cap - 1]);
    try std.testing.expectEqual(@as(u32, 1), log_line_count);
}

test "parameterized null guard preserves foreign status ABI" {
    var valid: u8 = 0;
    fw_core.log.setByteSink(logByteSink, null);
    defer fw_core.log.setByteSink(null, null);

    failure_value_calls = 0;
    pointer_value_calls = 0;
    resetLogCapture();

    try std.testing.expectEqual(guard_fixture_success, foreignCallback(&valid));
    try std.testing.expectEqual(@as(i32, 1), pointer_value_calls);
    try std.testing.expectEqual(@as(i32, 0), failure_value_calls);
    try std.testing.expectEqual(@as(u32, 0), log_capture_len);
    try std.testing.expectEqual(@as(u32, 0), log_line_count);

    pointer_value_calls = 0;
    try std.testing.expectEqual(guard_fixture_failure, foreignCallback(null));
    try std.testing.expectEqual(@as(i32, 1), pointer_value_calls);
    try std.testing.expectEqual(@as(i32, 1), failure_value_calls);
    try std.testing.expect(!log_overflowed);
    try std.testing.expectEqual(@as(u32, 1), log_line_count);
    try std.testing.expectEqualStrings(
        "[CHECK_TEST] ERROR: input must not be nullptr\r\n",
        log_capture[0..log_capture_len],
    );

    failure_value_calls = 0;
    resetLogCapture();
    try std.testing.expectEqual(guard_fixture_success, foreignCallbackCollision(&valid));
    try std.testing.expectEqual(@as(i32, 0), failure_value_calls);
    try std.testing.expectEqual(@as(u32, 0), log_capture_len);
    try std.testing.expectEqual(@as(u32, 0), log_line_count);
}

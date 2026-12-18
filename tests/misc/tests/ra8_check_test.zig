// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_check.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");

const k_guard_fixture_success: i32 = 41;
const k_guard_fixture_failure: i32 = -73;
const k_guard_log_capture_cap: usize = 128;

var s_failure_value_calls: i32 = 0;
var s_pointer_value_calls: i32 = 0;
var s_log_capture: [k_guard_log_capture_cap]u8 = @splat(0);
var s_log_capture_len: u32 = 0;
var s_log_line_count: u32 = 0;
var s_log_overflowed: u8 = 0;

fn internalFailureStatus() i32 {
    s_failure_value_calls += 1;
    return k_guard_fixture_failure;
}

fn internalPointerValue(input: ?*const anyopaque) ?*const anyopaque {
    s_pointer_value_calls += 1;
    return input;
}

fn internalLogByteSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    if (byte == '\n') {
        s_log_line_count += 1;
    }
    if (s_log_capture_len >= (k_guard_log_capture_cap - 1)) {
        s_log_overflowed = 1;
        return;
    }
    s_log_capture[s_log_capture_len] = byte;
    s_log_capture_len += 1;
    s_log_capture[s_log_capture_len] = 0;
}

fn internalResetLogCapture() void {
    s_log_capture[0] = 0;
    s_log_capture_len = 0;
    s_log_line_count = 0;
    s_log_overflowed = 0;
}

fn internalForeignCallback(input: ?*const anyopaque) i32 {
    if (internalPointerValue(input) == null) {
        c.ra8_log_emit_error("CHECK_TEST", "input must not be nullptr");
        return internalFailureStatus();
    }
    return k_guard_fixture_success;
}

fn internalForeignCallbackCollision(ra8_checked_ptr: ?*const anyopaque) i32 {
    if (ra8_checked_ptr == null) {
        c.ra8_log_emit_error("CHECK_TEST", "collision input must not be nullptr");
        return internalFailureStatus();
    }
    return k_guard_fixture_success;
}

test "log capture remains bounded after overflow" {
    internalResetLogCapture();

    for (0..k_guard_log_capture_cap) |_| {
        internalLogByteSink(null, 'x');
    }
    internalLogByteSink(null, '\n');

    try std.testing.expectEqual(@as(u8, 1), s_log_overflowed);
    try std.testing.expectEqual(@as(u32, k_guard_log_capture_cap - 1), s_log_capture_len);
    try std.testing.expectEqual(@as(u8, 0), s_log_capture[k_guard_log_capture_cap - 1]);
    try std.testing.expectEqual(@as(u32, 1), s_log_line_count);
}

test "parameterized null guard preserves foreign status ABI" {
    var valid: u8 = 0;
    c.ra8_log_set_byte_sink(internalLogByteSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    s_failure_value_calls = 0;
    s_pointer_value_calls = 0;
    internalResetLogCapture();

    try std.testing.expectEqual(k_guard_fixture_success, internalForeignCallback(&valid));
    try std.testing.expectEqual(@as(i32, 1), s_pointer_value_calls);
    try std.testing.expectEqual(@as(i32, 0), s_failure_value_calls);
    try std.testing.expectEqual(@as(u32, 0), s_log_capture_len);
    try std.testing.expectEqual(@as(u32, 0), s_log_line_count);

    s_pointer_value_calls = 0;
    try std.testing.expectEqual(k_guard_fixture_failure, internalForeignCallback(null));
    try std.testing.expectEqual(@as(i32, 1), s_pointer_value_calls);
    try std.testing.expectEqual(@as(i32, 1), s_failure_value_calls);
    try std.testing.expectEqual(@as(u8, 0), s_log_overflowed);
    try std.testing.expectEqual(@as(u32, 1), s_log_line_count);
    try std.testing.expectEqualStrings(
        "[CHECK_TEST] ERROR: input must not be nullptr\r\n",
        s_log_capture[0..s_log_capture_len],
    );

    s_failure_value_calls = 0;
    internalResetLogCapture();
    try std.testing.expectEqual(k_guard_fixture_success, internalForeignCallbackCollision(&valid));
    try std.testing.expectEqual(@as(i32, 0), s_failure_value_calls);
    try std.testing.expectEqual(@as(u32, 0), s_log_capture_len);
    try std.testing.expectEqual(@as(u32, 0), s_log_line_count);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exact failure-output contracts for the minimal Unity compatibility layer.
//! Ported from `tests/core/src/test_ra8_unity_output.c`.

const std = @import("std");
const c = @import("core_if_test_compat");

const k_unity_output_source_cap: usize = c.k_unity_minimal_detail_cap + 2;

fn readPipeToEof(descriptor: c_int, buf: []u8) !usize {
    var length: usize = 0;
    while (length < buf.len) {
        const got = c.read(descriptor, &buf[length], buf.len - length);
        if (got > 0) {
            length += @intCast(got);
        } else if (got == 0) {
            return length;
        } else if (c.__errno_location().* != c.EINTR) {
            return error.PipeReadFailed;
        }
    }
    return error.PipeBufferFull;
}

test "compatibility failure macro exact diagnostic and exit status" {
    const expected = "[FAIL] unity_output_fixture.c:700 boom\n";
    var descriptors: [2]c_int = undefined;
    try std.testing.expectEqual(@as(c_int, 0), c.pipe(&descriptors));

    const child = c.fork();
    if (child == 0) {
        _ = c.close(descriptors[0]);
        if (c.dup2(descriptors[1], c.STDERR_FILENO) < 0) {
            c._exit(2);
        }
        _ = c.close(descriptors[1]);

        var local_detail: [c.k_unity_minimal_detail_cap]u8 = @splat(0);
        const local_length = c.snprintf(&local_detail, local_detail.len, "%s", "boom");
        if (local_length < 0) {
            c.internal_test_fail("unity_output_fixture.c", 700, "failure detail formatting failed");
        }
        c.internal_test_mark_truncated(&local_detail, local_length);
        c.internal_test_fail("unity_output_fixture.c", 700, &local_detail);
        c._exit(3);
    }

    _ = c.close(descriptors[1]);
    try std.testing.expect(child >= 0);

    var observed: [expected.len + 1]u8 = @splat(0);
    const read_len = try readPipeToEof(descriptors[0], &observed);
    _ = c.close(descriptors[0]);

    var status: c_int = 0;
    try std.testing.expectEqual(child, c.waitpid(child, &status, 0));
    try std.testing.expect(c.WIFEXITED(status));
    try std.testing.expectEqual(@as(c_int, 1), c.WEXITSTATUS(status));
    try std.testing.expectEqual(expected.len, read_len);
    try std.testing.expectEqualStrings(expected, observed[0..read_len]);
}

test "truncation boundaries at last-fitting, capacity, and capacity-plus-one" {
    const marker: [:0]const u8 = "...[truncated]";
    var source: [k_unity_output_source_cap]u8 = @splat('a');
    source[source.len - 1] = 0;

    var observed: [c.k_unity_minimal_detail_cap]u8 = @splat(0);
    var expected: [c.k_unity_minimal_detail_cap]u8 = @splat('a');
    expected[expected.len - 1] = 0;

    @memcpy(&observed, source[0..observed.len]);
    observed[observed.len - 1] = 0;
    var required: c_int = @as(c_int, @intCast(c.k_unity_minimal_detail_cap)) - 1;
    c.internal_test_mark_truncated(&observed, required);
    try std.testing.expectEqual(@as(c_int, @intCast(c.k_unity_minimal_detail_cap)) - 1, required);
    try std.testing.expectEqualSlices(u8, &expected, &observed);

    observed[observed.len - 1] = 0;
    required = @intCast(c.k_unity_minimal_detail_cap);
    c.internal_test_mark_truncated(&observed, required);
    const marker_offset = expected.len - (marker.len + 1);
    @memcpy(expected[marker_offset..], marker[0 .. marker.len + 1]);
    try std.testing.expectEqual(@as(c_int, @intCast(c.k_unity_minimal_detail_cap)), required);
    try std.testing.expectEqualSlices(u8, &expected, &observed);

    @memcpy(&observed, source[0..observed.len]);
    observed[observed.len - 1] = 0;
    required = @as(c_int, @intCast(c.k_unity_minimal_detail_cap)) + 1;
    c.internal_test_mark_truncated(&observed, required);
    try std.testing.expectEqual(@as(c_int, @intCast(c.k_unity_minimal_detail_cap)) + 1, required);
    try std.testing.expectEqualSlices(u8, &expected, &observed);
}

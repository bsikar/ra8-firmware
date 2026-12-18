//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Focused contract tests for the bounded host-test output sink.
//! Ported from `tests/core/src/test_ra8_test_output.c`.

const std = @import("std");
const c = @import("core_if_test_compat");

const k_test_output_capacity: usize = 256;
const k_test_output_short_chunk: usize = 2;
const k_test_output_short_calls: usize = 3;
const k_test_output_hex_value: u64 = 0x123ABCD;
const k_test_output_hex_width: u8 = 8;
const k_test_output_fixed_value: u64 = 1234;

const TestRamSink = struct {
    bytes: [k_test_output_capacity]u8 = @splat(0),
    length: usize = 0,
    max_chunk: usize = 0,
    calls: usize = 0,
    fail_call: usize = 0,
    zero_progress: bool = false,
};

fn ramWrite(context: ?*anyopaque, bytes: [*c]const u8, length: usize) callconv(.c) c.ra8_test_output_result_t {
    const ram: *TestRamSink = @ptrCast(@alignCast(context.?));
    ram.calls += 1;
    if (ram.fail_call != 0 and ram.calls == ram.fail_call) {
        return .{ .status = c.k_ra8_test_output_error, .accepted = 0, .os_error = c.EIO };
    }
    if (ram.zero_progress) {
        return .{ .status = c.k_ra8_test_output_ok, .accepted = 0, .os_error = 0 };
    }
    var accepted = length;
    if (ram.max_chunk != 0 and accepted > ram.max_chunk) {
        accepted = ram.max_chunk;
    }
    const available = ram.bytes.len - ram.length;
    if (accepted > available) {
        accepted = available;
    }
    if (accepted == 0) {
        return .{ .status = c.k_ra8_test_output_short, .accepted = 0, .os_error = 0 };
    }
    @memcpy(ram.bytes[ram.length .. ram.length + accepted], bytes[0..accepted]);
    ram.length += accepted;
    return .{ .status = c.k_ra8_test_output_ok, .accepted = accepted, .os_error = 0 };
}

test "injected positive-short retries, zero-progress, and error latches" {
    const payload = "abcdef";
    var ram = TestRamSink{ .max_chunk = k_test_output_short_chunk };
    var output: c.ra8_test_output_t = std.mem.zeroes(c.ra8_test_output_t);

    try std.testing.expect(c.internal_test_output_init(&output, ramWrite, &ram));
    try std.testing.expectEqual(
        c.k_ra8_test_output_ok,
        c.internal_test_output_write_all(&output, payload.ptr, payload.len),
    );
    try std.testing.expectEqual(k_test_output_short_calls, ram.calls);
    try std.testing.expectEqual(payload.len, ram.length);
    try std.testing.expectEqualStrings(payload, ram.bytes[0..payload.len]);

    ram = .{ .zero_progress = true };
    try std.testing.expect(c.internal_test_output_init(&output, ramWrite, &ram));
    try std.testing.expectEqual(
        c.k_ra8_test_output_short,
        c.internal_test_output_text(&output, "x"),
    );

    ram = .{ .fail_call = 1 };
    try std.testing.expect(c.internal_test_output_init(&output, ramWrite, &ram));
    try std.testing.expectEqual(
        c.k_ra8_test_output_error,
        c.internal_test_output_text(&output, "x"),
    );
    try std.testing.expectEqual(@as(c_int, c.EIO), output.os_error);
}

test "signed, unsigned, padded-hex, and fixed-two formatting" {
    const expected = "0|-9223372036854775808|0123ABCD|12.34";
    var ram = TestRamSink{};
    var output: c.ra8_test_output_t = std.mem.zeroes(c.ra8_test_output_t);

    try std.testing.expect(c.internal_test_output_init(&output, ramWrite, &ram));
    _ = c.internal_test_output_u64(&output, 0);
    _ = c.internal_test_output_text(&output, "|");
    _ = c.internal_test_output_i64(&output, std.math.minInt(i64));
    _ = c.internal_test_output_text(&output, "|");
    _ = c.internal_test_output_hex64(&output, k_test_output_hex_value, k_test_output_hex_width, true);
    _ = c.internal_test_output_text(&output, "|");
    _ = c.internal_test_output_fixed2(&output, k_test_output_fixed_value);

    try std.testing.expectEqual(c.k_ra8_test_output_ok, output.status);
    try std.testing.expectEqual(expected.len, ram.length);
    try std.testing.expectEqualStrings(expected, ram.bytes[0..expected.len]);
}

test "exact raw-pipe output and observable EPIPE propagation" {
    const payload = "pipe";
    var descriptors: [2]c_int = undefined;
    try std.testing.expectEqual(@as(c_int, 0), c.pipe(&descriptors));

    var output: c.ra8_test_output_t = std.mem.zeroes(c.ra8_test_output_t);
    var state: c.ra8_test_output_fd_t = std.mem.zeroes(c.ra8_test_output_fd_t);
    try std.testing.expect(c.internal_test_output_fd_init(&output, &state, descriptors[1]));
    try std.testing.expectEqual(
        c.k_ra8_test_output_ok,
        c.internal_test_output_write_all(&output, payload.ptr, payload.len),
    );

    var observed: [payload.len + 1]u8 = @splat(0);
    const read_bytes = c.read(descriptors[0], &observed, payload.len);
    try std.testing.expectEqual(@as(isize, @intCast(payload.len)), read_bytes);
    try std.testing.expectEqualStrings(payload, observed[0..payload.len]);
    _ = c.close(descriptors[0]);
    _ = c.close(descriptors[1]);

    try std.testing.expectEqual(@as(c_int, 0), c.pipe(&descriptors));
    const previous = c.signal(c.SIGPIPE, c.SIG_IGN);
    defer _ = c.signal(c.SIGPIPE, previous);
    _ = c.close(descriptors[0]);

    output = std.mem.zeroes(c.ra8_test_output_t);
    state = std.mem.zeroes(c.ra8_test_output_fd_t);
    try std.testing.expect(c.internal_test_output_fd_init(&output, &state, descriptors[1]));
    try std.testing.expectEqual(
        c.k_ra8_test_output_error,
        c.internal_test_output_text(&output, "broken"),
    );
    try std.testing.expectEqual(@as(c_int, c.EPIPE), output.os_error);
    _ = c.close(descriptors[1]);
}

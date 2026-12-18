// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/core/src/test_ra8_io_stream_posix.c`.

const std = @import("std");
const c = @import("core_if_test_compat");

const k_test_sequence_cap: usize = 20;
const k_test_eintr_count: u32 = 17;
const k_test_fake_fd: c_int = 37;
const k_test_byte_count: usize = 3;

const WriteStep = struct {
    result: i64 = 0,
    error_number: c_int = 0,
};

const WriteModel = struct {
    steps: [k_test_sequence_cap]WriteStep = @splat(.{}),
    count: u32 = 0,
    cursor: u32 = 0,
    last_length: u32 = 0,
    last_fd: c_int = 0,
};

const ErrnoVector = struct {
    error_number: c_int,
    expected: c.ra8_err_t,
};

const s_errno_vectors = [_]ErrnoVector{
    .{ .error_number = c.EAGAIN, .expected = c.k_ra8_err_would_block },
    .{ .error_number = c.EBADF, .expected = c.k_ra8_err_invalid_state },
    .{ .error_number = c.ENOSPC, .expected = c.k_ra8_err_no_mem },
    .{ .error_number = c.EDQUOT, .expected = c.k_ra8_err_no_mem },
    .{ .error_number = c.EACCES, .expected = c.k_ra8_err_access_denied },
    .{ .error_number = c.EPERM, .expected = c.k_ra8_err_access_denied },
    .{ .error_number = c.EFBIG, .expected = c.k_ra8_err_invalid_size },
    .{ .error_number = c.EOVERFLOW, .expected = c.k_ra8_err_invalid_size },
    .{ .error_number = c.EINVAL, .expected = c.k_ra8_err_invalid_arg },
    .{ .error_number = c.EPIPE, .expected = c.k_ra8_err_comm_error },
    .{ .error_number = c.EIO, .expected = c.k_ra8_err_comm_error },
    .{ .error_number = 0, .expected = c.k_ra8_err_protocol_error },
    .{ .error_number = c.ENOENT, .expected = c.k_ra8_fail },
};

fn internalModelWrite(
    context: ?*anyopaque,
    fd: c_int,
    bytes: [*c]const u8,
    length: u32,
    out_errno: [*c]c_int,
) callconv(.c) i64 {
    const model: *WriteModel = @ptrCast(@alignCast(context.?));
    _ = bytes;
    std.debug.assert(model.cursor < model.count);
    const step = model.steps[model.cursor];
    model.cursor += 1;
    model.last_fd = fd;
    model.last_length = length;
    out_errno.* = step.error_number;
    return step.result;
}

fn internalSetError(model: *WriteModel, error_number: c_int) void {
    model.* = .{};
    model.steps[0].result = -1;
    model.steps[0].error_number = error_number;
    model.count = 1;
}

test "POSIX stream native pipe" {
    var descriptors = [_]c_int{ -1, -1 };
    try std.testing.expectEqual(@as(c_int, 0), c.pipe(&descriptors));
    var stream: c.ra8_io_stream_t = .{};
    var state: c.ra8_io_stream_posix_state_t = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_posix_init(&stream, &state, descriptors[1]),
    );
    const payload = [_]u8{ 'a', 'b', 'c' };
    var written: u32 = 0;
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_write(&stream, &payload, payload.len, &written),
    );
    try std.testing.expectEqual(@as(u32, payload.len), written);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_flush(&stream));
    var captured: [k_test_byte_count]u8 = @splat(0);
    try std.testing.expectEqual(
        @as(isize, @intCast(captured.len)),
        c.read(descriptors[0], &captured, captured.len),
    );
    try std.testing.expectEqualSlices(u8, &payload, &captured);
    try std.testing.expectEqual(@as(c_int, 0), c.close(descriptors[0]));
    try std.testing.expectEqual(@as(c_int, 0), c.close(descriptors[1]));
}

test "POSIX stream two bindings" {
    var first = [_]c_int{ -1, -1 };
    var second = [_]c_int{ -1, -1 };
    try std.testing.expectEqual(@as(c_int, 0), c.pipe(&first));
    try std.testing.expectEqual(@as(c_int, 0), c.pipe(&second));
    var streams: [2]c.ra8_io_stream_t = .{ .{}, .{} };
    var states: [2]c.ra8_io_stream_posix_state_t = .{ .{}, .{} };
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_posix_init(&streams[0], &states[0], first[1]),
    );
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_posix_init(&streams[1], &states[1], second[1]),
    );
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_putc(&streams[0], 'a'));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_putc(&streams[1], 'b'));
    var bytes: [2]u8 = @splat(0);
    try std.testing.expectEqual(@as(isize, 1), c.read(first[0], &bytes[0], 1));
    try std.testing.expectEqual(@as(isize, 1), c.read(second[0], &bytes[1], 1));
    try std.testing.expectEqual(@as(u8, 'a'), bytes[0]);
    try std.testing.expectEqual(@as(u8, 'b'), bytes[1]);
    try std.testing.expectEqual(@as(c_int, 0), c.close(first[0]));
    try std.testing.expectEqual(@as(c_int, 0), c.close(first[1]));
    try std.testing.expectEqual(@as(c_int, 0), c.close(second[0]));
    try std.testing.expectEqual(@as(c_int, 0), c.close(second[1]));
}

test "POSIX stream init" {
    var stream: c.ra8_io_stream_t = .{};
    var state: c.ra8_io_stream_posix_state_t = .{ .fd = -2 };
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.ra8_io_stream_posix_init(null, &state, 1),
    );
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.ra8_io_stream_posix_init(&stream, null, 1),
    );
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_invalid_arg),
        c.ra8_io_stream_posix_init(&stream, &state, -1),
    );
    try std.testing.expect(stream.iface == null);
    try std.testing.expectEqual(@as(c_int, -2), state.fd);
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_posix_init(&stream, &state, 1),
    );
    try std.testing.expect(stream.iface != null);
    try std.testing.expectEqual(@as(c_int, 1), state.fd);
}

test "POSIX stream progress" {
    const bytes = [_]u8{ 1, 2, 3 };
    var model: WriteModel = .{ .count = 3 };
    model.steps[0] = .{ .result = -1, .error_number = c.EINTR };
    model.steps[1] = .{ .result = 1, .error_number = 0 };
    model.steps[2] = .{ .result = 2, .error_number = 0 };

    var written: u32 = 99;
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.priv_ra8_io_stream_posix_write_loop(
            k_test_fake_fd,
            &bytes,
            bytes.len,
            &written,
            internalModelWrite,
            &model,
        ),
    );
    try std.testing.expectEqual(@as(u32, bytes.len), written);
    try std.testing.expectEqual(@as(u32, 3), model.cursor);
    try std.testing.expectEqual(k_test_fake_fd, model.last_fd);
    try std.testing.expectEqual(@as(u32, 2), model.last_length);

    model = .{ .count = 2 };
    model.steps[0] = .{ .result = 1, .error_number = 0 };
    model.steps[1] = .{ .result = -1, .error_number = c.EPIPE };
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_comm_error),
        c.priv_ra8_io_stream_posix_write_loop(
            k_test_fake_fd,
            &bytes,
            bytes.len,
            &written,
            internalModelWrite,
            &model,
        ),
    );
    try std.testing.expectEqual(@as(u32, 1), written);
}

fn internalTestWriteArguments(bytes: []const u8) !void {
    const length: u32 = @intCast(bytes.len);
    var null_model: WriteModel = .{};
    var written: u32 = 99;
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.priv_ra8_io_stream_posix_write_loop(1, null, length, &written, internalModelWrite, &null_model),
    );
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.priv_ra8_io_stream_posix_write_loop(1, bytes.ptr, length, null, internalModelWrite, &null_model),
    );
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.priv_ra8_io_stream_posix_write_loop(1, bytes.ptr, length, &written, null, &null_model),
    );
    try std.testing.expectEqual(@as(u32, 99), written);
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.priv_ra8_io_stream_posix_write_loop(1, bytes.ptr, 0, &written, internalModelWrite, &null_model),
    );
    try std.testing.expectEqual(@as(u32, 0), written);
    try std.testing.expectEqual(@as(u32, 0), null_model.cursor);
}

fn internalTestWriteImpossible(bytes: []const u8) !void {
    const length: u32 = @intCast(bytes.len);
    var written: u32 = 99;
    var model: WriteModel = .{ .count = 1 };
    model.steps[0] = .{ .result = 0, .error_number = 0 };
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_protocol_error),
        c.priv_ra8_io_stream_posix_write_loop(1, bytes.ptr, length, &written, internalModelWrite, &model),
    );
    try std.testing.expectEqual(@as(u32, 0), written);

    model = .{ .count = 1 };
    model.steps[0] = .{ .result = 4, .error_number = 0 };
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_protocol_error),
        c.priv_ra8_io_stream_posix_write_loop(1, bytes.ptr, length, &written, internalModelWrite, &model),
    );
    try std.testing.expectEqual(@as(u32, 0), written);
}

fn internalTestWriteRetryLimit(bytes: []const u8) !void {
    const length: u32 = @intCast(bytes.len);
    var model: WriteModel = .{ .count = k_test_eintr_count };
    for (0..k_test_eintr_count) |index| {
        model.steps[index] = .{ .result = -1, .error_number = c.EINTR };
    }
    var written: u32 = 99;
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_retry_limit),
        c.priv_ra8_io_stream_posix_write_loop(1, bytes.ptr, length, &written, internalModelWrite, &model),
    );
    try std.testing.expectEqual(@as(u32, 0), written);
    try std.testing.expectEqual(k_test_eintr_count, model.cursor);
}

test "POSIX stream protocol" {
    const bytes = [_]u8{ 1, 2, 3 };
    try internalTestWriteArguments(&bytes);
    try internalTestWriteImpossible(&bytes);
    try internalTestWriteRetryLimit(&bytes);
}

test "POSIX stream errno" {
    const byte: u8 = 1;
    for (s_errno_vectors) |vec| {
        var model: WriteModel = .{};
        internalSetError(&model, vec.error_number);
        var written: u32 = 99;
        try std.testing.expectEqual(
            vec.expected,
            c.priv_ra8_io_stream_posix_write_loop(1, &byte, 1, &written, internalModelWrite, &model),
        );
        try std.testing.expectEqual(@as(u32, 0), written);
    }

    if (comptime @hasDecl(c, "EWOULDBLOCK")) {
        if (c.EWOULDBLOCK != c.EAGAIN) {
            var model: WriteModel = .{};
            internalSetError(&model, c.EWOULDBLOCK);
            var written: u32 = 99;
            try std.testing.expectEqual(
                @as(c.ra8_err_t, c.k_ra8_err_would_block),
                c.priv_ra8_io_stream_posix_write_loop(1, &byte, 1, &written, internalModelWrite, &model),
            );
            try std.testing.expectEqual(@as(u32, 0), written);
        }
    }
}

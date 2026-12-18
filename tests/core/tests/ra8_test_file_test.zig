//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fault and real-POSIX tests for bounded host fixture I/O.
//! Ported from `tests/core/src/test_ra8_test_file.c`.

const std = @import("std");
const c = @import("core_if_test_compat");

const k_mock_read_fd: c_int = 40;
const k_mock_parent_fd: c_int = 41;
const k_mock_temp_fd: c_int = 42;
const k_mock_data_cap: usize = 32;

const MockOp = enum(usize) {
    open_path = 0,
    open_at,
    stat_fd,
    stat_at,
    read_at,
    write_at,
    sync_fd,
    rename_at,
    unlink_at,
    close_fd,
    op_count,
};
const k_mock_op_count: usize = @backingInt(MockOp.op_count);

const MockFile = struct {
    calls: [k_mock_op_count]usize = @splat(0),
    eintr_remaining: [k_mock_op_count]usize = @splat(0),
    fail_call: [k_mock_op_count]usize = @splat(0),
    fail_error: [k_mock_op_count]c_int = @splat(0),
    before: c.struct_stat = std.mem.zeroes(c.struct_stat),
    after: c.struct_stat = std.mem.zeroes(c.struct_stat),
    source: [k_mock_data_cap]u8 = @splat(0),
    source_length: usize = 0,
    written: [k_mock_data_cap]u8 = @splat(0),
    written_length: usize = 0,
    read_chunk: usize = 0,
    write_chunk: usize = 0,
    collisions: usize = 0,
    read_stat_calls: usize = 0,
    open_path_flags: c_int = 0,
    open_at_flags: c_int = 0,
    open_at_mode: c.mode_t = 0,
    destination_mode: c.mode_t = 0,
    destination_exists: bool = false,
    read_zero: bool = false,
    write_zero: bool = false,
    extra_byte: bool = false,
    final_size_wrong: bool = false,
    renamed: bool = false,
    unlinked: bool = false,
    generation: c_uint = 0,
};

fn setStatTimes(status: *c.struct_stat, nanoseconds: c_long) void {
    if (@hasField(c.struct_stat, "st_mtimespec")) {
        status.st_mtimespec = .{ .tv_sec = 100, .tv_nsec = nanoseconds };
        status.st_ctimespec = .{ .tv_sec = 101, .tv_nsec = nanoseconds };
    } else {
        status.st_mtim = .{ .tv_sec = 100, .tv_nsec = nanoseconds };
        status.st_ctim = .{ .tv_sec = 101, .tv_nsec = nanoseconds };
    }
}

fn mockInit(mock: *MockFile) void {
    mock.* = .{};
    @memcpy(mock.source[0..7], "fixture");
    mock.source_length = 7;
    mock.before.st_dev = 1;
    mock.before.st_ino = 2;
    mock.before.st_mode = c.S_IFREG | @as(c.mode_t, 0o600);
    mock.before.st_size = @intCast(mock.source_length);
    mock.after = mock.before;
    mock.destination_exists = true;
    mock.destination_mode = c.S_IFREG | @as(c.mode_t, 0o600);
    mock.generation = 1;
    setStatTimes(&mock.before, 10);
    setStatTimes(&mock.after, 10);
}

fn mockGate(mock: *MockFile, op: MockOp) bool {
    const idx = @backingInt(op);
    mock.calls[idx] += 1;
    if (mock.eintr_remaining[idx] > 0) {
        mock.eintr_remaining[idx] -= 1;
        c.__errno_location().* = c.EINTR;
        return false;
    }
    if (mock.fail_call[idx] != 0 and mock.calls[idx] == mock.fail_call[idx]) {
        c.__errno_location().* = mock.fail_error[idx];
        return false;
    }
    return true;
}

fn mockOpenPath(context: ?*anyopaque, path: [*c]const u8, flags: c_int, mode: c.mode_t) callconv(.c) c_int {
    _ = path;
    _ = mode;
    const mock: *MockFile = @ptrCast(@alignCast(context.?));
    mock.open_path_flags = flags;
    if (!mockGate(mock, .open_path)) return -1;
    return if ((flags & c.O_DIRECTORY) != 0) k_mock_parent_fd else k_mock_read_fd;
}

fn mockOpenAt(
    context: ?*anyopaque,
    dir_fd: c_int,
    path: [*c]const u8,
    flags: c_int,
    mode: c.mode_t,
) callconv(.c) c_int {
    _ = dir_fd;
    _ = path;
    const mock: *MockFile = @ptrCast(@alignCast(context.?));
    mock.open_at_flags = flags;
    mock.open_at_mode = mode;
    if (!mockGate(mock, .open_at)) return -1;
    if (mock.collisions > 0) {
        mock.collisions -= 1;
        c.__errno_location().* = c.EEXIST;
        return -1;
    }
    return k_mock_temp_fd;
}

fn mockStatFd(context: ?*anyopaque, descriptor: c_int, status: [*c]c.struct_stat) callconv(.c) c_int {
    const mock: *MockFile = @ptrCast(@alignCast(context.?));
    if (!mockGate(mock, .stat_fd)) return -1;
    if (descriptor == k_mock_read_fd) {
        const idx = mock.read_stat_calls;
        mock.read_stat_calls += 1;
        status.* = if (idx == 0) mock.before else mock.after;
    } else {
        status.* = std.mem.zeroes(c.struct_stat);
        status.*.st_mode = c.S_IFREG | @as(c.mode_t, 0o600);
        const extra: usize = if (mock.final_size_wrong) 1 else 0;
        status.*.st_size = @intCast(mock.written_length + extra);
    }
    return 0;
}

fn mockStatAt(
    context: ?*anyopaque,
    dir_fd: c_int,
    path: [*c]const u8,
    status: [*c]c.struct_stat,
    flags: c_int,
) callconv(.c) c_int {
    _ = dir_fd;
    _ = path;
    const mock: *MockFile = @ptrCast(@alignCast(context.?));
    if ((flags & c.AT_SYMLINK_NOFOLLOW) == 0) @panic("missing AT_SYMLINK_NOFOLLOW");
    if (!mockGate(mock, .stat_at)) return -1;
    if (!mock.destination_exists) {
        c.__errno_location().* = c.ENOENT;
        return -1;
    }
    status.* = std.mem.zeroes(c.struct_stat);
    status.*.st_mode = mock.destination_mode;
    return 0;
}

fn mockReadAt(
    context: ?*anyopaque,
    descriptor: c_int,
    destination: ?*anyopaque,
    length: usize,
    offset: c.off_t,
) callconv(.c) isize {
    _ = descriptor;
    const mock: *MockFile = @ptrCast(@alignCast(context.?));
    if (!mockGate(mock, .read_at)) return -1;
    if (mock.read_zero) return 0;
    const off: usize = @intCast(offset);
    const dst: [*]u8 = @ptrCast(destination.?);
    if (off >= mock.source_length) {
        if (mock.extra_byte) {
            dst[0] = 0xEE;
            return 1;
        }
        return 0;
    }
    var amount = @min(mock.source_length - off, length);
    if (mock.read_chunk != 0 and amount > mock.read_chunk) {
        amount = mock.read_chunk;
    }
    @memcpy(dst[0..amount], mock.source[off .. off + amount]);
    return @intCast(amount);
}

fn mockWriteAt(
    context: ?*anyopaque,
    descriptor: c_int,
    source: ?*const anyopaque,
    length: usize,
    offset: c.off_t,
) callconv(.c) isize {
    _ = descriptor;
    const mock: *MockFile = @ptrCast(@alignCast(context.?));
    if (!mockGate(mock, .write_at)) return -1;
    if (mock.write_zero) return 0;
    var amount = length;
    if (mock.write_chunk != 0 and amount > mock.write_chunk) {
        amount = mock.write_chunk;
    }
    const off: usize = @intCast(offset);
    if (off + amount > mock.written.len) @panic("mock write overflow");
    const src: [*]const u8 = @ptrCast(source.?);
    @memcpy(mock.written[off .. off + amount], src[0..amount]);
    if (off + amount > mock.written_length) {
        mock.written_length = off + amount;
    }
    return @intCast(amount);
}

fn mockSyncFd(context: ?*anyopaque, descriptor: c_int) callconv(.c) c_int {
    _ = descriptor;
    const mock: *MockFile = @ptrCast(@alignCast(context.?));
    return if (mockGate(mock, .sync_fd)) 0 else -1;
}

fn mockRenameAt(
    context: ?*anyopaque,
    old_dir_fd: c_int,
    old_path: [*c]const u8,
    new_dir_fd: c_int,
    new_path: [*c]const u8,
) callconv(.c) c_int {
    _ = old_dir_fd;
    _ = old_path;
    _ = new_dir_fd;
    _ = new_path;
    const mock: *MockFile = @ptrCast(@alignCast(context.?));
    if (!mockGate(mock, .rename_at)) return -1;
    mock.renamed = true;
    mock.generation += 1;
    return 0;
}

fn mockUnlinkAt(context: ?*anyopaque, dir_fd: c_int, path: [*c]const u8, flags: c_int) callconv(.c) c_int {
    _ = dir_fd;
    _ = path;
    _ = flags;
    const mock: *MockFile = @ptrCast(@alignCast(context.?));
    if (!mockGate(mock, .unlink_at)) return -1;
    mock.unlinked = true;
    return 0;
}

fn mockCloseFd(context: ?*anyopaque, descriptor: c_int) callconv(.c) c_int {
    _ = descriptor;
    const mock: *MockFile = @ptrCast(@alignCast(context.?));
    return if (mockGate(mock, .close_fd)) 0 else -1;
}

fn mockOps(mock: *MockFile) c.ra8_test_file_ops_t {
    return .{
        .context = mock,
        .open_path = mockOpenPath,
        .open_at = mockOpenAt,
        .stat_fd = mockStatFd,
        .stat_at = mockStatAt,
        .read_at = mockReadAt,
        .write_at = mockWriteAt,
        .sync_fd = mockSyncFd,
        .rename_at = mockRenameAt,
        .unlink_at = mockUnlinkAt,
        .close_fd = mockCloseFd,
    };
}

fn joinPath(output: []u8, directory: [*c]const u8, leaf: [*c]const u8) bool {
    const dir_slice = std.mem.span(@as([*:0]const u8, @ptrCast(directory)));
    const leaf_slice = std.mem.span(@as([*:0]const u8, @ptrCast(leaf)));
    if (dir_slice.len + 1 + leaf_slice.len + 1 > output.len) return false;
    @memcpy(output[0..dir_slice.len], dir_slice);
    output[dir_slice.len] = '/';
    @memcpy(output[dir_slice.len + 1 .. dir_slice.len + 1 + leaf_slice.len], leaf_slice);
    output[dir_slice.len + 1 + leaf_slice.len] = 0;
    return true;
}

test "successful staged reads retry and isolate independent bindings" {
    var first: MockFile = undefined;
    var second: MockFile = undefined;
    mockInit(&first);
    mockInit(&second);
    first.eintr_remaining[@backingInt(MockOp.read_at)] = 1;
    first.read_chunk = 2;
    @memcpy(second.source[0..7], "second!");

    var first_out: [8]u8 = .{ 0xA5, 0, 0, 0, 0, 0, 0, 0 };
    var first_tmp: [8]u8 = @splat(0);
    var second_out: [8]u8 = .{ 0x5A, 0, 0, 0, 0, 0, 0, 0 };
    var second_tmp: [8]u8 = @splat(0);

    const first_ops = mockOps(&first);
    const second_ops = mockOps(&second);
    const a = c.internal_test_file_read_with_ops(&first_ops, "a", &first_out, 8, &first_tmp, 8);
    const b = c.internal_test_file_read_with_ops(&second_ops, "b", &second_out, 8, &second_tmp, 8);

    try std.testing.expectEqual(c.k_ra8_test_file_ok, a.status);
    try std.testing.expectEqual(@as(usize, 7), a.transferred);
    try std.testing.expectEqualStrings("fixture", first_out[0..7]);
    try std.testing.expectEqualStrings("second!", second_out[0..7]);
    try std.testing.expectEqual(@as(usize, 1), second.calls[@backingInt(MockOp.open_path)]);
    const expected_flags = c.O_CLOEXEC | c.O_NOFOLLOW | c.O_NONBLOCK;
    try std.testing.expectEqual(expected_flags, first.open_path_flags & expected_flags);
    try std.testing.expectEqual(c.k_ra8_test_file_ok, b.status);
}

test "capacity, zero progress, retry exhaustion, and close preserve output" {
    const original = [_]u8{ 0xA5, 1, 2, 3, 4, 5, 6, 7 };
    var output: [8]u8 = original;
    var staging: [8]u8 = @splat(0);
    var mock: MockFile = undefined;
    mockInit(&mock);
    const ops = mockOps(&mock);

    var result = c.internal_test_file_read_with_ops(&ops, "x", &output, 6, &staging, 8);
    try std.testing.expectEqual(c.k_ra8_test_file_capacity, result.status);
    try std.testing.expectEqual(@as(usize, 7), result.required);
    try std.testing.expectEqual(@as(usize, 6), result.supplied);
    try std.testing.expectEqualSlices(u8, &original, &output);

    mockInit(&mock);
    mock.read_zero = true;
    result = c.internal_test_file_read_with_ops(&ops, "x", &output, 8, &staging, 8);
    try std.testing.expectEqual(c.k_ra8_test_file_short, result.status);
    try std.testing.expectEqualSlices(u8, &original, &output);

    mockInit(&mock);
    mock.eintr_remaining[@backingInt(MockOp.read_at)] = c.k_ra8_test_file_retry_limit + 1;
    result = c.internal_test_file_read_with_ops(&ops, "x", &output, 8, &staging, 8);
    try std.testing.expectEqual(c.k_ra8_test_file_error, result.status);
    try std.testing.expectEqual(@as(c_int, c.EINTR), result.os_error);
    try std.testing.expectEqual(
        @as(usize, c.k_ra8_test_file_retry_limit + 1),
        mock.calls[@backingInt(MockOp.read_at)],
    );
    try std.testing.expectEqualSlices(u8, &original, &output);
}

test "same-second nanosecond mutation and close failure block commit" {
    const original = [_]u8{ 9, 8, 7, 6, 5, 4, 3, 2 };
    var output: [8]u8 = original;
    var staging: [8]u8 = @splat(0);
    var mock: MockFile = undefined;
    mockInit(&mock);
    setStatTimes(&mock.after, 11);
    const ops = mockOps(&mock);

    var result = c.internal_test_file_read_with_ops(&ops, "x", &output, output.len, &staging, staging.len);
    try std.testing.expectEqual(c.k_ra8_test_file_changed, result.status);
    try std.testing.expectEqualSlices(u8, &original, &output);

    mockInit(&mock);
    mock.fail_call[@backingInt(MockOp.close_fd)] = 1;
    mock.fail_error[@backingInt(MockOp.close_fd)] = c.EIO;
    result = c.internal_test_file_read_with_ops(&ops, "x", &output, output.len, &staging, staging.len);
    try std.testing.expectEqual(c.k_ra8_test_file_error, result.status);
    try std.testing.expectEqual(@as(c_int, c.EIO), result.os_error);
    try std.testing.expectEqualSlices(u8, &original, &output);

    mockInit(&mock);
    mock.extra_byte = true;
    result = c.internal_test_file_read_with_ops(&ops, "x", &output, output.len, &staging, staging.len);
    try std.testing.expectEqual(c.k_ra8_test_file_changed, result.status);
}

test "successful replacement is exact, synchronized, and published once" {
    var mock: MockFile = undefined;
    mockInit(&mock);
    mock.eintr_remaining[@backingInt(MockOp.write_at)] = 1;
    mock.write_chunk = 2;
    const ops = mockOps(&mock);
    const payload = [_]u8{ 1, 2, 3, 4, 5 };

    const result = c.internal_test_file_replace_with_ops(&ops, "/tmp/out.img", &payload, payload.len);
    try std.testing.expectEqual(c.k_ra8_test_file_ok, result.status);
    try std.testing.expect(result.published);
    try std.testing.expectEqual(payload.len, result.transferred);
    try std.testing.expectEqualSlices(u8, &payload, mock.written[0..payload.len]);
    try std.testing.expectEqual(@as(usize, 2), mock.calls[@backingInt(MockOp.sync_fd)]);
    try std.testing.expectEqual(@as(usize, 2), mock.calls[@backingInt(MockOp.close_fd)]);
    try std.testing.expectEqual(@as(c_uint, 2), mock.generation);

    const expected_dir_flags = c.O_DIRECTORY | c.O_CLOEXEC | c.O_NOFOLLOW;
    try std.testing.expectEqual(expected_dir_flags, mock.open_path_flags & expected_dir_flags);
    const expected_temp_flags = c.O_WRONLY | c.O_CREAT | c.O_EXCL | c.O_CLOEXEC | c.O_NOFOLLOW | c.O_NONBLOCK;
    try std.testing.expectEqual(expected_temp_flags, mock.open_at_flags & expected_temp_flags);
    try std.testing.expectEqual(@as(c.mode_t, 0o600), mock.open_at_mode);
}

test "prepublication failures preserve the old target and clean staging" {
    const payload = [_]u8{ 1, 2, 3 };
    var mock: MockFile = undefined;
    mockInit(&mock);
    mock.collisions = c.k_ra8_test_file_temp_attempts;
    const ops = mockOps(&mock);

    var result = c.internal_test_file_replace_with_ops(&ops, "out", &payload, payload.len);
    try std.testing.expectEqual(c.k_ra8_test_file_collision, result.status);
    try std.testing.expectEqual(@as(usize, c.k_ra8_test_file_temp_attempts), mock.calls[@backingInt(MockOp.open_at)]);
    try std.testing.expectEqual(@as(usize, 0), mock.calls[@backingInt(MockOp.unlink_at)]);
    try std.testing.expectEqual(@as(c_uint, 1), mock.generation);

    mockInit(&mock);
    mock.write_zero = true;
    result = c.internal_test_file_replace_with_ops(&ops, "out", &payload, payload.len);
    try std.testing.expectEqual(c.k_ra8_test_file_short, result.status);
    try std.testing.expect(mock.unlinked);
    try std.testing.expectEqual(@as(c_uint, 1), mock.generation);

    mockInit(&mock);
    mock.final_size_wrong = true;
    result = c.internal_test_file_replace_with_ops(&ops, "out", &payload, payload.len);
    try std.testing.expectEqual(c.k_ra8_test_file_short, result.status);
    try std.testing.expect(mock.unlinked);

    mockInit(&mock);
    mock.fail_call[@backingInt(MockOp.sync_fd)] = 1;
    mock.fail_error[@backingInt(MockOp.sync_fd)] = c.EIO;
    result = c.internal_test_file_replace_with_ops(&ops, "out", &payload, payload.len);
    try std.testing.expectEqual(c.k_ra8_test_file_error, result.status);
    try std.testing.expect(!result.published and mock.unlinked);
}

test "parent-open, inspect, final-stat, and temp-close failures stay private" {
    const payload = [_]u8{ 3, 2, 1 };
    var mock: MockFile = undefined;
    mockInit(&mock);
    mock.fail_call[@backingInt(MockOp.open_path)] = 1;
    mock.fail_error[@backingInt(MockOp.open_path)] = c.EACCES;
    const ops = mockOps(&mock);

    var result = c.internal_test_file_replace_with_ops(&ops, "out", &payload, payload.len);
    try std.testing.expectEqual(@as(c_int, c.EACCES), result.os_error);
    try std.testing.expectEqual(@as(usize, 0), mock.calls[@backingInt(MockOp.open_at)]);

    mockInit(&mock);
    mock.fail_call[@backingInt(MockOp.stat_at)] = 1;
    mock.fail_error[@backingInt(MockOp.stat_at)] = c.EIO;
    result = c.internal_test_file_replace_with_ops(&ops, "out", &payload, payload.len);
    try std.testing.expectEqual(@as(c_int, c.EIO), result.os_error);
    try std.testing.expectEqual(@as(usize, 0), mock.calls[@backingInt(MockOp.open_at)]);

    mockInit(&mock);
    mock.fail_call[@backingInt(MockOp.stat_fd)] = 1;
    mock.fail_error[@backingInt(MockOp.stat_fd)] = c.EOVERFLOW;
    result = c.internal_test_file_replace_with_ops(&ops, "out", &payload, payload.len);
    try std.testing.expectEqual(@as(c_int, c.EOVERFLOW), result.os_error);
    try std.testing.expect(mock.unlinked and !result.published);

    mockInit(&mock);
    mock.fail_call[@backingInt(MockOp.close_fd)] = 1;
    mock.fail_error[@backingInt(MockOp.close_fd)] = c.EIO;
    result = c.internal_test_file_replace_with_ops(&ops, "out", &payload, payload.len);
    try std.testing.expectEqual(@as(c_int, c.EIO), result.os_error);
    try std.testing.expect(mock.unlinked and !result.published);
    try std.testing.expectEqual(@as(c_uint, 1), mock.generation);
}

test "rename/cleanup and postpublication failures keep truthful precedence" {
    const payload = [_]u8{ 7, 8 };
    var mock: MockFile = undefined;
    mockInit(&mock);
    mock.fail_call[@backingInt(MockOp.rename_at)] = 1;
    mock.fail_error[@backingInt(MockOp.rename_at)] = c.EACCES;
    mock.fail_call[@backingInt(MockOp.unlink_at)] = 1;
    mock.fail_error[@backingInt(MockOp.unlink_at)] = c.EIO;
    const ops = mockOps(&mock);

    var result = c.internal_test_file_replace_with_ops(&ops, "out", &payload, payload.len);
    try std.testing.expectEqual(c.k_ra8_test_file_error, result.status);
    try std.testing.expectEqual(@as(c_int, c.EACCES), result.os_error);
    try std.testing.expectEqual(@as(c_int, c.EIO), result.cleanup_error);
    try std.testing.expect(!result.published);
    try std.testing.expectEqual(@as(c_uint, 1), mock.generation);

    mockInit(&mock);
    mock.fail_call[@backingInt(MockOp.sync_fd)] = 2;
    mock.fail_error[@backingInt(MockOp.sync_fd)] = c.ENOSPC;
    mock.fail_call[@backingInt(MockOp.close_fd)] = 2;
    mock.fail_error[@backingInt(MockOp.close_fd)] = c.EIO;
    result = c.internal_test_file_replace_with_ops(&ops, "out", &payload, payload.len);
    try std.testing.expectEqual(c.k_ra8_test_file_error, result.status);
    try std.testing.expectEqual(@as(c_int, c.ENOSPC), result.os_error);
    try std.testing.expectEqual(@as(c_int, c.EIO), result.cleanup_error);
    try std.testing.expect(result.published and mock.renamed);
    try std.testing.expectEqual(@as(c_uint, 2), mock.generation);
}

test "real POSIX paths preserve targets, reject links/specials, and leave no stages" {
    var directory = "/tmp/ra8-test-file.XXXXXX".*;
    try std.testing.expect(c.mkdtemp(&directory) != null);
    defer _ = c.rmdir(&directory);

    var path: [256]u8 = @splat(0);
    var link_path: [256]u8 = @splat(0);
    var fifo_path: [256]u8 = @splat(0);
    try std.testing.expect(joinPath(&path, &directory, "fixture.bin"));
    try std.testing.expect(joinPath(&link_path, &directory, "fixture.link"));
    try std.testing.expect(joinPath(&fifo_path, &directory, "fixture.fifo"));

    const old_data = [_]u8{ 1, 2, 3 };
    const new_data = [_]u8{ 4, 5, 6, 7 };
    var output: [8]u8 = @splat(0);
    var staging: [8]u8 = @splat(0);

    var result = c.internal_test_file_replace(&path, &old_data, old_data.len);
    try std.testing.expectEqual(c.k_ra8_test_file_ok, result.status);
    try std.testing.expect(result.published);

    result = c.internal_test_file_replace(&path, &new_data, new_data.len);
    try std.testing.expectEqual(c.k_ra8_test_file_ok, result.status);
    try std.testing.expect(result.published);

    result = c.internal_test_file_read(&path, &output, output.len, &staging, staging.len);
    try std.testing.expectEqual(c.k_ra8_test_file_ok, result.status);
    try std.testing.expectEqual(new_data.len, result.transferred);
    try std.testing.expectEqualSlices(u8, &new_data, output[0..new_data.len]);

    output = @splat(0xA5);
    result = c.internal_test_file_read(&path, &output, 2, &staging, staging.len);
    try std.testing.expectEqual(c.k_ra8_test_file_capacity, result.status);
    try std.testing.expectEqual(new_data.len, result.required);
    try std.testing.expectEqual(@as(usize, 2), result.supplied);
    try std.testing.expectEqual(@as(u8, 0xA5), output[0]);

    try std.testing.expectEqual(@as(c_int, 0), c.symlink(&path, &link_path));
    try std.testing.expectEqual(
        c.k_ra8_test_file_nonregular,
        c.internal_test_file_replace(&link_path, &old_data, old_data.len).status,
    );
    try std.testing.expectEqual(@as(c_int, 0), c.mkfifo(&fifo_path, @as(c.mode_t, 0o600)));
    try std.testing.expectEqual(
        c.k_ra8_test_file_nonregular,
        c.internal_test_file_read(&fifo_path, &output, output.len, &staging, staging.len).status,
    );

    var temporary: [c.k_ra8_test_file_temp_cap]u8 = @splat(0);
    try std.testing.expect(c.internal_ra8_test_file_temp_name("fixture.bin", 0, &temporary));
    var temp_path: [256]u8 = @splat(0);
    const temp_slice: [*:0]const u8 = @ptrCast(&temporary);
    try std.testing.expect(joinPath(&temp_path, &directory, temp_slice));
    try std.testing.expectEqual(@as(c_int, -1), c.access(&temp_path, c.F_OK));
    try std.testing.expectEqual(@as(c_int, c.ENOENT), c.__errno_location().*);

    try std.testing.expectEqual(@as(c_int, 0), c.unlink(&fifo_path));
    try std.testing.expectEqual(@as(c_int, 0), c.unlink(&link_path));
    try std.testing.expectEqual(@as(c_int, 0), c.unlink(&path));
}

test "real temp collision and symlink-parent cases preserve unrelated nodes" {
    var directory = "/tmp/ra8-test-file-more.XXXXXX".*;
    try std.testing.expect(c.mkdtemp(&directory) != null);
    defer _ = c.rmdir(&directory);

    var path: [256]u8 = @splat(0);
    try std.testing.expect(joinPath(&path, &directory, "target"));
    const old_data = [_]u8{1};
    const new_data = [_]u8{ 2, 3 };
    try std.testing.expectEqual(
        c.k_ra8_test_file_ok,
        c.internal_test_file_replace(&path, &old_data, old_data.len).status,
    );

    var candidate: [c.k_ra8_test_file_temp_cap]u8 = @splat(0);
    try std.testing.expect(c.internal_ra8_test_file_temp_name("target", 0, &candidate));
    var candidate_path: [256]u8 = @splat(0);
    const cand0: [*:0]const u8 = @ptrCast(&candidate);
    try std.testing.expect(joinPath(&candidate_path, &directory, cand0));
    const collision_fd = c.open(
        &candidate_path,
        c.O_WRONLY | c.O_CREAT | c.O_EXCL | c.O_CLOEXEC | c.O_NOFOLLOW,
        @as(c.mode_t, 0o600),
    );
    try std.testing.expect(collision_fd >= 0);
    try std.testing.expectEqual(@as(c_int, 0), c.close(collision_fd));

    try std.testing.expectEqual(
        c.k_ra8_test_file_ok,
        c.internal_test_file_replace(&path, &new_data, new_data.len).status,
    );
    try std.testing.expectEqual(@as(c_int, 0), c.access(&candidate_path, c.F_OK));

    try std.testing.expect(c.internal_ra8_test_file_temp_name("target", 1, &candidate));
    var unused_path: [256]u8 = @splat(0);
    const cand1: [*:0]const u8 = @ptrCast(&candidate);
    try std.testing.expect(joinPath(&unused_path, &directory, cand1));
    try std.testing.expectEqual(@as(c_int, -1), c.access(&unused_path, c.F_OK));
    try std.testing.expectEqual(@as(c_int, c.ENOENT), c.__errno_location().*);

    var real_parent: [256]u8 = @splat(0);
    var link_parent: [256]u8 = @splat(0);
    try std.testing.expect(joinPath(&real_parent, &directory, "real"));
    try std.testing.expect(joinPath(&link_parent, &directory, "link"));
    try std.testing.expectEqual(@as(c_int, 0), c.mkdir(&real_parent, @as(c.mode_t, 0o700)));
    try std.testing.expectEqual(@as(c_int, 0), c.symlink(&real_parent, &link_parent));

    var through_link: [256]u8 = @splat(0);
    try std.testing.expect(joinPath(&through_link, &link_parent, "blocked"));
    const result = c.internal_test_file_replace(&through_link, &new_data, new_data.len);
    try std.testing.expectEqual(c.k_ra8_test_file_error, result.status);

    var blocked: [256]u8 = @splat(0);
    try std.testing.expect(joinPath(&blocked, &real_parent, "blocked"));
    try std.testing.expectEqual(@as(c_int, -1), c.access(&blocked, c.F_OK));

    try std.testing.expectEqual(@as(c_int, 0), c.unlink(&link_parent));
    try std.testing.expectEqual(@as(c_int, 0), c.rmdir(&real_parent));
    try std.testing.expectEqual(@as(c_int, 0), c.unlink(&candidate_path));
    try std.testing.expectEqual(@as(c_int, 0), c.unlink(&path));
}

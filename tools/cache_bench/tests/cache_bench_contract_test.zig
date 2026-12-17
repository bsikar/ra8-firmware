//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Capacity, isolation, mutation, and publication tests for `cache_bench`.
//! Exercises bounded short I/O, exact caller workspace, source mutation/fault
//! rejection, and failure-atomic host publication.

const std = @import("std");
const internal = @import("internal_types");

const TestSource = struct {
    bytes: []const u8,
    max_read: usize = 0,
    calls: u32 = 0,
    fail_call: u32 = 0,
};

const TestSink = struct {
    bytes: [64]u8 = @splat(0),
    length: usize = 0,
    max_write: usize = 0,
    fail_after: usize = 0,
};

fn testSourceRead(
    ctx: ?*anyopaque,
    offset: u64,
    destination: [*c]u8,
    capacity: usize,
    out_read: [*c]usize,
) callconv(.c) internal.cb_io_status_t {
    const source: *TestSource = @ptrCast(@alignCast(ctx.?));
    source.calls += 1;
    if (source.fail_call != 0 and source.calls == source.fail_call) {
        return internal.k_cb_io_fault;
    }
    if (offset >= source.bytes.len) {
        out_read.* = 0;
        return internal.k_cb_io_ok;
    }
    const off: usize = @intCast(offset);
    var span: usize = source.bytes.len - off;
    if (span > capacity) span = capacity;
    if (source.max_read != 0 and span > source.max_read) span = source.max_read;
    @memcpy(destination[0..span], source.bytes[off .. off + span]);
    out_read.* = span;
    return internal.k_cb_io_ok;
}

fn testSinkWrite(
    ctx: ?*anyopaque,
    data: [*c]const u8,
    length: usize,
    out_written: [*c]usize,
) callconv(.c) internal.cb_io_status_t {
    const sink: *TestSink = @ptrCast(@alignCast(ctx.?));
    if (sink.fail_after != 0 and sink.length >= sink.fail_after) {
        return internal.k_cb_io_fault;
    }
    var span: usize = length;
    if (sink.max_write != 0 and span > sink.max_write) span = sink.max_write;
    if (span > (sink.bytes.len - sink.length)) {
        return internal.k_cb_io_capacity;
    }
    @memcpy(sink.bytes[sink.length .. sink.length + span], data[0..span]);
    sink.length += span;
    out_written.* = span;
    return internal.k_cb_io_ok;
}

fn sameResult(left: *const internal.cb_result_t, right: *const internal.cb_result_t) bool {
    return left.accesses == right.accesses and
        left.hits == right.hits and
        left.evictions == right.evictions and
        left.worst_scan == right.worst_scan and
        left.total_scan == right.total_scan;
}

fn testFdBytes(path: [*:0]const u8, expected: []const u8) bool {
    const fd = std.c.open(path, .{ .ACCMODE = .RDONLY, .CLOEXEC = true, .NOFOLLOW = true });
    if (fd < 0) return false;
    var bytes: [16]u8 = @splat(0);
    const count = std.c.read(fd, &bytes, bytes.len);
    const close_ok = std.c.close(fd) == 0;
    return close_ok and count == @as(isize, @intCast(expected.len)) and
        std.mem.eql(u8, bytes[0..expected.len], expected);
}

test "sink contract verifies short writes and mid-publication faults" {
    var short_binding: TestSink = .{ .max_write = 1 };
    var short_sink: internal.cb_sink_t = .{
        .write = testSinkWrite,
        .ctx = &short_binding,
    };
    try std.testing.expectEqual(internal.k_cb_io_ok, internal.cb_sink_write_all(&short_sink, "abcdef", 6));
    try std.testing.expectEqual(@as(usize, 6), short_binding.length);
    try std.testing.expectEqualStrings("abcdef", short_binding.bytes[0..6]);

    var fault_binding: TestSink = .{ .max_write = 2, .fail_after = 3 };
    var fault_sink: internal.cb_sink_t = .{
        .write = testSinkWrite,
        .ctx = &fault_binding,
    };
    try std.testing.expectEqual(internal.k_cb_io_fault, internal.cb_sink_write_all(&fault_sink, "abcdef", 6));
}

test "trace bind, workspace isolation, stale reuse, mutation, and source faults" {
    var bytes = "1 2\n3 4\n5 6\n".*;
    var source_binding: TestSource = .{
        .bytes = &bytes,
        .max_read = 1,
    };
    const source: internal.cb_source_t = .{
        .read = testSourceRead,
        .ctx = &source_binding,
        .size = bytes.len,
    };
    var trace: internal.cb_trace_t = std.mem.zeroes(internal.cb_trace_t);
    try std.testing.expectEqual(internal.k_cb_io_ok, internal.cb_trace_bind(&source, "tiny", 4, &trace));
    try std.testing.expectEqual(@as(u64, 3), trace.n);

    const policy = internal.g_cb_policies[0];
    const required = internal.cb_replay_workspace_required(policy, 4);
    try std.testing.expect(required > 0 and required < 4096);

    var first: [4096]u8 align(@alignOf(std.c.max_align_t)) = @splat(0);
    var second: [4096]u8 align(@alignOf(std.c.max_align_t)) = @splat(0);

    var too_small: internal.cb_workspace_t = std.mem.zeroes(internal.cb_workspace_t);
    too_small.data = &first;
    too_small.capacity = required - 1;
    var result: internal.cb_result_t = std.mem.zeroes(internal.cb_result_t);
    result.accesses = 99;
    try std.testing.expect(internal.cb_replay(policy, &trace, 4, &too_small, &result) != 0);
    try std.testing.expectEqual(required, too_small.required);
    try std.testing.expectEqual(@as(u64, 0), result.accesses);

    var one: internal.cb_workspace_t = std.mem.zeroes(internal.cb_workspace_t);
    one.data = &first;
    one.capacity = required;
    var two: internal.cb_workspace_t = std.mem.zeroes(internal.cb_workspace_t);
    two.data = &second;
    two.capacity = required;

    var a: internal.cb_result_t = std.mem.zeroes(internal.cb_result_t);
    var b: internal.cb_result_t = std.mem.zeroes(internal.cb_result_t);
    try std.testing.expectEqual(@as(c_int, 0), internal.cb_replay(policy, &trace, 4, &one, &a));
    try std.testing.expectEqual(@as(c_int, 0), internal.cb_replay(policy, &trace, 4, &two, &b));
    try std.testing.expect(sameResult(&a, &b));
    try std.testing.expectEqual(@as(u64, 3), a.accesses);

    // A workspace holding stale bytes must be fully re-initialised on reuse.
    one.data[0] ^= 0x5A;
    var reused: internal.cb_result_t = std.mem.zeroes(internal.cb_result_t);
    try std.testing.expectEqual(@as(c_int, 0), internal.cb_replay(policy, &trace, 4, &one, &reused));
    try std.testing.expect(sameResult(&a, &reused));

    bytes[0] = '9';
    try std.testing.expect(internal.cb_replay(policy, &trace, 4, &one, &a) != 0);

    bytes[0] = '1';
    source_binding.calls = 0;
    source_binding.fail_call = 1;
    try std.testing.expect(internal.cb_replay(policy, &trace, 4, &one, &a) != 0);
}

test "output preservation aborts cleanly and commits atomically" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const dir_abs = try tmp.dir.realPathFileAlloc(std.testing.io, ".", std.testing.allocator);
    defer std.testing.allocator.free(dir_abs);

    const path = try std.fmt.allocPrintSentinel(std.testing.allocator, "{s}/cache-bench-test.dat", .{dir_abs}, 0);
    defer std.testing.allocator.free(path);

    {
        var f = try tmp.dir.createFile(std.testing.io, "cache-bench-test.dat", .{});
        defer f.close(std.testing.io);
        try f.writeStreamingAll(std.testing.io, "old");
    }

    var binding: internal.cb_host_output_t = std.mem.zeroes(internal.cb_host_output_t);
    var sink: internal.cb_sink_t = std.mem.zeroes(internal.cb_sink_t);

    try std.testing.expectEqual(internal.k_cb_io_ok, internal.cb_host_output_open(path.ptr, &binding, &sink));
    try std.testing.expectEqual(internal.k_cb_io_ok, internal.cb_sink_write_all(&sink, "new", 3));
    internal.cb_host_output_abort(&binding);
    try std.testing.expect(testFdBytes(path.ptr, "old"));

    try std.testing.expectEqual(internal.k_cb_io_ok, internal.cb_host_output_open(path.ptr, &binding, &sink));
    try std.testing.expectEqual(internal.k_cb_io_ok, internal.cb_sink_write_all(&sink, "new", 3));
    try std.testing.expectEqual(internal.k_cb_io_ok, internal.cb_host_output_commit(&binding));
    try std.testing.expect(testFdBytes(path.ptr, "new"));
    try std.testing.expectEqual(@as(c_int, 0), std.c.unlink(path.ptr));
}

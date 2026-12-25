//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Raw-fd source and durable sibling-transaction integration tests.
//! Exercises exact reads, symlink rejection, atomic replacement, and abort
//! cleanup inside one private temporary directory.

const std = @import("std");
const abi = @import("fmt_stream");
const err = abi.err;
const internal = @import("internal_types");
const host_fd = @import("host_fd");

const k_test_mode: std.c.mode_t = 0o600;
const s_source_bytes = "JOF1!".*;
const s_output_bytes = "new!\n".*;

fn createFixture(path: [*:0]const u8, bytes: []const u8) bool {
    const flags: std.c.O = .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true, .CLOEXEC = true };
    const fd = std.c.open(path, flags, k_test_mode);
    if (fd < 0) return false;
    const okay = std.c.write(fd, bytes.ptr, bytes.len) == @as(isize, @intCast(bytes.len));
    return (std.c.close(fd) == 0) and okay;
}

fn checkSourceReads(input: [*:0]const u8, link: [*:0]const u8) !void {
    var source: internal.fw_fmt_host_source_t = std.mem.zeroes(internal.fw_fmt_host_source_t);
    source.fd = -1;
    var readback: [s_source_bytes.len]u8 = @splat(0);
    var got: usize = 0;

    try std.testing.expectEqual(
        err.k_ra8_ok,
        host_fd.priv_fmt_host_source_open(input, s_source_bytes.len, &source),
    );
    try std.testing.expectEqual(
        err.k_ra8_ok,
        source.source.read_at.?(source.source.ctx, 0, &readback, readback.len, &got),
    );
    try std.testing.expectEqual(readback.len, got);
    try std.testing.expectEqualStrings(&s_source_bytes, &readback);
    host_fd.priv_fmt_host_source_close(&source);

    try std.testing.expectEqual(@as(c_int, 0), std.c.symlink(input, link));
    try std.testing.expectEqual(
        err.k_ra8_err_access_denied,
        host_fd.priv_fmt_host_source_open(link, s_source_bytes.len, &source),
    );
}

fn checkCommitReplaces(output: [*:0]const u8) !void {
    var state: internal.fw_fmt_host_transaction_t = std.mem.zeroes(internal.fw_fmt_host_transaction_t);
    var transaction: abi.fw_fmt_transaction_t = .{};
    try std.testing.expect(createFixture(output, &s_source_bytes));
    try std.testing.expectEqual(
        err.k_ra8_ok,
        host_fd.priv_fmt_host_transaction_begin(output, &state, &transaction),
    );
    try std.testing.expectEqual(
        err.k_ra8_ok,
        transaction.ops.?.append.?(transaction.ctx, &s_output_bytes, s_output_bytes.len),
    );
    try std.testing.expectEqual(err.k_ra8_ok, transaction.ops.?.commit.?(transaction.ctx));

    var source: internal.fw_fmt_host_source_t = std.mem.zeroes(internal.fw_fmt_host_source_t);
    source.fd = -1;
    var readback: [s_output_bytes.len]u8 = @splat(0);
    var got: usize = 0;
    try std.testing.expectEqual(
        err.k_ra8_ok,
        host_fd.priv_fmt_host_source_open(output, s_output_bytes.len, &source),
    );
    try std.testing.expectEqual(
        err.k_ra8_ok,
        source.source.read_at.?(source.source.ctx, 0, &readback, readback.len, &got),
    );
    try std.testing.expectEqual(readback.len, got);
    try std.testing.expectEqualStrings(&s_output_bytes, &readback);
    host_fd.priv_fmt_host_source_close(&source);
}

fn checkAbortPublishesNothing(aborted: [*:0]const u8) !void {
    var state: internal.fw_fmt_host_transaction_t = std.mem.zeroes(internal.fw_fmt_host_transaction_t);
    var transaction: abi.fw_fmt_transaction_t = .{};
    try std.testing.expectEqual(
        err.k_ra8_ok,
        host_fd.priv_fmt_host_transaction_begin(aborted, &state, &transaction),
    );
    try std.testing.expectEqual(
        err.k_ra8_ok,
        transaction.ops.?.append.?(transaction.ctx, &s_output_bytes, s_output_bytes.len),
    );
    transaction.ops.?.abort.?(transaction.ctx);
    try std.testing.expect(std.c.access(aborted, std.c.F_OK) != 0);
}

test "raw-fd source reads, symlink rejection, atomic commit, and abort cleanup" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const tmp_abs = try tmp.dir.realPathFileAlloc(std.testing.io, ".", std.testing.allocator);
    defer std.testing.allocator.free(tmp_abs);

    const root = try std.fmt.allocPrintSentinel(std.testing.allocator, "{s}/fd", .{tmp_abs}, 0);
    defer std.testing.allocator.free(root);
    try tmp.dir.createDir(std.testing.io, "fd", .default_dir);

    const input = try std.fmt.allocPrintSentinel(std.testing.allocator, "{s}/input.jof", .{root}, 0);
    defer std.testing.allocator.free(input);
    const output = try std.fmt.allocPrintSentinel(std.testing.allocator, "{s}/output.jof", .{root}, 0);
    defer std.testing.allocator.free(output);
    const link = try std.fmt.allocPrintSentinel(std.testing.allocator, "{s}/link.jof", .{root}, 0);
    defer std.testing.allocator.free(link);
    const aborted = try std.fmt.allocPrintSentinel(std.testing.allocator, "{s}/aborted.jof", .{root}, 0);
    defer std.testing.allocator.free(aborted);

    try std.testing.expect(createFixture(input.ptr, &s_source_bytes));

    try checkSourceReads(input.ptr, link.ptr);
    try checkCommitReplaces(output.ptr);
    try checkAbortPublishesNothing(aborted.ptr);

    try std.testing.expectEqual(@as(c_int, 0), std.c.unlink(link.ptr));
    try std.testing.expectEqual(@as(c_int, 0), std.c.unlink(input.ptr));
    try std.testing.expectEqual(@as(c_int, 0), std.c.unlink(output.ptr));
    try std.testing.expectEqual(@as(c_int, 0), std.c.rmdir(root.ptr));
}

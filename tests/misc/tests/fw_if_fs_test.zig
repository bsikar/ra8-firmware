// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_fw_if_fs.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const posix_cases = @import("fw_if_fs_posix_cases_test.zig");

const k_test_disk_blocks: u32 = 1024;
const k_test_file_work: u32 = 64;
const k_test_txn_work: usize = 2048;
const k_test_fill_chunk: usize = 4096;
const k_test_fill_attempt: u32 = 256;

const k_vfs_over_bytes: usize = c.k_fw_fs_path_cap + 2;
const k_vfs_small: u32 = 32;
const k_vfs_large: u32 = 128;
const k_vfs_align: usize = 128;
const k_vfs_native: u32 = 100_000;
const k_vfs_seed: u32 = 0x100;
const k_vfs_next: u32 = 0x102;
const k_vfs_bad_mode: u32 = 0xFF;

const TestWorkspace = extern union {
    alignment: c.max_align_t,
    bytes: [k_test_txn_work]u8,
};

const ValidatorCtx = struct {
    bytes: []const u8,
    reject: bool = false,
};

const ListCtx = struct {
    count: u32 = 0,
    saw_directory: bool = false,
};

var s_disk: [@as(usize, k_test_disk_blocks) * @as(usize, c.k_ra8_io_block_size_bytes)]u8 = @splat(0);
var s_ram_state: c.ra8_io_blockdev_ram_state_t = std.mem.zeroes(c.ra8_io_blockdev_ram_state_t);
var s_blockdev: c.ra8_io_blockdev_t = std.mem.zeroes(c.ra8_io_blockdev_t);
var s_backend: c.ra8_fs_backend_t = std.mem.zeroes(c.ra8_fs_backend_t);
var s_mount: [*c]c.ra8_fs_mount_t = null;

fn internalExpectFile(fs: *const c.fw_fs_t, path: [*:0]const u8, expected: []const u8) !void {
    var file_work: TestWorkspace = .{ .bytes = @splat(0) };
    var file = std.mem.zeroes(c.fw_fs_file_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(&fs.streams, path, c.k_fw_fs_open_read, &file, &file_work.bytes, file_work.bytes.len),
    );
    var actual: [64]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expect(expected.len <= actual.len);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_read(&file, &actual, actual.len, &got));
    try std.testing.expectEqual(@as(u32, @intCast(expected.len)), got);
    try std.testing.expectEqualSlices(u8, expected, actual[0..expected.len]);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_read(&file, &actual, actual.len, &got));
    try std.testing.expectEqual(@as(u32, 0), got);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&file));
}

fn internalValidateExact(ctx: ?*anyopaque, staged: [*c]c.fw_fs_file_t) callconv(.c) c.ra8_err_t {
    const expected: *const ValidatorCtx = @ptrCast(@alignCast(ctx.?));
    if (expected.reject) {
        return c.k_ra8_err_protocol_error;
    }
    var actual: [64]u8 = @splat(0);
    var got: u32 = 0;
    if (expected.bytes.len > actual.len) {
        return c.k_ra8_err_invalid_size;
    }
    const read_err = c.fw_fs_read(staged, &actual, actual.len, &got);
    if (read_err != c.k_ra8_ok) {
        return read_err;
    }
    if (got != expected.bytes.len) {
        return c.k_ra8_err_protocol_error;
    }
    return if (std.mem.eql(u8, actual[0..got], expected.bytes)) c.k_ra8_ok else c.k_ra8_err_protocol_error;
}

fn internalCountEntry(
    ctx: ?*anyopaque,
    entry: [*c]const c.fw_fs_dirent_t,
    out_continue: [*c]bool,
) callconv(.c) c.ra8_err_t {
    const list: *ListCtx = @ptrCast(@alignCast(ctx.?));
    list.count += 1;
    if (entry.*.type == c.k_fw_fs_node_directory) {
        list.saw_directory = true;
    }
    out_continue.* = true;
    return c.k_ra8_ok;
}

fn internalStopEntry(
    ctx: ?*anyopaque,
    entry: [*c]const c.fw_fs_dirent_t,
    out_continue: [*c]bool,
) callconv(.c) c.ra8_err_t {
    const list: *ListCtx = @ptrCast(@alignCast(ctx.?));
    _ = entry;
    list.count += 1;
    out_continue.* = false;
    return c.k_ra8_ok;
}

fn internalWriteFile(fs: *const c.fw_fs_t, path: [*:0]const u8, bytes: []const u8) !void {
    var file_work: TestWorkspace = .{ .bytes = @splat(0) };
    var file = std.mem.zeroes(c.fw_fs_file_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(
            &fs.streams,
            path,
            c.k_fw_fs_open_write_truncate,
            &file,
            &file_work.bytes,
            file_work.bytes.len,
        ),
    );
    var written: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_write(&file, bytes.ptr, @intCast(bytes.len), &written),
    );
    try std.testing.expectEqual(@as(u32, @intCast(bytes.len)), written);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&file));
}

fn internalCheckPathPolicy(fs: *const c.fw_fs_t) !void {
    var stat = std.mem.zeroes(c.fw_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_fs_stat(&fs.names, "relative", &stat));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.fw_fs_stat(&fs.names, "/../escape", &stat));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.fw_fs_stat(&fs.names, "/a/./b", &stat));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_fs_stat(&fs.names, "/a//b", &stat));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_fs_stat(&fs.names, "/a/", &stat));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.fw_fs_stat(&fs.names, "/sd:/x", &stat));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.fw_fs_stat(&fs.names, "/a\\b", &stat));
}

fn internalCheckTimestamp(flags: u32, capability: u32, stamp: *const c.fw_fs_timestamp_t) !void {
    if ((flags & capability) == 0) {
        try std.testing.expect(!stamp.valid);
        try std.testing.expect(!stamp.utc_offset_valid);
        return;
    }
    try std.testing.expect(stamp.valid);
    try std.testing.expect(stamp.value.month >= 1 and stamp.value.month <= 12);
    try std.testing.expect(stamp.value.day >= 1 and stamp.value.day <= 31);
    try std.testing.expect(stamp.value.hour <= 23);
    try std.testing.expect(stamp.value.minute <= 59);
    try std.testing.expect(stamp.value.second <= 59);
    try std.testing.expect(stamp.value.nanosecond <= 999_999_999);
    try std.testing.expect(!stamp.utc_offset_valid or stamp.valid);
}

fn internalCheckNamespaceSetup(fs: *const c.fw_fs_t) !void {
    var stat = std.mem.zeroes(c.fw_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, "/", &stat));
    try std.testing.expect(stat.exists and stat.type == c.k_fw_fs_node_directory);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, "/missing", &stat));
    try std.testing.expect(!stat.exists and stat.type == c.k_fw_fs_node_none);
    try std.testing.expect(!stat.created.valid and !stat.modified.valid and !stat.accessed.valid);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.fw_fs_mkdir(&fs.names, "/absent/child"));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_mkdir(&fs.names, "/books"));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_mkdir(&fs.names, "/books/sub"));
    try std.testing.expectEqual(c.k_ra8_err_exists, c.fw_fs_mkdir(&fs.names, "/books"));
}

fn internalCheckStreamRoundtrip(fs: *const c.fw_fs_t) !void {
    const first = [_]u8{ 1, 2, 3, 4 };
    const tail = [_]u8{ 5, 6 };
    const whole = [_]u8{ 1, 2, 3, 4, 5, 6 };
    try internalWriteFile(fs, "/books/a.bin", &first);
    var file_work: TestWorkspace = .{ .bytes = @splat(0) };
    var file = std.mem.zeroes(c.fw_fs_file_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(
            &fs.streams,
            "/books/a.bin",
            c.k_fw_fs_open_append,
            &file,
            &file_work.bytes,
            file_work.bytes.len,
        ),
    );
    var written: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_write(&file, &tail, tail.len, &written));
    var offset: u64 = 0;
    var size: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_tell(&file, &offset));
    try std.testing.expectEqual(@as(u64, whole.len), offset);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_file_size(&file, &size));
    try std.testing.expectEqual(@as(u64, whole.len), size);
    const sync_err = c.fw_fs_sync(&file);
    if ((fs.caps.flags & @as(u32, c.k_fw_fs_cap_file_sync)) != 0) {
        try std.testing.expectEqual(c.k_ra8_ok, sync_err);
    } else {
        try std.testing.expectEqual(c.k_ra8_err_not_supported, sync_err);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&file));
    try internalExpectFile(fs, "/books/a.bin", &whole);
    var stat = std.mem.zeroes(c.fw_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, "/books/a.bin", &stat));
    try std.testing.expect(stat.exists and stat.type == c.k_fw_fs_node_file and stat.size_bytes == whole.len);
    try internalCheckTimestamp(fs.caps.flags, c.k_fw_fs_cap_created_time, &stat.created);
    try internalCheckTimestamp(fs.caps.flags, c.k_fw_fs_cap_modified_time, &stat.modified);
    try internalCheckTimestamp(fs.caps.flags, c.k_fw_fs_cap_accessed_time, &stat.accessed);
}

fn internalCheckNamespaceCleanup(fs: *const c.fw_fs_t) !void {
    const first = [_]u8{ 1, 2, 3, 4 };
    var list: ListCtx = .{};
    var count: u32 = 0;
    var complete: bool = true;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_listdir(&fs.names, "/books", 1, internalCountEntry, &list, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 1), count);
    try std.testing.expect(!complete);

    list = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_listdir(&fs.names, "/books", 16, internalCountEntry, &list, &count, &complete),
    );
    try std.testing.expect(complete and count >= 1 and list.saw_directory);

    list = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_listdir(&fs.names, "/books", 16, internalStopEntry, &list, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 1), count);
    try std.testing.expectEqual(@as(u32, 1), list.count);
    try std.testing.expect(!complete);

    try std.testing.expectEqual(c.k_ra8_err_not_empty, c.fw_fs_rmdir(&fs.names, "/books"));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_rename(&fs.names, "/books/a.bin", "/books/b.bin", false));
    try internalWriteFile(fs, "/books/a.bin", &first);
    try std.testing.expectEqual(c.k_ra8_err_exists, c.fw_fs_rename(&fs.names, "/books/a.bin", "/books/b.bin", false));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&fs.names, "/books/a.bin"));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&fs.names, "/books/b.bin"));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_rmdir(&fs.names, "/books/sub"));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_rmdir(&fs.names, "/books"));
}

fn internalCheckNamespaceAndStreams(fs: *const c.fw_fs_t) !void {
    try internalCheckNamespaceSetup(fs);
    try internalCheckStreamRoundtrip(fs);
    try internalCheckNamespaceCleanup(fs);
}

fn internalCheckExclusiveCreate(fs: *const c.fw_fs_t) !void {
    var work: TestWorkspace = .{ .bytes = @splat(0) };
    var file = std.mem.zeroes(c.fw_fs_file_t);
    const opened = c.fw_fs_open(
        &fs.streams,
        "/exclusive.bin",
        c.k_fw_fs_open_create_new,
        &file,
        &work.bytes,
        work.bytes.len,
    );
    if ((fs.caps.flags & @as(u32, c.k_fw_fs_cap_create_exclusive)) == 0) {
        try std.testing.expectEqual(c.k_ra8_err_not_supported, opened);
        return;
    }
    try std.testing.expectEqual(c.k_ra8_ok, opened);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&file));
    try std.testing.expectEqual(
        c.k_ra8_err_exists,
        c.fw_fs_open(
            &fs.streams,
            "/exclusive.bin",
            c.k_fw_fs_open_create_new,
            &file,
            &work.bytes,
            work.bytes.len,
        ),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&fs.names, "/exclusive.bin"));
}

fn internalCheckAtomicNoreplaceGate(fs: *const c.fw_fs_t) !void {
    var names = fs.names;
    names.caps.flags &= ~@as(u32, c.k_fw_fs_cap_atomic_noreplace);
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.fw_fs_rename(&names, "/never-source", "/never-destination", false),
    );

    var transactions = fs.transactions;
    transactions.caps.flags &= ~@as(u32, c.k_fw_fs_cap_atomic_noreplace);
    var work: TestWorkspace = .{ .bytes = @splat(0) };
    var txn = std.mem.zeroes(c.fw_fs_transaction_t);
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.fw_fs_transaction_begin(
            &transactions,
            "/never-published",
            c.k_fw_fs_txn_create_new,
            &txn,
            &work.bytes,
            work.bytes.len,
        ),
    );
}
fn internalCommitTransaction(
    fs: *const c.fw_fs_t,
    destination: [*:0]const u8,
    policy: c.fw_fs_transaction_policy_t,
    validator: *const ValidatorCtx,
) !void {
    var work: TestWorkspace = .{ .bytes = @splat(0) };
    var txn = std.mem.zeroes(c.fw_fs_transaction_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_begin(&fs.transactions, destination, policy, &txn, &work.bytes, work.bytes.len),
    );
    var written: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_write(&txn, validator.bytes.ptr, @intCast(validator.bytes.len), &written),
    );
    try std.testing.expectEqual(@as(u32, @intCast(validator.bytes.len)), written);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_validate(&txn, internalValidateExact, @constCast(validator)),
    );
    var published: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_commit(&txn, &published));
    try std.testing.expect(published);
}

fn internalCheckTransactionBackfill(fs: *const c.fw_fs_t) !void {
    const reserved = [_]u8{ 0, 0, 0, 0 };
    const offset = [_]u8{ 4, 0, 0, 0 };
    const payload = [_]u8{ 'D', 'A', 'T', 'A' };
    const expected = [_]u8{ 4, 0, 0, 0, 'D', 'A', 'T', 'A' };
    var validator: ValidatorCtx = .{ .bytes = &expected, .reject = false };
    var work: TestWorkspace = .{ .bytes = @splat(0) };
    var txn = std.mem.zeroes(c.fw_fs_transaction_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_begin(
            &fs.transactions,
            "/backfill.bin",
            c.k_fw_fs_txn_create_new,
            &txn,
            &work.bytes,
            work.bytes.len,
        ),
    );
    var written: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_write(&txn, &reserved, reserved.len, &written));
    try std.testing.expectEqual(@as(u32, reserved.len), written);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_write(&txn, &payload, payload.len, &written));
    try std.testing.expectEqual(@as(u32, payload.len), written);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_fs_transaction_seek(&txn, std.math.maxInt(u64)));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_seek(&txn, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_write(&txn, &offset, offset.len, &written));
    try std.testing.expectEqual(@as(u32, offset.len), written);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_validate(&txn, internalValidateExact, &validator));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_transaction_seek(&txn, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_transaction_write(&txn, &payload, payload.len, &written));
    var published: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_commit(&txn, &published));
    try std.testing.expect(published);
    try internalExpectFile(fs, "/backfill.bin", &expected);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&fs.names, "/backfill.bin"));
}

fn internalCheckTransactionDestinationRace(fs: *const c.fw_fs_t) !void {
    const staged = [_]u8{ 's', 't', 'a', 'g', 'e' };
    const competitor = [_]u8{ 'w', 'i', 'n' };
    var validator: ValidatorCtx = .{ .bytes = &staged, .reject = false };
    var work: TestWorkspace = .{ .bytes = @splat(0) };
    var txn = std.mem.zeroes(c.fw_fs_transaction_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_begin(
            &fs.transactions,
            "/race.bin",
            c.k_fw_fs_txn_create_new,
            &txn,
            &work.bytes,
            work.bytes.len,
        ),
    );
    var written: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_write(&txn, &staged, staged.len, &written));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_validate(&txn, internalValidateExact, &validator));
    try internalWriteFile(fs, "/race.bin", &competitor);
    var published: bool = true;
    try std.testing.expectEqual(c.k_ra8_err_exists, c.fw_fs_transaction_commit(&txn, &published));
    try std.testing.expect(!published);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_abort(&txn));
    try internalExpectFile(fs, "/race.bin", &competitor);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&fs.names, "/race.bin"));
}

fn internalCheckTransactionAbortCycle(fs: *const c.fw_fs_t) !void {
    const good = [_]u8{ 'g', 'o', 'o', 'd' };
    const good_validator: ValidatorCtx = .{ .bytes = &good, .reject = false };
    try internalCommitTransaction(fs, "/artifact.bin", c.k_fw_fs_txn_create_new, &good_validator);
    try internalExpectFile(fs, "/artifact.bin", &good);

    var work: TestWorkspace = .{ .bytes = @splat(0) };
    var txn = std.mem.zeroes(c.fw_fs_transaction_t);
    try std.testing.expectEqual(
        c.k_ra8_err_exists,
        c.fw_fs_transaction_begin(
            &fs.transactions,
            "/artifact.bin",
            c.k_fw_fs_txn_create_new,
            &txn,
            &work.bytes,
            work.bytes.len,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_begin(
            &fs.transactions,
            "/abort.bin",
            c.k_fw_fs_txn_create_new,
            &txn,
            &work.bytes,
            work.bytes.len,
        ),
    );
    var written: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_write(&txn, &good, good.len, &written));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_abort(&txn));
    var stat = std.mem.zeroes(c.fw_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, "/abort.bin", &stat));
    try std.testing.expect(!stat.exists);
}

fn internalCheckTransactionReplace(fs: *const c.fw_fs_t) !void {
    const old = [_]u8{ 'o', 'l', 'd' };
    const newer = [_]u8{ 'n', 'e', 'w' };
    var work: TestWorkspace = .{ .bytes = @splat(0) };
    var txn = std.mem.zeroes(c.fw_fs_transaction_t);
    var written: u32 = 0;
    try internalWriteFile(fs, "/keep.bin", &old);
    if ((fs.caps.flags & @as(u32, c.k_fw_fs_cap_atomic_replace)) != 0) {
        var reject: ValidatorCtx = .{ .bytes = &newer, .reject = true };
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.fw_fs_transaction_begin(
                &fs.transactions,
                "/keep.bin",
                c.k_fw_fs_txn_replace_atomic,
                &txn,
                &work.bytes,
                work.bytes.len,
            ),
        );
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_write(&txn, &newer, newer.len, &written));
        try std.testing.expectEqual(
            c.k_ra8_err_protocol_error,
            c.fw_fs_transaction_validate(&txn, internalValidateExact, &reject),
        );
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_abort(&txn));
        try internalExpectFile(fs, "/keep.bin", &old);
        const replacement: ValidatorCtx = .{ .bytes = &newer, .reject = false };
        try internalCommitTransaction(fs, "/keep.bin", c.k_fw_fs_txn_replace_atomic, &replacement);
        try internalExpectFile(fs, "/keep.bin", &newer);
    } else {
        try std.testing.expectEqual(
            c.k_ra8_err_not_supported,
            c.fw_fs_transaction_begin(
                &fs.transactions,
                "/keep.bin",
                c.k_fw_fs_txn_replace_atomic,
                &txn,
                &work.bytes,
                work.bytes.len,
            ),
        );
        try internalExpectFile(fs, "/keep.bin", &old);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&fs.names, "/keep.bin"));
}

fn internalCheckTransactions(fs: *const c.fw_fs_t) !void {
    try internalCheckTransactionAbortCycle(fs);
    try internalCheckTransactionReplace(fs);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&fs.names, "/artifact.bin"));
    try internalCheckTransactionBackfill(fs);
    try internalCheckTransactionDestinationRace(fs);
}

fn internalRunConformance(fs: *const c.fw_fs_t) !void {
    var caps = std.mem.zeroes(c.fw_fs_caps_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_get_caps(fs, &caps));
    try std.testing.expect((caps.flags & @as(u32, c.k_fw_fs_cap_namespace)) != 0);
    try std.testing.expect((caps.flags & @as(u32, c.k_fw_fs_cap_stream)) != 0);
    try std.testing.expect((caps.flags & @as(u32, c.k_fw_fs_cap_atomic_noreplace)) != 0);
    try std.testing.expect(caps.file_workspace_bytes <= k_test_file_work);
    try std.testing.expect(caps.transaction_workspace_bytes <= k_test_txn_work);
    try std.testing.expect(caps.file_workspace_align != 0);
    try std.testing.expect((caps.file_workspace_align & (caps.file_workspace_align - 1)) == 0);
    try std.testing.expect(caps.transaction_workspace_align != 0);
    try std.testing.expect((caps.transaction_workspace_align & (caps.transaction_workspace_align - 1)) == 0);
    var space = std.mem.zeroes(c.fw_fs_space_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_space(&fs.names, &space));
    try std.testing.expect(space.total_bytes > 0 and space.free_bytes <= space.total_bytes);
    try internalCheckPathPolicy(fs);
    try internalCheckNamespaceAndStreams(fs);
    c.fw_if_fs_test_directory_cursors(fs);
    try internalCheckExclusiveCreate(fs);
    try internalCheckAtomicNoreplaceGate(fs);
    try internalCheckTransactions(fs);
}

fn internalCheckVfsFullMedia(fs: *const c.fw_fs_t) !void {
    var chunk: [k_test_fill_chunk]u8 = @splat(0);
    chunk[0] = 0xA5;
    var work: TestWorkspace = .{ .bytes = @splat(0) };
    var txn = std.mem.zeroes(c.fw_fs_transaction_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_begin(
            &fs.transactions,
            "/full.bin",
            c.k_fw_fs_txn_create_new,
            &txn,
            &work.bytes,
            work.bytes.len,
        ),
    );
    var result: c.ra8_err_t = c.k_ra8_ok;
    var attempts: u32 = 0;
    while (attempts < k_test_fill_attempt) : (attempts += 1) {
        var written: u32 = 0;
        result = c.fw_fs_transaction_write(&txn, &chunk, chunk.len, &written);
        if (result != c.k_ra8_ok) {
            try std.testing.expectEqual(@as(u32, 0), written);
            break;
        }
        try std.testing.expectEqual(@as(u32, chunk.len), written);
    }
    try std.testing.expect(attempts < k_test_fill_attempt);
    try std.testing.expect(result != c.k_ra8_ok);
    _ = c.fw_fs_transaction_abort(&txn);
    var stat = std.mem.zeroes(c.fw_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, "/full.bin", &stat));
    try std.testing.expect(!stat.exists);
}

fn internalCheckVfsPathGuards(fs: *const c.fw_fs_t, over: [*:0]const u8) !void {
    const ns = fs.names.iface.?;
    const st = fs.streams.iface.?;
    const ctx = fs.names.ctx;
    var bad: c.fw_fs_ra8_vfs_state_t = @as(*const c.fw_fs_ra8_vfs_state_t, @ptrCast(@alignCast(ctx.?))).*;
    var work: TestWorkspace align(k_vfs_align) = .{ .bytes = @splat(0) };
    var stat = std.mem.zeroes(c.fw_fs_stat_t);
    var space = std.mem.zeroes(c.fw_fs_space_t);
    var list: ListCtx = .{};
    var value = std.mem.zeroes(c.fw_fs_dirent_value_t);
    var count: u32 = 0;
    var complete: bool = false;
    var present: bool = false;

    @memset(&bad.mount_name, 'x');
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, ns.*.stat.?(&bad, "/x", &stat));
    @memset(&bad.mount_name, 0);
    @memcpy(bad.mount_name[0.."absent".len], "absent");
    try std.testing.expectEqual(c.k_ra8_err_not_found, ns.*.stat.?(&bad, "/x", &stat));
    try std.testing.expectEqual(c.k_ra8_err_not_found, ns.*.space.?(&bad, &space));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, ns.*.stat.?(ctx, over, &stat));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, ns.*.mkdir.?(ctx, over));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, ns.*.rename.?(ctx, "/a", "/b", true));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, ns.*.rename.?(ctx, over, "/b", false));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, ns.*.rename.?(ctx, "/a", over, false));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        ns.*.listdir.?(ctx, over, 1, internalCountEntry, &list, &count, &complete),
    );
    try std.testing.expectEqual(c.k_ra8_err_no_mem, st.*.open.?(ctx, "/x", c.k_fw_fs_open_read, &work.bytes, 1));
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        st.*.open.?(ctx, "/x", k_vfs_bad_mode, &work.bytes, k_vfs_small),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        st.*.open.?(ctx, over, c.k_fw_fs_open_read, &work.bytes, k_vfs_small),
    );
    try std.testing.expectEqual(c.k_ra8_err_no_mem, ns.*.dir_open.?(ctx, "/", &work.bytes, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, ns.*.dir_open.?(ctx, over, &work.bytes, k_vfs_large));
    bad.directory_workspace_align = @intCast(k_vfs_align);
    try std.testing.expectEqual(c.k_ra8_err_no_mem, ns.*.dir_open.?(&bad, "/", &work.bytes[1], k_vfs_small));
    bad.directory_workspace_bytes = k_vfs_native;
    try std.testing.expectEqual(c.k_ra8_err_no_mem, ns.*.dir_open.?(&bad, "/", &work.bytes, k_vfs_large));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, ns.*.dir_next.?(ctx, &work.bytes, &value, &present));
}

fn internalCheckVfsTransactionGuards(fs: *const c.fw_fs_t, over: [*:0]const u8) !void {
    const tx = fs.transactions.iface.?;
    const ctx = fs.transactions.ctx;
    const state: *c.fw_fs_ra8_vfs_state_t = @ptrCast(@alignCast(ctx.?));

    const seed = [_]u8{ 's', 'e', 'e', 'd' };
    var reject: ValidatorCtx = .{ .bytes = &seed, .reject = true };
    var work: TestWorkspace = .{ .bytes = @splat(0) };
    var written: u32 = 0;
    var published: bool = false;

    try std.testing.expectEqual(c.k_ra8_err_no_mem, tx.*.begin.?(ctx, &work.bytes, 1, "/x", c.k_fw_fs_txn_create_new));
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        tx.*.begin.?(ctx, &work.bytes, k_test_txn_work, "/x", c.k_fw_fs_txn_replace_atomic),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        tx.*.begin.?(ctx, &work.bytes, k_test_txn_work, over, c.k_fw_fs_txn_create_new),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, tx.*.write.?(ctx, &work.bytes, &seed, 1, &written));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, tx.*.seek.?(ctx, &work.bytes, 0));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        tx.*.validate.?(ctx, &work.bytes, internalValidateExact, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        tx.*.begin.?(ctx, &work.bytes, k_test_txn_work, "/g.bin", c.k_fw_fs_txn_create_new),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, tx.*.commit.?(ctx, &work.bytes, &published));
    try std.testing.expect(!published);
    try std.testing.expectEqual(c.k_ra8_ok, tx.*.abort.?(ctx, &work.bytes));
    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        tx.*.begin.?(ctx, &work.bytes, k_test_txn_work, "/no/x.bin", c.k_fw_fs_txn_create_new),
    );

    state.transaction_id = k_vfs_seed;
    try internalWriteFile(fs, "/TX000101.TMP", &seed);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        tx.*.begin.?(ctx, &work.bytes, k_test_txn_work, "/c.bin", c.k_fw_fs_txn_create_new),
    );
    try std.testing.expectEqual(k_vfs_next, state.transaction_id);
    try std.testing.expectEqual(c.k_ra8_ok, tx.*.abort.?(ctx, &work.bytes));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&fs.names, "/TX000101.TMP"));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        tx.*.begin.?(ctx, &work.bytes, k_test_txn_work, "/r.bin", c.k_fw_fs_txn_create_new),
    );
    try std.testing.expectEqual(c.k_ra8_ok, tx.*.write.?(ctx, &work.bytes, &seed, seed.len, &written));
    try std.testing.expectEqual(@as(u32, seed.len), written);
    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        tx.*.validate.?(ctx, &work.bytes, internalValidateExact, &reject),
    );
    try std.testing.expectEqual(c.k_ra8_ok, tx.*.abort.?(ctx, &work.bytes));
}

fn internalCheckVfsAdapterGuards(fs: *const c.fw_fs_t) !void {
    var over: [k_vfs_over_bytes - 1:0]u8 = @splat('a');
    over[0] = '/';
    try internalCheckVfsPathGuards(fs, &over);
    try internalCheckVfsTransactionGuards(fs, &over);
}

test "fw_if_fs POSIX conformance" {
    var root: [32:0]u8 = @splat(0);
    const tmpl = "/tmp/fw_fs_port_XXXXXX";
    @memcpy(root[0..tmpl.len], tmpl);
    try std.testing.expect(c.mkdtemp(&root) != null);
    defer _ = c.rmdir(&root);

    var fs = std.mem.zeroes(c.fw_fs_t);
    var state = std.mem.zeroes(c.fw_fs_posix_state_t);
    state.root_fd = -1;
    const cfg: c.fw_fs_posix_cfg_t = .{ .root_path = &root, .removable_media = false };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_posix_init(&fs, &state, &cfg));
    defer _ = c.fw_fs_posix_deinit(&state);

    c.ra8_test_fw_if_fs_check_contract_guards(&fs);
    try internalRunConformance(&fs);
    try posix_cases.runCases(&fs, &state, &root);
}

test "fw_if_fs RAM/FAT/VFS conformance" {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_blockdev_ram_init(&s_blockdev, &s_ram_state, &s_disk, k_test_disk_blocks, false),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_as_fs_backend(&s_blockdev, &s_backend));
    const format: c.ra8_fs_format_opts_t = .{
        .type = c.k_ra8_fs_type_fat12,
        .label = "PORT",
        .sectors_per_cluster = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &format));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &s_mount));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount("ram", s_mount));

    var fs = std.mem.zeroes(c.fw_fs_t);
    var state = std.mem.zeroes(c.fw_fs_ra8_vfs_state_t);
    const cfg: c.fw_fs_ra8_vfs_cfg_t = .{
        .mount_name = "ram",
        .mount = s_mount,
        .removable_media = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_ra8_vfs_init(&fs, &state, &cfg));
    try internalRunConformance(&fs);
    try internalCheckVfsFullMedia(&fs);
    try internalCheckVfsAdapterGuards(&fs);
    c.ra8_test_fw_if_fs_vfs_init_guards(s_mount);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_unmount("ram"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(s_mount));
    s_mount = null;
}

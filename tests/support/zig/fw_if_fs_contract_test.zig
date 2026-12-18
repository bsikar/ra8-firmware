// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Fault vectors for portable filesystem facade output contracts, plus the
//! firmware VFS adapter's init/lifecycle guard vector.

const std = @import("std");
const c = @import("support_test_compat");

const ContractResults = struct {
    stat: c.fw_fs_stat_t = .{},
    space: c.fw_fs_space_t = .{},
    space_status: c.ra8_err_t = 0,
    commit_status: c.ra8_err_t = 0,
    commit_published: bool = false,
};

fn assertCond(ok: bool, msg: []const u8) void {
    if (!ok) {
        std.debug.print("fw_if_fs_contract_test assertion failed: {s}\n", .{msg});
        std.process.exit(1);
    }
}

fn assertEq(expected: anytype, actual: anytype, msg: []const u8) void {
    if (expected != actual) {
        std.debug.print("fw_if_fs_contract_test assertion failed ({s}): expected={}, actual={}\n", .{ msg, expected, actual });
        std.process.exit(1);
    }
}

fn internalContractStat(ctx: ?*anyopaque, path: [*c]const u8, out: [*c]c.fw_fs_stat_t) callconv(.c) c.ra8_err_t {
    _ = path;
    const results: *const ContractResults = @ptrCast(@alignCast(ctx.?));
    out.* = results.stat;
    return c.k_ra8_ok;
}

fn internalContractList(
    ctx: ?*anyopaque,
    path: [*c]const u8,
    max_entries: u32,
    callback: c.fw_fs_list_fn_t,
    callback_ctx: ?*anyopaque,
    out_count: [*c]u32,
    out_complete: [*c]bool,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = path;
    _ = callback;
    _ = callback_ctx;
    out_count.* = max_entries + 1;
    out_complete.* = true;
    return c.k_ra8_ok;
}

fn internalContractEntry(ctx: ?*anyopaque, entry: [*c]const c.fw_fs_dirent_t, out_continue: [*c]bool) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = entry;
    out_continue.* = true;
    return c.k_ra8_ok;
}

fn internalContractSpace(ctx: ?*anyopaque, out: [*c]c.fw_fs_space_t) callconv(.c) c.ra8_err_t {
    const results: *const ContractResults = @ptrCast(@alignCast(ctx.?));
    out.* = results.space;
    return results.space_status;
}

fn internalContractRead(ctx: ?*anyopaque, file_state: ?*anyopaque, dst: [*c]u8, cap: u32, out_read: [*c]u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = file_state;
    _ = dst;
    out_read.* = cap + 1;
    return c.k_ra8_ok;
}

fn internalContractWrite(ctx: ?*anyopaque, state: ?*anyopaque, source: [*c]const u8, length: u32, out_written: [*c]u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = state;
    _ = source;
    out_written.* = length + 1;
    return c.k_ra8_ok;
}

fn internalContractU64Error(ctx: ?*anyopaque, state: ?*anyopaque, out: [*c]u64) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = state;
    _ = out;
    return c.k_ra8_fail;
}

fn internalContractCommit(ctx: ?*anyopaque, state: ?*anyopaque, out_published: [*c]bool) callconv(.c) c.ra8_err_t {
    _ = state;
    const results: *const ContractResults = @ptrCast(@alignCast(ctx.?));
    out_published.* = results.commit_published;
    return results.commit_status;
}

fn internalContractAbort(ctx: ?*anyopaque, state: ?*anyopaque) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = state;
    return c.k_ra8_ok;
}

fn internalExpectInterfaceRejection(
    fs: *const c.fw_fs_t,
    names: ?*const c.fw_fs_namespace_iface_t,
    streams: ?*const c.fw_fs_stream_iface_t,
    transactions: ?*const c.fw_fs_transaction_iface_t,
) void {
    var bound: c.fw_fs_t = .{};
    assertEq(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_bind(&bound, names, streams, transactions, @ptrCast(@constCast(fs)), &fs.caps),
        "fw_fs_bind rejection",
    );
}

fn internalCheckRequiredNamespaceDirOps(fs: *const c.fw_fs_t) void {
    inline for (.{ "stat", "listdir", "dir_open", "dir_next", "dir_close" }) |field_name| {
        var names = fs.names.iface.*;
        @field(names, field_name) = null;
        internalExpectInterfaceRejection(fs, &names, fs.streams.iface, fs.transactions.iface);
    }
}

fn internalCheckRequiredNamespacePathOps(fs: *const c.fw_fs_t) void {
    inline for (.{ "mkdir", "unlink", "rmdir", "rename" }) |field_name| {
        var names = fs.names.iface.*;
        @field(names, field_name) = null;
        internalExpectInterfaceRejection(fs, &names, fs.streams.iface, fs.transactions.iface);
    }
}

fn internalCheckRequiredNamespace(fs: *const c.fw_fs_t) void {
    internalCheckRequiredNamespaceDirOps(fs);
    internalCheckRequiredNamespacePathOps(fs);
}

fn internalCheckRequiredStreams(fs: *const c.fw_fs_t) void {
    inline for (.{ "open", "read", "write", "close", "seek", "tell", "size" }) |field_name| {
        var streams = fs.streams.iface.*;
        @field(streams, field_name) = null;
        internalExpectInterfaceRejection(fs, fs.names.iface, &streams, fs.transactions.iface);
    }
}

fn internalCheckRequiredTransactions(fs: *const c.fw_fs_t) void {
    inline for (.{ "begin", "write", "seek", "validate", "commit", "abort" }) |field_name| {
        var transactions = fs.transactions.iface.*;
        @field(transactions, field_name) = null;
        internalExpectInterfaceRejection(fs, fs.names.iface, fs.streams.iface, &transactions);
    }
}

fn internalCheckBindNullTuples(fs: *const c.fw_fs_t) void {
    var bound: c.fw_fs_t = .{};
    const fs_mut: *anyopaque = @ptrCast(@constCast(fs));
    assertEq(c.k_ra8_ok, c.fw_fs_bind(&bound, fs.names.iface, fs.streams.iface, fs.transactions.iface, fs_mut, &fs.caps), "bind ok");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_bind(null, fs.names.iface, fs.streams.iface, fs.transactions.iface, fs_mut, &fs.caps), "bind null fs");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_bind(&bound, null, fs.streams.iface, fs.transactions.iface, fs_mut, &fs.caps), "bind null names");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_bind(&bound, fs.names.iface, null, fs.transactions.iface, fs_mut, &fs.caps), "bind null streams");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_bind(&bound, fs.names.iface, fs.streams.iface, fs.transactions.iface, null, &fs.caps), "bind null ctx");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_bind(&bound, fs.names.iface, fs.streams.iface, fs.transactions.iface, fs_mut, null), "bind null caps");
}

fn internalCheckBindCapabilities(fs: *const c.fw_fs_t) void {
    var names = fs.names.iface.*;
    var streams = fs.streams.iface.*;
    var caps = fs.caps;
    var bound: c.fw_fs_t = .{};
    const fs_mut: *anyopaque = @ptrCast(@constCast(fs));
    caps.flags &= ~(@as(u32, c.k_fw_fs_cap_space_query) | c.k_fw_fs_cap_file_sync | c.k_fw_fs_cap_durable_file_sync | c.k_fw_fs_cap_transactions);
    names.space = null;
    streams.sync = null;
    assertEq(c.k_ra8_ok, c.fw_fs_bind(&bound, &names, &streams, null, fs_mut, &caps), "cap minimal ok");
    caps.flags |= c.k_fw_fs_cap_space_query;
    assertEq(c.k_ra8_err_invalid_arg, c.fw_fs_bind(&bound, &names, &streams, null, fs_mut, &caps), "cap space mismatch");
    caps.flags &= ~@as(u32, c.k_fw_fs_cap_space_query);
    caps.flags |= c.k_fw_fs_cap_transactions;
    assertEq(c.k_ra8_err_invalid_arg, c.fw_fs_bind(&bound, &names, &streams, null, fs_mut, &caps), "cap txn mismatch");
    caps.flags &= ~@as(u32, c.k_fw_fs_cap_transactions);
    caps.flags |= c.k_fw_fs_cap_durable_file_sync;
    assertEq(c.k_ra8_err_invalid_arg, c.fw_fs_bind(&bound, &names, &streams, null, fs_mut, &caps), "cap durable mismatch");
    streams.sync = fs.streams.iface.*.sync;
    caps.flags |= c.k_fw_fs_cap_file_sync;
    assertEq(c.k_ra8_ok, c.fw_fs_bind(&bound, &names, &streams, null, fs_mut, &caps), "cap sync ok");

    caps = fs.caps;
    caps.directory_workspace_bytes = 0;
    assertEq(c.k_ra8_err_invalid_arg, c.fw_fs_bind(&bound, fs.names.iface, fs.streams.iface, fs.transactions.iface, fs_mut, &caps), "dir work 0");
    caps = fs.caps;
    caps.max_open_directories = 0;
    assertEq(c.k_ra8_err_invalid_arg, c.fw_fs_bind(&bound, fs.names.iface, fs.streams.iface, fs.transactions.iface, fs_mut, &caps), "max open dirs 0");
    caps = fs.caps;
    caps.directory_workspace_align = 3;
    assertEq(c.k_ra8_err_invalid_arg, c.fw_fs_bind(&bound, fs.names.iface, fs.streams.iface, fs.transactions.iface, fs_mut, &caps), "dir align 3");
}

fn internalCheckOptionalContracts(fs: *const c.fw_fs_t) void {
    const names = fs.names.iface.*;
    var streams = fs.streams.iface.*;
    var optional_caps = fs.caps;
    const fs_mut: *anyopaque = @ptrCast(@constCast(fs));
    optional_caps.flags &= ~(@as(u32, c.k_fw_fs_cap_file_sync) | c.k_fw_fs_cap_durable_file_sync | c.k_fw_fs_cap_transactions);
    streams.sync = null;
    var bound: c.fw_fs_t = .{};
    assertEq(c.k_ra8_ok, c.fw_fs_bind(&bound, &names, &streams, null, fs_mut, &optional_caps), "opt bind ok");
    var file: c.fw_fs_file_t = .{ .iface = &streams, .ctx = fs_mut, .state = &bound, .is_open = true };
    assertEq(c.k_ra8_err_not_supported, c.fw_fs_sync(&file), "sync not supported");
    var transaction_work: u8 = 0;
    var transaction: c.fw_fs_transaction_t = .{};
    assertEq(
        c.k_ra8_err_not_supported,
        c.fw_fs_transaction_begin(&bound.transactions, "/artifact", c.k_fw_fs_txn_create_new, &transaction, &transaction_work, @sizeOf(@TypeOf(transaction_work))),
        "txn not supported",
    );

    var dishonest_caps = optional_caps;
    dishonest_caps.flags |= c.k_fw_fs_cap_file_sync;
    assertEq(c.k_ra8_err_invalid_arg, c.fw_fs_bind(&bound, &names, &streams, null, fs_mut, &dishonest_caps), "dishonest file_sync");
    dishonest_caps.flags &= ~@as(u32, c.k_fw_fs_cap_file_sync);
    dishonest_caps.flags |= c.k_fw_fs_cap_durable_file_sync;
    assertEq(c.k_ra8_err_invalid_arg, c.fw_fs_bind(&bound, &names, &streams, null, fs_mut, &dishonest_caps), "dishonest durable");
}

fn internalCheckPublicNullTuples(fs: *const c.fw_fs_t) void {
    const fs_mut: *anyopaque = @ptrCast(@constCast(fs));
    var caps: c.fw_fs_caps_t = .{};
    assertEq(c.k_ra8_ok, c.fw_fs_get_caps(fs, &caps), "get_caps ok");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_get_caps(null, &caps), "get_caps null fs");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_get_caps(fs, null), "get_caps null out");

    var file: c.fw_fs_file_t = .{};
    var byte: u8 = 0;
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_open(null, "/unused", c.k_fw_fs_open_read, &file, &byte, 1), "open null streams");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_open(&fs.streams, "/unused", c.k_fw_fs_open_read, null, &byte, 1), "open null file");

    var streams = fs.streams.iface.*;
    streams.read = &internalContractRead;
    streams.write = &internalContractWrite;
    file = .{ .iface = &streams, .ctx = fs_mut, .state = &byte, .is_open = true };
    var count: u32 = 0;
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_read(&file, null, 1, &count), "read null dst");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_read(&file, &byte, 1, null), "read null out");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_write(&file, null, 1, &count), "write null src");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_write(&file, &byte, 1, null), "write null out");

    var transaction: c.fw_fs_transaction_t = .{};
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_transaction_begin(null, "/unused", c.k_fw_fs_txn_create_new, &transaction, &byte, 1), "txn begin null txns");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_transaction_begin(&fs.transactions, "/unused", c.k_fw_fs_txn_create_new, null, &byte, 1), "txn begin null out");
    var transactions = fs.transactions.iface.*;
    transactions.write = &internalContractWrite;
    transaction = .{ .iface = &transactions, .ctx = fs_mut, .state = &byte, .active = true };
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_transaction_write(&transaction, null, 1, &count), "txn write null src");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_transaction_write(&transaction, &byte, 1, null), "txn write null out");
}

fn internalCheckStatContracts(fs: *const c.fw_fs_t) void {
    const Case = struct {
        stat: c.fw_fs_stat_t,
        expected: c.ra8_err_t,
    };
    const cases = [_]Case{
        .{ .stat = .{ .exists = false, .type = c.k_fw_fs_node_none, .size_bytes = 0 }, .expected = c.k_ra8_ok },
        .{ .stat = .{ .exists = true, .type = c.k_fw_fs_node_file, .size_bytes = 1 }, .expected = c.k_ra8_ok },
        .{ .stat = .{ .exists = true, .type = c.k_fw_fs_node_directory, .size_bytes = 0 }, .expected = c.k_ra8_ok },
        .{ .stat = .{ .exists = false, .type = c.k_fw_fs_node_file, .size_bytes = 0 }, .expected = c.k_ra8_err_invalid_state },
        .{ .stat = .{ .exists = false, .type = c.k_fw_fs_node_none, .size_bytes = 1 }, .expected = c.k_ra8_err_invalid_state },
        .{ .stat = .{ .exists = true, .type = c.k_fw_fs_node_none, .size_bytes = 0 }, .expected = c.k_ra8_err_invalid_state },
        .{ .stat = .{ .exists = true, .type = c.k_fw_fs_node_directory, .size_bytes = 1 }, .expected = c.k_ra8_err_invalid_state },
        .{ .stat = .{ .exists = true, .type = std.math.maxInt(u8), .size_bytes = 0 }, .expected = c.k_ra8_err_invalid_state },
    };
    var names = fs.names.iface.*;
    names.stat = &internalContractStat;
    var results: ContractResults = .{};
    const port: c.fw_fs_namespace_t = .{ .iface = &names, .ctx = &results, .caps = fs.caps };
    for (cases) |tc| {
        results.stat = tc.stat;
        var output: c.fw_fs_stat_t = .{};
        assertEq(tc.expected, c.fw_fs_stat(&port, "/case", &output), "stat contract");
        if (tc.expected != c.k_ra8_ok) {
            assertCond(!output.exists and output.type == c.k_fw_fs_node_none and output.size_bytes == 0, "stat cleared");
        }
    }
}

fn internalCheckNamespaceDecisions(fs: *const c.fw_fs_t) void {
    var count: u32 = 0;
    var complete = false;
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_listdir(&fs.names, "/", 1, null, null, &count, &complete), "listdir null cb");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_listdir(&fs.names, "/", 1, &internalContractEntry, null, null, &complete), "listdir null count");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_listdir(&fs.names, "/", 1, &internalContractEntry, null, &count, null), "listdir null complete");
    assertEq(c.k_ra8_err_access_denied, c.fw_fs_rename(&fs.names, "/", "/unused", false), "rename root src");
    assertEq(c.k_ra8_err_access_denied, c.fw_fs_rename(&fs.names, "/unused", "/", false), "rename root dst");

    var names = fs.names.iface.*;
    names.space = &internalContractSpace;
    var results: ContractResults = .{};
    var port: c.fw_fs_namespace_t = .{ .iface = &names, .ctx = &results, .caps = fs.caps };
    port.caps.flags |= c.k_fw_fs_cap_space_query;
    const valid: c.fw_fs_space_t = .{ .total_bytes = 10, .free_bytes = 4, .used_bytes = 6 };
    results = .{ .space = valid, .space_status = c.k_ra8_ok };
    var output: c.fw_fs_space_t = .{};
    assertEq(c.k_ra8_ok, c.fw_fs_space(&port, &output), "space ok");
    results = .{ .space = .{ .total_bytes = 10, .free_bytes = 11 }, .space_status = c.k_ra8_fail };
    assertEq(c.k_ra8_fail, c.fw_fs_space(&port, &output), "space fail");
    results.space_status = c.k_ra8_ok;
    assertEq(c.k_ra8_err_invalid_state, c.fw_fs_space(&port, &output), "space free>total");
    results.space = .{ .total_bytes = 10, .used_bytes = 11 };
    assertEq(c.k_ra8_err_invalid_state, c.fw_fs_space(&port, &output), "space used>total");
}

fn internalCheckNamespaceContracts(fs: *const c.fw_fs_t) void {
    var names = fs.names.iface.*;
    names.stat = &internalContractStat;
    names.listdir = &internalContractList;
    names.space = &internalContractSpace;
    var results: ContractResults = .{
        .stat = .{ .exists = false, .type = c.k_fw_fs_node_file, .size_bytes = 1 },
        .space = .{ .total_bytes = 10, .free_bytes = 11, .used_bytes = 0 },
        .space_status = c.k_ra8_ok,
    };
    const ns_port: c.fw_fs_namespace_t = .{ .iface = &names, .ctx = &results, .caps = fs.caps };
    var stat: c.fw_fs_stat_t = .{};
    assertEq(c.k_ra8_err_invalid_state, c.fw_fs_stat(&ns_port, "/bad", &stat), "bad stat");
    assertCond(!stat.exists and stat.type == c.k_fw_fs_node_none and stat.size_bytes == 0, "bad stat cleared");
    var count: u32 = std.math.maxInt(u8);
    var complete = true;
    assertEq(c.k_ra8_err_invalid_state, c.fw_fs_listdir(&ns_port, "/", 1, &internalContractEntry, null, &count, &complete), "bad listdir");
    assertEq(@as(u32, 0), count, "bad listdir count");
    assertCond(!complete, "bad listdir complete");
    var space: c.fw_fs_space_t = .{};
    assertEq(c.k_ra8_err_invalid_state, c.fw_fs_space(&ns_port, &space), "bad space");
    assertCond(space.total_bytes == 0 and space.free_bytes == 0 and space.used_bytes == 0, "bad space cleared");
}

fn internalCheckStreamTransferContracts(fs: *const c.fw_fs_t) void {
    var streams = fs.streams.iface.*;
    streams.read = &internalContractRead;
    streams.write = &internalContractWrite;
    streams.tell = &internalContractU64Error;
    streams.size = &internalContractU64Error;
    var bound: c.fw_fs_t = .{};
    var file: c.fw_fs_file_t = .{ .iface = &streams, .ctx = @ptrCast(@constCast(fs)), .state = &bound, .is_open = true };
    var byte: u8 = 0;
    var transferred: u32 = std.math.maxInt(u8);
    assertEq(c.k_ra8_err_invalid_state, c.fw_fs_read(&file, &byte, 1, &transferred), "bad read count");
    assertEq(@as(u32, 0), transferred, "bad read count cleared");
    assertEq(c.k_ra8_err_invalid_state, c.fw_fs_write(&file, &byte, 1, &transferred), "bad write count");
    assertEq(@as(u32, 0), transferred, "bad write count cleared");
    var scalar: u64 = std.math.maxInt(u64);
    assertEq(c.k_ra8_fail, c.fw_fs_tell(&file, &scalar), "tell fail");
    assertEq(@as(u64, 0), scalar, "tell cleared");
    scalar = std.math.maxInt(u64);
    assertEq(c.k_ra8_fail, c.fw_fs_file_size(&file, &scalar), "size fail");
    assertEq(@as(u64, 0), scalar, "size cleared");
}

fn internalCheckTransactionContracts(fs: *const c.fw_fs_t) void {
    var transactions = fs.transactions.iface.*;
    transactions.write = &internalContractWrite;
    transactions.commit = &internalContractCommit;
    transactions.abort = &internalContractAbort;
    var bound: c.fw_fs_t = .{};
    var byte: u8 = 0;
    var transferred: u32 = std.math.maxInt(u8);
    var results: ContractResults = .{ .commit_status = c.k_ra8_ok, .commit_published = false };
    var transaction: c.fw_fs_transaction_t = .{
        .iface = &transactions,
        .ctx = &results,
        .state = &bound,
        .active = true,
        .validated = false,
    };
    assertEq(c.k_ra8_err_invalid_state, c.fw_fs_transaction_write(&transaction, &byte, 1, &transferred), "txn bad write");
    assertEq(@as(u32, 0), transferred, "txn bad write cleared");
    transaction.validated = true;
    var published = true;
    assertEq(c.k_ra8_err_invalid_state, c.fw_fs_transaction_commit(&transaction, &published), "txn bad commit");
    assertCond(!published, "txn bad commit published");
    assertCond(transaction.active and transaction.validated, "txn still active");
    assertEq(c.k_ra8_ok, c.fw_fs_transaction_abort(&transaction), "txn abort");
    assertCond(!transaction.active and !transaction.validated, "txn aborted");

    results = .{ .commit_status = c.k_ra8_fail, .commit_published = false };
    transaction = .{
        .iface = &transactions,
        .ctx = &results,
        .state = &bound,
        .active = true,
        .validated = true,
    };
    assertEq(c.k_ra8_fail, c.fw_fs_transaction_commit(&transaction, &published), "txn fail commit");
    assertCond(transaction.active and transaction.validated and !published, "txn fail state");
    results.commit_status = c.k_ra8_ok;
    results.commit_published = true;
    assertEq(c.k_ra8_ok, c.fw_fs_transaction_commit(&transaction, &published), "txn ok commit");
    assertCond(!transaction.active and !transaction.validated and published, "txn ok state");
}

fn internalCheckStreamContracts(fs: *const c.fw_fs_t) void {
    internalCheckStreamTransferContracts(fs);
    internalCheckTransactionContracts(fs);
}

export fn ra8_test_fw_if_fs_check_contract_guards(fs: *const c.fw_fs_t) callconv(.c) void {
    internalCheckRequiredNamespace(fs);
    internalCheckRequiredStreams(fs);
    internalCheckRequiredTransactions(fs);
    internalCheckBindNullTuples(fs);
    internalCheckBindCapabilities(fs);
    internalCheckOptionalContracts(fs);
    internalCheckPublicNullTuples(fs);
    internalCheckStatContracts(fs);
    internalCheckNamespaceDecisions(fs);
    internalCheckNamespaceContracts(fs);
    internalCheckStreamContracts(fs);
}

export fn ra8_test_fw_if_fs_vfs_init_guards(mount: ?*c.ra8_fs_mount_t) callconv(.c) void {
    var removable: c.fw_fs_t = .{};
    var state: c.fw_fs_ra8_vfs_state_t = .{};
    var idle: c.ra8_fs_mount_t = .{};
    var cfg: c.fw_fs_ra8_vfs_cfg_t = .{ .mount_name = "ram", .mount = mount };
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_ra8_vfs_init(null, &state, &cfg), "vfs null fs");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_ra8_vfs_init(&removable, null, &cfg), "vfs null state");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_ra8_vfs_init(&removable, &state, null), "vfs null cfg");
    cfg.mount_name = null;
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs null name");
    cfg.mount_name = "ram";
    cfg.mount = null;
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs null mount");
    cfg.mount = &idle;
    assertEq(c.k_ra8_err_not_initialized, c.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs idle mount");
    cfg.mount = mount;
    cfg.mount_name = "ra:m";
    assertEq(c.k_ra8_err_invalid_arg, c.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs colon name");
    cfg.mount_name = "ra/m";
    assertEq(c.k_ra8_err_invalid_arg, c.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs slash name");
    cfg.mount_name = "";
    assertEq(c.k_ra8_err_invalid_arg, c.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs empty name");
    cfg.mount_name = "0123456789abcdef";
    assertEq(c.k_ra8_err_invalid_arg, c.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs long name");
    cfg.mount_name = "absent";
    assertEq(c.k_ra8_err_not_found, c.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs absent name");
    cfg.mount_name = "ram";
    cfg.removable_media = true;
    assertEq(c.k_ra8_ok, c.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs init ok");
    assertCond((removable.caps.flags & c.k_fw_fs_cap_removable_media) != 0, "removable cap set");
}

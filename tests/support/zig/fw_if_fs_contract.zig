// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Fault vectors for portable filesystem facade output contracts, plus the
//! firmware VFS adapter's init/lifecycle guard vector.

const std = @import("std");
const err_mod = @import("fw_core").err;
const fw_if_api = @import("fw_if_api");
const fs_api = fw_if_api.fs;
const fs_core = fs_api.core;
const if_ra8_vfs = @import("if_ra8_vfs");

const ContractResults = struct {
    stat: fs_core.Stat = .{},
    space: fs_core.Space = .{},
    space_status: err_mod.Err = 0,
    commit_status: err_mod.Err = 0,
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

fn internalContractStat(ctx: ?*anyopaque, path: [*:0]const u8, out: *fs_core.Stat) callconv(.c) err_mod.Err {
    _ = path;
    const results: *const ContractResults = @ptrCast(@alignCast(ctx.?));
    out.* = results.stat;
    return err_mod.ok;
}

fn internalContractList(
    ctx: ?*anyopaque,
    path: [*:0]const u8,
    max_entries: u32,
    callback: fs_core.ListFn,
    callback_ctx: ?*anyopaque,
    out_count: *u32,
    out_complete: *bool,
) callconv(.c) err_mod.Err {
    _ = ctx;
    _ = path;
    _ = callback;
    _ = callback_ctx;
    out_count.* = max_entries + 1;
    out_complete.* = true;
    return err_mod.ok;
}

fn internalContractEntry(ctx: ?*anyopaque, entry: *const fs_core.Dirent, out_continue: *bool) callconv(.c) err_mod.Err {
    _ = ctx;
    _ = entry;
    out_continue.* = true;
    return err_mod.ok;
}

fn internalContractSpace(ctx: ?*anyopaque, out: *fs_core.Space) callconv(.c) err_mod.Err {
    const results: *const ContractResults = @ptrCast(@alignCast(ctx.?));
    out.* = results.space;
    return results.space_status;
}

fn internalContractRead(ctx: ?*anyopaque, file_state: ?*anyopaque, dst: [*]u8, cap: u32, out_read: *u32) callconv(.c) err_mod.Err {
    _ = ctx;
    _ = file_state;
    _ = dst;
    out_read.* = cap + 1;
    return err_mod.ok;
}

fn internalContractWrite(ctx: ?*anyopaque, state: ?*anyopaque, source: [*]const u8, length: u32, out_written: *u32) callconv(.c) err_mod.Err {
    _ = ctx;
    _ = state;
    _ = source;
    out_written.* = length + 1;
    return err_mod.ok;
}

fn internalContractU64Error(ctx: ?*anyopaque, state: ?*anyopaque, out: *u64) callconv(.c) err_mod.Err {
    _ = ctx;
    _ = state;
    _ = out;
    return err_mod.fail;
}

fn internalContractCommit(ctx: ?*anyopaque, state: ?*anyopaque, out_published: *bool) callconv(.c) err_mod.Err {
    _ = state;
    const results: *const ContractResults = @ptrCast(@alignCast(ctx.?));
    out_published.* = results.commit_published;
    return results.commit_status;
}

fn internalContractAbort(ctx: ?*anyopaque, state: ?*anyopaque) callconv(.c) err_mod.Err {
    _ = ctx;
    _ = state;
    return err_mod.ok;
}

fn internalExpectInterfaceRejection(
    fs: *const fs_api.Fs,
    names: ?*const fs_api.NamespaceIface,
    streams: ?*const fs_api.StreamIface,
    transactions: ?*const fs_api.TransactionIface,
) void {
    var bound: fs_api.Fs = .{};
    assertEq(
        err_mod.invalid_arg,
        fs_api.fw_fs_bind(&bound, names, streams, transactions, @ptrCast(@constCast(fs)), &fs.caps),
        "fw_fs_bind rejection",
    );
}

fn internalCheckRequiredNamespaceDirOps(fs: *const fs_api.Fs) void {
    inline for (.{ "stat", "listdir", "dir_open", "dir_next", "dir_close" }) |field_name| {
        var names = fs.names.iface.?.*;
        @field(names, field_name) = null;
        internalExpectInterfaceRejection(fs, &names, fs.streams.iface, fs.transactions.iface);
    }
}

fn internalCheckRequiredNamespacePathOps(fs: *const fs_api.Fs) void {
    inline for (.{ "mkdir", "unlink", "rmdir", "rename" }) |field_name| {
        var names = fs.names.iface.?.*;
        @field(names, field_name) = null;
        internalExpectInterfaceRejection(fs, &names, fs.streams.iface, fs.transactions.iface);
    }
}

fn internalCheckRequiredNamespace(fs: *const fs_api.Fs) void {
    internalCheckRequiredNamespaceDirOps(fs);
    internalCheckRequiredNamespacePathOps(fs);
}

fn internalCheckRequiredStreams(fs: *const fs_api.Fs) void {
    inline for (.{ "open", "read", "write", "close", "seek", "tell", "size" }) |field_name| {
        var streams = fs.streams.iface.?.*;
        @field(streams, field_name) = null;
        internalExpectInterfaceRejection(fs, fs.names.iface, &streams, fs.transactions.iface);
    }
}

fn internalCheckRequiredTransactions(fs: *const fs_api.Fs) void {
    inline for (.{ "begin", "write", "seek", "validate", "commit", "abort" }) |field_name| {
        var transactions = fs.transactions.iface.?.*;
        @field(transactions, field_name) = null;
        internalExpectInterfaceRejection(fs, fs.names.iface, fs.streams.iface, &transactions);
    }
}

fn internalCheckBindNullTuples(fs: *const fs_api.Fs) void {
    var bound: fs_api.Fs = .{};
    const fs_mut: *anyopaque = @ptrCast(@constCast(fs));
    assertEq(err_mod.ok, fs_api.fw_fs_bind(&bound, fs.names.iface, fs.streams.iface, fs.transactions.iface, fs_mut, &fs.caps), "bind ok");
    assertEq(err_mod.null_ptr, fs_api.fw_fs_bind(null, fs.names.iface, fs.streams.iface, fs.transactions.iface, fs_mut, &fs.caps), "bind null fs");
    assertEq(err_mod.null_ptr, fs_api.fw_fs_bind(&bound, null, fs.streams.iface, fs.transactions.iface, fs_mut, &fs.caps), "bind null names");
    assertEq(err_mod.null_ptr, fs_api.fw_fs_bind(&bound, fs.names.iface, null, fs.transactions.iface, fs_mut, &fs.caps), "bind null streams");
    assertEq(err_mod.null_ptr, fs_api.fw_fs_bind(&bound, fs.names.iface, fs.streams.iface, fs.transactions.iface, null, &fs.caps), "bind null ctx");
    assertEq(err_mod.null_ptr, fs_api.fw_fs_bind(&bound, fs.names.iface, fs.streams.iface, fs.transactions.iface, fs_mut, null), "bind null caps");
}

fn internalCheckBindCapabilities(fs: *const fs_api.Fs) void {
    var names = fs.names.iface.?.*;
    var streams = fs.streams.iface.?.*;
    var caps = fs.caps;
    var bound: fs_api.Fs = .{};
    const fs_mut: *anyopaque = @ptrCast(@constCast(fs));
    caps.flags &= ~(@as(u32, fs_core.cap_space_query) | fs_core.cap_file_sync | fs_core.cap_durable_file_sync | fs_core.cap_transactions);
    names.space = null;
    streams.sync = null;
    assertEq(err_mod.ok, fs_api.fw_fs_bind(&bound, &names, &streams, null, fs_mut, &caps), "cap minimal ok");
    caps.flags |= fs_core.cap_space_query;
    assertEq(err_mod.invalid_arg, fs_api.fw_fs_bind(&bound, &names, &streams, null, fs_mut, &caps), "cap space mismatch");
    caps.flags &= ~@as(u32, fs_core.cap_space_query);
    caps.flags |= fs_core.cap_transactions;
    assertEq(err_mod.invalid_arg, fs_api.fw_fs_bind(&bound, &names, &streams, null, fs_mut, &caps), "cap txn mismatch");
    caps.flags &= ~@as(u32, fs_core.cap_transactions);
    caps.flags |= fs_core.cap_durable_file_sync;
    assertEq(err_mod.invalid_arg, fs_api.fw_fs_bind(&bound, &names, &streams, null, fs_mut, &caps), "cap durable mismatch");
    streams.sync = fs.streams.iface.?.sync;
    caps.flags |= fs_core.cap_file_sync;
    assertEq(err_mod.ok, fs_api.fw_fs_bind(&bound, &names, &streams, null, fs_mut, &caps), "cap sync ok");

    caps = fs.caps;
    caps.directory_workspace_bytes = 0;
    assertEq(err_mod.invalid_arg, fs_api.fw_fs_bind(&bound, fs.names.iface, fs.streams.iface, fs.transactions.iface, fs_mut, &caps), "dir work 0");
    caps = fs.caps;
    caps.max_open_directories = 0;
    assertEq(err_mod.invalid_arg, fs_api.fw_fs_bind(&bound, fs.names.iface, fs.streams.iface, fs.transactions.iface, fs_mut, &caps), "max open dirs 0");
    caps = fs.caps;
    caps.directory_workspace_align = 3;
    assertEq(err_mod.invalid_arg, fs_api.fw_fs_bind(&bound, fs.names.iface, fs.streams.iface, fs.transactions.iface, fs_mut, &caps), "dir align 3");
}

fn internalCheckOptionalContracts(fs: *const fs_api.Fs) void {
    const names = fs.names.iface.?.*;
    var streams = fs.streams.iface.?.*;
    var optional_caps = fs.caps;
    const fs_mut: *anyopaque = @ptrCast(@constCast(fs));
    optional_caps.flags &= ~(@as(u32, fs_core.cap_file_sync) | fs_core.cap_durable_file_sync | fs_core.cap_transactions);
    streams.sync = null;
    var bound: fs_api.Fs = .{};
    assertEq(err_mod.ok, fs_api.fw_fs_bind(&bound, &names, &streams, null, fs_mut, &optional_caps), "opt bind ok");
    var file: fs_api.File = .{ .iface = &streams, .ctx = fs_mut, .state = &bound, .is_open = true };
    assertEq(err_mod.not_supported, fs_api.fw_fs_sync(&file), "sync not supported");
    var transaction_work: u8 = 0;
    var transaction: fs_api.Transaction = .{};
    assertEq(
        err_mod.not_supported,
        fs_api.fw_fs_transaction_begin(&bound.transactions, "/artifact", fs_core.txn_create_new, &transaction, &transaction_work, @sizeOf(@TypeOf(transaction_work))),
        "txn not supported",
    );

    var dishonest_caps = optional_caps;
    dishonest_caps.flags |= fs_core.cap_file_sync;
    assertEq(err_mod.invalid_arg, fs_api.fw_fs_bind(&bound, &names, &streams, null, fs_mut, &dishonest_caps), "dishonest file_sync");
    dishonest_caps.flags &= ~@as(u32, fs_core.cap_file_sync);
    dishonest_caps.flags |= fs_core.cap_durable_file_sync;
    assertEq(err_mod.invalid_arg, fs_api.fw_fs_bind(&bound, &names, &streams, null, fs_mut, &dishonest_caps), "dishonest durable");
}

fn internalCheckPublicNullTuples(fs: *const fs_api.Fs) void {
    const fs_mut: *anyopaque = @ptrCast(@constCast(fs));
    var caps: fs_core.Caps = .{};
    assertEq(err_mod.ok, fs_api.fw_fs_get_caps(fs, &caps), "get_caps ok");
    assertEq(err_mod.null_ptr, fs_api.fw_fs_get_caps(null, &caps), "get_caps null fs");
    assertEq(err_mod.null_ptr, fs_api.fw_fs_get_caps(fs, null), "get_caps null out");

    var file: fs_api.File = .{};
    var byte: u8 = 0;
    assertEq(err_mod.null_ptr, fs_api.fw_fs_open(null, "/unused", fs_core.open_read, &file, &byte, 1), "open null streams");
    assertEq(err_mod.null_ptr, fs_api.fw_fs_open(&fs.streams, "/unused", fs_core.open_read, null, &byte, 1), "open null file");

    var streams = fs.streams.iface.?.*;
    streams.read = &internalContractRead;
    streams.write = &internalContractWrite;
    file = .{ .iface = &streams, .ctx = fs_mut, .state = &byte, .is_open = true };
    var count: u32 = 0;
    assertEq(err_mod.null_ptr, fs_api.fw_fs_read(&file, null, 1, &count), "read null dst");
    assertEq(err_mod.null_ptr, fs_api.fw_fs_read(&file, @ptrCast(&byte), 1, null), "read null out");
    assertEq(err_mod.null_ptr, fs_api.fw_fs_write(&file, null, 1, &count), "write null src");
    assertEq(err_mod.null_ptr, fs_api.fw_fs_write(&file, @ptrCast(&byte), 1, null), "write null out");

    var transaction: fs_api.Transaction = .{};
    assertEq(err_mod.null_ptr, fs_api.fw_fs_transaction_begin(null, "/unused", fs_core.txn_create_new, &transaction, &byte, 1), "txn begin null txns");
    assertEq(err_mod.null_ptr, fs_api.fw_fs_transaction_begin(&fs.transactions, "/unused", fs_core.txn_create_new, null, &byte, 1), "txn begin null out");
    var transactions = fs.transactions.iface.?.*;
    transactions.write = &internalContractWrite;
    transaction = .{ .iface = &transactions, .ctx = fs_mut, .state = &byte, .active = true };
    assertEq(err_mod.null_ptr, fs_api.fw_fs_transaction_write(&transaction, null, 1, &count), "txn write null src");
    assertEq(err_mod.null_ptr, fs_api.fw_fs_transaction_write(&transaction, @ptrCast(&byte), 1, null), "txn write null out");
}

fn internalCheckStatContracts(fs: *const fs_api.Fs) void {
    const Case = struct {
        stat: fs_core.Stat,
        expected: err_mod.Err,
    };
    const cases = [_]Case{
        .{ .stat = .{ .exists = false, .node_type = fs_core.node_none, .size_bytes = 0 }, .expected = err_mod.ok },
        .{ .stat = .{ .exists = true, .node_type = fs_core.node_file, .size_bytes = 1 }, .expected = err_mod.ok },
        .{ .stat = .{ .exists = true, .node_type = fs_core.node_directory, .size_bytes = 0 }, .expected = err_mod.ok },
        .{ .stat = .{ .exists = false, .node_type = fs_core.node_file, .size_bytes = 0 }, .expected = err_mod.invalid_state },
        .{ .stat = .{ .exists = false, .node_type = fs_core.node_none, .size_bytes = 1 }, .expected = err_mod.invalid_state },
        .{ .stat = .{ .exists = true, .node_type = fs_core.node_none, .size_bytes = 0 }, .expected = err_mod.invalid_state },
        .{ .stat = .{ .exists = true, .node_type = fs_core.node_directory, .size_bytes = 1 }, .expected = err_mod.invalid_state },
        .{ .stat = .{ .exists = true, .node_type = std.math.maxInt(u8), .size_bytes = 0 }, .expected = err_mod.invalid_state },
    };
    var names = fs.names.iface.?.*;
    names.stat = &internalContractStat;
    var results: ContractResults = .{};
    const port: fs_api.Namespace = .{ .iface = &names, .ctx = &results, .caps = fs.caps };
    for (cases) |tc| {
        results.stat = tc.stat;
        var output: fs_core.Stat = .{};
        assertEq(tc.expected, fs_api.fw_fs_stat(&port, "/case", &output), "stat contract");
        if (tc.expected != err_mod.ok) {
            assertCond(!output.exists and output.node_type == fs_core.node_none and output.size_bytes == 0, "stat cleared");
        }
    }
}

fn internalCheckNamespaceDecisions(fs: *const fs_api.Fs) void {
    var count: u32 = 0;
    var complete: u8 = 0;
    assertEq(err_mod.null_ptr, fs_api.fw_fs_listdir(&fs.names, "/", 1, null, null, &count, &complete), "listdir null cb");
    assertEq(err_mod.null_ptr, fs_api.fw_fs_listdir(&fs.names, "/", 1, &internalContractEntry, null, null, &complete), "listdir null count");
    assertEq(err_mod.null_ptr, fs_api.fw_fs_listdir(&fs.names, "/", 1, &internalContractEntry, null, &count, null), "listdir null complete");
    assertEq(err_mod.access_denied, fs_api.fw_fs_rename(&fs.names, "/", "/unused", 0), "rename root src");
    assertEq(err_mod.access_denied, fs_api.fw_fs_rename(&fs.names, "/unused", "/", 0), "rename root dst");

    var names = fs.names.iface.?.*;
    names.space = &internalContractSpace;
    var results: ContractResults = .{};
    var port: fs_api.Namespace = .{ .iface = &names, .ctx = &results, .caps = fs.caps };
    port.caps.flags |= fs_core.cap_space_query;
    const valid: fs_core.Space = .{ .total_bytes = 10, .free_bytes = 4, .used_bytes = 6 };
    results = .{ .space = valid, .space_status = err_mod.ok };
    var output: fs_core.Space = .{};
    assertEq(err_mod.ok, fs_api.fw_fs_space(&port, &output), "space ok");
    results = .{ .space = .{ .total_bytes = 10, .free_bytes = 11 }, .space_status = err_mod.fail };
    assertEq(err_mod.fail, fs_api.fw_fs_space(&port, &output), "space fail");
    results.space_status = err_mod.ok;
    assertEq(err_mod.invalid_state, fs_api.fw_fs_space(&port, &output), "space free>total");
    results.space = .{ .total_bytes = 10, .used_bytes = 11 };
    assertEq(err_mod.invalid_state, fs_api.fw_fs_space(&port, &output), "space used>total");
}

fn internalCheckNamespaceContracts(fs: *const fs_api.Fs) void {
    var names = fs.names.iface.?.*;
    names.stat = &internalContractStat;
    names.listdir = &internalContractList;
    names.space = &internalContractSpace;
    var results: ContractResults = .{
        .stat = .{ .exists = false, .node_type = fs_core.node_file, .size_bytes = 1 },
        .space = .{ .total_bytes = 10, .free_bytes = 11, .used_bytes = 0 },
        .space_status = err_mod.ok,
    };
    const ns_port: fs_api.Namespace = .{ .iface = &names, .ctx = &results, .caps = fs.caps };
    var stat: fs_core.Stat = .{};
    assertEq(err_mod.invalid_state, fs_api.fw_fs_stat(&ns_port, "/bad", &stat), "bad stat");
    assertCond(!stat.exists and stat.node_type == fs_core.node_none and stat.size_bytes == 0, "bad stat cleared");
    var count: u32 = std.math.maxInt(u8);
    var complete: u8 = 1;
    assertEq(err_mod.invalid_state, fs_api.fw_fs_listdir(&ns_port, "/", 1, &internalContractEntry, null, &count, &complete), "bad listdir");
    assertEq(@as(u32, 0), count, "bad listdir count");
    assertEq(@as(u8, 0), complete, "bad listdir complete");
    var space: fs_core.Space = .{};
    assertEq(err_mod.invalid_state, fs_api.fw_fs_space(&ns_port, &space), "bad space");
    assertCond(space.total_bytes == 0 and space.free_bytes == 0 and space.used_bytes == 0, "bad space cleared");
}

fn internalCheckStreamTransferContracts(fs: *const fs_api.Fs) void {
    var streams = fs.streams.iface.?.*;
    streams.read = &internalContractRead;
    streams.write = &internalContractWrite;
    streams.tell = &internalContractU64Error;
    streams.size = &internalContractU64Error;
    var bound: fs_api.Fs = .{};
    var file: fs_api.File = .{ .iface = &streams, .ctx = @ptrCast(@constCast(fs)), .state = &bound, .is_open = true };
    var byte: u8 = 0;
    var transferred: u32 = std.math.maxInt(u8);
    assertEq(err_mod.invalid_state, fs_api.fw_fs_read(&file, @ptrCast(&byte), 1, &transferred), "bad read count");
    assertEq(@as(u32, 0), transferred, "bad read count cleared");
    assertEq(err_mod.invalid_state, fs_api.fw_fs_write(&file, @ptrCast(&byte), 1, &transferred), "bad write count");
    assertEq(@as(u32, 0), transferred, "bad write count cleared");
    var scalar: u64 = std.math.maxInt(u64);
    assertEq(err_mod.fail, fs_api.fw_fs_tell(&file, &scalar), "tell fail");
    assertEq(@as(u64, 0), scalar, "tell cleared");
    scalar = std.math.maxInt(u64);
    assertEq(err_mod.fail, fs_api.fw_fs_file_size(&file, &scalar), "size fail");
    assertEq(@as(u64, 0), scalar, "size cleared");
}

fn internalCheckTransactionContracts(fs: *const fs_api.Fs) void {
    var transactions = fs.transactions.iface.?.*;
    transactions.write = &internalContractWrite;
    transactions.commit = &internalContractCommit;
    transactions.abort = &internalContractAbort;
    var bound: fs_api.Fs = .{};
    var byte: u8 = 0;
    var transferred: u32 = std.math.maxInt(u8);
    var results: ContractResults = .{ .commit_status = err_mod.ok, .commit_published = false };
    var transaction: fs_api.Transaction = .{
        .iface = &transactions,
        .ctx = &results,
        .state = &bound,
        .active = true,
        .validated = false,
    };
    assertEq(err_mod.invalid_state, fs_api.fw_fs_transaction_write(&transaction, @ptrCast(&byte), 1, &transferred), "txn bad write");
    assertEq(@as(u32, 0), transferred, "txn bad write cleared");
    transaction.validated = true;
    var published: u8 = 1;
    assertEq(err_mod.invalid_state, fs_api.fw_fs_transaction_commit(&transaction, &published), "txn bad commit");
    assertEq(@as(u8, 0), published, "txn bad commit published");
    assertCond(transaction.active and transaction.validated, "txn still active");
    assertEq(err_mod.ok, fs_api.fw_fs_transaction_abort(&transaction), "txn abort");
    assertCond(!transaction.active and !transaction.validated, "txn aborted");

    results = .{ .commit_status = err_mod.fail, .commit_published = false };
    transaction = .{
        .iface = &transactions,
        .ctx = &results,
        .state = &bound,
        .active = true,
        .validated = true,
    };
    assertEq(err_mod.fail, fs_api.fw_fs_transaction_commit(&transaction, &published), "txn fail commit");
    assertCond(transaction.active and transaction.validated and published == 0, "txn fail state");
    results.commit_status = err_mod.ok;
    results.commit_published = true;
    assertEq(err_mod.ok, fs_api.fw_fs_transaction_commit(&transaction, &published), "txn ok commit");
    assertCond(!transaction.active and !transaction.validated and published != 0, "txn ok state");
}

fn internalCheckStreamContracts(fs: *const fs_api.Fs) void {
    internalCheckStreamTransferContracts(fs);
    internalCheckTransactionContracts(fs);
}

pub fn ra8_test_fw_if_fs_check_contract_guards(fs: *const fs_api.Fs) void {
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

pub fn ra8_test_fw_if_fs_vfs_init_guards(mount: ?*if_ra8_vfs.Mount) void {
    var removable: if_ra8_vfs.Fs = .{};
    var state: if_ra8_vfs.State = undefined;
    var idle: if_ra8_vfs.Mount = .{};
    var cfg: if_ra8_vfs.Config = .{ .mount_name = "ram", .mount = mount };
    assertEq(err_mod.null_ptr, if_ra8_vfs.fw_fs_ra8_vfs_init(null, &state, &cfg), "vfs null fs");
    assertEq(err_mod.null_ptr, if_ra8_vfs.fw_fs_ra8_vfs_init(&removable, null, &cfg), "vfs null state");
    assertEq(err_mod.null_ptr, if_ra8_vfs.fw_fs_ra8_vfs_init(&removable, &state, null), "vfs null cfg");
    cfg.mount_name = null;
    assertEq(err_mod.null_ptr, if_ra8_vfs.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs null name");
    cfg.mount_name = "ram";
    cfg.mount = null;
    assertEq(err_mod.null_ptr, if_ra8_vfs.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs null mount");
    cfg.mount = &idle;
    assertEq(err_mod.not_initialized, if_ra8_vfs.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs idle mount");
    cfg.mount = mount;
    cfg.mount_name = "ra:m";
    assertEq(err_mod.invalid_arg, if_ra8_vfs.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs colon name");
    cfg.mount_name = "ra/m";
    assertEq(err_mod.invalid_arg, if_ra8_vfs.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs slash name");
    cfg.mount_name = "";
    assertEq(err_mod.invalid_arg, if_ra8_vfs.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs empty name");
    cfg.mount_name = "0123456789abcdef";
    assertEq(err_mod.invalid_arg, if_ra8_vfs.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs long name");
    cfg.mount_name = "absent";
    assertEq(err_mod.not_found, if_ra8_vfs.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs absent name");
    cfg.mount_name = "ram";
    cfg.removable_media = true;
    assertEq(err_mod.ok, if_ra8_vfs.fw_fs_ra8_vfs_init(&removable, &state, &cfg), "vfs init ok");
    assertCond((removable.caps.flags & fs_core.cap_removable_media) != 0, "removable cap set");
}

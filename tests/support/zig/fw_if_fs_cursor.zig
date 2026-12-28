// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared incremental-directory conformance vectors.

const std = @import("std");
const err_mod = @import("fw_core").err;
const fw_if_api = @import("fw_if_api");
const fs_api = fw_if_api.fs;
const fs_core = fs_api.core;

const cursor_test_directory_work: usize = 8192;
const cursor_test_file_work: usize = 64;

const CursorTestNested = struct {
    fs: *const fs_api.Fs,
    count: u32 = 0,
};

const CursorTestFault = struct {
    entry: fs_core.DirentValue = .{},
    status: err_mod.Err = 0,
    present: bool = false,
};

fn assertCond(ok: bool, msg: []const u8) void {
    if (!ok) {
        std.debug.print("fw_if_fs_cursor_test assertion failed: {s}\n", .{msg});
        std.process.exit(1);
    }
}

fn assertEq(expected: anytype, actual: anytype, msg: []const u8) void {
    if (expected != actual) {
        std.debug.print("fw_if_fs_cursor_test assertion failed ({s}): expected={}, actual={}\n", .{ msg, expected, actual });
        std.process.exit(1);
    }
}

fn internalCursorFaultNext(
    ctx: ?*anyopaque,
    state: ?*anyopaque,
    out: *fs_core.DirentValue,
    out_entry: *bool,
) callconv(.c) err_mod.Err {
    _ = state;
    const fault: *const CursorTestFault = @ptrCast(@alignCast(ctx.?));
    out.* = fault.entry;
    out_entry.* = fault.present;
    return fault.status;
}

fn internalCursorPath(path: []u8, name: []const u8) bool {
    const prefix = "/cursor/";
    if (prefix.len + name.len + 1 > path.len) return false;
    @memcpy(path[0..prefix.len], prefix);
    @memcpy(path[prefix.len .. prefix.len + name.len], name);
    path[prefix.len + name.len] = 0;
    return true;
}

fn internalCursorWrite(fs: *const fs_api.Fs) void {
    const value = [_]u8{0xA5};
    var work: [cursor_test_file_work]u8 align(16) = @splat(0);
    var file: fs_api.File = .{};
    assertEq(
        err_mod.ok,
        fs_api.fw_fs_open(&fs.streams, "/cursor/beta", fs_core.open_write_truncate, &file, &work, work.len),
        "cursor open beta",
    );
    var written: u32 = 0;
    assertEq(err_mod.ok, fs_api.fw_fs_write(&file, &value, value.len, &written), "cursor write beta");
    assertEq(@as(u32, value.len), written, "cursor written len");
    assertEq(err_mod.ok, fs_api.fw_fs_close(&file), "cursor close beta");
}

fn internalCursorNested(
    ctx: ?*anyopaque,
    entry: *const fs_core.Dirent,
    out_continue: *bool,
) callconv(.c) err_mod.Err {
    const nested: *CursorTestNested = @ptrCast(@alignCast(ctx.?));
    var path: [fs_core.path_cap:0]u8 = @splat(0);
    const entry_name = if (entry.name) |n| std.mem.sliceTo(n, 0) else return err_mod.invalid_size;
    if (!internalCursorPath(&path, entry_name)) {
        return err_mod.invalid_size;
    }
    var stat: fs_core.Stat = .{};
    const err = fs_api.fw_fs_stat(&nested.fs.names, &path, &stat);
    if (err != err_mod.ok or !stat.exists or stat.node_type != entry.node_type) {
        return if (err == err_mod.ok) err_mod.invalid_state else err;
    }
    nested.count += 1;
    out_continue.* = true;
    return err_mod.ok;
}

fn internalCursorFaultReset(fault: *CursorTestFault) void {
    fault.* = .{
        .entry = .{ .name_bytes = 2, .node_type = fs_core.node_file, .size_bytes = 1 },
        .status = err_mod.ok,
        .present = true,
    };
    @memcpy(fault.entry.name[0..3], "ok\x00");
}

fn internalCursorFaultBind(
    fs: *const fs_api.Fs,
    fault: *CursorTestFault,
    iface: *fs_api.NamespaceIface,
    directory: *fs_api.Dir,
) void {
    iface.* = fs.names.iface.?.*;
    iface.dir_next = &internalCursorFaultNext;
    directory.* = .{
        .iface = iface,
        .ctx = fault,
        .state = fault,
        .caps = fs.caps,
        .is_open = true,
    };
}

fn internalCursorExpect(directory: *fs_api.Dir, expected_status: err_mod.Err, expected_present: bool) void {
    var output: fs_core.DirentValue = .{ .name_bytes = 5 };
    @memcpy(output.name[0..6], "stale\x00");
    var present: u8 = 1;
    assertEq(expected_status, fs_api.fw_fs_dir_next(directory, &output, &present), "dir_next status");
    assertEq(expected_present, present != 0, "dir_next present");
    if (!expected_present) {
        assertEq(@as(u16, 0), output.name_bytes, "cleared name_bytes");
        assertEq(@as(u8, fs_core.node_none), output.node_type, "cleared type");
    }
}

fn internalCursorWorkspaceMcdc(fs: *const fs_api.Fs) void {
    var work: [cursor_test_directory_work]u8 align(16) = @splat(0);
    var directory: fs_api.Dir = .{};
    var names = fs.names;
    names.caps.directory_workspace_align = 0;
    assertEq(err_mod.invalid_state, fs_api.fw_fs_dir_open(&names, "/", &directory, &work, work.len), "align 0");
    names.caps.directory_workspace_align = 3;
    assertEq(err_mod.invalid_state, fs_api.fw_fs_dir_open(&names, "/", &directory, &work, work.len), "align 3");
}

fn internalCursorNameMcdc(fs: *const fs_api.Fs) void {
    var fault: CursorTestFault = .{};
    var iface: fs_api.NamespaceIface = .{};
    var directory: fs_api.Dir = .{};
    internalCursorFaultReset(&fault);
    internalCursorFaultBind(fs, &fault, &iface, &directory);
    internalCursorExpect(&directory, err_mod.ok, true);
    fault.entry.name_bytes = 0;
    internalCursorExpect(&directory, err_mod.invalid_state, false);
    internalCursorFaultReset(&fault);
    directory.caps.name_max_bytes = 1;
    internalCursorExpect(&directory, err_mod.invalid_state, false);
    internalCursorFaultReset(&fault);
    directory.caps.name_max_bytes = fs_core.path_cap;
    fault.entry.name_bytes = fs_core.path_cap;
    internalCursorExpect(&directory, err_mod.invalid_state, false);
    internalCursorFaultReset(&fault);
    directory.caps = fs.caps;
    fault.entry.name[2] = 'x';
    internalCursorExpect(&directory, err_mod.invalid_state, false);
    internalCursorFaultReset(&fault);
    fault.entry.name[1] = 0;
    internalCursorExpect(&directory, err_mod.invalid_state, false);
}

fn internalCursorTypeMcdc(fs: *const fs_api.Fs) void {
    var fault: CursorTestFault = .{};
    var iface: fs_api.NamespaceIface = .{};
    var directory: fs_api.Dir = .{};
    internalCursorFaultReset(&fault);
    internalCursorFaultBind(fs, &fault, &iface, &directory);
    fault.entry.node_type = fs_core.node_none;
    internalCursorExpect(&directory, err_mod.invalid_state, false);
    fault.entry.node_type = std.math.maxInt(u8);
    internalCursorExpect(&directory, err_mod.invalid_state, false);
    fault.entry.node_type = fs_core.node_directory;
    fault.entry.size_bytes = 1;
    internalCursorExpect(&directory, err_mod.invalid_state, false);
    fault.entry.size_bytes = 0;
    internalCursorExpect(&directory, err_mod.ok, true);
    internalCursorFaultReset(&fault);
    internalCursorExpect(&directory, err_mod.ok, true);
}

fn internalCursorNextMcdc(fs: *const fs_api.Fs) void {
    var fault: CursorTestFault = .{};
    var iface: fs_api.NamespaceIface = .{};
    var directory: fs_api.Dir = .{};
    internalCursorFaultReset(&fault);
    internalCursorFaultBind(fs, &fault, &iface, &directory);
    var output: fs_core.DirentValue = .{};
    var present: u8 = 0;
    assertEq(err_mod.null_ptr, fs_api.fw_fs_dir_next(&directory, null, &present), "dir_next null out");
    assertEq(err_mod.null_ptr, fs_api.fw_fs_dir_next(&directory, &output, null), "dir_next null present");
    internalCursorExpect(&directory, err_mod.ok, true);
    fault.present = false;
    internalCursorExpect(&directory, err_mod.ok, false);
    fault.status = err_mod.fail;
    fault.present = true;
    internalCursorExpect(&directory, err_mod.fail, false);
}

fn internalCursorOpenPair(
    fs: *const fs_api.Fs,
    first_work: []u8,
    second_work: []u8,
    first: *fs_api.Dir,
    second: *fs_api.Dir,
) void {
    assertEq(
        err_mod.no_mem,
        fs_api.fw_fs_dir_open(&fs.names, "/cursor", first, first_work.ptr, fs.caps.directory_workspace_bytes - 1),
        "dir_open undersized",
    );
    assertEq(
        err_mod.ok,
        fs_api.fw_fs_dir_open(&fs.names, "/cursor", first, first_work.ptr, fs.caps.directory_workspace_bytes),
        "dir_open first",
    );
    assertEq(
        err_mod.ok,
        fs_api.fw_fs_dir_open(&fs.names, "/cursor", second, second_work.ptr, fs.caps.directory_workspace_bytes),
        "dir_open second",
    );
}

fn internalCursorWalkPair(fs: *const fs_api.Fs, first: *fs_api.Dir, second: *fs_api.Dir) void {
    var first_entry: fs_core.DirentValue = .{};
    var second_entry: fs_core.DirentValue = .{};
    var first_present: u8 = 0;
    var second_present: u8 = 0;
    assertEq(err_mod.ok, fs_api.fw_fs_dir_next(first, &first_entry, &first_present), "next1 first");
    assertEq(err_mod.ok, fs_api.fw_fs_dir_next(second, &second_entry, &second_present), "next1 second");
    assertCond(first_present != 0 and second_present != 0, "both present 1");
    assertCond(std.mem.eql(u8, std.mem.sliceTo(&first_entry.name, 0), std.mem.sliceTo(&second_entry.name, 0)), "same name 1");
    var path: [fs_core.path_cap:0]u8 = @splat(0);
    assertCond(internalCursorPath(&path, std.mem.sliceTo(&first_entry.name, 0)), "cursor path");
    var stat: fs_core.Stat = .{};
    assertEq(err_mod.ok, fs_api.fw_fs_stat(&fs.names, &path, &stat), "nested stat");
    assertCond(stat.exists and stat.node_type == first_entry.node_type, "stat matches entry");
    assertEq(err_mod.ok, fs_api.fw_fs_dir_next(first, &first_entry, &first_present), "next2 first");
    assertEq(err_mod.ok, fs_api.fw_fs_dir_next(second, &second_entry, &second_present), "next2 second");
    assertCond(first_present != 0 and second_present != 0, "both present 2");
    assertCond(std.mem.eql(u8, std.mem.sliceTo(&first_entry.name, 0), std.mem.sliceTo(&second_entry.name, 0)), "same name 2");
    assertEq(err_mod.ok, fs_api.fw_fs_dir_next(first, &first_entry, &first_present), "next3 first");
    assertEq(err_mod.ok, fs_api.fw_fs_dir_next(second, &second_entry, &second_present), "next3 second");
    assertCond(first_present == 0 and second_present == 0, "both eof");
    assertEq(err_mod.ok, fs_api.fw_fs_dir_close(first), "close first");
    assertEq(err_mod.ok, fs_api.fw_fs_dir_close(second), "close second");
    assertEq(err_mod.invalid_state, fs_api.fw_fs_dir_next(first, &first_entry, &first_present), "next after close");
}

fn internalCursorCallbackAndCleanup(fs: *const fs_api.Fs) void {
    var nested: CursorTestNested = .{ .fs = fs };
    var count: u32 = 0;
    var complete: u8 = 0;
    assertEq(err_mod.ok, fs_api.fw_fs_listdir(&fs.names, "/cursor", 2, &internalCursorNested, &nested, &count, &complete), "listdir cursor");
    assertCond(complete != 0 and count == 2 and nested.count == 2, "listdir nested count");
    assertEq(err_mod.ok, fs_api.fw_fs_unlink(&fs.names, "/cursor/beta"), "unlink beta");
    assertEq(err_mod.ok, fs_api.fw_fs_rmdir(&fs.names, "/cursor/alpha"), "rmdir alpha");
    assertEq(err_mod.ok, fs_api.fw_fs_rmdir(&fs.names, "/cursor"), "rmdir cursor");
}

pub fn fw_if_fs_test_directory_cursors(fs: *const fs_api.Fs) void {
    assertCond(fs.caps.directory_workspace_bytes <= cursor_test_directory_work, "dir work fits");
    assertCond(fs.caps.directory_workspace_align != 0, "dir align nonzero");
    assertCond((fs.caps.directory_workspace_align & (fs.caps.directory_workspace_align - 1)) == 0, "dir align pow2");
    internalCursorWorkspaceMcdc(fs);
    internalCursorNameMcdc(fs);
    internalCursorTypeMcdc(fs);
    internalCursorNextMcdc(fs);
    assertEq(err_mod.ok, fs_api.fw_fs_mkdir(&fs.names, "/cursor"), "mkdir cursor");
    assertEq(err_mod.ok, fs_api.fw_fs_mkdir(&fs.names, "/cursor/alpha"), "mkdir alpha");
    internalCursorWrite(fs);
    var first_work: [cursor_test_directory_work]u8 align(16) = @splat(0);
    var second_work: [cursor_test_directory_work]u8 align(16) = @splat(0);
    var first: fs_api.Dir = .{};
    var second: fs_api.Dir = .{};
    internalCursorOpenPair(fs, &first_work, &second_work, &first, &second);
    internalCursorWalkPair(fs, &first, &second);
    internalCursorCallbackAndCleanup(fs);
}

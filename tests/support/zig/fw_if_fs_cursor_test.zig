// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared incremental-directory conformance vectors.

const std = @import("std");
const c = @import("support_test_compat");

const k_cursor_test_directory_work: usize = 8192;
const k_cursor_test_file_work: usize = 64;

const CursorTestNested = struct {
    fs: *const c.fw_fs_t,
    count: u32 = 0,
};

const CursorTestFault = struct {
    entry: c.fw_fs_dirent_value_t = .{},
    status: c.ra8_err_t = 0,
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
    out: [*c]c.fw_fs_dirent_value_t,
    out_entry: [*c]bool,
) callconv(.c) c.ra8_err_t {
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

fn internalCursorWrite(fs: *const c.fw_fs_t) void {
    const value = [_]u8{0xA5};
    var work: [k_cursor_test_file_work]u8 align(16) = @splat(0);
    var file: c.fw_fs_file_t = .{};
    assertEq(
        c.k_ra8_ok,
        c.fw_fs_open(&fs.streams, "/cursor/beta", c.k_fw_fs_open_write_truncate, &file, &work, work.len),
        "cursor open beta",
    );
    var written: u32 = 0;
    assertEq(c.k_ra8_ok, c.fw_fs_write(&file, &value, value.len, &written), "cursor write beta");
    assertEq(@as(u32, value.len), written, "cursor written len");
    assertEq(c.k_ra8_ok, c.fw_fs_close(&file), "cursor close beta");
}

fn internalCursorNested(
    ctx: ?*anyopaque,
    entry: [*c]const c.fw_fs_dirent_t,
    out_continue: [*c]bool,
) callconv(.c) c.ra8_err_t {
    const nested: *CursorTestNested = @ptrCast(@alignCast(ctx.?));
    var path: [c.k_fw_fs_path_cap]u8 = @splat(0);
    const entry_name = if (entry.*.name != null) std.mem.span(@as([*:0]const u8, @ptrCast(entry.*.name))) else return c.k_ra8_err_invalid_size;
    if (!internalCursorPath(&path, entry_name)) {
        return c.k_ra8_err_invalid_size;
    }
    var stat: c.fw_fs_stat_t = .{};
    const err = c.fw_fs_stat(&nested.fs.names, &path, &stat);
    if (err != c.k_ra8_ok or !stat.exists or stat.type != entry.*.type) {
        return if (err == c.k_ra8_ok) c.k_ra8_err_invalid_state else err;
    }
    nested.count += 1;
    out_continue.* = true;
    return c.k_ra8_ok;
}

fn internalCursorFaultReset(fault: *CursorTestFault) void {
    fault.* = .{
        .entry = .{ .name_bytes = 2, .type = c.k_fw_fs_node_file, .size_bytes = 1 },
        .status = c.k_ra8_ok,
        .present = true,
    };
    @memcpy(fault.entry.name[0..3], "ok\x00");
}

fn internalCursorFaultBind(
    fs: *const c.fw_fs_t,
    fault: *CursorTestFault,
    iface: *c.fw_fs_namespace_iface_t,
    directory: *c.fw_fs_dir_t,
) void {
    iface.* = fs.names.iface.*;
    iface.dir_next = &internalCursorFaultNext;
    directory.* = .{
        .iface = iface,
        .ctx = fault,
        .state = fault,
        .caps = fs.caps,
        .is_open = true,
    };
}

fn internalCursorExpect(directory: *c.fw_fs_dir_t, expected_status: c.ra8_err_t, expected_present: bool) void {
    var output: c.fw_fs_dirent_value_t = .{ .name_bytes = 5 };
    @memcpy(output.name[0..6], "stale\x00");
    var present = true;
    assertEq(expected_status, c.fw_fs_dir_next(directory, &output, &present), "dir_next status");
    assertEq(expected_present, present, "dir_next present");
    if (!expected_present) {
        assertEq(@as(u16, 0), output.name_bytes, "cleared name_bytes");
        assertEq(@as(c.fw_fs_node_type_t, c.k_fw_fs_node_none), output.type, "cleared type");
    }
}

fn internalCursorWorkspaceMcdc(fs: *const c.fw_fs_t) void {
    var work: [k_cursor_test_directory_work]u8 align(16) = @splat(0);
    var directory: c.fw_fs_dir_t = .{};
    var names = fs.names;
    names.caps.directory_workspace_align = 0;
    assertEq(c.k_ra8_err_invalid_state, c.fw_fs_dir_open(&names, "/", &directory, &work, work.len), "align 0");
    names.caps.directory_workspace_align = 3;
    assertEq(c.k_ra8_err_invalid_state, c.fw_fs_dir_open(&names, "/", &directory, &work, work.len), "align 3");
}

fn internalCursorNameMcdc(fs: *const c.fw_fs_t) void {
    var fault: CursorTestFault = .{};
    var iface: c.fw_fs_namespace_iface_t = .{};
    var directory: c.fw_fs_dir_t = .{};
    internalCursorFaultReset(&fault);
    internalCursorFaultBind(fs, &fault, &iface, &directory);
    internalCursorExpect(&directory, c.k_ra8_ok, true);
    fault.entry.name_bytes = 0;
    internalCursorExpect(&directory, c.k_ra8_err_invalid_state, false);
    internalCursorFaultReset(&fault);
    directory.caps.name_max_bytes = 1;
    internalCursorExpect(&directory, c.k_ra8_err_invalid_state, false);
    internalCursorFaultReset(&fault);
    directory.caps.name_max_bytes = c.k_fw_fs_path_cap;
    fault.entry.name_bytes = c.k_fw_fs_path_cap;
    internalCursorExpect(&directory, c.k_ra8_err_invalid_state, false);
    internalCursorFaultReset(&fault);
    directory.caps = fs.caps;
    fault.entry.name[2] = 'x';
    internalCursorExpect(&directory, c.k_ra8_err_invalid_state, false);
    internalCursorFaultReset(&fault);
    fault.entry.name[1] = 0;
    internalCursorExpect(&directory, c.k_ra8_err_invalid_state, false);
}

fn internalCursorTypeMcdc(fs: *const c.fw_fs_t) void {
    var fault: CursorTestFault = .{};
    var iface: c.fw_fs_namespace_iface_t = .{};
    var directory: c.fw_fs_dir_t = .{};
    internalCursorFaultReset(&fault);
    internalCursorFaultBind(fs, &fault, &iface, &directory);
    fault.entry.type = c.k_fw_fs_node_none;
    internalCursorExpect(&directory, c.k_ra8_err_invalid_state, false);
    fault.entry.type = std.math.maxInt(u8);
    internalCursorExpect(&directory, c.k_ra8_err_invalid_state, false);
    fault.entry.type = c.k_fw_fs_node_directory;
    fault.entry.size_bytes = 1;
    internalCursorExpect(&directory, c.k_ra8_err_invalid_state, false);
    fault.entry.size_bytes = 0;
    internalCursorExpect(&directory, c.k_ra8_ok, true);
    internalCursorFaultReset(&fault);
    internalCursorExpect(&directory, c.k_ra8_ok, true);
}

fn internalCursorNextMcdc(fs: *const c.fw_fs_t) void {
    var fault: CursorTestFault = .{};
    var iface: c.fw_fs_namespace_iface_t = .{};
    var directory: c.fw_fs_dir_t = .{};
    internalCursorFaultReset(&fault);
    internalCursorFaultBind(fs, &fault, &iface, &directory);
    var output: c.fw_fs_dirent_value_t = .{};
    var present = false;
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_dir_next(&directory, null, &present), "dir_next null out");
    assertEq(c.k_ra8_err_null_ptr, c.fw_fs_dir_next(&directory, &output, null), "dir_next null present");
    internalCursorExpect(&directory, c.k_ra8_ok, true);
    fault.present = false;
    internalCursorExpect(&directory, c.k_ra8_ok, false);
    fault.status = c.k_ra8_fail;
    fault.present = true;
    internalCursorExpect(&directory, c.k_ra8_fail, false);
}

fn internalCursorOpenPair(
    fs: *const c.fw_fs_t,
    first_work: []u8,
    second_work: []u8,
    first: *c.fw_fs_dir_t,
    second: *c.fw_fs_dir_t,
) void {
    assertEq(
        c.k_ra8_err_no_mem,
        c.fw_fs_dir_open(&fs.names, "/cursor", first, first_work.ptr, fs.caps.directory_workspace_bytes - 1),
        "dir_open undersized",
    );
    assertEq(
        c.k_ra8_ok,
        c.fw_fs_dir_open(&fs.names, "/cursor", first, first_work.ptr, fs.caps.directory_workspace_bytes),
        "dir_open first",
    );
    assertEq(
        c.k_ra8_ok,
        c.fw_fs_dir_open(&fs.names, "/cursor", second, second_work.ptr, fs.caps.directory_workspace_bytes),
        "dir_open second",
    );
}

fn internalCursorWalkPair(fs: *const c.fw_fs_t, first: *c.fw_fs_dir_t, second: *c.fw_fs_dir_t) void {
    var first_entry: c.fw_fs_dirent_value_t = .{};
    var second_entry: c.fw_fs_dirent_value_t = .{};
    var first_present = false;
    var second_present = false;
    assertEq(c.k_ra8_ok, c.fw_fs_dir_next(first, &first_entry, &first_present), "next1 first");
    assertEq(c.k_ra8_ok, c.fw_fs_dir_next(second, &second_entry, &second_present), "next1 second");
    assertCond(first_present and second_present, "both present 1");
    assertCond(std.mem.eql(u8, std.mem.sliceTo(&first_entry.name, 0), std.mem.sliceTo(&second_entry.name, 0)), "same name 1");
    var path: [c.k_fw_fs_path_cap]u8 = @splat(0);
    assertCond(internalCursorPath(&path, std.mem.sliceTo(&first_entry.name, 0)), "cursor path");
    var stat: c.fw_fs_stat_t = .{};
    assertEq(c.k_ra8_ok, c.fw_fs_stat(&fs.names, &path, &stat), "nested stat");
    assertCond(stat.exists and stat.type == first_entry.type, "stat matches entry");
    assertEq(c.k_ra8_ok, c.fw_fs_dir_next(first, &first_entry, &first_present), "next2 first");
    assertEq(c.k_ra8_ok, c.fw_fs_dir_next(second, &second_entry, &second_present), "next2 second");
    assertCond(first_present and second_present, "both present 2");
    assertCond(std.mem.eql(u8, std.mem.sliceTo(&first_entry.name, 0), std.mem.sliceTo(&second_entry.name, 0)), "same name 2");
    assertEq(c.k_ra8_ok, c.fw_fs_dir_next(first, &first_entry, &first_present), "next3 first");
    assertEq(c.k_ra8_ok, c.fw_fs_dir_next(second, &second_entry, &second_present), "next3 second");
    assertCond(!first_present and !second_present, "both eof");
    assertEq(c.k_ra8_ok, c.fw_fs_dir_close(first), "close first");
    assertEq(c.k_ra8_ok, c.fw_fs_dir_close(second), "close second");
    assertEq(c.k_ra8_err_invalid_state, c.fw_fs_dir_next(first, &first_entry, &first_present), "next after close");
}

fn internalCursorCallbackAndCleanup(fs: *const c.fw_fs_t) void {
    var nested: CursorTestNested = .{ .fs = fs };
    var count: u32 = 0;
    var complete = false;
    assertEq(c.k_ra8_ok, c.fw_fs_listdir(&fs.names, "/cursor", 2, &internalCursorNested, &nested, &count, &complete), "listdir cursor");
    assertCond(complete and count == 2 and nested.count == 2, "listdir nested count");
    assertEq(c.k_ra8_ok, c.fw_fs_unlink(&fs.names, "/cursor/beta"), "unlink beta");
    assertEq(c.k_ra8_ok, c.fw_fs_rmdir(&fs.names, "/cursor/alpha"), "rmdir alpha");
    assertEq(c.k_ra8_ok, c.fw_fs_rmdir(&fs.names, "/cursor"), "rmdir cursor");
}

export fn fw_if_fs_test_directory_cursors(fs: *const c.fw_fs_t) callconv(.c) void {
    assertCond(fs.caps.directory_workspace_bytes <= k_cursor_test_directory_work, "dir work fits");
    assertCond(fs.caps.directory_workspace_align != 0, "dir align nonzero");
    assertCond((fs.caps.directory_workspace_align & (fs.caps.directory_workspace_align - 1)) == 0, "dir align pow2");
    internalCursorWorkspaceMcdc(fs);
    internalCursorNameMcdc(fs);
    internalCursorTypeMcdc(fs);
    internalCursorNextMcdc(fs);
    assertEq(c.k_ra8_ok, c.fw_fs_mkdir(&fs.names, "/cursor"), "mkdir cursor");
    assertEq(c.k_ra8_ok, c.fw_fs_mkdir(&fs.names, "/cursor/alpha"), "mkdir alpha");
    internalCursorWrite(fs);
    var first_work: [k_cursor_test_directory_work]u8 align(16) = @splat(0);
    var second_work: [k_cursor_test_directory_work]u8 align(16) = @splat(0);
    var first: c.fw_fs_dir_t = .{};
    var second: c.fw_fs_dir_t = .{};
    internalCursorOpenPair(fs, &first_work, &second_work, &first, &second);
    internalCursorWalkPair(fs, &first, &second);
    internalCursorCallbackAndCleanup(fs);
}

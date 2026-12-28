// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `fw_if_fs_posix_raw`.

const std = @import("std");
const builtin = @import("builtin");
const c = @import("misc_part1_api");

const is_linux = builtin.os.tag == .linux;
const is_darwin = builtin.os.tag == .macos;
const has_raw_support = is_linux or is_darwin;
const has_close_wrap = is_linux and @hasDecl(c, "RA8_POSIX_CLOSE_WRAP_TEST");

const test_root_bytes: usize = 64;
const test_record_bytes: usize = 512;
const test_reader_capacity: i64 = 4096;
const test_capture_entries: usize = 8;
const test_script_steps: usize = 20;
const test_interrupted_reads: usize = 16;

const test_file_mode: c.Mode = 0o600;
const test_directory_mode: c.Mode = 0o700;

const test_reclen_offset: usize = 16;
const test_namlen_offset: usize = 18;
const test_name_offset: usize = if (is_darwin) 21 else 19;
const test_record_align: u16 = if (is_darwin) 4 else 8;

const guard_work_bytes: usize = 128;
const guard_need_bytes: u32 = 32;
const guard_good_align: u8 = 4;
const guard_odd_align: u8 = 3;
const guard_no_align: u8 = 0;
const guard_skew: usize = 1;
const guard_bad_mode: u32 = 9;
const guard_bad_policy: u32 = 7;
const guard_one: u32 = 1;
const guard_none: u32 = 0;
const guard_short_path: u16 = 1;
const guard_tiny_path: u16 = 4;
const guard_name_cap: u16 = 8;
const guard_over_path_cap: u16 = c.k_fw_fs_path_cap + 1;

const ReaderStep = struct {
    bytes: ?[*]const u8 = null,
    result: i64 = 0,
    err: c_int = 0,
};

const ReaderScript = struct {
    steps: [test_script_steps]ReaderStep = @splat(.{}),
    step_count: u16 = 0,
    next_step: u16 = 0,
};

const PosixFixture = struct {
    root: [test_root_bytes:0]u8 = @splat(0),
    fs: c.FwFs = .{},
    state: c.FwFsPosixState = .{},
};

const ListCapture = struct {
    names: [test_capture_entries][c.k_posix_component_cap:0]u8 = @splat(@splat(0)),
    types: [test_capture_entries]c.FwFsNodeType = @splat(c.k_fw_fs_node_none),
    sizes: [test_capture_entries]u64 = @splat(0),
    count: u32 = 0,
    stop_after: u32 = 0,
    forced_error: c.Ra8Err = c.k_ra8_ok,
};

const file_bytes = [_]u8{ 'r', 'a', '8' };

var close_failure_fd: c_int = -1;

const LinuxCloseWrap = struct {
    extern fn __real_close(fd: c_int) callconv(.c) c_int;
    extern "c" fn __errno_location() callconv(.c) *c_int;

    export fn __wrap_close(fd: c_int) callconv(.c) c_int {
        const result = __real_close(fd);
        if (fd == close_failure_fd) {
            close_failure_fd = -1;
            __errno_location().* = c.EIO;
            return -1;
        }
        return result;
    }
};

comptime {
    if (has_close_wrap) {
        _ = &LinuxCloseWrap.__wrap_close;
    }
}

fn recordAlign(bytes: u16) u16 {
    const mask: u16 = test_record_align - 1;
    return (bytes + mask) & ~mask;
}

fn recordAppend(buffer: *[test_record_bytes]u8, cursor: *u16, name: []const u8) !void {
    const unaligned: u16 = @intCast(test_name_offset + name.len + 1);
    const record_bytes = recordAlign(unaligned);
    try std.testing.expect(name.len < c.k_posix_component_cap);
    try std.testing.expect(@as(u32, cursor.*) + @as(u32, record_bytes) <= test_record_bytes);

    const start: usize = cursor.*;
    @memset(buffer[start..][0..record_bytes], 0);
    std.mem.writeInt(u16, buffer[start + test_reclen_offset ..][0..2], record_bytes, .little);
    if (comptime is_darwin) {
        std.mem.writeInt(
            u16,
            buffer[start + test_namlen_offset ..][0..2],
            @intCast(name.len),
            .little,
        );
    }
    @memcpy(buffer[start + test_name_offset ..][0..name.len], name);
    cursor.* += record_bytes;
}

fn scriptRead(
    ctx: ?*anyopaque,
    fd: c_int,
    buffer: ?[*]u8,
    capacity: u32,
    out_errno: ?*c_int,
) callconv(.c) i64 {
    if (ctx == null or buffer == null or out_errno == null) {
        return -1;
    }
    const script: *ReaderScript = @ptrCast(@alignCast(ctx.?));
    if (fd < 0 or capacity == 0 or script.next_step >= script.step_count) {
        out_errno.?.* = c.EIO;
        return -1;
    }
    const step = script.steps[script.next_step];
    script.next_step += 1;
    out_errno.?.* = step.err;
    if (step.result > 0 and @as(u64, @intCast(step.result)) <= @as(u64, capacity)) {
        const src = step.bytes orelse {
            out_errno.?.* = c.EINVAL;
            return -1;
        };
        const count: usize = @intCast(step.result);
        @memcpy(buffer.?[0..count], src[0..count]);
    }
    return step.result;
}

fn createFile(root_fd: c_int, name: [*:0]const u8) !void {
    const fd = c.openat(
        root_fd,
        name,
        c.O_WRONLY | c.O_CREAT | c.O_EXCL | c.O_CLOEXEC,
        test_file_mode,
    );
    try std.testing.expect(fd >= 0);
    try std.testing.expectEqual(@as(isize, file_bytes.len), c.write(fd, &file_bytes, file_bytes.len));
    try std.testing.expectEqual(@as(c_int, 0), c.close(fd));
}

fn fixtureInit(fixture: *PosixFixture) !void {
    const root_template = "/tmp/fw_fs_raw_XXXXXX";
    fixture.* = .{};
    @memcpy(fixture.root[0..root_template.len], root_template);
    try std.testing.expect(c.mkdtemp(&fixture.root) != null);
    fixture.state.root_fd = -1;
    const cfg: c.FwFsPosixCfg = .{ .root_path = &fixture.root, .removable_media = false };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_posix_init(&fixture.fs, &fixture.state, &cfg));
    try createFile(fixture.state.root_fd, "alpha");
    try createFile(fixture.state.root_fd, "beta");
    try std.testing.expectEqual(@as(c_int, 0), c.mkdirat(fixture.state.root_fd, "shelf", test_directory_mode));
    try std.testing.expectEqual(@as(c_int, 0), c.symlinkat("alpha", fixture.state.root_fd, "link"));
}

fn fixtureDeinit(fixture: *PosixFixture) !void {
    try std.testing.expect(fixture.state.initialized);
    try std.testing.expectEqual(@as(c_int, 0), c.unlinkat(fixture.state.root_fd, "alpha", 0));
    try std.testing.expectEqual(@as(c_int, 0), c.unlinkat(fixture.state.root_fd, "beta", 0));
    try std.testing.expectEqual(@as(c_int, 0), c.unlinkat(fixture.state.root_fd, "link", 0));
    try std.testing.expectEqual(@as(c_int, 0), c.unlinkat(fixture.state.root_fd, "shelf", c.AT_REMOVEDIR));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_posix_deinit(&fixture.state));
    try std.testing.expectEqual(@as(c_int, 0), c.rmdir(&fixture.root));
}

fn captureHelper(
    ctx: ?*anyopaque,
    entry: ?*const c.FwFsDirent,
    out_continue: ?*bool,
) callconv(.c) c.Ra8Err {
    if (ctx == null or entry == null or out_continue == null) {
        return c.k_ra8_err_null_ptr;
    }
    const capture: *ListCapture = @ptrCast(@alignCast(ctx.?));
    if (capture.count >= test_capture_entries or entry.?.*.name_bytes >= c.k_posix_component_cap) {
        return c.k_ra8_err_invalid_size;
    }
    const index: usize = capture.count;
    capture.count += 1;
    const copy_len: usize = @as(usize, entry.?.*.name_bytes) + 1;
    @memcpy(capture.names[index][0..copy_len], entry.?.*.name.?[0..copy_len]);
    capture.types[index] = entry.?.*.type;
    capture.sizes[index] = entry.?.*.size_bytes;
    out_continue.?.* = (capture.stop_after == 0) or (capture.count < capture.stop_after);
    return capture.forced_error;
}

fn find(capture: *const ListCapture, name: []const u8) usize {
    for (0..capture.count) |i| {
        const entry_name = std.mem.sliceTo(&capture.names[i], 0);
        if (std.mem.eql(u8, entry_name, name)) {
            return i;
        }
    }
    return test_capture_entries;
}

fn listScript(
    fixture: *const PosixFixture,
    script: *ReaderScript,
    max_entries: u32,
    capture: *ListCapture,
    out_count: *u32,
    out_complete: *bool,
) !c.Ra8Err {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fs_posix_test_set_directory_reader(scriptRead, script),
    );
    return c.fw_fs_listdir(
        &fixture.fs.names,
        "/",
        max_entries,
        captureHelper,
        capture,
        out_count,
        out_complete,
    );
}

fn expectReadError(
    fixture: *const PosixFixture,
    script: *ReaderScript,
    expected: c.Ra8Err,
) !void {
    var capture: ListCapture = .{};
    var count: u32 = std.math.maxInt(u32);
    var complete: bool = true;
    try std.testing.expectEqual(
        expected,
        try listScript(fixture, script, 8, &capture, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 0), count);
    try std.testing.expect(!complete);
}

fn guardValidator(ctx: ?*anyopaque, staged: ?*c.FwFsFile) callconv(.c) c.Ra8Err {
    _ = ctx;
    _ = staged;
    return c.k_ra8_ok;
}
fn testWorkspaceGuards(fs: *const c.FwFs) !void {
    var work: [guard_work_bytes]u8 align(8) = @splat(0);
    var port = fs.streams;
    var file: c.FwFsFile = .{};
    port.caps.file_workspace_bytes = guard_need_bytes;
    port.caps.file_workspace_align = guard_good_align;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.fw_fs_open(&port, "/alpha", c.k_fw_fs_open_read, &file, null, guard_need_bytes),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.fw_fs_open(&port, "/alpha", c.k_fw_fs_open_read, &file, &work, guard_none),
    );
    port.caps.file_workspace_align = guard_no_align;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.fw_fs_open(&port, "/alpha", c.k_fw_fs_open_read, &file, &work, guard_need_bytes),
    );
    port.caps.file_workspace_align = guard_odd_align;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.fw_fs_open(&port, "/alpha", c.k_fw_fs_open_read, &file, &work, guard_need_bytes),
    );
    port.caps.file_workspace_align = guard_good_align;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_open(&port, "/alpha", c.k_fw_fs_open_read, &file, &work[guard_skew], guard_need_bytes),
    );
}

fn testOpenGuards(fs: *const c.FwFs) !void {
    var work: [guard_work_bytes]u8 align(8) = @splat(0);
    const unbound: c.FwFsStreamPort = .{};
    var file: c.FwFsFile = .{};
    const blank: c.FwFs = .{};
    var caps: c.FwFsCaps = .{};
    var count: u32 = 0;
    var complete: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.fw_fs_open(&unbound, "/alpha", c.k_fw_fs_open_read, &file, &work, guard_work_bytes),
    );
    file.is_open = true;
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.fw_fs_open(&fs.streams, "/alpha", c.k_fw_fs_open_read, &file, &work, guard_work_bytes),
    );
    file.is_open = false;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_open(&fs.streams, "/alpha", guard_bad_mode, &file, &work, guard_work_bytes),
    );
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_get_caps(null, &caps));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.fw_fs_get_caps(&blank, &caps));
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.fw_fs_listdir(&fs.names, "/alpha", guard_one, captureHelper, null, &count, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.fw_fs_listdir(&fs.names, "/alpha", guard_one, null, null, &count, &complete),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_listdir(&fs.names, "/", guard_none, captureHelper, null, &count, &complete),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_listdir(&fs.names, "relative", guard_one, captureHelper, null, &count, &complete),
    );
    file = .{ .iface = fs.streams.iface, .ctx = fs.streams.ctx, .is_open = true };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_tell(&file, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_file_size(&file, null));
}

fn testNamespacePolicyGuards(fs: *const c.FwFs) !void {
    var iface = fs.names.iface.?.*;
    var port = fs.names;
    var space: c.FwFsSpace = .{};
    iface.mkdir = null;
    iface.space = null;
    port.iface = &iface;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.fw_fs_mkdir(&port, "/x"));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_fs_mkdir(&fs.names, "relative"));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.fw_fs_mkdir(&fs.names, "/"));
    port.caps.flags |= @as(u32, c.k_fw_fs_cap_space_query);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.fw_fs_space(&port, &space));
    port.iface = fs.names.iface;
    port.caps.flags &= ~@as(u32, c.k_fw_fs_cap_space_query);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.fw_fs_space(&port, &space));
    port.caps.flags &= ~@as(u32, c.k_fw_fs_cap_atomic_replace);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.fw_fs_rename(&port, "/a", "/b", true));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_fs_rename(&fs.names, "relative", "/b", false));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_fs_rename(&fs.names, "/a", "relative", false));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_space(&fs.names, null));
}

fn testTransactionBeginGuards(fs: *const c.FwFs) !void {
    var work: [guard_work_bytes]u8 align(8) = @splat(0);
    var port = fs.transactions;
    var txn: c.FwFsTransaction = .{};
    port.caps.flags &= ~@as(u32, c.k_fw_fs_cap_transactions);
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.fw_fs_transaction_begin(&port, "/stage.bin", c.k_fw_fs_txn_create_new, &txn, &work, guard_work_bytes),
    );
    txn.active = true;
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.fw_fs_transaction_begin(&fs.transactions, "/stage.bin", c.k_fw_fs_txn_create_new, &txn, &work, guard_work_bytes),
    );
    txn.active = false;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_transaction_begin(&fs.transactions, "/stage.bin", guard_bad_policy, &txn, &work, guard_work_bytes),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_transaction_begin(&fs.transactions, "relative", c.k_fw_fs_txn_create_new, &txn, &work, guard_work_bytes),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_transaction_begin(&fs.transactions, "/", c.k_fw_fs_txn_create_new, &txn, &work, guard_work_bytes),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.fw_fs_transaction_begin(&fs.transactions, "/stage.bin", c.k_fw_fs_txn_create_new, &txn, null, guard_work_bytes),
    );
}

fn testTransactionStateGuards(fs: *const c.FwFs) !void {
    var txn: c.FwFsTransaction = .{
        .iface = fs.transactions.iface,
        .ctx = fs.transactions.ctx,
        .active = true,
    };
    var published: bool = false;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_transaction_validate(&txn, null, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_transaction_commit(&txn, &published));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_transaction_commit(&txn, null));
    txn.validated = true;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.fw_fs_transaction_validate(&txn, guardValidator, null),
    );
}

fn testBindGuards(fs: *const c.FwFs) !void {
    var bound: c.FwFs = .{};
    var caps = fs.caps;
    caps.flags &= ~@as(u32, c.k_fw_fs_cap_namespace | c.k_fw_fs_cap_stream);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_bind(
            &bound,
            fs.names.iface,
            fs.streams.iface,
            fs.transactions.iface,
            @constCast(fs),
            &caps,
        ),
    );
    caps = fs.caps;
    caps.file_workspace_align = guard_no_align;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_bind(
            &bound,
            fs.names.iface,
            fs.streams.iface,
            fs.transactions.iface,
            @constCast(fs),
            &caps,
        ),
    );
    caps = fs.caps;
    caps.transaction_workspace_align = guard_odd_align;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_bind(
            &bound,
            fs.names.iface,
            fs.streams.iface,
            fs.transactions.iface,
            @constCast(fs),
            &caps,
        ),
    );
    caps = fs.caps;
    caps.path_max_bytes = guard_short_path;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.fw_fs_bind(
            &bound,
            fs.names.iface,
            fs.streams.iface,
            fs.transactions.iface,
            @constCast(fs),
            &caps,
        ),
    );
}
fn wrapCase0() !void {
    if (comptime !has_raw_support) return;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_fs_posix_test_set_directory_reader(null, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_fs_posix_test_set_directory_reader(scriptRead, null),
    );
}

fn wrapCase1() !void {
    if (comptime !has_raw_support) return;
    var caps: c.FwFsCaps = .{
        .path_max_bytes = c.k_fw_fs_path_cap,
        .name_max_bytes = guard_name_cap,
    };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_path_validate(null, "/"));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_path_validate(&caps, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_fs_path_validate(&caps, "/a\x01"));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_fs_path_validate(&caps, "/a\x7f"));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_fs_path_validate(&caps, "/abcdefghi"));
    caps.path_max_bytes = guard_tiny_path;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_fs_path_validate(&caps, "/abcdef"));
    caps.path_max_bytes = guard_short_path;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_path_validate(&caps, "/"));
    caps.path_max_bytes = guard_over_path_cap;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_path_validate(&caps, "/"));
    caps.path_max_bytes = c.k_fw_fs_path_cap;
    caps.name_max_bytes = @intCast(guard_none);
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_path_validate(&caps, "/"));
}

fn wrapCase2() !void {
    if (comptime !has_raw_support) return;
    const unbound: c.FwFsNamespace = .{};
    var stat: c.FwFsStat = .{};
    var space: c.FwFsSpace = .{};
    var count: u32 = 0;
    var complete: bool = false;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_stat(null, "/", &stat));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.fw_fs_stat(&unbound, "/", &stat));
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.fw_fs_listdir(null, "/", guard_one, captureHelper, null, &count, &complete),
    );
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_mkdir(null, "/x"));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_unlink(null, "/x"));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_rmdir(null, "/x"));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_rename(null, "/a", "/b", false));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_space(null, &space));
}

fn wrapCase3() !void {
    if (comptime !has_raw_support) return;
    var closed: c.FwFsFile = .{};
    var unbound: c.FwFsFile = .{ .is_open = true };
    var byte: u8 = 0;
    var moved: u32 = 0;
    var scalar: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_read(null, @ptrCast(&byte), guard_one, &moved));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_read(&closed, @ptrCast(&byte), guard_one, &moved));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.fw_fs_read(&unbound, @ptrCast(&byte), guard_one, &moved));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_write(&closed, @ptrCast(&byte), guard_one, &moved));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_seek(&closed, guard_none));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_tell(&closed, &scalar));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_file_size(&closed, &scalar));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_sync(&closed));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_close(&closed));
}

fn wrapCase4() !void {
    if (comptime !has_raw_support) return;
    var inactive: c.FwFsTransaction = .{};
    var unbound: c.FwFsTransaction = .{ .active = true };
    var byte: u8 = 0;
    var written: u32 = 0;
    var published: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.fw_fs_transaction_write(null, @ptrCast(&byte), guard_one, &written),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.fw_fs_transaction_write(&inactive, @ptrCast(&byte), guard_one, &written),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.fw_fs_transaction_write(&unbound, @ptrCast(&byte), guard_one, &written),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_transaction_seek(&inactive, guard_none));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.fw_fs_transaction_validate(&inactive, guardValidator, null),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_transaction_commit(&inactive, &published));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_transaction_abort(&inactive));
}

fn wrapCase5() !void {
    if (comptime !has_raw_support) return;
    var fixture: PosixFixture = .{};
    try fixtureInit(&fixture);
    try testWorkspaceGuards(&fixture.fs);
    try testOpenGuards(&fixture.fs);
    try testNamespacePolicyGuards(&fixture.fs);
    try testTransactionBeginGuards(&fixture.fs);
    try testTransactionStateGuards(&fixture.fs);
    try testBindGuards(&fixture.fs);
    try fixtureDeinit(&fixture);
}

fn wrapCase6() !void {
    if (comptime !has_raw_support) return;
    var fixture: PosixFixture = .{};
    try fixtureInit(&fixture);
    var capture: ListCapture = .{};
    var count: u32 = 0;
    var complete: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_listdir(&fixture.fs.names, "/", 8, captureHelper, &capture, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 4), count);
    try std.testing.expect(complete);
    const alpha = find(&capture, "alpha");
    const beta = find(&capture, "beta");
    const shelf = find(&capture, "shelf");
    const link = find(&capture, "link");
    try std.testing.expect(alpha < test_capture_entries);
    try std.testing.expect(beta < test_capture_entries);
    try std.testing.expect(shelf < test_capture_entries);
    try std.testing.expect(link < test_capture_entries);
    try std.testing.expectEqual(c.k_fw_fs_node_file, capture.types[alpha]);
    try std.testing.expectEqual(@as(u64, file_bytes.len), capture.sizes[alpha]);
    try std.testing.expectEqual(c.k_fw_fs_node_directory, capture.types[shelf]);
    try std.testing.expectEqual(@as(u64, 0), capture.sizes[shelf]);
    try std.testing.expectEqual(c.k_fw_fs_node_symlink, capture.types[link]);
    try fixtureDeinit(&fixture);
}

fn wrapCase7() !void {
    if (comptime !has_raw_support) return;
    var fixture: PosixFixture = .{};
    try fixtureInit(&fixture);
    var records: [test_record_bytes]u8 = @splat(0);
    var cursor: u16 = 0;
    try recordAppend(&records, &cursor, ".");
    try recordAppend(&records, &cursor, "..");

    var empty: ReaderScript = .{ .step_count = 2 };
    empty.steps[0] = .{ .bytes = &records, .result = cursor, .err = 0 };
    empty.steps[1] = .{ .bytes = null, .result = 0, .err = 0 };
    var capture: ListCapture = .{};
    var count: u32 = std.math.maxInt(u32);
    var complete: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        try listScript(&fixture, &empty, 8, &capture, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 0), count);
    try std.testing.expect(complete);

    cursor = 0;
    try recordAppend(&records, &cursor, "alpha");
    try recordAppend(&records, &cursor, "shelf");
    try recordAppend(&records, &cursor, "link");
    var mixed: ReaderScript = .{ .step_count = 3 };
    mixed.steps[0] = .{ .bytes = null, .result = -1, .err = c.EINTR };
    mixed.steps[1] = .{ .bytes = &records, .result = cursor, .err = 0 };
    mixed.steps[2] = .{ .bytes = null, .result = 0, .err = 0 };
    capture = .{};
    count = 0;
    complete = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        try listScript(&fixture, &mixed, 8, &capture, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 3), count);
    try std.testing.expect(complete);
    try std.testing.expectEqual(@as(u16, 3), mixed.next_step);
    try std.testing.expectEqualStrings("alpha", std.mem.sliceTo(&capture.names[0], 0));
    try std.testing.expectEqual(c.k_fw_fs_node_file, capture.types[0]);
    try std.testing.expectEqual(c.k_fw_fs_node_directory, capture.types[1]);
    try std.testing.expectEqual(c.k_fw_fs_node_symlink, capture.types[2]);
    try fixtureDeinit(&fixture);
}

fn wrapCase8() !void {
    if (comptime !has_raw_support) return;
    var fixture: PosixFixture = .{};
    try fixtureInit(&fixture);
    var records: [test_record_bytes]u8 = @splat(0);
    var cursor: u16 = 0;
    try recordAppend(&records, &cursor, "alpha");
    try recordAppend(&records, &cursor, "beta");
    try recordAppend(&records, &cursor, "shelf");

    var script: ReaderScript = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = &records, .result = cursor, .err = 0 };
    var capture: ListCapture = .{ .stop_after = 1 };
    var count: u32 = 0;
    var complete: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        try listScript(&fixture, &script, 8, &capture, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 1), count);
    try std.testing.expect(!complete);

    script = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = &records, .result = cursor, .err = 0 };
    capture = .{ .forced_error = c.k_ra8_fail };
    count = 0;
    try std.testing.expectEqual(
        c.k_ra8_fail,
        try listScript(&fixture, &script, 8, &capture, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 1), count);
    try std.testing.expect(!complete);

    script = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = &records, .result = cursor, .err = 0 };
    capture = .{};
    count = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        try listScript(&fixture, &script, 2, &capture, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 2), count);
    try std.testing.expect(!complete);

    script = .{ .step_count = 2 };
    script.steps[0] = .{ .bytes = &records, .result = cursor, .err = 0 };
    script.steps[1] = .{ .bytes = null, .result = 0, .err = 0 };
    capture = .{};
    count = 0;
    complete = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        try listScript(&fixture, &script, 3, &capture, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 3), count);
    try std.testing.expect(complete);
    try fixtureDeinit(&fixture);
}

fn wrapCase9() !void {
    if (comptime !has_raw_support) return;
    var fixture: PosixFixture = .{};
    try fixtureInit(&fixture);

    var script: ReaderScript = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = null, .result = -1, .err = c.EIO };
    try expectReadError(&fixture, &script, c.k_ra8_fail);

    script = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = null, .result = -1, .err = 0 };
    try expectReadError(&fixture, &script, c.k_ra8_err_invalid_state);

    script = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = null, .result = test_reader_capacity + 1, .err = 0 };
    try expectReadError(&fixture, &script, c.k_ra8_err_invalid_state);

    var malformed: [test_record_bytes]u8 = @splat(0);
    script = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = &malformed, .result = @intCast(test_name_offset), .err = 0 };
    try expectReadError(&fixture, &script, c.k_ra8_err_invalid_state);

    var record_bytes: u16 = 0;
    std.mem.writeInt(u16, malformed[test_reclen_offset..][0..2], record_bytes, .little);
    script = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = &malformed, .result = @intCast(recordAlign(32)), .err = 0 };
    try expectReadError(&fixture, &script, c.k_ra8_err_invalid_state);

    record_bytes = recordAlign(32);
    std.mem.writeInt(u16, malformed[test_reclen_offset..][0..2], record_bytes, .little);
    if (comptime is_darwin) {
        std.mem.writeInt(u16, malformed[test_namlen_offset..][0..2], 3, .little);
    }
    @memset(malformed[test_name_offset..][0 .. @as(usize, record_bytes) - test_name_offset], 'x');
    script = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = &malformed, .result = record_bytes, .err = 0 };
    try expectReadError(&fixture, &script, c.k_ra8_err_invalid_state);

    @memset(&malformed, 0);
    record_bytes = recordAlign(@intCast(test_name_offset + 1));
    std.mem.writeInt(u16, malformed[test_reclen_offset..][0..2], record_bytes, .little);
    script = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = &malformed, .result = record_bytes, .err = 0 };
    try expectReadError(&fixture, &script, c.k_ra8_err_invalid_state);

    var interrupted: ReaderScript = .{ .step_count = test_interrupted_reads };
    for (0..test_interrupted_reads) |i| {
        interrupted.steps[i] = .{ .bytes = null, .result = -1, .err = c.EINTR };
    }
    try expectReadError(&fixture, &interrupted, c.k_ra8_err_busy);
    try fixtureDeinit(&fixture);
}

fn wrapCase10() !void {
    if (comptime !has_close_wrap) return;
    var fixture: PosixFixture = .{};
    try fixtureInit(&fixture);

    const made_private = c.mkdirat(fixture.state.root_fd, "private", test_directory_mode);
    const made_tmp = c.mkdirat(fixture.state.root_fd, "private/tmp", test_directory_mode);
    const before_first = c.open("/dev/null", c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    const before_second = c.open("/dev/null", c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    const closed_first = c.close(before_first);
    const closed_second = c.close(before_second);

    close_failure_fd = before_first;
    var alias_fd: c_int = -1;
    const status = c.priv_fs_posix_root_alias_open(fixture.state.root_fd, c.k_posix_root_alias_tmp, &alias_fd);
    const fault_selection = close_failure_fd;
    const after_first = c.open("/dev/null", c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    const after_second = c.open("/dev/null", c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    const after_close_first = c.close(after_first);
    const after_close_second = c.close(after_second);
    const removed_tmp = c.unlinkat(fixture.state.root_fd, "private/tmp", c.AT_REMOVEDIR);
    const removed_private = c.unlinkat(fixture.state.root_fd, "private", c.AT_REMOVEDIR);

    try fixtureDeinit(&fixture);
    try std.testing.expectEqual(@as(c_int, 0), made_private);
    try std.testing.expectEqual(@as(c_int, 0), made_tmp);
    try std.testing.expect(before_first >= 0);
    try std.testing.expect(before_second >= 0);
    try std.testing.expectEqual(@as(c_int, 0), closed_first);
    try std.testing.expectEqual(@as(c_int, 0), closed_second);
    try std.testing.expectEqual(c.k_ra8_fail, status);
    try std.testing.expectEqual(@as(c_int, -1), alias_fd);
    try std.testing.expectEqual(@as(c_int, -1), fault_selection);
    try std.testing.expectEqual(before_first, after_first);
    try std.testing.expectEqual(before_second, after_second);
    try std.testing.expectEqual(@as(c_int, 0), after_close_first);
    try std.testing.expectEqual(@as(c_int, 0), after_close_second);
    try std.testing.expectEqual(@as(c_int, 0), removed_tmp);
    try std.testing.expectEqual(@as(c_int, 0), removed_private);
}

fn wrapCase11() !void {
    if (comptime !has_close_wrap) return;
    var primary_fd = c.open("/dev/null", c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    try std.testing.expect(primary_fd >= 0);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.priv_fs_posix_close_fd_preserve(&primary_fd, c.k_ra8_err_invalid_arg),
    );
    try std.testing.expectEqual(@as(c_int, -1), primary_fd);

    var dual_failure_fd = c.open("/dev/null", c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    try std.testing.expect(dual_failure_fd >= 0);
    close_failure_fd = dual_failure_fd;
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.priv_fs_posix_close_fd_preserve(&dual_failure_fd, c.k_ra8_err_busy),
    );
    try std.testing.expectEqual(@as(c_int, -1), dual_failure_fd);
    try std.testing.expectEqual(@as(c_int, -1), close_failure_fd);

    var cleanup_failure_fd = c.open("/dev/null", c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    try std.testing.expect(cleanup_failure_fd >= 0);
    close_failure_fd = cleanup_failure_fd;
    try std.testing.expectEqual(
        c.k_ra8_fail,
        c.priv_fs_posix_close_fd_preserve(&cleanup_failure_fd, c.k_ra8_ok),
    );
    try std.testing.expectEqual(@as(c_int, -1), cleanup_failure_fd);
    try std.testing.expectEqual(@as(c_int, -1), close_failure_fd);
}

pub fn runAllTests() !void {
    try wrapCase0();
    try wrapCase1();
    try wrapCase2();
    try wrapCase3();
    try wrapCase4();
    try wrapCase5();
    try wrapCase6();
    try wrapCase7();
    try wrapCase8();
    try wrapCase9();
    try wrapCase10();
    try wrapCase11();
}

pub fn main() u8 {
    runAllTests() catch return 1;
    return 0;
}

test "run wrapped cases" {
    try runAllTests();
}

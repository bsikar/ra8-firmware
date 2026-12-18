// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_fw_if_fs_posix_raw.c`.

const std = @import("std");
const builtin = @import("builtin");
const c = @import("misc_part1_test_compat");

const is_linux = builtin.os.tag == .linux;
const is_darwin = builtin.os.tag == .macos;
const has_raw_support = is_linux or is_darwin;
const has_close_wrap = is_linux and @hasDecl(c, "RA8_POSIX_CLOSE_WRAP_TEST");

const k_test_root_bytes: usize = 64;
const k_test_record_bytes: usize = 512;
const k_test_reader_capacity: i64 = 4096;
const k_test_capture_entries: usize = 8;
const k_test_script_steps: usize = 20;
const k_test_interrupted_reads: usize = 16;

const k_test_file_mode: c.mode_t = 0o600;
const k_test_directory_mode: c.mode_t = 0o700;

const k_test_reclen_offset: usize = 16;
const k_test_namlen_offset: usize = 18;
const k_test_name_offset: usize = if (is_darwin) 21 else 19;
const k_test_record_align: u16 = if (is_darwin) 4 else 8;

const k_guard_work_bytes: usize = 128;
const k_guard_need_bytes: u32 = 32;
const k_guard_good_align: u8 = 4;
const k_guard_odd_align: u8 = 3;
const k_guard_no_align: u8 = 0;
const k_guard_skew: usize = 1;
const k_guard_bad_mode: u32 = 9;
const k_guard_bad_policy: u32 = 7;
const k_guard_one: u32 = 1;
const k_guard_none: u32 = 0;
const k_guard_short_path: u16 = 1;
const k_guard_tiny_path: u16 = 4;
const k_guard_name_cap: u16 = 8;
const k_guard_over_path_cap: u16 = c.k_fw_fs_path_cap + 1;

const ReaderStep = struct {
    bytes: ?[*]const u8 = null,
    result: i64 = 0,
    err: c_int = 0,
};

const ReaderScript = struct {
    steps: [k_test_script_steps]ReaderStep = @splat(.{}),
    step_count: u16 = 0,
    next_step: u16 = 0,
};

const PosixFixture = struct {
    root: [k_test_root_bytes:0]u8 = @splat(0),
    fs: c.fw_fs_t = std.mem.zeroes(c.fw_fs_t),
    state: c.fw_fs_posix_state_t = std.mem.zeroes(c.fw_fs_posix_state_t),
};

const ListCapture = struct {
    names: [k_test_capture_entries][c.k_posix_component_cap:0]u8 = @splat(@splat(0)),
    types: [k_test_capture_entries]c.fw_fs_node_type_t = @splat(c.k_fw_fs_node_none),
    sizes: [k_test_capture_entries]u64 = @splat(0),
    count: u32 = 0,
    stop_after: u32 = 0,
    forced_error: c.ra8_err_t = c.k_ra8_ok,
};

const s_file_bytes = [_]u8{ 'r', 'a', '8' };

var s_close_failure_fd: c_int = -1;

const LinuxCloseWrap = struct {
    extern fn __real_close(fd: c_int) callconv(.c) c_int;

    export fn __wrap_close(fd: c_int) callconv(.c) c_int {
        const result = __real_close(fd);
        if (fd == s_close_failure_fd) {
            s_close_failure_fd = -1;
            std.c._errno().* = c.EIO;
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

fn internalRecordAlign(bytes: u16) u16 {
    const mask: u16 = k_test_record_align - 1;
    return (bytes + mask) & ~mask;
}

fn internalRecordAppend(buffer: *[k_test_record_bytes]u8, cursor: *u16, name: []const u8) !void {
    const unaligned: u16 = @intCast(k_test_name_offset + name.len + 1);
    const record_bytes = internalRecordAlign(unaligned);
    try std.testing.expect(name.len < c.k_posix_component_cap);
    try std.testing.expect(@as(u32, cursor.*) + @as(u32, record_bytes) <= k_test_record_bytes);

    const start: usize = cursor.*;
    @memset(buffer[start..][0..record_bytes], 0);
    std.mem.writeInt(u16, buffer[start + k_test_reclen_offset ..][0..2], record_bytes, .little);
    if (comptime is_darwin) {
        std.mem.writeInt(
            u16,
            buffer[start + k_test_namlen_offset ..][0..2],
            @intCast(name.len),
            .little,
        );
    }
    @memcpy(buffer[start + k_test_name_offset ..][0..name.len], name);
    cursor.* += record_bytes;
}

fn internalScriptRead(
    ctx: ?*anyopaque,
    fd: c_int,
    buffer: [*c]u8,
    capacity: u32,
    out_errno: [*c]c_int,
) callconv(.c) i64 {
    if (ctx == null or buffer == null or out_errno == null) {
        return -1;
    }
    const script: *ReaderScript = @ptrCast(@alignCast(ctx.?));
    if (fd < 0 or capacity == 0 or script.next_step >= script.step_count) {
        out_errno.* = c.EIO;
        return -1;
    }
    const step = script.steps[script.next_step];
    script.next_step += 1;
    out_errno.* = step.err;
    if (step.result > 0 and @as(u64, @intCast(step.result)) <= @as(u64, capacity)) {
        const src = step.bytes orelse {
            out_errno.* = c.EINVAL;
            return -1;
        };
        const count: usize = @intCast(step.result);
        @memcpy(buffer[0..count], src[0..count]);
    }
    return step.result;
}

fn internalCreateFile(root_fd: c_int, name: [*:0]const u8) !void {
    const fd = c.openat(
        root_fd,
        name,
        c.O_WRONLY | c.O_CREAT | c.O_EXCL | c.O_CLOEXEC,
        k_test_file_mode,
    );
    try std.testing.expect(fd >= 0);
    try std.testing.expectEqual(@as(isize, s_file_bytes.len), c.write(fd, &s_file_bytes, s_file_bytes.len));
    try std.testing.expectEqual(@as(c_int, 0), c.close(fd));
}

fn internalFixtureInit(fixture: *PosixFixture) !void {
    const root_template = "/tmp/fw_fs_raw_XXXXXX";
    fixture.* = .{};
    @memcpy(fixture.root[0..root_template.len], root_template);
    try std.testing.expect(c.mkdtemp(&fixture.root) != null);
    fixture.state.root_fd = -1;
    const cfg: c.fw_fs_posix_cfg_t = .{ .root_path = &fixture.root, .removable_media = false };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_posix_init(&fixture.fs, &fixture.state, &cfg));
    try internalCreateFile(fixture.state.root_fd, "alpha");
    try internalCreateFile(fixture.state.root_fd, "beta");
    try std.testing.expectEqual(@as(c_int, 0), c.mkdirat(fixture.state.root_fd, "shelf", k_test_directory_mode));
    try std.testing.expectEqual(@as(c_int, 0), c.symlinkat("alpha", fixture.state.root_fd, "link"));
}

fn internalFixtureDeinit(fixture: *PosixFixture) !void {
    try std.testing.expect(fixture.state.initialized);
    try std.testing.expectEqual(@as(c_int, 0), c.unlinkat(fixture.state.root_fd, "alpha", 0));
    try std.testing.expectEqual(@as(c_int, 0), c.unlinkat(fixture.state.root_fd, "beta", 0));
    try std.testing.expectEqual(@as(c_int, 0), c.unlinkat(fixture.state.root_fd, "link", 0));
    try std.testing.expectEqual(@as(c_int, 0), c.unlinkat(fixture.state.root_fd, "shelf", c.AT_REMOVEDIR));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_posix_deinit(&fixture.state));
    try std.testing.expectEqual(@as(c_int, 0), c.rmdir(&fixture.root));
}

fn internalCapture(
    ctx: ?*anyopaque,
    entry: [*c]const c.fw_fs_dirent_t,
    out_continue: [*c]bool,
) callconv(.c) c.ra8_err_t {
    if (ctx == null or entry == null or out_continue == null) {
        return c.k_ra8_err_null_ptr;
    }
    const capture: *ListCapture = @ptrCast(@alignCast(ctx.?));
    if (capture.count >= k_test_capture_entries or entry.*.name_bytes >= c.k_posix_component_cap) {
        return c.k_ra8_err_invalid_size;
    }
    const index: usize = capture.count;
    capture.count += 1;
    const copy_len: usize = @as(usize, entry.*.name_bytes) + 1;
    @memcpy(capture.names[index][0..copy_len], entry.*.name[0..copy_len]);
    capture.types[index] = entry.*.type;
    capture.sizes[index] = entry.*.size_bytes;
    out_continue.* = (capture.stop_after == 0) or (capture.count < capture.stop_after);
    return capture.forced_error;
}

fn internalFind(capture: *const ListCapture, name: []const u8) usize {
    for (0..capture.count) |i| {
        const entry_name = std.mem.sliceTo(&capture.names[i], 0);
        if (std.mem.eql(u8, entry_name, name)) {
            return i;
        }
    }
    return k_test_capture_entries;
}

fn internalListScript(
    fixture: *const PosixFixture,
    script: *ReaderScript,
    max_entries: u32,
    capture: *ListCapture,
    out_count: *u32,
    out_complete: *bool,
) !c.ra8_err_t {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fs_posix_test_set_directory_reader(internalScriptRead, script),
    );
    return c.fw_fs_listdir(
        &fixture.fs.names,
        "/",
        max_entries,
        internalCapture,
        capture,
        out_count,
        out_complete,
    );
}

fn internalExpectReadError(
    fixture: *const PosixFixture,
    script: *ReaderScript,
    expected: c.ra8_err_t,
) !void {
    var capture: ListCapture = .{};
    var count: u32 = std.math.maxInt(u32);
    var complete: bool = true;
    try std.testing.expectEqual(
        expected,
        try internalListScript(fixture, script, 8, &capture, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 0), count);
    try std.testing.expect(!complete);
}

fn internalGuardValidator(ctx: ?*anyopaque, staged: [*c]c.fw_fs_file_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = staged;
    return c.k_ra8_ok;
}
fn internalTestWorkspaceGuards(fs: *const c.fw_fs_t) !void {
    var work: [k_guard_work_bytes]u8 align(8) = @splat(0);
    var port = fs.streams;
    var file = std.mem.zeroes(c.fw_fs_file_t);
    port.caps.file_workspace_bytes = k_guard_need_bytes;
    port.caps.file_workspace_align = k_guard_good_align;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.fw_fs_open(&port, "/alpha", c.k_fw_fs_open_read, &file, null, k_guard_need_bytes),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.fw_fs_open(&port, "/alpha", c.k_fw_fs_open_read, &file, &work, k_guard_none),
    );
    port.caps.file_workspace_align = k_guard_no_align;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.fw_fs_open(&port, "/alpha", c.k_fw_fs_open_read, &file, &work, k_guard_need_bytes),
    );
    port.caps.file_workspace_align = k_guard_odd_align;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.fw_fs_open(&port, "/alpha", c.k_fw_fs_open_read, &file, &work, k_guard_need_bytes),
    );
    port.caps.file_workspace_align = k_guard_good_align;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_open(&port, "/alpha", c.k_fw_fs_open_read, &file, &work[k_guard_skew], k_guard_need_bytes),
    );
}

fn internalTestOpenGuards(fs: *const c.fw_fs_t) !void {
    var work: [k_guard_work_bytes]u8 align(8) = @splat(0);
    const unbound = std.mem.zeroes(c.fw_fs_stream_port_t);
    var file = std.mem.zeroes(c.fw_fs_file_t);
    const blank = std.mem.zeroes(c.fw_fs_t);
    var caps = std.mem.zeroes(c.fw_fs_caps_t);
    var count: u32 = 0;
    var complete: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.fw_fs_open(&unbound, "/alpha", c.k_fw_fs_open_read, &file, &work, k_guard_work_bytes),
    );
    file.is_open = true;
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.fw_fs_open(&fs.streams, "/alpha", c.k_fw_fs_open_read, &file, &work, k_guard_work_bytes),
    );
    file.is_open = false;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_open(&fs.streams, "/alpha", k_guard_bad_mode, &file, &work, k_guard_work_bytes),
    );
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_get_caps(null, &caps));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.fw_fs_get_caps(&blank, &caps));
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.fw_fs_listdir(&fs.names, "/alpha", k_guard_one, internalCapture, null, &count, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.fw_fs_listdir(&fs.names, "/alpha", k_guard_one, null, null, &count, &complete),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_listdir(&fs.names, "/", k_guard_none, internalCapture, null, &count, &complete),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_listdir(&fs.names, "relative", k_guard_one, internalCapture, null, &count, &complete),
    );
    file = .{ .iface = fs.streams.iface, .ctx = fs.streams.ctx, .is_open = true };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_tell(&file, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_file_size(&file, null));
}

fn internalTestNamespacePolicyGuards(fs: *const c.fw_fs_t) !void {
    var iface = fs.names.iface.?.*;
    var port = fs.names;
    var space = std.mem.zeroes(c.fw_fs_space_t);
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

fn internalTestTransactionBeginGuards(fs: *const c.fw_fs_t) !void {
    var work: [k_guard_work_bytes]u8 align(8) = @splat(0);
    var port = fs.transactions;
    var txn = std.mem.zeroes(c.fw_fs_transaction_t);
    port.caps.flags &= ~@as(u32, c.k_fw_fs_cap_transactions);
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.fw_fs_transaction_begin(&port, "/stage.bin", c.k_fw_fs_txn_create_new, &txn, &work, k_guard_work_bytes),
    );
    txn.active = true;
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.fw_fs_transaction_begin(&fs.transactions, "/stage.bin", c.k_fw_fs_txn_create_new, &txn, &work, k_guard_work_bytes),
    );
    txn.active = false;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_transaction_begin(&fs.transactions, "/stage.bin", k_guard_bad_policy, &txn, &work, k_guard_work_bytes),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_transaction_begin(&fs.transactions, "relative", c.k_fw_fs_txn_create_new, &txn, &work, k_guard_work_bytes),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_fs_transaction_begin(&fs.transactions, "/", c.k_fw_fs_txn_create_new, &txn, &work, k_guard_work_bytes),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.fw_fs_transaction_begin(&fs.transactions, "/stage.bin", c.k_fw_fs_txn_create_new, &txn, null, k_guard_work_bytes),
    );
}

fn internalTestTransactionStateGuards(fs: *const c.fw_fs_t) !void {
    var txn: c.fw_fs_transaction_t = .{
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
        c.fw_fs_transaction_validate(&txn, internalGuardValidator, null),
    );
}

fn internalTestBindGuards(fs: *const c.fw_fs_t) !void {
    var bound = std.mem.zeroes(c.fw_fs_t);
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
    caps.file_workspace_align = k_guard_no_align;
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
    caps.transaction_workspace_align = k_guard_odd_align;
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
    caps.path_max_bytes = k_guard_short_path;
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
        c.ra8_fs_posix_test_set_directory_reader(internalScriptRead, null),
    );
}

fn wrapCase1() !void {
    if (comptime !has_raw_support) return;
    var caps: c.fw_fs_caps_t = .{
        .path_max_bytes = c.k_fw_fs_path_cap,
        .name_max_bytes = k_guard_name_cap,
    };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_path_validate(null, "/"));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_path_validate(&caps, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_fs_path_validate(&caps, "/a\x01"));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_fs_path_validate(&caps, "/a\x7f"));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_fs_path_validate(&caps, "/abcdefghi"));
    caps.path_max_bytes = k_guard_tiny_path;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_fs_path_validate(&caps, "/abcdef"));
    caps.path_max_bytes = k_guard_short_path;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_path_validate(&caps, "/"));
    caps.path_max_bytes = k_guard_over_path_cap;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_path_validate(&caps, "/"));
    caps.path_max_bytes = c.k_fw_fs_path_cap;
    caps.name_max_bytes = @intCast(k_guard_none);
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_path_validate(&caps, "/"));
}

fn wrapCase2() !void {
    if (comptime !has_raw_support) return;
    const unbound = std.mem.zeroes(c.fw_fs_namespace_t);
    var stat = std.mem.zeroes(c.fw_fs_stat_t);
    var space = std.mem.zeroes(c.fw_fs_space_t);
    var count: u32 = 0;
    var complete: bool = false;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_stat(null, "/", &stat));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.fw_fs_stat(&unbound, "/", &stat));
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.fw_fs_listdir(null, "/", k_guard_one, internalCapture, null, &count, &complete),
    );
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_mkdir(null, "/x"));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_unlink(null, "/x"));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_rmdir(null, "/x"));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_rename(null, "/a", "/b", false));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_space(null, &space));
}

fn wrapCase3() !void {
    if (comptime !has_raw_support) return;
    var closed = std.mem.zeroes(c.fw_fs_file_t);
    var unbound: c.fw_fs_file_t = .{ .is_open = true };
    var byte: u8 = 0;
    var moved: u32 = 0;
    var scalar: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_read(null, &byte, k_guard_one, &moved));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_read(&closed, &byte, k_guard_one, &moved));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.fw_fs_read(&unbound, &byte, k_guard_one, &moved));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_write(&closed, &byte, k_guard_one, &moved));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_seek(&closed, k_guard_none));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_tell(&closed, &scalar));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_file_size(&closed, &scalar));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_sync(&closed));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_close(&closed));
}

fn wrapCase4() !void {
    if (comptime !has_raw_support) return;
    var inactive = std.mem.zeroes(c.fw_fs_transaction_t);
    var unbound: c.fw_fs_transaction_t = .{ .active = true };
    var byte: u8 = 0;
    var written: u32 = 0;
    var published: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.fw_fs_transaction_write(null, &byte, k_guard_one, &written),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.fw_fs_transaction_write(&inactive, &byte, k_guard_one, &written),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.fw_fs_transaction_write(&unbound, &byte, k_guard_one, &written),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_transaction_seek(&inactive, k_guard_none));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.fw_fs_transaction_validate(&inactive, internalGuardValidator, null),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_transaction_commit(&inactive, &published));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_fs_transaction_abort(&inactive));
}

fn wrapCase5() !void {
    if (comptime !has_raw_support) return;
    var fixture: PosixFixture = .{};
    try internalFixtureInit(&fixture);
    try internalTestWorkspaceGuards(&fixture.fs);
    try internalTestOpenGuards(&fixture.fs);
    try internalTestNamespacePolicyGuards(&fixture.fs);
    try internalTestTransactionBeginGuards(&fixture.fs);
    try internalTestTransactionStateGuards(&fixture.fs);
    try internalTestBindGuards(&fixture.fs);
    try internalFixtureDeinit(&fixture);
}

fn wrapCase6() !void {
    if (comptime !has_raw_support) return;
    var fixture: PosixFixture = .{};
    try internalFixtureInit(&fixture);
    var capture: ListCapture = .{};
    var count: u32 = 0;
    var complete: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_listdir(&fixture.fs.names, "/", 8, internalCapture, &capture, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 4), count);
    try std.testing.expect(complete);
    const alpha = internalFind(&capture, "alpha");
    const beta = internalFind(&capture, "beta");
    const shelf = internalFind(&capture, "shelf");
    const link = internalFind(&capture, "link");
    try std.testing.expect(alpha < k_test_capture_entries);
    try std.testing.expect(beta < k_test_capture_entries);
    try std.testing.expect(shelf < k_test_capture_entries);
    try std.testing.expect(link < k_test_capture_entries);
    try std.testing.expectEqual(c.k_fw_fs_node_file, capture.types[alpha]);
    try std.testing.expectEqual(@as(u64, s_file_bytes.len), capture.sizes[alpha]);
    try std.testing.expectEqual(c.k_fw_fs_node_directory, capture.types[shelf]);
    try std.testing.expectEqual(@as(u64, 0), capture.sizes[shelf]);
    try std.testing.expectEqual(c.k_fw_fs_node_symlink, capture.types[link]);
    try internalFixtureDeinit(&fixture);
}

fn wrapCase7() !void {
    if (comptime !has_raw_support) return;
    var fixture: PosixFixture = .{};
    try internalFixtureInit(&fixture);
    var records: [k_test_record_bytes]u8 = @splat(0);
    var cursor: u16 = 0;
    try internalRecordAppend(&records, &cursor, ".");
    try internalRecordAppend(&records, &cursor, "..");

    var empty: ReaderScript = .{ .step_count = 2 };
    empty.steps[0] = .{ .bytes = &records, .result = cursor, .err = 0 };
    empty.steps[1] = .{ .bytes = null, .result = 0, .err = 0 };
    var capture: ListCapture = .{};
    var count: u32 = std.math.maxInt(u32);
    var complete: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        try internalListScript(&fixture, &empty, 8, &capture, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 0), count);
    try std.testing.expect(complete);

    cursor = 0;
    try internalRecordAppend(&records, &cursor, "alpha");
    try internalRecordAppend(&records, &cursor, "shelf");
    try internalRecordAppend(&records, &cursor, "link");
    var mixed: ReaderScript = .{ .step_count = 3 };
    mixed.steps[0] = .{ .bytes = null, .result = -1, .err = c.EINTR };
    mixed.steps[1] = .{ .bytes = &records, .result = cursor, .err = 0 };
    mixed.steps[2] = .{ .bytes = null, .result = 0, .err = 0 };
    capture = .{};
    count = 0;
    complete = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        try internalListScript(&fixture, &mixed, 8, &capture, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 3), count);
    try std.testing.expect(complete);
    try std.testing.expectEqual(@as(u16, 3), mixed.next_step);
    try std.testing.expectEqualStrings("alpha", std.mem.sliceTo(&capture.names[0], 0));
    try std.testing.expectEqual(c.k_fw_fs_node_file, capture.types[0]);
    try std.testing.expectEqual(c.k_fw_fs_node_directory, capture.types[1]);
    try std.testing.expectEqual(c.k_fw_fs_node_symlink, capture.types[2]);
    try internalFixtureDeinit(&fixture);
}

fn wrapCase8() !void {
    if (comptime !has_raw_support) return;
    var fixture: PosixFixture = .{};
    try internalFixtureInit(&fixture);
    var records: [k_test_record_bytes]u8 = @splat(0);
    var cursor: u16 = 0;
    try internalRecordAppend(&records, &cursor, "alpha");
    try internalRecordAppend(&records, &cursor, "beta");
    try internalRecordAppend(&records, &cursor, "shelf");

    var script: ReaderScript = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = &records, .result = cursor, .err = 0 };
    var capture: ListCapture = .{ .stop_after = 1 };
    var count: u32 = 0;
    var complete: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        try internalListScript(&fixture, &script, 8, &capture, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 1), count);
    try std.testing.expect(!complete);

    script = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = &records, .result = cursor, .err = 0 };
    capture = .{ .forced_error = c.k_ra8_fail };
    count = 0;
    try std.testing.expectEqual(
        c.k_ra8_fail,
        try internalListScript(&fixture, &script, 8, &capture, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 1), count);
    try std.testing.expect(!complete);

    script = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = &records, .result = cursor, .err = 0 };
    capture = .{};
    count = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        try internalListScript(&fixture, &script, 2, &capture, &count, &complete),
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
        try internalListScript(&fixture, &script, 3, &capture, &count, &complete),
    );
    try std.testing.expectEqual(@as(u32, 3), count);
    try std.testing.expect(complete);
    try internalFixtureDeinit(&fixture);
}

fn wrapCase9() !void {
    if (comptime !has_raw_support) return;
    var fixture: PosixFixture = .{};
    try internalFixtureInit(&fixture);

    var script: ReaderScript = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = null, .result = -1, .err = c.EIO };
    try internalExpectReadError(&fixture, &script, c.k_ra8_fail);

    script = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = null, .result = -1, .err = 0 };
    try internalExpectReadError(&fixture, &script, c.k_ra8_err_invalid_state);

    script = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = null, .result = k_test_reader_capacity + 1, .err = 0 };
    try internalExpectReadError(&fixture, &script, c.k_ra8_err_invalid_state);

    var malformed: [k_test_record_bytes]u8 = @splat(0);
    script = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = &malformed, .result = @intCast(k_test_name_offset), .err = 0 };
    try internalExpectReadError(&fixture, &script, c.k_ra8_err_invalid_state);

    var record_bytes: u16 = 0;
    std.mem.writeInt(u16, malformed[k_test_reclen_offset..][0..2], record_bytes, .little);
    script = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = &malformed, .result = @intCast(internalRecordAlign(32)), .err = 0 };
    try internalExpectReadError(&fixture, &script, c.k_ra8_err_invalid_state);

    record_bytes = internalRecordAlign(32);
    std.mem.writeInt(u16, malformed[k_test_reclen_offset..][0..2], record_bytes, .little);
    if (comptime is_darwin) {
        std.mem.writeInt(u16, malformed[k_test_namlen_offset..][0..2], 3, .little);
    }
    @memset(malformed[k_test_name_offset..][0 .. @as(usize, record_bytes) - k_test_name_offset], 'x');
    script = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = &malformed, .result = record_bytes, .err = 0 };
    try internalExpectReadError(&fixture, &script, c.k_ra8_err_invalid_state);

    @memset(&malformed, 0);
    record_bytes = internalRecordAlign(@intCast(k_test_name_offset + 1));
    std.mem.writeInt(u16, malformed[k_test_reclen_offset..][0..2], record_bytes, .little);
    script = .{ .step_count = 1 };
    script.steps[0] = .{ .bytes = &malformed, .result = record_bytes, .err = 0 };
    try internalExpectReadError(&fixture, &script, c.k_ra8_err_invalid_state);

    var interrupted: ReaderScript = .{ .step_count = k_test_interrupted_reads };
    for (0..k_test_interrupted_reads) |i| {
        interrupted.steps[i] = .{ .bytes = null, .result = -1, .err = c.EINTR };
    }
    try internalExpectReadError(&fixture, &interrupted, c.k_ra8_err_busy);
    try internalFixtureDeinit(&fixture);
}

fn wrapCase10() !void {
    if (comptime !has_close_wrap) return;
    var fixture: PosixFixture = .{};
    try internalFixtureInit(&fixture);

    const made_private = c.mkdirat(fixture.state.root_fd, "private", k_test_directory_mode);
    const made_tmp = c.mkdirat(fixture.state.root_fd, "private/tmp", k_test_directory_mode);
    const before_first = c.open("/dev/null", c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    const before_second = c.open("/dev/null", c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    const closed_first = c.close(before_first);
    const closed_second = c.close(before_second);

    s_close_failure_fd = before_first;
    var alias_fd: c_int = -1;
    const status = c.priv_fs_posix_root_alias_open(fixture.state.root_fd, c.k_posix_root_alias_tmp, &alias_fd);
    const fault_selection = s_close_failure_fd;
    const after_first = c.open("/dev/null", c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    const after_second = c.open("/dev/null", c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    const after_close_first = c.close(after_first);
    const after_close_second = c.close(after_second);
    const removed_tmp = c.unlinkat(fixture.state.root_fd, "private/tmp", c.AT_REMOVEDIR);
    const removed_private = c.unlinkat(fixture.state.root_fd, "private", c.AT_REMOVEDIR);

    try internalFixtureDeinit(&fixture);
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
    s_close_failure_fd = dual_failure_fd;
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.priv_fs_posix_close_fd_preserve(&dual_failure_fd, c.k_ra8_err_busy),
    );
    try std.testing.expectEqual(@as(c_int, -1), dual_failure_fd);
    try std.testing.expectEqual(@as(c_int, -1), s_close_failure_fd);

    var cleanup_failure_fd = c.open("/dev/null", c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    try std.testing.expect(cleanup_failure_fd >= 0);
    s_close_failure_fd = cleanup_failure_fd;
    try std.testing.expectEqual(
        c.k_ra8_fail,
        c.priv_fs_posix_close_fd_preserve(&cleanup_failure_fd, c.k_ra8_ok),
    );
    try std.testing.expectEqual(@as(c_int, -1), cleanup_failure_fd);
    try std.testing.expectEqual(@as(c_int, -1), s_close_failure_fd);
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

export fn main() callconv(.c) c_int {
    runAllTests() catch return 1;
    return 0;
}

test "run wrapped cases" {
    try runAllTests();
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The fake VFS medium every `if_ra8_vfs` test runs against, every C symbol
//! the adapter links against, and the mount fixture the tests drive. The
//! medium is a fixed array of nodes with per-call return-code overrides and
//! call counters, so each test can force one native failure and observe
//! exactly what the adapter did with it.
//!
//! Every seam below the adapter is exported here, so the vtables exercise the
//! same link-time substitution the C suite gets from the real `ra8_io_vfs` and
//! `fw_fs`. `fw_fs_bind` captures what the adapter published, which is how
//! the tests reach the otherwise file-private vtables. No test blocks live
//! here: each test root imports this module and drives it.

const std = @import("std");
const abi = @import("abi");
const core = abi.core;

// Fake VFS medium.

const max_nodes = 12;
const node_name_cap = 64;
const node_data_cap = 128;

const Node = struct {
    used: bool = false,
    name: [node_name_cap]u8 = @splat(0),
    is_dir: bool = false,
    data: [node_data_cap]u8 = @splat(0),
    length: u32 = 0,
};

const Handle = struct {
    used: bool = false,
    node: usize = 0,
    offset: u64 = 0,
};

const err_not_found: u16 = 0x10B;

var fake_nodes: [max_nodes]Node = undefined;
var fake_handles: [4]Handle = undefined;

pub var fake_stat_rc: u16 = 0;
var fake_open_rc: u16 = 0;
pub var fake_rename_rc: u16 = 0;
var fake_mkdir_rc: u16 = 0;
pub var fake_unlink_rc: u16 = 0;
var fake_rmdir_rc: u16 = 0;
pub var fake_listdir_rc: u16 = 0;
pub var fake_space_rc: u16 = 0;
pub var fake_requirements_rc: u16 = 0;
var fake_dir_open_rc: u16 = 0;
var fake_dir_close_rc: u16 = 0;
pub var fake_read_rc: u16 = 0;
pub var fake_write_rc: u16 = 0;
var fake_seek_rc: u16 = 0;
pub var fake_close_rc: u16 = 0;
pub var fake_bind_rc: u16 = 0;

pub var fake_req_bytes: u32 = 640;
pub var fake_req_align: u8 = 8;
var fake_req_max_open: u16 = 2;

pub var fake_last_path: [core.full_path_cap]u8 = undefined;
pub var fake_last_path_b: [core.full_path_cap]u8 = undefined;
pub var fake_last_dir_workspace: usize = 0;
pub var fake_last_dir_bytes: u32 = 0;
pub var fake_last_open_mode: u8 = 0xFF;

pub var fake_stat_calls: u32 = 0;
pub var fake_open_calls: u32 = 0;
pub var fake_rename_calls: u32 = 0;
pub var fake_unlink_calls: u32 = 0;
pub var fake_close_calls: u32 = 0;
pub var fake_mkdir_calls: u32 = 0;
pub var fake_rmdir_calls: u32 = 0;

var fake_bound_names: ?*const abi.NamespaceIface = null;
var fake_bound_stream: ?*const abi.StreamIface = null;
var fake_bound_txn: ?*const abi.TransactionIface = null;
pub var fake_bound_ctx: ?*anyopaque = null;
pub var fake_bound_caps: core.Caps = .{};
pub var fake_bind_calls: u32 = 0;

var fake_dir_cursor: usize = 0;

fn record(dst: *[core.full_path_cap]u8, path: [*:0]const u8) void {
    const length = core.len(path, core.full_path_cap - 1);
    @memset(dst, 0);
    @memcpy(dst[0..length], path[0..length]);
}

pub fn pathEq(dst: *const [core.full_path_cap]u8, want: []const u8) bool {
    return std.mem.eql(u8, dst[0..want.len], want) and dst[want.len] == 0;
}

pub fn findNode(path: [*:0]const u8) ?usize {
    const length = core.len(path, node_name_cap);
    for (&fake_nodes, 0..) |*node, index| {
        if (!node.used) continue;
        if (core.len(&node.name, node_name_cap) != length) continue;
        if (std.mem.eql(u8, node.name[0..length], path[0..length])) return index;
    }
    return null;
}

pub fn addNode(name: []const u8, is_dir: bool, payload: []const u8) usize {
    for (&fake_nodes, 0..) |*node, index| {
        if (node.used) continue;
        node.* = .{};
        node.used = true;
        node.is_dir = is_dir;
        @memcpy(node.name[0..name.len], name);
        @memcpy(node.data[0..payload.len], payload);
        node.length = @intCast(payload.len);
        return index;
    }
    unreachable;
}

const fake_hooks: abi.Hooks = .{
    .vfs_mkdir = ra8_io_vfs_mkdir,
    .vfs_unlink = ra8_io_vfs_unlink,
    .vfs_rmdir = ra8_io_vfs_rmdir,
    .vfs_stat = ra8_io_vfs_stat,
    .vfs_open = ra8_io_vfs_open,
    .vfs_rename = ra8_io_vfs_rename,
    .vfs_listdir = ra8_io_vfs_listdir,
    .vfs_free_space = ra8_io_vfs_free_space,
    .vfs_dir_requirements = ra8_io_vfs_dir_requirements,
    .vfs_dir_open = ra8_io_vfs_dir_open,
    .vfs_dir_next = ra8_io_vfs_dir_next,
    .vfs_dir_close = ra8_io_vfs_dir_close,
    .fs_read = ra8_fs_read,
    .fs_write = ra8_fs_write,
    .fs_seek = ra8_fs_seek,
    .fs_tell = ra8_fs_tell,
    .fs_size = ra8_fs_size,
    .fs_close = ra8_fs_close,
    .if_fs_bind = fw_fs_bind,
    .if_fs_close = fw_fs_close,
};

pub fn resetMedium() void {
    abi.setHooks(fake_hooks);
    for (&fake_nodes) |*node| node.* = .{};
    for (&fake_handles) |*handle| handle.* = .{};
    fake_stat_rc = 0;
    fake_open_rc = 0;
    fake_rename_rc = 0;
    fake_mkdir_rc = 0;
    fake_unlink_rc = 0;
    fake_rmdir_rc = 0;
    fake_listdir_rc = 0;
    fake_space_rc = 0;
    fake_requirements_rc = 0;
    fake_dir_open_rc = 0;
    fake_dir_close_rc = 0;
    fake_read_rc = 0;
    fake_write_rc = 0;
    fake_seek_rc = 0;
    fake_close_rc = 0;
    fake_bind_rc = 0;
    fake_req_bytes = 640;
    fake_req_align = 8;
    fake_req_max_open = 2;
    @memset(&fake_last_path, 0);
    @memset(&fake_last_path_b, 0);
    fake_last_dir_workspace = 0;
    fake_last_dir_bytes = 0;
    fake_last_open_mode = 0xFF;
    fake_stat_calls = 0;
    fake_open_calls = 0;
    fake_rename_calls = 0;
    fake_unlink_calls = 0;
    fake_close_calls = 0;
    fake_mkdir_calls = 0;
    fake_rmdir_calls = 0;
    fake_bound_names = null;
    fake_bound_stream = null;
    fake_bound_txn = null;
    fake_bound_ctx = null;
    fake_bound_caps = .{};
    fake_bind_calls = 0;
    fake_dir_cursor = 0;
}

// Exported seams.

fn ra8_io_vfs_stat(path: [*:0]const u8, out: *core.NativeStat) u16 {
    fake_stat_calls += 1;
    record(&fake_last_path, path);
    if (fake_stat_rc != 0) return fake_stat_rc;
    out.* = .{};
    out.created = .{
        .value = .{ .year = 2026, .month = 9, .day = 17, .centisecond = 25 },
        .valid = true,
        .utc_offset_valid = false,
    };
    if (findNode(path)) |index| {
        const node = &fake_nodes[index];
        out.exists = true;
        out.is_directory = node.is_dir;
        out.attr = if (node.is_dir) core.fs_attr_directory else 0x20;
        out.size_bytes = node.length;
    }
    return 0;
}

fn ra8_io_vfs_open(
    path: [*:0]const u8,
    mode: u8,
    out_file: *?*anyopaque,
) u16 {
    fake_open_calls += 1;
    fake_last_open_mode = mode;
    record(&fake_last_path, path);
    if (fake_open_rc != 0) return fake_open_rc;
    var index = findNode(path);
    if (index == null) {
        if (mode == core.fs_mode_read) return err_not_found;
        const length = core.len(path, node_name_cap);
        index = addNode(path[0..length], false, "");
    } else if (mode == core.fs_mode_write) {
        fake_nodes[index.?].length = 0;
    }
    for (&fake_handles) |*handle| {
        if (handle.used) continue;
        handle.* = .{
            .used = true,
            .node = index.?,
            .offset = if (mode == core.fs_mode_append) fake_nodes[index.?].length else 0,
        };
        out_file.* = @ptrCast(handle);
        return 0;
    }
    return core.err_no_mem;
}

fn handleOf(file: ?*anyopaque) ?*Handle {
    if (file == null) return null;
    return @ptrCast(@alignCast(file.?));
}

fn ra8_fs_read(
    file: ?*anyopaque,
    buf: [*]u8,
    max_len: u32,
    got_len: *u32,
) u16 {
    if (fake_read_rc != 0) return fake_read_rc;
    const handle = handleOf(file) orelse return core.err_invalid_state;
    const node = &fake_nodes[handle.node];
    const remaining: u32 = node.length - @as(u32, @intCast(handle.offset));
    const take = @min(max_len, remaining);
    @memcpy(buf[0..take], node.data[@intCast(handle.offset)..][0..take]);
    handle.offset += take;
    got_len.* = take;
    return 0;
}

fn ra8_fs_write(file: ?*anyopaque, buf: [*]const u8, length: u32) u16 {
    if (fake_write_rc != 0) return fake_write_rc;
    const handle = handleOf(file) orelse return core.err_invalid_state;
    const node = &fake_nodes[handle.node];
    const start: u32 = @intCast(handle.offset);
    if (start + length > node_data_cap) return core.err_no_mem;
    @memcpy(node.data[start..][0..length], buf[0..length]);
    handle.offset += length;
    if (handle.offset > node.length) node.length = @intCast(handle.offset);
    return 0;
}

fn ra8_fs_seek(file: ?*anyopaque, offset_bytes: u64) u16 {
    if (fake_seek_rc != 0) return fake_seek_rc;
    const handle = handleOf(file) orelse return core.err_invalid_state;
    handle.offset = offset_bytes;
    return 0;
}

fn ra8_fs_tell(file: ?*anyopaque, out_offset: *u64) u16 {
    const handle = handleOf(file) orelse return core.err_invalid_state;
    out_offset.* = handle.offset;
    return 0;
}

fn ra8_fs_size(file: ?*anyopaque, out_bytes: *u64) u16 {
    const handle = handleOf(file) orelse return core.err_invalid_state;
    out_bytes.* = fake_nodes[handle.node].length;
    return 0;
}

fn ra8_fs_close(file: ?*anyopaque) u16 {
    fake_close_calls += 1;
    if (fake_close_rc != 0) return fake_close_rc;
    const handle = handleOf(file) orelse return core.err_invalid_state;
    handle.used = false;
    return 0;
}

fn ra8_io_vfs_rename(old_path: [*:0]const u8, new_path: [*:0]const u8) u16 {
    fake_rename_calls += 1;
    record(&fake_last_path, old_path);
    record(&fake_last_path_b, new_path);
    if (fake_rename_rc != 0) return fake_rename_rc;
    const source = findNode(old_path) orelse return err_not_found;
    if (findNode(new_path) != null) return core.err_exists;
    const length = core.len(new_path, node_name_cap);
    @memset(&fake_nodes[source].name, 0);
    @memcpy(fake_nodes[source].name[0..length], new_path[0..length]);
    return 0;
}

fn ra8_io_vfs_mkdir(path: [*:0]const u8) u16 {
    fake_mkdir_calls += 1;
    record(&fake_last_path, path);
    if (fake_mkdir_rc != 0) return fake_mkdir_rc;
    const length = core.len(path, node_name_cap);
    _ = addNode(path[0..length], true, "");
    return 0;
}

fn ra8_io_vfs_unlink(path: [*:0]const u8) u16 {
    fake_unlink_calls += 1;
    record(&fake_last_path, path);
    if (fake_unlink_rc != 0) return fake_unlink_rc;
    const index = findNode(path) orelse return err_not_found;
    fake_nodes[index].used = false;
    return 0;
}

fn ra8_io_vfs_rmdir(path: [*:0]const u8) u16 {
    fake_rmdir_calls += 1;
    record(&fake_last_path, path);
    return fake_rmdir_rc;
}

fn ra8_io_vfs_listdir(
    path: [*:0]const u8,
    cb: *const fn ([*:0]const u8, u8, u64, ?*anyopaque) callconv(.c) void,
    ctx: ?*anyopaque,
) u16 {
    record(&fake_last_path, path);
    for (&fake_nodes) |*node| {
        if (!node.used) continue;
        const attr: u8 = if (node.is_dir) core.fs_attr_directory else 0x20;
        cb(@ptrCast(&node.name), attr, node.length, ctx);
    }
    return fake_listdir_rc;
}

fn ra8_io_vfs_free_space(name: [*:0]const u8, out: *core.NativeSpace) u16 {
    record(&fake_last_path, name);
    if (fake_space_rc != 0) return fake_space_rc;
    out.* = .{
        .total_bytes = 4096,
        .free_bytes = 1024,
        .used_bytes = 3072,
        .bytes_per_cluster = 512,
    };
    return 0;
}

fn ra8_io_vfs_dir_requirements(
    path: [*:0]const u8,
    out_bytes: *u32,
    out_align: *u8,
    out_max_open: *u16,
) u16 {
    record(&fake_last_path, path);
    if (fake_requirements_rc != 0) return fake_requirements_rc;
    out_bytes.* = fake_req_bytes;
    out_align.* = fake_req_align;
    out_max_open.* = fake_req_max_open;
    return 0;
}

fn ra8_io_vfs_dir_open(
    path: [*:0]const u8,
    directory: *core.NativeDir,
    workspace: ?*anyopaque,
    workspace_bytes: u32,
) u16 {
    record(&fake_last_path, path);
    fake_last_dir_workspace = @intFromPtr(workspace);
    fake_last_dir_bytes = workspace_bytes;
    if (fake_dir_open_rc != 0) return fake_dir_open_rc;
    directory.state = workspace;
    directory.state_bytes = workspace_bytes;
    directory.is_open = true;
    fake_dir_cursor = 0;
    return 0;
}

fn ra8_io_vfs_dir_next(
    directory: *core.NativeDir,
    out: *core.NativeDirent,
    out_entry: *bool,
) u16 {
    _ = directory;
    out_entry.* = false;
    while (fake_dir_cursor < max_nodes) {
        const node = &fake_nodes[fake_dir_cursor];
        fake_dir_cursor += 1;
        if (!node.used) continue;
        out.* = core.NativeDirent{};
        const length = core.len(&node.name, node_name_cap);
        @memcpy(out.name[0..length], node.name[0..length]);
        out.size_bytes = node.length;
        out.attr = if (node.is_dir) core.fs_attr_directory else 0x20;
        out_entry.* = true;
        return 0;
    }
    return 0;
}

fn ra8_io_vfs_dir_close(directory: *core.NativeDir) u16 {
    directory.is_open = false;
    return fake_dir_close_rc;
}

fn fw_fs_bind(
    out: *abi.Fs,
    namespace_iface: *const abi.NamespaceIface,
    stream_iface: *const abi.StreamIface,
    transaction_iface: *const abi.TransactionIface,
    ctx: ?*anyopaque,
    caps: *const core.Caps,
) u16 {
    fake_bind_calls += 1;
    fake_bound_names = namespace_iface;
    fake_bound_stream = stream_iface;
    fake_bound_txn = transaction_iface;
    fake_bound_ctx = ctx;
    fake_bound_caps = caps.*;
    if (fake_bind_rc != 0) return fake_bind_rc;
    out.* = .{
        .names = .{ .iface = namespace_iface, .ctx = ctx, .caps = caps.* },
        .streams = .{ .iface = stream_iface, .ctx = ctx, .caps = caps.* },
        .transactions = .{ .iface = transaction_iface, .ctx = ctx, .caps = caps.* },
        .caps = caps.*,
    };
    return 0;
}

fn fw_fs_close(file: *abi.File) u16 {
    const iface = file.iface orelse return core.err_invalid_state;
    const closer = iface.close orelse return core.err_not_supported;
    const result = closer(file.ctx, file.state);
    file.is_open = false;
    return result;
}

// Fixture.

pub const Fixture = struct {
    fs: abi.Fs = .{},
    state: abi.State = undefined,
    mount: abi.Mount = .{},
};

pub fn mountedFat(fixture: *Fixture, removable: bool) u16 {
    resetMedium();
    fixture.mount = .{ .in_use = 1, .fs_type = 16 };
    const cfg = abi.Config{
        .mount_name = "ram",
        .mount = &fixture.mount,
        .removable_media = removable,
    };
    return abi.fw_fs_ra8_vfs_init(&fixture.fs, &fixture.state, &cfg);
}

pub fn names() *const abi.NamespaceIface {
    return fake_bound_names.?;
}

pub fn streams() *const abi.StreamIface {
    return fake_bound_stream.?;
}

pub fn txns() *const abi.TransactionIface {
    return fake_bound_txn.?;
}

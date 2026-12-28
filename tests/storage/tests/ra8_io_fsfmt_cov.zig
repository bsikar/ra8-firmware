//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Validation and capability-consistency vectors for filesystem formats.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");
const c = @import("fs_test_bridge.zig");

fn logSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

fn covProbe(backend: ?*const c.Ra8FsBackend) callconv(.c) bool {
    return backend.?.*.ctx != null;
}

fn covMount(backend: ?*const c.Ra8FsBackend, out_mount: ?*?*anyopaque) callconv(.c) c.Ra8Err {
    out_mount.?.* = backend.?.*.ctx;
    return c.ok;
}

fn covUnmount(mount_ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    _ = mount_ctx;
    return c.ok;
}

fn covOpen(mount_ctx: ?*anyopaque, path: [*:0]const u8, mode: c.Ra8FsMode, out_file: ?*?*anyopaque) callconv(.c) c.Ra8Err {
    _ = path;
    _ = mode;
    out_file.?.* = mount_ctx;
    return c.ok;
}

fn covClose(file_ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    _ = file_ctx;
    return c.ok;
}

fn covRead(file_ctx: ?*anyopaque, buf: ?*anyopaque, bytes: u32, out_read: ?*u32) callconv(.c) c.Ra8Err {
    _ = file_ctx;
    _ = buf;
    _ = bytes;
    out_read.?.* = 0;
    return c.ok;
}

fn covWrite(file_ctx: ?*anyopaque, buf: ?*const anyopaque, bytes: u32) callconv(.c) c.Ra8Err {
    _ = file_ctx;
    _ = buf;
    _ = bytes;
    return c.ok;
}

fn covSeek(file_ctx: ?*anyopaque, offset: u64) callconv(.c) c.Ra8Err {
    _ = file_ctx;
    _ = offset;
    return c.ok;
}

fn covTell(file_ctx: ?*const anyopaque, out_offset: ?*u64) callconv(.c) c.Ra8Err {
    _ = file_ctx;
    out_offset.?.* = 0;
    return c.ok;
}

fn covSize(file_ctx: ?*const anyopaque, out_size: ?*u64) callconv(.c) c.Ra8Err {
    _ = file_ctx;
    out_size.?.* = 0;
    return c.ok;
}

fn covStat(mount_ctx: ?*anyopaque, path: [*:0]const u8, out: *ra8_io.vfs_namespace.FsStat) callconv(.c) c.Ra8Err {
    _ = mount_ctx;
    _ = path;
    out.* = .{};
    return c.ok;
}

fn covListdir(mount_ctx: ?*anyopaque, path: [*:0]const u8, cb: ra8_io.vfs_namespace.ListdirCb, cb_ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    _ = mount_ctx;
    _ = path;
    _ = cb;
    _ = cb_ctx;
    return c.ok;
}

fn covDirOpen(mount_ctx: ?*anyopaque, path: [*:0]const u8, dir_state: *anyopaque, state_bytes: u32) callconv(.c) c.Ra8Err {
    _ = mount_ctx;
    _ = path;
    _ = dir_state;
    _ = state_bytes;
    return c.ok;
}

fn covDirNext(dir_state: ?*anyopaque, out: *anyopaque, out_entry: *bool) callconv(.c) c.Ra8Err {
    _ = dir_state;
    const ent: *c.Ra8FsDirent = @ptrCast(@alignCast(out));
    ent.* = .{};
    out_entry.* = false;
    return c.ok;
}

fn covDirClose(dir_state: ?*anyopaque) callconv(.c) c.Ra8Err {
    _ = dir_state;
    return c.ok;
}

const valid_ops: ra8_io.fsfmt.Ops = .{
    .probe = @ptrCast(&covProbe),
    .mount = @ptrCast(&covMount),
    .unmount = @ptrCast(&covUnmount),
    .open = @ptrCast(&covOpen),
    .close = @ptrCast(&covClose),
    .read = @ptrCast(&covRead),
    .write = @ptrCast(&covWrite),
    .seek = @ptrCast(&covSeek),
    .tell = @ptrCast(&covTell),
    .size = @ptrCast(&covSize),
    .stat = covStat,
    .listdir = covListdir,
    .dir_open = covDirOpen,
    .dir_next = covDirNext,
    .dir_close = covDirClose,
};

const valid_format: ra8_io.fsfmt.Format = .{
    .name = "covfs",
    .ops = &valid_ops,
};

test "fsfmt required ops validation" {
    fw_core.log.setByteSink(logSink, null);
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_init());
    try std.testing.expectEqual(c.null_ptr, ra8_io.fsfmt.ra8_io_fsfmt_register(null));

    var fmt = valid_format;
    fmt.name = null;
    try std.testing.expectEqual(c.null_ptr, ra8_io.fsfmt.ra8_io_fsfmt_register(&fmt));
    const fmt_null_ops: extern struct {
        name: ?[*:0]const u8 = "covfs",
        caps: ra8_io.fsfmt.Caps = .{},
        ops: ?*const ra8_io.fsfmt.Ops = null,
    } = .{};
    try std.testing.expectEqual(c.null_ptr, ra8_io.fsfmt.ra8_io_fsfmt_register(@ptrCast(&fmt_null_ops)));

    const required_fields = [_][]const u8{
        "probe", "mount", "unmount", "open", "close",   "read",
        "seek",  "tell",  "size",    "stat", "listdir",
    };
    inline for (required_fields) |field_name| {
        var ops = valid_ops;
        @field(ops, field_name) = null;
        fmt = valid_format;
        fmt.ops = &ops;
        try std.testing.expectEqual(c.null_ptr, ra8_io.fsfmt.ra8_io_fsfmt_register(&fmt));
    }
}

test "fsfmt capability consistency" {
    fw_core.log.setByteSink(logSink, null);
    const cap_pairs = [_]struct { cap: []const u8, op: []const u8 }{
        .{ .cap = "supports_streaming_write", .op = "write" },
        .{ .cap = "supports_mkdir", .op = "mkdir" },
        .{ .cap = "supports_rmdir", .op = "rmdir" },
        .{ .cap = "supports_free_space", .op = "free_space" },
        .{ .cap = "supports_sync", .op = "sync" },
        .{ .cap = "atomic_rename", .op = "rename" },
    };
    inline for (cap_pairs) |pair| {
        try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_init());
        var ops = valid_ops;
        @field(ops, pair.op) = null;
        var fmt = valid_format;
        @field(fmt.caps, pair.cap) = true;
        fmt.ops = &ops;
        try std.testing.expectEqual(c.invalid_arg, ra8_io.fsfmt.ra8_io_fsfmt_register(&fmt));
    }

    var fmt = valid_format;
    fmt.caps.supports_dir_cursor = true;
    fmt.caps.directory_workspace_bytes = 1;
    fmt.caps.max_open_directories = 1;
    fmt.caps.directory_workspace_align = 1;
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_init());
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_register(&fmt));

    inline for ([_][]const u8{ "dir_open", "dir_next", "dir_close" }) |member| {
        try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_init());
        var ops = valid_ops;
        @field(ops, member) = null;
        fmt.ops = &ops;
        try std.testing.expectEqual(c.invalid_arg, ra8_io.fsfmt.ra8_io_fsfmt_register(&fmt));
    }

    var ops = valid_ops;
    fmt.ops = &ops;
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_init());
    fmt.caps.directory_workspace_bytes = 0;
    try std.testing.expectEqual(c.invalid_arg, ra8_io.fsfmt.ra8_io_fsfmt_register(&fmt));
    fmt.caps.directory_workspace_bytes = 1;
    fmt.caps.max_open_directories = 0;
    try std.testing.expectEqual(c.invalid_arg, ra8_io.fsfmt.ra8_io_fsfmt_register(&fmt));
    fmt.caps.max_open_directories = 1;
    fmt.caps.directory_workspace_align = 0;
    try std.testing.expectEqual(c.invalid_arg, ra8_io.fsfmt.ra8_io_fsfmt_register(&fmt));
    fmt.caps.directory_workspace_align = 3;
    try std.testing.expectEqual(c.invalid_arg, ra8_io.fsfmt.ra8_io_fsfmt_register(&fmt));

    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_init());
    fmt = valid_format;
    fmt.caps.durable_sync = true;
    try std.testing.expectEqual(c.invalid_arg, ra8_io.fsfmt.ra8_io_fsfmt_register(&fmt));
}

test "fsfmt registry boundaries" {
    fw_core.log.setByteSink(logSink, null);
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_init());
    for (2..ra8_io.fsfmt.max_formats) |_| {
        try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_register(&valid_format));
    }
    try std.testing.expectEqual(c.no_mem, ra8_io.fsfmt.ra8_io_fsfmt_register(&valid_format));

    var out: ?*const ra8_io.fsfmt.Format = null;
    try std.testing.expectEqual(c.null_ptr, ra8_io.fsfmt.ra8_io_fsfmt_get_builtin(@backingInt(c.ra8_fs_type_fat16), null));
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_get_builtin(@backingInt(c.ra8_fs_type_fat12), &out));
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_get_builtin(@backingInt(c.ra8_fs_type_fat16), &out));
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_get_builtin(@backingInt(c.ra8_fs_type_fat32), &out));
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_get_builtin(@backingInt(c.ra8_fs_type_exfat), &out));
    try std.testing.expectEqual(c.invalid_arg, ra8_io.fsfmt.ra8_io_fsfmt_get_builtin(@backingInt(c.ra8_fs_type_unknown), &out));

    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_init());
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_register(&valid_format));
    var backend: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.null_ptr, ra8_io.fsfmt.ra8_io_fsfmt_probe(null, &out));
    try std.testing.expectEqual(c.null_ptr, ra8_io.fsfmt.ra8_io_fsfmt_probe(&backend, null));
    try std.testing.expectEqual(c.not_found, ra8_io.fsfmt.ra8_io_fsfmt_probe(&backend, &out));
    var marker: u8 = 1;
    backend.ctx = &marker;
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_probe(&backend, &out));
    try std.testing.expect(out == @as(?*const ra8_io.fsfmt.Format, &valid_format));
}

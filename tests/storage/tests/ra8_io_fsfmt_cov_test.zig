//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Validation and capability-consistency vectors for filesystem formats.

const std = @import("std");
const c = @import("storage_test_compat");

fn logSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

fn covProbe(backend: [*c]const c.ra8_fs_backend_t) callconv(.c) bool {
    return backend.*.ctx != null;
}

fn covMount(backend: [*c]const c.ra8_fs_backend_t, out_mount: [*c]?*anyopaque) callconv(.c) c.ra8_err_t {
    out_mount.* = backend.*.ctx;
    return c.k_ra8_ok;
}

fn covUnmount(mount_ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    _ = mount_ctx;
    return c.k_ra8_ok;
}

fn covOpen(mount_ctx: ?*anyopaque, path: [*c]const u8, mode: c.ra8_fs_mode_t, out_file: [*c]?*anyopaque) callconv(.c) c.ra8_err_t {
    _ = path;
    _ = mode;
    out_file.* = mount_ctx;
    return c.k_ra8_ok;
}

fn covClose(file_ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    _ = file_ctx;
    return c.k_ra8_ok;
}

fn covRead(file_ctx: ?*anyopaque, buf: ?*anyopaque, bytes: u32, out_read: [*c]u32) callconv(.c) c.ra8_err_t {
    _ = file_ctx;
    _ = buf;
    _ = bytes;
    out_read.* = 0;
    return c.k_ra8_ok;
}

fn covWrite(file_ctx: ?*anyopaque, buf: ?*const anyopaque, bytes: u32) callconv(.c) c.ra8_err_t {
    _ = file_ctx;
    _ = buf;
    _ = bytes;
    return c.k_ra8_ok;
}

fn covSeek(file_ctx: ?*anyopaque, offset: u64) callconv(.c) c.ra8_err_t {
    _ = file_ctx;
    _ = offset;
    return c.k_ra8_ok;
}

fn covTell(file_ctx: ?*const anyopaque, out_offset: [*c]u64) callconv(.c) c.ra8_err_t {
    _ = file_ctx;
    out_offset.* = 0;
    return c.k_ra8_ok;
}

fn covSize(file_ctx: ?*const anyopaque, out_size: [*c]u64) callconv(.c) c.ra8_err_t {
    _ = file_ctx;
    out_size.* = 0;
    return c.k_ra8_ok;
}

fn covStat(mount_ctx: ?*anyopaque, path: [*c]const u8, out: [*c]c.ra8_fs_stat_t) callconv(.c) c.ra8_err_t {
    _ = mount_ctx;
    _ = path;
    out.* = .{};
    return c.k_ra8_ok;
}

fn covListdir(mount_ctx: ?*anyopaque, path: [*c]const u8, cb: c.ra8_fs_listdir_cb_t, cb_ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    _ = mount_ctx;
    _ = path;
    _ = cb;
    _ = cb_ctx;
    return c.k_ra8_ok;
}

fn covDirOpen(mount_ctx: ?*anyopaque, path: [*c]const u8, dir_state: ?*anyopaque, state_bytes: u32) callconv(.c) c.ra8_err_t {
    _ = mount_ctx;
    _ = path;
    _ = dir_state;
    _ = state_bytes;
    return c.k_ra8_ok;
}

fn covDirNext(dir_state: ?*anyopaque, out: [*c]c.ra8_fs_dirent_t, out_entry: [*c]bool) callconv(.c) c.ra8_err_t {
    _ = dir_state;
    out.* = .{};
    out_entry.* = false;
    return c.k_ra8_ok;
}

fn covDirClose(dir_state: ?*anyopaque) callconv(.c) c.ra8_err_t {
    _ = dir_state;
    return c.k_ra8_ok;
}

const s_valid_ops: c.ra8_io_fsfmt_ops_t = .{
    .probe = covProbe,
    .mount = covMount,
    .unmount = covUnmount,
    .open = covOpen,
    .close = covClose,
    .read = covRead,
    .write = covWrite,
    .seek = covSeek,
    .tell = covTell,
    .size = covSize,
    .stat = covStat,
    .listdir = covListdir,
    .dir_open = covDirOpen,
    .dir_next = covDirNext,
    .dir_close = covDirClose,
};

const s_valid_format: c.ra8_io_fsfmt_t = .{
    .name = "covfs",
    .ops = &s_valid_ops,
};

test "fsfmt required ops validation" {
    c.ra8_log_set_byte_sink(logSink, null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_init());
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_fsfmt_register(null));

    var fmt = s_valid_format;
    fmt.name = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_fsfmt_register(&fmt));
    fmt = s_valid_format;
    fmt.ops = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_fsfmt_register(&fmt));

    const required_fields = [_][]const u8{
        "probe", "mount", "unmount", "open", "close",   "read",
        "seek",  "tell",  "size",    "stat", "listdir",
    };
    inline for (required_fields) |field_name| {
        var ops = s_valid_ops;
        @field(ops, field_name) = null;
        fmt = s_valid_format;
        fmt.ops = &ops;
        try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_fsfmt_register(&fmt));
    }
}

test "fsfmt capability consistency" {
    c.ra8_log_set_byte_sink(logSink, null);
    const cap_pairs = [_]struct { cap: []const u8, op: []const u8 }{
        .{ .cap = "supports_streaming_write", .op = "write" },
        .{ .cap = "supports_mkdir", .op = "mkdir" },
        .{ .cap = "supports_rmdir", .op = "rmdir" },
        .{ .cap = "supports_free_space", .op = "free_space" },
        .{ .cap = "supports_sync", .op = "sync" },
        .{ .cap = "atomic_rename", .op = "rename" },
    };
    inline for (cap_pairs) |pair| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_init());
        var ops = s_valid_ops;
        @field(ops, pair.op) = null;
        var fmt = s_valid_format;
        @field(fmt.caps, pair.cap) = true;
        fmt.ops = &ops;
        try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_fsfmt_register(&fmt));
    }

    var fmt = s_valid_format;
    fmt.caps.supports_dir_cursor = true;
    fmt.caps.directory_workspace_bytes = 1;
    fmt.caps.max_open_directories = 1;
    fmt.caps.directory_workspace_align = 1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_register(&fmt));

    inline for ([_][]const u8{ "dir_open", "dir_next", "dir_close" }) |member| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_init());
        var ops = s_valid_ops;
        @field(ops, member) = null;
        fmt.ops = &ops;
        try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_fsfmt_register(&fmt));
    }

    var ops = s_valid_ops;
    fmt.ops = &ops;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_init());
    fmt.caps.directory_workspace_bytes = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_fsfmt_register(&fmt));
    fmt.caps.directory_workspace_bytes = 1;
    fmt.caps.max_open_directories = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_fsfmt_register(&fmt));
    fmt.caps.max_open_directories = 1;
    fmt.caps.directory_workspace_align = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_fsfmt_register(&fmt));
    fmt.caps.directory_workspace_align = 3;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_fsfmt_register(&fmt));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_init());
    fmt = s_valid_format;
    fmt.caps.durable_sync = true;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_fsfmt_register(&fmt));
}

test "fsfmt registry boundaries" {
    c.ra8_log_set_byte_sink(logSink, null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_init());
    for (2..c.k_ra8_io_fsfmt_max) |_| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_register(&s_valid_format));
    }
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_io_fsfmt_register(&s_valid_format));

    var out: [*c]const c.ra8_io_fsfmt_t = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_fsfmt_get_builtin(c.k_ra8_fs_type_fat16, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_get_builtin(c.k_ra8_fs_type_fat12, &out));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_get_builtin(c.k_ra8_fs_type_fat16, &out));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_get_builtin(c.k_ra8_fs_type_fat32, &out));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_get_builtin(c.k_ra8_fs_type_exfat, &out));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_fsfmt_get_builtin(c.k_ra8_fs_type_unknown, &out));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_register(&s_valid_format));
    var backend: c.ra8_fs_backend_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_fsfmt_probe(null, &out));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_fsfmt_probe(&backend, null));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_io_fsfmt_probe(&backend, &out));
    var marker: u8 = 1;
    backend.ctx = &marker;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_probe(&backend, &out));
    try std.testing.expect(out == @as([*c]const c.ra8_io_fsfmt_t, &s_valid_format));
}

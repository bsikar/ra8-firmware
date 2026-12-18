//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! End-to-end filesystem-format dispatch tests.

const std = @import("std");
const c = @import("storage_test_compat");

const k_t_native_blocks: u32 = 131072;
const k_t_stub_blocks: u32 = 8;
const k_t_stub_magic: u8 = 0xA7;
const k_t_stub_name_max: u16 = 31;

var s_native_a: [k_t_native_blocks * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_native_b: [k_t_native_blocks * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_stub_disk: [k_t_stub_blocks * c.k_ra8_io_block_size_bytes]u8 = @splat(0);

const s_stub_payload = "registered-format-data";

const StubMount = struct {
    mounted: bool = false,
};

const StubFile = struct {
    offset: u32 = 0,
    open: bool = false,
};

var s_stub_mount: StubMount = .{};
var s_stub_file: StubFile = .{};
var s_stub_open_calls: u32 = 0;
var s_stub_unmount_calls: u32 = 0;

fn logSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

fn stubProbe(backend: [*c]const c.ra8_fs_backend_t) callconv(.c) bool {
    if (backend == null or backend.*.read_block == null) return false;
    var block: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    if (backend.*.read_block.?(backend.*.ctx, 0, 1, &block) != c.k_ra8_ok) return false;
    return block[0] == k_t_stub_magic;
}

fn stubMount(backend: [*c]const c.ra8_fs_backend_t, out_mount: [*c]?*anyopaque) callconv(.c) c.ra8_err_t {
    if (!stubProbe(backend)) return c.k_ra8_err_not_found;
    if (s_stub_mount.mounted) return c.k_ra8_err_busy;
    s_stub_mount.mounted = true;
    out_mount.* = &s_stub_mount;
    return c.k_ra8_ok;
}

fn stubUnmount(mount_ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    if (mount_ctx != @as(?*anyopaque, &s_stub_mount)) return c.k_ra8_err_invalid_arg;
    s_stub_mount.mounted = false;
    s_stub_unmount_calls += 1;
    return c.k_ra8_ok;
}

fn stubOpen(mount_ctx: ?*anyopaque, path: [*c]const u8, mode: c.ra8_fs_mode_t, out_file: [*c]?*anyopaque) callconv(.c) c.ra8_err_t {
    s_stub_open_calls += 1;
    if (mount_ctx != @as(?*anyopaque, &s_stub_mount)) return c.k_ra8_err_invalid_state;
    if (mode != c.k_ra8_fs_mode_read) return c.k_ra8_err_not_supported;
    if (!std.mem.eql(u8, std.mem.sliceTo(path, 0), "/README.TXT")) return c.k_ra8_err_not_found;
    if (s_stub_file.open) return c.k_ra8_err_busy;
    s_stub_file.offset = 0;
    s_stub_file.open = true;
    out_file.* = &s_stub_file;
    return c.k_ra8_ok;
}

fn stubClose(file_ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    if (file_ctx != @as(?*anyopaque, &s_stub_file)) return c.k_ra8_err_invalid_arg;
    s_stub_file.open = false;
    return c.k_ra8_ok;
}

fn stubRead(file_ctx: ?*anyopaque, buf: ?*anyopaque, bytes: u32, out_read: [*c]u32) callconv(.c) c.ra8_err_t {
    if (file_ctx != @as(?*anyopaque, &s_stub_file)) return c.k_ra8_err_invalid_arg;
    const total: u32 = s_stub_payload.len;
    const remaining: u32 = @min(bytes, total - s_stub_file.offset);
    const dst: [*]u8 = @ptrCast(buf);
    @memcpy(dst[0..remaining], s_stub_payload[s_stub_file.offset .. s_stub_file.offset + remaining]);
    s_stub_file.offset += remaining;
    out_read.* = remaining;
    return c.k_ra8_ok;
}

fn stubSeek(file_ctx: ?*anyopaque, offset_bytes: u64) callconv(.c) c.ra8_err_t {
    if (file_ctx != @as(?*anyopaque, &s_stub_file)) return c.k_ra8_err_invalid_arg;
    const size: u32 = s_stub_payload.len;
    s_stub_file.offset = if (offset_bytes > size) size else @intCast(offset_bytes);
    return c.k_ra8_ok;
}

fn stubTell(file_ctx: ?*const anyopaque, out_offset: [*c]u64) callconv(.c) c.ra8_err_t {
    if (file_ctx != @as(?*const anyopaque, &s_stub_file)) return c.k_ra8_err_invalid_arg;
    out_offset.* = s_stub_file.offset;
    return c.k_ra8_ok;
}

fn stubSize(file_ctx: ?*const anyopaque, out_bytes: [*c]u64) callconv(.c) c.ra8_err_t {
    if (file_ctx != @as(?*const anyopaque, &s_stub_file)) return c.k_ra8_err_invalid_arg;
    out_bytes.* = s_stub_payload.len;
    return c.k_ra8_ok;
}

fn stubStat(mount_ctx: ?*anyopaque, path: [*c]const u8, out: [*c]c.ra8_fs_stat_t) callconv(.c) c.ra8_err_t {
    if (mount_ctx != @as(?*anyopaque, &s_stub_mount)) return c.k_ra8_err_invalid_state;
    out.* = .{};
    const path_s = std.mem.sliceTo(path, 0);
    if (std.mem.eql(u8, path_s, "/")) {
        out.*.attr = c.k_ra8_fs_attr_directory;
        out.*.is_directory = true;
        return c.k_ra8_ok;
    }
    if (std.mem.eql(u8, path_s, "/README.TXT")) {
        out.*.attr = c.k_ra8_fs_attr_read_only;
        out.*.size_bytes = s_stub_payload.len;
        return c.k_ra8_ok;
    }
    return c.k_ra8_err_not_found;
}

fn stubListdir(mount_ctx: ?*anyopaque, path: [*c]const u8, cb: c.ra8_fs_listdir_cb_t, cb_ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    if (mount_ctx != @as(?*anyopaque, &s_stub_mount)) return c.k_ra8_err_invalid_state;
    if (!std.mem.eql(u8, std.mem.sliceTo(path, 0), "/")) return c.k_ra8_err_not_found;
    cb.?("README.TXT", c.k_ra8_fs_attr_read_only, s_stub_payload.len, cb_ctx);
    return c.k_ra8_ok;
}

const s_stub_ops: c.ra8_io_fsfmt_ops_t = .{
    .probe = stubProbe,
    .mount = stubMount,
    .unmount = stubUnmount,
    .open = stubOpen,
    .close = stubClose,
    .read = stubRead,
    .write = null,
    .seek = stubSeek,
    .tell = stubTell,
    .size = stubSize,
    .sync = null,
    .stat = stubStat,
    .listdir = stubListdir,
    .unlink = null,
    .rename = null,
    .mkdir = null,
    .rmdir = null,
    .free_space = null,
};

const s_stub_format: c.ra8_io_fsfmt_t = .{
    .name = "stubfs",
    .caps = .{
        .max_name_len = k_t_stub_name_max,
        .read_only = true,
        .case_sensitive = true,
    },
    .ops = &s_stub_ops,
};

fn countEntry(name: [*c]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    std.testing.expectEqualStrings("README.TXT", std.mem.sliceTo(name, 0)) catch unreachable;
    std.testing.expectEqual(@as(u8, c.k_ra8_fs_attr_read_only), attr) catch unreachable;
    std.testing.expectEqual(@as(u64, s_stub_payload.len), size) catch unreachable;
    const count: *u32 = @ptrCast(@alignCast(ctx));
    count.* += 1;
}

fn countAny(name: [*c]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = name;
    _ = attr;
    _ = size;
    const count: *u32 = @ptrCast(@alignCast(ctx));
    count.* += 1;
}

fn makeBackend(
    storage: []u8,
    state: *c.ra8_io_blockdev_ram_state_t,
    blockdev: *c.ra8_io_blockdev_t,
    backend: *c.ra8_fs_backend_t,
) !void {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_ram_init(blockdev, state, storage.ptr, k_t_native_blocks, false));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_as_fs_backend(blockdev, backend));
}

fn directSequence(backend: *const c.ra8_fs_backend_t) !void {
    const payload = [_]u8{ 1, 3, 5, 7, 9 };
    var mount: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(backend, &mount));
    var file: [*c]c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "/ALPHA.BIN", c.k_ra8_fs_mode_write, &file));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(file, &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(file));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/BOOKS"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(mount, "/ALPHA.BIN", "/BETA.BIN"));

    var stat: c.ra8_fs_stat_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/BETA.BIN", &stat));
    try std.testing.expectEqual(@as(u64, payload.len), stat.size_bytes);

    var listed: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mount, "/", countAny, &listed));
    try std.testing.expectEqual(@as(u32, 2), listed);

    var space: c.ra8_fs_space_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_free_space(mount, &space));
    try std.testing.expect(space.free_bytes < space.total_bytes);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "/BETA.BIN", c.k_ra8_fs_mode_read, &file));
    var value: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(file, &value));
    try std.testing.expectEqual(@as(u64, payload.len), value);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_tell(file, &value));
    try std.testing.expectEqual(@as(u64, 0), value);

    var got: [payload.len]u8 = @splat(0);
    var got_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(file, &got, got.len, &got_len));
    try std.testing.expectEqualSlices(u8, &payload, &got);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(file, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(file));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(mount, "/BETA.BIN"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(mount, "/BOOKS"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(mount));
}

fn dispatchedSequence(backend: *const c.ra8_fs_backend_t) !void {
    const payload = [_]u8{ 1, 3, 5, 7, 9 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount_auto("vol", backend));
    var file: ?*c.ra8_io_vfs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_open("vol:/ALPHA.BIN", c.k_ra8_fs_mode_write, &file));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_write(file, &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_close(file));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mkdir("vol:/BOOKS"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_rename("vol:/ALPHA.BIN", "vol:/BETA.BIN"));

    var stat: c.ra8_io_vfs_stat_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_stat("vol:/BETA.BIN", &stat));
    try std.testing.expectEqual(@as(u64, payload.len), stat.size_bytes);

    var listed: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_listdir("vol:/", countAny, &listed));
    try std.testing.expectEqual(@as(u32, 2), listed);

    var space: c.ra8_fs_space_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_free_space("vol", &space));
    try std.testing.expect(space.free_bytes < space.total_bytes);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_open("vol:/BETA.BIN", c.k_ra8_fs_mode_read, &file));
    var value: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_size(file, &value));
    try std.testing.expectEqual(@as(u64, payload.len), value);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_tell(file, &value));
    try std.testing.expectEqual(@as(u64, 0), value);

    var got: [payload.len]u8 = @splat(0);
    var got_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_read(file, &got, got.len, &got_len));
    try std.testing.expectEqualSlices(u8, &payload, &got);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_seek(file, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_close(file));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_unlink("vol:/BETA.BIN"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_rmdir("vol:/BOOKS"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_unmount("vol"));
}

fn assertNativeByteIdentity(fs_type: c.ra8_fs_type_t) !void {
    var state_a: c.ra8_io_blockdev_ram_state_t = .{};
    var state_b: c.ra8_io_blockdev_ram_state_t = .{};
    var bd_a: c.ra8_io_blockdev_t = .{};
    var bd_b: c.ra8_io_blockdev_t = .{};
    var be_a: c.ra8_fs_backend_t = .{};
    var be_b: c.ra8_fs_backend_t = .{};
    try makeBackend(&s_native_a, &state_a, &bd_a, &be_a);
    try makeBackend(&s_native_b, &state_b, &bd_b, &be_b);
    const opts: c.ra8_fs_format_opts_t = .{ .type = fs_type, .label = "DISPATCH" };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&be_a, &opts));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&be_b, &opts));
    try directSequence(&be_a);
    try dispatchedSequence(&be_b);
    try std.testing.expectEqualSlices(u8, &s_native_a, &s_native_b);
}

test "vfs directory cursor guards" {
    c.ra8_log_set_byte_sink(logSink, null);
    var state: c.ra8_io_blockdev_ram_state_t = .{};
    var blockdev: c.ra8_io_blockdev_t = .{};
    var backend: c.ra8_fs_backend_t = .{};
    try makeBackend(&s_native_a, &state, &blockdev, &backend);
    const opts: c.ra8_fs_format_opts_t = .{ .type = c.k_ra8_fs_type_fat16, .label = "CURSOR" };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&backend, &opts));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount_auto("cursor", &backend));

    var cursor_bytes: u32 = 0;
    var cursor_align: u8 = 0;
    var cursor_count: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_vfs_dir_requirements(null, &cursor_bytes, &cursor_align, &cursor_count));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_vfs_dir_requirements("cursor:/", null, &cursor_align, &cursor_count));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_vfs_dir_requirements("cursor:/", &cursor_bytes, null, &cursor_count));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_vfs_dir_requirements("cursor:/", &cursor_bytes, &cursor_align, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_dir_requirements("cursor:/", &cursor_bytes, &cursor_align, &cursor_count));
    try std.testing.expectEqual(@as(u32, @sizeOf(c.ra8_fs_dir_t)), cursor_bytes);
    try std.testing.expectEqual(@as(u8, @alignOf(c.ra8_fs_dir_t)), cursor_align);
    try std.testing.expect(cursor_count != 0);

    var workspace: c.ra8_fs_dir_t = .{};
    var directory: c.ra8_io_vfs_dir_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_vfs_dir_open(null, &directory, &workspace, @sizeOf(c.ra8_fs_dir_t)));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_vfs_dir_open("cursor:/", null, &workspace, @sizeOf(c.ra8_fs_dir_t)));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_vfs_dir_open("cursor:/", &directory, null, @sizeOf(c.ra8_fs_dir_t)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_dir_open("cursor:/", &directory, &workspace, @sizeOf(c.ra8_fs_dir_t)));

    var entry: c.ra8_fs_dirent_t = .{};
    var present: bool = false;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_vfs_dir_next(null, &entry, &present));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_vfs_dir_next(&directory, null, &present));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_vfs_dir_next(&directory, &entry, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_dir_next(&directory, &entry, &present));

    var invalid = directory;
    invalid.is_open = false;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_vfs_dir_next(&invalid, &entry, &present));
    invalid = directory;
    invalid.format = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_vfs_dir_next(&invalid, &entry, &present));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_vfs_dir_close(null));
    invalid = directory;
    invalid.is_open = false;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_vfs_dir_close(&invalid));
    invalid = directory;
    invalid.format = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_vfs_dir_close(&invalid));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_dir_close(&directory));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_unmount("cursor"));
}

test "fsfmt native dispatch byte identity" {
    c.ra8_log_set_byte_sink(logSink, null);
    try assertNativeByteIdentity(c.k_ra8_fs_type_fat16);
    try assertNativeByteIdentity(c.k_ra8_fs_type_exfat);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_init());
    var fat: [*c]const c.ra8_io_fsfmt_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_get_builtin(c.k_ra8_fs_type_fat32, &fat));
    try std.testing.expectEqualStrings("fat", std.mem.sliceTo(fat.*.name, 0));
    try std.testing.expectEqual(@as(u16, 741), fat.*.caps.max_name_len);
    try std.testing.expect(fat.*.caps.supports_mkdir);
    try std.testing.expect(fat.*.caps.supports_rmdir);
    try std.testing.expect(fat.*.caps.supports_timestamps);
    try std.testing.expect(fat.*.caps.supports_free_space);
    try std.testing.expect(fat.*.caps.unicode_names);
    try std.testing.expect(!fat.*.caps.supports_sync);
    try std.testing.expect(!fat.*.caps.atomic_rename);
    try std.testing.expect(!fat.*.caps.durable_sync);

    var exfat: [*c]const c.ra8_io_fsfmt_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_get_builtin(c.k_ra8_fs_type_exfat, &exfat));
    try std.testing.expectEqualStrings("exfat", std.mem.sliceTo(exfat.*.name, 0));
    try std.testing.expectEqual(@as(u16, 192), exfat.*.caps.max_name_len);
    try std.testing.expect(exfat.*.caps.supports_streaming_write);
}

test "fsfmt registered foreign end-to-end" {
    c.ra8_log_set_byte_sink(logSink, null);
    s_stub_mount = .{};
    s_stub_file = .{};
    s_stub_open_calls = 0;
    s_stub_unmount_calls = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_register(&s_stub_format));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());

    var state: c.ra8_io_blockdev_ram_state_t = .{};
    var bd: c.ra8_io_blockdev_t = .{};
    var backend: c.ra8_fs_backend_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_ram_init(&bd, &state, &s_stub_disk, k_t_stub_blocks, false));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_erase(&bd, 0, k_t_stub_blocks));
    var block: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    block[0] = k_t_stub_magic;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_write(&bd, 0, 1, &block));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_as_fs_backend(&bd, &backend));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount_auto("foreign", &backend));

    var caps: c.ra8_io_fsfmt_caps_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_get_caps("foreign", &caps));
    try std.testing.expect(caps.read_only);
    try std.testing.expect(caps.case_sensitive);
    try std.testing.expect(!caps.supports_mkdir);
    try std.testing.expect(!caps.supports_dir_cursor);

    var cursor_bytes: u32 = std.math.maxInt(u32);
    var cursor_align: u8 = std.math.maxInt(u8);
    var cursor_count: u16 = std.math.maxInt(u16);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_dir_requirements("foreign:/", &cursor_bytes, &cursor_align, &cursor_count));
    try std.testing.expectEqual(@as(u32, 0), cursor_bytes);
    try std.testing.expectEqual(@as(u8, 0), cursor_align);
    try std.testing.expectEqual(@as(u16, 0), cursor_count);

    var cursor_workspace: [16]u8 align(@alignOf(c.max_align_t)) = @splat(0);
    var directory: c.ra8_io_vfs_dir_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_dir_open("foreign:/", &directory, &cursor_workspace, cursor_workspace.len));
    try std.testing.expect(!directory.is_open);

    var listed: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_listdir("foreign:/", countEntry, &listed));
    try std.testing.expectEqual(@as(u32, 1), listed);
    var stat: c.ra8_io_vfs_stat_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_stat("foreign:/README.TXT", &stat));
    try std.testing.expect(stat.exists);
    try std.testing.expectEqual(@as(u64, s_stub_payload.len), stat.size_bytes);

    var file: ?*c.ra8_io_vfs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_open("foreign:/README.TXT", c.k_ra8_fs_mode_read, &file));
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_io_vfs_unmount("foreign"));
    var size: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_size(file, &size));
    try std.testing.expectEqual(@as(u64, s_stub_payload.len), size);

    var got: [s_stub_payload.len]u8 = @splat(0);
    var got_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_read(file, &got, got.len, &got_len));
    try std.testing.expectEqual(@as(u32, s_stub_payload.len), got_len);
    try std.testing.expectEqualSlices(u8, s_stub_payload, &got);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_file_sync(file));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_file_write(file, &got, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_close(file));

    const opens_before = s_stub_open_calls;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_file_open("foreign:/README.TXT", c.k_ra8_fs_mode_write, &file));
    try std.testing.expectEqual(opens_before, s_stub_open_calls);
    var native_file: [*c]c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_open("foreign:/README.TXT", c.k_ra8_fs_mode_read, &native_file));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_unlink("foreign:/README.TXT"));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_rename("foreign:/README.TXT", "foreign:/RENAMED.TXT"));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_mkdir("foreign:/DIR"));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_rmdir("foreign:/DIR"));
    var space: c.ra8_fs_space_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_free_space("foreign", &space));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_unmount("foreign"));
    try std.testing.expectEqual(@as(u32, 1), s_stub_unmount_calls);
}

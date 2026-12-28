//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! End-to-end filesystem-format dispatch tests.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");
const c = @import("fs_test_bridge.zig");

const t_native_blocks: u32 = 131072;
const t_stub_blocks: u32 = 8;
const t_stub_magic: u8 = 0xA7;
const t_stub_name_max: u16 = 31;

var native_a: [t_native_blocks * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
var native_b: [t_native_blocks * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
var stub_disk: [t_stub_blocks * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);

const stub_payload = "registered-format-data";

const StubMount = struct {
    mounted: bool = false,
};

const StubFile = struct {
    offset: u32 = 0,
    open: bool = false,
};

var stub_mount: StubMount = .{};
var stub_file: StubFile = .{};
var stub_open_calls: u32 = 0;
var stub_unmount_calls: u32 = 0;

fn logSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

fn stubProbe(backend: ?*const c.Ra8FsBackend) callconv(.c) bool {
    if (backend == null or backend.?.*.read_block == null) return false;
    var block: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    if (backend.?.*.read_block.?(backend.?.*.ctx, 0, 1, &block) != c.ok) return false;
    return block[0] == t_stub_magic;
}

fn stubMount(backend: ?*const c.Ra8FsBackend, out_mount: ?*?*anyopaque) callconv(.c) c.Ra8Err {
    if (!stubProbe(backend)) return c.not_found;
    if (stub_mount.mounted) return c.busy;
    stub_mount.mounted = true;
    out_mount.?.* = &stub_mount;
    return c.ok;
}

fn stubUnmount(mount_ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    if (mount_ctx != @as(?*anyopaque, &stub_mount)) return c.invalid_arg;
    stub_mount.mounted = false;
    stub_unmount_calls += 1;
    return c.ok;
}

fn stubOpen(mount_ctx: ?*anyopaque, path: [*:0]const u8, mode: c.Ra8FsMode, out_file: ?*?*anyopaque) callconv(.c) c.Ra8Err {
    stub_open_calls += 1;
    if (mount_ctx != @as(?*anyopaque, &stub_mount)) return c.invalid_state;
    if (mode != c.ra8_fs_mode_read) return c.not_supported;
    if (!std.mem.eql(u8, std.mem.sliceTo(path, 0), "/README.TXT")) return c.not_found;
    if (stub_file.open) return c.busy;
    stub_file.offset = 0;
    stub_file.open = true;
    out_file.?.* = &stub_file;
    return c.ok;
}

fn stubClose(file_ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    if (file_ctx != @as(?*anyopaque, &stub_file)) return c.invalid_arg;
    stub_file.open = false;
    return c.ok;
}

fn stubRead(file_ctx: ?*anyopaque, buf: ?*anyopaque, bytes: u32, out_read: ?*u32) callconv(.c) c.Ra8Err {
    if (file_ctx != @as(?*anyopaque, &stub_file)) return c.invalid_arg;
    const total: u32 = stub_payload.len;
    const remaining: u32 = @min(bytes, total - stub_file.offset);
    const dst: [*]u8 = @ptrCast(buf);
    @memcpy(dst[0..remaining], stub_payload[stub_file.offset .. stub_file.offset + remaining]);
    stub_file.offset += remaining;
    out_read.?.* = remaining;
    return c.ok;
}

fn stubSeek(file_ctx: ?*anyopaque, offset_bytes: u64) callconv(.c) c.Ra8Err {
    if (file_ctx != @as(?*anyopaque, &stub_file)) return c.invalid_arg;
    const size: u32 = stub_payload.len;
    stub_file.offset = if (offset_bytes > size) size else @intCast(offset_bytes);
    return c.ok;
}

fn stubTell(file_ctx: ?*const anyopaque, out_offset: ?*u64) callconv(.c) c.Ra8Err {
    if (file_ctx != @as(?*const anyopaque, &stub_file)) return c.invalid_arg;
    out_offset.?.* = stub_file.offset;
    return c.ok;
}

fn stubSize(file_ctx: ?*const anyopaque, out_bytes: ?*u64) callconv(.c) c.Ra8Err {
    if (file_ctx != @as(?*const anyopaque, &stub_file)) return c.invalid_arg;
    out_bytes.?.* = stub_payload.len;
    return c.ok;
}

fn stubStat(mount_ctx: ?*anyopaque, path: [*:0]const u8, out: *ra8_io.vfs_namespace.FsStat) callconv(.c) c.Ra8Err {
    if (mount_ctx != @as(?*anyopaque, &stub_mount)) return c.invalid_state;
    out.* = .{};
    const path_s = std.mem.sliceTo(path, 0);
    if (std.mem.eql(u8, path_s, "/")) {
        out.*.attr = c.ra8_fs_attr_directory;
        out.*.is_directory = true;
        return c.ok;
    }
    if (std.mem.eql(u8, path_s, "/README.TXT")) {
        out.*.attr = c.ra8_fs_attr_read_only;
        out.*.size_bytes = stub_payload.len;
        return c.ok;
    }
    return c.not_found;
}

fn stubListdir(mount_ctx: ?*anyopaque, path: [*:0]const u8, cb: ra8_io.vfs_namespace.ListdirCb, cb_ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    if (mount_ctx != @as(?*anyopaque, &stub_mount)) return c.invalid_state;
    if (!std.mem.eql(u8, std.mem.sliceTo(path, 0), "/")) return c.not_found;
    cb("README.TXT", c.ra8_fs_attr_read_only, stub_payload.len, cb_ctx);
    return c.ok;
}

const stub_ops: ra8_io.fsfmt.Ops = .{
    .probe = @ptrCast(&stubProbe),
    .mount = @ptrCast(&stubMount),
    .unmount = @ptrCast(&stubUnmount),
    .open = @ptrCast(&stubOpen),
    .close = @ptrCast(&stubClose),
    .read = @ptrCast(&stubRead),
    .write = null,
    .seek = @ptrCast(&stubSeek),
    .tell = @ptrCast(&stubTell),
    .size = @ptrCast(&stubSize),
    .sync = null,
    .stat = stubStat,
    .listdir = stubListdir,
    .unlink = null,
    .rename = null,
    .mkdir = null,
    .rmdir = null,
    .free_space = null,
};

const stub_format: ra8_io.fsfmt.Format = .{
    .name = "stubfs",
    .caps = .{
        .max_name_len = t_stub_name_max,
        .read_only = true,
        .case_sensitive = true,
    },
    .ops = &stub_ops,
};

fn countEntry(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    std.testing.expectEqualStrings("README.TXT", std.mem.sliceTo(name.?, 0)) catch unreachable;
    std.testing.expectEqual(@as(u8, c.ra8_fs_attr_read_only), attr) catch unreachable;
    std.testing.expectEqual(@as(u64, stub_payload.len), size) catch unreachable;
    const count: *u32 = @ptrCast(@alignCast(ctx));
    count.* += 1;
}

fn countAny(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = name;
    _ = attr;
    _ = size;
    const count: *u32 = @ptrCast(@alignCast(ctx));
    count.* += 1;
}

fn makeBackend(
    storage: []u8,
    state: *ra8_io.blockdev_ram.State,
    blockdev: *ra8_io.blockdev.Device,
    backend: *c.Ra8FsBackend,
) !void {
    try std.testing.expectEqual(c.ok, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(blockdev, state, storage.ptr, t_native_blocks, false));
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_as_fs_backend(blockdev, @ptrCast(backend)));
}

fn directSequence(backend: *const c.Ra8FsBackend) !void {
    const payload = [_]u8{ 1, 3, 5, 7, 9 };
    var mount: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.ok, c.ra8_fs_mount(backend, &mount));
    var file: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.ok, c.ra8_fs_open(mount, "/ALPHA.BIN", c.ra8_fs_mode_write, &file));
    try std.testing.expectEqual(c.ok, c.ra8_fs_write(file, &payload, payload.len));
    try std.testing.expectEqual(c.ok, c.ra8_fs_close(file));
    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(mount, "/BOOKS"));
    try std.testing.expectEqual(c.ok, c.ra8_fs_rename(mount, "/ALPHA.BIN", "/BETA.BIN"));

    var stat: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.ok, c.ra8_fs_stat(mount, "/BETA.BIN", &stat));
    try std.testing.expectEqual(@as(u64, payload.len), stat.size_bytes);

    var listed: u32 = 0;
    try std.testing.expectEqual(c.ok, c.ra8_fs_listdir(mount, "/", countAny, &listed));
    try std.testing.expectEqual(@as(u32, 2), listed);

    var space: c.Ra8FsSpace = .{};
    try std.testing.expectEqual(c.ok, c.ra8_fs_free_space(mount, &space));
    try std.testing.expect(space.free_bytes < space.total_bytes);

    try std.testing.expectEqual(c.ok, c.ra8_fs_open(mount, "/BETA.BIN", c.ra8_fs_mode_read, &file));
    var value: u64 = 0;
    try std.testing.expectEqual(c.ok, c.ra8_fs_size(file, &value));
    try std.testing.expectEqual(@as(u64, payload.len), value);
    try std.testing.expectEqual(c.ok, c.ra8_fs_tell(file, &value));
    try std.testing.expectEqual(@as(u64, 0), value);

    var got: [payload.len]u8 = @splat(0);
    var got_len: u32 = 0;
    try std.testing.expectEqual(c.ok, c.ra8_fs_read(file, &got, got.len, &got_len));
    try std.testing.expectEqualSlices(u8, &payload, &got);
    try std.testing.expectEqual(c.ok, c.ra8_fs_seek(file, 1));
    try std.testing.expectEqual(c.ok, c.ra8_fs_close(file));
    try std.testing.expectEqual(c.ok, c.ra8_fs_unlink(mount, "/BETA.BIN"));
    try std.testing.expectEqual(c.ok, c.ra8_fs_rmdir(mount, "/BOOKS"));
    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(mount));
}

fn dispatchedSequence(backend: *const c.Ra8FsBackend) !void {
    const payload = [_]u8{ 1, 3, 5, 7, 9 };
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_init());
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_init());
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount_auto("vol", backend));
    var file: ?*ra8_io.vfs.File = null;
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_open("vol:/ALPHA.BIN", @backingInt(c.ra8_fs_mode_write), &file));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_write(file, &payload, payload.len));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_close(file));
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_mkdir("vol:/BOOKS"));
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_rename("vol:/ALPHA.BIN", "vol:/BETA.BIN"));

    var stat: ra8_io.vfs_namespace.VfsStat = .{};
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_stat("vol:/BETA.BIN", &stat));
    try std.testing.expectEqual(@as(u64, payload.len), stat.size_bytes);

    var listed: u32 = 0;
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_listdir("vol:/", countAny, &listed));
    try std.testing.expectEqual(@as(u32, 2), listed);

    var space: c.Ra8FsSpace = .{};
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_free_space("vol", &space));
    try std.testing.expect(space.free_bytes < space.total_bytes);

    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_open("vol:/BETA.BIN", @backingInt(c.ra8_fs_mode_read), &file));
    var value: u64 = 0;
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_size(file, &value));
    try std.testing.expectEqual(@as(u64, payload.len), value);
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_tell(file, &value));
    try std.testing.expectEqual(@as(u64, 0), value);

    var got: [payload.len]u8 = @splat(0);
    var got_len: u32 = 0;
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_read(file, &got, got.len, &got_len));
    try std.testing.expectEqualSlices(u8, &payload, &got);
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_seek(file, 1));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_close(file));
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_unlink("vol:/BETA.BIN"));
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_rmdir("vol:/BOOKS"));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_unmount("vol"));
}

fn assertNativeByteIdentity(fs_type: c.Ra8FsType) !void {
    var state_a: ra8_io.blockdev_ram.State = undefined;
    var state_b: ra8_io.blockdev_ram.State = undefined;
    var bd_a: ra8_io.blockdev.Device = .{};
    var bd_b: ra8_io.blockdev.Device = .{};
    var be_a: c.Ra8FsBackend = .{};
    var be_b: c.Ra8FsBackend = .{};
    try makeBackend(&native_a, &state_a, &bd_a, &be_a);
    try makeBackend(&native_b, &state_b, &bd_b, &be_b);
    const opts: c.Ra8FsFormatOpts = .{ .type = fs_type, .label = "DISPATCH" };
    try std.testing.expectEqual(c.ok, c.ra8_fs_format(&be_a, &opts));
    try std.testing.expectEqual(c.ok, c.ra8_fs_format(&be_b, &opts));
    try directSequence(&be_a);
    try dispatchedSequence(&be_b);
    try std.testing.expectEqualSlices(u8, &native_a, &native_b);
}

test "vfs directory cursor guards" {
    fw_core.log.setByteSink(logSink, null);
    var state: ra8_io.blockdev_ram.State = undefined;
    var blockdev: ra8_io.blockdev.Device = .{};
    var backend: c.Ra8FsBackend = .{};
    try makeBackend(&native_a, &state, &blockdev, &backend);
    const opts: c.Ra8FsFormatOpts = .{ .type = c.ra8_fs_type_fat16, .label = "CURSOR" };
    try std.testing.expectEqual(c.ok, c.ra8_fs_format(&backend, &opts));
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_init());
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_init());
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount_auto("cursor", &backend));

    var cursor_bytes: u32 = 0;
    var cursor_align: u8 = 0;
    var cursor_count: u16 = 0;
    try std.testing.expectEqual(c.null_ptr, ra8_io.vfs_namespace.ra8_io_vfs_dir_requirements(null, &cursor_bytes, &cursor_align, &cursor_count));
    try std.testing.expectEqual(c.null_ptr, ra8_io.vfs_namespace.ra8_io_vfs_dir_requirements("cursor:/", null, &cursor_align, &cursor_count));
    try std.testing.expectEqual(c.null_ptr, ra8_io.vfs_namespace.ra8_io_vfs_dir_requirements("cursor:/", &cursor_bytes, null, &cursor_count));
    try std.testing.expectEqual(c.null_ptr, ra8_io.vfs_namespace.ra8_io_vfs_dir_requirements("cursor:/", &cursor_bytes, &cursor_align, null));
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_dir_requirements("cursor:/", &cursor_bytes, &cursor_align, &cursor_count));
    try std.testing.expectEqual(@as(u32, @sizeOf(c.Ra8FsDir)), cursor_bytes);
    try std.testing.expectEqual(@as(u8, @alignOf(c.Ra8FsDir)), cursor_align);
    try std.testing.expect(cursor_count != 0);

    var workspace: c.Ra8FsDir = .{};
    var directory: ra8_io.vfs_namespace.Dir = .{};
    try std.testing.expectEqual(c.null_ptr, ra8_io.vfs_namespace.ra8_io_vfs_dir_open(null, &directory, &workspace, @sizeOf(c.Ra8FsDir)));
    try std.testing.expectEqual(c.null_ptr, ra8_io.vfs_namespace.ra8_io_vfs_dir_open("cursor:/", null, &workspace, @sizeOf(c.Ra8FsDir)));
    try std.testing.expectEqual(c.null_ptr, ra8_io.vfs_namespace.ra8_io_vfs_dir_open("cursor:/", &directory, null, @sizeOf(c.Ra8FsDir)));
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_dir_open("cursor:/", &directory, &workspace, @sizeOf(c.Ra8FsDir)));

    var entry: c.Ra8FsDirent = .{};
    var present: bool = false;
    try std.testing.expectEqual(c.null_ptr, ra8_io.vfs_namespace.ra8_io_vfs_dir_next(null, &entry, &present));
    try std.testing.expectEqual(c.null_ptr, ra8_io.vfs_namespace.ra8_io_vfs_dir_next(&directory, null, &present));
    try std.testing.expectEqual(c.null_ptr, ra8_io.vfs_namespace.ra8_io_vfs_dir_next(&directory, &entry, null));
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_dir_next(&directory, &entry, &present));

    var invalid = directory;
    invalid.is_open = false;
    try std.testing.expectEqual(c.invalid_state, ra8_io.vfs_namespace.ra8_io_vfs_dir_next(&invalid, &entry, &present));
    invalid = directory;
    invalid.format = null;
    try std.testing.expectEqual(c.invalid_state, ra8_io.vfs_namespace.ra8_io_vfs_dir_next(&invalid, &entry, &present));

    try std.testing.expectEqual(c.null_ptr, ra8_io.vfs_namespace.ra8_io_vfs_dir_close(null));
    invalid = directory;
    invalid.is_open = false;
    try std.testing.expectEqual(c.invalid_state, ra8_io.vfs_namespace.ra8_io_vfs_dir_close(&invalid));
    invalid = directory;
    invalid.format = null;
    try std.testing.expectEqual(c.invalid_state, ra8_io.vfs_namespace.ra8_io_vfs_dir_close(&invalid));
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_dir_close(&directory));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_unmount("cursor"));
}

test "fsfmt native dispatch byte identity" {
    fw_core.log.setByteSink(logSink, null);
    try assertNativeByteIdentity(c.ra8_fs_type_fat16);
    try assertNativeByteIdentity(c.ra8_fs_type_exfat);

    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_init());
    var fat: ?*const ra8_io.fsfmt.Format = null;
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_get_builtin(@backingInt(c.ra8_fs_type_fat32), &fat));
    try std.testing.expectEqualStrings("fat", std.mem.sliceTo(fat.?.name.?, 0));
    try std.testing.expectEqual(@as(u16, 741), fat.?.caps.max_name_len);
    try std.testing.expect(fat.?.caps.supports_mkdir);
    try std.testing.expect(fat.?.caps.supports_rmdir);
    try std.testing.expect(fat.?.caps.supports_timestamps);
    try std.testing.expect(fat.?.caps.supports_free_space);
    try std.testing.expect(fat.?.caps.unicode_names);
    try std.testing.expect(!fat.?.caps.supports_sync);
    try std.testing.expect(!fat.?.caps.atomic_rename);
    try std.testing.expect(!fat.?.caps.durable_sync);

    var exfat: ?*const ra8_io.fsfmt.Format = null;
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_get_builtin(@backingInt(c.ra8_fs_type_exfat), &exfat));
    try std.testing.expectEqualStrings("exfat", std.mem.sliceTo(exfat.?.name.?, 0));
    try std.testing.expectEqual(@as(u16, 192), exfat.?.caps.max_name_len);
    try std.testing.expect(exfat.?.caps.supports_streaming_write);
}

test "fsfmt registered foreign end-to-end" {
    fw_core.log.setByteSink(logSink, null);
    stub_mount = .{};
    stub_file = .{};
    stub_open_calls = 0;
    stub_unmount_calls = 0;
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_init());
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_register(&stub_format));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_init());

    var state: ra8_io.blockdev_ram.State = undefined;
    var bd: ra8_io.blockdev.Device = .{};
    var backend: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.ok, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, &state, &stub_disk, t_stub_blocks, false));
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_erase(&bd, 0, t_stub_blocks));
    var block: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    block[0] = t_stub_magic;
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 0, 1, &block));
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_as_fs_backend(&bd, @ptrCast(&backend)));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount_auto("foreign", &backend));

    var caps: ra8_io.fsfmt.Caps = .{};
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_get_caps("foreign", &caps));
    try std.testing.expect(caps.read_only);
    try std.testing.expect(caps.case_sensitive);
    try std.testing.expect(!caps.supports_mkdir);
    try std.testing.expect(!caps.supports_dir_cursor);

    var cursor_bytes: u32 = std.math.maxInt(u32);
    var cursor_align: u8 = std.math.maxInt(u8);
    var cursor_count: u16 = std.math.maxInt(u16);
    try std.testing.expectEqual(c.not_supported, ra8_io.vfs_namespace.ra8_io_vfs_dir_requirements("foreign:/", &cursor_bytes, &cursor_align, &cursor_count));
    try std.testing.expectEqual(@as(u32, 0), cursor_bytes);
    try std.testing.expectEqual(@as(u8, 0), cursor_align);
    try std.testing.expectEqual(@as(u16, 0), cursor_count);

    var cursor_workspace: [16]u8 align(@alignOf(u128)) = @splat(0);
    var directory: ra8_io.vfs_namespace.Dir = .{};
    try std.testing.expectEqual(c.not_supported, ra8_io.vfs_namespace.ra8_io_vfs_dir_open("foreign:/", &directory, &cursor_workspace, cursor_workspace.len));
    try std.testing.expect(!directory.is_open);

    var listed: u32 = 0;
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_listdir("foreign:/", countEntry, &listed));
    try std.testing.expectEqual(@as(u32, 1), listed);
    var stat: ra8_io.vfs_namespace.VfsStat = .{};
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_stat("foreign:/README.TXT", &stat));
    try std.testing.expect(stat.exists);
    try std.testing.expectEqual(@as(u64, stub_payload.len), stat.size_bytes);

    var file: ?*ra8_io.vfs.File = null;
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_open("foreign:/README.TXT", @backingInt(c.ra8_fs_mode_read), &file));
    try std.testing.expectEqual(c.busy, ra8_io.vfs.ra8_io_vfs_unmount("foreign"));
    var size: u64 = 0;
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_size(file, &size));
    try std.testing.expectEqual(@as(u64, stub_payload.len), size);

    var got: [stub_payload.len]u8 = @splat(0);
    var got_len: u32 = 0;
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_read(file, &got, got.len, &got_len));
    try std.testing.expectEqual(@as(u32, stub_payload.len), got_len);
    try std.testing.expectEqualSlices(u8, stub_payload, &got);
    try std.testing.expectEqual(c.not_supported, ra8_io.vfs.ra8_io_vfs_file_sync(file));
    try std.testing.expectEqual(c.not_supported, ra8_io.vfs.ra8_io_vfs_file_write(file, &got, 1));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_close(file));

    const opens_before = stub_open_calls;
    try std.testing.expectEqual(c.not_supported, ra8_io.vfs.ra8_io_vfs_file_open("foreign:/README.TXT", @backingInt(c.ra8_fs_mode_write), &file));
    try std.testing.expectEqual(opens_before, stub_open_calls);
    var native_file: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.not_supported, ra8_io.vfs.ra8_io_vfs_open("foreign:/README.TXT", @backingInt(c.ra8_fs_mode_read), @ptrCast(&native_file)));
    try std.testing.expectEqual(c.not_supported, ra8_io.vfs_namespace.ra8_io_vfs_unlink("foreign:/README.TXT"));
    try std.testing.expectEqual(c.not_supported, ra8_io.vfs_namespace.ra8_io_vfs_rename("foreign:/README.TXT", "foreign:/RENAMED.TXT"));
    try std.testing.expectEqual(c.not_supported, ra8_io.vfs_namespace.ra8_io_vfs_mkdir("foreign:/DIR"));
    try std.testing.expectEqual(c.not_supported, ra8_io.vfs_namespace.ra8_io_vfs_rmdir("foreign:/DIR"));
    var space: c.Ra8FsSpace = .{};
    try std.testing.expectEqual(c.not_supported, ra8_io.vfs.ra8_io_vfs_free_space("foreign", &space));

    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_unmount("foreign"));
    try std.testing.expectEqual(@as(u32, 1), stub_unmount_calls);
}

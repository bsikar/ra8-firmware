//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_io VFS mount table and path router.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");
const c = @import("fs_test_bridge.zig");

const byte_mask: u32 = 0xFF;
const t_disk_blocks: u32 = 16384;
const t_payload: u32 = 100;

const t_mock_blocks: u32 = 8;
const t_mock_magic: u8 = 0xC3;
const t_mock_name_max: u16 = 31;
const t_mock_cursor_bytes: u32 = 32;
const t_mock_cursor_align: u8 = 8;
const t_mock_cursor_max: u16 = 2;
const t_mock_small_ws: u32 = 16;
const t_mock_ws_words: usize = 8;
const t_bad_mode: u8 = 0xEE;
const t_misalign_offset: usize = 1;
const t_long_name_len: usize = 15;
const t_marker_index: usize = 0;
const t_foreign_words: usize = 8;

const t_long_name = "longmountname12";
const t_overlong_path = "sixteencharname0:/X";

const MockMount = struct {
    mounted: bool = false,
    unmounts: u32 = 0,
    unmount_status: c.Ra8Err = c.ok,
    dir_open_status: c.Ra8Err = c.ok,
};

const MockStream = struct {
    offset: u64 = 0,
    opens: u32 = 0,
    closes: u32 = 0,
    syncs: u32 = 0,
    writes: u32 = 0,
};

var disk: [t_disk_blocks * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
var mock_disk: [t_mock_blocks * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
var mock: MockMount = .{};
var mock_stream: MockStream = .{};
var foreign_storage: [t_foreign_words]u64 = @splat(0);
var bstate: ra8_io.blockdev_ram.State = undefined;
var bd: ra8_io.blockdev.Device = .{};
var be: c.Ra8FsBackend = .{};
var mnt: ?*c.Ra8FsMount = null;

fn setupVolume() ?*c.Ra8FsMount {
    if (mnt != null) {
        _ = c.ra8_fs_unmount(mnt);
        mnt = null;
    }
    _ = ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, &bstate, &disk, t_disk_blocks, false);
    _ = ra8_io.blockdev.ra8_io_blockdev_as_fs_backend(&bd, @ptrCast(&be));
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.ra8_fs_type_fat16;
    opts.label = "VFS";
    _ = c.ra8_fs_format(&be, &opts);
    mnt = null;
    _ = c.ra8_fs_mount(&be, &mnt);
    var data: [t_payload]u8 = @splat(0);
    for (0..t_payload) |i| {
        data[i] = @intCast((@as(u32, @intCast(i)) + 1) & byte_mask);
    }
    _ = c.ra8_fs_write_file(mnt, "HELLO.BIN", &data, t_payload);
    return mnt;
}

fn countCb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = name;
    _ = attr;
    _ = size;
    const n: *u32 = @ptrCast(@alignCast(ctx));
    n.* += 1;
}

fn mockProbe(backend: ?*const c.Ra8FsBackend) callconv(.c) bool {
    if (backend == null or backend.?.*.read_block == null) return false;
    var block: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    if (backend.?.*.read_block.?(backend.?.*.ctx, 0, 1, &block) != c.ok) return false;
    return block[t_marker_index] == t_mock_magic;
}

fn mockMount(backend: ?*const c.Ra8FsBackend, out_mount: ?*?*anyopaque) callconv(.c) c.Ra8Err {
    if (!mockProbe(backend)) return c.not_found;
    if (mock.mounted) return c.busy;
    mock.mounted = true;
    out_mount.?.* = &mock;
    return c.ok;
}

fn mockUnmount(mount_ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    if (mount_ctx != @as(?*anyopaque, &mock)) return c.invalid_arg;
    mock.mounted = false;
    mock.unmounts += 1;
    return mock.unmount_status;
}

fn mockOpen(mount_ctx: ?*anyopaque, path: [*:0]const u8, mode: c.Ra8FsMode, out_file: ?*?*anyopaque) callconv(.c) c.Ra8Err {
    _ = path;
    mock_stream.opens += 1;
    if (mount_ctx != @as(?*anyopaque, &mock)) return c.invalid_state;
    if (mode != c.ra8_fs_mode_read) return c.not_supported;
    out_file.?.* = &mock_stream;
    return c.ok;
}

fn mockWrite(file_ctx: ?*anyopaque, buf: ?*const anyopaque, bytes: u32) callconv(.c) c.Ra8Err {
    _ = buf;
    _ = bytes;
    if (file_ctx != @as(?*anyopaque, &mock_stream)) return c.invalid_arg;
    mock_stream.writes += 1;
    return c.ok;
}

fn mockClose(file_ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    if (file_ctx != @as(?*anyopaque, &mock_stream)) return c.invalid_arg;
    mock_stream.closes += 1;
    return c.ok;
}

fn mockRead(file_ctx: ?*anyopaque, buf: ?*anyopaque, bytes: u32, out_read: ?*u32) callconv(.c) c.Ra8Err {
    _ = buf;
    _ = bytes;
    if (file_ctx != @as(?*anyopaque, &mock_stream)) return c.invalid_arg;
    out_read.?.* = 0;
    return c.ok;
}

fn mockSeek(file_ctx: ?*anyopaque, offset: u64) callconv(.c) c.Ra8Err {
    if (file_ctx != @as(?*anyopaque, &mock_stream)) return c.invalid_arg;
    mock_stream.offset = offset;
    return c.ok;
}

fn mockTell(file_ctx: ?*const anyopaque, out_offset: ?*u64) callconv(.c) c.Ra8Err {
    if (file_ctx != @as(?*const anyopaque, &mock_stream)) return c.invalid_arg;
    out_offset.?.* = mock_stream.offset;
    return c.ok;
}

fn mockSize(file_ctx: ?*const anyopaque, out_bytes: ?*u64) callconv(.c) c.Ra8Err {
    if (file_ctx != @as(?*const anyopaque, &mock_stream)) return c.invalid_arg;
    out_bytes.?.* = 0;
    return c.ok;
}

fn mockSync(file_ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    if (file_ctx != @as(?*anyopaque, &mock_stream)) return c.invalid_arg;
    mock_stream.syncs += 1;
    return c.ok;
}

fn mockStat(mount_ctx: ?*anyopaque, path: [*:0]const u8, out: *ra8_io.vfs_namespace.FsStat) callconv(.c) c.Ra8Err {
    if (mount_ctx != @as(?*anyopaque, &mock)) return c.invalid_state;
    out.* = .{};
    if (std.mem.eql(u8, std.mem.sliceTo(path, 0), "/")) {
        out.*.attr = c.ra8_fs_attr_directory;
        out.*.is_directory = true;
        return c.ok;
    }
    return c.not_found;
}

fn mockListdir(mount_ctx: ?*anyopaque, path: [*:0]const u8, cb: ra8_io.vfs_namespace.ListdirCb, cb_ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    _ = cb;
    _ = cb_ctx;
    if (mount_ctx != @as(?*anyopaque, &mock)) return c.invalid_state;
    if (!std.mem.eql(u8, std.mem.sliceTo(path, 0), "/")) return c.not_found;
    return c.ok;
}

fn mockDirOpen(mount_ctx: ?*anyopaque, path: [*:0]const u8, dir_state: *anyopaque, state_bytes: u32) callconv(.c) c.Ra8Err {
    _ = path;
    if (mount_ctx != @as(?*anyopaque, &mock)) return c.invalid_state;
    if (state_bytes < t_mock_cursor_bytes) return c.invalid_size;
    const dst: [*]u8 = @ptrCast(dir_state);
    @memset(dst[0..t_mock_cursor_bytes], 0);
    return mock.dir_open_status;
}

fn mockDirNext(dir_state: ?*anyopaque, out: *anyopaque, out_entry: *bool) callconv(.c) c.Ra8Err {
    if (dir_state == null) return c.null_ptr;
    const ent: *c.Ra8FsDirent = @ptrCast(@alignCast(out));
    ent.* = .{};
    out_entry.* = false;
    return c.ok;
}

fn mockDirClose(dir_state: ?*anyopaque) callconv(.c) c.Ra8Err {
    if (dir_state == null) return c.null_ptr;
    const dst: [*]u8 = @ptrCast(dir_state);
    @memset(dst[0..t_mock_cursor_bytes], 0);
    return c.ok;
}

const mock_ops: ra8_io.fsfmt.Ops = .{
    .probe = @ptrCast(&mockProbe),
    .mount = @ptrCast(&mockMount),
    .unmount = @ptrCast(&mockUnmount),
    .open = @ptrCast(&mockOpen),
    .close = @ptrCast(&mockClose),
    .read = @ptrCast(&mockRead),
    .write = @ptrCast(&mockWrite),
    .seek = @ptrCast(&mockSeek),
    .tell = @ptrCast(&mockTell),
    .size = @ptrCast(&mockSize),
    .sync = @ptrCast(&mockSync),
    .stat = mockStat,
    .listdir = mockListdir,
    .dir_open = mockDirOpen,
    .dir_next = mockDirNext,
    .dir_close = mockDirClose,
    .unlink = null,
    .rename = null,
    .mkdir = null,
    .rmdir = null,
    .free_space = null,
};

const mock_format: ra8_io.fsfmt.Format = .{
    .name = "mockfs",
    .caps = .{
        .directory_workspace_bytes = t_mock_cursor_bytes,
        .max_name_len = t_mock_name_max,
        .max_open_directories = t_mock_cursor_max,
        .directory_workspace_align = t_mock_cursor_align,
        .supports_dir_cursor = true,
        .supports_sync = true,
        .case_sensitive = true,
    },
    .ops = &mock_ops,
};

fn mountMock(
    state: *ra8_io.blockdev_ram.State,
    blockdev: *ra8_io.blockdev.Device,
    backend: *c.Ra8FsBackend,
) !void {
    _ = ra8_io.vfs.ra8_io_vfs_init();
    mock = .{};
    mock_stream = .{};
    try std.testing.expectEqual(c.ok, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(blockdev, state, &mock_disk, t_mock_blocks, false));
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_erase(blockdev, 0, t_mock_blocks));
    var block: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    block[t_marker_index] = t_mock_magic;
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_write(blockdev, 0, 1, &block));
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_as_fs_backend(blockdev, @ptrCast(backend)));
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_init());
    try std.testing.expectEqual(c.ok, ra8_io.fsfmt.ra8_io_fsfmt_register(&mock_format));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_init());
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount_auto("mock", backend));
}

fn expectForeignFacadeRejected(foreign: ?*ra8_io.vfs.File) !void {
    var byte: u8 = 0;
    var got: u32 = 0;
    var value: u64 = 0;
    try std.testing.expectEqual(c.invalid_state, ra8_io.vfs.ra8_io_vfs_file_close(foreign));
    try std.testing.expectEqual(c.invalid_state, ra8_io.vfs.ra8_io_vfs_file_read(foreign, &byte, 1, &got));
    try std.testing.expectEqual(c.invalid_state, ra8_io.vfs.ra8_io_vfs_file_write(foreign, &byte, 1));
    try std.testing.expectEqual(c.invalid_state, ra8_io.vfs.ra8_io_vfs_file_seek(foreign, 0));
    try std.testing.expectEqual(c.invalid_state, ra8_io.vfs.ra8_io_vfs_file_tell(foreign, &value));
    try std.testing.expectEqual(c.invalid_state, ra8_io.vfs.ra8_io_vfs_file_size(foreign, &value));
    try std.testing.expectEqual(c.invalid_state, ra8_io.vfs.ra8_io_vfs_file_sync(foreign));
}

test "vfs mount table" {
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_init());
    const m = setupVolume();
    try std.testing.expectEqual(c.null_ptr, ra8_io.vfs.ra8_io_vfs_mount(null, @ptrCast(m)));
    try std.testing.expectEqual(c.null_ptr, ra8_io.vfs.ra8_io_vfs_mount("sd", null));
    try std.testing.expectEqual(c.invalid_arg, ra8_io.vfs.ra8_io_vfs_mount("a:b", @ptrCast(m)));
    try std.testing.expectEqual(c.invalid_arg, ra8_io.vfs.ra8_io_vfs_mount("", @ptrCast(m)));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount("sd", @ptrCast(m)));
    try std.testing.expectEqual(c.exists, ra8_io.vfs.ra8_io_vfs_mount("sd", @ptrCast(m)));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount("a", @ptrCast(m)));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount("b", @ptrCast(m)));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount("c", @ptrCast(m)));
    try std.testing.expectEqual(c.no_mem, ra8_io.vfs.ra8_io_vfs_mount("d", @ptrCast(m)));
}

test "vfs open/read" {
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_init());
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount("sd", @ptrCast(setupVolume())));

    try std.testing.expectEqual(c.null_ptr, ra8_io.vfs.ra8_io_vfs_open("sd:/HELLO.BIN", @backingInt(c.ra8_fs_mode_read), null));
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.invalid_arg, ra8_io.vfs.ra8_io_vfs_open("noprefix", @backingInt(c.ra8_fs_mode_read), @ptrCast(&f)));
    try std.testing.expectEqual(c.not_found, ra8_io.vfs.ra8_io_vfs_open("nope:/X", @backingInt(c.ra8_fs_mode_read), @ptrCast(&f)));

    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_open("sd:/HELLO.BIN", @backingInt(c.ra8_fs_mode_read), @ptrCast(&f)));
    var got: [t_payload]u8 = @splat(0);
    var got_len: u32 = 0;
    try std.testing.expectEqual(c.ok, c.ra8_fs_read(f, &got, t_payload, &got_len));
    try std.testing.expectEqual(t_payload, got_len);
    try std.testing.expectEqual(@as(u8, 1), got[0]);
    try std.testing.expectEqual(c.ok, c.ra8_fs_close(f));
}

test "vfs stat" {
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_init());
    const m = setupVolume();
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount("sd", @ptrCast(m)));
    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(m, "/BOOKS"));

    var st: ra8_io.vfs_namespace.VfsStat = .{};
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_stat("sd:/HELLO.BIN", &st));
    try std.testing.expect(st.exists);
    try std.testing.expectEqual(@as(u64, t_payload), st.size_bytes);
    try std.testing.expect(!st.is_directory);
    try std.testing.expectEqual(@as(u8, 0), st.attr & c.ra8_fs_attr_directory);
    try std.testing.expect(st.created.valid);
    try std.testing.expect(st.modified.valid);
    try std.testing.expect(st.accessed.valid);
    try std.testing.expectEqual(@as(u16, 1980), st.created.year);

    var dir: ra8_io.vfs_namespace.VfsStat = .{};
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_stat("sd:/BOOKS", &dir));
    try std.testing.expect(dir.exists);
    try std.testing.expect(dir.is_directory);
    try std.testing.expect((dir.attr & c.ra8_fs_attr_directory) != 0);
    try std.testing.expectEqual(@as(u64, 0), dir.size_bytes);

    var root: ra8_io.vfs_namespace.VfsStat = .{};
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_stat("sd:/", &root));
    try std.testing.expect(root.exists);
    try std.testing.expect(root.is_directory);
    try std.testing.expect(!root.created.valid);
    try std.testing.expect(!root.modified.valid);
    try std.testing.expect(!root.accessed.valid);

    var miss: ra8_io.vfs_namespace.VfsStat = .{};
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_stat("sd:/GONE.BIN", &miss));
    try std.testing.expect(!miss.exists);
}

test "vfs rename/unlink" {
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_init());
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount("sd", @ptrCast(setupVolume())));

    try std.testing.expectEqual(c.invalid_arg, ra8_io.vfs_namespace.ra8_io_vfs_rename("sd:/HELLO.BIN", "ram:/BYE.BIN"));
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_rename("sd:/HELLO.BIN", "sd:/BYE.BIN"));
    var st: ra8_io.vfs_namespace.VfsStat = .{};
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_stat("sd:/BYE.BIN", &st));
    try std.testing.expect(st.exists);

    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_unlink("sd:/BYE.BIN"));
    var gone: ra8_io.vfs_namespace.VfsStat = .{};
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_stat("sd:/BYE.BIN", &gone));
    try std.testing.expect(!gone.exists);
}

test "vfs listdir/mkdir/unmount" {
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_init());
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount("sd", @ptrCast(setupVolume())));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount("ospi", @ptrCast(mnt)));

    var n: u32 = 0;
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_listdir("sd:/", countCb, &n));
    try std.testing.expect(n >= 1);

    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_mkdir("sd:/SUB"));
    try std.testing.expectEqual(c.exists, ra8_io.vfs_namespace.ra8_io_vfs_mkdir("sd:/SUB"));
    var m: u32 = 0;
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_listdir("sd:/SUB", countCb, &m));
    try std.testing.expectEqual(@as(u32, 0), m);

    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_unmount("sd"));
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.not_found, ra8_io.vfs.ra8_io_vfs_open("sd:/HELLO.BIN", @backingInt(c.ra8_fs_mode_read), @ptrCast(&f)));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_open("ospi:/HELLO.BIN", @backingInt(c.ra8_fs_mode_read), @ptrCast(&f)));
    try std.testing.expectEqual(c.ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.not_found, ra8_io.vfs.ra8_io_vfs_unmount("sd"));
}

test "vfs rmdir" {
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_init());
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount("sd", @ptrCast(setupVolume())));

    try std.testing.expectEqual(c.null_ptr, ra8_io.vfs_namespace.ra8_io_vfs_rmdir(null));
    try std.testing.expectEqual(c.invalid_arg, ra8_io.vfs_namespace.ra8_io_vfs_rmdir("noprefix"));
    try std.testing.expectEqual(c.not_found, ra8_io.vfs_namespace.ra8_io_vfs_rmdir("nope:/SUB"));

    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_mkdir("sd:/SUB"));
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_open("sd:/SUB/IN.BIN", @backingInt(c.ra8_fs_mode_write), @ptrCast(&f)));
    try std.testing.expectEqual(c.ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.not_empty, ra8_io.vfs_namespace.ra8_io_vfs_rmdir("sd:/SUB"));

    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_unlink("sd:/SUB/IN.BIN"));
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_rmdir("sd:/SUB"));
    try std.testing.expectEqual(c.not_found, ra8_io.vfs_namespace.ra8_io_vfs_rmdir("sd:/SUB"));
}

test "vfs name and path bounds" {
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_init());
    const m = setupVolume();
    try std.testing.expectEqual(c.invalid_arg, ra8_io.vfs.ra8_io_vfs_mount("a/b", @ptrCast(m)));

    try std.testing.expectEqual(t_long_name_len, t_long_name.len);
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount(t_long_name, @ptrCast(m)));
    var st: ra8_io.vfs_namespace.VfsStat = .{};
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_stat("longmountname12:/HELLO.BIN", &st));
    try std.testing.expect(st.exists);
    try std.testing.expectEqual(@as(u64, t_payload), st.size_bytes);

    var overlong: ra8_io.vfs_namespace.VfsStat = .{ .exists = true };
    try std.testing.expectEqual(c.invalid_arg, ra8_io.vfs_namespace.ra8_io_vfs_stat(t_overlong_path, &overlong));
    try std.testing.expect(!overlong.exists);
}

test "vfs mock stream capability guards" {
    var state: ra8_io.blockdev_ram.State = undefined;
    var blockdev: ra8_io.blockdev.Device = .{};
    var backend: c.Ra8FsBackend = .{};
    try mountMock(&state, &blockdev, &backend);

    var file: ?*ra8_io.vfs.File = null;
    try std.testing.expectEqual(c.invalid_arg, ra8_io.vfs.ra8_io_vfs_file_open("mock:/F", t_bad_mode, &file));
    try std.testing.expectEqual(c.not_supported, ra8_io.vfs.ra8_io_vfs_file_open("mock:/F", @backingInt(c.ra8_fs_mode_write), &file));
    try std.testing.expectEqual(@as(u32, 0), mock_stream.opens);
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_open("mock:/F", @backingInt(c.ra8_fs_mode_read), &file));

    var byte: u8 = 0;
    try std.testing.expectEqual(c.not_supported, ra8_io.vfs.ra8_io_vfs_file_write(file, &byte, 1));
    try std.testing.expectEqual(@as(u32, 0), mock_stream.writes);
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_sync(file));
    try std.testing.expectEqual(@as(u32, 1), mock_stream.syncs);
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_close(file));

    var got: u32 = 0;
    try std.testing.expectEqual(c.invalid_state, ra8_io.vfs.ra8_io_vfs_file_read(file, &byte, 1, &got));
}

test "vfs facade table exhaustion" {
    var state: ra8_io.blockdev_ram.State = undefined;
    var blockdev: ra8_io.blockdev.Device = .{};
    var backend: c.Ra8FsBackend = .{};
    try mountMock(&state, &blockdev, &backend);

    var files: [ra8_io.vfs.max_files]?*ra8_io.vfs.File = @splat(null);
    for (0..ra8_io.vfs.max_files) |i| {
        try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_open("mock:/F", @backingInt(c.ra8_fs_mode_read), &files[i]));
    }
    try std.testing.expectEqual(@as(u32, ra8_io.vfs.max_files), mock_stream.opens);
    var overflow: ?*ra8_io.vfs.File = null;
    try std.testing.expectEqual(c.no_mem, ra8_io.vfs.ra8_io_vfs_file_open("mock:/F", @backingInt(c.ra8_fs_mode_read), &overflow));
    try std.testing.expect(overflow == null);
    try std.testing.expectEqual(@as(u32, ra8_io.vfs.max_files), mock_stream.opens);

    try expectForeignFacadeRejected(@ptrCast(&foreign_storage));

    for (0..ra8_io.vfs.max_files) |i| {
        try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_file_close(files[i]));
    }
    try std.testing.expectEqual(@as(u32, ra8_io.vfs.max_files), mock_stream.closes);
}

test "vfs mock namespace guards" {
    var state: ra8_io.blockdev_ram.State = undefined;
    var blockdev: ra8_io.blockdev.Device = .{};
    var backend: c.Ra8FsBackend = .{};
    try mountMock(&state, &blockdev, &backend);

    try std.testing.expectEqual(c.not_supported, ra8_io.vfs_namespace.ra8_io_vfs_unlink("mock:/F"));
    try std.testing.expectEqual(c.not_supported, ra8_io.vfs_namespace.ra8_io_vfs_rename("mock:/A", "mock:/B"));
    try std.testing.expectEqual(c.not_supported, ra8_io.vfs_namespace.ra8_io_vfs_mkdir("mock:/D"));
    try std.testing.expectEqual(c.not_supported, ra8_io.vfs_namespace.ra8_io_vfs_rmdir("mock:/D"));

    var caps: ra8_io.fsfmt.Caps = .{ .supports_dir_cursor = true };
    try std.testing.expectEqual(c.not_found, ra8_io.vfs.ra8_io_vfs_get_caps("absent", &caps));
    try std.testing.expect(caps.supports_dir_cursor);
    var space: c.Ra8FsSpace = .{};
    try std.testing.expectEqual(c.not_found, ra8_io.vfs.ra8_io_vfs_free_space("absent", &space));
    try std.testing.expectEqual(c.not_found, ra8_io.vfs_namespace.ra8_io_vfs_rename("absent:/A", "absent:/B"));
}

test "vfs mock cursor guards" {
    var state: ra8_io.blockdev_ram.State = undefined;
    var blockdev: ra8_io.blockdev.Device = .{};
    var backend: c.Ra8FsBackend = .{};
    try mountMock(&state, &blockdev, &backend);

    var words: [t_mock_ws_words]u64 = @splat(0);
    const workspace: [*]u8 = @ptrCast(&words);
    var directory: ra8_io.vfs_namespace.Dir = .{};
    var bytes: u32 = 0;
    var align_val: u8 = 0;
    var max_open: u16 = 0;
    try std.testing.expectEqual(c.not_found, ra8_io.vfs_namespace.ra8_io_vfs_dir_requirements("absent:/", &bytes, &align_val, &max_open));
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_dir_requirements("mock:/", &bytes, &align_val, &max_open));
    try std.testing.expectEqual(t_mock_cursor_bytes, bytes);
    try std.testing.expectEqual(t_mock_cursor_align, align_val);
    try std.testing.expectEqual(t_mock_cursor_max, max_open);

    const ws_bytes: u32 = @sizeOf(@TypeOf(words));
    try std.testing.expectEqual(c.not_found, ra8_io.vfs_namespace.ra8_io_vfs_dir_open("absent:/", &directory, workspace, ws_bytes));
    try std.testing.expectEqual(c.no_mem, ra8_io.vfs_namespace.ra8_io_vfs_dir_open("mock:/", &directory, workspace, t_mock_small_ws));
    try std.testing.expectEqual(
        c.invalid_arg,
        ra8_io.vfs_namespace.ra8_io_vfs_dir_open("mock:/", &directory, workspace + t_misalign_offset, ws_bytes - 1),
    );
    mock.dir_open_status = c.hw_timeout;
    try std.testing.expectEqual(c.hw_timeout, ra8_io.vfs_namespace.ra8_io_vfs_dir_open("mock:/", &directory, workspace, ws_bytes));
    try std.testing.expect(!directory.is_open);

    mock.dir_open_status = c.ok;
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_dir_open("mock:/", &directory, workspace, ws_bytes));
    var entry: c.Ra8FsDirent = .{};
    var present: bool = true;
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_dir_next(&directory, &entry, &present));
    try std.testing.expect(!present);
    try std.testing.expectEqual(c.busy, ra8_io.vfs_namespace.ra8_io_vfs_dir_open("mock:/", &directory, workspace, ws_bytes));
    try std.testing.expectEqual(c.ok, ra8_io.vfs_namespace.ra8_io_vfs_dir_close(&directory));
}

test "vfs probing mount table limits" {
    var state: ra8_io.blockdev_ram.State = undefined;
    var blockdev: ra8_io.blockdev.Device = .{};
    var backend: c.Ra8FsBackend = .{};
    try mountMock(&state, &blockdev, &backend);

    try std.testing.expectEqual(c.invalid_arg, ra8_io.vfs.ra8_io_vfs_mount_auto("a/b", &backend));
    try std.testing.expectEqual(c.exists, ra8_io.vfs.ra8_io_vfs_mount_auto("mock", &backend));

    const m = setupVolume();
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount("a", @ptrCast(m)));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount("b", @ptrCast(m)));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_mount("c", @ptrCast(m)));
    try std.testing.expectEqual(c.no_mem, ra8_io.vfs.ra8_io_vfs_mount_auto("d", &backend));

    mock.unmount_status = c.hw_timeout;
    try std.testing.expectEqual(c.hw_timeout, ra8_io.vfs.ra8_io_vfs_init());
    try std.testing.expectEqual(@as(u32, 1), mock.unmounts);
    try std.testing.expectEqual(c.not_found, ra8_io.vfs.ra8_io_vfs_unmount("mock"));
    try std.testing.expectEqual(c.ok, ra8_io.vfs.ra8_io_vfs_init());
    try std.testing.expectEqual(@as(u32, 1), mock.unmounts);
}

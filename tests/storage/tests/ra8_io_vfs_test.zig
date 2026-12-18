//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_io VFS mount table and path router.

const std = @import("std");
const c = @import("storage_test_compat");

const k_byte_mask: u32 = 0xFF;
const k_t_disk_blocks: u32 = 16384;
const k_t_payload: u32 = 100;

const k_t_mock_blocks: u32 = 8;
const k_t_mock_magic: u8 = 0xC3;
const k_t_mock_name_max: u16 = 31;
const k_t_mock_cursor_bytes: u32 = 32;
const k_t_mock_cursor_align: u8 = 8;
const k_t_mock_cursor_max: u16 = 2;
const k_t_mock_small_ws: u32 = 16;
const k_t_mock_ws_words: usize = 8;
const k_t_bad_mode: u8 = 0xEE;
const k_t_misalign_offset: usize = 1;
const k_t_long_name_len: usize = 15;
const k_t_marker_index: usize = 0;
const k_t_foreign_words: usize = 8;

const k_t_long_name = "longmountname12";
const k_t_overlong_path = "sixteencharname0:/X";

const MockMount = struct {
    mounted: bool = false,
    unmounts: u32 = 0,
    unmount_status: c.ra8_err_t = c.k_ra8_ok,
    dir_open_status: c.ra8_err_t = c.k_ra8_ok,
};

const MockStream = struct {
    offset: u64 = 0,
    opens: u32 = 0,
    closes: u32 = 0,
    syncs: u32 = 0,
    writes: u32 = 0,
};

var s_disk: [k_t_disk_blocks * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_mock_disk: [k_t_mock_blocks * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_mock: MockMount = .{};
var s_mock_stream: MockStream = .{};
var s_foreign_storage: [k_t_foreign_words]u64 = @splat(0);
var s_bstate: c.ra8_io_blockdev_ram_state_t = .{};
var s_bd: c.ra8_io_blockdev_t = .{};
var s_be: c.ra8_fs_backend_t = .{};
var s_mnt: [*c]c.ra8_fs_mount_t = null;

fn setupVolume() [*c]c.ra8_fs_mount_t {
    if (s_mnt != null) {
        _ = c.ra8_fs_unmount(s_mnt);
        s_mnt = null;
    }
    _ = c.ra8_io_blockdev_ram_init(&s_bd, &s_bstate, &s_disk, k_t_disk_blocks, false);
    _ = c.ra8_io_blockdev_as_fs_backend(&s_bd, &s_be);
    var opts: c.ra8_fs_format_opts_t = .{};
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "VFS";
    _ = c.ra8_fs_format(&s_be, &opts);
    s_mnt = null;
    _ = c.ra8_fs_mount(&s_be, &s_mnt);
    var data: [k_t_payload]u8 = @splat(0);
    for (0..k_t_payload) |i| {
        data[i] = @intCast((@as(u32, @intCast(i)) + 1) & k_byte_mask);
    }
    _ = c.ra8_fs_write_file(s_mnt, "HELLO.BIN", &data, k_t_payload);
    return s_mnt;
}

fn countCb(name: [*c]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = name;
    _ = attr;
    _ = size;
    const n: *u32 = @ptrCast(@alignCast(ctx));
    n.* += 1;
}

fn mockProbe(backend: [*c]const c.ra8_fs_backend_t) callconv(.c) bool {
    if (backend == null or backend.*.read_block == null) return false;
    var block: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    if (backend.*.read_block.?(backend.*.ctx, 0, 1, &block) != c.k_ra8_ok) return false;
    return block[k_t_marker_index] == k_t_mock_magic;
}

fn mockMount(backend: [*c]const c.ra8_fs_backend_t, out_mount: [*c]?*anyopaque) callconv(.c) c.ra8_err_t {
    if (!mockProbe(backend)) return c.k_ra8_err_not_found;
    if (s_mock.mounted) return c.k_ra8_err_busy;
    s_mock.mounted = true;
    out_mount.* = &s_mock;
    return c.k_ra8_ok;
}

fn mockUnmount(mount_ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    if (mount_ctx != @as(?*anyopaque, &s_mock)) return c.k_ra8_err_invalid_arg;
    s_mock.mounted = false;
    s_mock.unmounts += 1;
    return s_mock.unmount_status;
}

fn mockOpen(mount_ctx: ?*anyopaque, path: [*c]const u8, mode: c.ra8_fs_mode_t, out_file: [*c]?*anyopaque) callconv(.c) c.ra8_err_t {
    _ = path;
    s_mock_stream.opens += 1;
    if (mount_ctx != @as(?*anyopaque, &s_mock)) return c.k_ra8_err_invalid_state;
    if (mode != c.k_ra8_fs_mode_read) return c.k_ra8_err_not_supported;
    out_file.* = &s_mock_stream;
    return c.k_ra8_ok;
}

fn mockWrite(file_ctx: ?*anyopaque, buf: ?*const anyopaque, bytes: u32) callconv(.c) c.ra8_err_t {
    _ = buf;
    _ = bytes;
    if (file_ctx != @as(?*anyopaque, &s_mock_stream)) return c.k_ra8_err_invalid_arg;
    s_mock_stream.writes += 1;
    return c.k_ra8_ok;
}

fn mockClose(file_ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    if (file_ctx != @as(?*anyopaque, &s_mock_stream)) return c.k_ra8_err_invalid_arg;
    s_mock_stream.closes += 1;
    return c.k_ra8_ok;
}

fn mockRead(file_ctx: ?*anyopaque, buf: ?*anyopaque, bytes: u32, out_read: [*c]u32) callconv(.c) c.ra8_err_t {
    _ = buf;
    _ = bytes;
    if (file_ctx != @as(?*anyopaque, &s_mock_stream)) return c.k_ra8_err_invalid_arg;
    out_read.* = 0;
    return c.k_ra8_ok;
}

fn mockSeek(file_ctx: ?*anyopaque, offset: u64) callconv(.c) c.ra8_err_t {
    if (file_ctx != @as(?*anyopaque, &s_mock_stream)) return c.k_ra8_err_invalid_arg;
    s_mock_stream.offset = offset;
    return c.k_ra8_ok;
}

fn mockTell(file_ctx: ?*const anyopaque, out_offset: [*c]u64) callconv(.c) c.ra8_err_t {
    if (file_ctx != @as(?*const anyopaque, &s_mock_stream)) return c.k_ra8_err_invalid_arg;
    out_offset.* = s_mock_stream.offset;
    return c.k_ra8_ok;
}

fn mockSize(file_ctx: ?*const anyopaque, out_bytes: [*c]u64) callconv(.c) c.ra8_err_t {
    if (file_ctx != @as(?*const anyopaque, &s_mock_stream)) return c.k_ra8_err_invalid_arg;
    out_bytes.* = 0;
    return c.k_ra8_ok;
}

fn mockSync(file_ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    if (file_ctx != @as(?*anyopaque, &s_mock_stream)) return c.k_ra8_err_invalid_arg;
    s_mock_stream.syncs += 1;
    return c.k_ra8_ok;
}

fn mockStat(mount_ctx: ?*anyopaque, path: [*c]const u8, out: [*c]c.ra8_fs_stat_t) callconv(.c) c.ra8_err_t {
    if (mount_ctx != @as(?*anyopaque, &s_mock)) return c.k_ra8_err_invalid_state;
    out.* = .{};
    if (std.mem.eql(u8, std.mem.sliceTo(path, 0), "/")) {
        out.*.attr = c.k_ra8_fs_attr_directory;
        out.*.is_directory = true;
        return c.k_ra8_ok;
    }
    return c.k_ra8_err_not_found;
}

fn mockListdir(mount_ctx: ?*anyopaque, path: [*c]const u8, cb: c.ra8_fs_listdir_cb_t, cb_ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    _ = cb;
    _ = cb_ctx;
    if (mount_ctx != @as(?*anyopaque, &s_mock)) return c.k_ra8_err_invalid_state;
    if (!std.mem.eql(u8, std.mem.sliceTo(path, 0), "/")) return c.k_ra8_err_not_found;
    return c.k_ra8_ok;
}

fn mockDirOpen(mount_ctx: ?*anyopaque, path: [*c]const u8, dir_state: ?*anyopaque, state_bytes: u32) callconv(.c) c.ra8_err_t {
    _ = path;
    if (mount_ctx != @as(?*anyopaque, &s_mock)) return c.k_ra8_err_invalid_state;
    if (state_bytes < k_t_mock_cursor_bytes) return c.k_ra8_err_invalid_size;
    const dst: [*]u8 = @ptrCast(dir_state);
    @memset(dst[0..k_t_mock_cursor_bytes], 0);
    return s_mock.dir_open_status;
}

fn mockDirNext(dir_state: ?*anyopaque, out: [*c]c.ra8_fs_dirent_t, out_entry: [*c]bool) callconv(.c) c.ra8_err_t {
    if (dir_state == null) return c.k_ra8_err_null_ptr;
    out.* = .{};
    out_entry.* = false;
    return c.k_ra8_ok;
}

fn mockDirClose(dir_state: ?*anyopaque) callconv(.c) c.ra8_err_t {
    if (dir_state == null) return c.k_ra8_err_null_ptr;
    const dst: [*]u8 = @ptrCast(dir_state);
    @memset(dst[0..k_t_mock_cursor_bytes], 0);
    return c.k_ra8_ok;
}

const s_mock_ops: c.ra8_io_fsfmt_ops_t = .{
    .probe = mockProbe,
    .mount = mockMount,
    .unmount = mockUnmount,
    .open = mockOpen,
    .close = mockClose,
    .read = mockRead,
    .write = mockWrite,
    .seek = mockSeek,
    .tell = mockTell,
    .size = mockSize,
    .sync = mockSync,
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

const s_mock_format: c.ra8_io_fsfmt_t = .{
    .name = "mockfs",
    .caps = .{
        .directory_workspace_bytes = k_t_mock_cursor_bytes,
        .max_name_len = k_t_mock_name_max,
        .max_open_directories = k_t_mock_cursor_max,
        .directory_workspace_align = k_t_mock_cursor_align,
        .supports_dir_cursor = true,
        .supports_sync = true,
        .case_sensitive = true,
    },
    .ops = &s_mock_ops,
};

fn mountMock(
    state: *c.ra8_io_blockdev_ram_state_t,
    blockdev: *c.ra8_io_blockdev_t,
    backend: *c.ra8_fs_backend_t,
) !void {
    _ = c.ra8_io_vfs_init();
    s_mock = .{};
    s_mock_stream = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_ram_init(blockdev, state, &s_mock_disk, k_t_mock_blocks, false));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_erase(blockdev, 0, k_t_mock_blocks));
    var block: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    block[k_t_marker_index] = k_t_mock_magic;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_write(blockdev, 0, 1, &block));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_as_fs_backend(blockdev, backend));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_fsfmt_register(&s_mock_format));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount_auto("mock", backend));
}

fn expectForeignFacadeRejected(foreign: ?*c.ra8_io_vfs_file_t) !void {
    var byte: u8 = 0;
    var got: u32 = 0;
    var value: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_vfs_file_close(foreign));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_vfs_file_read(foreign, &byte, 1, &got));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_vfs_file_write(foreign, &byte, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_vfs_file_seek(foreign, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_vfs_file_tell(foreign, &value));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_vfs_file_size(foreign, &value));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_vfs_file_sync(foreign));
}

test "vfs mount table" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());
    const m = setupVolume();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_vfs_mount(null, m));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_vfs_mount("sd", null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_vfs_mount("a:b", m));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_vfs_mount("", m));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount("sd", m));
    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_io_vfs_mount("sd", m));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount("a", m));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount("b", m));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount("c", m));
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_io_vfs_mount("d", m));
}

test "vfs open/read" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount("sd", setupVolume()));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_vfs_open("sd:/HELLO.BIN", c.k_ra8_fs_mode_read, null));
    var f: [*c]c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_vfs_open("noprefix", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_io_vfs_open("nope:/X", c.k_ra8_fs_mode_read, &f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_open("sd:/HELLO.BIN", c.k_ra8_fs_mode_read, &f));
    var got: [k_t_payload]u8 = @splat(0);
    var got_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &got, k_t_payload, &got_len));
    try std.testing.expectEqual(k_t_payload, got_len);
    try std.testing.expectEqual(@as(u8, 1), got[0]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

test "vfs stat" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());
    const m = setupVolume();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount("sd", m));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(m, "/BOOKS"));

    var st: c.ra8_io_vfs_stat_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_stat("sd:/HELLO.BIN", &st));
    try std.testing.expect(st.exists);
    try std.testing.expectEqual(@as(u64, k_t_payload), st.size_bytes);
    try std.testing.expect(!st.is_directory);
    try std.testing.expectEqual(@as(u8, 0), st.attr & c.k_ra8_fs_attr_directory);
    try std.testing.expect(st.created.valid);
    try std.testing.expect(st.modified.valid);
    try std.testing.expect(st.accessed.valid);
    try std.testing.expectEqual(@as(u16, 1980), st.created.value.year);

    var dir: c.ra8_io_vfs_stat_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_stat("sd:/BOOKS", &dir));
    try std.testing.expect(dir.exists);
    try std.testing.expect(dir.is_directory);
    try std.testing.expect((dir.attr & c.k_ra8_fs_attr_directory) != 0);
    try std.testing.expectEqual(@as(u64, 0), dir.size_bytes);

    var root: c.ra8_io_vfs_stat_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_stat("sd:/", &root));
    try std.testing.expect(root.exists);
    try std.testing.expect(root.is_directory);
    try std.testing.expect(!root.created.valid);
    try std.testing.expect(!root.modified.valid);
    try std.testing.expect(!root.accessed.valid);

    var miss: c.ra8_io_vfs_stat_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_stat("sd:/GONE.BIN", &miss));
    try std.testing.expect(!miss.exists);
}

test "vfs rename/unlink" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount("sd", setupVolume()));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_vfs_rename("sd:/HELLO.BIN", "ram:/BYE.BIN"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_rename("sd:/HELLO.BIN", "sd:/BYE.BIN"));
    var st: c.ra8_io_vfs_stat_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_stat("sd:/BYE.BIN", &st));
    try std.testing.expect(st.exists);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_unlink("sd:/BYE.BIN"));
    var gone: c.ra8_io_vfs_stat_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_stat("sd:/BYE.BIN", &gone));
    try std.testing.expect(!gone.exists);
}

test "vfs listdir/mkdir/unmount" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount("sd", setupVolume()));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount("ospi", s_mnt));

    var n: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_listdir("sd:/", countCb, &n));
    try std.testing.expect(n >= 1);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mkdir("sd:/SUB"));
    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_io_vfs_mkdir("sd:/SUB"));
    var m: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_listdir("sd:/SUB", countCb, &m));
    try std.testing.expectEqual(@as(u32, 0), m);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_unmount("sd"));
    var f: [*c]c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_io_vfs_open("sd:/HELLO.BIN", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_open("ospi:/HELLO.BIN", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_io_vfs_unmount("sd"));
}

test "vfs rmdir" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount("sd", setupVolume()));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_vfs_rmdir(null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_vfs_rmdir("noprefix"));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_io_vfs_rmdir("nope:/SUB"));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mkdir("sd:/SUB"));
    var f: [*c]c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_open("sd:/SUB/IN.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_err_not_empty, c.ra8_io_vfs_rmdir("sd:/SUB"));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_unlink("sd:/SUB/IN.BIN"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_rmdir("sd:/SUB"));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_io_vfs_rmdir("sd:/SUB"));
}

test "vfs name and path bounds" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());
    const m = setupVolume();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_vfs_mount("a/b", m));

    try std.testing.expectEqual(k_t_long_name_len, k_t_long_name.len);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount(k_t_long_name, m));
    var st: c.ra8_io_vfs_stat_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_stat("longmountname12:/HELLO.BIN", &st));
    try std.testing.expect(st.exists);
    try std.testing.expectEqual(@as(u64, k_t_payload), st.size_bytes);

    var overlong: c.ra8_io_vfs_stat_t = .{ .exists = true };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_vfs_stat(k_t_overlong_path, &overlong));
    try std.testing.expect(!overlong.exists);
}

test "vfs mock stream capability guards" {
    var state: c.ra8_io_blockdev_ram_state_t = .{};
    var blockdev: c.ra8_io_blockdev_t = .{};
    var backend: c.ra8_fs_backend_t = .{};
    try mountMock(&state, &blockdev, &backend);

    var file: ?*c.ra8_io_vfs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_vfs_file_open("mock:/F", k_t_bad_mode, &file));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_file_open("mock:/F", c.k_ra8_fs_mode_write, &file));
    try std.testing.expectEqual(@as(u32, 0), s_mock_stream.opens);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_open("mock:/F", c.k_ra8_fs_mode_read, &file));

    var byte: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_file_write(file, &byte, 1));
    try std.testing.expectEqual(@as(u32, 0), s_mock_stream.writes);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_sync(file));
    try std.testing.expectEqual(@as(u32, 1), s_mock_stream.syncs);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_close(file));

    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_vfs_file_read(file, &byte, 1, &got));
}

test "vfs facade table exhaustion" {
    var state: c.ra8_io_blockdev_ram_state_t = .{};
    var blockdev: c.ra8_io_blockdev_t = .{};
    var backend: c.ra8_fs_backend_t = .{};
    try mountMock(&state, &blockdev, &backend);

    var files: [c.k_ra8_io_vfs_max_files]?*c.ra8_io_vfs_file_t = @splat(null);
    for (0..c.k_ra8_io_vfs_max_files) |i| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_open("mock:/F", c.k_ra8_fs_mode_read, &files[i]));
    }
    try std.testing.expectEqual(@as(u32, c.k_ra8_io_vfs_max_files), s_mock_stream.opens);
    var overflow: ?*c.ra8_io_vfs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_io_vfs_file_open("mock:/F", c.k_ra8_fs_mode_read, &overflow));
    try std.testing.expect(overflow == null);
    try std.testing.expectEqual(@as(u32, c.k_ra8_io_vfs_max_files), s_mock_stream.opens);

    try expectForeignFacadeRejected(@ptrCast(&s_foreign_storage));

    for (0..c.k_ra8_io_vfs_max_files) |i| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_file_close(files[i]));
    }
    try std.testing.expectEqual(@as(u32, c.k_ra8_io_vfs_max_files), s_mock_stream.closes);
}

test "vfs mock namespace guards" {
    var state: c.ra8_io_blockdev_ram_state_t = .{};
    var blockdev: c.ra8_io_blockdev_t = .{};
    var backend: c.ra8_fs_backend_t = .{};
    try mountMock(&state, &blockdev, &backend);

    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_unlink("mock:/F"));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_rename("mock:/A", "mock:/B"));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_mkdir("mock:/D"));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_vfs_rmdir("mock:/D"));

    var caps: c.ra8_io_fsfmt_caps_t = .{ .supports_dir_cursor = true };
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_io_vfs_get_caps("absent", &caps));
    try std.testing.expect(caps.supports_dir_cursor);
    var space: c.ra8_fs_space_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_io_vfs_free_space("absent", &space));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_io_vfs_rename("absent:/A", "absent:/B"));
}

test "vfs mock cursor guards" {
    var state: c.ra8_io_blockdev_ram_state_t = .{};
    var blockdev: c.ra8_io_blockdev_t = .{};
    var backend: c.ra8_fs_backend_t = .{};
    try mountMock(&state, &blockdev, &backend);

    var words: [k_t_mock_ws_words]u64 = @splat(0);
    const workspace: [*]u8 = @ptrCast(&words);
    var directory: c.ra8_io_vfs_dir_t = .{};
    var bytes: u32 = 0;
    var align_val: u8 = 0;
    var max_open: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_io_vfs_dir_requirements("absent:/", &bytes, &align_val, &max_open));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_dir_requirements("mock:/", &bytes, &align_val, &max_open));
    try std.testing.expectEqual(k_t_mock_cursor_bytes, bytes);
    try std.testing.expectEqual(k_t_mock_cursor_align, align_val);
    try std.testing.expectEqual(k_t_mock_cursor_max, max_open);

    const ws_bytes: u32 = @sizeOf(@TypeOf(words));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_io_vfs_dir_open("absent:/", &directory, workspace, ws_bytes));
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_io_vfs_dir_open("mock:/", &directory, workspace, k_t_mock_small_ws));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_io_vfs_dir_open("mock:/", &directory, workspace + k_t_misalign_offset, ws_bytes - 1),
    );
    s_mock.dir_open_status = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_io_vfs_dir_open("mock:/", &directory, workspace, ws_bytes));
    try std.testing.expect(!directory.is_open);

    s_mock.dir_open_status = c.k_ra8_ok;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_dir_open("mock:/", &directory, workspace, ws_bytes));
    var entry: c.ra8_fs_dirent_t = .{};
    var present: bool = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_dir_next(&directory, &entry, &present));
    try std.testing.expect(!present);
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_io_vfs_dir_open("mock:/", &directory, workspace, ws_bytes));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_dir_close(&directory));
}

test "vfs probing mount table limits" {
    var state: c.ra8_io_blockdev_ram_state_t = .{};
    var blockdev: c.ra8_io_blockdev_t = .{};
    var backend: c.ra8_fs_backend_t = .{};
    try mountMock(&state, &blockdev, &backend);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_vfs_mount_auto("a/b", &backend));
    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_io_vfs_mount_auto("mock", &backend));

    const m = setupVolume();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount("a", m));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount("b", m));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount("c", m));
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_io_vfs_mount_auto("d", &backend));

    s_mock.unmount_status = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_io_vfs_init());
    try std.testing.expectEqual(@as(u32, 1), s_mock.unmounts);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_io_vfs_unmount("mock"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());
    try std.testing.expectEqual(@as(u32, 1), s_mock.unmounts);
}

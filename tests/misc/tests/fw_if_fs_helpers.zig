// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig filesystem & POSIX test helpers for `tests/misc/tests/fw_if_fs*.zig`.

const builtin = @import("builtin");
const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const fw_if_api = @import("fw_if_api");
const if_ra8_vfs = @import("if_ra8_vfs");
const fw_fs = @import("fw_fs");
const ra8_io = @import("ra8_io");
const ra8_posix = @import("ra8_posix");
const fs_root = @import("fw_if_fs_root");

pub const MaxAlign = extern struct {
    ll: c_longlong = 0,
    ld: c_longdouble = 0,
};

pub const Ra8Err = err.Err;
pub const ok = err.ok;
pub const fail = err.fail;
pub const no_mem = err.no_mem;
pub const invalid_arg = err.invalid_arg;
pub const invalid_state = err.invalid_state;
pub const invalid_size = err.invalid_size;
pub const not_found = err.not_found;
pub const not_supported = err.not_supported;
pub const busy = err.busy;
pub const exists = err.exists;
pub const not_initialized = err.not_initialized;
pub const not_empty = err.not_empty;
pub const access_denied = err.access_denied;
pub const protocol_error = err.protocol_error;
pub const null_ptr = err.null_ptr;

// ---- POSIX libc wrappers via std.c (zero extern fn) ------------------------
pub const Mode = std.c.mode_t;
pub const struct_stat = if (std.c.Stat == void) extern struct { st_dev: u64 = 0, st_ino: u64 = 0 } else std.c.Stat;
pub const O_RDONLY: c_int = 0;
pub const O_WRONLY: c_int = 1;
pub const O_CREAT: c_int = if (builtin.os.tag == .macos) 0x0200 else 0x0040;
pub const O_EXCL: c_int = if (builtin.os.tag == .macos) 0x0800 else 0x0080;
pub const O_DIRECTORY: c_int = if (builtin.os.tag == .macos) 0x00100000 else 0x00010000;
pub const O_NOFOLLOW: c_int = if (builtin.os.tag == .macos) 0x00000100 else 0x00020000;
pub const O_CLOEXEC: c_int = if (builtin.os.tag == .macos) 0x01000000 else 0x00080000;
pub const AT_REMOVEDIR: c_int = if (builtin.os.tag == .macos) 0x0080 else 0x0200;
pub const EINTR: c_int = 4;
pub const EIO: c_int = 5;
pub const EINVAL: c_int = 22;
pub const RA8_POSIX_CLOSE_WRAP_TEST: c_int = 1;

pub fn open(path: [*:0]const u8, oflag: c_int, mode_opt: anytype) c_int {
    const o: std.c.O = @bitCast(@as(u32, @bitCast(oflag)));
    if (@TypeOf(mode_opt) == void) return std.c.open(path, o);
    return std.c.open(path, o, @as(Mode, @intCast(mode_opt)));
}

pub fn open2(path: [*:0]const u8, oflag: c_int) c_int {
    const o: std.c.O = @bitCast(@as(u32, @bitCast(oflag)));
    return std.c.open(path, o);
}

pub fn openat3(dirfd: c_int, path: [*:0]const u8, oflag: c_int) c_int {
    const o: std.c.O = @bitCast(@as(u32, @bitCast(oflag)));
    return std.c.openat(dirfd, path, o);
}

pub fn openat4(dirfd: c_int, path: [*:0]const u8, oflag: c_int, mode: Mode) c_int {
    const o: std.c.O = @bitCast(@as(u32, @bitCast(oflag)));
    return std.c.openat(dirfd, path, o, mode);
}

pub fn close(fd: c_int) c_int {
    return std.c.close(fd);
}

pub fn write(fd: c_int, buf: *const anyopaque, count: usize) isize {
    return std.c.write(fd, @ptrCast(buf), count);
}

pub fn mkdir(path: [*:0]const u8, mode: Mode) c_int {
    return std.c.mkdir(path, mode);
}

pub fn mkdirat(dirfd: c_int, path: [*:0]const u8, mode: Mode) c_int {
    return std.c.mkdirat(dirfd, path, mode);
}

pub fn rmdir(path: [*:0]const u8) c_int {
    return std.c.rmdir(path);
}

pub fn unlink(path: [*:0]const u8) c_int {
    return std.c.unlink(path);
}

pub fn unlinkat(dirfd: c_int, path: [*:0]const u8, flags: c_int) c_int {
    return std.c.unlinkat(dirfd, path, @intCast(flags));
}

pub fn symlink(target: [*:0]const u8, linkpath: [*:0]const u8) c_int {
    return std.c.symlink(target, linkpath);
}

pub fn symlinkat(target: [*:0]const u8, newdirfd: c_int, linkpath: [*:0]const u8) c_int {
    return std.c.symlinkat(target, newdirfd, linkpath);
}

pub fn stat(path: [*:0]const u8, buf: *struct_stat) c_int {
    if (comptime std.c.Stat == void) return -1;
    return std.c.stat(path, buf);
}

pub fn fstat(fd: c_int, buf: *struct_stat) c_int {
    if (comptime std.c.Stat == void) return -1;
    return std.c.fstat(fd, buf);
}

pub fn chdir(path: [*:0]const u8) c_int {
    return std.c.chdir(path);
}

pub fn fchdir(fd: c_int) c_int {
    return std.c.fchdir(fd);
}

var mkdtemp_seq: std.atomic.Value(u32) = .init(0);

pub fn mkdtemp(template: [*:0]u8) ?[*:0]u8 {
    const slice = std.mem.span(template);
    if (slice.len < 6 or !std.mem.endsWith(u8, slice, "XXXXXX")) return null;
    const pid: u32 = @bitCast(std.c.getpid());
    const alpha = "0123456789abcdefghijklmnopqrstuvwxyz";
    var attempt: u32 = 0;
    while (attempt < 1024) : (attempt += 1) {
        var v: u64 = (@as(u64, pid) << 20) ^ mkdtemp_seq.fetchAdd(1, .monotonic) ^ (attempt *% 2654435761);
        var i: usize = 0;
        while (i < 6) : (i += 1) {
            slice[slice.len - 6 + i] = alpha[@intCast(v % alpha.len)];
            v /= alpha.len;
        }
        if (std.c.mkdir(template, 0o700) == 0) return template;
    }
    return null;
}

// ---- fw_if_api.fs & if_ra8_vfs & ra8_posix ---------------------------------
pub const fw_fs_path_cap: u16 = fw_if_api.err.path_cap;
pub const FwFsNodeType = u8;
pub const FwFsTransactionPolicy = u8;
pub const FwFs = fw_if_api.fs.Fs;
pub const FwFsCaps = fw_if_api.err.Caps;
pub const FwFsFile = fw_if_api.fs.File;
pub const FwFsDir = fw_if_api.fs.Dir;
pub const FwFsDirent = fw_if_api.err.Dirent;
pub const FwFsDirentValue = fw_if_api.err.DirentValue;
pub const FwFsStat = fw_if_api.err.Stat;
pub const FwFsSpace = fw_if_api.err.Space;
pub const FwFsTimestamp = fw_if_api.err.Timestamp;
pub const FwFsTransaction = fw_if_api.fs.Transaction;
pub const FwFsNamespace = fw_if_api.fs.Namespace;
pub const FwFsStreamPort = fw_if_api.fs.StreamPort;
pub const FwFsRa8VfsCfg = if_ra8_vfs.Config;
pub const FwFsRa8VfsState = if_ra8_vfs.State;
pub const FwFsPosixCfg = ra8_posix.FsPosixCfg;
pub const FwFsPosixState = ra8_posix.FsPosixState;
pub const posix_component_cap: u16 = ra8_posix.types.posix_component_cap;
pub const PosixRootAlias = ra8_posix.types.PosixRootAlias;
pub const posix_root_alias_none = ra8_posix.types.posix_root_alias_none;
pub const posix_root_alias_tmp = ra8_posix.types.posix_root_alias_tmp;
pub const posix_root_alias_var = ra8_posix.types.posix_root_alias_var;

pub const fw_fs_node_none = fw_if_api.err.node_none;
pub const fw_fs_node_file = fw_if_api.err.node_file;
pub const fw_fs_node_directory = fw_if_api.err.node_directory;
pub const fw_fs_node_symlink = fw_if_api.err.node_symlink;
pub const fw_fs_open_read = fw_if_api.err.open_read;
pub const fw_fs_open_write_truncate = fw_if_api.err.open_write_truncate;
pub const fw_fs_open_append = fw_if_api.err.open_append;
pub const fw_fs_open_create_new = fw_if_api.err.open_create_new;
pub const fw_fs_txn_create_new = fw_if_api.err.txn_create_new;
pub const fw_fs_txn_replace_atomic = fw_if_api.err.txn_replace_atomic;
pub const fw_fs_cap_namespace = fw_if_api.err.cap_namespace;
pub const fw_fs_cap_stream = fw_if_api.err.cap_stream;
pub const fw_fs_cap_space_query = fw_if_api.err.cap_space_query;
pub const fw_fs_cap_atomic_replace = fw_if_api.err.cap_atomic_replace;
pub const fw_fs_cap_atomic_noreplace = fw_if_api.err.cap_atomic_noreplace;
pub const fw_fs_cap_create_exclusive = fw_if_api.err.cap_create_exclusive;
pub const fw_fs_cap_file_sync = fw_if_api.err.cap_file_sync;
pub const fw_fs_cap_transactions = fw_if_api.err.cap_transactions;
pub const fw_fs_cap_removable_media = fw_if_api.err.cap_removable_media;
pub const fw_fs_cap_created_time = fw_if_api.err.cap_created_time;
pub const fw_fs_cap_modified_time = fw_if_api.err.cap_modified_time;
pub const fw_fs_cap_accessed_time = fw_if_api.err.cap_accessed_time;

pub const fw_fs_path_validate = fw_if_api.fs.fw_fs_path_validate;
pub const fw_fs_bind = fw_if_api.fs.fw_fs_bind;
pub const fw_fs_get_caps = fw_if_api.fs.fw_fs_get_caps;
pub const fw_fs_stat = fw_if_api.fs.fw_fs_stat;
pub fn fw_fs_listdir(
    names: anytype,
    path: anytype,
    max_entries: u32,
    cb: anytype,
    ctx: ?*anyopaque,
    out_count: ?*u32,
    out_complete: anytype,
) Ra8Err {
    if (@TypeOf(out_complete) == *bool or @TypeOf(out_complete) == ?*bool) {
        var flag: u8 = 0;
        const opt: ?*bool = out_complete;
        const rc = fw_if_api.fs.fw_fs_listdir(names, path, max_entries, cb, ctx, out_count, if (opt != null) &flag else null);
        if (opt) |dst| dst.* = flag != 0;
        return rc;
    }
    return fw_if_api.fs.fw_fs_listdir(names, path, max_entries, cb, ctx, out_count, out_complete);
}
pub const fw_fs_mkdir = fw_if_api.fs.fw_fs_mkdir;
pub const fw_fs_unlink = fw_if_api.fs.fw_fs_unlink;
pub const fw_fs_rmdir = fw_if_api.fs.fw_fs_rmdir;
pub fn fw_fs_rename(names: anytype, old_path: anytype, new_path: anytype, overwrite: anytype) Ra8Err {
    const flag: u8 = if (@TypeOf(overwrite) == bool) @intFromBool(overwrite) else @intCast(overwrite);
    return fw_if_api.fs.fw_fs_rename(names, old_path, new_path, flag);
}
pub const fw_fs_space = fw_if_api.fs.fw_fs_space;
pub const fw_fs_dir_open = fw_if_api.fs.fw_fs_dir_open;
pub fn fw_fs_dir_next(cursor: ?*FwFsDir, out_entry: ?*FwFsDirentValue, out_present: anytype) Ra8Err {
    if (@TypeOf(out_present) == *bool or @TypeOf(out_present) == ?*bool) {
        var flag: u8 = 0;
        const opt: ?*bool = out_present;
        const rc = fw_if_api.fs.fw_fs_dir_next(cursor, out_entry, if (opt != null) &flag else null);
        if (opt) |dst| dst.* = flag != 0;
        return rc;
    }
    return fw_if_api.fs.fw_fs_dir_next(cursor, out_entry, out_present);
}
pub const fw_fs_dir_close = fw_if_api.fs.fw_fs_dir_close;
pub const fw_fs_open = fw_if_api.fs.fw_fs_open;
pub const fw_fs_read = fw_if_api.fs.fw_fs_read;
pub const fw_fs_write = fw_if_api.fs.fw_fs_write;
pub const fw_fs_seek = fw_if_api.fs.fw_fs_seek;
pub const fw_fs_tell = fw_if_api.fs.fw_fs_tell;
pub const fw_fs_file_size = fw_if_api.fs.fw_fs_file_size;
pub const fw_fs_sync = fw_if_api.fs.fw_fs_sync;
pub const fw_fs_close = fw_if_api.fs.fw_fs_close;
pub const fw_fs_transaction_begin = fw_if_api.fs.fw_fs_transaction_begin;
pub const fw_fs_transaction_write = fw_if_api.fs.fw_fs_transaction_write;
pub const fw_fs_transaction_seek = fw_if_api.fs.fw_fs_transaction_seek;
pub const fw_fs_transaction_validate = fw_if_api.fs.fw_fs_transaction_validate;
pub fn fw_fs_transaction_commit(txn: ?*FwFsTransaction, out_published: anytype) Ra8Err {
    if (@TypeOf(out_published) == *bool or @TypeOf(out_published) == ?*bool) {
        var flag: u8 = 0;
        const opt: ?*bool = out_published;
        const rc = fw_if_api.fs.fw_fs_transaction_commit(txn, if (opt != null) &flag else null);
        if (opt) |dst| dst.* = flag != 0;
        return rc;
    }
    return fw_if_api.fs.fw_fs_transaction_commit(txn, out_published);
}
pub const fw_fs_transaction_abort = fw_if_api.fs.fw_fs_transaction_abort;

pub fn fw_fs_ra8_vfs_init(out: ?*FwFs, state: ?*FwFsRa8VfsState, cfg: ?*const FwFsRa8VfsCfg) Ra8Err {
    return if_ra8_vfs.fw_fs_ra8_vfs_init(@ptrCast(out), state, cfg);
}
pub fn fw_fs_posix_init(out: ?*FwFs, state: ?*FwFsPosixState, cfg: ?*const FwFsPosixCfg) Ra8Err {
    return ra8_posix.abi.fw_fs_posix_init(@ptrCast(out), state, cfg);
}
pub const fw_fs_posix_deinit = ra8_posix.abi.fw_fs_posix_deinit;
pub const setCloseHook = ra8_posix.setCloseHook;
pub const closeFd = ra8_posix.closeFd;
pub const closeFdPreserve = ra8_posix.closeFdPreserve;
pub const rootAliasClassify = ra8_posix.rootAliasClassify;
pub const rootAliasOpen = ra8_posix.rootAliasOpen;
pub const setTestDirectoryReader = ra8_posix.setTestDirectoryReader;

pub const ra8_test_fw_if_fs_check_contract_guards = fs_root.ra8_test_fw_if_fs_check_contract_guards;
pub const ra8_test_fw_if_fs_vfs_init_guards = fs_root.ra8_test_fw_if_fs_vfs_init_guards;
pub const fw_if_fs_test_directory_cursors = fs_root.fw_if_fs_test_directory_cursors;

pub const Ra8FsBackend = fw_fs.Backend;
pub const Ra8FsFormatOpts = fw_fs.FormatOpts;
pub const Ra8FsMount = fw_fs.Mount;
pub const ra8_fs_type_fat12 = fw_fs.fs_type_fat12;
pub const ra8_fs_format = fw_fs.abi.ra8_fs_format;
pub const ra8_fs_mount = fw_fs.abi.ra8_fs_mount;
pub const ra8_fs_unmount = fw_fs.abi.ra8_fs_unmount;

pub const ra8_io_block_size_bytes: usize = ra8_io.block_bytes;
pub const Ra8IoBlockdev = ra8_io.Blockdev;
pub const Ra8IoBlockdevRamState = ra8_io.BlockdevRamState;
pub const ra8_io_blockdev_ram_init = ra8_io.abi.ra8_io_blockdev_ram_init;
pub const ra8_io_blockdev_as_fs_backend = ra8_io.abi.ra8_io_blockdev_as_fs_backend;
pub const ra8_io_vfs_init = ra8_io.abi.ra8_io_vfs_init;
pub const ra8_io_vfs_mount = ra8_io.abi.ra8_io_vfs_mount;
pub const ra8_io_vfs_unmount = ra8_io.abi.ra8_io_vfs_unmount;

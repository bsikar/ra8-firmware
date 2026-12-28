//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig ABI types and constants for `libs/core/ra8_posix` (`ra8_posix`),
//! matching `fw_if_fs*.h`, `ra8_io_stream*.h`, `fw_if_fs_posix*.h`, and `ra8_host.h`.

const std = @import("std");
pub const fw_core = @import("fw_core");
pub const err = fw_core.err;
pub const if_api = @import("fw_if_api");
const fs_core = if_api.err;
pub const ra8_io = @import("ra8_io");
pub const fw_mem = @import("fw_mem");

pub const Ra8Err = err.Err;
pub const k_ra8_ok = err.k_ra8_ok;
pub const k_ra8_fail = err.k_ra8_fail;
pub const k_ra8_err_no_mem = err.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = err.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_state = err.k_ra8_err_invalid_state;
pub const k_ra8_err_invalid_size = err.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = err.k_ra8_err_not_found;
pub const k_ra8_err_not_supported = err.k_ra8_err_not_supported;
pub const k_ra8_err_busy = err.k_ra8_err_busy;
pub const k_ra8_err_would_block = err.k_ra8_err_would_block;
pub const k_ra8_err_exists = err.k_ra8_err_exists;
pub const k_ra8_err_not_empty = err.k_ra8_err_not_empty;
pub const k_ra8_err_not_initialized = err.k_ra8_err_not_initialized;
pub const k_ra8_err_access_denied = err.k_ra8_err_access_denied;
pub const k_ra8_err_retry_limit = err.k_ra8_err_retry_limit;
pub const k_ra8_err_comm_error = err.k_ra8_err_comm_error;
pub const k_ra8_err_protocol_error = err.k_ra8_err_protocol_error;
pub const k_ra8_err_null_ptr = err.k_ra8_err_null_ptr;

pub const k_fw_fs_path_cap: u16 = fs_core.path_cap;

pub const FsNodeType = u8;
pub const k_fw_fs_node_none = fs_core.node_none;
pub const k_fw_fs_node_file = fs_core.node_file;
pub const k_fw_fs_node_directory = fs_core.node_directory;
pub const k_fw_fs_node_symlink = fs_core.node_symlink;
pub const k_fw_fs_node_other = fs_core.node_other;

pub const FsOpenMode = u8;
pub const k_fw_fs_open_read = fs_core.open_read;
pub const k_fw_fs_open_write_truncate = fs_core.open_write_truncate;
pub const k_fw_fs_open_append = fs_core.open_append;
pub const k_fw_fs_open_create_new = fs_core.open_create_new;

pub const FsTransactionPolicy = u8;
pub const k_fw_fs_txn_create_new = fs_core.txn_create_new;
pub const k_fw_fs_txn_replace_atomic = fs_core.txn_replace_atomic;

pub const k_fw_fs_cap_namespace = fs_core.cap_namespace;
pub const k_fw_fs_cap_stream = fs_core.cap_stream;
pub const k_fw_fs_cap_space_query = fs_core.cap_space_query;
pub const k_fw_fs_cap_same_volume_rename = fs_core.cap_same_volume_rename;
pub const k_fw_fs_cap_atomic_replace = fs_core.cap_atomic_replace;
pub const k_fw_fs_cap_atomic_noreplace = fs_core.cap_atomic_noreplace;
pub const k_fw_fs_cap_create_exclusive = fs_core.cap_create_exclusive;
pub const k_fw_fs_cap_file_sync = fs_core.cap_file_sync;
pub const k_fw_fs_cap_durable_file_sync = fs_core.cap_durable_file_sync;
pub const k_fw_fs_cap_durable_directory_sync = fs_core.cap_durable_directory_sync;
pub const k_fw_fs_cap_transactions = fs_core.cap_transactions;
pub const k_fw_fs_cap_symlinks = fs_core.cap_symlinks;
pub const k_fw_fs_cap_rejects_symlink_walk = fs_core.cap_rejects_symlink_walk;
pub const k_fw_fs_cap_removable_media = fs_core.cap_removable_media;
pub const k_fw_fs_cap_created_time = fs_core.cap_created_time;
pub const k_fw_fs_cap_modified_time = fs_core.cap_modified_time;
pub const k_fw_fs_cap_accessed_time = fs_core.cap_accessed_time;

pub const FsCaps = fs_core.Caps;
pub const FsDatetime = fs_core.Datetime;
pub const FsTimestamp = fs_core.Timestamp;
pub const FsDirent = fs_core.Dirent;
pub const FsDirentValue = fs_core.DirentValue;
pub const FsSpace = fs_core.Space;
pub const FsListFn = fs_core.ListFn;

/// C ABI `FsStat` (note field name `type` vs `node_type` in `fs_core.Stat`).
pub const FsStat = extern struct {
    size_bytes: u64 = 0,
    created: FsTimestamp = .{},
    modified: FsTimestamp = .{},
    accessed: FsTimestamp = .{},
    type: FsNodeType = k_fw_fs_node_none,
    exists: bool = false,
};

pub const FsNamespaceIface = extern struct {
    stat: ?*const fn (?*anyopaque, [*:0]const u8, *FsStat) callconv(.c) Ra8Err = null,
    listdir: ?*const fn (
        ?*anyopaque,
        [*:0]const u8,
        u32,
        FsListFn,
        ?*anyopaque,
        *u32,
        *bool,
    ) callconv(.c) Ra8Err = null,
    dir_open: ?*const fn (?*anyopaque, [*:0]const u8, ?*anyopaque, u32) callconv(.c) Ra8Err = null,
    dir_next: ?*const fn (?*anyopaque, ?*anyopaque, *FsDirentValue, *bool) callconv(.c) Ra8Err = null,
    dir_close: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) Ra8Err = null,
    mkdir: ?*const fn (?*anyopaque, [*:0]const u8) callconv(.c) Ra8Err = null,
    unlink: ?*const fn (?*anyopaque, [*:0]const u8) callconv(.c) Ra8Err = null,
    rmdir: ?*const fn (?*anyopaque, [*:0]const u8) callconv(.c) Ra8Err = null,
    rename: ?*const fn (?*anyopaque, [*:0]const u8, [*:0]const u8, bool) callconv(.c) Ra8Err = null,
    space: ?*const fn (?*anyopaque, *FsSpace) callconv(.c) Ra8Err = null,
};

pub const FsStreamIface = extern struct {
    open: ?*const fn (?*anyopaque, [*:0]const u8, FsOpenMode, ?*anyopaque, u32) callconv(.c) Ra8Err = null,
    read: ?*const fn (?*anyopaque, ?*anyopaque, [*]u8, u32, *u32) callconv(.c) Ra8Err = null,
    write: ?*const fn (?*anyopaque, ?*anyopaque, [*]const u8, u32, *u32) callconv(.c) Ra8Err = null,
    seek: ?*const fn (?*anyopaque, ?*anyopaque, u64) callconv(.c) Ra8Err = null,
    tell: ?*const fn (?*anyopaque, ?*anyopaque, *u64) callconv(.c) Ra8Err = null,
    size: ?*const fn (?*anyopaque, ?*anyopaque, *u64) callconv(.c) Ra8Err = null,
    sync: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) Ra8Err = null,
    close: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) Ra8Err = null,
};

pub const FsFile = extern struct {
    iface: ?*const FsStreamIface = null,
    ctx: ?*anyopaque = null,
    state: ?*anyopaque = null,
    state_bytes: u32 = 0,
    is_open: bool = false,
};

pub const FsValidateFn = ?*const fn (?*anyopaque, *FsFile) callconv(.c) Ra8Err;

pub const FsTransactionIface = extern struct {
    begin: ?*const fn (?*anyopaque, ?*anyopaque, u32, [*:0]const u8, FsTransactionPolicy) callconv(.c) Ra8Err = null,
    write: ?*const fn (?*anyopaque, ?*anyopaque, [*]const u8, u32, *u32) callconv(.c) Ra8Err = null,
    seek: ?*const fn (?*anyopaque, ?*anyopaque, u64) callconv(.c) Ra8Err = null,
    validate: ?*const fn (?*anyopaque, ?*anyopaque, FsValidateFn, ?*anyopaque) callconv(.c) Ra8Err = null,
    commit: ?*const fn (?*anyopaque, ?*anyopaque, *bool) callconv(.c) Ra8Err = null,
    abort: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) Ra8Err = null,
};

pub const FsNamespace = extern struct {
    iface: ?*const FsNamespaceIface = null,
    ctx: ?*anyopaque = null,
    caps: FsCaps = .{},
};

pub const FsStreamPort = extern struct {
    iface: ?*const FsStreamIface = null,
    ctx: ?*anyopaque = null,
    caps: FsCaps = .{},
};

pub const FsTransactionPort = extern struct {
    iface: ?*const FsTransactionIface = null,
    ctx: ?*anyopaque = null,
    caps: FsCaps = .{},
};

pub const Fs = extern struct {
    names: FsNamespace = .{},
    streams: FsStreamPort = .{},
    transactions: FsTransactionPort = .{},
    caps: FsCaps = .{},
};

pub const Arena = fw_mem.arena.Arena;
pub const IoStream = ra8_io.Stream;

pub const IoStreamIface = extern struct {
    write: ?*const fn (?*anyopaque, ?[*]const u8, u32, ?*u32) callconv(.c) Ra8Err = null,
    flush: ?*const fn (?*anyopaque) callconv(.c) Ra8Err = null,
};

pub const IoStreamPosixState = extern struct {
    fd: c_int = -1,
};

pub const IoStreamPosixWriteFn = ?*const fn (
    ?*anyopaque,
    c_int,
    ?[*]const u8,
    u32,
    ?*c_int,
) callconv(.c) i64;

pub const FsPosixCfg = extern struct {
    root_path: ?[*:0]const u8 = null,
    removable_media: bool = false,
};

pub const FsPosixState = extern struct {
    root_fd: c_int = -1,
    transaction_id: u32 = 0,
    removable_media: bool = false,
    atomic_noreplace: bool = false,
    initialized: bool = false,
};

pub const HostCfg = extern struct {
    root_path: ?[*:0]const u8 = null,
    arena_base: ?*anyopaque = null,
    arena_bytes: u32 = 0,
    bind_filesystem: bool = false,
    bind_streams: bool = false,
    removable_media: bool = false,
};

pub const Host = extern struct {
    fs: ?*Fs = null,
    output: ?*IoStream = null,
    diagnostic: ?*IoStream = null,
    arena: Arena = .{},
    fs_storage: Fs = .{},
    fs_state: FsPosixState = .{},
    out_storage: IoStream = .{ .iface = null, .ctx = null },
    err_storage: IoStream = .{ .iface = null, .ctx = null },
    out_state: IoStreamPosixState = .{},
    err_state: IoStreamPosixState = .{},
    fs_bound: bool = false,
    opened: bool = false,
};

pub const k_posix_stage_leaf_span: u16 = 13;
pub const k_posix_max_open_files: u16 = 64;
pub const k_posix_component_cap: u16 = 256;
pub const k_posix_file_mode: u32 = 0o600;
pub const k_posix_directory_mode: u32 = 0o700;
pub const k_posix_stage_attempts: u16 = 64;

pub const PosixRootAlias = u8;
pub const k_posix_root_alias_none: PosixRootAlias = 0;
pub const k_posix_root_alias_tmp: PosixRootAlias = 1;
pub const k_posix_root_alias_var: PosixRootAlias = 2;

pub const k_posix_hex_nibble_bits: u8 = 4;
pub const k_posix_stage_hex_digits: u8 = 6;
pub const k_posix_hex_last_digit: u8 = k_posix_stage_hex_digits - 1;
pub const k_posix_hex_nibble_mask: u8 = 0x0F;

pub const k_posix_epoch_year_offset: u32 = 1900;
pub const k_posix_nanosecond_max: u32 = 999_999_999;
pub const k_posix_transaction_id_mask: u32 = 0x00FF_FFFF;

pub const k_posix_directory_buffer_bytes: u16 = 4096;
pub const k_posix_directory_read_retries: u16 = 16;

pub const k_posix_linux_reclen_offset: u8 = 16;
pub const k_posix_linux_name_offset: u8 = 19;
pub const k_posix_linux_record_align: u8 = 8;

pub const k_posix_darwin_reclen_offset: u8 = 16;
pub const k_posix_darwin_namlen_offset: u8 = 18;
pub const k_posix_darwin_name_offset: u8 = 21;
pub const k_posix_darwin_record_align: u8 = 4;

pub const PosixDirectoryRecord = extern struct {
    name: ?[*:0]const u8 = null,
    name_bytes: u16 = 0,
    record_bytes: u16 = 0,
};

pub const PosixDirectoryReader = extern struct {
    buffer: [k_posix_directory_buffer_bytes]u8 = @splat(0),
    valid_bytes: u32 = 0,
    cursor: u32 = 0,
};

pub const PosixDirectoryState = extern struct {
    reader: PosixDirectoryReader = .{},
    fd: c_int = -1,
};

pub const PosixFileState = extern struct {
    fd: c_int = -1,
};

pub const PosixTransactionState = extern struct {
    destination: [k_fw_fs_path_cap]u8 = @splat(0),
    stage: [k_fw_fs_path_cap]u8 = @splat(0),
    file_state: PosixFileState = .{},
    policy: FsTransactionPolicy = k_fw_fs_txn_create_new,
    writer_open: bool = false,
    stage_exists: bool = false,
};

pub const FsPosixTestDirReadFn = ?*const fn (
    ?*anyopaque,
    c_int,
    [*]u8,
    u32,
    *c_int,
) callconv(.c) i64;

pub fn fw_fs_bind(
    out: *Fs,
    namespace_iface: *const FsNamespaceIface,
    stream_iface: *const FsStreamIface,
    transaction_iface: *const FsTransactionIface,
    ctx: ?*anyopaque,
    caps: *const FsCaps,
) Ra8Err {
    return if_api.fs.abi.fw_fs_bind(
        @ptrCast(out),
        @ptrCast(namespace_iface),
        @ptrCast(stream_iface),
        @ptrCast(transaction_iface),
        ctx,
        caps,
    );
}

pub fn fw_fs_close(file: *FsFile) Ra8Err {
    return if_api.fs.abi.fw_fs_close(@ptrCast(file));
}

pub extern "c" fn ra8_io_stream_bind(
    stream: *IoStream,
    iface: *const IoStreamIface,
    context: ?*anyopaque,
) Ra8Err;

pub fn fw_arena_init(arena: *Arena, base: ?*anyopaque, size: u32) Ra8Err {
    const ptr: [*]u8 = @ptrCast(base orelse return k_ra8_err_null_ptr);
    return fw_mem.arena.init(arena, ptr, size).code();
}

comptime {
    std.debug.assert(@sizeOf(FsStat) == @sizeOf(fs_core.Stat));
    std.debug.assert(@offsetOf(FsStat, "type") == @offsetOf(fs_core.Stat, "node_type"));
    std.debug.assert(@offsetOf(FsStat, "exists") == @offsetOf(fs_core.Stat, "exists"));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig types and constants for `libs/core/ra8_posix` (`ra8_posix`).

const std = @import("std");
pub const fw_core = @import("fw_core");
pub const err = fw_core.err;
pub const if_api = @import("fw_if_api");
const fs_core = if_api.err;
pub const ra8_io = @import("ra8_io");
pub const fw_mem = @import("fw_mem");

pub const Ra8Err = err.Err;
pub const ra8_ok = err.ok;
pub const ra8_fail = err.fail;
pub const ra8_err_no_mem = err.no_mem;
pub const ra8_err_invalid_arg = err.invalid_arg;
pub const ra8_err_invalid_state = err.invalid_state;
pub const ra8_err_invalid_size = err.invalid_size;
pub const ra8_err_not_found = err.not_found;
pub const ra8_err_not_supported = err.not_supported;
pub const ra8_err_busy = err.busy;
pub const ra8_err_would_block = err.would_block;
pub const ra8_err_exists = err.exists;
pub const ra8_err_not_empty = err.not_empty;
pub const ra8_err_not_initialized = err.not_initialized;
pub const ra8_err_access_denied = err.access_denied;
pub const ra8_err_retry_limit = err.retry_limit;
pub const ra8_err_comm_error = err.comm_error;
pub const ra8_err_protocol_error = err.protocol_error;
pub const ra8_err_null_ptr = err.null_ptr;

pub const fw_fs_path_cap: u16 = fs_core.path_cap;

pub const FsNodeType = u8;
pub const fw_fs_node_none = fs_core.node_none;
pub const fw_fs_node_file = fs_core.node_file;
pub const fw_fs_node_directory = fs_core.node_directory;
pub const fw_fs_node_symlink = fs_core.node_symlink;
pub const fw_fs_node_other = fs_core.node_other;

pub const FsOpenMode = u8;
pub const fw_fs_open_read = fs_core.open_read;
pub const fw_fs_open_write_truncate = fs_core.open_write_truncate;
pub const fw_fs_open_append = fs_core.open_append;
pub const fw_fs_open_create_new = fs_core.open_create_new;

pub const FsTransactionPolicy = u8;
pub const fw_fs_txn_create_new = fs_core.txn_create_new;
pub const fw_fs_txn_replace_atomic = fs_core.txn_replace_atomic;

pub const fw_fs_cap_namespace = fs_core.cap_namespace;
pub const fw_fs_cap_stream = fs_core.cap_stream;
pub const fw_fs_cap_space_query = fs_core.cap_space_query;
pub const fw_fs_cap_same_volume_rename = fs_core.cap_same_volume_rename;
pub const fw_fs_cap_atomic_replace = fs_core.cap_atomic_replace;
pub const fw_fs_cap_atomic_noreplace = fs_core.cap_atomic_noreplace;
pub const fw_fs_cap_create_exclusive = fs_core.cap_create_exclusive;
pub const fw_fs_cap_file_sync = fs_core.cap_file_sync;
pub const fw_fs_cap_durable_file_sync = fs_core.cap_durable_file_sync;
pub const fw_fs_cap_durable_directory_sync = fs_core.cap_durable_directory_sync;
pub const fw_fs_cap_transactions = fs_core.cap_transactions;
pub const fw_fs_cap_symlinks = fs_core.cap_symlinks;
pub const fw_fs_cap_rejects_symlink_walk = fs_core.cap_rejects_symlink_walk;
pub const fw_fs_cap_removable_media = fs_core.cap_removable_media;
pub const fw_fs_cap_created_time = fs_core.cap_created_time;
pub const fw_fs_cap_modified_time = fs_core.cap_modified_time;
pub const fw_fs_cap_accessed_time = fs_core.cap_accessed_time;

pub const FsCaps = fs_core.Caps;
pub const FsDatetime = fs_core.Datetime;
pub const FsTimestamp = fs_core.Timestamp;
pub const FsDirent = fs_core.Dirent;
pub const FsDirentValue = fs_core.DirentValue;
pub const FsSpace = fs_core.Space;
pub const FsListFn = fs_core.ListFn;
pub const FsStat = fs_core.Stat;

pub const FsNamespaceIface = if_api.fs.NamespaceIface;
pub const FsStreamIface = if_api.fs.StreamIface;
pub const FsTransactionIface = if_api.fs.TransactionIface;
pub const FsFile = if_api.fs.File;
pub const FsValidateFn = if_api.fs.ValidateFn;
pub const FsNamespace = if_api.fs.Namespace;
pub const FsStreamPort = if_api.fs.StreamPort;
pub const FsTransactionPort = if_api.fs.TransactionPort;
pub const Fs = if_api.fs.Fs;

pub const Arena = fw_mem.arena.Arena;
pub const IoStream = ra8_io.Stream;
pub const IoStreamIface = ra8_io.StreamIface;

pub const IoStreamPosixState = struct {
    fd: i32 = -1,
};

pub const IoStreamPosixWriteFn = ?*const fn (
    ?*anyopaque,
    i32,
    ?[*]const u8,
    u32,
    ?*i32,
) i64;

pub const FsPosixCfg = struct {
    root_path: ?[]const u8 = null,
    removable_media: bool = false,
};

pub const FsPosixState = struct {
    root_fd: i32 = -1,
    transaction_id: u32 = 0,
    removable_media: bool = false,
    atomic_noreplace: bool = false,
    initialized: bool = false,
};

pub const HostCfg = struct {
    root_path: ?[]const u8 = null,
    arena_base: ?*anyopaque = null,
    arena_bytes: u32 = 0,
    bind_filesystem: bool = false,
    bind_streams: bool = false,
    removable_media: bool = false,
};

pub const Host = struct {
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

pub const posix_stage_leaf_span: u16 = 13;
pub const posix_max_open_files: u16 = 64;
pub const posix_component_cap: u16 = 256;
pub const posix_file_mode: u32 = 0o600;
pub const posix_directory_mode: u32 = 0o700;
pub const posix_stage_attempts: u16 = 64;

pub const PosixRootAlias = u8;
pub const posix_root_alias_none: PosixRootAlias = 0;
pub const posix_root_alias_tmp: PosixRootAlias = 1;
pub const posix_root_alias_var: PosixRootAlias = 2;

pub const posix_hex_nibble_bits: u8 = 4;
pub const posix_stage_hex_digits: u8 = 6;
pub const posix_hex_last_digit: u8 = posix_stage_hex_digits - 1;
pub const posix_hex_nibble_mask: u8 = 0x0F;

pub const posix_epoch_year_offset: u32 = 1900;
pub const posix_nanosecond_max: u32 = 999_999_999;
pub const posix_transaction_id_mask: u32 = 0x00FF_FFFF;

pub const posix_directory_buffer_bytes: u16 = 4096;
pub const posix_directory_read_retries: u16 = 16;

pub const posix_linux_reclen_offset: u8 = 16;
pub const posix_linux_name_offset: u8 = 19;
pub const posix_linux_record_align: u8 = 8;

pub const posix_darwin_reclen_offset: u8 = 16;
pub const posix_darwin_namlen_offset: u8 = 18;
pub const posix_darwin_name_offset: u8 = 21;
pub const posix_darwin_record_align: u8 = 4;

pub const PosixDirectoryRecord = struct {
    name: ?[]const u8 = null,
    name_bytes: u16 = 0,
    record_bytes: u16 = 0,
};

pub const PosixDirectoryReader = struct {
    buffer: [posix_directory_buffer_bytes]u8 = @splat(0),
    valid_bytes: u32 = 0,
    cursor: u32 = 0,
};

pub const PosixDirectoryState = struct {
    reader: PosixDirectoryReader = .{},
    fd: i32 = -1,
};

pub const PosixFileState = struct {
    fd: i32 = -1,
};

pub const PosixTransactionState = struct {
    destination: [fw_fs_path_cap]u8 = @splat(0),
    stage: [fw_fs_path_cap]u8 = @splat(0),
    file_state: PosixFileState = .{},
    policy: FsTransactionPolicy = fw_fs_txn_create_new,
    writer_open: bool = false,
    stage_exists: bool = false,
};

pub const FsPosixTestDirReadFn = ?*const fn (
    ?*anyopaque,
    i32,
    [*]u8,
    u32,
    *i32,
) i64;

pub fn fw_fs_bind(
    out: *Fs,
    namespace_iface: *const FsNamespaceIface,
    stream_iface: *const FsStreamIface,
    transaction_iface: *const FsTransactionIface,
    ctx: ?*anyopaque,
    caps: *const FsCaps,
) Ra8Err {
    return if_api.fs.fw_fs_bind(out, namespace_iface, stream_iface, transaction_iface, ctx, caps);
}

pub fn fw_fs_close(file: *FsFile) Ra8Err {
    return if_api.fs.fw_fs_close(file);
}

pub fn ra8_io_stream_bind(
    stream: *IoStream,
    iface: *const IoStreamIface,
    context: ?*anyopaque,
) Ra8Err {
    return ra8_io.stream.bind(stream, iface, context);
}

pub fn fw_arena_init(arena: *Arena, base: ?*anyopaque, size: u32) Ra8Err {
    const ptr = base orelse return ra8_err_null_ptr;
    return fw_mem.arena.init(arena, @ptrCast(ptr), size).code();
}

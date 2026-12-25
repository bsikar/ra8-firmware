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

pub const ra8_err_t = err.ra8_err_t;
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

pub const fw_fs_node_type_t = u8;
pub const k_fw_fs_node_none = fs_core.node_none;
pub const k_fw_fs_node_file = fs_core.node_file;
pub const k_fw_fs_node_directory = fs_core.node_directory;
pub const k_fw_fs_node_symlink = fs_core.node_symlink;
pub const k_fw_fs_node_other = fs_core.node_other;

pub const fw_fs_open_mode_t = u8;
pub const k_fw_fs_open_read = fs_core.open_read;
pub const k_fw_fs_open_write_truncate = fs_core.open_write_truncate;
pub const k_fw_fs_open_append = fs_core.open_append;
pub const k_fw_fs_open_create_new = fs_core.open_create_new;

pub const fw_fs_transaction_policy_t = u8;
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

pub const fw_fs_caps_t = fs_core.Caps;
pub const fw_fs_datetime_t = fs_core.Datetime;
pub const fw_fs_timestamp_t = fs_core.Timestamp;
pub const fw_fs_dirent_t = fs_core.Dirent;
pub const fw_fs_dirent_value_t = fs_core.DirentValue;
pub const fw_fs_space_t = fs_core.Space;
pub const fw_fs_list_fn_t = fs_core.ListFn;

/// C ABI `fw_fs_stat_t` (note field name `type` vs `node_type` in `fs_core.Stat`).
pub const fw_fs_stat_t = extern struct {
    size_bytes: u64 = 0,
    created: fw_fs_timestamp_t = .{},
    modified: fw_fs_timestamp_t = .{},
    accessed: fw_fs_timestamp_t = .{},
    type: fw_fs_node_type_t = k_fw_fs_node_none,
    exists: bool = false,
};

pub const fw_fs_namespace_iface_t = extern struct {
    stat: ?*const fn (?*anyopaque, [*:0]const u8, *fw_fs_stat_t) callconv(.c) ra8_err_t = null,
    listdir: ?*const fn (
        ?*anyopaque,
        [*:0]const u8,
        u32,
        fw_fs_list_fn_t,
        ?*anyopaque,
        *u32,
        *bool,
    ) callconv(.c) ra8_err_t = null,
    dir_open: ?*const fn (?*anyopaque, [*:0]const u8, ?*anyopaque, u32) callconv(.c) ra8_err_t = null,
    dir_next: ?*const fn (?*anyopaque, ?*anyopaque, *fw_fs_dirent_value_t, *bool) callconv(.c) ra8_err_t = null,
    dir_close: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) ra8_err_t = null,
    mkdir: ?*const fn (?*anyopaque, [*:0]const u8) callconv(.c) ra8_err_t = null,
    unlink: ?*const fn (?*anyopaque, [*:0]const u8) callconv(.c) ra8_err_t = null,
    rmdir: ?*const fn (?*anyopaque, [*:0]const u8) callconv(.c) ra8_err_t = null,
    rename: ?*const fn (?*anyopaque, [*:0]const u8, [*:0]const u8, bool) callconv(.c) ra8_err_t = null,
    space: ?*const fn (?*anyopaque, *fw_fs_space_t) callconv(.c) ra8_err_t = null,
};

pub const fw_fs_stream_iface_t = extern struct {
    open: ?*const fn (?*anyopaque, [*:0]const u8, fw_fs_open_mode_t, ?*anyopaque, u32) callconv(.c) ra8_err_t = null,
    read: ?*const fn (?*anyopaque, ?*anyopaque, [*]u8, u32, *u32) callconv(.c) ra8_err_t = null,
    write: ?*const fn (?*anyopaque, ?*anyopaque, [*]const u8, u32, *u32) callconv(.c) ra8_err_t = null,
    seek: ?*const fn (?*anyopaque, ?*anyopaque, u64) callconv(.c) ra8_err_t = null,
    tell: ?*const fn (?*anyopaque, ?*anyopaque, *u64) callconv(.c) ra8_err_t = null,
    size: ?*const fn (?*anyopaque, ?*anyopaque, *u64) callconv(.c) ra8_err_t = null,
    sync: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) ra8_err_t = null,
    close: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) ra8_err_t = null,
};

pub const fw_fs_file_t = extern struct {
    iface: ?*const fw_fs_stream_iface_t = null,
    ctx: ?*anyopaque = null,
    state: ?*anyopaque = null,
    state_bytes: u32 = 0,
    is_open: bool = false,
};

pub const fw_fs_validate_fn_t = ?*const fn (?*anyopaque, *fw_fs_file_t) callconv(.c) ra8_err_t;

pub const fw_fs_transaction_iface_t = extern struct {
    begin: ?*const fn (?*anyopaque, ?*anyopaque, u32, [*:0]const u8, fw_fs_transaction_policy_t) callconv(.c) ra8_err_t = null,
    write: ?*const fn (?*anyopaque, ?*anyopaque, [*]const u8, u32, *u32) callconv(.c) ra8_err_t = null,
    seek: ?*const fn (?*anyopaque, ?*anyopaque, u64) callconv(.c) ra8_err_t = null,
    validate: ?*const fn (?*anyopaque, ?*anyopaque, fw_fs_validate_fn_t, ?*anyopaque) callconv(.c) ra8_err_t = null,
    commit: ?*const fn (?*anyopaque, ?*anyopaque, *bool) callconv(.c) ra8_err_t = null,
    abort: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) ra8_err_t = null,
};

pub const fw_fs_namespace_t = extern struct {
    iface: ?*const fw_fs_namespace_iface_t = null,
    ctx: ?*anyopaque = null,
    caps: fw_fs_caps_t = .{},
};

pub const fw_fs_stream_port_t = extern struct {
    iface: ?*const fw_fs_stream_iface_t = null,
    ctx: ?*anyopaque = null,
    caps: fw_fs_caps_t = .{},
};

pub const fw_fs_transaction_port_t = extern struct {
    iface: ?*const fw_fs_transaction_iface_t = null,
    ctx: ?*anyopaque = null,
    caps: fw_fs_caps_t = .{},
};

pub const fw_fs_t = extern struct {
    names: fw_fs_namespace_t = .{},
    streams: fw_fs_stream_port_t = .{},
    transactions: fw_fs_transaction_port_t = .{},
    caps: fw_fs_caps_t = .{},
};

pub const fw_arena_t = fw_mem.arena.Arena;
pub const ra8_io_stream_t = ra8_io.Stream;

pub const ra8_io_stream_iface_t = extern struct {
    write: ?*const fn (?*anyopaque, ?[*]const u8, u32, ?*u32) callconv(.c) ra8_err_t = null,
    flush: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
};

pub const ra8_io_stream_posix_state_t = extern struct {
    fd: c_int = -1,
};

pub const ra8_io_stream_posix_write_fn_t = ?*const fn (
    ?*anyopaque,
    c_int,
    ?[*]const u8,
    u32,
    ?*c_int,
) callconv(.c) i64;

pub const fw_fs_posix_cfg_t = extern struct {
    root_path: ?[*:0]const u8 = null,
    removable_media: bool = false,
};

pub const fw_fs_posix_state_t = extern struct {
    root_fd: c_int = -1,
    transaction_id: u32 = 0,
    removable_media: bool = false,
    atomic_noreplace: bool = false,
    initialized: bool = false,
};

pub const ra8_host_cfg_t = extern struct {
    root_path: ?[*:0]const u8 = null,
    arena_base: ?*anyopaque = null,
    arena_bytes: u32 = 0,
    bind_filesystem: bool = false,
    bind_streams: bool = false,
    removable_media: bool = false,
};

pub const ra8_host_t = extern struct {
    fs: ?*fw_fs_t = null,
    output: ?*ra8_io_stream_t = null,
    diagnostic: ?*ra8_io_stream_t = null,
    arena: fw_arena_t = .{},
    fs_storage: fw_fs_t = .{},
    fs_state: fw_fs_posix_state_t = .{},
    out_storage: ra8_io_stream_t = .{ .iface = null, .ctx = null },
    err_storage: ra8_io_stream_t = .{ .iface = null, .ctx = null },
    out_state: ra8_io_stream_posix_state_t = .{},
    err_state: ra8_io_stream_posix_state_t = .{},
    fs_bound: bool = false,
    opened: bool = false,
};

pub const k_posix_stage_leaf_span: u16 = 13;
pub const k_posix_max_open_files: u16 = 64;
pub const k_posix_component_cap: u16 = 256;
pub const k_posix_file_mode: u32 = 0o600;
pub const k_posix_directory_mode: u32 = 0o700;
pub const k_posix_stage_attempts: u16 = 64;

pub const posix_root_alias_t = u8;
pub const k_posix_root_alias_none: posix_root_alias_t = 0;
pub const k_posix_root_alias_tmp: posix_root_alias_t = 1;
pub const k_posix_root_alias_var: posix_root_alias_t = 2;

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

pub const posix_directory_record_t = extern struct {
    name: ?[*:0]const u8 = null,
    name_bytes: u16 = 0,
    record_bytes: u16 = 0,
};

pub const posix_directory_reader_t = extern struct {
    buffer: [k_posix_directory_buffer_bytes]u8 = @splat(0),
    valid_bytes: u32 = 0,
    cursor: u32 = 0,
};

pub const posix_directory_state_t = extern struct {
    reader: posix_directory_reader_t = .{},
    fd: c_int = -1,
};

pub const posix_file_state_t = extern struct {
    fd: c_int = -1,
};

pub const posix_transaction_state_t = extern struct {
    destination: [k_fw_fs_path_cap]u8 = @splat(0),
    stage: [k_fw_fs_path_cap]u8 = @splat(0),
    file_state: posix_file_state_t = .{},
    policy: fw_fs_transaction_policy_t = k_fw_fs_txn_create_new,
    writer_open: bool = false,
    stage_exists: bool = false,
};

pub const fw_fs_posix_test_dir_read_fn_t = ?*const fn (
    ?*anyopaque,
    c_int,
    [*]u8,
    u32,
    *c_int,
) callconv(.c) i64;

pub extern "c" fn fw_fs_bind(
    out: *fw_fs_t,
    namespace_iface: *const fw_fs_namespace_iface_t,
    stream_iface: *const fw_fs_stream_iface_t,
    transaction_iface: *const fw_fs_transaction_iface_t,
    ctx: ?*anyopaque,
    caps: *const fw_fs_caps_t,
) ra8_err_t;
pub extern "c" fn fw_fs_close(file: *fw_fs_file_t) ra8_err_t;
pub extern "c" fn ra8_io_stream_bind(
    stream: *ra8_io_stream_t,
    iface: *const ra8_io_stream_iface_t,
    context: ?*anyopaque,
) ra8_err_t;
pub extern "c" fn fw_arena_init(arena: *fw_arena_t, base: ?*anyopaque, size: u32) ra8_err_t;

comptime {
    std.debug.assert(@sizeOf(fw_fs_stat_t) == @sizeOf(fs_core.Stat));
    std.debug.assert(@offsetOf(fw_fs_stat_t, "type") == @offsetOf(fs_core.Stat, "node_type"));
    std.debug.assert(@offsetOf(fw_fs_stat_t, "exists") == @offsetOf(fs_core.Stat, "exists"));
}

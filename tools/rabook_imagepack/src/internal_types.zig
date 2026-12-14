//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig-native host-tool internal types replacing `inc/ra8_fmt_host_fd_internal.h`,
//! `inc/ra8_fmt_host_spool_internal.h`, and `inc/ra8_fmt_portable_main_internal.h`.

const c = @import("c");

pub const k_ra8_fmt_host_path_cap: u32 = 1024;
pub const k_ra8_fmt_host_name_cap: u32 = 256;

pub const ra8_fmt_host_snapshot_t = extern struct {
    device: u64,
    inode: u64,
    size: u64,
    mtime_sec: i64,
    mtime_nsec: i64,
    ctime_sec: i64,
    ctime_nsec: i64,
};

pub const ra8_fmt_host_source_t = extern struct {
    fd: c_int,
    source: c.ra8_fmt_source_t,
    snapshot: ra8_fmt_host_snapshot_t,
};

pub const ra8_fmt_host_fd_sink_t = extern struct {
    fd: c_int,
};

pub const ra8_fmt_host_transaction_t = extern struct {
    parent_fd: c_int,
    stage_fd: c_int,
    position: u64,
    stage_name: [k_ra8_fmt_host_name_cap]u8,
    final_name: [k_ra8_fmt_host_name_cap]u8,
    stage_exists: bool,
    active: bool,
};

pub const ra8_fmt_host_spool_t = extern struct {
    fd: c_int,
    position: u64,
    sealed: bool,
};

pub const k_ra8_fmt_cli_convert_arena_bytes: u32 = 8 * 1024 * 1024;
pub const k_ra8_fmt_cli_record_cap: u32 = 65536;
pub const k_ra8_fmt_cli_tile_cap: u32 = 4194304;
pub const k_ra8_fmt_cli_scratch_cap: u32 = 4718848;
pub const k_ra8_fmt_cli_workspace_bytes: u32 =
    (@sizeOf(c.jof_audit_record_t) * k_ra8_fmt_cli_record_cap) +
    k_ra8_fmt_cli_tile_cap +
    k_ra8_fmt_cli_scratch_cap;
pub const k_ra8_fmt_cli_rbkc_table_cap: u32 = 65537;
pub const k_ra8_fmt_cli_rbkc_compressed_cap: u32 = 4194304;
pub const k_ra8_fmt_cli_rbkc_chunk_cap: u32 = 4194304;
pub const k_ra8_fmt_cli_rbkc_scratch_cap: u32 =
    k_ra8_fmt_cli_workspace_bytes -
    (k_ra8_fmt_cli_rbkc_table_cap * @sizeOf(u64)) -
    k_ra8_fmt_cli_rbkc_compressed_cap -
    k_ra8_fmt_cli_rbkc_chunk_cap;

pub const ra8_fmt_cli_workspace_t = extern struct {
    bytes: [k_ra8_fmt_cli_workspace_bytes]u8 align(@alignOf(c.max_align_t)),
};

pub extern fn priv_fmt_host_source_open(path: ?[*:0]const u8, max_size: u64, out: ?*ra8_fmt_host_source_t) callconv(.c) c.ra8_err_t;
pub extern fn priv_fmt_host_sources_same(first: ?*const ra8_fmt_host_source_t, second: ?*const ra8_fmt_host_source_t) callconv(.c) bool;
pub extern fn priv_fmt_host_source_unchanged(source: ?*const ra8_fmt_host_source_t) callconv(.c) c.ra8_err_t;
pub extern fn priv_fmt_host_source_close(source: ?*ra8_fmt_host_source_t) callconv(.c) void;
pub extern fn priv_fmt_host_fd_sink(state: ?*ra8_fmt_host_fd_sink_t) callconv(.c) c.ra8_fmt_sink_t;
pub extern fn priv_fmt_host_transaction_begin(dest_path: ?[*:0]const u8, state: ?*ra8_fmt_host_transaction_t, out: ?*c.ra8_fmt_transaction_t) callconv(.c) c.ra8_err_t;

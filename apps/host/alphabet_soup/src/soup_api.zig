//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig API types and extern declarations for `alphabet_soup`,
//! backed by `ra8_posix` and linked library archives.

pub const posix = @import("ra8_posix");
pub const t = posix.types;
pub const err = t.err;

pub const ra8_err_t = err.ra8_err_t;
pub const k_ra8_ok = err.k_ra8_ok;
pub const k_ra8_fail = err.k_ra8_fail;
pub const k_ra8_err_invalid_arg = err.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_size = err.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = err.k_ra8_err_not_found;
pub const k_ra8_err_range_check_failed = err.k_ra8_err_range_check_failed;
pub const k_ra8_err_null_ptr = err.k_ra8_err_null_ptr;

pub const k_fw_fs_open_read = t.k_fw_fs_open_read;
pub const k_fw_fs_open_write_truncate = t.k_fw_fs_open_write_truncate;

pub const fw_fs_t = t.fw_fs_t;
pub const fw_fs_file_t = t.fw_fs_file_t;
pub const fw_fs_namespace_t = t.fw_fs_namespace_t;
pub const fw_fs_stream_port_t = t.fw_fs_stream_port_t;
pub const fw_fs_dirent_t = t.fw_fs_dirent_t;
pub const fw_fs_space_t = t.fw_fs_space_t;
pub const fw_fs_list_fn_t = t.fw_fs_list_fn_t;
pub const fw_fs_posix_cfg_t = t.fw_fs_posix_cfg_t;
pub const fw_fs_posix_state_t = t.fw_fs_posix_state_t;

pub const ra8_io_stream_t = t.ra8_io_stream_t;
pub const ra8_io_stream_posix_state_t = t.ra8_io_stream_posix_state_t;
pub const ra8_io_stream_ram_state_t = extern struct {
    buf: ?[*]u8 = null,
    cap: u32 = 0,
    len: u32 = 0,
};

pub const ra8_host_t = t.ra8_host_t;
pub const ra8_host_cfg_t = t.ra8_host_cfg_t;

pub const ra8_host_open = posix.abi.ra8_host_open;
pub const ra8_host_close = posix.abi.ra8_host_close;
pub const fw_fs_posix_init = posix.abi.fw_fs_posix_init;
pub const fw_fs_posix_deinit = posix.abi.fw_fs_posix_deinit;
pub const ra8_io_stream_posix_init = posix.abi.ra8_io_stream_posix_init;

pub extern fn ra8_io_stream_write(s: ?*ra8_io_stream_t, buf: ?[*]const u8, len: u32, out_written: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_flush(s: ?*ra8_io_stream_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_putc(s: ?*ra8_io_stream_t, ch: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_puts(s: ?*ra8_io_stream_t, str: ?[*:0]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_put_u32(s: ?*ra8_io_stream_t, value: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_ram_init(
    s: ?*ra8_io_stream_t,
    state: ?*ra8_io_stream_ram_state_t,
    buf: ?[*]u8,
    cap: u32,
) callconv(.c) ra8_err_t;

pub extern fn fw_fs_mkdir(names: ?*const fw_fs_namespace_t, path: ?[*:0]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_fs_unlink(names: ?*const fw_fs_namespace_t, path: ?[*:0]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_fs_rmdir(names: ?*const fw_fs_namespace_t, path: ?[*:0]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_fs_listdir(
    names: ?*const fw_fs_namespace_t,
    path: ?[*:0]const u8,
    max_entries: u32,
    callback: fw_fs_list_fn_t,
    callback_ctx: ?*anyopaque,
    out_count: ?*u32,
    out_complete: ?*bool,
) callconv(.c) ra8_err_t;
pub extern fn fw_fs_space(names: ?*const fw_fs_namespace_t, out: ?*fw_fs_space_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_open(
    streams: ?*const fw_fs_stream_port_t,
    path: ?[*:0]const u8,
    mode: t.fw_fs_open_mode_t,
    file: ?*fw_fs_file_t,
    workspace: ?*anyopaque,
    workspace_size: u32,
) callconv(.c) ra8_err_t;
pub extern fn fw_fs_read(file: ?*fw_fs_file_t, dst: ?[*]u8, cap: u32, out_read: ?*u32) callconv(.c) ra8_err_t;
pub extern fn fw_fs_write(file: ?*fw_fs_file_t, source: ?[*]const u8, length: u32, out_written: ?*u32) callconv(.c) ra8_err_t;
pub extern fn fw_fs_seek(file: ?*fw_fs_file_t, absolute_offset: u64) callconv(.c) ra8_err_t;
pub extern fn fw_fs_tell(file: ?*fw_fs_file_t, out_offset: ?*u64) callconv(.c) ra8_err_t;
pub extern fn fw_fs_file_size(file: ?*fw_fs_file_t, out_size: ?*u64) callconv(.c) ra8_err_t;
pub extern fn fw_fs_close(file: ?*fw_fs_file_t) callconv(.c) ra8_err_t;

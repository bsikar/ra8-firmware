//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package facade for `libs/core/ra8_posix` (`ra8_posix`).

pub const types = @import("posix_types.zig");
const fs_bind = @import("fs_posix_bind.zig");
const stream_impl = @import("io_stream_posix_impl.zig");
const host_impl = @import("host_impl.zig");

pub const ra8_err_t = types.ra8_err_t;
pub const fw_fs_t = types.fw_fs_t;
pub const fw_fs_file_t = types.fw_fs_file_t;
pub const fw_fs_dirent_t = types.fw_fs_dirent_t;
pub const fw_fs_space_t = types.fw_fs_space_t;
pub const fw_fs_posix_cfg_t = types.fw_fs_posix_cfg_t;
pub const fw_fs_posix_state_t = types.fw_fs_posix_state_t;
pub const ra8_io_stream_t = types.ra8_io_stream_t;
pub const ra8_io_stream_posix_state_t = types.ra8_io_stream_posix_state_t;
pub const ra8_host_t = types.ra8_host_t;
pub const ra8_host_cfg_t = types.ra8_host_cfg_t;

pub const abi = struct {
    pub fn fw_fs_posix_init(
        out: ?*fw_fs_t,
        state: ?*fw_fs_posix_state_t,
        cfg: ?*const fw_fs_posix_cfg_t,
    ) callconv(.c) ra8_err_t {
        return fs_bind.init(out, state, cfg);
    }
    pub fn fw_fs_posix_deinit(state: ?*fw_fs_posix_state_t) callconv(.c) ra8_err_t {
        return fs_bind.deinit(state);
    }
    pub fn ra8_io_stream_posix_init(
        stream: ?*ra8_io_stream_t,
        state: ?*ra8_io_stream_posix_state_t,
        fd: c_int,
    ) callconv(.c) ra8_err_t {
        return stream_impl.init(stream, state, fd);
    }
    pub fn ra8_host_open(host: ?*ra8_host_t, cfg: ?*const ra8_host_cfg_t) callconv(.c) ra8_err_t {
        return host_impl.open(host, cfg);
    }
    pub fn ra8_host_close(host: ?*ra8_host_t) callconv(.c) ra8_err_t {
        return host_impl.close(host);
    }
};

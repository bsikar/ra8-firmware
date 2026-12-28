//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package facade for `libs/core/ra8_posix` (`ra8_posix`).

pub const types = @import("posix_types.zig");
const fs_bind = @import("fs_posix_bind.zig");
const stream_impl = @import("io_stream_posix_impl.zig");
const host_impl = @import("host_impl.zig");

pub const Ra8Err = types.Ra8Err;
pub const Fs = types.Fs;
pub const FsFile = types.FsFile;
pub const FsDirent = types.FsDirent;
pub const FsSpace = types.FsSpace;
pub const FsPosixCfg = types.FsPosixCfg;
pub const FsPosixState = types.FsPosixState;
pub const IoStream = types.IoStream;
pub const IoStreamPosixState = types.IoStreamPosixState;
pub const Host = types.Host;
pub const HostCfg = types.HostCfg;

pub const abi = struct {
    pub fn fw_fs_posix_init(
        out: ?*Fs,
        state: ?*FsPosixState,
        cfg: ?*const FsPosixCfg,
    ) callconv(.c) Ra8Err {
        return fs_bind.init(out, state, cfg);
    }
    pub fn fw_fs_posix_deinit(state: ?*FsPosixState) callconv(.c) Ra8Err {
        return fs_bind.deinit(state);
    }
    pub fn ra8_io_stream_posix_init(
        stream: ?*IoStream,
        state: ?*IoStreamPosixState,
        fd: c_int,
    ) callconv(.c) Ra8Err {
        return stream_impl.init(stream, state, fd);
    }
    pub fn ra8_host_open(host: ?*Host, cfg: ?*const HostCfg) callconv(.c) Ra8Err {
        return host_impl.open(host, cfg);
    }
    pub fn ra8_host_close(host: ?*Host) callconv(.c) Ra8Err {
        return host_impl.close(host);
    }
};

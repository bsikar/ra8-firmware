//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package facade for `libs/core/ra8_posix` (`ra8_posix`).

pub const types = @import("posix_types.zig");
const fs_common = @import("fs_posix_common.zig");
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

pub const writeLoop = stream_impl.writeLoop;
pub const CloseHook = fs_common.CloseHook;
pub const setCloseHook = fs_common.setCloseHook;
pub const closeFd = fs_common.closeFd;
pub const closeFdPreserve = fs_common.closeFdPreserve;
pub const rootAliasClassify = fs_common.rootAliasClassify;
pub const rootAliasOpen = fs_common.rootAliasOpen;
pub const setTestDirectoryReader = fs_common.setTestDirectoryReader;

pub const abi = struct {
    pub fn fw_fs_posix_init(
        out: ?*Fs,
        state: ?*FsPosixState,
        cfg: ?*const FsPosixCfg,
    ) Ra8Err {
        return fs_bind.init(out, state, cfg);
    }
    pub fn fw_fs_posix_deinit(state: ?*FsPosixState) Ra8Err {
        return fs_bind.deinit(state);
    }
    pub fn ra8_io_stream_posix_init(
        stream: ?*IoStream,
        state: ?*IoStreamPosixState,
        fd: c_int,
    ) Ra8Err {
        return stream_impl.init(stream, state, fd);
    }
    pub fn ra8_host_open(host: ?*Host, cfg: ?*const HostCfg) Ra8Err {
        return host_impl.open(host, cfg);
    }
    pub fn ra8_host_close(host: ?*Host) Ra8Err {
        return host_impl.close(host);
    }
};

const fw_if_api = @import("fw_if_api");
pub const Error = fw_if_api.Error;

/// Initialize a POSIX filesystem binding, returning a Zig error union.
pub fn initFs(out: *Fs, state: *FsPosixState, cfg: *const FsPosixCfg) Error!void {
    return fw_if_api.err_mod.fromCode(fs_bind.init(out, state, cfg));
}

/// Deinitialize a POSIX filesystem binding, returning a Zig error union.
pub fn deinitFs(state: *FsPosixState) Error!void {
    return fw_if_api.err_mod.fromCode(fs_bind.deinit(state));
}

/// Initialize a POSIX fd byte stream, returning a Zig error union.
pub fn initStream(stream: *IoStream, state: *IoStreamPosixState, fd: c_int) Error!void {
    return fw_if_api.err_mod.fromCode(stream_impl.init(stream, state, fd));
}

/// Open a POSIX host runtime session, returning a Zig error union.
pub fn openHost(host: *Host, cfg: *const HostCfg) Error!void {
    return fw_if_api.err_mod.fromCode(host_impl.open(host, cfg));
}

/// Close a POSIX host runtime session, returning a Zig error union.
pub fn closeHost(host: *Host) Error!void {
    return fw_if_api.err_mod.fromCode(host_impl.close(host));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig package facade for `libs/core/ra8_posix` (`ra8_posix`).

const builtin = @import("builtin");
const is_freestanding = builtin.os.tag == .freestanding;

pub const types = @import("posix_types.zig");
const fs_common = if (is_freestanding) struct {} else @import("fs_posix_common.zig");
const fs_bind = if (is_freestanding) struct {} else @import("fs_posix_bind.zig");
const stream_impl = if (is_freestanding) struct {} else @import("io_stream_posix_impl.zig");
const host_impl = if (is_freestanding) struct {} else @import("host_impl.zig");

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

pub const writeLoop = if (is_freestanding) void else stream_impl.writeLoop;
pub const CloseHook = if (is_freestanding) void else fs_common.CloseHook;
pub const setCloseHook = if (is_freestanding) void else fs_common.setCloseHook;
pub const closeFd = if (is_freestanding) void else fs_common.closeFd;
pub const closeFdPreserve = if (is_freestanding) void else fs_common.closeFdPreserve;
pub const rootAliasClassify = if (is_freestanding) void else fs_common.rootAliasClassify;
pub const rootAliasOpen = if (is_freestanding) void else fs_common.rootAliasOpen;
pub const setTestDirectoryReader = if (is_freestanding) void else fs_common.setTestDirectoryReader;

pub const abi = struct {
    pub fn fw_fs_posix_init(
        out: ?*Fs,
        state: ?*FsPosixState,
        cfg: ?*const FsPosixCfg,
    ) Ra8Err {
        if (is_freestanding) return types.ra8_err_not_supported;
        return fs_bind.init(out, state, cfg);
    }
    pub fn fw_fs_posix_deinit(state: ?*FsPosixState) Ra8Err {
        if (is_freestanding) return types.ra8_err_not_supported;
        return fs_bind.deinit(state);
    }
    pub fn ra8_io_stream_posix_init(
        stream: ?*IoStream,
        state: ?*IoStreamPosixState,
        fd: c_int,
    ) Ra8Err {
        if (is_freestanding) return types.ra8_err_not_supported;
        return stream_impl.init(stream, state, fd);
    }
    pub fn ra8_host_open(host: ?*Host, cfg: ?*const HostCfg) Ra8Err {
        if (is_freestanding) return types.ra8_err_not_supported;
        return host_impl.open(host, cfg);
    }
    pub fn ra8_host_close(host: ?*Host) Ra8Err {
        if (is_freestanding) return types.ra8_err_not_supported;
        return host_impl.close(host);
    }
};

const fw_if_api = @import("fw_if_api");
pub const Error = fw_if_api.Error;

/// Initialize a POSIX filesystem binding, returning a Zig error union.
pub fn initFs(out: *Fs, state: *FsPosixState, cfg: *const FsPosixCfg) Error!void {
    return fw_if_api.err_mod.fromCode(abi.fw_fs_posix_init(out, state, cfg));
}

/// Deinitialize a POSIX filesystem binding, returning a Zig error union.
pub fn deinitFs(state: *FsPosixState) Error!void {
    return fw_if_api.err_mod.fromCode(abi.fw_fs_posix_deinit(state));
}

/// Initialize a POSIX fd byte stream, returning a Zig error union.
pub fn initStream(stream: *IoStream, state: *IoStreamPosixState, fd: c_int) Error!void {
    return fw_if_api.err_mod.fromCode(abi.ra8_io_stream_posix_init(stream, state, fd));
}

/// Open a POSIX host runtime session, returning a Zig error union.
pub fn openHost(host: *Host, cfg: *const HostCfg) Error!void {
    return fw_if_api.err_mod.fromCode(abi.ra8_host_open(host, cfg));
}

/// Close a POSIX host runtime session, returning a Zig error union.
pub fn closeHost(host: *Host) Error!void {
    return fw_if_api.err_mod.fromCode(abi.ra8_host_close(host));
}

test "io stream write loop retries EINTR and rejects impossible progress" {
    const payload = "hello!";
    var written: u32 = 99;
    var ctx = FakeWriter{ .mode = .ok_chunked };
    const rc = posix.writeLoop(
        1,
        payload.ptr,
        payload.len,
        &written,
        fakeWrite,
        &ctx,
    );
    try std.testing.expectEqual(t.ra8_ok, rc);
    try std.testing.expectEqual(@as(u32, payload.len), written);
    try std.testing.expectEqual(@as(u32, 3), ctx.calls);

    ctx = .{ .mode = .eintr_forever };
    try std.testing.expectEqual(
        t.ra8_err_retry_limit,
        posix.writeLoop(1, payload.ptr, payload.len, &written, fakeWrite, &ctx),
    );
    try std.testing.expectEqual(@as(u32, 0), written);

    ctx = .{ .mode = .over_report };
    try std.testing.expectEqual(
        t.ra8_err_protocol_error,
        posix.writeLoop(1, payload.ptr, payload.len, &written, fakeWrite, &ctx),
    );

    ctx = .{ .mode = .zero_ok };
    try std.testing.expectEqual(
        t.ra8_err_protocol_error,
        posix.writeLoop(1, payload.ptr, payload.len, &written, fakeWrite, &ctx),
    );
}

test "io stream init rejects null arguments and negative fd" {
    var stream: t.IoStream = .{ .iface = null, .ctx = null };
    var state: t.IoStreamPosixState = .{};
    try std.testing.expectEqual(
        t.ra8_err_null_ptr,
        posix.abi.ra8_io_stream_posix_init(null, &state, 1),
    );
    try std.testing.expectEqual(
        t.ra8_err_null_ptr,
        posix.abi.ra8_io_stream_posix_init(&stream, null, 1),
    );
    try std.testing.expectEqual(
        t.ra8_err_invalid_arg,
        posix.abi.ra8_io_stream_posix_init(&stream, &state, -1),
    );
    try std.testing.expectEqual(
        t.ra8_ok,
        posix.abi.ra8_io_stream_posix_init(&stream, &state, 1),
    );
}

test "root alias classification matches exact Darwin tuples only" {
    var alias: t.PosixRootAlias = t.posix_root_alias_var;
    const tmp_target = "private/tmp";
    try std.testing.expectEqual(
        t.ra8_ok,
        posix.rootAliasClassify("tmp", tmp_target.ptr, tmp_target.len, &alias),
    );
    try std.testing.expectEqual(t.posix_root_alias_tmp, alias);

    const var_target = "private/var";
    try std.testing.expectEqual(
        t.ra8_ok,
        posix.rootAliasClassify("var", var_target.ptr, var_target.len, &alias),
    );
    try std.testing.expectEqual(t.posix_root_alias_var, alias);

    const other = "other/tmp";
    try std.testing.expectEqual(
        t.ra8_err_access_denied,
        posix.rootAliasClassify("tmp", other.ptr, other.len, &alias),
    );
    try std.testing.expectEqual(t.posix_root_alias_none, alias);
}

test "fs posix init deinit and host open argument validation" {
    var path_buf: [64]u8 = @splat(0);
    const root_slice = try std.fmt.bufPrint(path_buf[0 .. path_buf.len - 1], "/tmp/ra8_posix_zig_test_{d}", .{std.c.getpid()});
    path_buf[root_slice.len] = 0;
    const root_z: [*:0]const u8 = @ptrCast(path_buf[0..root_slice.len :0].ptr);
    _ = std.posix.system.rmdir(root_z);
    try std.testing.expectEqual(@as(c_int, 0), std.posix.system.mkdir(root_z, 0o700));
    defer _ = std.posix.system.rmdir(root_z);

    var fs: t.Fs = .{};
    var state: t.FsPosixState = .{};
    const cfg: t.FsPosixCfg = .{
        .root_path = root_z,
        .removable_media = false,
    };
    try std.testing.expectEqual(t.ra8_ok, posix.abi.fw_fs_posix_init(&fs, &state, &cfg));
    try std.testing.expect(state.root_fd >= 0);
    try std.testing.expectEqual(t.ra8_ok, posix.abi.fw_fs_posix_deinit(&state));
    try std.testing.expectEqual(@as(c_int, -1), state.root_fd);

    try std.testing.expectEqual(t.ra8_err_null_ptr, posix.abi.ra8_host_open(null, null));
}

const std = @import("std");
const posix = @This();
const t = types;

const FakeWriter = struct {
    calls: u32 = 0,
    mode: enum { ok_chunked, eintr_forever, over_report, zero_ok } = .ok_chunked,
};

fn fakeWrite(
    ctx: ?*anyopaque,
    fd: c_int,
    bytes: ?[*]const u8,
    length: u32,
    out_errno: ?*c_int,
) i64 {
    _ = fd;
    _ = bytes;
    const w: *FakeWriter = @ptrCast(@alignCast(ctx.?));
    const err_p = out_errno.?;
    w.calls += 1;
    switch (w.mode) {
        .ok_chunked => {
            if (w.calls == 1) {
                err_p.* = @backingInt(std.posix.E.INTR);
                return -1;
            }
            err_p.* = 0;
            return @min(length, 3);
        },
        .eintr_forever => {
            err_p.* = @backingInt(std.posix.E.INTR);
            return -1;
        },
        .over_report => {
            err_p.* = 0;
            return @as(i64, length) + 1;
        },
        .zero_ok => {
            err_p.* = 0;
            return 0;
        },
    }
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig unit tests for `libs/core/ra8_posix`.

const std = @import("std");
const posix = @import("ra8_posix");
const t = posix.types;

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
) callconv(.c) i64 {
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

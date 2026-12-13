//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the Zig `port/posix` implementations and C ABI exports.

const std = @import("std");
const c = @import("c");

export fn ra8_io_stream_bind(
    stream: ?*c.ra8_io_stream_t,
    iface: ?*const c.ra8_io_stream_iface_t,
    ctx: ?*anyopaque,
) callconv(.c) c.ra8_err_t {
    if (stream == null or iface == null or ctx == null) return c.k_ra8_err_null_ptr;
    if (iface.?.write == null) return c.k_ra8_err_invalid_arg;
    return c.k_ra8_ok;
}

const FakeWriter = struct {
    calls: u32 = 0,
    mode: enum { ok_chunked, eintr_forever, over_report, zero_ok } = .ok_chunked,
};

fn fakeWrite(
    ctx: ?*anyopaque,
    fd: c_int,
    bytes: [*c]const u8,
    length: u32,
    out_errno: [*c]c_int,
) callconv(.c) i64 {
    _ = fd;
    _ = bytes;
    const w: *FakeWriter = @ptrCast(@alignCast(ctx.?));
    w.calls += 1;
    switch (w.mode) {
        .ok_chunked => {
            if (w.calls == 1) {
                out_errno.* = c.EINTR;
                return -1;
            }
            out_errno.* = 0;
            return @min(length, 3);
        },
        .eintr_forever => {
            out_errno.* = c.EINTR;
            return -1;
        },
        .over_report => {
            out_errno.* = 0;
            return @as(i64, length) + 1;
        },
        .zero_ok => {
            out_errno.* = 0;
            return 0;
        },
    }
}

test "io stream write loop retries EINTR and rejects impossible progress" {
    const payload = "hello!";
    var written: u32 = 99;
    var ctx = FakeWriter{ .mode = .ok_chunked };
    const rc = c.priv_ra8_io_stream_posix_write_loop(
        1,
        payload.ptr,
        payload.len,
        &written,
        fakeWrite,
        &ctx,
    );
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rc);
    try std.testing.expectEqual(@as(u32, payload.len), written);
    try std.testing.expectEqual(@as(u32, 3), ctx.calls);

    ctx = .{ .mode = .eintr_forever };
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_retry_limit),
        c.priv_ra8_io_stream_posix_write_loop(1, payload.ptr, payload.len, &written, fakeWrite, &ctx),
    );
    try std.testing.expectEqual(@as(u32, 0), written);

    ctx = .{ .mode = .over_report };
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_protocol_error),
        c.priv_ra8_io_stream_posix_write_loop(1, payload.ptr, payload.len, &written, fakeWrite, &ctx),
    );

    ctx = .{ .mode = .zero_ok };
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_protocol_error),
        c.priv_ra8_io_stream_posix_write_loop(1, payload.ptr, payload.len, &written, fakeWrite, &ctx),
    );
}

test "io stream init rejects null arguments and negative fd" {
    var stream: c.ra8_io_stream_t = undefined;
    var state: c.ra8_io_stream_posix_state_t = undefined;
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.ra8_io_stream_posix_init(null, &state, 1),
    );
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.ra8_io_stream_posix_init(&stream, null, 1),
    );
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_invalid_arg),
        c.ra8_io_stream_posix_init(&stream, &state, -1),
    );
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_posix_init(&stream, &state, 1),
    );
}

test "root alias classification matches exact Darwin tuples only" {
    var alias: c.posix_root_alias_t = c.k_posix_root_alias_var;
    const tmp_target = "private/tmp";
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.priv_fs_posix_root_alias_classify("tmp", tmp_target.ptr, tmp_target.len, &alias),
    );
    try std.testing.expectEqual(@as(c.posix_root_alias_t, c.k_posix_root_alias_tmp), alias);

    const var_target = "private/var";
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.priv_fs_posix_root_alias_classify("var", var_target.ptr, var_target.len, &alias),
    );
    try std.testing.expectEqual(@as(c.posix_root_alias_t, c.k_posix_root_alias_var), alias);

    const other = "other/tmp";
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_access_denied),
        c.priv_fs_posix_root_alias_classify("tmp", other.ptr, other.len, &alias),
    );
    try std.testing.expectEqual(@as(c.posix_root_alias_t, c.k_posix_root_alias_none), alias);
}

test "fs posix init deinit and host open argument validation" {
    var tmpl = "/tmp/ra8_posix_zig_test_XXXXXX".*;
    const root_ptr = c.mkdtemp(&tmpl) orelse return error.OutOfMemory;
    defer _ = c.rmdir(root_ptr);

    var fs: c.fw_fs_t = undefined;
    var state: c.fw_fs_posix_state_t = std.mem.zeroes(c.fw_fs_posix_state_t);
    state.root_fd = -1;
    const cfg: c.fw_fs_posix_cfg_t = .{
        .root_path = root_ptr,
        .removable_media = false,
    };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_fs_posix_init(&fs, &state, &cfg));
    try std.testing.expect(state.root_fd >= 0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_fs_posix_deinit(&state));
    try std.testing.expectEqual(@as(c_int, -1), state.root_fd);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_host_open(null, null));
}

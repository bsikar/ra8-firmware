//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the Zig `libs/core/ra8_posix` implementations and C ABI exports.

const std = @import("std");
const posix = @import("ra8_posix");
const t = posix.types;

extern "c" fn mkdtemp(template: [*:0]u8) ?[*:0]u8;
extern "c" fn priv_ra8_io_stream_posix_write_loop(
    fd: c_int,
    bytes: ?[*]const u8,
    length: u32,
    out_written: ?*u32,
    writer: t.ra8_io_stream_posix_write_fn_t,
    writer_context: ?*anyopaque,
) t.ra8_err_t;
extern "c" fn priv_fs_posix_root_alias_classify(
    component: [*:0]const u8,
    target: [*]const u8,
    target_bytes: usize,
    out_alias: *t.posix_root_alias_t,
) t.ra8_err_t;

export fn ra8_io_stream_bind(
    stream: ?*t.ra8_io_stream_t,
    iface: ?*const t.ra8_io_stream_iface_t,
    ctx: ?*anyopaque,
) callconv(.c) t.ra8_err_t {
    if (stream == null or iface == null or ctx == null) return t.k_ra8_err_null_ptr;
    if (iface.?.write == null) return t.k_ra8_err_invalid_arg;
    return t.k_ra8_ok;
}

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
                err_p.* = @backingInt(std.c.E.INTR);
                return -1;
            }
            err_p.* = 0;
            return @min(length, 3);
        },
        .eintr_forever => {
            err_p.* = @backingInt(std.c.E.INTR);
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
    const rc = priv_ra8_io_stream_posix_write_loop(
        1,
        payload.ptr,
        payload.len,
        &written,
        fakeWrite,
        &ctx,
    );
    try std.testing.expectEqual(t.k_ra8_ok, rc);
    try std.testing.expectEqual(@as(u32, payload.len), written);
    try std.testing.expectEqual(@as(u32, 3), ctx.calls);

    ctx = .{ .mode = .eintr_forever };
    try std.testing.expectEqual(
        t.k_ra8_err_retry_limit,
        priv_ra8_io_stream_posix_write_loop(1, payload.ptr, payload.len, &written, fakeWrite, &ctx),
    );
    try std.testing.expectEqual(@as(u32, 0), written);

    ctx = .{ .mode = .over_report };
    try std.testing.expectEqual(
        t.k_ra8_err_protocol_error,
        priv_ra8_io_stream_posix_write_loop(1, payload.ptr, payload.len, &written, fakeWrite, &ctx),
    );

    ctx = .{ .mode = .zero_ok };
    try std.testing.expectEqual(
        t.k_ra8_err_protocol_error,
        priv_ra8_io_stream_posix_write_loop(1, payload.ptr, payload.len, &written, fakeWrite, &ctx),
    );
}

test "io stream init rejects null arguments and negative fd" {
    var stream: t.ra8_io_stream_t = .{ .iface = null, .ctx = null };
    var state: t.ra8_io_stream_posix_state_t = .{};
    try std.testing.expectEqual(
        t.k_ra8_err_null_ptr,
        posix.abi.ra8_io_stream_posix_init(null, &state, 1),
    );
    try std.testing.expectEqual(
        t.k_ra8_err_null_ptr,
        posix.abi.ra8_io_stream_posix_init(&stream, null, 1),
    );
    try std.testing.expectEqual(
        t.k_ra8_err_invalid_arg,
        posix.abi.ra8_io_stream_posix_init(&stream, &state, -1),
    );
    try std.testing.expectEqual(
        t.k_ra8_ok,
        posix.abi.ra8_io_stream_posix_init(&stream, &state, 1),
    );
}

test "root alias classification matches exact Darwin tuples only" {
    var alias: t.posix_root_alias_t = t.k_posix_root_alias_var;
    const tmp_target = "private/tmp";
    try std.testing.expectEqual(
        t.k_ra8_ok,
        priv_fs_posix_root_alias_classify("tmp", tmp_target.ptr, tmp_target.len, &alias),
    );
    try std.testing.expectEqual(t.k_posix_root_alias_tmp, alias);

    const var_target = "private/var";
    try std.testing.expectEqual(
        t.k_ra8_ok,
        priv_fs_posix_root_alias_classify("var", var_target.ptr, var_target.len, &alias),
    );
    try std.testing.expectEqual(t.k_posix_root_alias_var, alias);

    const other = "other/tmp";
    try std.testing.expectEqual(
        t.k_ra8_err_access_denied,
        priv_fs_posix_root_alias_classify("tmp", other.ptr, other.len, &alias),
    );
    try std.testing.expectEqual(t.k_posix_root_alias_none, alias);
}

test "fs posix init deinit and host open argument validation" {
    var tmpl = "/tmp/ra8_posix_zig_test_XXXXXX".*;
    const root_ptr = mkdtemp(&tmpl) orelse return error.OutOfMemory;
    defer _ = std.c.rmdir(root_ptr);

    var fs: t.fw_fs_t = .{};
    var state: t.fw_fs_posix_state_t = .{};
    const cfg: t.fw_fs_posix_cfg_t = .{
        .root_path = root_ptr,
        .removable_media = false,
    };
    try std.testing.expectEqual(t.k_ra8_ok, posix.abi.fw_fs_posix_init(&fs, &state, &cfg));
    try std.testing.expect(state.root_fd >= 0);
    try std.testing.expectEqual(t.k_ra8_ok, posix.abi.fw_fs_posix_deinit(&state));
    try std.testing.expectEqual(@as(c_int, -1), state.root_fd);

    try std.testing.expectEqual(t.k_ra8_err_null_ptr, posix.abi.ra8_host_open(null, null));
}

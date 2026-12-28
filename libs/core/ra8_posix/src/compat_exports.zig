//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI compatibility export table for `ra8_posix` symbols still
//! linked by external C-ABI callers (`tests/support/zig/{core_if,misc_part1}_api.zig`).
//! Scheduled for deletion in W5C once all callers use `@import("ra8_posix")`.

const build_options = @import("build_options");
const common = @import("fs_posix_common.zig");
const bind = @import("fs_posix_bind.zig");
const stream_impl = @import("io_stream_posix_impl.zig");
const host_impl = @import("host_impl.zig");
const t = common.t;

export fn fw_fs_posix_init(
    out: ?*t.Fs,
    state: ?*t.FsPosixState,
    cfg: ?*const t.FsPosixCfg,
) t.Ra8Err {
    return bind.init(out, state, cfg);
}

export fn fw_fs_posix_deinit(state: ?*t.FsPosixState) t.Ra8Err {
    return bind.deinit(state);
}

export fn ra8_io_stream_posix_init(
    stream: ?*t.IoStream,
    state: ?*t.IoStreamPosixState,
    fd: c_int,
) t.Ra8Err {
    return stream_impl.init(stream, state, fd);
}

export fn ra8_host_open(host_opt: ?*t.Host, cfg_opt: ?*const t.HostCfg) t.Ra8Err {
    return host_impl.open(host_opt, cfg_opt);
}

export fn ra8_host_close(host_opt: ?*t.Host) t.Ra8Err {
    return host_impl.close(host_opt);
}

fn compatWriteLoop(
    fd: c_int,
    bytes: ?[*]const u8,
    length: u32,
    out_written: ?*u32,
    writer: t.IoStreamPosixWriteFn,
    writer_context: ?*anyopaque,
) callconv(.c) t.Ra8Err {
    return stream_impl.writeLoop(fd, bytes, length, out_written, writer, writer_context);
}

fn compatCloseFd(fd: *c_int) callconv(.c) t.Ra8Err {
    return common.closeFd(fd);
}

fn compatCloseFdPreserve(fd: *c_int, primary: t.Ra8Err) callconv(.c) t.Ra8Err {
    return common.closeFdPreserve(fd, primary);
}

fn compatRootAliasClassify(
    component: [*:0]const u8,
    target: [*]const u8,
    target_bytes: usize,
    out_alias: *t.PosixRootAlias,
) callconv(.c) t.Ra8Err {
    return common.rootAliasClassify(component, target, target_bytes, out_alias);
}

fn compatRootAliasOpen(
    root_fd: c_int,
    alias: t.PosixRootAlias,
    out_fd: *c_int,
) callconv(.c) t.Ra8Err {
    return common.rootAliasOpen(root_fd, alias, out_fd);
}

fn compatSetTestDirectoryReader(
    reader: t.FsPosixTestDirReadFn,
    ctx: ?*anyopaque,
) callconv(.c) t.Ra8Err {
    return common.setTestDirectoryReader(reader, ctx);
}

comptime {
    @export(&compatWriteLoop, .{ .name = "priv_ra8_io_stream_posix_write_loop" });
    @export(&compatCloseFd, .{ .name = "priv_fs_posix_close_fd" });
    @export(&compatCloseFdPreserve, .{ .name = "priv_fs_posix_close_fd_preserve" });
    @export(&compatRootAliasClassify, .{ .name = "priv_fs_posix_root_alias_classify" });
    @export(&compatRootAliasOpen, .{ .name = "priv_fs_posix_root_alias_open" });
    if (build_options.posix_test) {
        @export(&compatSetTestDirectoryReader, .{ .name = "ra8_fs_posix_test_set_directory_reader" });
    }
}

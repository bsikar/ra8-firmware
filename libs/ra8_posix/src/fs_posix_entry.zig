//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI entry point for the confined POSIX filesystem archive member.

const build_options = @import("build_options");
const common = @import("fs_posix_common.zig");
const bind = @import("fs_posix_bind.zig");
const t = common.t;

pub export fn fw_fs_posix_init(
    out: ?*t.fw_fs_t,
    state: ?*t.fw_fs_posix_state_t,
    cfg: ?*const t.fw_fs_posix_cfg_t,
) callconv(.c) t.ra8_err_t {
    return bind.init(out, state, cfg);
}

pub export fn fw_fs_posix_deinit(state: ?*t.fw_fs_posix_state_t) callconv(.c) t.ra8_err_t {
    return bind.deinit(state);
}

pub export fn priv_fs_posix_close_fd(fd: *c_int) callconv(.c) t.ra8_err_t {
    return common.closeFd(fd);
}

pub export fn priv_fs_posix_close_fd_preserve(fd: *c_int, primary: t.ra8_err_t) callconv(.c) t.ra8_err_t {
    return common.closeFdPreserve(fd, primary);
}

pub export fn priv_fs_posix_root_alias_classify(
    component: [*:0]const u8,
    target: [*]const u8,
    target_bytes: usize,
    out_alias: *t.posix_root_alias_t,
) callconv(.c) t.ra8_err_t {
    return common.rootAliasClassify(component, target, target_bytes, out_alias);
}

pub export fn priv_fs_posix_root_alias_open(
    root_fd: c_int,
    alias: t.posix_root_alias_t,
    out_fd: *c_int,
) callconv(.c) t.ra8_err_t {
    return common.rootAliasOpen(root_fd, alias, out_fd);
}

fn exportSetTestDirectoryReader(
    reader: t.fw_fs_posix_test_dir_read_fn_t,
    ctx: ?*anyopaque,
) callconv(.c) t.ra8_err_t {
    return common.setTestDirectoryReader(reader, ctx);
}

comptime {
    if (build_options.posix_test) {
        @export(&exportSetTestDirectoryReader, .{ .name = "ra8_fs_posix_test_set_directory_reader" });
    }
}

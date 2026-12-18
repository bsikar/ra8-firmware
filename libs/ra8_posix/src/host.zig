//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Composition of the host filesystem, standard streams, and arena
//! (was libs/ra8_posix/src/ra8_host.c).

const std = @import("std");
const t = @import("posix_types.zig");

extern "c" fn fw_fs_posix_init(
    out: ?*t.fw_fs_t,
    state: ?*t.fw_fs_posix_state_t,
    cfg: ?*const t.fw_fs_posix_cfg_t,
) t.ra8_err_t;
extern "c" fn fw_fs_posix_deinit(state: ?*t.fw_fs_posix_state_t) t.ra8_err_t;
extern "c" fn ra8_io_stream_posix_init(
    stream: ?*t.ra8_io_stream_t,
    state: ?*t.ra8_io_stream_posix_state_t,
    fd: c_int,
) t.ra8_err_t;

fn ignoreSigpipe() t.ra8_err_t {
    var empty_mask: std.c.sigset_t = undefined;
    _ = std.c.sigemptyset(&empty_mask);
    var action: std.c.Sigaction = .{
        .handler = .{ .handler = std.c.SIG.IGN },
        .mask = empty_mask,
        .flags = 0,
    };
    if (std.c.sigaction(std.c.SIG.PIPE, &action, null) != 0) {
        return t.k_ra8_err_comm_error;
    }
    return t.k_ra8_ok;
}

fn bindFs(host: *t.ra8_host_t, cfg: *const t.ra8_host_cfg_t) t.ra8_err_t {
    if (!cfg.bind_filesystem) return t.k_ra8_ok;
    const root_path = cfg.root_path orelse return t.k_ra8_err_invalid_arg;
    const fs_cfg: t.fw_fs_posix_cfg_t = .{
        .root_path = root_path,
        .removable_media = cfg.removable_media,
    };
    host.fs_state.root_fd = -1;
    const err = fw_fs_posix_init(&host.fs_storage, &host.fs_state, &fs_cfg);
    if (err != t.k_ra8_ok) return err;
    host.fs_bound = true;
    host.fs = &host.fs_storage;
    return t.k_ra8_ok;
}

fn bindStreams(host: *t.ra8_host_t, cfg: *const t.ra8_host_cfg_t) t.ra8_err_t {
    if (!cfg.bind_streams) return t.k_ra8_ok;
    var err = ra8_io_stream_posix_init(&host.out_storage, &host.out_state, std.c.STDOUT_FILENO);
    if (err != t.k_ra8_ok) return err;
    err = ra8_io_stream_posix_init(&host.err_storage, &host.err_state, std.c.STDERR_FILENO);
    if (err != t.k_ra8_ok) return err;
    host.output = &host.out_storage;
    host.diagnostic = &host.err_storage;
    return t.k_ra8_ok;
}

fn bindArena(host: *t.ra8_host_t, cfg: *const t.ra8_host_cfg_t) t.ra8_err_t {
    if (cfg.arena_bytes == 0) return t.k_ra8_ok;
    const base = cfg.arena_base orelse return t.k_ra8_err_invalid_arg;
    return t.fw_arena_init(&host.arena, base, cfg.arena_bytes);
}

fn release(host: *t.ra8_host_t) t.ra8_err_t {
    var err: t.ra8_err_t = t.k_ra8_ok;
    if (host.fs_bound) {
        err = fw_fs_posix_deinit(&host.fs_state);
    }
    host.fs = null;
    host.output = null;
    host.diagnostic = null;
    host.arena = .{};
    host.fs_bound = false;
    host.opened = false;
    return err;
}

pub export fn ra8_host_open(
    host_opt: ?*t.ra8_host_t,
    cfg_opt: ?*const t.ra8_host_cfg_t,
) callconv(.c) t.ra8_err_t {
    const host = host_opt orelse return t.k_ra8_err_null_ptr;
    const cfg = cfg_opt orelse return t.k_ra8_err_null_ptr;
    if (host.opened) return t.k_ra8_err_exists;

    var err = ignoreSigpipe();
    if (err == t.k_ra8_ok) err = bindFs(host, cfg);
    if (err == t.k_ra8_ok) err = bindStreams(host, cfg);
    if (err == t.k_ra8_ok) err = bindArena(host, cfg);
    if (err != t.k_ra8_ok) {
        _ = release(host);
        return err;
    }
    host.opened = true;
    return t.k_ra8_ok;
}

pub export fn ra8_host_close(host_opt: ?*t.ra8_host_t) callconv(.c) t.ra8_err_t {
    const host = host_opt orelse return t.k_ra8_err_null_ptr;
    if (!host.opened) return t.k_ra8_ok;
    return release(host);
}

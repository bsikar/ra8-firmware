//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Composition of the host filesystem, standard streams, and arena
//! (was port/posix/src/ra8_host.c).

const std = @import("std");
const c = @import("c");

fn ignoreSigpipe() c.ra8_err_t {
    var empty_mask: std.c.sigset_t = undefined;
    _ = std.c.sigemptyset(&empty_mask);
    var action: std.c.Sigaction = .{
        .handler = .{ .handler = std.c.SIG.IGN },
        .mask = empty_mask,
        .flags = 0,
    };
    if (std.c.sigaction(std.c.SIG.PIPE, &action, null) != 0) {
        return c.k_ra8_err_comm_error;
    }
    return c.k_ra8_ok;
}

fn bindFs(host: *c.ra8_host_t, cfg: *const c.ra8_host_cfg_t) c.ra8_err_t {
    if (!cfg.bind_filesystem) return c.k_ra8_ok;
    const root_path = cfg.root_path orelse return c.k_ra8_err_invalid_arg;
    const fs_cfg: c.fw_fs_posix_cfg_t = .{
        .root_path = root_path,
        .removable_media = cfg.removable_media,
    };
    host.fs_state.root_fd = -1;
    const err = c.fw_fs_posix_init(&host.fs_storage, &host.fs_state, &fs_cfg);
    if (err != c.k_ra8_ok) return err;
    host.fs_bound = true;
    host.fs = &host.fs_storage;
    return c.k_ra8_ok;
}

fn bindStreams(host: *c.ra8_host_t, cfg: *const c.ra8_host_cfg_t) c.ra8_err_t {
    if (!cfg.bind_streams) return c.k_ra8_ok;
    var err = c.ra8_io_stream_posix_init(&host.out_storage, &host.out_state, c.STDOUT_FILENO);
    if (err != c.k_ra8_ok) return err;
    err = c.ra8_io_stream_posix_init(&host.err_storage, &host.err_state, c.STDERR_FILENO);
    if (err != c.k_ra8_ok) return err;
    host.output = &host.out_storage;
    host.diagnostic = &host.err_storage;
    return c.k_ra8_ok;
}

fn bindArena(host: *c.ra8_host_t, cfg: *const c.ra8_host_cfg_t) c.ra8_err_t {
    if (cfg.arena_bytes == 0) return c.k_ra8_ok;
    const base = cfg.arena_base orelse return c.k_ra8_err_invalid_arg;
    return c.ra8_arena_init(&host.arena, base, cfg.arena_bytes);
}

fn release(host: *c.ra8_host_t) c.ra8_err_t {
    var err: c.ra8_err_t = c.k_ra8_ok;
    if (host.fs_bound) {
        err = c.fw_fs_posix_deinit(&host.fs_state);
    }
    host.fs = null;
    host.output = null;
    host.diagnostic = null;
    host.arena = std.mem.zeroes(c.ra8_arena_t);
    host.fs_bound = false;
    host.opened = false;
    return err;
}

pub export fn ra8_host_open(
    host_opt: ?*c.ra8_host_t,
    cfg_opt: ?*const c.ra8_host_cfg_t,
) callconv(.c) c.ra8_err_t {
    const host = host_opt orelse return c.k_ra8_err_null_ptr;
    const cfg = cfg_opt orelse return c.k_ra8_err_null_ptr;
    if (host.opened) return c.k_ra8_err_exists;

    var err = ignoreSigpipe();
    if (err == c.k_ra8_ok) err = bindFs(host, cfg);
    if (err == c.k_ra8_ok) err = bindStreams(host, cfg);
    if (err == c.k_ra8_ok) err = bindArena(host, cfg);
    if (err != c.k_ra8_ok) {
        _ = release(host);
        return err;
    }
    host.opened = true;
    return c.k_ra8_ok;
}

pub export fn ra8_host_close(host_opt: ?*c.ra8_host_t) callconv(.c) c.ra8_err_t {
    const host = host_opt orelse return c.k_ra8_err_null_ptr;
    if (!host.opened) return c.k_ra8_ok;
    return release(host);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig composition of the host filesystem, standard streams, and arena

const std = @import("std");
const t = @import("posix_types.zig");

const fs_bind = @import("fs_posix_bind.zig");
const stream_impl = @import("io_stream_posix_impl.zig");

fn ignoreSigpipe() t.Ra8Err {
    const action: std.posix.Sigaction = .{
        .handler = .{ .handler = std.posix.SIG.IGN },
        .mask = std.posix.sigemptyset(),
        .flags = 0,
    };
    std.posix.sigaction(std.posix.SIG.PIPE, &action, null);
    return t.k_ra8_ok;
}

fn bindFs(host: *t.Host, cfg: *const t.HostCfg) t.Ra8Err {
    if (!cfg.bind_filesystem) return t.k_ra8_ok;
    const root_path = cfg.root_path orelse return t.k_ra8_err_invalid_arg;
    const fs_cfg: t.FsPosixCfg = .{
        .root_path = root_path,
        .removable_media = cfg.removable_media,
    };
    host.fs_state.root_fd = -1;
    const err = fs_bind.init(&host.fs_storage, &host.fs_state, &fs_cfg);
    if (err != t.k_ra8_ok) return err;
    host.fs_bound = true;
    host.fs = &host.fs_storage;
    return t.k_ra8_ok;
}

fn bindStreams(host: *t.Host, cfg: *const t.HostCfg) t.Ra8Err {
    if (!cfg.bind_streams) return t.k_ra8_ok;
    var err = stream_impl.init(&host.out_storage, &host.out_state, std.posix.STDOUT_FILENO);
    if (err != t.k_ra8_ok) return err;
    err = stream_impl.init(&host.err_storage, &host.err_state, std.posix.STDERR_FILENO);
    if (err != t.k_ra8_ok) return err;
    host.output = &host.out_storage;
    host.diagnostic = &host.err_storage;
    return t.k_ra8_ok;
}

fn bindArena(host: *t.Host, cfg: *const t.HostCfg) t.Ra8Err {
    if (cfg.arena_bytes == 0) return t.k_ra8_ok;
    const base = cfg.arena_base orelse return t.k_ra8_err_invalid_arg;
    return t.fw_arena_init(&host.arena, base, cfg.arena_bytes);
}

fn release(host: *t.Host) t.Ra8Err {
    var err: t.Ra8Err = t.k_ra8_ok;
    if (host.fs_bound) {
        err = fs_bind.deinit(&host.fs_state);
    }
    host.fs = null;
    host.output = null;
    host.diagnostic = null;
    host.arena = .{};
    host.fs_bound = false;
    host.opened = false;
    return err;
}

pub fn open(
    host_opt: ?*t.Host,
    cfg_opt: ?*const t.HostCfg,
) t.Ra8Err {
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

pub fn close(host_opt: ?*t.Host) t.Ra8Err {
    const host = host_opt orelse return t.k_ra8_err_null_ptr;
    if (!host.opened) return t.k_ra8_ok;
    return release(host);
}

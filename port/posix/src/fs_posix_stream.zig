//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hosted POSIX byte-stream operations for the portable filesystem port
//! (was fw_if_fs_posix_stream.c).

const std = @import("std");
const common = @import("fs_posix_common.zig");
const ops = @import("fs_posix_ops.zig");
const c = common.c;

fn openFlags(mode: c.fw_fs_open_mode_t) ?c_int {
    if (mode == c.k_fw_fs_open_read) return c.O_RDONLY | common.o_cloexec | common.o_nofollow;
    if (mode == c.k_fw_fs_open_write_truncate) return c.O_WRONLY | c.O_CREAT | c.O_TRUNC | common.o_cloexec | common.o_nofollow;
    if (mode == c.k_fw_fs_open_append) return c.O_WRONLY | c.O_CREAT | c.O_APPEND | common.o_cloexec | common.o_nofollow;
    if (mode == c.k_fw_fs_open_create_new) return c.O_WRONLY | c.O_CREAT | c.O_EXCL | common.o_cloexec | common.o_nofollow;
    return null;
}

pub fn streamOpen(
    ctx: ?*anyopaque,
    path: ?[*:0]const u8,
    mode: c.fw_fs_open_mode_t,
    file_state: ?*anyopaque,
    state_bytes: u32,
) callconv(.c) c.ra8_err_t {
    if (state_bytes < @sizeOf(c.posix_file_state_t)) return c.k_ra8_err_no_mem;
    const flags = openFlags(mode) orelse return c.k_ra8_err_invalid_arg;
    const state: *c.fw_fs_posix_state_t = @ptrCast(@alignCast(ctx.?));
    var parent_fd: c_int = -1;
    var leaf: [c.k_posix_component_cap]u8 = undefined;
    const parent = ops.parentOpen(state, path.?, &parent_fd, &leaf);
    if (parent != c.k_ra8_ok) return parent;

    const opened = c.openat(parent_fd, &leaf, flags, @as(c.mode_t, c.k_posix_file_mode));
    const saved_errno = std.c._errno().*;
    const closed = common.closeFd(&parent_fd);
    if (opened < 0) return common.mapErrno(saved_errno);
    if (closed != c.k_ra8_ok) {
        var owned = opened;
        return common.closeFdPreserve(&owned, closed);
    }
    var meta: c.struct_stat = std.mem.zeroes(c.struct_stat);
    if (c.fstat(opened, &meta) != 0 or !common.isReg(meta.st_mode)) {
        var owned = opened;
        return common.closeFdPreserve(&owned, c.k_ra8_err_invalid_arg);
    }
    const fstate: *c.posix_file_state_t = @ptrCast(@alignCast(file_state.?));
    fstate.fd = opened;
    return c.k_ra8_ok;
}

fn streamRead(
    ctx: ?*anyopaque,
    file_state: ?*anyopaque,
    dst: ?[*]u8,
    cap: u32,
    out_read: ?*u32,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    const fstate: *c.posix_file_state_t = @ptrCast(@alignCast(file_state.?));
    const fd = fstate.fd;
    while (true) {
        const got = c.read(fd, dst, @as(usize, cap));
        const saved = if (got < 0) std.c._errno().* else 0;
        if (saved == c.EINTR) continue;
        if (got < 0) return common.mapErrno(saved);
        out_read.?.* = @intCast(got);
        return c.k_ra8_ok;
    }
}

pub fn streamWrite(
    ctx: ?*anyopaque,
    file_state: ?*anyopaque,
    src: ?[*]const u8,
    len: u32,
    out_written: ?*u32,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    const fstate: *c.posix_file_state_t = @ptrCast(@alignCast(file_state.?));
    const fd = fstate.fd;
    const wptr = out_written.?;
    const sptr = src.?;
    while (wptr.* < len) {
        const remaining: u32 = len - wptr.*;
        const wrote = c.write(fd, sptr + wptr.*, @as(usize, remaining));
        const saved = if (wrote < 0) std.c._errno().* else 0;
        if (wrote < 0) {
            if (saved == c.EINTR) continue;
            return common.mapErrno(saved);
        }
        if (wrote == 0) return c.k_ra8_fail;
        wptr.* += @intCast(wrote);
    }
    return c.k_ra8_ok;
}

pub fn streamSeek(ctx: ?*anyopaque, file_state: ?*anyopaque, offset: u64) callconv(.c) c.ra8_err_t {
    _ = ctx;
    if (offset > std.math.maxInt(i64)) return c.k_ra8_err_invalid_size;
    const fstate: *c.posix_file_state_t = @ptrCast(@alignCast(file_state.?));
    if (c.lseek(fstate.fd, @intCast(offset), c.SEEK_SET) < 0) {
        return common.mapErrno(std.c._errno().*);
    }
    return c.k_ra8_ok;
}

fn streamTell(ctx: ?*anyopaque, file_state: ?*anyopaque, out_offset: ?*u64) callconv(.c) c.ra8_err_t {
    _ = ctx;
    const fstate: *c.posix_file_state_t = @ptrCast(@alignCast(file_state.?));
    const off = c.lseek(fstate.fd, 0, c.SEEK_CUR);
    if (off < 0) return common.mapErrno(std.c._errno().*);
    out_offset.?.* = @intCast(off);
    return c.k_ra8_ok;
}

pub fn streamSize(ctx: ?*anyopaque, file_state: ?*anyopaque, out_size: ?*u64) callconv(.c) c.ra8_err_t {
    _ = ctx;
    const fstate: *c.posix_file_state_t = @ptrCast(@alignCast(file_state.?));
    var meta: c.struct_stat = std.mem.zeroes(c.struct_stat);
    if (c.fstat(fstate.fd, &meta) != 0) return common.mapErrno(std.c._errno().*);
    out_size.?.* = @intCast(meta.st_size);
    return c.k_ra8_ok;
}

pub fn streamSync(ctx: ?*anyopaque, file_state: ?*anyopaque) callconv(.c) c.ra8_err_t {
    _ = ctx;
    const fstate: *c.posix_file_state_t = @ptrCast(@alignCast(file_state.?));
    if (c.fsync(fstate.fd) != 0) return common.mapErrno(std.c._errno().*);
    return c.k_ra8_ok;
}

pub fn streamClose(ctx: ?*anyopaque, file_state: ?*anyopaque) callconv(.c) c.ra8_err_t {
    _ = ctx;
    const fstate: *c.posix_file_state_t = @ptrCast(@alignCast(file_state.?));
    return common.closeFd(&fstate.fd);
}

const k_stream_iface: c.fw_fs_stream_iface_t = .{
    .open = streamOpen,
    .read = streamRead,
    .write = streamWrite,
    .seek = streamSeek,
    .tell = streamTell,
    .size = streamSize,
    .sync = streamSync,
    .close = streamClose,
};

pub fn iface() *const c.fw_fs_stream_iface_t {
    return &k_stream_iface;
}

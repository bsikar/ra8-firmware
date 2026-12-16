//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hosted POSIX byte-stream operations for the portable filesystem port
//! (was fw_if_fs_posix_stream.c).

const std = @import("std");
const common = @import("fs_posix_common.zig");
const ops = @import("fs_posix_ops.zig");
const t = common.t;
const sys = common.sys;

fn openFlags(mode: t.fw_fs_open_mode_t) ?std.c.O {
    if (mode == t.k_fw_fs_open_read) return .{ .ACCMODE = .RDONLY, .CLOEXEC = true, .NOFOLLOW = true };
    if (mode == t.k_fw_fs_open_write_truncate) return .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true, .CLOEXEC = true, .NOFOLLOW = true };
    if (mode == t.k_fw_fs_open_append) return .{ .ACCMODE = .WRONLY, .CREAT = true, .APPEND = true, .CLOEXEC = true, .NOFOLLOW = true };
    if (mode == t.k_fw_fs_open_create_new) return .{ .ACCMODE = .WRONLY, .CREAT = true, .EXCL = true, .CLOEXEC = true, .NOFOLLOW = true };
    return null;
}

pub fn streamOpen(
    ctx: ?*anyopaque,
    path: ?[*:0]const u8,
    mode: t.fw_fs_open_mode_t,
    file_state: ?*anyopaque,
    state_bytes: u32,
) callconv(.c) t.ra8_err_t {
    if (state_bytes < @sizeOf(t.posix_file_state_t)) return t.k_ra8_err_no_mem;
    const flags = openFlags(mode) orelse return t.k_ra8_err_invalid_arg;
    const state: *t.fw_fs_posix_state_t = @ptrCast(@alignCast(ctx.?));
    var parent_fd: c_int = -1;
    var leaf: [t.k_posix_component_cap]u8 = undefined;
    const parent = ops.parentOpen(state, path.?, &parent_fd, &leaf);
    if (parent != t.k_ra8_ok) return parent;

    const opened = std.c.openat(parent_fd, @ptrCast(&leaf), flags, @as(std.c.mode_t, @intCast(t.k_posix_file_mode)));
    const saved_errno = std.c._errno().*;
    const closed = common.closeFd(&parent_fd);
    if (opened < 0) return common.mapErrno(saved_errno);
    if (closed != t.k_ra8_ok) {
        var owned = opened;
        return common.closeFdPreserve(&owned, closed);
    }
    var meta: sys.StatMeta = .{};
    const stat_err = sys.statFd(opened, &meta);
    if (stat_err != 0 or !common.isReg(meta.mode)) {
        var owned = opened;
        return common.closeFdPreserve(&owned, t.k_ra8_err_invalid_arg);
    }
    const fstate: *t.posix_file_state_t = @ptrCast(@alignCast(file_state.?));
    fstate.fd = opened;
    return t.k_ra8_ok;
}

fn streamRead(
    ctx: ?*anyopaque,
    file_state: ?*anyopaque,
    dst: ?[*]u8,
    cap: u32,
    out_read: ?*u32,
) callconv(.c) t.ra8_err_t {
    _ = ctx;
    const fstate: *t.posix_file_state_t = @ptrCast(@alignCast(file_state.?));
    const fd = fstate.fd;
    while (true) {
        const got = std.c.read(fd, dst.?, @as(usize, cap));
        const saved = if (got < 0) std.c._errno().* else 0;
        if (saved == @backingInt(std.c.E.INTR)) continue;
        if (got < 0) return common.mapErrno(saved);
        out_read.?.* = @intCast(got);
        return t.k_ra8_ok;
    }
}

pub fn streamWrite(
    ctx: ?*anyopaque,
    file_state: ?*anyopaque,
    src: ?[*]const u8,
    len: u32,
    out_written: ?*u32,
) callconv(.c) t.ra8_err_t {
    _ = ctx;
    const fstate: *t.posix_file_state_t = @ptrCast(@alignCast(file_state.?));
    const fd = fstate.fd;
    const wptr = out_written.?;
    const sptr = src.?;
    while (wptr.* < len) {
        const remaining: u32 = len - wptr.*;
        const wrote = std.c.write(fd, sptr + wptr.*, @as(usize, remaining));
        const saved = if (wrote < 0) std.c._errno().* else 0;
        if (wrote < 0) {
            if (saved == @backingInt(std.c.E.INTR)) continue;
            return common.mapErrno(saved);
        }
        if (wrote == 0) return t.k_ra8_fail;
        wptr.* += @intCast(wrote);
    }
    return t.k_ra8_ok;
}

pub fn streamSeek(ctx: ?*anyopaque, file_state: ?*anyopaque, offset: u64) callconv(.c) t.ra8_err_t {
    _ = ctx;
    if (offset > std.math.maxInt(i64)) return t.k_ra8_err_invalid_size;
    const fstate: *t.posix_file_state_t = @ptrCast(@alignCast(file_state.?));
    if (std.c.lseek(fstate.fd, @intCast(offset), std.c.SEEK.SET) < 0) {
        return common.mapErrno(std.c._errno().*);
    }
    return t.k_ra8_ok;
}

fn streamTell(ctx: ?*anyopaque, file_state: ?*anyopaque, out_offset: ?*u64) callconv(.c) t.ra8_err_t {
    _ = ctx;
    const fstate: *t.posix_file_state_t = @ptrCast(@alignCast(file_state.?));
    const off = std.c.lseek(fstate.fd, 0, std.c.SEEK.CUR);
    if (off < 0) return common.mapErrno(std.c._errno().*);
    out_offset.?.* = @intCast(off);
    return t.k_ra8_ok;
}

pub fn streamSize(ctx: ?*anyopaque, file_state: ?*anyopaque, out_size: ?*u64) callconv(.c) t.ra8_err_t {
    _ = ctx;
    const fstate: *t.posix_file_state_t = @ptrCast(@alignCast(file_state.?));
    var meta: sys.StatMeta = .{};
    const err_no = sys.statFd(fstate.fd, &meta);
    if (err_no != 0) return common.mapErrno(err_no);
    out_size.?.* = meta.size;
    return t.k_ra8_ok;
}

pub fn streamSync(ctx: ?*anyopaque, file_state: ?*anyopaque) callconv(.c) t.ra8_err_t {
    _ = ctx;
    const fstate: *t.posix_file_state_t = @ptrCast(@alignCast(file_state.?));
    if (std.c.fsync(fstate.fd) != 0) return common.mapErrno(std.c._errno().*);
    return t.k_ra8_ok;
}

pub fn streamClose(ctx: ?*anyopaque, file_state: ?*anyopaque) callconv(.c) t.ra8_err_t {
    _ = ctx;
    const fstate: *t.posix_file_state_t = @ptrCast(@alignCast(file_state.?));
    return common.closeFd(&fstate.fd);
}

fn openShim(ctx: ?*anyopaque, path: [*:0]const u8, mode: t.fw_fs_open_mode_t, file_state: ?*anyopaque, state_bytes: u32) callconv(.c) t.ra8_err_t {
    return streamOpen(ctx, path, mode, file_state, state_bytes);
}

fn readShim(ctx: ?*anyopaque, file_state: ?*anyopaque, dst: [*]u8, cap: u32, out_read: *u32) callconv(.c) t.ra8_err_t {
    return streamRead(ctx, file_state, dst, cap, out_read);
}

fn writeShim(ctx: ?*anyopaque, file_state: ?*anyopaque, src: [*]const u8, len: u32, out_written: *u32) callconv(.c) t.ra8_err_t {
    return streamWrite(ctx, file_state, src, len, out_written);
}

fn tellShim(ctx: ?*anyopaque, file_state: ?*anyopaque, out_offset: *u64) callconv(.c) t.ra8_err_t {
    return streamTell(ctx, file_state, out_offset);
}

fn sizeShim(ctx: ?*anyopaque, file_state: ?*anyopaque, out_size: *u64) callconv(.c) t.ra8_err_t {
    return streamSize(ctx, file_state, out_size);
}

const k_stream_iface: t.fw_fs_stream_iface_t = .{
    .open = openShim,
    .read = readShim,
    .write = writeShim,
    .seek = streamSeek,
    .tell = tellShim,
    .size = sizeShim,
    .sync = streamSync,
    .close = streamClose,
};

pub fn iface() *const t.fw_fs_stream_iface_t {
    return &k_stream_iface;
}

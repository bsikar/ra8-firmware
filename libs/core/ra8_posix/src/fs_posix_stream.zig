//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hosted POSIX byte-stream operations for the portable filesystem port

const std = @import("std");
const common = @import("fs_posix_common.zig");
const ops = @import("fs_posix_ops.zig");
const t = common.t;
const sys = common.sys;

fn openFlags(mode: t.FsOpenMode) ?std.posix.O {
    if (mode == t.k_fw_fs_open_read) return .{ .ACCMODE = .RDONLY, .CLOEXEC = true, .NOFOLLOW = true };
    if (mode == t.k_fw_fs_open_write_truncate) return .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true, .CLOEXEC = true, .NOFOLLOW = true };
    if (mode == t.k_fw_fs_open_append) return .{ .ACCMODE = .WRONLY, .CREAT = true, .APPEND = true, .CLOEXEC = true, .NOFOLLOW = true };
    if (mode == t.k_fw_fs_open_create_new) return .{ .ACCMODE = .WRONLY, .CREAT = true, .EXCL = true, .CLOEXEC = true, .NOFOLLOW = true };
    return null;
}

pub fn streamOpen(
    ctx: ?*anyopaque,
    path: ?[*:0]const u8,
    mode: t.FsOpenMode,
    file_state: ?*anyopaque,
    state_bytes: u32,
) callconv(.c) t.Ra8Err {
    if (state_bytes < @sizeOf(t.PosixFileState)) return t.k_ra8_err_no_mem;
    const flags = openFlags(mode) orelse return t.k_ra8_err_invalid_arg;
    const raw_ctx = ctx orelse return t.k_ra8_err_null_ptr;
    const p = path orelse return t.k_ra8_err_null_ptr;
    const raw_fstate = file_state orelse return t.k_ra8_err_null_ptr;
    const state: *t.FsPosixState = @ptrCast(@alignCast(raw_ctx));
    var parent_fd: c_int = -1;
    var leaf: [t.k_posix_component_cap]u8 = undefined;
    const parent = ops.parentOpen(state, p, &parent_fd, &leaf);
    if (parent != t.k_ra8_ok) return parent;

    const opened = std.posix.system.openat(parent_fd, @ptrCast(&leaf), flags, @as(std.posix.mode_t, @intCast(t.k_posix_file_mode)));
    const saved_errno = std.posix.system._errno().*;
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
    const fstate: *t.PosixFileState = @ptrCast(@alignCast(raw_fstate));
    fstate.fd = opened;
    return t.k_ra8_ok;
}

fn streamRead(
    ctx: ?*anyopaque,
    file_state: ?*anyopaque,
    dst: ?[*]u8,
    cap: u32,
    out_read: ?*u32,
) callconv(.c) t.Ra8Err {
    _ = ctx;
    const raw_fstate = file_state orelse return t.k_ra8_err_null_ptr;
    const read_ptr = out_read orelse return t.k_ra8_err_null_ptr;
    if (cap == 0) {
        read_ptr.* = 0;
        return t.k_ra8_ok;
    }
    const dst_ptr = dst orelse return t.k_ra8_err_null_ptr;
    const fstate: *t.PosixFileState = @ptrCast(@alignCast(raw_fstate));
    const fd = fstate.fd;
    while (true) {
        const got = std.posix.system.read(fd, dst_ptr, @as(usize, cap));
        const saved = if (got < 0) std.posix.system._errno().* else 0;
        if (saved == @backingInt(std.posix.E.INTR)) continue;
        if (got < 0) return common.mapErrno(saved);
        if (@as(u64, @intCast(got)) > cap) return t.k_ra8_err_protocol_error;
        read_ptr.* = @intCast(got);
        return t.k_ra8_ok;
    }
}

pub fn streamWrite(
    ctx: ?*anyopaque,
    file_state: ?*anyopaque,
    src: ?[*]const u8,
    len: u32,
    out_written: ?*u32,
) callconv(.c) t.Ra8Err {
    _ = ctx;
    const raw_fstate = file_state orelse return t.k_ra8_err_null_ptr;
    const wptr = out_written orelse return t.k_ra8_err_null_ptr;
    if (len == 0) return t.k_ra8_ok;
    const sptr = src orelse return t.k_ra8_err_null_ptr;
    if (wptr.* > len) return t.k_ra8_err_invalid_arg;
    const fstate: *t.PosixFileState = @ptrCast(@alignCast(raw_fstate));
    const fd = fstate.fd;
    while (wptr.* < len) {
        const remaining: u32 = len - wptr.*;
        const wrote = std.posix.system.write(fd, sptr + wptr.*, @as(usize, remaining));
        const saved = if (wrote < 0) std.posix.system._errno().* else 0;
        if (wrote < 0) {
            if (saved == @backingInt(std.posix.E.INTR)) continue;
            return common.mapErrno(saved);
        }
        if (wrote == 0) return t.k_ra8_fail;
        if (@as(u64, @intCast(wrote)) > remaining) return t.k_ra8_err_protocol_error;
        wptr.* += @intCast(wrote);
    }
    return t.k_ra8_ok;
}

pub fn streamSeek(ctx: ?*anyopaque, file_state: ?*anyopaque, offset: u64) callconv(.c) t.Ra8Err {
    _ = ctx;
    if (offset > std.math.maxInt(i64)) return t.k_ra8_err_invalid_size;
    const raw_fstate = file_state orelse return t.k_ra8_err_null_ptr;
    const fstate: *t.PosixFileState = @ptrCast(@alignCast(raw_fstate));
    if (std.posix.system.lseek(fstate.fd, @intCast(offset), std.posix.SEEK.SET) < 0) {
        return common.mapErrno(std.posix.system._errno().*);
    }
    return t.k_ra8_ok;
}

fn streamTell(ctx: ?*anyopaque, file_state: ?*anyopaque, out_offset: ?*u64) callconv(.c) t.Ra8Err {
    _ = ctx;
    const raw_fstate = file_state orelse return t.k_ra8_err_null_ptr;
    const off_ptr = out_offset orelse return t.k_ra8_err_null_ptr;
    const fstate: *t.PosixFileState = @ptrCast(@alignCast(raw_fstate));
    const off = std.posix.system.lseek(fstate.fd, 0, std.posix.SEEK.CUR);
    if (off < 0) return common.mapErrno(std.posix.system._errno().*);
    off_ptr.* = @intCast(off);
    return t.k_ra8_ok;
}

pub fn streamSize(ctx: ?*anyopaque, file_state: ?*anyopaque, out_size: ?*u64) callconv(.c) t.Ra8Err {
    _ = ctx;
    const raw_fstate = file_state orelse return t.k_ra8_err_null_ptr;
    const size_ptr = out_size orelse return t.k_ra8_err_null_ptr;
    const fstate: *t.PosixFileState = @ptrCast(@alignCast(raw_fstate));
    var meta: sys.StatMeta = .{};
    const err_no = sys.statFd(fstate.fd, &meta);
    if (err_no != 0) return common.mapErrno(err_no);
    size_ptr.* = meta.size;
    return t.k_ra8_ok;
}

pub fn streamSync(ctx: ?*anyopaque, file_state: ?*anyopaque) callconv(.c) t.Ra8Err {
    _ = ctx;
    const raw_fstate = file_state orelse return t.k_ra8_err_null_ptr;
    const fstate: *t.PosixFileState = @ptrCast(@alignCast(raw_fstate));
    if (std.posix.system.fsync(fstate.fd) != 0) return common.mapErrno(std.posix.system._errno().*);
    return t.k_ra8_ok;
}

pub fn streamClose(ctx: ?*anyopaque, file_state: ?*anyopaque) callconv(.c) t.Ra8Err {
    _ = ctx;
    const raw_fstate = file_state orelse return t.k_ra8_err_null_ptr;
    const fstate: *t.PosixFileState = @ptrCast(@alignCast(raw_fstate));
    return common.closeFd(&fstate.fd);
}

fn openShim(ctx: ?*anyopaque, path: [*:0]const u8, mode: t.FsOpenMode, file_state: ?*anyopaque, state_bytes: u32) callconv(.c) t.Ra8Err {
    return streamOpen(ctx, path, mode, file_state, state_bytes);
}

fn readShim(ctx: ?*anyopaque, file_state: ?*anyopaque, dst: [*]u8, cap: u32, out_read: *u32) callconv(.c) t.Ra8Err {
    return streamRead(ctx, file_state, dst, cap, out_read);
}

fn writeShim(ctx: ?*anyopaque, file_state: ?*anyopaque, src: [*]const u8, len: u32, out_written: *u32) callconv(.c) t.Ra8Err {
    return streamWrite(ctx, file_state, src, len, out_written);
}

fn tellShim(ctx: ?*anyopaque, file_state: ?*anyopaque, out_offset: *u64) callconv(.c) t.Ra8Err {
    return streamTell(ctx, file_state, out_offset);
}

fn sizeShim(ctx: ?*anyopaque, file_state: ?*anyopaque, out_size: *u64) callconv(.c) t.Ra8Err {
    return streamSize(ctx, file_state, out_size);
}

const k_stream_iface: t.FsStreamIface = .{
    .open = openShim,
    .read = readShim,
    .write = writeShim,
    .seek = streamSeek,
    .tell = tellShim,
    .size = sizeShim,
    .sync = streamSync,
    .close = streamClose,
};

pub fn iface() *const t.FsStreamIface {
    return &k_stream_iface;
}

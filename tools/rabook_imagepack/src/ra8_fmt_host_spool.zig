//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Owned anonymous raw-fd spools for bounded verifier composition.
//! Creates exclusive sibling scratch files, unlinks them immediately,
//! and exposes append, seal, and positioned-read callbacks over owned raw fds.

const builtin = @import("builtin");
const std = @import("std");
const abi = @import("fmt_stream");
const err = abi.err;
const internal = @import("internal_types");

const k_spool_attempts: u32 = 16;
const k_spool_mode: std.c.mode_t = 0o600;
const k_eintr: c_int = @backingInt(std.c.E.INTR);
const k_eexist: c_int = @backingInt(std.c.E.EXIST);

fn errnoVal() c_int {
    return std.c._errno().*;
}

fn statSize(fd: c_int, out_size: *u64) bool {
    if (comptime builtin.os.tag == .linux) {
        var stx: std.os.linux.Statx = std.mem.zeroes(std.os.linux.Statx);
        if (std.c.statx(fd, "", std.os.linux.AT.EMPTY_PATH, .{ .SIZE = true }, &stx) != 0) return false;
        out_size.* = stx.size;
        return true;
    } else if (comptime builtin.os.tag.isDarwin()) {
        var status: std.c.Stat = std.mem.zeroes(std.c.Stat);
        if (std.c.fstat(fd, &status) != 0 or status.size < 0) return false;
        out_size.* = @intCast(status.size);
        return true;
    } else {
        return false;
    }
}

fn resolveParent(
    path: ?[*:0]const u8,
    parent: *[internal.k_ra8_fmt_host_path_cap]u8,
) err.ra8_err_t {
    const path_z = path orelse return err.k_ra8_err_invalid_size;
    const path_slice = std.mem.span(path_z);
    if (path_slice.len == 0 or path_slice.len >= internal.k_ra8_fmt_host_path_cap) {
        return err.k_ra8_err_invalid_size;
    }
    const parent_slice = if (std.mem.lastIndexOfScalar(u8, path_slice, '/')) |idx|
        (if (idx == 0) path_slice[0..1] else path_slice[0..idx])
    else
        ".";
    @memcpy(parent[0..parent_slice.len], parent_slice);
    parent[parent_slice.len] = 0;
    return err.k_ra8_ok;
}

fn buildSpoolName(attempt: u32, name: *[internal.k_ra8_fmt_host_name_cap]u8) err.ra8_err_t {
    const pid: u64 = @intCast(std.c.getpid());
    const built = std.fmt.bufPrint(name[0 .. name.len - 1], ".ra8spool.{d}.{d}", .{
        pid,
        attempt,
    }) catch return err.k_ra8_err_invalid_size;
    name[built.len] = 0;
    return err.k_ra8_ok;
}

fn internalAppend(
    ctx: ?*anyopaque,
    bytes: ?[*]const u8,
    len: usize,
) callconv(.c) err.ra8_err_t {
    const state: *internal.fw_fmt_host_spool_t = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_invalid_state));
    if (state.fd < 0 or state.sealed or (bytes == null and len != 0) or
        @as(u64, len) > (std.math.maxInt(u64) - state.position))
    {
        return err.k_ra8_err_invalid_state;
    }
    if (len == 0) return err.k_ra8_ok;
    const src = bytes orelse return err.k_ra8_err_invalid_state;
    var done: usize = 0;
    while (done < len) {
        const pos = std.math.add(u64, state.position, @as(u64, done)) catch return err.k_ra8_err_invalid_size;
        if (pos > @as(u64, std.math.maxInt(std.c.off_t))) return err.k_ra8_err_invalid_size;
        const off_i64: std.c.off_t = @intCast(pos);
        const rc = std.c.pwrite(state.fd, @ptrCast(src + done), len - done, off_i64);
        if (rc > 0) {
            done += @intCast(rc);
        } else if (rc < 0 and errnoVal() == k_eintr) {
            continue;
        } else {
            return err.k_ra8_fail;
        }
    }
    state.position += len;
    return err.k_ra8_ok;
}

fn internalSeal(ctx: ?*anyopaque, expected_size: u64) callconv(.c) err.ra8_err_t {
    const state: *internal.fw_fmt_host_spool_t = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_invalid_state));
    if (state.fd < 0 or state.sealed) return err.k_ra8_err_invalid_state;
    var actual_size: u64 = 0;
    if (state.position != expected_size or !statSize(state.fd, &actual_size) or actual_size != expected_size) {
        return err.k_ra8_err_validation_failed;
    }
    if (std.c.fsync(state.fd) != 0) return err.k_ra8_fail;
    state.sealed = true;
    return err.k_ra8_ok;
}

fn internalRead(
    ctx: ?*anyopaque,
    offset: u64,
    bytes: ?[*]u8,
    len: usize,
    got: ?*usize,
) callconv(.c) err.ra8_err_t {
    const state: *internal.fw_fmt_host_spool_t = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_invalid_state));
    const got_ptr = got orelse return err.k_ra8_err_invalid_state;
    if (state.fd < 0 or !state.sealed or (bytes == null and len != 0)) return err.k_ra8_err_invalid_state;
    got_ptr.* = 0;
    if (offset >= state.position or len == 0) return err.k_ra8_ok;
    const remain = state.position - offset;
    const target_len: usize = if (@as(u64, len) > remain) @intCast(remain) else len;
    const dst = bytes orelse return err.k_ra8_err_invalid_state;
    while (got_ptr.* < target_len) {
        const pos = std.math.add(u64, offset, @as(u64, got_ptr.*)) catch return err.k_ra8_err_invalid_size;
        if (pos > @as(u64, std.math.maxInt(std.c.off_t))) return err.k_ra8_err_invalid_size;
        const off_i64: std.c.off_t = @intCast(pos);
        const rc = std.c.pread(state.fd, @ptrCast(dst + got_ptr.*), target_len - got_ptr.*, off_i64);
        if (rc > 0) {
            got_ptr.* += @intCast(rc);
        } else if (rc == 0) {
            break;
        } else if (errnoVal() != k_eintr) {
            return err.k_ra8_fail;
        }
    }
    return err.k_ra8_ok;
}

fn createUnlinkedScratch(parent_fd: c_int, state: *internal.fw_fmt_host_spool_t) err.ra8_err_t {
    var name: [internal.k_ra8_fmt_host_name_cap]u8 = undefined;
    var attempt: u32 = 0;
    const flags: std.c.O = .{ .ACCMODE = .RDWR, .CREAT = true, .EXCL = true, .CLOEXEC = true, .NOFOLLOW = true };
    while (attempt < k_spool_attempts) : (attempt += 1) {
        const rc = buildSpoolName(attempt, &name);
        if (rc != err.k_ra8_ok) return rc;
        const name_z: [*:0]const u8 = @ptrCast(&name);
        state.fd = std.c.openat(parent_fd, name_z, flags, k_spool_mode);
        if (state.fd >= 0) {
            if (std.c.unlinkat(parent_fd, name_z, 0) == 0) return err.k_ra8_ok;
            _ = std.c.close(state.fd);
            state.fd = -1;
            _ = std.c.unlinkat(parent_fd, name_z, 0);
            return err.k_ra8_fail;
        }
        if (errnoVal() != k_eexist) return err.k_ra8_fail;
    }
    return err.k_ra8_err_exists;
}

/// Create an anonymous scratch file beside an anchored input path.
pub fn priv_fmt_host_spool_open(
    anchor_path: ?[*:0]const u8,
    state: ?*internal.fw_fmt_host_spool_t,
    out: ?*abi.fw_fmt_spool_t,
) err.ra8_err_t {
    const anchor_z = anchor_path orelse return err.k_ra8_err_null_ptr;
    const st = state orelse return err.k_ra8_err_null_ptr;
    const out_ptr = out orelse return err.k_ra8_err_null_ptr;
    st.* = std.mem.zeroes(internal.fw_fmt_host_spool_t);
    st.fd = -1;
    out_ptr.* = std.mem.zeroes(abi.fw_fmt_spool_t);

    var parent: [internal.k_ra8_fmt_host_path_cap]u8 = undefined;
    var rc = resolveParent(anchor_z, &parent);
    if (rc != err.k_ra8_ok) return rc;
    const dir_flags: std.c.O = .{ .ACCMODE = .RDONLY, .DIRECTORY = true, .CLOEXEC = true, .NOFOLLOW = true };
    const parent_fd = std.c.open(@ptrCast(&parent), dir_flags);
    if (parent_fd < 0) return err.k_ra8_fail;
    rc = createUnlinkedScratch(parent_fd, st);
    _ = std.c.close(parent_fd);
    if (rc == err.k_ra8_ok) {
        out_ptr.* = .{ .read_at = internalRead, .append = internalAppend, .seal = internalSeal, .ctx = st };
    }
    return rc;
}

/// Close an anonymous scratch artifact.
pub fn priv_fmt_host_spool_close(state: ?*internal.fw_fmt_host_spool_t) void {
    const st = state orelse return;
    if (st.fd >= 0) {
        _ = std.c.close(st.fd);
        st.fd = -1;
    }
}

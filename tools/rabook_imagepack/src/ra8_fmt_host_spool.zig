//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Owned anonymous raw-fd spools for bounded verifier composition.
//! Creates exclusive sibling scratch files, unlinks them immediately,
//! and exposes append, seal, and positioned-read callbacks over owned raw fds.

const std = @import("std");
const c = @import("c");
const internal = @import("internal_types");

const k_spool_attempts: u32 = 16;
const k_spool_mode: c.mode_t = 0o600;

fn errnoVal() c_int {
    return std.c._errno().*;
}

fn resolveParent(
    path: ?[*:0]const u8,
    parent: *[internal.k_ra8_fmt_host_path_cap]u8,
) c.ra8_err_t {
    const path_z = path orelse return c.k_ra8_err_invalid_size;
    const path_slice = std.mem.span(path_z);
    if (path_slice.len == 0 or path_slice.len >= internal.k_ra8_fmt_host_path_cap) {
        return c.k_ra8_err_invalid_size;
    }
    const parent_slice = if (std.mem.lastIndexOfScalar(u8, path_slice, '/')) |idx|
        (if (idx == 0) path_slice[0..1] else path_slice[0..idx])
    else
        ".";
    @memcpy(parent[0..parent_slice.len], parent_slice);
    parent[parent_slice.len] = 0;
    return c.k_ra8_ok;
}

fn buildSpoolName(attempt: u32, name: *[internal.k_ra8_fmt_host_name_cap]u8) c.ra8_err_t {
    const pid: u64 = @intCast(c.getpid());
    const built = std.fmt.bufPrint(name[0 .. name.len - 1], ".ra8spool.{d}.{d}", .{
        pid,
        attempt,
    }) catch return c.k_ra8_err_invalid_size;
    name[built.len] = 0;
    return c.k_ra8_ok;
}

fn internalAppend(
    ctx: ?*anyopaque,
    bytes: ?[*]const u8,
    len: usize,
) callconv(.c) c.ra8_err_t {
    const state: *internal.ra8_fmt_host_spool_t = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_invalid_state));
    if (state.fd < 0 or state.sealed or (bytes == null and len != 0) or
        @as(u64, len) > (std.math.maxInt(u64) - state.position))
    {
        return c.k_ra8_err_invalid_state;
    }
    if (len == 0) {
        return c.k_ra8_ok;
    }
    const src = bytes.?;
    var done: usize = 0;
    while (done < len) {
        const off_i64: c.off_t = @intCast(state.position + done);
        const rc = c.pwrite(state.fd, @ptrCast(src + done), len - done, off_i64);
        if (rc > 0) {
            done += @intCast(rc);
        } else if (rc < 0 and errnoVal() == c.EINTR) {
            continue;
        } else {
            return c.k_ra8_fail;
        }
    }
    state.position += len;
    return c.k_ra8_ok;
}

fn internalSeal(ctx: ?*anyopaque, expected_size: u64) callconv(.c) c.ra8_err_t {
    const state: *internal.ra8_fmt_host_spool_t = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_invalid_state));
    if (state.fd < 0 or state.sealed) {
        return c.k_ra8_err_invalid_state;
    }
    var status: c.struct_stat = std.mem.zeroes(c.struct_stat);
    if (state.position != expected_size or c.fstat(state.fd, &status) != 0 or
        status.st_size < 0 or @as(u64, @intCast(status.st_size)) != expected_size)
    {
        return c.k_ra8_err_validation_failed;
    }
    if (c.fsync(state.fd) != 0) {
        return c.k_ra8_fail;
    }
    state.sealed = true;
    return c.k_ra8_ok;
}

fn internalRead(
    ctx: ?*anyopaque,
    offset: u64,
    bytes: ?[*]u8,
    len: usize,
    got: ?*usize,
) callconv(.c) c.ra8_err_t {
    const state: *internal.ra8_fmt_host_spool_t = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_invalid_state));
    const got_ptr = got orelse return c.k_ra8_err_invalid_state;
    if (state.fd < 0 or !state.sealed or (bytes == null and len != 0)) {
        return c.k_ra8_err_invalid_state;
    }
    got_ptr.* = 0;
    if (offset >= state.position or len == 0) {
        return c.k_ra8_ok;
    }
    const remain = state.position - offset;
    const target_len: usize = if (@as(u64, len) > remain) @intCast(remain) else len;
    const dst = bytes.?;
    while (got_ptr.* < target_len) {
        const off_i64: c.off_t = @intCast(offset + got_ptr.*);
        const rc = c.pread(state.fd, @ptrCast(dst + got_ptr.*), target_len - got_ptr.*, off_i64);
        if (rc > 0) {
            got_ptr.* += @intCast(rc);
        } else if (rc == 0) {
            break;
        } else if (errnoVal() != c.EINTR) {
            return c.k_ra8_fail;
        }
    }
    return c.k_ra8_ok;
}

fn createUnlinkedScratch(parent_fd: c_int, state: *internal.ra8_fmt_host_spool_t) c.ra8_err_t {
    var name: [internal.k_ra8_fmt_host_name_cap]u8 = undefined;
    var attempt: u32 = 0;
    while (attempt < k_spool_attempts) : (attempt += 1) {
        const rc = buildSpoolName(attempt, &name);
        if (rc != c.k_ra8_ok) {
            return rc;
        }
        const name_z: [*:0]const u8 = @ptrCast(&name);
        state.fd = c.openat(
            parent_fd,
            name_z,
            c.O_RDWR | c.O_CREAT | c.O_EXCL | c.O_CLOEXEC | c.O_NOFOLLOW,
            k_spool_mode,
        );
        if (state.fd >= 0) {
            if (c.unlinkat(parent_fd, name_z, 0) == 0) {
                return c.k_ra8_ok;
            }
            _ = c.close(state.fd);
            state.fd = -1;
            _ = c.unlinkat(parent_fd, name_z, 0);
            return c.k_ra8_fail;
        }
        if (errnoVal() != c.EEXIST) {
            return c.k_ra8_fail;
        }
    }
    return c.k_ra8_err_exists;
}

/// Create an anonymous scratch file beside an anchored input path.
pub export fn priv_fmt_host_spool_open(
    anchor_path: ?[*:0]const u8,
    state: ?*internal.ra8_fmt_host_spool_t,
    out: ?*c.ra8_fmt_spool_t,
) callconv(.c) c.ra8_err_t {
    const anchor_z = anchor_path orelse return c.k_ra8_err_null_ptr;
    const st = state orelse return c.k_ra8_err_null_ptr;
    const out_ptr = out orelse return c.k_ra8_err_null_ptr;
    st.* = std.mem.zeroes(internal.ra8_fmt_host_spool_t);
    st.fd = -1;
    out_ptr.* = std.mem.zeroes(c.ra8_fmt_spool_t);

    var parent: [internal.k_ra8_fmt_host_path_cap]u8 = undefined;
    var rc = resolveParent(anchor_z, &parent);
    if (rc != c.k_ra8_ok) {
        return rc;
    }
    const parent_z: [*:0]const u8 = @ptrCast(&parent);
    const parent_fd = c.open(parent_z, c.O_RDONLY | c.O_DIRECTORY | c.O_CLOEXEC | c.O_NOFOLLOW);
    if (parent_fd < 0) {
        return c.k_ra8_fail;
    }
    rc = createUnlinkedScratch(parent_fd, st);
    _ = c.close(parent_fd);
    if (rc == c.k_ra8_ok) {
        out_ptr.* = .{
            .read_at = internalRead,
            .append = internalAppend,
            .seal = internalSeal,
            .ctx = st,
        };
    }
    return rc;
}

/// Close an anonymous scratch artifact.
pub export fn priv_fmt_host_spool_close(state: ?*internal.ra8_fmt_host_spool_t) callconv(.c) void {
    const st = state orelse return;
    if (st.fd >= 0) {
        _ = c.close(st.fd);
        st.fd = -1;
    }
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fail-closed raw-fd host composition for portable format engines.
//! Adapts bounded positioned reads, exact writes, and same-directory
//! durable transactions at the host edge without exposing hosted streams.

const builtin = @import("builtin");
const std = @import("std");
const c = @import("c");
const internal = @import("internal_types");

const k_host_create_attempts: u32 = 16;
const k_host_mode_private: c.mode_t = 0o600;
const is_darwin = builtin.os.tag.isDarwin();

fn errnoVal() c_int {
    return std.c._errno().*;
}

fn isRegularMode(mode: c.mode_t) bool {
    return (mode & c.S_IFMT) == c.S_IFREG;
}

fn internalPread(
    ctx: ?*anyopaque,
    offset: u64,
    bytes: ?[*]u8,
    len: usize,
    got: ?*usize,
) callconv(.c) c.ra8_err_t {
    const source: *internal.ra8_fmt_host_source_t = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    const got_ptr = got orelse return c.k_ra8_err_null_ptr;
    if (bytes == null and len != 0) {
        return c.k_ra8_err_null_ptr;
    }
    got_ptr.* = 0;
    if (offset >= source.source.size or len == 0) {
        return c.k_ra8_ok;
    }
    const remain = source.source.size - offset;
    const target_len: usize = if (@as(u64, len) > remain) @intCast(remain) else len;
    const dst = bytes.?;
    while (got_ptr.* < target_len) {
        const off_i64: c.off_t = @intCast(offset + got_ptr.*);
        const rc = c.pread(source.fd, @ptrCast(dst + got_ptr.*), target_len - got_ptr.*, off_i64);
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

fn internalFdWrite(
    ctx: ?*anyopaque,
    bytes: ?[*]const u8,
    len: usize,
) callconv(.c) c.ra8_err_t {
    const sink: *internal.ra8_fmt_host_fd_sink_t = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    if (bytes == null and len != 0) {
        return c.k_ra8_err_null_ptr;
    }
    if (len == 0) {
        return c.k_ra8_ok;
    }
    const src = bytes.?;
    var done: usize = 0;
    while (done < len) {
        const rc = c.write(sink.fd, @ptrCast(src + done), len - done);
        if (rc > 0) {
            done += @intCast(rc);
        } else if (rc < 0 and errnoVal() == c.EINTR) {
            continue;
        } else {
            return c.k_ra8_fail;
        }
    }
    return c.k_ra8_ok;
}

fn copyBoundedZ(out: []u8, text: []const u8) c.ra8_err_t {
    if (text.len + 1 > out.len) {
        return c.k_ra8_err_invalid_size;
    }
    @memcpy(out[0..text.len], text);
    out[text.len] = 0;
    return c.k_ra8_ok;
}

fn splitPath(
    path: ?[*:0]const u8,
    parent: *[internal.k_ra8_fmt_host_path_cap]u8,
    leaf: *[internal.k_ra8_fmt_host_name_cap]u8,
) c.ra8_err_t {
    const path_z = path orelse return c.k_ra8_err_invalid_size;
    const path_slice = std.mem.span(path_z);
    if (path_slice.len == 0 or path_slice.len >= internal.k_ra8_fmt_host_path_cap) {
        return c.k_ra8_err_invalid_size;
    }
    const slash_idx = std.mem.lastIndexOfScalar(u8, path_slice, '/');
    const name = if (slash_idx) |idx| path_slice[idx + 1 ..] else path_slice;
    if (name.len == 0 or std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..")) {
        return c.k_ra8_err_invalid_arg;
    }
    const leaf_rc = copyBoundedZ(leaf, name);
    if (leaf_rc != c.k_ra8_ok) {
        return leaf_rc;
    }
    if (slash_idx) |idx| {
        const parent_slice = if (idx == 0) path_slice[0..1] else path_slice[0..idx];
        return copyBoundedZ(parent, parent_slice);
    }
    return copyBoundedZ(parent, ".");
}

fn buildStageName(state: *internal.ra8_fmt_host_transaction_t, attempt: u32) c.ra8_err_t {
    const leaf_slice = std.mem.sliceTo(&state.final_name, 0);
    const pid: u64 = @intCast(c.getpid());
    const built = std.fmt.bufPrint(state.stage_name[0 .. state.stage_name.len - 1], ".{s}.ra8tmp.{d}.{d}", .{
        leaf_slice,
        pid,
        attempt,
    }) catch return c.k_ra8_err_invalid_size;
    state.stage_name[built.len] = 0;
    return c.k_ra8_ok;
}

fn validateDestination(parent_fd: c_int, leaf: [*:0]const u8) c.ra8_err_t {
    var status: c.struct_stat = std.mem.zeroes(c.struct_stat);
    if (c.fstatat(parent_fd, leaf, &status, c.AT_SYMLINK_NOFOLLOW) == 0) {
        return if (isRegularMode(status.st_mode)) c.k_ra8_ok else c.k_ra8_err_access_denied;
    }
    return if (errnoVal() == c.ENOENT) c.k_ra8_ok else c.k_ra8_fail;
}

fn internalTransactionAppend(
    ctx: ?*anyopaque,
    bytes: ?[*]const u8,
    len: usize,
) callconv(.c) c.ra8_err_t {
    const state: *internal.ra8_fmt_host_transaction_t = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_invalid_state));
    if (!state.active or (bytes == null and len != 0)) {
        return c.k_ra8_err_invalid_state;
    }
    var sink: internal.ra8_fmt_host_fd_sink_t = .{ .fd = state.stage_fd };
    const rc = internalFdWrite(&sink, bytes, len);
    if (rc == c.k_ra8_ok) {
        state.position += len;
    }
    return rc;
}

fn internalTransactionAbort(ctx: ?*anyopaque) callconv(.c) void {
    const state: *internal.ra8_fmt_host_transaction_t = @ptrCast(@alignCast(ctx orelse return));
    if (state.stage_fd >= 0) {
        _ = c.close(state.stage_fd);
        state.stage_fd = -1;
    }
    if (state.stage_exists and state.parent_fd >= 0) {
        _ = c.unlinkat(state.parent_fd, @ptrCast(&state.stage_name), 0);
    }
    if (state.parent_fd >= 0) {
        _ = c.close(state.parent_fd);
        state.parent_fd = -1;
    }
    state.stage_exists = false;
    state.active = false;
}

fn internalTransactionCommit(ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    const state: *internal.ra8_fmt_host_transaction_t = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_invalid_state));
    if (!state.active or state.stage_fd < 0) {
        return c.k_ra8_err_invalid_state;
    }
    const stage_sync_rc = c.fsync(state.stage_fd);
    const stage_close_rc = c.close(state.stage_fd);
    state.stage_fd = -1;
    if (stage_sync_rc != 0 or stage_close_rc != 0) {
        internalTransactionAbort(state);
        return c.k_ra8_fail;
    }
    const stage_ptr: [*:0]const u8 = @ptrCast(&state.stage_name);
    const final_ptr: [*:0]const u8 = @ptrCast(&state.final_name);
    if (std.c.renameat(state.parent_fd, stage_ptr, state.parent_fd, final_ptr) != 0) {
        internalTransactionAbort(state);
        return c.k_ra8_fail;
    }
    state.stage_exists = false;
    const sync_rc = c.fsync(state.parent_fd);
    _ = c.close(state.parent_fd);
    state.parent_fd = -1;
    state.active = false;
    return if (sync_rc == 0) c.k_ra8_ok else c.k_ra8_fail;
}

fn captureSnapshot(status: *const c.struct_stat, out: *internal.ra8_fmt_host_snapshot_t) void {
    const modified = if (is_darwin) status.st_mtimespec else status.st_mtim;
    const changed = if (is_darwin) status.st_ctimespec else status.st_ctim;
    out.* = .{
        .device = @intCast(status.st_dev),
        .inode = @intCast(status.st_ino),
        .size = @intCast(status.st_size),
        .mtime_sec = @intCast(modified.tv_sec),
        .mtime_nsec = @intCast(modified.tv_nsec),
        .ctime_sec = @intCast(changed.tv_sec),
        .ctime_nsec = @intCast(changed.tv_nsec),
    };
}

fn snapshotsSame(
    first: *const internal.ra8_fmt_host_snapshot_t,
    second: *const internal.ra8_fmt_host_snapshot_t,
) bool {
    return first.device == second.device and
        first.inode == second.inode and
        first.size == second.size and
        first.mtime_sec == second.mtime_sec and
        first.mtime_nsec == second.mtime_nsec and
        first.ctime_sec == second.ctime_sec and
        first.ctime_nsec == second.ctime_nsec;
}

fn internalSourceValidate(ctx: ?*anyopaque, expected_size: u64) callconv(.c) c.ra8_err_t {
    const source: ?*const internal.ra8_fmt_host_source_t = @ptrCast(@alignCast(ctx));
    const src = source orelse return c.k_ra8_err_validation_failed;
    if (src.source.size != expected_size) {
        return c.k_ra8_err_validation_failed;
    }
    return priv_fmt_host_source_unchanged(src);
}

const s_transaction_ops: c.ra8_fmt_transaction_ops_t = .{
    .append = internalTransactionAppend,
    .commit = internalTransactionCommit,
    .abort = internalTransactionAbort,
};

/// Open a bounded, regular, non-symlink input object.
pub export fn priv_fmt_host_source_open(
    path: ?[*:0]const u8,
    max_size: u64,
    out: ?*internal.ra8_fmt_host_source_t,
) callconv(.c) c.ra8_err_t {
    const path_z = path orelse return c.k_ra8_err_null_ptr;
    const out_ptr = out orelse return c.k_ra8_err_null_ptr;
    out_ptr.* = std.mem.zeroes(internal.ra8_fmt_host_source_t);
    out_ptr.fd = -1;

    const fd = c.open(path_z, c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    if (fd < 0) {
        return if (errnoVal() == c.ELOOP) c.k_ra8_err_access_denied else c.k_ra8_fail;
    }
    var status: c.struct_stat = std.mem.zeroes(c.struct_stat);
    if (c.fstat(fd, &status) != 0 or !isRegularMode(status.st_mode) or status.st_size <= 0 or
        @as(u64, @intCast(status.st_size)) > max_size)
    {
        _ = c.close(fd);
        return c.k_ra8_err_invalid_size;
    }
    out_ptr.fd = fd;
    out_ptr.source.read_at = internalPread;
    out_ptr.source.validate = internalSourceValidate;
    out_ptr.source.ctx = out_ptr;
    out_ptr.source.size = @intCast(status.st_size);
    captureSnapshot(&status, &out_ptr.snapshot);
    return c.k_ra8_ok;
}

/// Confirm two opens captured the same unchanged regular-file object.
pub export fn priv_fmt_host_sources_same(
    first: ?*const internal.ra8_fmt_host_source_t,
    second: ?*const internal.ra8_fmt_host_source_t,
) callconv(.c) bool {
    const a = first orelse return false;
    const b = second orelse return false;
    if (a == b or a.fd < 0 or b.fd < 0 or a.fd == b.fd) {
        return false;
    }
    return snapshotsSame(&a.snapshot, &b.snapshot);
}

/// Revalidate one open descriptor against its captured snapshot.
pub export fn priv_fmt_host_source_unchanged(
    source: ?*const internal.ra8_fmt_host_source_t,
) callconv(.c) c.ra8_err_t {
    const src = source orelse return c.k_ra8_err_invalid_state;
    if (src.fd < 0) {
        return c.k_ra8_err_invalid_state;
    }
    var status: c.struct_stat = std.mem.zeroes(c.struct_stat);
    if (c.fstat(src.fd, &status) != 0) {
        return c.k_ra8_fail;
    }
    if (!isRegularMode(status.st_mode)) {
        return c.k_ra8_err_validation_failed;
    }
    var current: internal.ra8_fmt_host_snapshot_t = std.mem.zeroes(internal.ra8_fmt_host_snapshot_t);
    captureSnapshot(&status, &current);
    return if (snapshotsSame(&src.snapshot, &current)) c.k_ra8_ok else c.k_ra8_err_validation_failed;
}

/// Close an open host source; safe after failed open.
pub export fn priv_fmt_host_source_close(source: ?*internal.ra8_fmt_host_source_t) callconv(.c) void {
    const src = source orelse return;
    if (src.fd >= 0) {
        _ = c.close(src.fd);
        src.fd = -1;
    }
}

/// Obtain the exact-write portable sink for a raw descriptor.
pub export fn priv_fmt_host_fd_sink(state: ?*internal.ra8_fmt_host_fd_sink_t) callconv(.c) c.ra8_fmt_sink_t {
    return .{ .write = internalFdWrite, .ctx = state };
}

/// Adapt a logging byte to an injected raw-fd sink.
pub export fn priv_fmt_host_log_byte(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    var b = byte;
    _ = internalFdWrite(ctx, @ptrCast(&b), 1);
}

/// Begin a sibling-temp durable replacement transaction.
pub export fn priv_fmt_host_transaction_begin(
    path: ?[*:0]const u8,
    state: ?*internal.ra8_fmt_host_transaction_t,
    out: ?*c.ra8_fmt_transaction_t,
) callconv(.c) c.ra8_err_t {
    const path_z = path orelse return c.k_ra8_err_null_ptr;
    const st = state orelse return c.k_ra8_err_null_ptr;
    const out_ptr = out orelse return c.k_ra8_err_null_ptr;
    st.* = std.mem.zeroes(internal.ra8_fmt_host_transaction_t);
    st.parent_fd = -1;
    st.stage_fd = -1;
    out_ptr.* = std.mem.zeroes(c.ra8_fmt_transaction_t);

    var parent: [internal.k_ra8_fmt_host_path_cap]u8 = undefined;
    var rc = splitPath(path_z, &parent, &st.final_name);
    if (rc != c.k_ra8_ok) {
        return rc;
    }
    const parent_z: [*:0]const u8 = @ptrCast(&parent);
    st.parent_fd = c.open(parent_z, c.O_RDONLY | c.O_DIRECTORY | c.O_CLOEXEC | c.O_NOFOLLOW);
    if (st.parent_fd < 0) {
        return c.k_ra8_fail;
    }
    rc = validateDestination(st.parent_fd, @ptrCast(&st.final_name));
    var attempt: u32 = 0;
    while (attempt < k_host_create_attempts and rc == c.k_ra8_ok) : (attempt += 1) {
        rc = buildStageName(st, attempt);
        if (rc == c.k_ra8_ok) {
            const stage_z: [*:0]const u8 = @ptrCast(&st.stage_name);
            st.stage_fd = c.openat(
                st.parent_fd,
                stage_z,
                c.O_WRONLY | c.O_CREAT | c.O_EXCL | c.O_CLOEXEC | c.O_NOFOLLOW,
                k_host_mode_private,
            );
            if (st.stage_fd >= 0) {
                st.stage_exists = true;
                st.active = true;
                out_ptr.ops = &s_transaction_ops;
                out_ptr.ctx = st;
                return c.k_ra8_ok;
            }
            rc = if (errnoVal() == c.EEXIST) c.k_ra8_ok else c.k_ra8_fail;
        }
    }
    internalTransactionAbort(st);
    return if (rc == c.k_ra8_ok) c.k_ra8_err_exists else rc;
}

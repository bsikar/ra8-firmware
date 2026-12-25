//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fail-closed raw-fd host composition for portable format engines.
//! Adapts bounded positioned reads, exact writes, and same-directory
//! durable transactions at the host edge without exposing hosted streams.

const builtin = @import("builtin");
const std = @import("std");
const abi = @import("fmt_stream");
const err = abi.err;
const internal = @import("internal_types");

const k_host_create_attempts: u32 = 16;
const k_host_mode_private: std.c.mode_t = 0o600;
const k_eintr: c_int = @backingInt(std.c.E.INTR);
const k_enoent: c_int = @backingInt(std.c.E.NOENT);
const k_eloop: c_int = @backingInt(std.c.E.LOOP);
const k_eexist: c_int = @backingInt(std.c.E.EXIST);

fn errnoVal() c_int {
    return std.c._errno().*;
}

fn isRegularMode(mode: u32) bool {
    return (mode & std.c.S.IFMT) == std.c.S.IFREG;
}

fn statFd(fd: c_int, out_mode: *u32, out_snap: *internal.fw_fmt_host_snapshot_t) bool {
    if (comptime builtin.os.tag == .linux) {
        var stx: std.os.linux.Statx = std.mem.zeroes(std.os.linux.Statx);
        const mask: std.os.linux.STATX = .{ .TYPE = true, .MODE = true, .INO = true, .SIZE = true, .MTIME = true, .CTIME = true };
        if (std.c.statx(fd, "", std.os.linux.AT.EMPTY_PATH, mask, &stx) != 0) return false;
        out_mode.* = stx.mode;
        out_snap.* = .{
            .device = (@as(u64, stx.dev_major) << 32) | @as(u64, stx.dev_minor),
            .inode = stx.ino,
            .size = stx.size,
            .mtime_sec = stx.mtime.sec,
            .mtime_nsec = @intCast(stx.mtime.nsec),
            .ctime_sec = stx.ctime.sec,
            .ctime_nsec = @intCast(stx.ctime.nsec),
        };
        return true;
    } else if (comptime builtin.os.tag.isDarwin()) {
        var status: std.c.Stat = std.mem.zeroes(std.c.Stat);
        if (std.c.fstat(fd, &status) != 0 or status.size < 0) return false;
        const modified = status.mtime();
        const changed = status.ctime();
        out_mode.* = status.mode;
        out_snap.* = .{
            .device = @bitCast(@as(i64, status.dev)),
            .inode = @intCast(status.ino),
            .size = @intCast(status.size),
            .mtime_sec = @intCast(modified.sec),
            .mtime_nsec = @intCast(modified.nsec),
            .ctime_sec = @intCast(changed.sec),
            .ctime_nsec = @intCast(changed.nsec),
        };
        return true;
    } else {
        return false;
    }
}

fn internalPread(
    ctx: ?*anyopaque,
    offset: u64,
    bytes: ?[*]u8,
    len: usize,
    got: ?*usize,
) callconv(.c) err.ra8_err_t {
    const source: *internal.fw_fmt_host_source_t = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_null_ptr));
    const got_ptr = got orelse return err.k_ra8_err_null_ptr;
    if (bytes == null and len != 0) return err.k_ra8_err_null_ptr;
    got_ptr.* = 0;
    if (offset >= source.source.size or len == 0) return err.k_ra8_ok;
    const remain = source.source.size - offset;
    const target_len: usize = if (@as(u64, len) > remain) @intCast(remain) else len;
    const dst = bytes orelse return err.k_ra8_err_null_ptr;
    while (got_ptr.* < target_len) {
        const pos = std.math.add(u64, offset, @as(u64, got_ptr.*)) catch return err.k_ra8_err_invalid_size;
        if (pos > @as(u64, std.math.maxInt(std.c.off_t))) return err.k_ra8_err_invalid_size;
        const off_i64: std.c.off_t = @intCast(pos);
        const rc = std.c.pread(source.fd, @ptrCast(dst + got_ptr.*), target_len - got_ptr.*, off_i64);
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

fn internalFdWrite(
    ctx: ?*anyopaque,
    bytes: ?[*]const u8,
    len: usize,
) callconv(.c) err.ra8_err_t {
    const sink: *internal.fw_fmt_host_fd_sink_t = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_null_ptr));
    if (len == 0) return err.k_ra8_ok;
    const src = bytes orelse return err.k_ra8_err_null_ptr;
    var done: usize = 0;
    while (done < len) {
        const rc = std.c.write(sink.fd, @ptrCast(src + done), len - done);
        if (rc > 0) {
            done += @intCast(rc);
        } else if (rc < 0 and errnoVal() == k_eintr) {
            continue;
        } else {
            return err.k_ra8_fail;
        }
    }
    return err.k_ra8_ok;
}

fn copyBoundedZ(out: []u8, text: []const u8) err.ra8_err_t {
    if (out.len == 0 or text.len >= out.len) return err.k_ra8_err_invalid_size;
    @memcpy(out[0..text.len], text);
    out[text.len] = 0;
    return err.k_ra8_ok;
}

fn splitPath(
    path: ?[*:0]const u8,
    parent: *[internal.k_ra8_fmt_host_path_cap]u8,
    leaf: *[internal.k_ra8_fmt_host_name_cap]u8,
) err.ra8_err_t {
    const path_z = path orelse return err.k_ra8_err_invalid_size;
    const path_slice = std.mem.span(path_z);
    if (path_slice.len == 0 or path_slice.len >= internal.k_ra8_fmt_host_path_cap) {
        return err.k_ra8_err_invalid_size;
    }
    const slash_idx = std.mem.lastIndexOfScalar(u8, path_slice, '/');
    const name = if (slash_idx) |idx| path_slice[idx + 1 ..] else path_slice;
    if (name.len == 0 or std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..")) {
        return err.k_ra8_err_invalid_arg;
    }
    const leaf_rc = copyBoundedZ(leaf, name);
    if (leaf_rc != err.k_ra8_ok) return leaf_rc;
    if (slash_idx) |idx| {
        const parent_slice = if (idx == 0) path_slice[0..1] else path_slice[0..idx];
        return copyBoundedZ(parent, parent_slice);
    }
    return copyBoundedZ(parent, ".");
}

fn buildStageName(state: *internal.fw_fmt_host_transaction_t, attempt: u32) err.ra8_err_t {
    const leaf_slice = std.mem.sliceTo(&state.final_name, 0);
    const pid: u64 = @intCast(std.c.getpid());
    const built = std.fmt.bufPrint(state.stage_name[0 .. state.stage_name.len - 1], ".{s}.ra8tmp.{d}.{d}", .{
        leaf_slice,
        pid,
        attempt,
    }) catch return err.k_ra8_err_invalid_size;
    state.stage_name[built.len] = 0;
    return err.k_ra8_ok;
}

fn validateDestination(parent_fd: c_int, leaf: [*:0]const u8) err.ra8_err_t {
    if (comptime builtin.os.tag == .linux) {
        var stx: std.os.linux.Statx = std.mem.zeroes(std.os.linux.Statx);
        const mask: std.os.linux.STATX = .{ .TYPE = true, .MODE = true };
        if (std.c.statx(parent_fd, leaf, std.c.AT.SYMLINK_NOFOLLOW, mask, &stx) == 0) {
            return if (isRegularMode(stx.mode)) err.k_ra8_ok else err.k_ra8_err_access_denied;
        }
        return if (errnoVal() == k_enoent) err.k_ra8_ok else err.k_ra8_fail;
    } else if (comptime builtin.os.tag.isDarwin()) {
        var status: std.c.Stat = std.mem.zeroes(std.c.Stat);
        if (std.c.fstatat(parent_fd, leaf, &status, std.c.AT.SYMLINK_NOFOLLOW) == 0) {
            return if (isRegularMode(status.mode)) err.k_ra8_ok else err.k_ra8_err_access_denied;
        }
        return if (errnoVal() == k_enoent) err.k_ra8_ok else err.k_ra8_fail;
    } else {
        return err.k_ra8_fail;
    }
}

fn internalTransactionAppend(
    ctx: ?*anyopaque,
    bytes: ?[*]const u8,
    len: usize,
) callconv(.c) err.ra8_err_t {
    const state: *internal.fw_fmt_host_transaction_t = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_invalid_state));
    if (!state.active or (bytes == null and len != 0) or
        @as(u64, len) > (std.math.maxInt(u64) - state.position))
    {
        return err.k_ra8_err_invalid_state;
    }
    var sink: internal.fw_fmt_host_fd_sink_t = .{ .fd = state.stage_fd };
    const rc = internalFdWrite(&sink, bytes, len);
    if (rc == err.k_ra8_ok) state.position += len;
    return rc;
}

fn internalTransactionAbort(ctx: ?*anyopaque) callconv(.c) void {
    const state: *internal.fw_fmt_host_transaction_t = @ptrCast(@alignCast(ctx orelse return));
    if (state.stage_fd >= 0) {
        _ = std.c.close(state.stage_fd);
        state.stage_fd = -1;
    }
    if (state.stage_exists and state.parent_fd >= 0) {
        _ = std.c.unlinkat(state.parent_fd, @ptrCast(&state.stage_name), 0);
    }
    if (state.parent_fd >= 0) {
        _ = std.c.close(state.parent_fd);
        state.parent_fd = -1;
    }
    state.stage_exists = false;
    state.active = false;
}

fn internalTransactionCommit(ctx: ?*anyopaque) callconv(.c) err.ra8_err_t {
    const state: *internal.fw_fmt_host_transaction_t = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_invalid_state));
    if (!state.active or state.stage_fd < 0) return err.k_ra8_err_invalid_state;
    const stage_sync_rc = std.c.fsync(state.stage_fd);
    const stage_close_rc = std.c.close(state.stage_fd);
    state.stage_fd = -1;
    if (stage_sync_rc != 0 or stage_close_rc != 0) {
        internalTransactionAbort(state);
        return err.k_ra8_fail;
    }
    const stage_ptr: [*:0]const u8 = @ptrCast(&state.stage_name);
    const final_ptr: [*:0]const u8 = @ptrCast(&state.final_name);
    if (std.c.renameat(state.parent_fd, stage_ptr, state.parent_fd, final_ptr) != 0) {
        internalTransactionAbort(state);
        return err.k_ra8_fail;
    }
    state.stage_exists = false;
    const sync_rc = std.c.fsync(state.parent_fd);
    _ = std.c.close(state.parent_fd);
    state.parent_fd = -1;
    state.active = false;
    return if (sync_rc == 0) err.k_ra8_ok else err.k_ra8_fail;
}

fn snapshotsSame(
    first: *const internal.fw_fmt_host_snapshot_t,
    second: *const internal.fw_fmt_host_snapshot_t,
) bool {
    return first.device == second.device and
        first.inode == second.inode and
        first.size == second.size and
        first.mtime_sec == second.mtime_sec and
        first.mtime_nsec == second.mtime_nsec and
        first.ctime_sec == second.ctime_sec and
        first.ctime_nsec == second.ctime_nsec;
}

fn internalSourceValidate(ctx: ?*anyopaque, expected_size: u64) callconv(.c) err.ra8_err_t {
    const source: ?*const internal.fw_fmt_host_source_t = @ptrCast(@alignCast(ctx));
    const src = source orelse return err.k_ra8_err_validation_failed;
    if (src.source.size != expected_size) return err.k_ra8_err_validation_failed;
    return priv_fmt_host_source_unchanged(src);
}

const s_transaction_ops: abi.fw_fmt_transaction_ops_t = .{
    .append = internalTransactionAppend,
    .commit = internalTransactionCommit,
    .abort = internalTransactionAbort,
};

/// Open a bounded, regular, non-symlink input object.
pub fn priv_fmt_host_source_open(
    path: ?[*:0]const u8,
    max_size: u64,
    out: ?*internal.fw_fmt_host_source_t,
) err.ra8_err_t {
    const path_z = path orelse return err.k_ra8_err_null_ptr;
    const out_ptr = out orelse return err.k_ra8_err_null_ptr;
    out_ptr.* = std.mem.zeroes(internal.fw_fmt_host_source_t);
    out_ptr.fd = -1;

    const open_flags: std.c.O = .{ .ACCMODE = .RDONLY, .CLOEXEC = true, .NOFOLLOW = true };
    const fd = std.c.open(path_z, open_flags);
    if (fd < 0) return if (errnoVal() == k_eloop) err.k_ra8_err_access_denied else err.k_ra8_fail;
    var mode: u32 = 0;
    var snap: internal.fw_fmt_host_snapshot_t = std.mem.zeroes(internal.fw_fmt_host_snapshot_t);
    if (!statFd(fd, &mode, &snap) or !isRegularMode(mode) or snap.size == 0 or snap.size > max_size) {
        _ = std.c.close(fd);
        return err.k_ra8_err_invalid_size;
    }
    out_ptr.fd = fd;
    out_ptr.source.read_at = internalPread;
    out_ptr.source.validate = internalSourceValidate;
    out_ptr.source.ctx = out_ptr;
    out_ptr.source.size = snap.size;
    out_ptr.snapshot = snap;
    return err.k_ra8_ok;
}

/// Confirm two opens captured the same unchanged regular-file object.
pub fn priv_fmt_host_sources_same(
    first: ?*const internal.fw_fmt_host_source_t,
    second: ?*const internal.fw_fmt_host_source_t,
) bool {
    const a = first orelse return false;
    const b = second orelse return false;
    if (a == b or a.fd < 0 or b.fd < 0 or a.fd == b.fd) return false;
    return snapshotsSame(&a.snapshot, &b.snapshot);
}

/// Revalidate one open descriptor against its captured snapshot.
pub fn priv_fmt_host_source_unchanged(
    source: ?*const internal.fw_fmt_host_source_t,
) err.ra8_err_t {
    const src = source orelse return err.k_ra8_err_invalid_state;
    if (src.fd < 0) return err.k_ra8_err_invalid_state;
    var mode: u32 = 0;
    var current: internal.fw_fmt_host_snapshot_t = std.mem.zeroes(internal.fw_fmt_host_snapshot_t);
    if (!statFd(src.fd, &mode, &current)) return err.k_ra8_fail;
    if (!isRegularMode(mode)) return err.k_ra8_err_validation_failed;
    return if (snapshotsSame(&src.snapshot, &current)) err.k_ra8_ok else err.k_ra8_err_validation_failed;
}

/// Close an open host source; safe after failed open.
pub fn priv_fmt_host_source_close(source: ?*internal.fw_fmt_host_source_t) void {
    const src = source orelse return;
    if (src.fd >= 0) {
        _ = std.c.close(src.fd);
        src.fd = -1;
    }
}

/// Obtain the exact-write portable sink for a raw descriptor.
pub fn priv_fmt_host_fd_sink(state: ?*internal.fw_fmt_host_fd_sink_t) abi.fw_fmt_sink_t {
    return .{ .write = internalFdWrite, .ctx = state };
}

/// Adapt a logging byte to an injected raw-fd sink.
pub fn priv_fmt_host_log_byte(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    var b = byte;
    _ = internalFdWrite(ctx, @ptrCast(&b), 1);
}

/// Begin a sibling-temp durable replacement transaction.
pub fn priv_fmt_host_transaction_begin(
    path: ?[*:0]const u8,
    state: ?*internal.fw_fmt_host_transaction_t,
    out: ?*abi.fw_fmt_transaction_t,
) err.ra8_err_t {
    const path_z = path orelse return err.k_ra8_err_null_ptr;
    const st = state orelse return err.k_ra8_err_null_ptr;
    const out_ptr = out orelse return err.k_ra8_err_null_ptr;
    st.* = std.mem.zeroes(internal.fw_fmt_host_transaction_t);
    st.parent_fd = -1;
    st.stage_fd = -1;
    out_ptr.* = std.mem.zeroes(abi.fw_fmt_transaction_t);

    var parent: [internal.k_ra8_fmt_host_path_cap]u8 = undefined;
    var rc = splitPath(path_z, &parent, &st.final_name);
    if (rc != err.k_ra8_ok) return rc;
    const dir_flags: std.c.O = .{ .ACCMODE = .RDONLY, .DIRECTORY = true, .CLOEXEC = true, .NOFOLLOW = true };
    st.parent_fd = std.c.open(@ptrCast(&parent), dir_flags);
    if (st.parent_fd < 0) return err.k_ra8_fail;
    rc = validateDestination(st.parent_fd, @ptrCast(&st.final_name));
    var attempt: u32 = 0;
    const stage_flags: std.c.O = .{ .ACCMODE = .WRONLY, .CREAT = true, .EXCL = true, .CLOEXEC = true, .NOFOLLOW = true };
    while (attempt < k_host_create_attempts and rc == err.k_ra8_ok) : (attempt += 1) {
        rc = buildStageName(st, attempt);
        if (rc == err.k_ra8_ok) {
            st.stage_fd = std.c.openat(st.parent_fd, @ptrCast(&st.stage_name), stage_flags, k_host_mode_private);
            if (st.stage_fd >= 0) {
                st.stage_exists = true;
                st.active = true;
                out_ptr.ops = &s_transaction_ops;
                out_ptr.ctx = st;
                return err.k_ra8_ok;
            }
            rc = if (errnoVal() == k_eexist) err.k_ra8_ok else err.k_ra8_fail;
        }
    }
    internalTransactionAbort(st);
    return if (rc == err.k_ra8_ok) err.k_ra8_err_exists else rc;
}

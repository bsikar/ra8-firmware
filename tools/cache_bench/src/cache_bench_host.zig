//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EINTR-safe raw-descriptor I/O and sibling publication for cache_bench.

const builtin = @import("builtin");
const std = @import("std");
extern "c" fn mkstemp(template: [*:0]u8) c_int;

const FdStat = struct { mode: u32, size: u64 };

fn internalStatFd(fd: c_int) ?FdStat {
    if (comptime builtin.os.tag == .linux) {
        var stx: std.os.linux.Statx = std.mem.zeroes(std.os.linux.Statx);
        const mask: std.os.linux.STATX = .{ .TYPE = true, .MODE = true, .SIZE = true };
        if (std.c.statx(fd, "", std.os.linux.AT.EMPTY_PATH, mask, &stx) != 0) return null;
        return .{ .mode = stx.mode, .size = stx.size };
    } else {
        var st: std.c.Stat = std.mem.zeroes(std.c.Stat);
        if (std.c.fstat(fd, &st) != 0 or st.size < 0) return null;
        return .{ .mode = st.mode, .size = @intCast(st.size) };
    }
}
const internal = @import("internal_types.zig");

const k_cb_host_retry_limit: u8 = 32;
const k_cb_host_create_mode: std.c.mode_t = 0o600;

var s_output_fd: c_int = std.posix.STDOUT_FILENO;
var s_error_fd: c_int = std.posix.STDERR_FILENO;

fn internalSinkWrite(
    ctx: ?*anyopaque,
    data: [*]const u8,
    length: usize,
    out_written: *usize,
) internal.cb_io_status_t {
    const raw = ctx orelse return internal.k_cb_io_fault;
    const fd = @as(*const c_int, @ptrCast(@alignCast(raw))).*;
    var attempt: u8 = 0;
    while (attempt < k_cb_host_retry_limit) : (attempt += 1) {
        const result = std.c.write(fd, data, length);
        if (result >= 0) {
            out_written.* = @intCast(result);
            return internal.k_cb_io_ok;
        }
        if (std.c._errno().* != @backingInt(std.c.E.INTR)) {
            break;
        }
    }
    out_written.* = 0;
    return internal.k_cb_io_fault;
}

pub fn cb_host_standard_sinks(output: ?*internal.cb_sink_t, err_sink: ?*internal.cb_sink_t) void {
    if (output) |out| {
        out.* = .{ .write = internalSinkWrite, .ctx = &s_output_fd };
    }
    if (err_sink) |err_s| {
        err_s.* = .{ .write = internalSinkWrite, .ctx = &s_error_fd };
    }
}

fn internalSourceRead(
    ctx: ?*anyopaque,
    offset: u64,
    dst: [*]u8,
    capacity: usize,
    out_read: *usize,
) internal.cb_io_status_t {
    const source: *internal.cb_host_source_t = @ptrCast(@alignCast(ctx orelse return internal.k_cb_io_fault));
    if (offset > source.size or offset > @as(u64, std.math.maxInt(std.c.off_t))) {
        return internal.k_cb_io_fault;
    }
    const info = internalStatFd(source.fd) orelse return internal.k_cb_io_fault;
    if (info.size != source.size) {
        return internal.k_cb_io_mutated;
    }
    var attempt: u8 = 0;
    while (attempt < k_cb_host_retry_limit) : (attempt += 1) {
        const result = std.c.pread(source.fd, dst, capacity, @intCast(offset));
        if (result >= 0) {
            out_read.* = @intCast(result);
            return internal.k_cb_io_ok;
        }
        if (std.c._errno().* != @backingInt(std.c.E.INTR)) {
            break;
        }
    }
    out_read.* = 0;
    return internal.k_cb_io_fault;
}

pub fn cb_host_source_open(
    path: ?[*:0]const u8,
    binding: ?*internal.cb_host_source_t,
    source: ?*internal.cb_source_t,
) internal.cb_io_status_t {
    const p = path orelse return internal.k_cb_io_fault;
    const b = binding orelse return internal.k_cb_io_fault;
    const s = source orelse return internal.k_cb_io_fault;
    b.* = std.mem.zeroes(internal.cb_host_source_t);
    b.fd = -1;
    const fd = std.c.open(p, .{ .ACCMODE = .RDONLY, .CLOEXEC = true, .NOFOLLOW = true });
    if (fd < 0) {
        return internal.k_cb_io_fault;
    }
    const info = internalStatFd(fd) orelse {
        _ = std.c.close(fd);
        return internal.k_cb_io_fault;
    };
    if ((info.mode & std.c.S.IFMT) != std.c.S.IFREG) {
        _ = std.c.close(fd);
        return internal.k_cb_io_fault;
    }
    b.* = .{ .fd = fd, .size = info.size };
    s.* = .{ .read = internalSourceRead, .ctx = b, .size = b.size };
    return internal.k_cb_io_ok;
}

pub fn cb_host_source_close(binding: ?*internal.cb_host_source_t) internal.cb_io_status_t {
    const b = binding orelse return internal.k_cb_io_fault;
    if (b.fd < 0) {
        return internal.k_cb_io_fault;
    }
    const result = std.c.close(b.fd);
    b.fd = -1;
    return if (result == 0) internal.k_cb_io_ok else internal.k_cb_io_fault;
}

fn internalSplitPath(
    path: [*:0]const u8,
    parent: []u8,
    base: *[]const u8,
) internal.cb_io_status_t {
    const full = std.mem.span(path);
    const slash_idx = std.mem.lastIndexOfScalar(u8, full, '/');
    base.* = if (slash_idx) |idx| full[idx + 1 ..] else full;
    const parent_length: usize = if (slash_idx) |idx| idx else 1;
    if (base.*.len == 0 or parent_length >= parent.len) {
        return internal.k_cb_io_capacity;
    }
    var output_length = parent_length;
    if (slash_idx == null) {
        parent[0] = '.';
    } else if (parent_length == 0) {
        parent[0] = '/';
        output_length = 1;
    } else {
        @memcpy(parent[0..parent_length], full[0..parent_length]);
    }
    parent[output_length] = 0;
    return internal.k_cb_io_ok;
}

fn internalCreateTempExclusive(
    binding: *internal.cb_host_output_t,
    parent: []const u8,
    base: []const u8,
) internal.cb_io_status_t {
    const pid: i64 = @intCast(std.c.getpid());
    var attempt: u8 = 0;
    while (attempt < k_cb_host_retry_limit) : (attempt += 1) {
        const written = std.fmt.bufPrint(
            binding.temporary[0 .. binding.temporary.len - 1],
            "{s}/.{s}.cache-bench.{d}.{d}",
            .{ parent, base, pid, attempt },
        ) catch return internal.k_cb_io_capacity;
        binding.temporary[written.len] = 0;
        binding.fd = std.c.open(
            @ptrCast(&binding.temporary),
            .{ .ACCMODE = .WRONLY, .CREAT = true, .EXCL = true, .CLOEXEC = true },
            k_cb_host_create_mode,
        );
        if (binding.fd >= 0) {
            binding.transactional = true;
            return internal.k_cb_io_ok;
        }
        if (std.c._errno().* != @backingInt(std.c.E.EXIST)) {
            break;
        }
    }
    return internal.k_cb_io_fault;
}

pub fn cb_host_output_open(
    path: ?[*:0]const u8,
    binding: ?*internal.cb_host_output_t,
    sink: ?*internal.cb_sink_t,
) internal.cb_io_status_t {
    const b = binding orelse return internal.k_cb_io_fault;
    const s = sink orelse return internal.k_cb_io_fault;
    b.* = std.mem.zeroes(internal.cb_host_output_t);
    b.fd = -1;
    b.dir_fd = -1;
    const p = path orelse {
        b.fd = std.posix.STDOUT_FILENO;
        s.* = .{ .write = internalSinkWrite, .ctx = &b.fd };
        return internal.k_cb_io_ok;
    };
    const path_slice = std.mem.span(p);
    if (path_slice.len >= b.destination.len) {
        return internal.k_cb_io_capacity;
    }
    @memcpy(b.destination[0 .. path_slice.len + 1], path_slice.ptr[0 .. path_slice.len + 1]);
    var parent: [internal.k_cb_host_path_capacity]u8 = undefined;
    var base: []const u8 = &.{};
    var status = internalSplitPath(p, &parent, &base);
    if (status != internal.k_cb_io_ok) {
        return status;
    }
    b.dir_fd = std.c.open(@ptrCast(&parent), .{ .ACCMODE = .RDONLY, .DIRECTORY = true, .CLOEXEC = true });
    if (b.dir_fd < 0) {
        return internal.k_cb_io_fault;
    }
    const parent_slice = std.mem.sliceTo(&parent, 0);
    status = internalCreateTempExclusive(b, parent_slice, base);
    if (status == internal.k_cb_io_ok) {
        s.* = .{ .write = internalSinkWrite, .ctx = &b.fd };
        return internal.k_cb_io_ok;
    }
    cb_host_output_abort(b);
    return status;
}

pub fn cb_host_output_commit(binding: ?*internal.cb_host_output_t) internal.cb_io_status_t {
    const b = binding orelse return internal.k_cb_io_fault;
    if (b.fd < 0) {
        return internal.k_cb_io_fault;
    }
    if (!b.transactional) {
        return internal.k_cb_io_ok;
    }
    var ok = std.c.fsync(b.fd) == 0;
    ok = (std.c.close(b.fd) == 0) and ok;
    b.fd = -1;
    if (ok) {
        ok = std.c.rename(@ptrCast(&b.temporary), @ptrCast(&b.destination)) == 0;
    }
    if (ok) {
        ok = std.c.fsync(b.dir_fd) == 0;
    }
    const dir_ok = std.c.close(b.dir_fd) == 0;
    b.dir_fd = -1;
    if (!ok) {
        _ = std.c.unlink(@ptrCast(&b.temporary));
    }
    b.transactional = false;
    return if (ok and dir_ok) internal.k_cb_io_ok else internal.k_cb_io_fault;
}

pub fn cb_host_output_abort(binding: ?*internal.cb_host_output_t) void {
    const b = binding orelse return;
    if (b.fd >= 0) {
        _ = std.c.close(b.fd);
        b.fd = -1;
    }
    if (b.transactional) {
        _ = std.c.unlink(@ptrCast(&b.temporary));
    }
    if (b.dir_fd >= 0) {
        _ = std.c.close(b.dir_fd);
        b.dir_fd = -1;
    }
    b.transactional = false;
}

fn internalScratchTransfer(
    fd: c_int,
    write_mode: bool,
    offset: u64,
    data: ?*anyopaque,
    length: usize,
) internal.cb_io_status_t {
    const bytes: [*]u8 = @ptrCast(data orelse return internal.k_cb_io_fault);
    var complete: usize = 0;
    var attempts: u32 = 0;
    while (complete < length) {
        const pos = std.math.add(u64, offset, @as(u64, complete)) catch return internal.k_cb_io_fault;
        if (pos > @as(u64, std.math.maxInt(std.c.off_t))) return internal.k_cb_io_fault;
        const off_c: std.c.off_t = @intCast(pos);
        const result = if (write_mode)
            std.c.pwrite(fd, bytes + complete, length - complete, off_c)
        else
            std.c.pread(fd, bytes + complete, length - complete, off_c);
        if (result > 0) {
            complete += @intCast(result);
            attempts = 0;
            continue;
        }
        if (result < 0 and std.c._errno().* == @backingInt(std.c.E.INTR) and attempts < k_cb_host_retry_limit) {
            attempts += 1;
            continue;
        }
        return internal.k_cb_io_fault;
    }
    return internal.k_cb_io_ok;
}

fn internalScratchRead(
    ctx: ?*anyopaque,
    offset: u64,
    data: ?*anyopaque,
    length: usize,
) internal.cb_io_status_t {
    const binding: *internal.cb_host_scratch_t = @ptrCast(@alignCast(ctx orelse return internal.k_cb_io_fault));
    return internalScratchTransfer(binding.fd, false, offset, data, length);
}

fn internalScratchWrite(
    ctx: ?*anyopaque,
    offset: u64,
    data: ?*anyopaque,
    length: usize,
) internal.cb_io_status_t {
    const binding: *internal.cb_host_scratch_t = @ptrCast(@alignCast(ctx orelse return internal.k_cb_io_fault));
    return internalScratchTransfer(binding.fd, true, offset, data, length);
}

pub fn cb_host_scratch_open(
    binding: ?*internal.cb_host_scratch_t,
    scratch: ?*internal.cb_scratch_t,
) internal.cb_io_status_t {
    const b = binding orelse return internal.k_cb_io_fault;
    const s = scratch orelse return internal.k_cb_io_fault;
    var path = "/tmp/ra8-cache-bench.XXXXXX".*;
    b.fd = mkstemp(&path);
    if (b.fd < 0) {
        return internal.k_cb_io_fault;
    }
    if (std.c.unlink(&path) != 0) {
        _ = std.c.close(b.fd);
        b.fd = -1;
        return internal.k_cb_io_fault;
    }
    s.* = .{
        .read = internalScratchRead,
        .write = internalScratchWrite,
        .ctx = b,
        .size = 0,
    };
    return internal.k_cb_io_ok;
}

pub fn cb_host_scratch_close(binding: ?*internal.cb_host_scratch_t) internal.cb_io_status_t {
    const b = binding orelse return internal.k_cb_io_fault;
    if (b.fd < 0) {
        return internal.k_cb_io_fault;
    }
    const result = std.c.close(b.fd);
    b.fd = -1;
    return if (result == 0) internal.k_cb_io_ok else internal.k_cb_io_fault;
}

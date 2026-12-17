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
const internal = @import("internal_types");

const k_cb_host_retry_limit: u8 = 32;
const k_cb_host_create_mode: std.c.mode_t = 0o600;

var s_output_fd: c_int = std.posix.STDOUT_FILENO;
var s_error_fd: c_int = std.posix.STDERR_FILENO;

fn internalSinkWrite(
    ctx: ?*anyopaque,
    data: [*c]const u8,
    length: usize,
    out_written: [*c]usize,
) callconv(.c) internal.cb_io_status_t {
    if (ctx == null or out_written == null) {
        return internal.k_cb_io_fault;
    }
    const fd = @as(*const c_int, @ptrCast(@alignCast(ctx.?))).*;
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

export fn cb_host_standard_sinks(output: [*c]internal.cb_sink_t, err_sink: [*c]internal.cb_sink_t) callconv(.c) void {
    if (output != null) {
        output.* = .{ .write = internalSinkWrite, .ctx = &s_output_fd };
    }
    if (err_sink != null) {
        err_sink.* = .{ .write = internalSinkWrite, .ctx = &s_error_fd };
    }
}

fn internalSourceRead(
    ctx: ?*anyopaque,
    offset: u64,
    dst: [*c]u8,
    capacity: usize,
    out_read: [*c]usize,
) callconv(.c) internal.cb_io_status_t {
    const source: ?*internal.cb_host_source_t = @ptrCast(@alignCast(ctx));
    if (source == null or dst == null or out_read == null or offset > source.?.size) {
        return internal.k_cb_io_fault;
    }
    const info = internalStatFd(source.?.fd) orelse return internal.k_cb_io_fault;
    if (info.size != source.?.size) {
        return internal.k_cb_io_mutated;
    }
    var attempt: u8 = 0;
    while (attempt < k_cb_host_retry_limit) : (attempt += 1) {
        const result = std.c.pread(source.?.fd, dst, capacity, @intCast(offset));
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

export fn cb_host_source_open(
    path: [*c]const u8,
    binding: [*c]internal.cb_host_source_t,
    source: [*c]internal.cb_source_t,
) callconv(.c) internal.cb_io_status_t {
    if (path == null or binding == null or source == null) {
        return internal.k_cb_io_fault;
    }
    binding.* = std.mem.zeroes(internal.cb_host_source_t);
    binding.*.fd = -1;
    const fd = std.c.open(@ptrCast(path), .{ .ACCMODE = .RDONLY, .CLOEXEC = true, .NOFOLLOW = true });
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
    binding.* = .{ .fd = fd, .size = info.size };
    source.* = .{ .read = internalSourceRead, .ctx = binding, .size = binding.*.size };
    return internal.k_cb_io_ok;
}

export fn cb_host_source_close(binding: [*c]internal.cb_host_source_t) callconv(.c) internal.cb_io_status_t {
    if (binding == null or binding.*.fd < 0) {
        return internal.k_cb_io_fault;
    }
    const result = std.c.close(binding.*.fd);
    binding.*.fd = -1;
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
    const pid: c_long = @intCast(std.c.getpid());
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

export fn cb_host_output_open(
    path: [*c]const u8,
    binding: [*c]internal.cb_host_output_t,
    sink: [*c]internal.cb_sink_t,
) callconv(.c) internal.cb_io_status_t {
    if (binding == null or sink == null) {
        return internal.k_cb_io_fault;
    }
    binding.* = std.mem.zeroes(internal.cb_host_output_t);
    binding.*.fd = -1;
    binding.*.dir_fd = -1;
    if (path == null) {
        binding.*.fd = std.posix.STDOUT_FILENO;
        sink.* = .{ .write = internalSinkWrite, .ctx = &binding.*.fd };
        return internal.k_cb_io_ok;
    }
    const path_slice = std.mem.span(@as([*:0]const u8, @ptrCast(path)));
    if (path_slice.len >= binding.*.destination.len) {
        return internal.k_cb_io_capacity;
    }
    @memcpy(binding.*.destination[0 .. path_slice.len + 1], path_slice.ptr[0 .. path_slice.len + 1]);
    var parent: [internal.k_cb_host_path_capacity]u8 = undefined;
    var base: []const u8 = &.{};
    var status = internalSplitPath(path, &parent, &base);
    if (status != internal.k_cb_io_ok) {
        return status;
    }
    binding.*.dir_fd = std.c.open(@ptrCast(&parent), .{ .ACCMODE = .RDONLY, .DIRECTORY = true, .CLOEXEC = true });
    if (binding.*.dir_fd < 0) {
        return internal.k_cb_io_fault;
    }
    const parent_slice = std.mem.sliceTo(&parent, 0);
    status = internalCreateTempExclusive(binding, parent_slice, base);
    if (status == internal.k_cb_io_ok) {
        sink.* = .{ .write = internalSinkWrite, .ctx = &binding.*.fd };
        return internal.k_cb_io_ok;
    }
    cb_host_output_abort(binding);
    return status;
}

export fn cb_host_output_commit(binding: [*c]internal.cb_host_output_t) callconv(.c) internal.cb_io_status_t {
    if (binding == null or binding.*.fd < 0) {
        return internal.k_cb_io_fault;
    }
    if (!binding.*.transactional) {
        return internal.k_cb_io_ok;
    }
    var ok = std.c.fsync(binding.*.fd) == 0;
    ok = (std.c.close(binding.*.fd) == 0) and ok;
    binding.*.fd = -1;
    if (ok) {
        ok = std.c.rename(@ptrCast(&binding.*.temporary), @ptrCast(&binding.*.destination)) == 0;
    }
    if (ok) {
        ok = std.c.fsync(binding.*.dir_fd) == 0;
    }
    const dir_ok = std.c.close(binding.*.dir_fd) == 0;
    binding.*.dir_fd = -1;
    if (!ok) {
        _ = std.c.unlink(@ptrCast(&binding.*.temporary));
    }
    binding.*.transactional = false;
    return if (ok and dir_ok) internal.k_cb_io_ok else internal.k_cb_io_fault;
}

export fn cb_host_output_abort(binding: [*c]internal.cb_host_output_t) callconv(.c) void {
    if (binding == null) {
        return;
    }
    if (binding.*.fd >= 0) {
        _ = std.c.close(binding.*.fd);
        binding.*.fd = -1;
    }
    if (binding.*.transactional) {
        _ = std.c.unlink(@ptrCast(&binding.*.temporary));
    }
    if (binding.*.dir_fd >= 0) {
        _ = std.c.close(binding.*.dir_fd);
        binding.*.dir_fd = -1;
    }
    binding.*.transactional = false;
}

fn internalScratchTransfer(
    fd: c_int,
    write_mode: bool,
    offset: u64,
    data: ?*anyopaque,
    length: usize,
) internal.cb_io_status_t {
    const bytes: [*c]u8 = @ptrCast(data);
    var complete: usize = 0;
    var attempts: u32 = 0;
    while (complete < length) {
        const result = if (write_mode)
            std.c.pwrite(fd, bytes + complete, length - complete, @intCast(offset + complete))
        else
            std.c.pread(fd, bytes + complete, length - complete, @intCast(offset + complete));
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
) callconv(.c) internal.cb_io_status_t {
    const binding: *internal.cb_host_scratch_t = @ptrCast(@alignCast(ctx.?));
    return internalScratchTransfer(binding.fd, false, offset, data, length);
}

fn internalScratchWrite(
    ctx: ?*anyopaque,
    offset: u64,
    data: ?*anyopaque,
    length: usize,
) callconv(.c) internal.cb_io_status_t {
    const binding: *internal.cb_host_scratch_t = @ptrCast(@alignCast(ctx.?));
    return internalScratchTransfer(binding.fd, true, offset, data, length);
}

export fn cb_host_scratch_open(
    binding: [*c]internal.cb_host_scratch_t,
    scratch: [*c]internal.cb_scratch_t,
) callconv(.c) internal.cb_io_status_t {
    if (binding == null or scratch == null) {
        return internal.k_cb_io_fault;
    }
    var path = "/tmp/ra8-cache-bench.XXXXXX".*;
    binding.*.fd = mkstemp(&path);
    if (binding.*.fd < 0) {
        return internal.k_cb_io_fault;
    }
    if (std.c.unlink(&path) != 0) {
        _ = std.c.close(binding.*.fd);
        binding.*.fd = -1;
        return internal.k_cb_io_fault;
    }
    scratch.* = .{
        .read = internalScratchRead,
        .write = internalScratchWrite,
        .ctx = binding,
        .size = 0,
    };
    return internal.k_cb_io_ok;
}

export fn cb_host_scratch_close(binding: [*c]internal.cb_host_scratch_t) callconv(.c) internal.cb_io_status_t {
    if (binding == null or binding.*.fd < 0) {
        return internal.k_cb_io_fault;
    }
    const result = std.c.close(binding.*.fd);
    binding.*.fd = -1;
    return if (result == 0) internal.k_cb_io_ok else internal.k_cb_io_fault;
}

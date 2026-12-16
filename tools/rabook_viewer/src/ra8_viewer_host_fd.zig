//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host POSIX descriptor adapter and path-based open/requirements wrappers.

const builtin = @import("builtin");
const std = @import("std");
const abi = @import("viewer_abi");

pub const panic = std.debug.no_panic;

fn isRegularMode(mode: u32) bool {
    return (mode & std.c.S.IFMT) == std.c.S.IFREG;
}

fn statFdSize(descriptor: c_int) ?u64 {
    if (comptime builtin.os.tag == .linux) {
        var stx: std.os.linux.Statx = std.mem.zeroes(std.os.linux.Statx);
        const mask: std.os.linux.STATX = .{ .TYPE = true, .MODE = true, .SIZE = true };
        if (std.c.statx(descriptor, "", std.os.linux.AT.EMPTY_PATH, mask, &stx) != 0) return null;
        if (!isRegularMode(stx.mode) or stx.size == 0) return null;
        return stx.size;
    } else if (comptime builtin.os.tag.isDarwin()) {
        var metadata: std.c.Stat = std.mem.zeroes(std.c.Stat);
        if (std.c.fstat(descriptor, &metadata) != 0 or metadata.size <= 0) return null;
        if (!isRegularMode(metadata.mode)) return null;
        return @intCast(metadata.size);
    } else {
        return null;
    }
}

fn openRegularHostFile(path: [*:0]const u8, out: *abi.viewer_file_ctx_t) abi.ra8_err_t {
    const flags: std.c.O = .{ .ACCMODE = .RDONLY, .CLOEXEC = true };
    const descriptor = std.c.open(path, flags);
    if (descriptor < 0) return abi.k_ra8_err_not_found;
    const size = statFdSize(descriptor) orelse {
        _ = std.c.close(descriptor);
        return abi.k_ra8_err_not_found;
    };
    out.* = .{ .size = size, .fd = descriptor, .is_open = true };
    return abi.k_ra8_ok;
}

fn closeHostFile(context: ?*anyopaque) callconv(.c) void {
    const raw = context orelse return;
    const file: *abi.viewer_file_ctx_t = @ptrCast(@alignCast(raw));
    if (file.is_open and file.fd >= 0) _ = std.c.close(file.fd);
    file.* = .{ .size = 0, .fd = -1, .is_open = false };
}

fn hostPread(ctx: ?*anyopaque, offset: u64, buffer: ?[*]u8, length: usize, out_read: ?*usize) callconv(.c) abi.ra8_err_t {
    const got = out_read orelse return abi.k_ra8_err_null_ptr;
    got.* = 0;
    const file: *const abi.viewer_file_ctx_t = @ptrCast(@alignCast(ctx orelse return abi.k_ra8_err_null_ptr));
    if (length == 0) return abi.k_ra8_ok;
    const out = buffer orelse return abi.k_ra8_err_null_ptr;
    if (!file.is_open or file.fd < 0 or offset > file.size or length > (file.size - offset)) {
        return abi.k_ra8_err_invalid_size;
    }
    var done: usize = 0;
    while (done < length) {
        const chunk = std.c.pread(file.fd, out + done, length - done, @intCast(offset + done));
        if (chunk < 0 and std.c.errno(chunk) == .INTR) continue;
        if (chunk <= 0) return abi.k_ra8_err_not_found;
        done += @intCast(chunk);
    }
    got.* = done;
    return abi.k_ra8_ok;
}

pub export fn ra8_viewer_reader_requirements(
    path: ?[*:0]const u8,
    out_ptr: ?*abi.ra8_viewer_reader_requirements_t,
) callconv(.c) abi.ra8_err_t {
    const out = out_ptr orelse return abi.k_ra8_err_null_ptr;
    out.* = std.mem.zeroes(abi.ra8_viewer_reader_requirements_t);
    const p = path orelse return abi.k_ra8_err_null_ptr;

    const format = abi.ra8_viewer_classify_path(p);
    if (format == abi.k_ra8_viewer_format_unknown) return abi.k_ra8_err_not_supported;
    if (format == abi.k_ra8_viewer_format_comic_wrap) return abi.k_ra8_err_not_supported;

    var file: abi.viewer_file_ctx_t = std.mem.zeroes(abi.viewer_file_ctx_t);
    const open_err = openRegularHostFile(p, &file);
    if (open_err != abi.k_ra8_ok) return open_err;

    const source: abi.fw_fmt_source_t = .{ .ctx = &file, .size = file.size, .read_at = hostPread };
    const err = abi.ra8_viewer_reader_requirements_source(format, &source, out);
    closeHostFile(&file);
    return err;
}

pub export fn ra8_viewer_open(
    r_ptr: ?*abi.ra8_viewer_reader_t,
    path: ?[*:0]const u8,
) callconv(.c) abi.ra8_err_t {
    const r = r_ptr orelse return abi.k_ra8_err_null_ptr;
    const p = path orelse return abi.k_ra8_err_null_ptr;
    if (!r.is_bound or r.is_open) return abi.k_ra8_err_invalid_state;

    const format = abi.ra8_viewer_classify_path(p);
    if (format == abi.k_ra8_viewer_format_unknown or !abi.priv_viewer_engine_matches(r, format)) {
        return abi.k_ra8_err_not_supported;
    }

    const open_err = openRegularHostFile(p, &r.host_file);
    if (open_err != abi.k_ra8_ok) return open_err;

    const source: abi.fw_fmt_source_t = .{
        .ctx = &r.host_file,
        .size = r.host_file.size,
        .read_at = hostPread,
    };
    return abi.priv_viewer_open_bound_source(r, format, &source, closeHostFile);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! POSIX host-descriptor edge for the portable viewer reader core.
//! Adapts host regular files and best-effort standard-error diagnostics
//! onto `ra8_viewer_reader_requirements_source` and `ra8_viewer_open_source`
//! so portable core units avoid POSIX descriptor headers.

const std = @import("std");
const c = @import("c");

pub const panic = std.debug.no_panic;

const k_o_cloexec: c_int = if (@hasDecl(c, "O_CLOEXEC")) c.O_CLOEXEC else 0;

fn internalStderrWrite(text: [*:0]const u8) void {
    const slice = std.mem.span(text);
    var offset: usize = 0;
    while (offset < slice.len) {
        const written = c.write(c.STDERR_FILENO, slice.ptr + offset, slice.len - offset);
        if (written < 0 and std.c.errno(written) == .INTR) continue;
        if (written <= 0) return;
        offset += @intCast(written);
    }
}

fn internalReject(format: c.ra8_viewer_format_t, path: [*:0]const u8) c.ra8_err_t {
    internalStderrWrite("ra8_viewer: '");
    internalStderrWrite(path);
    if (format == c.k_ra8_viewer_format_comic_wrap) {
        internalStderrWrite(
            "' recognised but wrapped comics require a streaming or " ++
                "descriptor-spooled gzip/XZ output seam",
        );
    } else {
        internalStderrWrite("' has an unsupported file type");
    }
    internalStderrWrite("\n");
    return c.k_ra8_err_not_supported;
}

fn internalHostFileOpen(file: ?*c.viewer_file_ctx_t, path: ?[*:0]const u8) c.ra8_err_t {
    const f = file orelse return c.k_ra8_err_null_ptr;
    const p = path orelse return c.k_ra8_err_null_ptr;
    const descriptor = c.open(p, c.O_RDONLY | k_o_cloexec);
    if (descriptor < 0) {
        return c.k_ra8_err_not_found;
    }
    var metadata: c.struct_stat = std.mem.zeroes(c.struct_stat);
    if (c.fstat(descriptor, &metadata) != 0 or
        (metadata.st_mode & c.S_IFMT) != c.S_IFREG or
        metadata.st_size <= 0)
    {
        _ = c.close(descriptor);
        return c.k_ra8_err_not_found;
    }
    f.* = .{
        .size = @intCast(metadata.st_size),
        .fd = descriptor,
        .is_open = true,
    };
    return c.k_ra8_ok;
}

fn internalHostFileClose(ctx: ?*anyopaque) callconv(.c) void {
    const file: *c.viewer_file_ctx_t = if (ctx) |p| @ptrCast(@alignCast(p)) else return;
    if (file.is_open and file.fd >= 0) {
        _ = c.close(file.fd);
    }
    file.* = .{
        .size = 0,
        .fd = -1,
        .is_open = false,
    };
}

fn internalHostPread(
    ctx: ?*anyopaque,
    offset: u64,
    buffer: ?[*]u8,
    length: usize,
    out_read_ptr: ?*usize,
) callconv(.c) c.ra8_err_t {
    const out_read = out_read_ptr orelse return c.k_ra8_err_null_ptr;
    out_read.* = 0;
    const file: *c.viewer_file_ctx_t = if (ctx) |p| @ptrCast(@alignCast(p)) else return c.k_ra8_err_null_ptr;
    if (buffer == null and length != 0) {
        return c.k_ra8_err_null_ptr;
    }
    if (!file.is_open or offset > @as(u64, std.math.maxInt(i64))) {
        return c.k_ra8_err_invalid_state;
    }
    if (offset >= file.size or length == 0) {
        return c.k_ra8_ok;
    }
    const available: u64 = file.size - offset;
    const requested: usize = if (@as(u64, length) > available) @intCast(available) else length;
    const buf = buffer.?;
    var completed: usize = 0;
    while (completed < requested) {
        var pass = requested - completed;
        if (pass > @as(usize, std.math.maxInt(isize))) {
            pass = std.math.maxInt(isize);
        }
        const got = c.pread(
            file.fd,
            buf + completed,
            pass,
            @intCast(offset + @as(u64, completed)),
        );
        if (got < 0 and std.c.errno(got) == .INTR) continue;
        if (got <= 0) {
            if (got == 0) {
                out_read.* = completed;
                return c.k_ra8_ok;
            }
            return c.k_ra8_err_not_found;
        }
        completed += @intCast(got);
    }
    out_read.* = completed;
    return c.k_ra8_ok;
}

pub export fn ra8_viewer_reader_requirements(
    path_ptr: ?[*:0]const u8,
    out_ptr: ?*c.ra8_viewer_reader_requirements_t,
) callconv(.c) c.ra8_err_t {
    const path = path_ptr orelse return c.k_ra8_err_null_ptr;
    const out = out_ptr orelse return c.k_ra8_err_null_ptr;
    out.* = std.mem.zeroes(c.ra8_viewer_reader_requirements_t);

    const format = c.ra8_viewer_classify_path(path);
    if (format != c.k_ra8_viewer_format_jof and
        format != c.k_ra8_viewer_format_comic and
        format != c.k_ra8_viewer_format_epub and
        format != c.k_ra8_viewer_format_rabook)
    {
        return internalReject(format, path);
    }

    var file: c.viewer_file_ctx_t = .{ .size = 0, .fd = -1, .is_open = false };
    var err = internalHostFileOpen(&file, path);
    if (err == c.k_ra8_ok) {
        const source: c.ra8_fmt_source_t = .{
            .read_at = internalHostPread,
            .validate = null,
            .ctx = &file,
            .size = file.size,
        };
        err = c.ra8_viewer_reader_requirements_source(format, &source, out);
    }
    internalHostFileClose(&file);
    return err;
}

pub export fn ra8_viewer_open(
    reader_ptr: ?*c.ra8_viewer_reader_t,
    path_ptr: ?[*:0]const u8,
) callconv(.c) c.ra8_err_t {
    const reader = reader_ptr orelse return c.k_ra8_err_null_ptr;
    const path = path_ptr orelse return c.k_ra8_err_null_ptr;
    if (!reader.is_bound or reader.is_open or reader.host_file.is_open) {
        return c.k_ra8_err_invalid_state;
    }
    const format = c.ra8_viewer_classify_path(path);
    if (!c.priv_viewer_engine_matches(reader, format)) {
        return c.k_ra8_err_invalid_state;
    }
    var err = internalHostFileOpen(&reader.host_file, path);
    if (err == c.k_ra8_ok) {
        const source: c.ra8_fmt_source_t = .{
            .read_at = internalHostPread,
            .validate = null,
            .ctx = &reader.host_file,
            .size = reader.host_file.size,
        };
        err = c.priv_viewer_open_bound_source(reader, format, &source, internalHostFileClose);
    }
    if (err != c.k_ra8_ok) {
        internalHostFileClose(&reader.host_file);
    }
    return err;
}

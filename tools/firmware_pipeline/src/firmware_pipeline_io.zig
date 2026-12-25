//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded image acquisition and hosted provider implementation in pure Zig.

const std = @import("std");
pub const types = @import("io_types.zig");

pub const firmware_pipeline_io_status_t = types.firmware_pipeline_io_status_t;
pub const k_firmware_pipeline_io_ok = types.k_firmware_pipeline_io_ok;
pub const k_firmware_pipeline_io_failed = types.k_firmware_pipeline_io_failed;
pub const firmware_pipeline_image_t = types.firmware_pipeline_image_t;
pub const firmware_pipeline_io_ops_t = types.firmware_pipeline_io_ops_t;

const max_image_bytes: usize = 16 * 1024 * 1024;
const posix_seek_set: i32 = 0;
const posix_seek_end: i32 = 2;

fn hostDescriptor(file: ?*anyopaque) ?std.posix.fd_t {
    const raw = @intFromPtr(file orelse return null);
    if (raw == 0) return null;
    return std.math.cast(std.posix.fd_t, raw - 1);
}

fn hostOpen(_: ?*anyopaque, path: ?[*:0]const u8) callconv(.c) ?*anyopaque {
    const p = path orelse return null;
    const fd = std.c.open(p, .{ .ACCMODE = .RDONLY });
    if (fd < 0) return null;
    const encoded = std.math.add(usize, @intCast(fd), 1) catch {
        _ = std.c.close(fd);
        return null;
    };
    return @ptrFromInt(encoded);
}

fn hostSeek(_: ?*anyopaque, file: ?*anyopaque, offset: i64, origin: i32) callconv(.c) i32 {
    const fd = hostDescriptor(file) orelse return -1;
    const off = std.math.cast(std.c.off_t, offset) orelse return -1;
    const whence = std.math.cast(c_int, origin) orelse return -1;
    return if (std.c.lseek(fd, off, whence) < 0) -1 else 0;
}

fn hostTell(_: ?*anyopaque, file: ?*anyopaque) callconv(.c) i64 {
    const fd = hostDescriptor(file) orelse return -1;
    return @intCast(std.c.lseek(fd, 0, std.c.SEEK.CUR));
}

fn hostAllocate(_: ?*anyopaque, size: usize) callconv(.c) ?*anyopaque {
    return std.c.malloc(size);
}

fn hostRead(_: ?*anyopaque, buffer: ?*anyopaque, size: usize, file: ?*anyopaque) callconv(.c) usize {
    const fd = hostDescriptor(file) orelse return 0;
    const dst: [*]u8 = @ptrCast(buffer orelse return 0);
    var total: usize = 0;
    while (total < size) {
        const chunk = std.c.read(fd, dst + total, size - total);
        if (chunk < 0) {
            if (std.c._errno().* == @backingInt(std.posix.E.INTR)) continue;
            return total;
        }
        if (chunk == 0) break;
        total += @intCast(chunk);
    }
    return total;
}

fn hostClose(_: ?*anyopaque, file: ?*anyopaque) callconv(.c) i32 {
    const fd = hostDescriptor(file) orelse return -1;
    return @intCast(std.c.close(fd));
}

fn hostRelease(_: ?*anyopaque, bytes: ?*anyopaque) callconv(.c) void {
    std.c.free(bytes);
}

const g_host_ops: firmware_pipeline_io_ops_t = .{
    .context = null,
    .open = hostOpen,
    .seek = hostSeek,
    .tell = hostTell,
    .allocate = hostAllocate,
    .read = hostRead,
    .close = hostClose,
    .release = hostRelease,
};

pub fn priv_firmware_pipeline_host_io() *const firmware_pipeline_io_ops_t {
    return &g_host_ops;
}

pub fn priv_firmware_pipeline_read_image(
    ops: ?*const firmware_pipeline_io_ops_t,
    path: ?[*:0]const u8,
    out_image: ?*firmware_pipeline_image_t,
) firmware_pipeline_io_status_t {
    const o = ops orelse return k_firmware_pipeline_io_failed;
    const open_fn = o.open orelse return k_firmware_pipeline_io_failed;
    const seek_fn = o.seek orelse return k_firmware_pipeline_io_failed;
    const tell_fn = o.tell orelse return k_firmware_pipeline_io_failed;
    const alloc_fn = o.allocate orelse return k_firmware_pipeline_io_failed;
    const read_fn = o.read orelse return k_firmware_pipeline_io_failed;
    const close_fn = o.close orelse return k_firmware_pipeline_io_failed;
    const release_fn = o.release orelse return k_firmware_pipeline_io_failed;
    const p = path orelse return k_firmware_pipeline_io_failed;
    if (p[0] == 0) return k_firmware_pipeline_io_failed;
    const dst = out_image orelse return k_firmware_pipeline_io_failed;

    const file = open_fn(o.context, p) orelse return k_firmware_pipeline_io_failed;

    if (seek_fn(o.context, file, 0, posix_seek_end) != 0) {
        _ = close_fn(o.context, file);
        return k_firmware_pipeline_io_failed;
    }
    const measured = tell_fn(o.context, file);
    const max_i64: i64 = @intCast(max_image_bytes);
    if (measured < 0 or measured > max_i64 or seek_fn(o.context, file, 0, posix_seek_set) != 0) {
        _ = close_fn(o.context, file);
        return k_firmware_pipeline_io_failed;
    }
    const size: usize = @intCast(measured);
    const bytes: ?*anyopaque = if (size == 0) null else alloc_fn(o.context, size);
    if (size != 0 and bytes == null) {
        _ = close_fn(o.context, file);
        return k_firmware_pipeline_io_failed;
    }
    if (size != 0 and read_fn(o.context, bytes, size, file) != size) {
        release_fn(o.context, bytes);
        _ = close_fn(o.context, file);
        return k_firmware_pipeline_io_failed;
    }
    if (close_fn(o.context, file) != 0) {
        if (bytes != null) release_fn(o.context, bytes);
        return k_firmware_pipeline_io_failed;
    }
    dst.* = .{ .bytes = @ptrCast(bytes), .size = size };
    return k_firmware_pipeline_io_ok;
}

pub fn priv_firmware_pipeline_release_image(
    ops: ?*const firmware_pipeline_io_ops_t,
    image: ?*firmware_pipeline_image_t,
) void {
    const o = ops orelse return;
    const img = image orelse return;
    if (img.bytes != null) {
        if (o.release) |rel| rel(o.context, img.bytes);
    }
    img.* = .{ .bytes = null, .size = 0 };
}

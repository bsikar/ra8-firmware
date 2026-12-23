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

fn hostDescriptor(file: ?*anyopaque) std.posix.fd_t {
    return @intCast(@as(isize, @intCast(@intFromPtr(file))) - 1);
}

fn hostOpen(_: ?*anyopaque, path: ?[*:0]const u8) callconv(.c) ?*anyopaque {
    const p = path orelse return null;
    const fd = std.c.open(p, .{ .ACCMODE = .RDONLY });
    if (fd < 0) return null;
    return @ptrFromInt(@as(usize, @intCast(@as(isize, fd) + 1)));
}

fn hostSeek(_: ?*anyopaque, file: ?*anyopaque, offset: i64, origin: i32) callconv(.c) i32 {
    return if (std.c.lseek(hostDescriptor(file), @intCast(offset), @intCast(origin)) < 0) -1 else 0;
}

fn hostTell(_: ?*anyopaque, file: ?*anyopaque) callconv(.c) i64 {
    return @intCast(std.c.lseek(hostDescriptor(file), 0, std.c.SEEK.CUR));
}

fn hostAllocate(_: ?*anyopaque, size: usize) callconv(.c) ?*anyopaque {
    return std.c.malloc(size);
}

fn hostRead(_: ?*anyopaque, buffer: ?*anyopaque, size: usize, file: ?*anyopaque) callconv(.c) usize {
    const fd = hostDescriptor(file);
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
    return @intCast(std.c.close(hostDescriptor(file)));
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

fn validOps(ops: ?*const firmware_pipeline_io_ops_t) bool {
    const o = ops orelse return false;
    return o.open != null and o.seek != null and o.tell != null and
        o.allocate != null and o.read != null and o.close != null and o.release != null;
}

pub fn priv_firmware_pipeline_read_image(
    ops: ?*const firmware_pipeline_io_ops_t,
    path: ?[*:0]const u8,
    out_image: ?*firmware_pipeline_image_t,
) firmware_pipeline_io_status_t {
    if (!validOps(ops) or path == null or path.?[0] == 0 or out_image == null) {
        return k_firmware_pipeline_io_failed;
    }
    const o = ops.?;
    const file = o.open.?(o.context, path) orelse return k_firmware_pipeline_io_failed;

    if (o.seek.?(o.context, file, 0, posix_seek_end) != 0) {
        _ = o.close.?(o.context, file);
        return k_firmware_pipeline_io_failed;
    }
    const measured = o.tell.?(o.context, file);
    if (measured < 0 or @as(usize, @intCast(measured)) > max_image_bytes or
        o.seek.?(o.context, file, 0, posix_seek_set) != 0)
    {
        _ = o.close.?(o.context, file);
        return k_firmware_pipeline_io_failed;
    }
    const size: usize = @intCast(measured);
    const bytes: ?*anyopaque = if (size == 0) null else o.allocate.?(o.context, size);
    if (size != 0 and bytes == null) {
        _ = o.close.?(o.context, file);
        return k_firmware_pipeline_io_failed;
    }
    if (size != 0 and o.read.?(o.context, bytes, size, file) != size) {
        o.release.?(o.context, bytes);
        _ = o.close.?(o.context, file);
        return k_firmware_pipeline_io_failed;
    }
    if (o.close.?(o.context, file) != 0) {
        if (bytes != null) o.release.?(o.context, bytes);
        return k_firmware_pipeline_io_failed;
    }
    out_image.?.* = .{ .bytes = @ptrCast(bytes), .size = size };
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

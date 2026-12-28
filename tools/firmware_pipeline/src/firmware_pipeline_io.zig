//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded image acquisition and hosted provider implementation in pure Zig.

const std = @import("std");
pub const types = @import("io_types.zig");

pub const IoStatus = types.IoStatus;
pub const SeekOrigin = types.SeekOrigin;
pub const Image = types.Image;
pub const IoOps = types.IoOps;

const max_image_bytes: usize = 16 * 1024 * 1024;
const alloc_header_bytes: usize = 16;

const HostFile = struct {
    file: std.Io.File,
    offset: u64 = 0,
};

fn hostIoInstance() std.Io {
    return std.Io.Threaded.global_single_threaded.io();
}

fn hostFile(file: ?*anyopaque) ?*HostFile {
    const raw = file orelse return null;
    return @ptrCast(@alignCast(raw));
}

fn hostOpen(_: ?*anyopaque, path: []const u8) ?*anyopaque {
    const file = std.Io.Dir.cwd().openFile(hostIoInstance(), path, .{ .mode = .read_only }) catch return null;
    const hf = std.heap.page_allocator.create(HostFile) catch {
        file.close(hostIoInstance());
        return null;
    };
    hf.* = .{ .file = file, .offset = 0 };
    return hf;
}

fn applyOffset(base: u64, delta: i64) ?u64 {
    const base_i128: i128 = @intCast(base);
    const next_i128 = base_i128 + @as(i128, delta);
    if (next_i128 < 0 or next_i128 > std.math.maxInt(i64)) return null;
    return @intCast(next_i128);
}

fn hostSeek(_: ?*anyopaque, file: ?*anyopaque, offset: i64, origin: SeekOrigin) i32 {
    const hf = hostFile(file) orelse return -1;
    const base: u64 = switch (origin) {
        .set => 0,
        .cur => hf.offset,
        .end => hf.file.length(hostIoInstance()) catch return -1,
    };
    hf.offset = applyOffset(base, offset) orelse return -1;
    return 0;
}

fn hostTell(_: ?*anyopaque, file: ?*anyopaque) i64 {
    const hf = hostFile(file) orelse return -1;
    return std.math.cast(i64, hf.offset) orelse -1;
}

fn hostAllocate(_: ?*anyopaque, size: usize) ?*anyopaque {
    const total = std.math.add(usize, size, alloc_header_bytes) catch return null;
    const block = std.heap.page_allocator.alignedAlloc(u8, .@"16", total) catch return null;
    std.mem.writeInt(usize, block[0..@sizeOf(usize)], size, .little);
    return block.ptr + alloc_header_bytes;
}

fn hostRead(_: ?*anyopaque, buffer: ?*anyopaque, size: usize, file: ?*anyopaque) usize {
    const hf = hostFile(file) orelse return 0;
    const dst: [*]u8 = @ptrCast(buffer orelse return 0);
    const got = hf.file.readPositionalAll(hostIoInstance(), dst[0..size], hf.offset) catch return 0;
    hf.offset += got;
    return got;
}

fn hostClose(_: ?*anyopaque, file: ?*anyopaque) i32 {
    const hf = hostFile(file) orelse return -1;
    hf.file.close(hostIoInstance());
    std.heap.page_allocator.destroy(hf);
    return 0;
}

fn hostRelease(_: ?*anyopaque, bytes: ?*anyopaque) void {
    const raw = bytes orelse return;
    const payload: [*]u8 = @ptrCast(raw);
    const base: [*]align(16) u8 = @alignCast(payload - alloc_header_bytes);
    const size = std.mem.readInt(usize, base[0..@sizeOf(usize)], .little);
    const total = size + alloc_header_bytes;
    std.heap.page_allocator.free(base[0..total]);
}

const host_ops: IoOps = .{
    .context = null,
    .open = hostOpen,
    .seek = hostSeek,
    .tell = hostTell,
    .allocate = hostAllocate,
    .read = hostRead,
    .close = hostClose,
    .release = hostRelease,
};

pub fn hostIo() *const IoOps {
    return &host_ops;
}

pub fn readImage(
    ops: ?*const IoOps,
    path: ?[]const u8,
    out_image: ?*Image,
) IoStatus {
    const o = ops orelse return .failed;
    const open = o.open orelse return .failed;
    const seek = o.seek orelse return .failed;
    const tell = o.tell orelse return .failed;
    const allocate = o.allocate orelse return .failed;
    const read = o.read orelse return .failed;
    const close = o.close orelse return .failed;
    const release = o.release orelse return .failed;
    const p = path orelse return .failed;
    if (p.len == 0) return .failed;
    const dst = out_image orelse return .failed;

    const file = open(o.context, p) orelse return .failed;

    if (seek(o.context, file, 0, .end) != 0) {
        _ = close(o.context, file);
        return .failed;
    }
    const measured = tell(o.context, file);
    const max_i64: i64 = @intCast(max_image_bytes);
    if (measured < 0 or measured > max_i64 or seek(o.context, file, 0, .set) != 0) {
        _ = close(o.context, file);
        return .failed;
    }
    const size: usize = @intCast(measured);
    const bytes: ?*anyopaque = if (size == 0) null else allocate(o.context, size);
    if (size != 0 and bytes == null) {
        _ = close(o.context, file);
        return .failed;
    }
    if (size != 0 and read(o.context, bytes, size, file) != size) {
        release(o.context, bytes);
        _ = close(o.context, file);
        return .failed;
    }
    if (close(o.context, file) != 0) {
        if (bytes != null) release(o.context, bytes);
        return .failed;
    }
    dst.* = .{ .bytes = @ptrCast(bytes), .size = size };
    return .ok;
}

pub fn releaseImage(
    ops: ?*const IoOps,
    image: ?*Image,
) void {
    const o = ops orelse return;
    const img = image orelse return;
    if (img.bytes != null) {
        if (o.release) |rel| rel(o.context, img.bytes);
    }
    img.* = .{ .bytes = null, .size = 0 };
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Test-only stand-ins for the `ra8_fs` seam and the epub core entry points
//! (`epub_open_streamed`, `epub_close`) behind the `epub_fs` bridge.

const MediaProbe = extern struct {
    read: ?*anyopaque,
    ctx: ?*anyopaque,
    size: u64,
};

var fs_the_file: c_int = 0;
var fs_the_book: c_int = 0;

export var fs_open_err: c_int = 0;
export var fs_seek_err: c_int = 0;
export var fs_read_err: c_int = 0;
export var fs_size_value: u64 = 100;
export var fs_read_got: c_uint = 0;
export var fs_open_calls: c_int = 0;
export var fs_close_calls: c_int = 0;
export var fs_streamed_err: c_int = 0;
export var fs_close_err: c_int = 0;
export var epub_close_calls: c_int = 0;
export var fs_streamed_size_seen: u64 = 0;
export var fs_streamed_ctx_seen: ?*anyopaque = null;
export var fs_streamed_read_seen: ?*anyopaque = null;

export var fs_stub_file_ptr: ?*anyopaque = @ptrCast(&fs_the_file);
export var fs_stub_book_ptr: ?*anyopaque = @ptrCast(&fs_the_book);
export const fs_stub_file_addr: ?*const anyopaque = @ptrCast(&fs_the_file);
export const fs_stub_book_addr: ?*const anyopaque = @ptrCast(&fs_the_book);

export fn ra8_fs_open(mount: ?*anyopaque, path: ?[*:0]const u8, mode: c_int, out_file: ?*?*anyopaque) callconv(.c) u16 {
    _ = mount;
    _ = path;
    _ = mode;
    fs_open_calls += 1;
    if (fs_open_err != 0) {
        return @intCast(fs_open_err);
    }
    if (out_file) |out| {
        out.* = @ptrCast(&fs_the_file);
    }
    return 0;
}

export fn ra8_fs_close(file: ?*anyopaque) callconv(.c) u16 {
    _ = file;
    fs_close_calls += 1;
    return 0;
}

export fn ra8_fs_seek(file: ?*anyopaque, offset_bytes: u64) callconv(.c) u16 {
    _ = file;
    _ = offset_bytes;
    return @intCast(fs_seek_err);
}

export fn ra8_fs_read(file: ?*anyopaque, buf: ?[*]u8, max_len: u32, got_len: ?*u32) callconv(.c) u16 {
    _ = file;
    _ = buf;
    _ = max_len;
    if (fs_read_err != 0) {
        return @intCast(fs_read_err);
    }
    if (got_len) |got| {
        got.* = fs_read_got;
    }
    return 0;
}

export fn ra8_fs_size(file: ?*const anyopaque, out_bytes: ?*u64) callconv(.c) u16 {
    _ = file;
    if (out_bytes) |out| {
        out.* = fs_size_value;
    }
    return 0;
}

export fn epub_open_streamed(media: ?*anyopaque, path: ?[*:0]const u8, out_book: ?*anyopaque) callconv(.c) u16 {
    _ = path;
    _ = out_book;
    const m: *const MediaProbe = @ptrCast(@alignCast(media.?));
    fs_streamed_size_seen = m.size;
    fs_streamed_ctx_seen = m.ctx;
    fs_streamed_read_seen = m.read;
    return @intCast(fs_streamed_err);
}

export fn epub_close(book: ?*anyopaque) callconv(.c) u16 {
    _ = book;
    epub_close_calls += 1;
    return @intCast(fs_close_err);
}

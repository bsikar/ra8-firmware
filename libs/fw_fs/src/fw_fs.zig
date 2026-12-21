//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `fw_fs` (no `export fn` emissions).

pub const Err = u16;

pub const mode_read: c_int = 0;
pub const mode_write: c_int = 1;
pub const mode_append: c_int = 2;

pub const attr_read_only: u8 = 0x01;
pub const attr_directory: u8 = 0x10;
pub const attr_archive: u8 = 0x20;

pub const fs_type_fat12: u8 = 12;
pub const fs_type_fat16: u8 = 16;
pub const fs_type_fat32: u8 = 32;
pub const fs_type_exfat: u8 = 64;

pub const File = opaque {};

pub const Backend = extern struct {
    read_block: ?*const fn (?*anyopaque, u64, u32, [*]u8) callconv(.c) u16 = null,
    write_block: ?*const fn (?*anyopaque, u64, u32, [*]const u8) callconv(.c) u16 = null,
    get_capacity: ?*const fn (?*anyopaque, *u64, *u32) callconv(.c) u16 = null,
    erase_blocks: ?*const fn (?*anyopaque, u64, u64) callconv(.c) u16 = null,
    ctx: ?*anyopaque = null,
};

pub const FormatOpts = extern struct {
    type: u8 = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

pub const Mount = extern struct {
    backend: Backend = .{},
    fs_type: u8 = 0,
    bytes_per_sector: u32 = 0,
    sectors_per_cluster: u32 = 0,
    reserved_sectors: u32 = 0,
    num_fats: u32 = 0,
    root_entries: u32 = 0,
    total_sectors: u64 = 0,
    fat_size_sectors: u32 = 0,
    root_cluster: u32 = 0,
    first_fat_lba: u64 = 0,
    first_root_lba: u64 = 0,
    first_data_lba: u64 = 0,
    count_of_clusters: u32 = 0,
    partition_base_lba: u64 = 0,
    in_use: u8 = 0,
    exfat_upcase_ok: u8 = 0,
};

pub const Timestamp = extern struct {
    year: u16 = 0,
    month: u8 = 0,
    day: u8 = 0,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
    _pad: u8 = 0,
    subsecond_ms: u16 = 0,
    valid: bool = false,
    _pad2: u8 = 0,
};

pub const Stat = extern struct {
    size_bytes: u64 = 0,
    created: Timestamp = .{},
    modified: Timestamp = .{},
    accessed: Timestamp = .{},
    attr: u8 = 0,
    _pad: [3]u8 = @splat(0),
};

pub const Space = extern struct {
    total_bytes: u64 = 0,
    free_bytes: u64 = 0,
    cluster_bytes: u32 = 0,
    _pad: u32 = 0,
};

pub const abi = struct {
    pub extern fn ra8_fs_format(backend: ?*const Backend, opts: ?*const FormatOpts) callconv(.c) Err;
    pub extern fn ra8_fs_mount(backend: ?*const Backend, out_handle: ?*?*Mount) callconv(.c) Err;
    pub extern fn ra8_fs_mount_raw(backend: ?*const Backend, out_handle: ?*?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_fs_unmount(handle: ?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_fs_open(handle: ?*anyopaque, path: ?[*:0]const u8, mode: c_int, out_file: ?*?*File) callconv(.c) Err;
    pub extern fn ra8_fs_close(file: ?*File) callconv(.c) Err;
    pub extern fn ra8_fs_read(file: ?*File, buf: ?[*]u8, max_len: u32, got_len: ?*u32) callconv(.c) Err;
    pub extern fn ra8_fs_write(file: ?*File, buf: ?[*]const u8, len: u32) callconv(.c) Err;
    pub extern fn ra8_fs_write_file(handle: ?*anyopaque, path: ?[*:0]const u8, data: ?[*]const u8, len: u32) callconv(.c) Err;
    pub extern fn ra8_fs_seek(file: ?*File, offset_bytes: u64) callconv(.c) Err;
    pub extern fn ra8_fs_tell(file: ?*const File, out_offset: ?*u64) callconv(.c) Err;
    pub extern fn ra8_fs_size(file: ?*const File, out_bytes: ?*u64) callconv(.c) Err;
    pub extern fn ra8_fs_unlink(handle: ?*const anyopaque, path: ?[*:0]const u8) callconv(.c) Err;
    pub extern fn ra8_fs_rename(handle: ?*const anyopaque, old_path: ?[*:0]const u8, new_path: ?[*:0]const u8) callconv(.c) Err;
};

pub fn format(backend: *const Backend, opts: ?*const FormatOpts) Err {
    return abi.ra8_fs_format(backend, opts);
}

pub fn mount(backend: *const Backend, out_handle: *?*Mount) Err {
    return abi.ra8_fs_mount(backend, out_handle);
}

pub fn mountRaw(backend: *const Backend, out_handle: *?*anyopaque) Err {
    return abi.ra8_fs_mount_raw(backend, out_handle);
}

pub fn unmount(handle: *anyopaque) Err {
    return abi.ra8_fs_unmount(handle);
}

pub fn open(handle: *anyopaque, path: [*:0]const u8, mode: c_int, out_file: *?*File) Err {
    return abi.ra8_fs_open(handle, path, mode, out_file);
}

pub fn close(file: *File) Err {
    return abi.ra8_fs_close(file);
}

pub fn read(file: *File, buf: []u8, got_len: *u32) Err {
    return abi.ra8_fs_read(file, buf.ptr, @intCast(buf.len), got_len);
}

pub fn write(file: *File, buf: []const u8) Err {
    return abi.ra8_fs_write(file, buf.ptr, @intCast(buf.len));
}

pub fn writeFile(handle: *anyopaque, path: [*:0]const u8, data: []const u8) Err {
    return abi.ra8_fs_write_file(handle, path, data.ptr, @intCast(data.len));
}

pub fn seek(file: *File, offset_bytes: u64) Err {
    return abi.ra8_fs_seek(file, offset_bytes);
}

pub fn tell(file: *const File, out_offset: *u64) Err {
    return abi.ra8_fs_tell(file, out_offset);
}

pub fn size(file: *const File, out_bytes: *u64) Err {
    return abi.ra8_fs_size(file, out_bytes);
}

pub fn unlink(handle: *const anyopaque, path: [*:0]const u8) Err {
    return abi.ra8_fs_unlink(handle, path);
}

pub fn rename(handle: *const anyopaque, old_path: [*:0]const u8, new_path: [*:0]const u8) Err {
    return abi.ra8_fs_rename(handle, old_path, new_path);
}

test "fw_fs facade exposes typed wrappers" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(@This(), "format"));
    try std.testing.expect(@hasDecl(@This(), "mount"));
    try std.testing.expect(@hasDecl(@This(), "open"));
    try std.testing.expect(@hasDecl(@This(), "read"));
    try std.testing.expect(@hasDecl(@This(), "write"));
    try std.testing.expect(@hasDecl(@This(), "unlink"));
    try std.testing.expect(@hasDecl(@This(), "rename"));
}

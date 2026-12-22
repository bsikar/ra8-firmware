//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `fw_fs` (no `export fn` emissions).

const std = @import("std");
const types = @import("standalone_fs_types.zig");

pub const Err = u16;

pub const mode_read: u8 = types.k_ra8_fs_mode_read;
pub const mode_write: u8 = types.k_ra8_fs_mode_write;
pub const mode_append: u8 = types.k_ra8_fs_mode_append;

pub const attr_read_only: u8 = 0x01;
pub const attr_directory: u8 = 0x10;
pub const attr_archive: u8 = 0x20;

pub const fs_type_fat12: u8 = 12;
pub const fs_type_fat16: u8 = 16;
pub const fs_type_fat32: u8 = 32;
pub const fs_type_exfat: u8 = 64;

pub const File = opaque {};

pub const LockFn = *const fn (ctx: ?*anyopaque) callconv(.c) void;

pub const Lock = extern struct {
    acquire: ?LockFn = null,
    release: ?LockFn = null,
    ctx: ?*anyopaque = null,
};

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

pub const DateTime = types.ra8_fs_datetime_t;
pub const Timestamp = types.ra8_fs_timestamp_t;
pub const Stat = types.ra8_fs_stat_t;
pub const Space = types.ra8_fs_space_t;

comptime {
    std.debug.assert(@sizeOf(Timestamp) == @sizeOf(types.ra8_fs_timestamp_t));
    std.debug.assert(@sizeOf(Stat) == @sizeOf(types.ra8_fs_stat_t));
    std.debug.assert(@sizeOf(Space) == @sizeOf(types.ra8_fs_space_t));
}

pub const abi = struct {
    pub extern fn ra8_fs_format(backend: ?*const Backend, opts: ?*const FormatOpts) callconv(.c) Err;
    pub extern fn ra8_fs_mount(backend: ?*const Backend, out_handle: ?*?*Mount) callconv(.c) Err;
    pub extern fn ra8_fs_unmount(handle: ?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_fs_open(handle: ?*anyopaque, path: ?[*:0]const u8, mode: u8, out_file: ?*?*File) callconv(.c) Err;
    pub extern fn ra8_fs_close(file: ?*File) callconv(.c) Err;
    pub extern fn ra8_fs_read(file: ?*File, buf: ?[*]u8, max_len: u32, got_len: ?*u32) callconv(.c) Err;
    pub extern fn ra8_fs_write(file: ?*File, buf: ?[*]const u8, len: u32) callconv(.c) Err;
    pub extern fn ra8_fs_write_file(handle: ?*anyopaque, path: ?[*:0]const u8, data: ?[*]const u8, len: u32) callconv(.c) Err;
    pub extern fn ra8_fs_seek(file: ?*File, offset_bytes: u64) callconv(.c) Err;
    pub extern fn ra8_fs_tell(file: ?*const File, out_offset: ?*u64) callconv(.c) Err;
    pub extern fn ra8_fs_size(file: ?*const File, out_bytes: ?*u64) callconv(.c) Err;
    pub extern fn ra8_fs_unlink(handle: ?*const anyopaque, path: ?[*:0]const u8) callconv(.c) Err;
    pub extern fn ra8_fs_rename(handle: ?*const anyopaque, old_path: ?[*:0]const u8, new_path: ?[*:0]const u8) callconv(.c) Err;
    pub extern fn ra8_fs_mkdir(handle: ?*anyopaque, path: ?[*:0]const u8) callconv(.c) Err;
    pub extern fn ra8_fs_listdir(handle: ?*anyopaque, path: ?[*:0]const u8, cb: ?*const fn ([*:0]const u8, u8, u64, ?*anyopaque) callconv(.c) void, ctx: ?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_fs_stat(handle: ?*const anyopaque, path: ?[*:0]const u8, out: ?*Stat) callconv(.c) Err;
    pub extern fn ra8_fs_free_space(handle: ?*const anyopaque, out: ?*Space) callconv(.c) Err;
    pub extern fn ra8_fs_set_lock(lock: ?*const Lock) callconv(.c) Err;
};

pub fn format(backend: *const Backend, opts: ?*const FormatOpts) Err {
    return abi.ra8_fs_format(backend, opts);
}

pub fn mount(backend: *const Backend, out_handle: *?*Mount) Err {
    return abi.ra8_fs_mount(backend, out_handle);
}

pub fn unmount(handle: *anyopaque) Err {
    return abi.ra8_fs_unmount(handle);
}

pub fn open(handle: *anyopaque, path: [*:0]const u8, mode: u8, out_file: *?*File) Err {
    return abi.ra8_fs_open(handle, path, mode, out_file);
}

pub fn close(file: *File) Err {
    return abi.ra8_fs_close(file);
}

pub fn read(file: *File, buf: []u8, got_len: *u32) Err {
    if (buf.len > std.math.maxInt(u32)) return types.k_ra8_err_invalid_size;
    return abi.ra8_fs_read(file, buf.ptr, @intCast(buf.len), got_len);
}

pub fn write(file: *File, buf: []const u8) Err {
    if (buf.len > std.math.maxInt(u32)) return types.k_ra8_err_invalid_size;
    return abi.ra8_fs_write(file, buf.ptr, @intCast(buf.len));
}

pub fn writeFile(handle: *anyopaque, path: [*:0]const u8, data: []const u8) Err {
    if (data.len > std.math.maxInt(u32)) return types.k_ra8_err_invalid_size;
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
    try std.testing.expect(@hasDecl(@This(), "format"));
    try std.testing.expect(@hasDecl(@This(), "mount"));
    try std.testing.expect(@hasDecl(@This(), "open"));
    try std.testing.expect(@hasDecl(@This(), "read"));
    try std.testing.expect(@hasDecl(@This(), "write"));
    try std.testing.expect(@hasDecl(@This(), "unlink"));
    try std.testing.expect(@hasDecl(@This(), "rename"));
}

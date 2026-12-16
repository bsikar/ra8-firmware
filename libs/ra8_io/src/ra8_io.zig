//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_io` (no `export fn` emissions).

pub const Err = u16;
pub const block_bytes: u16 = 512;

pub const NetifIface = extern struct {
    send: ?*const fn (ctx: ?*anyopaque, frame: ?[*]const u8, len: u16) callconv(.c) Err,
    poll: ?*const fn (ctx: ?*anyopaque, out_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) Err,
};

pub const Netif = extern struct {
    iface: ?*const NetifIface = null,
    ctx: ?*anyopaque = null,
};

pub const Stream = extern struct {
    iface: ?*const anyopaque,
    ctx: ?*anyopaque,
};

pub const BlockdevCaps = extern struct {
    block_count: u32 = 0,
    erase_unit_blocks: u32 = 0,
    program_size_bytes: u32 = 0,
    logical_block_bytes: u16 = 0,
    erase_value: u8 = 0,
    must_erase_before_write: bool = false,
    read_only: bool = false,
};

pub const BlockdevIface = extern struct {
    read: ?*const fn (?*anyopaque, u32, u32, ?[*]u8) callconv(.c) Err,
    write: ?*const fn (?*anyopaque, u32, u32, ?[*]const u8) callconv(.c) Err,
    erase: ?*const fn (?*anyopaque, u32, u32) callconv(.c) Err,
    get_caps: ?*const fn (?*const anyopaque, ?*BlockdevCaps) callconv(.c) Err,
    sync: ?*const fn (?*anyopaque) callconv(.c) Err,
};

pub const Blockdev = extern struct {
    iface: ?*const BlockdevIface,
    ctx: ?*anyopaque,
};

pub const abi = struct {
    pub extern fn ra8_io_netif_send(netif: ?*const Netif, frame: ?[*]const u8, len: u16) callconv(.c) Err;
    pub extern fn ra8_io_netif_poll(netif: ?*const Netif, out_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) Err;

    pub extern fn ra8_io_stream_write(s: ?*anyopaque, buf: ?[*]const u8, len: u32, out_written: ?*u32) callconv(.c) Err;

    pub extern fn ra8_io_blockdev_read(bd: ?*const Blockdev, lba: u32, count: u32, buf: ?[*]u8) callconv(.c) Err;
    pub extern fn ra8_io_blockdev_write(bd: ?*const Blockdev, lba: u32, count: u32, buf: ?[*]const u8) callconv(.c) Err;
    pub extern fn ra8_io_blockdev_erase(bd: ?*const Blockdev, lba: u32, count: u32) callconv(.c) Err;
    pub extern fn ra8_io_blockdev_sync(bd: ?*const Blockdev) callconv(.c) Err;
    pub extern fn ra8_io_blockdev_get_caps(bd: ?*const Blockdev, out: ?*BlockdevCaps) callconv(.c) Err;

    pub extern fn ra8_io_vfs_open(path: ?[*:0]const u8, mode: c_int, out_file: ?*?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_io_vfs_stat(path: ?[*:0]const u8, out: ?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_io_vfs_rename(old_path: ?[*:0]const u8, new_path: ?[*:0]const u8) callconv(.c) Err;
    pub extern fn ra8_io_vfs_mkdir(path: ?[*:0]const u8) callconv(.c) Err;
    pub extern fn ra8_io_vfs_unlink(path: ?[*:0]const u8) callconv(.c) Err;
    pub extern fn ra8_io_vfs_rmdir(path: ?[*:0]const u8) callconv(.c) Err;
    pub extern fn ra8_io_vfs_listdir(
        path: ?[*:0]const u8,
        cb: ?*const fn ([*:0]const u8, u8, u64, ?*anyopaque) callconv(.c) void,
        ctx: ?*anyopaque,
    ) callconv(.c) Err;
    pub extern fn ra8_io_vfs_free_space(name: ?[*:0]const u8, out: ?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_io_vfs_dir_requirements(path: ?[*:0]const u8, out_state_bytes: ?*u32, out_state_align: ?*u8, out_max_open: ?*u16) callconv(.c) Err;
    pub extern fn ra8_io_vfs_dir_open(path: ?[*:0]const u8, directory: ?*anyopaque, workspace: ?*anyopaque, workspace_bytes: u32) callconv(.c) Err;
    pub extern fn ra8_io_vfs_dir_next(directory: ?*anyopaque, out: ?*anyopaque, out_entry: ?*bool) callconv(.c) Err;
    pub extern fn ra8_io_vfs_dir_close(directory: ?*anyopaque) callconv(.c) Err;
};

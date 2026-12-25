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

pub const BlockdevRamState = extern struct {
    storage: ?[*]u8 = null,
    block_count: u32 = 0,
    read_only: bool = false,
};

pub const StreamUartState = extern struct {
    channel: u8 = 0,
};

pub const StreamUsbcdcState = extern struct {
    ep_addr: u8 = 0,
};

pub const Timestamp = extern struct {
    year: u16 = 0,
    utc_offset_min: i16 = 0,
    fields: [6]u8 = @splat(0),
    valid: bool = false,
    utc_offset_valid: bool = false,
};

pub const VfsStat = extern struct {
    size_bytes: u64 = 0,
    created: Timestamp = .{},
    modified: Timestamp = .{},
    accessed: Timestamp = .{},
    attr: u8 = 0,
    is_directory: bool = false,
    exists: bool = false,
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

    pub extern fn ra8_io_vfs_open(path: ?[*:0]const u8, mode: u8, out_file: ?*?*anyopaque) callconv(.c) Err;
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
    pub extern fn ra8_io_vfs_init() callconv(.c) Err;
    pub extern fn ra8_io_vfs_mount(name: ?[*:0]const u8, mount: ?*anyopaque) callconv(.c) Err;

    pub extern fn ra8_io_blockdev_ram_init(
        bd: ?*Blockdev,
        state: ?*BlockdevRamState,
        storage: ?[*]u8,
        block_count: u32,
        read_only: bool,
    ) callconv(.c) Err;
    pub extern fn ra8_io_blockdev_as_fs_backend(bd: ?*const Blockdev, out: ?*anyopaque) callconv(.c) Err;

    pub extern fn ra8_io_stream_flush(s: ?*Stream) callconv(.c) Err;
    pub extern fn ra8_io_stream_uart_init(s: ?*Stream, state: ?*StreamUartState, channel: u8) callconv(.c) Err;
    pub extern fn ra8_io_stream_putc(s: ?*Stream, c: u8) callconv(.c) Err;
    pub extern fn ra8_io_stream_puts(s: ?*Stream, str: ?[*]const u8) callconv(.c) Err;
    pub extern fn ra8_io_stream_put_u32(s: ?*Stream, value: u32) callconv(.c) Err;
    pub extern fn ra8_io_stream_put_u64(s: ?*Stream, value: u64) callconv(.c) Err;
    pub extern fn ra8_io_stream_put_hex(s: ?*Stream, value: u32, min_digits: u8) callconv(.c) Err;
    pub extern fn ra8_io_stream_ram_init(s: ?*Stream, state: ?*anyopaque, buf: ?[*]u8, cap: u32) callconv(.c) Err;
    pub extern fn ra8_io_stream_ram_used(state: ?*const anyopaque, out_used: ?*u32) callconv(.c) Err;
    pub extern fn ra8_io_log_attach(s: ?*Stream) callconv(.c) Err;
    pub extern fn ra8_io_log_detach() callconv(.c) void;
    pub extern fn ra8_io_i2c_bus_bind_i3c(bus: ?*anyopaque, channel: u8) callconv(.c) Err;
    pub extern fn ra8_io_i2c_bus_bind_riic(bus: ?*anyopaque, channel: u8) callconv(.c) Err;
    pub extern fn ra8_io_i2c_bus_as_ops(bus: ?*const anyopaque, out: ?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_io_i2c_bus_transfer(bus: ?*const anyopaque, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) callconv(.c) Err;
    pub extern fn ra8_io_spi_bus_bind_spi_b(bus: ?*anyopaque, channel: u8) callconv(.c) Err;
    pub extern fn ra8_io_spi_bus_as_ops(bus: ?*const anyopaque, out: ?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_io_blockdev_sdhi_init(bd: ?*Blockdev) callconv(.c) Err;
    pub extern fn ra8_io_blockdev_sdspi_init(bd: ?*Blockdev) callconv(.c) Err;
    pub extern fn ra8_io_blockdev_usbmsc_init(bd: ?*Blockdev, state: ?*anyopaque, lun: u8) callconv(.c) Err;
    pub extern fn ra8_io_blockdev_mram_init(bd: ?*Blockdev, state: ?*anyopaque, base_addr: usize, block_count: u32, read_only: bool) callconv(.c) Err;
    pub extern fn ra8_io_blockdev_sdram_init(bd: ?*Blockdev, state: ?*anyopaque, block_count: u32) callconv(.c) Err;
    pub extern fn ra8_io_blockdev_xspi_init(bd: ?*Blockdev, state: ?*anyopaque, instance: u8, base_off: u32, block_count: u32, read_only: bool) callconv(.c) Err;
    pub extern fn ra8_io_blockdev_cache_init(bd: ?*Blockdev, state: ?*anyopaque, under: ?*const Blockdev, data: ?[*]u8, slots: ?*anyopaque, n_slots: u32) callconv(.c) Err;
    pub extern fn ra8_io_blockdev_cache_stats(state: ?*const anyopaque, out_hits: ?*u32, out_misses: ?*u32) callconv(.c) Err;
    pub extern fn ra8_io_vfs_unmount(name: ?[*:0]const u8) callconv(.c) Err;
    pub extern fn ra8_io_fsfmt_init() callconv(.c) Err;
    pub extern fn ra8_io_fsfmt_register(fmt: ?*const anyopaque) callconv(.c) Err;
    pub extern fn ra8_io_fsfmt_probe(backend: ?*const anyopaque, out: ?*?*const anyopaque) callconv(.c) Err;
    pub extern fn ra8_io_stream_usbcdc_init(s: ?*Stream, state: ?*StreamUsbcdcState, ep_addr: u8) callconv(.c) Err;

    pub extern fn ra8_vfs_compress_write(
        path: ?[*:0]const u8,
        src: ?[*]const u8,
        src_len: u32,
        scratch: ?*anyopaque,
        scratch_len: u32,
        blob_buf: ?[*]u8,
        blob_cap: u32,
        out_blob_len: ?*u32,
    ) callconv(.c) Err;
    pub extern fn ra8_vfs_compress_read(
        path: ?[*:0]const u8,
        blob_buf: ?[*]u8,
        blob_cap: u32,
        out: ?[*]u8,
        out_cap: u32,
        out_len: ?*u32,
    ) callconv(.c) Err;
};

pub const netif = struct {
    pub fn send(iface: *const Netif, frame: []const u8) Err {
        return abi.ra8_io_netif_send(iface, frame.ptr, @intCast(frame.len));
    }

    pub fn poll(iface: *const Netif, out_buf: []u8, inout_len: *u16) Err {
        return abi.ra8_io_netif_poll(iface, out_buf.ptr, inout_len);
    }
};

pub const stream = struct {
    pub fn write(s: *Stream, buf: []const u8, out_written: ?*u32) Err {
        return abi.ra8_io_stream_write(s, buf.ptr, @intCast(buf.len), out_written);
    }

    pub fn flush(s: *Stream) Err {
        return abi.ra8_io_stream_flush(s);
    }

    pub fn uartInit(s: *Stream, state: *StreamUartState, channel: u8) Err {
        return abi.ra8_io_stream_uart_init(s, state, channel);
    }

    pub fn usbcdcInit(s: *Stream, state: *StreamUsbcdcState, ep_addr: u8) Err {
        return abi.ra8_io_stream_usbcdc_init(s, state, ep_addr);
    }
};

pub const blockdev = struct {
    pub fn read(bd: *const Blockdev, lba: u32, count: u32, buf: []u8) Err {
        return abi.ra8_io_blockdev_read(bd, lba, count, buf.ptr);
    }

    pub fn write(bd: *const Blockdev, lba: u32, count: u32, buf: []const u8) Err {
        return abi.ra8_io_blockdev_write(bd, lba, count, buf.ptr);
    }

    pub fn erase(bd: *const Blockdev, lba: u32, count: u32) Err {
        return abi.ra8_io_blockdev_erase(bd, lba, count);
    }

    pub fn sync(bd: *const Blockdev) Err {
        return abi.ra8_io_blockdev_sync(bd);
    }

    pub fn getCaps(bd: *const Blockdev, out: *BlockdevCaps) Err {
        return abi.ra8_io_blockdev_get_caps(bd, out);
    }

    pub fn ramInit(bd: *Blockdev, state: *BlockdevRamState, storage: []u8, block_count: u32, read_only: bool) Err {
        return abi.ra8_io_blockdev_ram_init(bd, state, storage.ptr, block_count, read_only);
    }

    pub fn asFsBackend(bd: *const Blockdev, out: *anyopaque) Err {
        return abi.ra8_io_blockdev_as_fs_backend(bd, out);
    }
};

pub const vfs = struct {
    pub fn init() Err {
        return abi.ra8_io_vfs_init();
    }

    pub fn mount(name: [*:0]const u8, m: *anyopaque) Err {
        return abi.ra8_io_vfs_mount(name, m);
    }

    pub fn open(path: [*:0]const u8, mode: u8, out_file: *?*anyopaque) Err {
        return abi.ra8_io_vfs_open(path, mode, out_file);
    }

    pub fn stat(path: [*:0]const u8, out: *VfsStat) Err {
        return abi.ra8_io_vfs_stat(path, out);
    }

    pub fn rename(old_path: [*:0]const u8, new_path: [*:0]const u8) Err {
        return abi.ra8_io_vfs_rename(old_path, new_path);
    }

    pub fn mkdir(path: [*:0]const u8) Err {
        return abi.ra8_io_vfs_mkdir(path);
    }

    pub fn unlink(path: [*:0]const u8) Err {
        return abi.ra8_io_vfs_unlink(path);
    }

    pub fn rmdir(path: [*:0]const u8) Err {
        return abi.ra8_io_vfs_rmdir(path);
    }

    pub fn listdir(
        path: [*:0]const u8,
        cb: *const fn ([*:0]const u8, u8, u64, ?*anyopaque) callconv(.c) void,
        ctx: ?*anyopaque,
    ) Err {
        return abi.ra8_io_vfs_listdir(path, cb, ctx);
    }

    pub fn freeSpace(name: [*:0]const u8, out: *anyopaque) Err {
        return abi.ra8_io_vfs_free_space(name, out);
    }

    pub fn dirOpen(path: [*:0]const u8, directory: *anyopaque, workspace: []u8) Err {
        return abi.ra8_io_vfs_dir_open(path, directory, workspace.ptr, @intCast(workspace.len));
    }

    pub fn dirNext(directory: *anyopaque, out: *anyopaque, out_entry: *bool) Err {
        return abi.ra8_io_vfs_dir_next(directory, out, out_entry);
    }

    pub fn dirClose(directory: *anyopaque) Err {
        return abi.ra8_io_vfs_dir_close(directory);
    }
};

pub const compress = struct {
    pub fn write(path: [*:0]const u8, src: []const u8, scratch: []u8, blob_buf: []u8, out_blob_len: *u32) Err {
        return abi.ra8_vfs_compress_write(
            path,
            src.ptr,
            @intCast(src.len),
            scratch.ptr,
            @intCast(scratch.len),
            blob_buf.ptr,
            @intCast(blob_buf.len),
            out_blob_len,
        );
    }

    pub fn read(path: [*:0]const u8, blob_buf: []u8, out: []u8, out_len: *u32) Err {
        return abi.ra8_vfs_compress_read(
            path,
            blob_buf.ptr,
            @intCast(blob_buf.len),
            out.ptr,
            @intCast(out.len),
            out_len,
        );
    }
};

test "ra8_io facade exposes typed namespaces" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(netif, "send"));
    try std.testing.expect(@hasDecl(stream, "write"));
    try std.testing.expect(@hasDecl(blockdev, "read"));
    try std.testing.expect(@hasDecl(vfs, "open"));
    try std.testing.expect(@hasDecl(compress, "read"));
    try std.testing.expectEqual(@as(u16, 512), block_bytes);
}

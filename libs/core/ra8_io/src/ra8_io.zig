//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_io`: provides typed I/O namespaces,
//! `BlockDevice` / `ByteStream` / `Vfs` / `GlobalVfs` DI seams (`[]const u8`
//! paths, `Error!T` error unions), and `drv_bus_adapters`.

const std = @import("std");
const fw_if = @import("fw_if");
const fw_fs = @import("fw_fs");
const if_err = fw_if.err_mod;

pub const Err = u16;
pub const Error = if_err.Error;
pub const fromCode = if_err.fromCode;
pub const toCode = if_err.toCode;

pub const err = @import("err.zig");
pub const io_hooks = @import("io_hooks.zig");
pub const hooks = io_hooks;
pub const types = @import("ra8_io_types.zig");

comptime {
    hooks.assertPlatformReady();
}
pub const log_mod = @import("ra8_io_log.zig");
pub const stream_mod = @import("ra8_io_stream.zig");
pub const stream_ram_mod = @import("ra8_io_stream_ram.zig");
pub const stream_uart_mod = @import("ra8_io_stream_uart.zig");
pub const stream_usbcdc_mod = @import("ra8_io_stream_usbcdc.zig");
pub const stream_blockdev_mod = @import("ra8_io_stream_blockdev.zig");
pub const spi_bus_mod = @import("ra8_io_spi_bus.zig");
pub const spi_bus_spi_b_mod = @import("ra8_io_spi_bus_spi_b.zig");
pub const spi_bus_sci_spi_mod = @import("ra8_io_spi_bus_sci_spi.zig");
pub const i2c_bus_mod = @import("ra8_io_i2c_bus.zig");
pub const i2c_bus_riic_mod = @import("ra8_io_i2c_bus_riic.zig");
pub const i2c_bus_i3c_mod = @import("ra8_io_i2c_bus_i3c.zig");
pub const netif_mod = @import("ra8_io_netif.zig");
pub const netif_net_pal_mod = @import("ra8_io_netif_net_pal.zig");
pub const blockdev_mod = @import("ra8_io_blockdev.zig");
pub const blockdev_ram_mod = @import("ra8_io_blockdev_ram.zig");
pub const blockdev_sdhi_mod = @import("ra8_io_blockdev_sdhi.zig");
pub const blockdev_sdspi_mod = @import("ra8_io_blockdev_sdspi.zig");
pub const blockdev_usbmsc_mod = @import("ra8_io_blockdev_usbmsc.zig");
pub const blockdev_mram_mod = @import("ra8_io_blockdev_mram.zig");
pub const blockdev_sdram_mod = @import("blockdev_sdram.zig");
pub const blockdev_xspi_mod = @import("ra8_io_blockdev_xspi.zig");
pub const blockdev_cache_mod = @import("ra8_io_blockdev_cache.zig");
pub const blockdev_vsource_mod = @import("ra8_io_blockdev_vsource.zig");
pub const vfs_mod = @import("ra8_io_vfs.zig");
pub const vfs_namespace_mod = @import("ra8_io_vfs_namespace.zig");
pub const fsfmt_mod = @import("ra8_io_fsfmt.zig");
pub const drv_bus_adapters = @import("drv_bus_adapters.zig");

pub const block_bytes: u16 = 512;

pub const NetifIface = netif_mod.Iface;
pub const Netif = netif_mod.Bus;
pub const StreamIface = fw_if.stream.Iface;
pub const Stream = fw_if.stream.Stream;
pub const StreamRamState = stream_ram_mod.State;
pub const StreamUartState = stream_uart_mod.State;
pub const StreamUsbcdcState = stream_usbcdc_mod.State;
pub const StreamBlockdevState = stream_blockdev_mod.State;
pub const BlockdevCaps = fw_if.blockdev.Caps;
pub const BlockdevIface = fw_if.blockdev.Iface;
pub const Blockdev = fw_if.blockdev.Device;
pub const BlockdevRamState = blockdev_ram_mod.State;
pub const BlockdevMramState = blockdev_mram_mod.State;
pub const BlockdevXspiState = blockdev_xspi_mod.State;
pub const BlockdevUsbmscState = blockdev_usbmsc_mod.State;
pub const BlockdevCacheState = blockdev_cache_mod.State;
pub const BlockdevCacheSlot = blockdev_cache_mod.Slot;
pub const BlockdevVsourceCtx = blockdev_vsource_mod.Ctx;
pub const Fsfmt = fsfmt_mod.Format;
pub const FsfmtOps = fsfmt_mod.Ops;
pub const FsfmtCaps = fsfmt_mod.Caps;
pub const Timestamp = fw_fs.Timestamp;
pub const VfsStat = vfs_namespace_mod.VfsStat;
pub const VfsCaps = vfs_namespace_mod.Caps;
pub const VfsDir = vfs_namespace_mod.Dir;
pub const VfsFile = vfs_mod.File;
pub const ListdirCb = vfs_namespace_mod.ListdirCb;
pub const I2cBus = types.i2c.Bus;
pub const I2cBusOps = types.i2c.BusOps;
pub const SpiBus = types.spi.Bus;
pub const SpiBusOps = types.spi.BusOps;

pub const log = log_mod;
pub const stream_ram = stream_ram_mod;
pub const stream_uart = stream_uart_mod;
pub const stream_usbcdc = stream_usbcdc_mod;
pub const stream_blockdev = stream_blockdev_mod;
pub const spi_bus = spi_bus_mod;
pub const spi_bus_spi_b = spi_bus_spi_b_mod;
pub const spi_bus_sci_spi = spi_bus_sci_spi_mod;
pub const i2c_bus = i2c_bus_mod;
pub const i2c_bus_riic = i2c_bus_riic_mod;
pub const i2c_bus_i3c = i2c_bus_i3c_mod;
pub const netif_net_pal = netif_net_pal_mod;
pub const blockdev_ram = blockdev_ram_mod;
pub const blockdev_sdhi = blockdev_sdhi_mod;
pub const blockdev_sdspi = blockdev_sdspi_mod;
pub const blockdev_usbmsc = blockdev_usbmsc_mod;
pub const blockdev_mram = blockdev_mram_mod;
pub const blockdev_sdram = blockdev_sdram_mod;
pub const blockdev_xspi = blockdev_xspi_mod;
pub const blockdev_cache = blockdev_cache_mod;
pub const blockdev_vsource = blockdev_vsource_mod;
pub const vfs_namespace = vfs_namespace_mod;
pub const fsfmt = fsfmt_mod;

pub const netif = struct {
    pub const Iface = netif_mod.Iface;
    pub const Bus = netif_mod.Bus;

    pub fn bind(n: *Netif, iface: *const NetifIface, ctx: ?*anyopaque) Err {
        n.* = .{ .iface = iface, .ctx = ctx };
        return err.ok;
    }

    pub fn bindNetPal(n: *Netif) Err {
        return netif_net_pal_mod.ra8_io_netif_bind_net_pal(n);
    }

    pub fn send(iface: *const Netif, frame: []const u8) Err {
        return netif_mod.ra8_io_netif_send(iface, frame.ptr, @intCast(frame.len));
    }

    pub fn poll(iface: *const Netif, out_buf: []u8, inout_len: *u16) Err {
        return netif_mod.ra8_io_netif_poll(iface, out_buf.ptr, inout_len);
    }
};

pub const stream = struct {
    pub const Iface = StreamIface;
    pub const Stream = @This().StreamType;
    const StreamType = fw_if.stream.Stream;
    pub const WriteFn = fw_if.stream.WriteFn;
    pub const FlushFn = fw_if.stream.FlushFn;
    pub const ra8_io_stream_bind = stream_mod.ra8_io_stream_bind;
    pub const ra8_io_stream_write = stream_mod.ra8_io_stream_write;
    pub const ra8_io_stream_flush = stream_mod.ra8_io_stream_flush;
    pub const ra8_io_stream_putc = stream_mod.ra8_io_stream_putc;
    pub const ra8_io_stream_puts = stream_mod.ra8_io_stream_puts;
    pub const ra8_io_stream_put_u32 = stream_mod.ra8_io_stream_put_u32;
    pub const ra8_io_stream_put_u64 = stream_mod.ra8_io_stream_put_u64;
    pub const ra8_io_stream_put_hex = stream_mod.ra8_io_stream_put_hex;
    pub const puts_max = stream_mod.puts_max;
    pub const hex_max_digits = stream_mod.hex_max_digits;

    pub fn bind(s: *StreamType, iface: *const StreamIface, ctx: ?*anyopaque) Err {
        return stream_mod.ra8_io_stream_bind(s, iface, ctx);
    }

    pub fn write(s: ?*StreamType, buf: ?[*]const u8, len: u32, out_written: ?*u32) Err {
        return stream_mod.ra8_io_stream_write(s, buf, len, out_written);
    }

    pub fn writeSlice(s: *StreamType, buf: []const u8, out_written: ?*u32) Err {
        return stream_mod.ra8_io_stream_write(s, buf.ptr, @intCast(buf.len), out_written);
    }

    pub fn flush(s: ?*StreamType) Err {
        return stream_mod.ra8_io_stream_flush(s);
    }

    pub fn putc(s: ?*StreamType, c: u8) Err {
        return stream_mod.ra8_io_stream_putc(s, c);
    }

    pub fn puts(s: ?*StreamType, text: []const u8) Err {
        return stream_mod.ra8_io_stream_write(s, text.ptr, @intCast(text.len), null);
    }

    pub fn putU32(s: ?*StreamType, value: u32) Err {
        return stream_mod.ra8_io_stream_put_u32(s, value);
    }

    pub fn putU64(s: ?*StreamType, value: u64) Err {
        return stream_mod.ra8_io_stream_put_u64(s, value);
    }

    pub fn putHex(s: ?*StreamType, value: u32, min_digits: u8) Err {
        return stream_mod.ra8_io_stream_put_hex(s, value, min_digits);
    }

    pub fn ramInit(s: *StreamType, state: *stream_ram_mod.State, buf: []u8) Err {
        return stream_ram_mod.ra8_io_stream_ram_init(s, state, buf.ptr, @intCast(buf.len));
    }

    pub fn ramUsed(state: *const stream_ram_mod.State, out_used: *u32) Err {
        return stream_ram_mod.ra8_io_stream_ram_used(state, out_used);
    }

    pub fn uartInit(s: *StreamType, state: *StreamUartState, channel: u8) Err {
        return stream_uart_mod.ra8_io_stream_uart_init(s, state, channel);
    }

    pub fn usbcdcInit(s: *StreamType, state: *StreamUsbcdcState, ep_addr: u8) Err {
        return stream_usbcdc_mod.ra8_io_stream_usbcdc_init(s, state, ep_addr);
    }

    pub fn blockdevInit(
        s: *StreamType,
        state: *stream_blockdev_mod.State,
        bd: *const Blockdev,
        start_lba: u32,
        block_count: u32,
    ) Err {
        return stream_blockdev_mod.ra8_io_stream_blockdev_init(s, state, bd, start_lba, block_count);
    }
};

pub const blockdev = struct {
    pub const Caps = BlockdevCaps;
    pub const Iface = BlockdevIface;
    pub const Device = Blockdev;
    pub const FsBackend = blockdev_mod.FsBackend;
    pub const ok = blockdev_mod.ok;
    pub const err_not_supported = blockdev_mod.err_not_supported;
    pub const err_not_initialized = blockdev_mod.err_not_initialized;
    pub const err_out_of_range = blockdev_mod.err_out_of_range;
    pub const err_null_ptr = blockdev_mod.err_null_ptr;

    pub const read = blockdev_mod.ra8_io_blockdev_read;
    pub const write = blockdev_mod.ra8_io_blockdev_write;
    pub const erase = blockdev_mod.ra8_io_blockdev_erase;
    pub const sync = blockdev_mod.ra8_io_blockdev_sync;
    pub const getCaps = blockdev_mod.ra8_io_blockdev_get_caps;
    pub const asFsBackend = blockdev_mod.ra8_io_blockdev_as_fs_backend;
    pub const ra8_io_blockdev_read = blockdev_mod.ra8_io_blockdev_read;
    pub const ra8_io_blockdev_write = blockdev_mod.ra8_io_blockdev_write;
    pub const ra8_io_blockdev_erase = blockdev_mod.ra8_io_blockdev_erase;
    pub const ra8_io_blockdev_sync = blockdev_mod.ra8_io_blockdev_sync;
    pub const ra8_io_blockdev_get_caps = blockdev_mod.ra8_io_blockdev_get_caps;
    pub const ra8_io_blockdev_as_fs_backend = blockdev_mod.ra8_io_blockdev_as_fs_backend;

    pub fn ramInit(bd: *Blockdev, state: *BlockdevRamState, storage: []u8, block_count: u32, read_only: bool) Err {
        return blockdev_ram_mod.ra8_io_blockdev_ram_init(bd, state, storage.ptr, block_count, read_only);
    }
};

pub const vfs = struct {
    pub const FsMount = vfs_mod.FsMount;
    pub const File = vfs_mod.File;
    pub const Caps = vfs_namespace_mod.Caps;
    pub const Format = vfs_namespace_mod.Format;
    pub const Slot = vfs_namespace_mod.Slot;
    pub const Dir = vfs_namespace_mod.Dir;
    pub const max_mounts = vfs_mod.max_mounts;
    pub const max_files = vfs_mod.max_files;
    pub const name_max = vfs_mod.name_max;
    pub const ra8_io_vfs_init = vfs_mod.ra8_io_vfs_init;
    pub const ra8_io_vfs_mount = vfs_mod.ra8_io_vfs_mount;
    pub const ra8_io_vfs_init_slot_test = vfs_mod.ra8_io_vfs_init_slot_test;
    pub const ra8_io_vfs_mount_auto = vfs_mod.ra8_io_vfs_mount_auto;
    pub const ra8_io_vfs_file_open = vfs_mod.ra8_io_vfs_file_open;
    pub const ra8_io_vfs_file_close = vfs_mod.ra8_io_vfs_file_close;
    pub const ra8_io_vfs_file_read = vfs_mod.ra8_io_vfs_file_read;
    pub const ra8_io_vfs_file_write = vfs_mod.ra8_io_vfs_file_write;
    pub const ra8_io_vfs_file_seek = vfs_mod.ra8_io_vfs_file_seek;
    pub const ra8_io_vfs_file_tell = vfs_mod.ra8_io_vfs_file_tell;
    pub const ra8_io_vfs_file_size = vfs_mod.ra8_io_vfs_file_size;
    pub const ra8_io_vfs_file_sync = vfs_mod.ra8_io_vfs_file_sync;
    pub const ra8_io_vfs_get_caps = vfs_mod.ra8_io_vfs_get_caps;
    pub const ra8_io_vfs_unmount = vfs_mod.ra8_io_vfs_unmount;
    pub const ra8_io_vfs_open = vfs_mod.ra8_io_vfs_open;
    pub const ra8_io_vfs_stat = vfs_namespace_mod.ra8_io_vfs_stat;
    pub const ra8_io_vfs_rename = vfs_namespace_mod.ra8_io_vfs_rename;
    pub const ra8_io_vfs_mkdir = vfs_namespace_mod.ra8_io_vfs_mkdir;
    pub const ra8_io_vfs_unlink = vfs_namespace_mod.ra8_io_vfs_unlink;
    pub const ra8_io_vfs_rmdir = vfs_namespace_mod.ra8_io_vfs_rmdir;
    pub const ra8_io_vfs_listdir = vfs_namespace_mod.ra8_io_vfs_listdir;
    pub const ra8_io_vfs_free_space = vfs_mod.ra8_io_vfs_free_space;
    pub const ra8_io_vfs_dir_requirements = vfs_namespace_mod.ra8_io_vfs_dir_requirements;
    pub const ra8_io_vfs_dir_open = vfs_namespace_mod.ra8_io_vfs_dir_open;
    pub const ra8_io_vfs_dir_next = vfs_namespace_mod.ra8_io_vfs_dir_next;
    pub const ra8_io_vfs_dir_close = vfs_namespace_mod.ra8_io_vfs_dir_close;

    pub const init = vfs_mod.ra8_io_vfs_init;
    pub const mount = vfs_mod.ra8_io_vfs_mount;
    pub const mountAuto = vfs_mod.ra8_io_vfs_mount_auto;
    pub const unmount = vfs_mod.ra8_io_vfs_unmount;
    pub const open = vfs_mod.ra8_io_vfs_open;
    pub const stat = vfs_namespace_mod.ra8_io_vfs_stat;
    pub const rename = vfs_namespace_mod.ra8_io_vfs_rename;
    pub const mkdir = vfs_namespace_mod.ra8_io_vfs_mkdir;
    pub const unlink = vfs_namespace_mod.ra8_io_vfs_unlink;
    pub const rmdir = vfs_namespace_mod.ra8_io_vfs_rmdir;
    pub const listdir = vfs_namespace_mod.ra8_io_vfs_listdir;
    pub const freeSpace = vfs_mod.ra8_io_vfs_free_space;
    pub const dirRequirements = vfs_namespace_mod.ra8_io_vfs_dir_requirements;
    pub const dirOpen = vfs_namespace_mod.ra8_io_vfs_dir_open;
    pub const dirNext = vfs_namespace_mod.ra8_io_vfs_dir_next;
    pub const dirClose = vfs_namespace_mod.ra8_io_vfs_dir_close;
    pub const fileOpen = vfs_mod.ra8_io_vfs_file_open;
    pub const fileClose = vfs_mod.ra8_io_vfs_file_close;
    pub const fileRead = vfs_mod.ra8_io_vfs_file_read;
    pub const fileWrite = vfs_mod.ra8_io_vfs_file_write;
    pub const fileSeek = vfs_mod.ra8_io_vfs_file_seek;
    pub const fileTell = vfs_mod.ra8_io_vfs_file_tell;
    pub const fileSize = vfs_mod.ra8_io_vfs_file_size;
    pub const fileSync = vfs_mod.ra8_io_vfs_file_sync;
    pub const getCaps = vfs_mod.ra8_io_vfs_get_caps;
};

pub const compress = struct {
    pub fn write(path: []const u8, src: []const u8, scratch: []u8, blob_buf: []u8, out_blob_len: *u32) Err {
        return io_hooks.vfs_compress.write(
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

    pub fn read(path: []const u8, blob_buf: []u8, out: []u8, out_len: *u32) Err {
        return io_hooks.vfs_compress.read(
            path,
            blob_buf.ptr,
            @intCast(blob_buf.len),
            out.ptr,
            @intCast(out.len),
            out_len,
        );
    }
};

pub const OpenMode = enum(u8) {
    read = 0,
    write = 1,
    append = 2,
};

/// Idiomatic Zig vtable DI seam for block storage devices.
pub const BlockDevice = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        read: *const fn (ctx: *anyopaque, lba: u32, count: u32, dst: []u8) Error!void,
        write: *const fn (ctx: *anyopaque, lba: u32, count: u32, src: []const u8) Error!void,
        erase: ?*const fn (ctx: *anyopaque, lba: u32, count: u32) Error!void = null,
        getCaps: *const fn (ctx: *anyopaque) Error!BlockdevCaps,
        sync: ?*const fn (ctx: *anyopaque) Error!void = null,
    };

    pub fn init(pointer: anytype) BlockDevice {
        const Ptr = @TypeOf(pointer);
        const info = @typeInfo(Ptr);
        if (info != .pointer or info.pointer.size != .one) {
            @compileError("BlockDevice.init expects a single-item pointer");
        }
        const T = info.pointer.child;
        const Impl = struct {
            fn readFn(ctx: *anyopaque, lba: u32, count: u32, dst: []u8) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.read(lba, count, dst);
            }
            fn writeFn(ctx: *anyopaque, lba: u32, count: u32, src: []const u8) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.write(lba, count, src);
            }
            fn eraseFn(ctx: *anyopaque, lba: u32, count: u32) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.erase(lba, count);
            }
            fn getCapsFn(ctx: *anyopaque) Error!BlockdevCaps {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.getCaps();
            }
            fn syncFn(ctx: *anyopaque) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.sync();
            }
            const vtable: VTable = .{
                .read = readFn,
                .write = writeFn,
                .erase = if (@hasDecl(T, "erase")) eraseFn else null,
                .getCaps = getCapsFn,
                .sync = if (@hasDecl(T, "sync")) syncFn else null,
            };
        };
        return .{
            .ptr = @ptrCast(@constCast(pointer)),
            .vtable = &Impl.vtable,
        };
    }

    pub fn fromDevice(bd: *const Blockdev) Error!BlockDevice {
        if (bd.iface == null) return error.NotInitialized;
        const Bridge = struct {
            fn readFn(ctx: *anyopaque, lba: u32, count: u32, dst: []u8) Error!void {
                const dev: *const Blockdev = @ptrCast(@alignCast(ctx));
                return fromCode(blockdev_mod.ra8_io_blockdev_read(dev, lba, count, dst.ptr));
            }
            fn writeFn(ctx: *anyopaque, lba: u32, count: u32, src: []const u8) Error!void {
                const dev: *const Blockdev = @ptrCast(@alignCast(ctx));
                return fromCode(blockdev_mod.ra8_io_blockdev_write(dev, lba, count, src.ptr));
            }
            fn eraseFn(ctx: *anyopaque, lba: u32, count: u32) Error!void {
                const dev: *const Blockdev = @ptrCast(@alignCast(ctx));
                return fromCode(blockdev_mod.ra8_io_blockdev_erase(dev, lba, count));
            }
            fn getCapsFn(ctx: *anyopaque) Error!BlockdevCaps {
                const dev: *const Blockdev = @ptrCast(@alignCast(ctx));
                var caps: BlockdevCaps = .{};
                try fromCode(blockdev_mod.ra8_io_blockdev_get_caps(dev, &caps));
                return caps;
            }
            fn syncFn(ctx: *anyopaque) Error!void {
                const dev: *const Blockdev = @ptrCast(@alignCast(ctx));
                return fromCode(blockdev_mod.ra8_io_blockdev_sync(dev));
            }
            const vtable: VTable = .{
                .read = readFn,
                .write = writeFn,
                .erase = eraseFn,
                .getCaps = getCapsFn,
                .sync = syncFn,
            };
        };
        return .{
            .ptr = @ptrCast(@constCast(bd)),
            .vtable = &Bridge.vtable,
        };
    }

    pub fn readBlocks(self: BlockDevice, lba: u32, count: u32, dst: []u8) Error!void {
        return self.vtable.read(self.ptr, lba, count, dst);
    }
    pub fn writeBlocks(self: BlockDevice, lba: u32, count: u32, src: []const u8) Error!void {
        return self.vtable.write(self.ptr, lba, count, src);
    }
    pub fn eraseBlocks(self: BlockDevice, lba: u32, count: u32) Error!void {
        const op = self.vtable.erase orelse return error.NotSupported;
        return op(self.ptr, lba, count);
    }
    pub fn getCaps(self: BlockDevice) Error!BlockdevCaps {
        return self.vtable.getCaps(self.ptr);
    }
    pub fn syncDevice(self: BlockDevice) Error!void {
        const op = self.vtable.sync orelse return;
        return op(self.ptr);
    }
};

/// Idiomatic Zig vtable DI seam for byte streams.
pub const ByteStream = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        write: *const fn (ctx: *anyopaque, data: []const u8) Error!usize,
        flush: ?*const fn (ctx: *anyopaque) Error!void = null,
    };

    pub fn init(pointer: anytype) ByteStream {
        const Ptr = @TypeOf(pointer);
        const info = @typeInfo(Ptr);
        if (info != .pointer or info.pointer.size != .one) {
            @compileError("ByteStream.init expects a single-item pointer");
        }
        const T = info.pointer.child;
        const Impl = struct {
            fn writeFn(ctx: *anyopaque, data: []const u8) Error!usize {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.write(data);
            }
            fn flushFn(ctx: *anyopaque) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.flush();
            }
            const vtable: VTable = .{
                .write = writeFn,
                .flush = if (@hasDecl(T, "flush")) flushFn else null,
            };
        };
        return .{
            .ptr = @ptrCast(@constCast(pointer)),
            .vtable = &Impl.vtable,
        };
    }

    pub fn write(self: ByteStream, data: []const u8) Error!usize {
        return self.vtable.write(self.ptr, data);
    }
    pub fn writeAll(self: ByteStream, data: []const u8) Error!void {
        var sent: usize = 0;
        while (sent < data.len) {
            const n = try self.write(data[sent..]);
            if (n == 0) return error.HwError;
            sent += n;
        }
    }
    pub fn flush(self: ByteStream) Error!void {
        const op = self.vtable.flush orelse return;
        return op(self.ptr);
    }
};

/// Idiomatic Zig vtable DI seam for VFS operations (`[]const u8` paths, `!T`).
pub const Vfs = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        open: *const fn (ctx: *anyopaque, path: []const u8, mode: OpenMode) Error!*anyopaque,
        stat: *const fn (ctx: *anyopaque, path: []const u8) Error!VfsStat,
        mkdir: ?*const fn (ctx: *anyopaque, path: []const u8) Error!void = null,
        unlink: ?*const fn (ctx: *anyopaque, path: []const u8) Error!void = null,
        rmdir: ?*const fn (ctx: *anyopaque, path: []const u8) Error!void = null,
        rename: ?*const fn (ctx: *anyopaque, old_path: []const u8, new_path: []const u8) Error!void = null,
    };

    pub fn init(pointer: anytype) Vfs {
        const Ptr = @TypeOf(pointer);
        const info = @typeInfo(Ptr);
        if (info != .pointer or info.pointer.size != .one) {
            @compileError("Vfs.init expects a single-item pointer");
        }
        const T = info.pointer.child;
        const Impl = struct {
            fn openFn(ctx: *anyopaque, path: []const u8, mode: OpenMode) Error!*anyopaque {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.open(path, mode);
            }
            fn statFn(ctx: *anyopaque, path: []const u8) Error!VfsStat {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.stat(path);
            }
            fn mkdirFn(ctx: *anyopaque, path: []const u8) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.mkdir(path);
            }
            fn unlinkFn(ctx: *anyopaque, path: []const u8) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.unlink(path);
            }
            fn rmdirFn(ctx: *anyopaque, path: []const u8) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.rmdir(path);
            }
            fn renameFn(ctx: *anyopaque, old_path: []const u8, new_path: []const u8) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.rename(old_path, new_path);
            }
            const vtable: VTable = .{
                .open = openFn,
                .stat = statFn,
                .mkdir = if (@hasDecl(T, "mkdir")) mkdirFn else null,
                .unlink = if (@hasDecl(T, "unlink")) unlinkFn else null,
                .rmdir = if (@hasDecl(T, "rmdir")) rmdirFn else null,
                .rename = if (@hasDecl(T, "rename")) renameFn else null,
            };
        };
        return .{
            .ptr = @ptrCast(@constCast(pointer)),
            .vtable = &Impl.vtable,
        };
    }

    pub fn open(self: Vfs, path: []const u8, mode: OpenMode) Error!*anyopaque {
        return self.vtable.open(self.ptr, path, mode);
    }
    pub fn stat(self: Vfs, path: []const u8) Error!VfsStat {
        return self.vtable.stat(self.ptr, path);
    }
    pub fn mkdir(self: Vfs, path: []const u8) Error!void {
        const op = self.vtable.mkdir orelse return error.NotSupported;
        return op(self.ptr, path);
    }
    pub fn unlink(self: Vfs, path: []const u8) Error!void {
        const op = self.vtable.unlink orelse return error.NotSupported;
        return op(self.ptr, path);
    }
    pub fn rmdir(self: Vfs, path: []const u8) Error!void {
        const op = self.vtable.rmdir orelse return error.NotSupported;
        return op(self.ptr, path);
    }
    pub fn rename(self: Vfs, old_path: []const u8, new_path: []const u8) Error!void {
        const op = self.vtable.rename orelse return error.NotSupported;
        return op(self.ptr, old_path, new_path);
    }
};

/// Default `Vfs` implementation backed by the global `ra8_io_vfs` mount table.
pub const GlobalVfs = struct {
    pub fn open(_: *@This(), path: []const u8, mode: OpenMode) Error!*anyopaque {
        var f: ?*anyopaque = null;
        try fromCode(vfs_mod.ra8_io_vfs_open(path, @backingInt(mode), &f));
        return f orelse error.InvalidState;
    }
    pub fn stat(_: *@This(), path: []const u8) Error!VfsStat {
        var st: VfsStat = .{};
        try fromCode(vfs_namespace_mod.ra8_io_vfs_stat(path, &st));
        return st;
    }
    pub fn mkdir(_: *@This(), path: []const u8) Error!void {
        return fromCode(vfs_namespace_mod.ra8_io_vfs_mkdir(path));
    }
    pub fn unlink(_: *@This(), path: []const u8) Error!void {
        return fromCode(vfs_namespace_mod.ra8_io_vfs_unlink(path));
    }
    pub fn rmdir(_: *@This(), path: []const u8) Error!void {
        return fromCode(vfs_namespace_mod.ra8_io_vfs_rmdir(path));
    }
    pub fn rename(_: *@This(), old_path: []const u8, new_path: []const u8) Error!void {
        return fromCode(vfs_namespace_mod.ra8_io_vfs_rename(old_path, new_path));
    }
};

test "ra8_io facade exposes typed namespaces" {
    try std.testing.expect(@hasDecl(netif, "send"));
    try std.testing.expect(@hasDecl(stream, "write"));
    try std.testing.expect(@hasDecl(blockdev, "read"));
    try std.testing.expect(@hasDecl(vfs, "open"));
    try std.testing.expect(@hasDecl(compress, "read"));
    try std.testing.expectEqual(@as(u16, 512), block_bytes);
}

test "ra8_io Zig vtable DI seams (BlockDevice, ByteStream, Vfs) with comptime fakes" {
    const FakeDisk = struct {
        data: [block_bytes]u8 = @splat(0),
        pub fn read(self: *@This(), lba: u32, count: u32, dst: []u8) Error!void {
            if (lba != 0 or count != 1 or dst.len < block_bytes) return error.OutOfRange;
            @memcpy(dst[0..block_bytes], &self.data);
        }
        pub fn write(self: *@This(), lba: u32, count: u32, src: []const u8) Error!void {
            if (lba != 0 or count != 1 or src.len < block_bytes) return error.OutOfRange;
            @memcpy(&self.data, src[0..block_bytes]);
        }
        pub fn getCaps(_: *@This()) Error!BlockdevCaps {
            return .{ .block_count = 1, .logical_block_bytes = block_bytes };
        }
    };
    var disk: FakeDisk = .{};
    const bd = BlockDevice.init(&disk);
    var blk: [block_bytes]u8 = @splat(0x3C);
    var out_blk: [block_bytes]u8 = @splat(0);
    try bd.writeBlocks(0, 1, &blk);
    try bd.readBlocks(0, 1, &out_blk);
    try std.testing.expectEqualSlices(u8, &blk, &out_blk);
    try std.testing.expectError(error.NotSupported, bd.eraseBlocks(0, 1));
    try bd.syncDevice();

    const FakeSink = struct {
        buf: [32]u8 = @splat(0),
        len: usize = 0,
        pub fn write(self: *@This(), data: []const u8) Error!usize {
            const n = @min(self.buf.len - self.len, data.len);
            @memcpy(self.buf[self.len .. self.len + n], data[0..n]);
            self.len += n;
            return n;
        }
    };
    var sink: FakeSink = .{};
    const st = ByteStream.init(&sink);
    try st.writeAll("ra8_io");
    try st.flush();
    try std.testing.expectEqualStrings("ra8_io", sink.buf[0..sink.len]);

    const FakeVfs = struct {
        token: u8 = 7,
        mkdir_count: u32 = 0,
        pub fn open(self: *@This(), path: []const u8, _: OpenMode) Error!*anyopaque {
            if (!std.mem.eql(u8, path, "ram:/ok")) return error.NotFound;
            return @ptrCast(&self.token);
        }
        pub fn stat(_: *@This(), path: []const u8) Error!VfsStat {
            if (!std.mem.eql(u8, path, "ram:/ok")) return error.NotFound;
            return .{ .size_bytes = 42, .exists = true };
        }
        pub fn mkdir(self: *@This(), _: []const u8) Error!void {
            self.mkdir_count += 1;
        }
    };
    var fv: FakeVfs = .{};
    const v = Vfs.init(&fv);
    _ = try v.open("ram:/ok", .read);
    const info = try v.stat("ram:/ok");
    try std.testing.expectEqual(@as(u64, 42), info.size_bytes);
    try v.mkdir("ram:/sub");
    try std.testing.expectEqual(@as(u32, 1), fv.mkdir_count);
    try std.testing.expectError(error.NotSupported, v.unlink("ram:/ok"));
}

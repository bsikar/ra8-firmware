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

pub const Stream = stream_mod.Stream;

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
    iface: ?*const BlockdevIface = null,
    ctx: ?*anyopaque = null,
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

pub const hooks = @import("io_hooks.zig");
pub const log_mod = @import("ra8_io_log.zig");
pub const stream_mod = @import("ra8_io_stream.zig");
pub const stream_ram_mod = @import("ra8_io_stream_ram.zig");
pub const stream_uart_mod = @import("ra8_io_stream_uart.zig");
pub const stream_usbcdc_mod = @import("ra8_io_stream_usbcdc.zig");
pub const stream_blockdev_mod = @import("ra8_io_stream_blockdev.zig");
pub const spi_bus_mod = @import("ra8_io_spi_bus.zig");
pub const spi_bus_spi_b_mod = @import("ra8_io_spi_bus_spi_b.zig");
pub const spi_bus_spi_b = spi_bus_spi_b_mod;
pub const spi_bus_sci_spi_mod = @import("ra8_io_spi_bus_sci_spi.zig");
pub const spi_bus_sci_spi = spi_bus_sci_spi_mod;
pub const i2c_bus_mod = @import("ra8_io_i2c_bus.zig");
pub const i2c_bus_riic_mod = @import("ra8_io_i2c_bus_riic.zig");
pub const i2c_bus_riic = i2c_bus_riic_mod;
pub const i2c_bus_i3c_mod = @import("ra8_io_i2c_bus_i3c.zig");
pub const i2c_bus_i3c = i2c_bus_i3c_mod;
pub const netif_mod = @import("ra8_io_netif.zig");
pub const netif_net_pal_mod = @import("ra8_io_netif_net_pal.zig");
pub const netif_c6link_mod = @import("ra8_io_netif_c6link.zig");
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
pub const log = log_mod;
pub const stream_ram = stream_ram_mod;
pub const stream_uart = stream_uart_mod;
pub const stream_usbcdc = stream_usbcdc_mod;
pub const stream_blockdev = stream_blockdev_mod;
pub const spi_bus = spi_bus_mod;
pub const i2c_bus = i2c_bus_mod;
pub const netif_net_pal = netif_net_pal_mod;
pub const netif_c6link = netif_c6link_mod;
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

/// Direct pure-Zig bindings preserving the `ra8_io.abi.*` surface without any
/// link-time extern declarations.
pub const abi = struct {
    pub fn ra8_io_spi_bus_bind_sci_spi(bus: ?*anyopaque, channel: u8) Err {
        return @import("ra8_io_spi_bus_sci_spi.zig").ra8_io_spi_bus_bind_sci_spi(@ptrCast(@alignCast(bus)), channel);
    }
    pub fn ra8_io_spi_bus_write_read(bus: ?*const anyopaque, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, width: u8) Err {
        return @import("ra8_io_spi_bus.zig").ra8_io_spi_bus_write_read(@ptrCast(@alignCast(bus)), tx, rx, len, width);
    }
    pub fn ra8_io_netif_send(n: ?*const Netif, frame: ?[*]const u8, len: u16) Err {
        return netif_mod.ra8_io_netif_send(@ptrCast(n), frame, len);
    }
    pub fn ra8_io_netif_poll(n: ?*const Netif, out_buf: ?[*]u8, inout_len: ?*u16) Err {
        return netif_mod.ra8_io_netif_poll(@ptrCast(n), out_buf, inout_len);
    }

    pub fn ra8_io_stream_bind(s: ?*anyopaque, iface: ?*const anyopaque, context: ?*anyopaque) Err {
        return stream_mod.ra8_io_stream_bind(@ptrCast(@alignCast(s)), @ptrCast(@alignCast(iface)), context);
    }
    pub fn ra8_io_stream_write(s: ?*anyopaque, buf: ?[*]const u8, len: u32, out_written: ?*u32) Err {
        return stream_mod.ra8_io_stream_write(@ptrCast(@alignCast(s)), buf, len, out_written);
    }

    pub fn ra8_io_blockdev_read(bd: ?*const Blockdev, lba: u32, count: u32, buf: ?[*]u8) Err {
        return blockdev_mod.ra8_io_blockdev_read(@ptrCast(bd), lba, count, buf);
    }
    pub fn ra8_io_blockdev_write(bd: ?*const Blockdev, lba: u32, count: u32, buf: ?[*]const u8) Err {
        return blockdev_mod.ra8_io_blockdev_write(@ptrCast(bd), lba, count, buf);
    }
    pub fn ra8_io_blockdev_erase(bd: ?*const Blockdev, lba: u32, count: u32) Err {
        return blockdev_mod.ra8_io_blockdev_erase(@ptrCast(bd), lba, count);
    }
    pub fn ra8_io_blockdev_sync(bd: ?*const Blockdev) Err {
        return blockdev_mod.ra8_io_blockdev_sync(@ptrCast(bd));
    }
    pub fn ra8_io_blockdev_get_caps(bd: ?*const Blockdev, out: ?*BlockdevCaps) Err {
        return blockdev_mod.ra8_io_blockdev_get_caps(@ptrCast(bd), @ptrCast(out));
    }

    pub fn ra8_io_vfs_open(path: ?[*:0]const u8, mode: u8, out_file: ?*?*anyopaque) Err {
        return vfs_mod.ra8_io_vfs_open(path, mode, out_file);
    }
    pub fn ra8_io_vfs_stat(path: ?[*:0]const u8, out: ?*anyopaque) Err {
        return vfs_namespace_mod.ra8_io_vfs_stat(path, @ptrCast(@alignCast(out)));
    }
    pub fn ra8_io_vfs_rename(old_path: ?[*:0]const u8, new_path: ?[*:0]const u8) Err {
        return vfs_namespace_mod.ra8_io_vfs_rename(old_path, new_path);
    }
    pub fn ra8_io_vfs_mkdir(path: ?[*:0]const u8) Err {
        return vfs_namespace_mod.ra8_io_vfs_mkdir(path);
    }
    pub fn ra8_io_vfs_unlink(path: ?[*:0]const u8) Err {
        return vfs_namespace_mod.ra8_io_vfs_unlink(path);
    }
    pub fn ra8_io_vfs_rmdir(path: ?[*:0]const u8) Err {
        return vfs_namespace_mod.ra8_io_vfs_rmdir(path);
    }
    pub fn ra8_io_vfs_listdir(
        path: ?[*:0]const u8,
        cb: ?*const fn ([*:0]const u8, u8, u64, ?*anyopaque) callconv(.c) void,
        ctx: ?*anyopaque,
    ) Err {
        return vfs_namespace_mod.ra8_io_vfs_listdir(path, @ptrCast(cb), ctx);
    }
    pub fn ra8_io_vfs_free_space(name: ?[*:0]const u8, out: ?*anyopaque) Err {
        return vfs_mod.ra8_io_vfs_free_space(name, out);
    }
    pub fn ra8_io_vfs_dir_requirements(path: ?[*:0]const u8, out_state_bytes: ?*u32, out_state_align: ?*u8, out_max_open: ?*u16) Err {
        return vfs_namespace_mod.ra8_io_vfs_dir_requirements(path, out_state_bytes, out_state_align, out_max_open);
    }
    pub fn ra8_io_vfs_dir_open(path: ?[*:0]const u8, directory: ?*anyopaque, workspace: ?*anyopaque, workspace_bytes: u32) Err {
        return vfs_namespace_mod.ra8_io_vfs_dir_open(path, @ptrCast(@alignCast(directory)), workspace, workspace_bytes);
    }
    pub fn ra8_io_vfs_dir_next(directory: ?*anyopaque, out: ?*anyopaque, out_entry: ?*bool) Err {
        return vfs_namespace_mod.ra8_io_vfs_dir_next(@ptrCast(@alignCast(directory)), out, out_entry);
    }
    pub fn ra8_io_vfs_dir_close(directory: ?*anyopaque) Err {
        return vfs_namespace_mod.ra8_io_vfs_dir_close(@ptrCast(@alignCast(directory)));
    }
    pub fn ra8_io_vfs_init() Err {
        return vfs_mod.ra8_io_vfs_init();
    }
    pub fn ra8_io_vfs_mount(name: ?[*:0]const u8, mount: ?*anyopaque) Err {
        return vfs_mod.ra8_io_vfs_mount(name, @ptrCast(@alignCast(mount)));
    }

    pub fn ra8_io_blockdev_ram_init(
        bd: ?*Blockdev,
        state: ?*BlockdevRamState,
        storage: ?[*]u8,
        block_count: u32,
        read_only: bool,
    ) Err {
        return blockdev_ram_mod.ra8_io_blockdev_ram_init(@ptrCast(bd), @ptrCast(state), storage, block_count, read_only);
    }
    pub fn ra8_io_blockdev_as_fs_backend(bd: ?*const Blockdev, out: ?*anyopaque) Err {
        return blockdev_mod.ra8_io_blockdev_as_fs_backend(@ptrCast(bd), @ptrCast(@alignCast(out)));
    }

    pub fn ra8_io_stream_flush(s: ?*Stream) Err {
        return stream_mod.ra8_io_stream_flush(@ptrCast(s));
    }
    pub fn ra8_io_stream_uart_init(s: ?*Stream, state: ?*StreamUartState, channel: u8) Err {
        return stream_uart_mod.ra8_io_stream_uart_init(@ptrCast(s), @ptrCast(state), channel);
    }
    pub fn ra8_io_stream_putc(s: ?*Stream, c: u8) Err {
        return stream_mod.ra8_io_stream_putc(@ptrCast(s), c);
    }
    pub fn ra8_io_stream_puts(s: ?*Stream, str: ?[*]const u8) Err {
        return stream_mod.ra8_io_stream_puts(@ptrCast(s), str);
    }
    pub fn ra8_io_stream_put_u32(s: ?*Stream, value: u32) Err {
        return stream_mod.ra8_io_stream_put_u32(@ptrCast(s), value);
    }
    pub fn ra8_io_stream_put_u64(s: ?*Stream, value: u64) Err {
        return stream_mod.ra8_io_stream_put_u64(@ptrCast(s), value);
    }
    pub fn ra8_io_stream_put_hex(s: ?*Stream, value: u32, min_digits: u8) Err {
        return stream_mod.ra8_io_stream_put_hex(@ptrCast(s), value, min_digits);
    }
    pub fn ra8_io_stream_ram_init(s: ?*Stream, state: ?*anyopaque, buf: ?[*]u8, cap: u32) Err {
        return stream_ram_mod.ra8_io_stream_ram_init(@ptrCast(s), @ptrCast(@alignCast(state)), buf, cap);
    }
    pub fn ra8_io_stream_ram_used(state: ?*const anyopaque, out_used: ?*u32) Err {
        return stream_ram_mod.ra8_io_stream_ram_used(@ptrCast(@alignCast(state)), out_used);
    }
    pub fn ra8_io_log_attach(s: ?*Stream) Err {
        return log_mod.ra8_io_log_attach(@ptrCast(s));
    }
    pub fn ra8_io_log_detach() void {
        log_mod.ra8_io_log_detach();
    }
    pub fn ra8_io_i2c_bus_bind_i3c(bus: ?*anyopaque, channel: u8) Err {
        return i2c_bus_i3c_mod.ra8_io_i2c_bus_bind_i3c(@ptrCast(@alignCast(bus)), channel);
    }
    pub fn ra8_io_i2c_bus_bind_riic(bus: ?*anyopaque, channel: u8) Err {
        return i2c_bus_riic_mod.ra8_io_i2c_bus_bind_riic(@ptrCast(@alignCast(bus)), channel);
    }
    pub fn ra8_io_i2c_bus_as_ops(bus: ?*const anyopaque, out: ?*anyopaque) Err {
        return i2c_bus_mod.ra8_io_i2c_bus_as_ops(@ptrCast(@alignCast(bus)), @ptrCast(@alignCast(out)));
    }
    pub fn ra8_io_i2c_bus_transfer(bus: ?*const anyopaque, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) Err {
        return i2c_bus_mod.ra8_io_i2c_bus_transfer(@ptrCast(@alignCast(bus)), addr, wr, wr_len, rd, rd_len);
    }
    pub fn ra8_io_spi_bus_bind_spi_b(bus: ?*anyopaque, channel: u8) Err {
        return spi_bus_spi_b_mod.ra8_io_spi_bus_bind_spi_b(@ptrCast(@alignCast(bus)), channel);
    }
    pub fn ra8_io_spi_bus_as_ops(bus: ?*const anyopaque, out: ?*anyopaque) Err {
        return spi_bus_mod.ra8_io_spi_bus_as_ops(@ptrCast(@alignCast(bus)), @ptrCast(@alignCast(out)));
    }
    pub fn ra8_io_blockdev_sdhi_init(bd: ?*Blockdev) Err {
        return blockdev_sdhi_mod.ra8_io_blockdev_sdhi_init(@ptrCast(bd));
    }
    pub fn ra8_io_blockdev_sdspi_init(bd: ?*Blockdev) Err {
        return blockdev_sdspi_mod.ra8_io_blockdev_sdspi_init(@ptrCast(bd));
    }
    pub fn ra8_io_blockdev_usbmsc_init(bd: ?*Blockdev, state: ?*anyopaque, lun: u8) Err {
        return blockdev_usbmsc_mod.ra8_io_blockdev_usbmsc_init(@ptrCast(bd), @ptrCast(@alignCast(state)), lun);
    }
    pub fn ra8_io_blockdev_mram_init(bd: ?*Blockdev, state: ?*anyopaque, base_addr: usize, block_count: u32, read_only: bool) Err {
        return blockdev_mram_mod.ra8_io_blockdev_mram_init(@ptrCast(bd), @ptrCast(@alignCast(state)), base_addr, block_count, read_only);
    }
    pub fn ra8_io_blockdev_sdram_init(bd: ?*Blockdev, state: ?*anyopaque, block_count: u32) Err {
        return blockdev_sdram_mod.ra8_io_blockdev_sdram_init(@ptrCast(bd), state, block_count);
    }
    pub fn ra8_io_blockdev_xspi_init(bd: ?*Blockdev, state: ?*anyopaque, instance: u8, base_off: u32, block_count: u32, read_only: bool) Err {
        return blockdev_xspi_mod.ra8_io_blockdev_xspi_init(@ptrCast(bd), @ptrCast(@alignCast(state)), instance, base_off, block_count, read_only);
    }
    pub fn ra8_io_blockdev_cache_init(bd: ?*Blockdev, state: ?*anyopaque, under: ?*const Blockdev, data: ?[*]u8, slots: ?*anyopaque, n_slots: u32) Err {
        return blockdev_cache_mod.ra8_io_blockdev_cache_init(@ptrCast(bd), @ptrCast(@alignCast(state)), @ptrCast(under), data, @ptrCast(@alignCast(slots)), n_slots);
    }
    pub fn ra8_io_blockdev_cache_stats(state: ?*const anyopaque, out_hits: ?*u32, out_misses: ?*u32) Err {
        return blockdev_cache_mod.ra8_io_blockdev_cache_stats(@ptrCast(@alignCast(state)), out_hits, out_misses);
    }
    pub fn ra8_io_vfs_unmount(name: ?[*:0]const u8) Err {
        return vfs_mod.ra8_io_vfs_unmount(name);
    }
    pub fn ra8_io_fsfmt_init() Err {
        return fsfmt_mod.ra8_io_fsfmt_init();
    }
    pub fn ra8_io_fsfmt_register(fmt: ?*const anyopaque) Err {
        return fsfmt_mod.ra8_io_fsfmt_register(@ptrCast(@alignCast(fmt)));
    }
    pub fn ra8_io_fsfmt_probe(backend: ?*const anyopaque, out: ?*?*const anyopaque) Err {
        return fsfmt_mod.ra8_io_fsfmt_probe(backend, @ptrCast(@alignCast(out)));
    }
    pub fn ra8_io_stream_usbcdc_init(s: ?*Stream, state: ?*StreamUsbcdcState, ep_addr: u8) Err {
        return stream_usbcdc_mod.ra8_io_stream_usbcdc_init(@ptrCast(s), @ptrCast(state), ep_addr);
    }
    pub fn ra8_vfs_compress_write(
        path: ?[*:0]const u8,
        src: ?[*]const u8,
        src_len: u32,
        scratch: ?*anyopaque,
        scratch_len: u32,
        blob_buf: ?[*]u8,
        blob_cap: u32,
        out_blob_len: ?*u32,
    ) Err {
        return hooks.vfs_compress.write(path, src, src_len, scratch, scratch_len, blob_buf, blob_cap, out_blob_len);
    }
    pub fn ra8_vfs_compress_read(
        path: ?[*:0]const u8,
        blob_buf: ?[*]u8,
        blob_cap: u32,
        out: ?[*]u8,
        out_cap: u32,
        out_len: ?*u32,
    ) Err {
        return hooks.vfs_compress.read(path, blob_buf, blob_cap, out, out_cap, out_len);
    }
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
    pub const Stream = stream_mod.Stream;
    pub const Iface = stream_mod.Iface;
    pub const ra8_io_stream_bind = stream_mod.ra8_io_stream_bind;
    pub const ra8_io_stream_write = stream_mod.ra8_io_stream_write;
    pub const ra8_io_stream_flush = stream_mod.ra8_io_stream_flush;
    pub const ra8_io_stream_putc = stream_mod.ra8_io_stream_putc;
    pub const ra8_io_stream_puts = stream_mod.ra8_io_stream_puts;
    pub const ra8_io_stream_put_u32 = stream_mod.ra8_io_stream_put_u32;
    pub const ra8_io_stream_put_u64 = stream_mod.ra8_io_stream_put_u64;
    pub const ra8_io_stream_put_hex = stream_mod.ra8_io_stream_put_hex;
    pub fn write(s: *@This().Stream, buf: []const u8, out_written: ?*u32) Err {
        return abi.ra8_io_stream_write(@ptrCast(s), buf.ptr, @intCast(buf.len), out_written);
    }

    pub fn flush(s: *@This().Stream) Err {
        return abi.ra8_io_stream_flush(@ptrCast(s));
    }

    pub fn uartInit(s: *@This().Stream, state: *StreamUartState, channel: u8) Err {
        return abi.ra8_io_stream_uart_init(@ptrCast(s), state, channel);
    }

    pub fn usbcdcInit(s: *@This().Stream, state: *StreamUsbcdcState, ep_addr: u8) Err {
        return abi.ra8_io_stream_usbcdc_init(@ptrCast(s), state, ep_addr);
    }
};

pub const blockdev = struct {
    pub const Device = blockdev_mod.Device;
    pub const Caps = blockdev_mod.Caps;
    pub const Iface = blockdev_mod.Iface;
    pub const ra8_io_blockdev_read = blockdev_mod.ra8_io_blockdev_read;
    pub const ra8_io_blockdev_write = blockdev_mod.ra8_io_blockdev_write;
    pub const ra8_io_blockdev_erase = blockdev_mod.ra8_io_blockdev_erase;
    pub const ra8_io_blockdev_sync = blockdev_mod.ra8_io_blockdev_sync;
    pub const ra8_io_blockdev_get_caps = blockdev_mod.ra8_io_blockdev_get_caps;
    pub const ra8_io_blockdev_as_fs_backend = blockdev_mod.ra8_io_blockdev_as_fs_backend;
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
    pub const Slot = vfs_mod.Slot;
    pub const Format = vfs_mod.Format;
    pub const Caps = vfs_mod.Caps;
    pub const FsMount = vfs_mod.FsMount;
    pub const File = vfs_mod.File;
    pub const ra8_io_vfs_init_slot_test = vfs_mod.ra8_io_vfs_init_slot_test;
    pub const ra8_io_vfs_init = vfs_mod.ra8_io_vfs_init;
    pub const ra8_io_vfs_mount = vfs_mod.ra8_io_vfs_mount;
    pub const max_mounts = vfs_mod.max_mounts;
    pub const max_files = vfs_mod.max_files;
    pub const name_max = vfs_mod.name_max;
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
    pub const ra8_io_vfs_stat = vfs_mod.ra8_io_vfs_stat;
    pub const ra8_io_vfs_rename = vfs_mod.ra8_io_vfs_rename;
    pub const ra8_io_vfs_mkdir = vfs_mod.ra8_io_vfs_mkdir;
    pub const ra8_io_vfs_unlink = vfs_mod.ra8_io_vfs_unlink;
    pub const ra8_io_vfs_rmdir = vfs_mod.ra8_io_vfs_rmdir;
    pub const ra8_io_vfs_listdir = vfs_mod.ra8_io_vfs_listdir;
    pub const ra8_io_vfs_free_space = vfs_mod.ra8_io_vfs_free_space;
    pub const ra8_io_vfs_dir_open = vfs_mod.ra8_io_vfs_dir_open;
    pub const ra8_io_vfs_dir_next = vfs_mod.ra8_io_vfs_dir_next;
    pub const ra8_io_vfs_dir_close = vfs_mod.ra8_io_vfs_dir_close;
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
    try std.testing.expect(@hasDecl(netif, "send"));
    try std.testing.expect(@hasDecl(stream, "write"));
    try std.testing.expect(@hasDecl(blockdev, "read"));
    try std.testing.expect(@hasDecl(vfs, "open"));
    try std.testing.expect(@hasDecl(compress, "read"));
    try std.testing.expectEqual(@as(u16, 512), block_bytes);
}

const std = @import("std");

pub const Error = error{
    NoMem,
    InvalidArg,
    InvalidState,
    InvalidSize,
    NotFound,
    NotSupported,
    Busy,
    Exists,
    NotInitialized,
    NotEmpty,
    AccessDenied,
    HwError,
    OutOfRange,
    ProtocolError,
    ValidationFailed,
    NullPtr,
    Unknown,
};

pub fn fromCode(code: Err) Error!void {
    return switch (code) {
        0 => {},
        0x102 => error.NoMem,
        0x103 => error.InvalidArg,
        0x104 => error.InvalidState,
        0x105 => error.InvalidSize,
        0x106 => error.NotFound,
        0x107 => error.NotSupported,
        0x109 => error.Busy,
        0x10C => error.Exists,
        0x10F => error.NotInitialized,
        0x111 => error.NotEmpty,
        0x112 => error.AccessDenied,
        0x204 => error.HwError,
        0x208 => error.OutOfRange,
        0x406 => error.ProtocolError,
        0x501 => error.ValidationFailed,
        0x504 => error.NullPtr,
        else => error.Unknown,
    };
}

pub fn toCode(err: Error) Err {
    return switch (err) {
        error.NoMem => 0x102,
        error.InvalidArg => 0x103,
        error.InvalidState => 0x104,
        error.InvalidSize => 0x105,
        error.NotFound => 0x106,
        error.NotSupported => 0x107,
        error.Busy => 0x109,
        error.Exists => 0x10C,
        error.NotInitialized => 0x10F,
        error.NotEmpty => 0x111,
        error.AccessDenied => 0x112,
        error.HwError => 0x204,
        error.OutOfRange => 0x208,
        error.ProtocolError => 0x406,
        error.ValidationFailed => 0x501,
        error.NullPtr => 0x504,
        error.Unknown => 0x104,
    };
}

pub const OpenMode = enum(u8) {
    read = 0,
    write = 1,
    append = 2,
};

/// Idiomatic Zig vtable DI seam for block devices (`[]u8` slices + `!T`).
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
        return .{ .ptr = @ptrCast(@constCast(pointer)), .vtable = &Impl.vtable };
    }

    pub fn fromAbi(bd: *const Blockdev) Error!BlockDevice {
        if (bd.iface == null) return error.NotInitialized;
        const Bridge = struct {
            fn readFn(ctx: *anyopaque, lba: u32, count: u32, dst: []u8) Error!void {
                const d: *const Blockdev = @ptrCast(@alignCast(ctx));
                const op = (d.iface orelse return error.NotInitialized).read orelse return error.NullPtr;
                return fromCode(op(d.ctx, lba, count, dst.ptr));
            }
            fn writeFn(ctx: *anyopaque, lba: u32, count: u32, src: []const u8) Error!void {
                const d: *const Blockdev = @ptrCast(@alignCast(ctx));
                const op = (d.iface orelse return error.NotInitialized).write orelse return error.NullPtr;
                return fromCode(op(d.ctx, lba, count, src.ptr));
            }
            fn eraseFn(ctx: *anyopaque, lba: u32, count: u32) Error!void {
                const d: *const Blockdev = @ptrCast(@alignCast(ctx));
                const op = (d.iface orelse return error.NotInitialized).erase orelse return error.NotSupported;
                return fromCode(op(d.ctx, lba, count));
            }
            fn getCapsFn(ctx: *anyopaque) Error!BlockdevCaps {
                const d: *const Blockdev = @ptrCast(@alignCast(ctx));
                const op = (d.iface orelse return error.NotInitialized).get_caps orelse return error.NullPtr;
                var caps: BlockdevCaps = .{};
                try fromCode(op(d.ctx, &caps));
                return caps;
            }
            fn syncFn(ctx: *anyopaque) Error!void {
                const d: *const Blockdev = @ptrCast(@alignCast(ctx));
                const op = (d.iface orelse return error.NotInitialized).sync orelse return;
                return fromCode(op(d.ctx));
            }
            const vtable: VTable = .{
                .read = readFn,
                .write = writeFn,
                .erase = eraseFn,
                .getCaps = getCapsFn,
                .sync = syncFn,
            };
        };
        return .{ .ptr = @ptrCast(@constCast(bd)), .vtable = &Bridge.vtable };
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

/// Idiomatic Zig vtable DI seam for byte streams (`[]const u8` + `!T`).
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
        return .{ .ptr = @ptrCast(@constCast(pointer)), .vtable = &Impl.vtable };
    }

    pub fn write(self: ByteStream, data: []const u8) Error!usize {
        return self.vtable.write(self.ptr, data);
    }
    pub fn writeAll(self: ByteStream, data: []const u8) Error!void {
        var off: usize = 0;
        while (off < data.len) {
            const n = try self.write(data[off..]);
            if (n == 0) return error.NoMem;
            off += n;
        }
    }
    pub fn flush(self: ByteStream) Error!void {
        const op = self.vtable.flush orelse return;
        return op(self.ptr);
    }
};

/// Idiomatic Zig vtable DI seam for VFS operations (`[]const u8` paths + `!T`).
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
        return .{ .ptr = @ptrCast(@constCast(pointer)), .vtable = &Impl.vtable };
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

const vfs_path_cap: usize = 512;

fn copyPathZ(buf: *[vfs_path_cap]u8, path: []const u8) Error![*:0]const u8 {
    if (path.len >= vfs_path_cap) return error.InvalidSize;
    if (std.mem.indexOfScalar(u8, path, 0) != null) return error.InvalidArg;
    @memcpy(buf[0..path.len], path);
    buf[path.len] = 0;
    return buf[0..path.len :0].ptr;
}

/// Native Zig wrapper over the mounted `ra8_io` VFS using `[]const u8` paths
/// and `!T` error unions.
pub const MountedVfs = struct {
    pub fn open(_: *@This(), path: []const u8, mode: OpenMode) Error!*anyopaque {
        var buf: [vfs_path_cap]u8 = undefined;
        const p = try copyPathZ(&buf, path);
        var f: ?*anyopaque = null;
        try fromCode(abi.ra8_io_vfs_open(p, @backingInt(mode), &f));
        return f orelse error.InvalidState;
    }
    pub fn stat(_: *@This(), path: []const u8) Error!VfsStat {
        var buf: [vfs_path_cap]u8 = undefined;
        const p = try copyPathZ(&buf, path);
        var st: VfsStat = .{};
        try fromCode(abi.ra8_io_vfs_stat(p, &st));
        return st;
    }
    pub fn mkdir(_: *@This(), path: []const u8) Error!void {
        var buf: [vfs_path_cap]u8 = undefined;
        const p = try copyPathZ(&buf, path);
        return fromCode(abi.ra8_io_vfs_mkdir(p));
    }
    pub fn unlink(_: *@This(), path: []const u8) Error!void {
        var buf: [vfs_path_cap]u8 = undefined;
        const p = try copyPathZ(&buf, path);
        return fromCode(abi.ra8_io_vfs_unlink(p));
    }
    pub fn rmdir(_: *@This(), path: []const u8) Error!void {
        var buf: [vfs_path_cap]u8 = undefined;
        const p = try copyPathZ(&buf, path);
        return fromCode(abi.ra8_io_vfs_rmdir(p));
    }
    pub fn rename(_: *@This(), old_path: []const u8, new_path: []const u8) Error!void {
        var old_buf: [vfs_path_cap]u8 = undefined;
        var new_buf: [vfs_path_cap]u8 = undefined;
        const op = try copyPathZ(&old_buf, old_path);
        const np = try copyPathZ(&new_buf, new_path);
        return fromCode(abi.ra8_io_vfs_rename(op, np));
    }
};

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

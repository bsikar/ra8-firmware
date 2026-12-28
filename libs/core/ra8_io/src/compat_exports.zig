//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI compatibility export table for `ra8_io` symbols still
//! linked by external C-ABI callers (`tests/support/zig/*`, `examples/*`).
//! Scheduled for deletion in W5C once all callers use `@import("ra8_io")`.

const hooks = @import("io_hooks.zig");
const stream = @import("ra8_io_stream.zig");
const stream_ram = @import("ra8_io_stream_ram.zig");

/// Narrow stream-only C-ABI surface referenced by `root_stream.zig` and `root.zig`.
pub const stream_exports = struct {
    export fn ra8_io_stream_bind(s: ?*stream.Stream, iface: ?*const stream.Iface, context: ?*anyopaque) u16 {
        return stream.ra8_io_stream_bind(s, iface, context);
    }
    export fn ra8_io_stream_write(s: ?*stream.Stream, buf: ?[*]const u8, len: u32, out_written: ?*u32) u16 {
        return stream.ra8_io_stream_write(s, buf, len, out_written);
    }
    export fn ra8_io_stream_flush(s: ?*stream.Stream) u16 {
        return stream.ra8_io_stream_flush(s);
    }
    export fn ra8_io_stream_putc(s: ?*stream.Stream, c: u8) u16 {
        return stream.ra8_io_stream_putc(s, c);
    }
    export fn ra8_io_stream_puts(s: ?*stream.Stream, str: ?[*]const u8) u16 {
        return stream.ra8_io_stream_puts(s, str);
    }
    export fn ra8_io_stream_put_u32(s: ?*stream.Stream, value: u32) u16 {
        return stream.ra8_io_stream_put_u32(s, value);
    }
    export fn ra8_io_stream_put_u64(s: ?*stream.Stream, value: u64) u16 {
        return stream.ra8_io_stream_put_u64(s, value);
    }
    export fn ra8_io_stream_put_hex(s: ?*stream.Stream, value: u32, min_digits: u8) u16 {
        return stream.ra8_io_stream_put_hex(s, value, min_digits);
    }
    export fn ra8_io_stream_ram_init(s: ?*stream.Stream, state: ?*stream_ram.State, buf: ?[*]u8, cap: u32) u16 {
        return stream_ram.ra8_io_stream_ram_init(s, state, buf, cap);
    }
    export fn ra8_io_stream_ram_used(state: ?*const stream_ram.State, out_used: ?*u32) u16 {
        return stream_ram.ra8_io_stream_ram_used(state, out_used);
    }
};

/// Full `ra8_io` C-ABI surface referenced only by `root.zig`.
pub const full_exports = struct {
    const net_pal = @import("ra8_net_pal");
    const c6link = @import("fw_c6link");
    const usb_pal = @import("ra8_usb_pal");
    const sdmmc = @import("ra8_sdmmc_spi");

    const log = @import("ra8_io_log.zig");
    const stream_uart = @import("ra8_io_stream_uart.zig");
    const stream_usbcdc = @import("ra8_io_stream_usbcdc.zig");
    const stream_blockdev = @import("ra8_io_stream_blockdev.zig");
    const spi_bus = @import("ra8_io_spi_bus.zig");
    const spi_bus_spi_b = @import("ra8_io_spi_bus_spi_b.zig");
    const spi_bus_sci_spi = @import("ra8_io_spi_bus_sci_spi.zig");
    const i2c_bus = @import("ra8_io_i2c_bus.zig");
    const i2c_bus_riic = @import("ra8_io_i2c_bus_riic.zig");
    const i2c_bus_i3c = @import("ra8_io_i2c_bus_i3c.zig");
    const netif = @import("ra8_io_netif.zig");
    const netif_net_pal = @import("ra8_io_netif_net_pal.zig");
    const netif_c6link = @import("ra8_io_netif_c6link.zig");
    const blockdev = @import("ra8_io_blockdev.zig");
    const blockdev_ram = @import("ra8_io_blockdev_ram.zig");
    const blockdev_sdhi = @import("ra8_io_blockdev_sdhi.zig");
    const blockdev_sdspi = @import("ra8_io_blockdev_sdspi.zig");
    const blockdev_usbmsc = @import("ra8_io_blockdev_usbmsc.zig");
    const blockdev_mram = @import("ra8_io_blockdev_mram.zig");
    const blockdev_sdram = @import("blockdev_sdram.zig");
    const blockdev_xspi = @import("ra8_io_blockdev_xspi.zig");
    const blockdev_cache = @import("ra8_io_blockdev_cache.zig");
    const blockdev_vsource = @import("ra8_io_blockdev_vsource.zig");
    const vfs = @import("ra8_io_vfs.zig");
    const vfs_namespace = @import("ra8_io_vfs_namespace.zig");
    const fsfmt = @import("ra8_io_fsfmt.zig");

    fn netPalSend(frame: ?[*]const u8, len: u16) u16 {
        return net_pal.abi.ra8_net_pal_send_frame(frame, len);
    }
    fn netPalRecv(out_buf: ?[*]u8, inout_len: ?*u16) u16 {
        return net_pal.abi.ra8_net_pal_recv_frame(out_buf, inout_len);
    }
    fn c6EthSend(link: ?*anyopaque, frame: ?[*]const u8, len: u16) u16 {
        return c6link.abi.fw_c6link_eth_send(link, frame, len);
    }
    fn c6Poll(link: ?*anyopaque, max_tx: u16, stats: ?*anyopaque) u16 {
        return c6link.abi.fw_c6link_poll(link, max_tx, stats);
    }
    fn usbEpSend(ep_addr: u8, data: [*]const u8, len: u16) u16 {
        return usb_pal.abi.ra8_usb_pal_ep_send(ep_addr, data, len);
    }
    fn sdspiRead(lba: u32, buf: [*]u8, count: u32) u16 {
        return sdmmc.abi.ra8_sdmmc_spi_read_blocks(lba, buf, count);
    }
    fn sdspiWrite(lba: u32, buf: [*]const u8, count: u32) u16 {
        return sdmmc.abi.ra8_sdmmc_spi_write_blocks(lba, buf, count);
    }
    fn sdspiErase(lba: u32, count: u32) u16 {
        return sdmmc.abi.ra8_sdmmc_spi_erase_blocks(lba, count);
    }
    fn sdspiCap(out_blocks: *u32) u16 {
        return sdmmc.abi.ra8_sdmmc_spi_get_capacity(out_blocks);
    }

    export fn ra8_io_log_attach(s: ?*log.Stream) u16 {
        return log.ra8_io_log_attach(s);
    }
    export fn ra8_io_log_detach() void {
        log.ra8_io_log_detach();
    }
    export fn ra8_io_stream_uart_init(s: ?*stream.Stream, state: ?*stream_uart.State, channel: u8) u16 {
        return stream_uart.ra8_io_stream_uart_init(s, state, channel);
    }
    export fn ra8_io_stream_usbcdc_init(s: ?*stream.Stream, state: ?*stream_usbcdc.State, ep_addr: u8) u16 {
        if (!hooks.usbcdc_bound) {
            hooks.usbcdc = .{ .ep_send = usbEpSend };
            hooks.usbcdc_bound = true;
        }
        return stream_usbcdc.ra8_io_stream_usbcdc_init(s, state, ep_addr);
    }
    export fn ra8_io_stream_blockdev_init(s: ?*stream.Stream, state: ?*stream_blockdev.State, bd: ?*const anyopaque, start_lba: u32) u16 {
        return stream_blockdev.ra8_io_stream_blockdev_init(s, state, bd, start_lba);
    }

    export fn ra8_io_spi_bus_xfer8(bus: ?*const spi_bus.Bus, tx: u8, rx: ?*u8) u16 {
        return spi_bus.ra8_io_spi_bus_xfer8(bus, tx, rx);
    }
    export fn ra8_io_spi_bus_write_read(bus: ?*const spi_bus.Bus, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, width: u8) u16 {
        return spi_bus.ra8_io_spi_bus_write_read(bus, tx, rx, len, width);
    }
    export fn ra8_io_spi_bus_set_clock(bus: ?*const spi_bus.Bus, baud_hz: u32, pclk_hz: u32) u16 {
        return spi_bus.ra8_io_spi_bus_set_clock(bus, baud_hz, pclk_hz);
    }
    export fn ra8_io_spi_bus_as_ops(bus: ?*const spi_bus.Bus, out: ?*spi_bus.Ops) u16 {
        return spi_bus.ra8_io_spi_bus_as_ops(bus, out);
    }
    export fn ra8_io_spi_bus_bind_spi_b(bus: ?*spi_bus_spi_b.Bus, channel: u8) u16 {
        return spi_bus_spi_b.ra8_io_spi_bus_bind_spi_b(bus, channel);
    }
    export fn ra8_io_spi_bus_bind_sci_spi(bus: ?*spi_bus_sci_spi.Bus, channel: u8) u16 {
        return spi_bus_sci_spi.ra8_io_spi_bus_bind_sci_spi(bus, channel);
    }

    export fn ra8_io_i2c_bus_write(bus: ?*const i2c_bus.Bus, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) u16 {
        return i2c_bus.ra8_io_i2c_bus_write(bus, addr, data, len, send_stop);
    }
    export fn ra8_io_i2c_bus_read(bus: ?*const i2c_bus.Bus, addr: u8, data: ?[*]u8, len: u32) u16 {
        return i2c_bus.ra8_io_i2c_bus_read(bus, addr, data, len);
    }
    export fn ra8_io_i2c_bus_transfer(bus: ?*const i2c_bus.Bus, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) u16 {
        return i2c_bus.ra8_io_i2c_bus_transfer(bus, addr, wr, wr_len, rd, rd_len);
    }
    export fn ra8_io_i2c_bus_as_ops(bus: ?*const i2c_bus.Bus, out: ?*i2c_bus.Ops) u16 {
        return i2c_bus.ra8_io_i2c_bus_as_ops(bus, out);
    }
    export fn ra8_io_i2c_bus_bind_riic(bus: ?*i2c_bus_riic.Bus, channel: u8) u16 {
        return i2c_bus_riic.ra8_io_i2c_bus_bind_riic(bus, channel);
    }
    export fn ra8_io_i2c_bus_bind_i3c(bus: ?*i2c_bus_i3c.Bus, channel: u8) u16 {
        return i2c_bus_i3c.ra8_io_i2c_bus_bind_i3c(bus, channel);
    }

    export fn ra8_io_netif_send(n: ?*const netif.Bus, frame: ?[*]const u8, len: u16) u16 {
        return netif.ra8_io_netif_send(n, frame, len);
    }
    export fn ra8_io_netif_poll(n: ?*const netif.Bus, out_buf: ?[*]u8, inout_len: ?*u16) u16 {
        return netif.ra8_io_netif_poll(n, out_buf, inout_len);
    }
    export fn ra8_io_netif_bind_net_pal(n: ?*netif_net_pal.Bus) u16 {
        if (!hooks.net_pal_bound) {
            hooks.net_pal = .{ .send_frame = netPalSend, .recv_frame = netPalRecv };
            hooks.net_pal_bound = true;
        }
        return netif_net_pal.ra8_io_netif_bind_net_pal(n);
    }
    export fn ra8_io_netif_bind_c6link(
        n: ?*netif_c6link.Bus,
        backend: ?*netif_c6link.Ctx,
        link: ?*anyopaque,
        ring: ?[*]u8,
        ring_bytes: u16,
    ) u16 {
        if (!hooks.c6link_bound) {
            hooks.c6link = .{ .eth_send = c6EthSend, .poll = c6Poll };
            hooks.c6link_bound = true;
        }
        return netif_c6link.ra8_io_netif_bind_c6link(n, backend, link, ring, ring_bytes);
    }
    export fn ra8_io_netif_c6link_rx_sink(cb_ctx: ?*anyopaque, frame: ?[*]const u8, len: u16) void {
        netif_c6link.ra8_io_netif_c6link_rx_sink(cb_ctx, frame, len);
    }

    export fn ra8_io_blockdev_read(bd: ?*const blockdev.Device, lba: u32, count: u32, buf: ?[*]u8) u16 {
        return blockdev.ra8_io_blockdev_read(bd, lba, count, buf);
    }
    export fn ra8_io_blockdev_write(bd: ?*const blockdev.Device, lba: u32, count: u32, buf: ?[*]const u8) u16 {
        return blockdev.ra8_io_blockdev_write(bd, lba, count, buf);
    }
    export fn ra8_io_blockdev_erase(bd: ?*const blockdev.Device, lba: u32, count: u32) u16 {
        return blockdev.ra8_io_blockdev_erase(bd, lba, count);
    }
    export fn ra8_io_blockdev_get_caps(bd: ?*const blockdev.Device, out: ?*blockdev.Caps) u16 {
        return blockdev.ra8_io_blockdev_get_caps(bd, out);
    }
    export fn ra8_io_blockdev_sync(bd: ?*const blockdev.Device) u16 {
        return blockdev.ra8_io_blockdev_sync(bd);
    }
    export fn ra8_io_blockdev_as_fs_backend(bd: ?*const blockdev.Device, out: ?*blockdev.FsBackend) u16 {
        return blockdev.ra8_io_blockdev_as_fs_backend(bd, out);
    }
    export fn ra8_io_blockdev_ram_init(bd: ?*blockdev_ram.Device, state: ?*blockdev_ram.State, storage: ?[*]u8, block_count: u32, read_only: bool) u16 {
        return blockdev_ram.ra8_io_blockdev_ram_init(bd, state, storage, block_count, read_only);
    }
    export fn ra8_io_blockdev_sdhi_init(bd: ?*blockdev_sdhi.Device) u16 {
        return blockdev_sdhi.ra8_io_blockdev_sdhi_init(bd);
    }
    export fn ra8_io_blockdev_sdspi_init(bd: ?*blockdev_sdspi.Device) u16 {
        if (!hooks.sdspi_bound) {
            hooks.sdspi = .{
                .read_blocks = sdspiRead,
                .write_blocks = sdspiWrite,
                .erase_blocks = sdspiErase,
                .get_capacity = sdspiCap,
            };
            hooks.sdspi_bound = true;
        }
        return blockdev_sdspi.ra8_io_blockdev_sdspi_init(bd);
    }
    export fn ra8_io_blockdev_usbmsc_init(bd: ?*blockdev_usbmsc.Bd, state: ?*blockdev_usbmsc.State, lun: u8) u16 {
        return blockdev_usbmsc.ra8_io_blockdev_usbmsc_init(bd, state, lun);
    }
    export fn ra8_io_blockdev_mram_init(bd: ?*blockdev_mram.Device, st: ?*blockdev_mram.State, base_addr: usize, block_count: u32, read_only: bool) u16 {
        return blockdev_mram.ra8_io_blockdev_mram_init(bd, st, base_addr, block_count, read_only);
    }
    export fn ra8_io_blockdev_sdram_init(bd: ?*anyopaque, state: ?*anyopaque, block_count: u32) u16 {
        return blockdev_sdram.ra8_io_blockdev_sdram_init(bd, state, block_count);
    }
    export fn ra8_io_blockdev_xspi_init(bd: ?*blockdev_xspi.Device, state: ?*blockdev_xspi.State, instance: u8, base_off: u32, block_count: u32, read_only: bool) u16 {
        return blockdev_xspi.ra8_io_blockdev_xspi_init(bd, state, instance, base_off, block_count, read_only);
    }
    export fn ra8_io_blockdev_cache_init(bd: ?*blockdev_cache.Device, state: ?*blockdev_cache.State, under: ?*const blockdev_cache.Device, data: ?[*]u8, slots: ?[*]blockdev_cache.Slot, n_slots: u32) u16 {
        return blockdev_cache.ra8_io_blockdev_cache_init(bd, state, under, data, slots, n_slots);
    }
    export fn ra8_io_blockdev_cache_stats(state: ?*const blockdev_cache.State, out_hits: ?*u32, out_misses: ?*u32) u16 {
        return blockdev_cache.ra8_io_blockdev_cache_stats(state, out_hits, out_misses);
    }
    export fn ra8_io_blockdev_vsource_init(ctx: ?*blockdev_vsource.Ctx, bd: ?*const blockdev_vsource.Device) u16 {
        return blockdev_vsource.ra8_io_blockdev_vsource_init(ctx, bd);
    }
    export fn ra8_io_blockdev_vsource_read(ctx_v: ?*anyopaque, offset: u64, buf: ?[*]u8, len: u32) u16 {
        return blockdev_vsource.ra8_io_blockdev_vsource_read(ctx_v, offset, buf, len);
    }

    export fn ra8_io_fsfmt_init() u16 {
        return fsfmt.ra8_io_fsfmt_init();
    }
    export fn ra8_io_fsfmt_register(fmt: ?*const fsfmt.Format) u16 {
        return fsfmt.ra8_io_fsfmt_register(fmt);
    }
    export fn ra8_io_fsfmt_get_builtin(fs_type: i32, out: ?*?*const fsfmt.Format) u16 {
        return fsfmt.ra8_io_fsfmt_get_builtin(fs_type, out);
    }
    export fn ra8_io_fsfmt_probe(backend: ?*const anyopaque, out: ?*?*const fsfmt.Format) u16 {
        return fsfmt.ra8_io_fsfmt_probe(backend, out);
    }

    export fn ra8_io_vfs_init_slot_test(slot: *vfs.Slot) u16 {
        return vfs.ra8_io_vfs_init_slot_test(slot);
    }
    export fn ra8_io_vfs_init() u16 {
        return vfs.ra8_io_vfs_init();
    }
    export fn ra8_io_vfs_mount(name: ?[*:0]const u8, mount: ?*vfs.FsMount) u16 {
        return vfs.ra8_io_vfs_mount(name, mount);
    }
    export fn ra8_io_vfs_mount_auto(name: ?[*:0]const u8, backend: ?*const anyopaque) u16 {
        return vfs.ra8_io_vfs_mount_auto(name, backend);
    }
    export fn ra8_io_vfs_unmount(name: ?[*:0]const u8) u16 {
        return vfs.ra8_io_vfs_unmount(name);
    }
    export fn ra8_io_vfs_open(path: ?[*:0]const u8, mode: u8, out_file: ?*?*anyopaque) u16 {
        return vfs.ra8_io_vfs_open(path, mode, out_file);
    }
    export fn ra8_io_vfs_file_open(path: ?[*:0]const u8, mode: u8, out_file: ?*?*vfs.File) u16 {
        return vfs.ra8_io_vfs_file_open(path, mode, out_file);
    }
    export fn ra8_io_vfs_file_close(file: ?*vfs.File) u16 {
        return vfs.ra8_io_vfs_file_close(file);
    }
    export fn ra8_io_vfs_file_read(file: ?*vfs.File, buf: ?*anyopaque, bytes: u32, out_read: ?*u32) u16 {
        return vfs.ra8_io_vfs_file_read(file, buf, bytes, out_read);
    }
    export fn ra8_io_vfs_file_write(file: ?*vfs.File, buf: ?*const anyopaque, bytes: u32) u16 {
        return vfs.ra8_io_vfs_file_write(file, buf, bytes);
    }
    export fn ra8_io_vfs_file_seek(file: ?*vfs.File, offset_bytes: u64) u16 {
        return vfs.ra8_io_vfs_file_seek(file, offset_bytes);
    }
    export fn ra8_io_vfs_file_tell(file: ?*vfs.File, out_offset: ?*u64) u16 {
        return vfs.ra8_io_vfs_file_tell(file, out_offset);
    }
    export fn ra8_io_vfs_file_size(file: ?*vfs.File, out_bytes: ?*u64) u16 {
        return vfs.ra8_io_vfs_file_size(file, out_bytes);
    }
    export fn ra8_io_vfs_file_sync(file: ?*vfs.File) u16 {
        return vfs.ra8_io_vfs_file_sync(file);
    }
    export fn ra8_io_vfs_get_caps(name: ?[*:0]const u8, out: ?*vfs.Caps) u16 {
        return vfs.ra8_io_vfs_get_caps(name, out);
    }
    export fn ra8_io_vfs_free_space(name: ?[*:0]const u8, out: ?*anyopaque) u16 {
        return vfs.ra8_io_vfs_free_space(name, out);
    }
    export fn ra8_io_vfs_unlink(path: ?[*:0]const u8) u16 {
        return vfs_namespace.ra8_io_vfs_unlink(path);
    }
    export fn ra8_io_vfs_mkdir(path: ?[*:0]const u8) u16 {
        return vfs_namespace.ra8_io_vfs_mkdir(path);
    }
    export fn ra8_io_vfs_rmdir(path: ?[*:0]const u8) u16 {
        return vfs_namespace.ra8_io_vfs_rmdir(path);
    }
    export fn ra8_io_vfs_rename(old_path: ?[*:0]const u8, new_path: ?[*:0]const u8) u16 {
        return vfs_namespace.ra8_io_vfs_rename(old_path, new_path);
    }
    export fn ra8_io_vfs_stat(path: ?[*:0]const u8, out: ?*vfs_namespace.VfsStat) u16 {
        return vfs_namespace.ra8_io_vfs_stat(path, out);
    }
    export fn ra8_io_vfs_listdir(path: ?[*:0]const u8, cb: ?vfs_namespace.ListdirCb, ctx: ?*anyopaque) u16 {
        return vfs_namespace.ra8_io_vfs_listdir(path, cb, ctx);
    }
    export fn ra8_io_vfs_dir_requirements(path: ?[*:0]const u8, out_bytes: ?*u32, out_align: ?*u8, out_max_open: ?*u16) u16 {
        return vfs_namespace.ra8_io_vfs_dir_requirements(path, out_bytes, out_align, out_max_open);
    }
    export fn ra8_io_vfs_dir_open(path: ?[*:0]const u8, directory: ?*vfs_namespace.Dir, workspace: ?*anyopaque, workspace_bytes: u32) u16 {
        return vfs_namespace.ra8_io_vfs_dir_open(path, directory, workspace, workspace_bytes);
    }
    export fn ra8_io_vfs_dir_next(directory: ?*vfs_namespace.Dir, out: ?*anyopaque, out_entry: ?*bool) u16 {
        return vfs_namespace.ra8_io_vfs_dir_next(directory, out, out_entry);
    }
    export fn ra8_io_vfs_dir_close(directory: ?*vfs_namespace.Dir) u16 {
        return vfs_namespace.ra8_io_vfs_dir_close(directory);
    }
};

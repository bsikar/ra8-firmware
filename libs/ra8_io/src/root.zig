//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root of the `ra8_io` archive: every ported unit, referenced so its ABI
//! exports are emitted.

pub const log = @import("ra8_io_log.zig");
pub const stream_ram = @import("ra8_io_stream_ram.zig");
pub const stream_uart = @import("ra8_io_stream_uart.zig");
pub const stream_usbcdc = @import("ra8_io_stream_usbcdc.zig");
pub const spi_bus = @import("ra8_io_spi_bus.zig");
pub const spi_bus_spi_b = @import("ra8_io_spi_bus_spi_b.zig");
pub const spi_bus_sci_spi = @import("ra8_io_spi_bus_sci_spi.zig");
pub const i2c_bus_riic = @import("ra8_io_i2c_bus_riic.zig");
pub const i2c_bus_i3c_compat = @import("ra8_io_i2c_bus_i3c_compat.zig");
pub const i2c_bus = @import("ra8_io_i2c_bus.zig");
pub const netif = @import("ra8_io_netif.zig");
pub const netif_net_pal = @import("ra8_io_netif_net_pal.zig");
pub const netif_c6link = @import("ra8_io_netif_c6link.zig");
pub const blockdev_sdram = @import("blockdev_sdram.zig");
pub const blockdev_usbmsc = @import("ra8_io_blockdev_usbmsc.zig");
pub const blockdev_sdhi = @import("ra8_io_blockdev_sdhi.zig");
pub const stream_blockdev = @import("ra8_io_stream_blockdev.zig");
pub const blockdev_sdspi = @import("ra8_io_blockdev_sdspi.zig");
pub const blockdev_ram = @import("ra8_io_blockdev_ram.zig");
pub const blockdev = @import("ra8_io_blockdev.zig");
pub const blockdev_mram = @import("ra8_io_blockdev_mram.zig");
pub const blockdev_cache = @import("ra8_io_blockdev_cache.zig");
pub const blockdev_vsource = @import("ra8_io_blockdev_vsource.zig");
pub const blockdev_xspi = @import("ra8_io_blockdev_xspi.zig");
pub const vfs_namespace = @import("ra8_io_vfs_namespace.zig");
pub const stream = @import("ra8_io_stream.zig");
pub const vfs = @import("ra8_io_vfs.zig");
pub const fsfmt = @import("ra8_io_fsfmt.zig");

comptime {
    _ = log;
    _ = stream_ram;
    _ = stream_uart;
    _ = stream_usbcdc;
    _ = spi_bus;
    _ = spi_bus_spi_b;
    _ = spi_bus_sci_spi;
    _ = i2c_bus_riic;
    _ = i2c_bus_i3c_compat;
    _ = i2c_bus;
    _ = netif;
    _ = netif_net_pal;
    _ = netif_c6link;
    _ = blockdev_sdram;
    _ = blockdev_usbmsc;
    _ = blockdev_sdhi;
    _ = stream_blockdev;
    _ = blockdev_sdspi;
    _ = blockdev_ram;
    _ = blockdev;
    _ = blockdev_mram;
    _ = blockdev_cache;
    _ = blockdev_vsource;
    _ = blockdev_xspi;
    _ = vfs_namespace;
    _ = stream;
    _ = vfs;
    _ = fsfmt;
}

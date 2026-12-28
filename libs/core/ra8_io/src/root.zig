//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root of the `ra8_io` archive. Production units are pure Zig; temporary
//! C-ABI compatibility exports are isolated in `compat_exports.zig` (W5C).

const std = @import("std");
const fw_if = @import("fw_if");
const types = @import("ra8_io_types.zig");
const compat = @import("compat_exports.zig");

pub const hooks = @import("io_hooks.zig");
pub const log = @import("ra8_io_log.zig");
pub const stream_ram = @import("ra8_io_stream_ram.zig");
pub const stream_uart = @import("ra8_io_stream_uart.zig");
pub const stream_usbcdc = @import("ra8_io_stream_usbcdc.zig");
pub const spi_bus = @import("ra8_io_spi_bus.zig");
pub const spi_bus_spi_b = @import("ra8_io_spi_bus_spi_b.zig");
pub const spi_bus_sci_spi = @import("ra8_io_spi_bus_sci_spi.zig");
pub const i2c_bus_riic = @import("ra8_io_i2c_bus_riic.zig");
pub const i2c_bus_i3c = @import("ra8_io_i2c_bus_i3c.zig");
pub const i2c_bus = @import("ra8_io_i2c_bus.zig");
pub const Netif = netif.Bus;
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
    std.debug.assert(@sizeOf(types.stream.Stream) == @sizeOf(fw_if.stream.Stream));
    std.debug.assert(@sizeOf(types.stream.Iface) == @sizeOf(fw_if.stream.Iface));
    std.debug.assert(@sizeOf(types.blockdev.Device) == @sizeOf(fw_if.blockdev.Device));
    std.debug.assert(@sizeOf(types.blockdev.Caps) == @sizeOf(fw_if.blockdev.Caps));
    std.debug.assert(@sizeOf(types.i2c.BusOps) == @sizeOf(fw_if.i2c_bus_ops.BusOps));
    std.debug.assert(@sizeOf(types.spi.BusOps) == @sizeOf(fw_if.spi_bus_ops.BusOps));
    if (!@import("builtin").is_test) {
        _ = compat.stream_exports;
        _ = compat.full_exports;
    }
}

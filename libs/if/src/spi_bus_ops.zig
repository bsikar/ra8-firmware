//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Portable injected SPI transfer seam (`ra8_spi_bus_ops_t`).
//! Centralized here in `libs/if` so device drivers consume the seam without
//! depending on `libs/ra8_hal` or `libs/ra8_io`.

pub const Xfer8Fn = *const fn (
    ctx: ?*anyopaque,
    tx: u8,
    rx: ?*u8,
) callconv(.c) u16;

/// C ABI layout of `ra8_spi_bus_ops_t`: xfer8, ctx.
pub const BusOps = extern struct {
    xfer8: ?Xfer8Fn = null,
    ctx: ?*anyopaque = null,
};

comptime {
    if (@sizeOf(BusOps) != 2 * @sizeOf(usize)) {
        @compileError("BusOps must match 2-pointer C ABI layout");
    }
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Portable injected SPI transfer seam (`ra8_spi_bus_ops_t`).
//! Centralized here in `libs/core/if` so device drivers consume the seam without
//! depending on `libs/hal/ra8_hal` or `libs/core/ra8_io`.

pub const Xfer8Fn = *const fn (
    ctx: ?*anyopaque,
    tx: u8,
    rx: ?*u8,
) callconv(.c) u16;

/// ABI layout of `ra8_spi_bus_ops_t`: xfer8, ctx.
pub const BusOps = extern struct {
    xfer8: ?Xfer8Fn = null,
    ctx: ?*anyopaque = null,
};

comptime {
    if (@sizeOf(BusOps) != 2 * @sizeOf(usize)) {
        @compileError("BusOps must match 2-pointer C ABI layout");
    }
}

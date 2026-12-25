//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Portable injected I2C controller-transfer seam (`ra8_i2c_bus_ops_t`).
//! Centralized here in `libs/core/if` so portable device drivers consume the seam
//! without depending on `libs/hal/ra8_hal`.

pub const WriteFn = *const fn (
    ctx: ?*anyopaque,
    addr: u8,
    data: ?[*]const u8,
    len: u32,
    send_stop: bool,
) callconv(.c) u16;

pub const ReadFn = *const fn (
    ctx: ?*anyopaque,
    addr: u8,
    data: ?[*]u8,
    len: u32,
) callconv(.c) u16;

pub const TransferFn = *const fn (
    ctx: ?*anyopaque,
    addr: u8,
    wr: ?[*]const u8,
    wr_len: u32,
    rd: ?[*]u8,
    rd_len: u32,
) callconv(.c) u16;

/// ABI layout of `ra8_i2c_bus_ops_t`: write, read, transfer, ctx.
pub const BusOps = extern struct {
    write: ?WriteFn = null,
    read: ?ReadFn = null,
    transfer: ?TransferFn = null,
    ctx: ?*anyopaque = null,
};

comptime {
    if (@sizeOf(BusOps) != 4 * @sizeOf(usize)) {
        @compileError("BusOps must match 4-pointer C ABI layout");
    }
}

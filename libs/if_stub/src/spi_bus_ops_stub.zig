//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Proof/host stub binding for `fw_if.spi_bus_ops.BusOps`.

const fw_if = @import("fw_if");

pub const BusOps = fw_if.spi_bus_ops.BusOps;

const err_ok: u16 = 0;
const err_invalid_arg: u16 = 0x103;

fn stubXfer8(ctx: ?*anyopaque, tx: u8, rx: ?*u8) callconv(.c) u16 {
    _ = ctx;
    if (rx) |slot| slot.* = tx ^ 0xFF;
    return err_ok;
}

/// Return a valid `BusOps` seam populated with a deterministic `xfer8` stub.
pub fn ops() BusOps {
    return .{
        .xfer8 = &stubXfer8,
        .ctx = null,
    };
}

pub export fn fw_spi_bus_ops_stub_bind(out: ?*BusOps) callconv(.c) u16 {
    const slot = out orelse return err_invalid_arg;
    slot.* = ops();
    return err_ok;
}

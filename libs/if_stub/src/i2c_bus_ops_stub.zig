//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Proof/host stub binding for `fw_if.i2c_bus_ops.BusOps`.

const fw_if = @import("fw_if");

pub const BusOps = fw_if.i2c_bus_ops.BusOps;

const err_ok: u16 = 0;
const err_invalid_arg: u16 = 0x103;

fn stubWrite(
    ctx: ?*anyopaque,
    addr: u8,
    data: ?[*]const u8,
    len: u32,
    send_stop: bool,
) callconv(.c) u16 {
    _ = ctx;
    _ = send_stop;
    if (addr > 0x7F) return err_invalid_arg;
    if (len > 0 and data == null) return err_invalid_arg;
    return err_ok;
}

fn stubRead(
    ctx: ?*anyopaque,
    addr: u8,
    data: ?[*]u8,
    len: u32,
) callconv(.c) u16 {
    _ = ctx;
    if (addr > 0x7F) return err_invalid_arg;
    if (len == 0) return err_ok;
    const out = data orelse return err_invalid_arg;
    for (out[0..len], 0..) |*slot, i| {
        slot.* = @truncate(i ^ 0xA5);
    }
    return err_ok;
}

fn stubTransfer(
    ctx: ?*anyopaque,
    addr: u8,
    wr: ?[*]const u8,
    wr_len: u32,
    rd: ?[*]u8,
    rd_len: u32,
) callconv(.c) u16 {
    _ = ctx;
    if (addr > 0x7F) return err_invalid_arg;
    if (wr_len > 0 and wr == null) return err_invalid_arg;
    if (rd_len == 0) return err_ok;
    const out = rd orelse return err_invalid_arg;
    for (out[0..rd_len], 0..) |*slot, i| {
        slot.* = @truncate(i ^ 0x5A);
    }
    return err_ok;
}

/// Return a valid `BusOps` seam populated with deterministic stub ops.
pub fn ops() BusOps {
    return .{
        .write = &stubWrite,
        .read = &stubRead,
        .transfer = &stubTransfer,
        .ctx = null,
    };
}

pub export fn fw_i2c_bus_ops_stub_bind(out: ?*BusOps) callconv(.c) u16 {
    const slot = out orelse return err_invalid_arg;
    slot.* = ops();
    return err_ok;
}

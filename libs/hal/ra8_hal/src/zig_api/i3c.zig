//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade over the `ra8_hal` I3C/I2C controller and peripheral ABI.

const ccc_mod = @import("../internal/i3c_ccc.zig");
const i2c_mod = @import("../internal/i3c_i2c.zig");
const ibi_mod = @import("../internal/i3c_ibi.zig");
const periph_mod = @import("../internal/i3c_i2c_peripheral.zig");

pub const Target = ccc_mod.Target;
pub const I2cCfg = i2c_mod.Cfg;
pub const Ibi = ibi_mod.Ibi;
pub const PeripheralCfg = periph_mod.Cfg;

const ra8_i3c_init = @import("../direct/i3c_life.zig").ra8_i3c_init;
const ra8_i3c_deinit = @import("../direct/i3c_life.zig").ra8_i3c_deinit;
const ra8_i3c_bus_enable = @import("../direct/i3c_ctl.zig").ra8_i3c_bus_enable;
const ra8_i3c_set_address = @import("../direct/i3c_ctl.zig").ra8_i3c_set_address;
const ra8_i3c_set_clock = @import("../direct/i3c_i2c_mode.zig").ra8_i3c_set_clock;
const ra8_i3c_get_status = @import("../direct/i3c_ctl.zig").ra8_i3c_get_status;
const ra8_i3c_clear_status = @import("../direct/i3c_ctl.zig").ra8_i3c_clear_status;
const ra8_i3c_write = @import("../i3c_xfer.zig").ra8_i3c_write;
const ra8_i3c_read = @import("../i3c_xfer.zig").ra8_i3c_read;
const ra8_i3c_transfer = @import("../i3c_xfer.zig").ra8_i3c_transfer;
const ra8_i3c_scan = @import("../direct/i3c_i2c_mode.zig").ra8_i3c_scan;
const ra8_i3c_dynamic_address_assign = @import("../direct/i3c_ccc.zig").ra8_i3c_dynamic_address_assign;
const ra8_i3c_send_ccc = @import("../direct/i3c_ccc.zig").ra8_i3c_send_ccc;
const ra8_i3c_recv_ccc = @import("../direct/i3c_ccc.zig").ra8_i3c_recv_ccc;
const ra8_i3c_ibi_enable = @import("../direct/i3c_ibi.zig").ra8_i3c_ibi_enable;
const ra8_i3c_ibi_read = @import("../direct/i3c_ibi.zig").ra8_i3c_ibi_read;
const ra8_i3c_i2c_init = @import("../i3c_i2c.zig").ra8_i3c_i2c_init;
const ra8_i3c_i2c_deinit = @import("../i3c_i2c.zig").ra8_i3c_i2c_deinit;
const ra8_i3c_i2c_write = @import("../i3c_i2c.zig").ra8_i3c_i2c_write;
const ra8_i3c_i2c_read = @import("../i3c_i2c.zig").ra8_i3c_i2c_read;

pub const init = ra8_i3c_init;

pub const deinit = ra8_i3c_deinit;

pub const busEnable = ra8_i3c_bus_enable;

pub const setAddress = ra8_i3c_set_address;

pub const setClock = ra8_i3c_set_clock;

pub fn getStatus(out_mask: *u32) u16 {
    return ra8_i3c_get_status(out_mask);
}

pub const clearStatus = ra8_i3c_clear_status;

pub fn write(channel: u8, addr: u8, data: []const u8, restart: bool) u16 {
    return ra8_i3c_write(channel, addr, data.ptr, @intCast(data.len), restart);
}

pub fn read(channel: u8, addr: u8, buf: []u8, restart: bool) u16 {
    return ra8_i3c_read(channel, addr, buf.ptr, @intCast(buf.len), restart);
}

pub fn transfer(channel: u8, addr: u8, wr: []const u8, rd: []u8) u16 {
    return ra8_i3c_transfer(channel, addr, wr.ptr, @intCast(wr.len), rd.ptr, @intCast(rd.len));
}

pub fn scan(channel: u8, addr: u8, out_acked: *bool) u16 {
    return ra8_i3c_scan(channel, addr, out_acked);
}

pub fn assignDynamicAddresses(targets: []Target) u16 {
    return ra8_i3c_dynamic_address_assign(targets.ptr, @intCast(targets.len));
}

pub fn sendCcc(ccc: u8, target_addr: u8, payload: []const u8) u16 {
    return ra8_i3c_send_ccc(ccc, target_addr, payload.ptr, @intCast(payload.len));
}

pub fn recvCcc(ccc: u8, target_addr: u8, buf: []u8, got_len: *u8) u16 {
    return ra8_i3c_recv_ccc(ccc, target_addr, buf.ptr, @intCast(buf.len), got_len);
}

pub const ibiEnable = ra8_i3c_ibi_enable;

pub fn ibiRead(out_ibi: *Ibi) u16 {
    return ra8_i3c_ibi_read(out_ibi);
}

pub fn i2cInit(channel: u8, cfg: *const I2cCfg) u16 {
    return ra8_i3c_i2c_init(channel, cfg);
}

pub const i2cDeinit = ra8_i3c_i2c_deinit;

pub fn i2cWrite(channel: u8, target_7b: u8, data: []const u8, restart: bool) u16 {
    return ra8_i3c_i2c_write(channel, target_7b, data.ptr, @intCast(data.len), restart);
}

pub fn i2cRead(channel: u8, target_7b: u8, buf: []u8, restart: bool) u16 {
    return ra8_i3c_i2c_read(channel, target_7b, buf.ptr, @intCast(buf.len), restart);
}

pub const exitStop = @import("../direct/exit_stop.zig").ra8_i3c_exit_stop;

pub const resetDynamicAddresses = @import("../direct/i3c_ccc.zig").ra8_i3c_reset_dynamic_addresses;
pub const setDynamicAddress = @import("../direct/i3c_ccc.zig").ra8_i3c_set_dynamic_address;

pub const enterStop = @import("../direct/i3c_ctl.zig").ra8_i3c_enter_stop;

pub const abort = @import("../direct/i3c_i2c_mode.zig").ra8_i3c_abort;
pub const clearErrors = @import("../direct/i3c_i2c_mode.zig").ra8_i3c_clear_errors;
pub const getErrors = @import("../direct/i3c_i2c_mode.zig").ra8_i3c_get_errors;
pub const peripheralClose = @import("../direct/i3c_i2c_mode.zig").ra8_i3c_peripheral_close;
pub const peripheralOpen = @import("../direct/i3c_i2c_mode.zig").ra8_i3c_peripheral_open;
pub const peripheralReceive = @import("../direct/i3c_i2c_mode.zig").ra8_i3c_peripheral_receive;
pub const peripheralSend = @import("../direct/i3c_i2c_mode.zig").ra8_i3c_peripheral_send;
pub const peripheralStatus = @import("../direct/i3c_i2c_mode.zig").ra8_i3c_peripheral_status;

pub const ibiDrain = @import("../direct/i3c_ibi.zig").ra8_i3c_ibi_read;
pub const setHdrMode = @import("../direct/i3c_ibi.zig").ra8_i3c_set_hdr_mode;
pub const targetOpen = @import("../direct/i3c_ibi.zig").ra8_i3c_target_open;

pub const attachHandler = @import("../direct/i3c_life.zig").ra8_i3c_attach_handler;
pub const dispatch = @import("../direct/i3c_life.zig").ra8_i3c_dispatch;

pub fn recvCccInvalid(max_target_addr: u8, target_addr: u8, len: u8) bool {
    return target_addr > max_target_addr or len == 0;
}
pub const hdrModeInvalid = @import("../internal/i3c_ibi.zig").hdrModeInvalid;

pub const getStatusRaw = @import("../direct/i3c_ctl.zig").ra8_i3c_get_status;
pub const writeRaw = @import("../i3c_xfer.zig").ra8_i3c_write;
pub const readRaw = @import("../i3c_xfer.zig").ra8_i3c_read;
pub const transferRaw = @import("../i3c_xfer.zig").ra8_i3c_transfer;
pub const scanRaw = @import("../direct/i3c_i2c_mode.zig").ra8_i3c_scan;
pub const dynamicAddressAssignRaw = @import("../direct/i3c_ccc.zig").ra8_i3c_dynamic_address_assign;
pub const sendCccRaw = @import("../direct/i3c_ccc.zig").ra8_i3c_send_ccc;
pub const recvCccRaw = @import("../direct/i3c_ccc.zig").ra8_i3c_recv_ccc;

pub const Cfg = @import("../direct/i3c_life.zig").Cfg;

test "i3c facade exposes bus and i2c wrappers" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(@This(), "init"));
    try std.testing.expect(@hasDecl(@This(), "transfer"));
    try std.testing.expect(@hasDecl(@This(), "sendCcc"));
    try std.testing.expect(@hasDecl(@This(), "i2cWrite"));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade over the `ra8_hal` I3C/I2C controller and peripheral ABI.

const hal_common = @import("../hal_common.zig");
const hal_abi = @import("../ra8_hal.zig").abi;
const ccc_mod = @import("../internal/i3c_ccc.zig");
const i2c_mod = @import("../internal/i3c_i2c.zig");
const ibi_mod = @import("../internal/i3c_ibi.zig");
const periph_mod = @import("../internal/i3c_i2c_peripheral.zig");

pub const Target = ccc_mod.Target;
pub const I2cCfg = i2c_mod.Cfg;
pub const Ibi = ibi_mod.Ibi;
pub const PeripheralCfg = periph_mod.Cfg;

const ra8_i3c_init = hal_abi.ra8_i3c_init;
inline fn ra8_i3c_deinit(_p0: u8) u16 {
    const target = @import("../direct/i3c_life.zig").ra8_i3c_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_i3c_bus_enable(enable: bool) u16 {
    return @import("../direct.zig").ra8_i3c_bus_enable(enable);
}
inline fn ra8_i3c_set_address(addr: u32) u16 {
    return @import("../direct.zig").ra8_i3c_set_address(addr);
}
inline fn ra8_i3c_set_clock(channel: u8, bus_hz: u32, pclka_hz: u32) u16 {
    return @import("../direct.zig").ra8_i3c_set_clock(channel, bus_hz, pclka_hz);
}
inline fn ra8_i3c_get_status(out_mask: ?*u32) u16 {
    return @import("../direct.zig").ra8_i3c_get_status(out_mask);
}
inline fn ra8_i3c_clear_status(mask: u32) u16 {
    return @import("../direct.zig").ra8_i3c_clear_status(mask);
}
const ra8_i3c_write = hal_abi.ra8_i3c_write;
const ra8_i3c_read = hal_abi.ra8_i3c_read;
inline fn ra8_i3c_transfer(_p0: u8, _p1: u8, _p2: ?[*]const u8, _p3: u32, _p4: ?[*]u8, _p5: u32) u16 {
    const target = @import("../i3c_xfer.zig").ra8_i3c_transfer;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
}
inline fn ra8_i3c_scan(channel: u8, addr: u8, out_acked: ?*bool) u16 {
    return @import("../direct.zig").ra8_i3c_scan(channel, addr, out_acked);
}
inline fn ra8_i3c_dynamic_address_assign(targets: ?[*]Target, count: u8) u16 {
    return @import("../direct.zig").ra8_i3c_dynamic_address_assign(targets, count);
}
inline fn ra8_i3c_send_ccc(ccc: u8, target_addr: u8, payload: ?[*]const u8, len: u8) u16 {
    return @import("../direct.zig").ra8_i3c_send_ccc(ccc, target_addr, payload, len);
}
inline fn ra8_i3c_recv_ccc(ccc: u8, target_addr: u8, buf: ?[*]u8, max_len: u8, got_len: ?*u8) u16 {
    return @import("../direct.zig").ra8_i3c_recv_ccc(ccc, target_addr, buf, max_len, got_len);
}
inline fn ra8_i3c_ibi_enable(target_addr: u8) u16 {
    return @import("../direct.zig").ra8_i3c_ibi_enable(target_addr);
}
inline fn ra8_i3c_ibi_read(out_ibi: ?*Ibi) u16 {
    return @import("../direct.zig").ra8_i3c_ibi_read(out_ibi);
}
inline fn ra8_i3c_i2c_init(_p0: u8, _p1: ?*const I2cCfg) u16 {
    const target = @import("../i3c_i2c.zig").ra8_i3c_i2c_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_i3c_i2c_deinit(_p0: u8) u16 {
    const target = @import("../i3c_i2c.zig").ra8_i3c_i2c_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_i3c_i2c_write(_p0: u8, _p1: u8, _p2: ?[*]const u8, _p3: u32, _p4: bool) u16 {
    const target = @import("../i3c_i2c.zig").ra8_i3c_i2c_write;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
inline fn ra8_i3c_i2c_read(_p0: u8, _p1: u8, _p2: ?[*]u8, _p3: u32, _p4: bool) u16 {
    const target = @import("../i3c_i2c.zig").ra8_i3c_i2c_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}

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

test "i3c facade exposes bus and i2c wrappers" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(@This(), "init"));
    try std.testing.expect(@hasDecl(@This(), "transfer"));
    try std.testing.expect(@hasDecl(@This(), "sendCcc"));
    try std.testing.expect(@hasDecl(@This(), "i2cWrite"));
}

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

extern fn ra8_i3c_init(channel: u8, cfg: ?*const anyopaque) callconv(.c) u16;
extern fn ra8_i3c_deinit(channel: u8) callconv(.c) u16;
extern fn ra8_i3c_bus_enable(enable: bool) callconv(.c) u16;
extern fn ra8_i3c_set_address(addr: u32) callconv(.c) u16;
extern fn ra8_i3c_set_clock(channel: u8, bus_hz: u32, pclka_hz: u32) callconv(.c) u16;
extern fn ra8_i3c_get_status(out_mask: ?*u32) callconv(.c) u16;
extern fn ra8_i3c_clear_status(mask: u32) callconv(.c) u16;
extern fn ra8_i3c_write(channel: u8, addr: u8, data: ?[*]const u8, len: u32, restart: bool) callconv(.c) u16;
extern fn ra8_i3c_read(channel: u8, addr: u8, buf: ?[*]u8, len: u32, restart: bool) callconv(.c) u16;
extern fn ra8_i3c_transfer(channel: u8, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) callconv(.c) u16;
extern fn ra8_i3c_scan(channel: u8, addr: u8, out_acked: ?*bool) callconv(.c) u16;
extern fn ra8_i3c_dynamic_address_assign(targets: ?[*]Target, count: u8) callconv(.c) u16;
extern fn ra8_i3c_send_ccc(ccc: u8, target_addr: u8, payload: ?[*]const u8, len: u8) callconv(.c) u16;
extern fn ra8_i3c_recv_ccc(ccc: u8, target_addr: u8, buf: ?[*]u8, max_len: u8, got_len: ?*u8) callconv(.c) u16;
extern fn ra8_i3c_ibi_enable(target_addr: u8) callconv(.c) u16;
extern fn ra8_i3c_ibi_read(out_ibi: ?*Ibi) callconv(.c) u16;
extern fn ra8_i3c_i2c_init(channel: u8, cfg: ?*const I2cCfg) callconv(.c) u16;
extern fn ra8_i3c_i2c_deinit(channel: u8) callconv(.c) u16;
extern fn ra8_i3c_i2c_write(channel: u8, target_7b: u8, data: ?[*]const u8, len: u32, restart: bool) callconv(.c) u16;
extern fn ra8_i3c_i2c_read(channel: u8, target_7b: u8, buf: ?[*]u8, len: u32, restart: bool) callconv(.c) u16;

pub fn init(channel: u8, cfg: ?*const anyopaque) u16 {
    return ra8_i3c_init(channel, cfg);
}

pub fn deinit(channel: u8) u16 {
    return ra8_i3c_deinit(channel);
}

pub fn busEnable(enable: bool) u16 {
    return ra8_i3c_bus_enable(enable);
}

pub fn setAddress(addr: u32) u16 {
    return ra8_i3c_set_address(addr);
}

pub fn setClock(channel: u8, bus_hz: u32, pclka_hz: u32) u16 {
    return ra8_i3c_set_clock(channel, bus_hz, pclka_hz);
}

pub fn getStatus(out_mask: *u32) u16 {
    return ra8_i3c_get_status(out_mask);
}

pub fn clearStatus(mask: u32) u16 {
    return ra8_i3c_clear_status(mask);
}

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

pub fn ibiEnable(target_addr: u8) u16 {
    return ra8_i3c_ibi_enable(target_addr);
}

pub fn ibiRead(out_ibi: *Ibi) u16 {
    return ra8_i3c_ibi_read(out_ibi);
}

pub fn i2cInit(channel: u8, cfg: *const I2cCfg) u16 {
    return ra8_i3c_i2c_init(channel, cfg);
}

pub fn i2cDeinit(channel: u8) u16 {
    return ra8_i3c_i2c_deinit(channel);
}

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

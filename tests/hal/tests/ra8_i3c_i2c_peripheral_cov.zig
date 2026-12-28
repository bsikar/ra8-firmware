//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-extension tests for the IIC_B peripheral driver.

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part1_api");

const cov_ch0: u8 = 0;
const cov_ch_oor: u8 = 9;
const cov_addr_oor: u8 = 0x80;
const cov_byte_a: u8 = 0xA5;

test "ra8_i3c_i2c_peripheral_open addr > 0x7F" {
    const cfg_oor: c.Ra8I3cI2cPeripheralCfg = .{
        .peripheral_addr_7b = cov_addr_oor,
        .general_call = 0,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_i3c_i2c_peripheral_open(cov_ch0, &cfg_oor));
}

test "ra8_i3c_i2c_peripheral_close oor channel" {
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_i3c_i2c_peripheral_close(cov_ch_oor));
}

test "ra8_i3c_i2c_peripheral_send oor channel" {
    const data = [_]u8{cov_byte_a};
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_i3c_i2c_peripheral_send(cov_ch_oor, &data, 1));
}

test "ra8_i3c_i2c_peripheral_receive oor channel" {
    var buf: [1]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_i3c_i2c_peripheral_receive(cov_ch_oor, &buf, 1));
}

test "ra8_i3c_i2c_peripheral_status oor channel" {
    var mask: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_i3c_i2c_peripheral_status(cov_ch_oor, &mask));
}

test "ra8_i3c_i2c_peripheral_status BST.SPCNDDF -> stop" {
    c.ra8_fake_mmap_reset();
    const reg = c.i3c_i2c_regs(cov_ch0);
    reg.?.*.BST = @as(u32, c.k_ra8_i3c_i2c_msk_bst_spcnddf);
    var mask: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_i3c_i2c_peripheral_status(cov_ch0, &mask));
    try std.testing.expect((mask & @as(u8, c.k_ra8_i3c_i2c_peripheral_status_stop)) != 0);
}

test "ra8_i3c_i2c_peripheral_send NTST timeout" {
    c.ra8_fake_mmap_reset();
    const data = [_]u8{cov_byte_a};
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.direct.ra8_i3c_i2c_peripheral_send(cov_ch0, &data, 1));
}

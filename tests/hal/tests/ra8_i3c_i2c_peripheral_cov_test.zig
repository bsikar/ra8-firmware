//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-extension tests for the IIC_B peripheral driver.

const std = @import("std");
const c = @import("hal_part1_compat");

const k_cov_ch0: u8 = 0;
const k_cov_ch_oor: u8 = 9;
const k_cov_addr_oor: u8 = 0x80;
const k_cov_byte_a: u8 = 0xA5;

test "ra8_i3c_i2c_peripheral_open addr > 0x7F" {
    const cfg_oor: c.ra8_i3c_i2c_peripheral_cfg_t = .{
        .peripheral_addr_7b = k_cov_addr_oor,
        .general_call = 0,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i3c_i2c_peripheral_open(k_cov_ch0, &cfg_oor));
}

test "ra8_i3c_i2c_peripheral_close oor channel" {
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i3c_i2c_peripheral_close(k_cov_ch_oor));
}

test "ra8_i3c_i2c_peripheral_send oor channel" {
    const data = [_]u8{k_cov_byte_a};
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i3c_i2c_peripheral_send(k_cov_ch_oor, &data, 1));
}

test "ra8_i3c_i2c_peripheral_receive oor channel" {
    var buf: [1]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i3c_i2c_peripheral_receive(k_cov_ch_oor, &buf, 1));
}

test "ra8_i3c_i2c_peripheral_status oor channel" {
    var mask: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i3c_i2c_peripheral_status(k_cov_ch_oor, &mask));
}

test "ra8_i3c_i2c_peripheral_status BST.SPCNDDF -> stop" {
    c.ra8_fake_mmap_reset();
    const reg = c.i3c_i2c_regs(k_cov_ch0);
    reg.?.*.BST = @as(u32, c.k_ra8_i3c_i2c_msk_bst_spcnddf);
    var mask: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_i2c_peripheral_status(k_cov_ch0, &mask));
    try std.testing.expect((mask & @as(u8, c.k_ra8_i3c_i2c_peripheral_status_stop)) != 0);
}

test "ra8_i3c_i2c_peripheral_send NTST timeout" {
    c.ra8_fake_mmap_reset();
    const data = [_]u8{k_cov_byte_a};
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_i3c_i2c_peripheral_send(k_cov_ch0, &data, 1));
}

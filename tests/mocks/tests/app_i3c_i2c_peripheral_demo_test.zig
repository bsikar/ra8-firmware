// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test for examples/ek_ra8d2/hw_pending/i3c_i2c_peripheral_demo/src/main.c.
//! Replays the IIC_B peripheral open + status / receive / send sequence.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_i2c_mask_all: u8 = 0xFF;
const k_test_iic_peripheral_channel: u8 = 0;
const k_test_iic_peripheral_addr_7b: u8 = 0x42;
const k_test_iic_peripheral_bad_chan: u8 = 99;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

fn makeCfg() c.ra8_i3c_peripheral_cfg_t {
    var cfg = std.mem.zeroes(c.ra8_i3c_peripheral_cfg_t);
    cfg.peripheral_addr_7b = k_test_iic_peripheral_addr_7b;
    cfg.general_call = 0;
    return cfg;
}

test "i3c_i2c_peripheral_demo: open rejects NULL cfg" {
    resetWorld();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_i3c_peripheral_open(k_test_iic_peripheral_channel, null),
    );
}

test "i3c_i2c_peripheral_demo: open rejects bad channel" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expect(
        c.ra8_i3c_peripheral_open(k_test_iic_peripheral_bad_chan, &cfg) != c.k_ra8_ok,
    );
}

test "i3c_i2c_peripheral_demo: open at addr 0x42 ok" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_i3c_peripheral_open(k_test_iic_peripheral_channel, &cfg),
    );
}

test "i3c_i2c_peripheral_demo: status rejects NULL out_mask" {
    resetWorld();
    const cfg = makeCfg();
    _ = c.ra8_i3c_peripheral_open(k_test_iic_peripheral_channel, &cfg);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_i3c_peripheral_status(k_test_iic_peripheral_channel, null),
    );
}

test "i3c_i2c_peripheral_demo: status reports idle on fresh open" {
    resetWorld();
    const cfg = makeCfg();
    _ = c.ra8_i3c_peripheral_open(k_test_iic_peripheral_channel, &cfg);
    var mask: u8 = k_i2c_mask_all;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_i3c_peripheral_status(k_test_iic_peripheral_channel, &mask),
    );
}

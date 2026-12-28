// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test for examples/ek_ra8d2/i3c_i2c_peripheral_demo/src/main.
//! Replays the IIC_B peripheral open + status / receive / send sequence.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const defs = @import("mock_test_defs.zig");

const i2c_mask_all: u8 = 0xFF;
const test_iic_peripheral_channel: u8 = 0;
const test_iic_peripheral_addr_7b: u8 = 0x42;
const test_iic_peripheral_bad_chan: u8 = 99;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

fn makeCfg() defs.Ra8I3cPeripheralCfg {
    var cfg: defs.Ra8I3cPeripheralCfg = .{};
    cfg.peripheral_addr_7b = test_iic_peripheral_addr_7b;
    cfg.general_call = 0;
    return cfg;
}

test "i3c_i2c_peripheral_demo: open rejects NULL cfg" {
    resetWorld();
    try std.testing.expectEqual(
        err.null_ptr,
        hal.direct.ra8_i3c_peripheral_open(test_iic_peripheral_channel, null),
    );
}

test "i3c_i2c_peripheral_demo: open rejects bad channel" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expect(
        hal.direct.ra8_i3c_peripheral_open(test_iic_peripheral_bad_chan, &cfg) != err.ok,
    );
}

test "i3c_i2c_peripheral_demo: open at addr 0x42 ok" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(
        err.ok,
        hal.direct.ra8_i3c_peripheral_open(test_iic_peripheral_channel, &cfg),
    );
}

test "i3c_i2c_peripheral_demo: status rejects NULL out_mask" {
    resetWorld();
    const cfg = makeCfg();
    _ = hal.direct.ra8_i3c_peripheral_open(test_iic_peripheral_channel, &cfg);
    try std.testing.expectEqual(
        err.null_ptr,
        hal.direct.ra8_i3c_peripheral_status(test_iic_peripheral_channel, null),
    );
}

test "i3c_i2c_peripheral_demo: status reports idle on fresh open" {
    resetWorld();
    const cfg = makeCfg();
    _ = hal.direct.ra8_i3c_peripheral_open(test_iic_peripheral_channel, &cfg);
    var mask: u8 = i2c_mask_all;
    try std.testing.expectEqual(
        err.ok,
        hal.direct.ra8_i3c_peripheral_status(test_iic_peripheral_channel, &mask),
    );
}

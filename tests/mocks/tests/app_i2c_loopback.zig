// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: RIIC (ra8_i2c) init + scan path mirrors i2c_loopback main.

const std = @import("std");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const defs = @import("mock_test_defs.zig");
const fw_core = @import("fw_core");

const test_i2c_app_bus_hz: u32 = 100_000;
const test_i2c_app_pclkb_hz: u32 = 62_500_000;

const test_i2c_app_channel: u8 = 1;
const test_i2c_app_probe_addr: u8 = 0x43;
const test_i2c_app_bad_channel: u8 = 99;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

fn makeCfg() defs.Ra8I2cCfg {
    var cfg: defs.Ra8I2cCfg = .{ .bus_hz = 0, .pclkb_hz = 0 };
    cfg.bus_hz = test_i2c_app_bus_hz;
    cfg.pclkb_hz = test_i2c_app_pclkb_hz;
    return cfg;
}

// Golden path: RIIC ch1 init succeeds.
test "i2c_loopback: ra8_i2c ch1 init ok" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_mstp_init());
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_init(test_i2c_app_channel, &cfg));
}

// NULL config rejected by ra8_i2c_init.
test "i2c_loopback: NULL cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_i2c_init(test_i2c_app_channel, null));
}

// Bad channel rejected by ra8_i2c_init.
test "i2c_loopback: bad channel rejected" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expect(hal.abi.ra8_i2c_init(test_i2c_app_bad_channel, &cfg) != err.ok);
}

// ra8_i2c_scan with NULL out_acked is rejected.
test "i2c_loopback: scan rejects NULL out_acked" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_init(test_i2c_app_channel, &cfg));
    try std.testing.expect(
        hal.abi.ra8_i2c_scan(test_i2c_app_channel, test_i2c_app_probe_addr, null) != err.ok,
    );
}

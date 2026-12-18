// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: RIIC (ra8_i2c) init + scan path mirrors i2c_loopback main.

const std = @import("std");
const c = @import("mocks_part1_compat");
const fw_core = @import("fw_core");

const k_test_i2c_app_bus_hz: u32 = 100_000;
const k_test_i2c_app_pclkb_hz: u32 = 62_500_000;

const k_test_i2c_app_channel: u8 = 1;
const k_test_i2c_app_probe_addr: u8 = 0x43;
const k_test_i2c_app_bad_channel: u8 = 99;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

fn makeCfg() c.ra8_i2c_cfg_t {
    var cfg = std.mem.zeroes(c.ra8_i2c_cfg_t);
    cfg.bus_hz = k_test_i2c_app_bus_hz;
    cfg.pclkb_hz = k_test_i2c_app_pclkb_hz;
    return cfg;
}

// Golden path: RIIC ch1 init succeeds.
test "i2c_loopback: ra8_i2c ch1 init ok" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_test_i2c_app_channel, &cfg));
}

// NULL config rejected by ra8_i2c_init.
test "i2c_loopback: NULL cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i2c_init(k_test_i2c_app_channel, null));
}

// Bad channel rejected by ra8_i2c_init.
test "i2c_loopback: bad channel rejected" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expect(c.ra8_i2c_init(k_test_i2c_app_bad_channel, &cfg) != c.k_ra8_ok);
}

// ra8_i2c_scan with NULL out_acked is rejected.
test "i2c_loopback: scan rejects NULL out_acked" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_test_i2c_app_channel, &cfg));
    try std.testing.expect(
        c.ra8_i2c_scan(k_test_i2c_app_channel, k_test_i2c_app_probe_addr, null) != c.k_ra8_ok,
    );
}

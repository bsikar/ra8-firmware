// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: IIC_B init + scan path mirrors i3c_loopback main.

const std = @import("std");
const c = @import("mocks_part1_compat");
const fw_core = @import("fw_core");

const k_test_i3c_app_bus_hz: u32 = 100_000;
const k_test_i3c_app_pclka_hz: u32 = 125_000_000;

const k_test_i3c_app_channel: u8 = 0;
const k_test_i3c_app_probe_addr: u8 = 0x43;
const k_test_i3c_app_bad_channel: u8 = 99;

const k_test_i3c_app_pin_scl: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_4) << 8) | @as(u16, c.k_ra8_pin_0);
const k_test_i3c_app_pin_sda: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_4) << 8) | @as(u16, c.k_ra8_pin_1);

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

fn makeCfg() c.ra8_i3c_cfg_t {
    var cfg = std.mem.zeroes(c.ra8_i3c_cfg_t);
    cfg.mode = c.k_ra8_i3c_mode_i2c;
    cfg.bus_hz = k_test_i3c_app_bus_hz;
    cfg.pclka_hz = k_test_i3c_app_pclka_hz;
    return cfg;
}

// Golden-path bring-up replays main.c i2c_demo_setup_or_halt.
test "i3c_loopback: PFS + iic_b_init ok" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_pfs_route_peripheral(k_test_i3c_app_pin_scl, c.k_ra8_psel_iic, "test.scl0"),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_pfs_route_peripheral(k_test_i3c_app_pin_sda, c.k_ra8_psel_iic, "test.sda0"),
    );
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_init(k_test_i3c_app_channel, &cfg));
}

// NULL config rejected by ra8_i3c_init.
test "i3c_loopback: NULL cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i3c_init(k_test_i3c_app_channel, null));
}

// Bad channel rejected by ra8_i3c_init.
test "i3c_loopback: bad channel rejected" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expect(c.ra8_i3c_init(k_test_i3c_app_bad_channel, &cfg) != c.k_ra8_ok);
}

// ra8_i3c_scan with NULL out_acked is rejected.
test "i3c_loopback: scan rejects NULL out_acked" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_init(k_test_i3c_app_channel, &cfg));
    try std.testing.expect(
        c.ra8_i3c_scan(k_test_i3c_app_channel, k_test_i3c_app_probe_addr, null) != c.k_ra8_ok,
    );
}

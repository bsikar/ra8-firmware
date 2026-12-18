// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: RIIC + I3C coexistence mirrors i2c_i3c_combined main.

const std = @import("std");
const c = @import("mocks_part1_compat");
const fw_core = @import("fw_core");

const k_combo_test_bus_hz: u32 = 100_000;
const k_combo_test_pclka_hz: u32 = 125_000_000;
const k_combo_test_pclkb_hz: u32 = 62_500_000;

const k_combo_test_i2c_ch: u8 = 1;
const k_combo_test_i3c_ch: u8 = 0;
const k_combo_test_probe: u8 = 0x43;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_mstp_init();
}

fn makeI2cCfg() c.ra8_i2c_cfg_t {
    var cfg = std.mem.zeroes(c.ra8_i2c_cfg_t);
    cfg.bus_hz = k_combo_test_bus_hz;
    cfg.pclkb_hz = k_combo_test_pclkb_hz;
    return cfg;
}

fn makeI3cCfg() c.ra8_i3c_cfg_t {
    var cfg = std.mem.zeroes(c.ra8_i3c_cfg_t);
    cfg.mode = c.k_ra8_i3c_mode_i2c;
    cfg.bus_hz = k_combo_test_bus_hz;
    cfg.pclka_hz = k_combo_test_pclka_hz;
    return cfg;
}

// MC/DC: Decision `ra8_i2c_init()==ok && ra8_i3c_init()==ok`.
test "i2c_i3c_combined: RIIC ch1 + I3C ch0 init ok" {
    resetWorld();
    const i2c_cfg = makeI2cCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_combo_test_i2c_ch, &i2c_cfg));
    const i3c_cfg = makeI3cCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_init(k_combo_test_i3c_ch, &i3c_cfg));
}

// MC/DC: Decision `out_acked == nullptr` in each scan.
test "i2c_i3c_combined: both scans reject NULL out_acked" {
    resetWorld();
    const i2c_cfg = makeI2cCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_combo_test_i2c_ch, &i2c_cfg));
    try std.testing.expect(c.ra8_i2c_scan(k_combo_test_i2c_ch, k_combo_test_probe, null) != c.k_ra8_ok);
    const i3c_cfg = makeI3cCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_init(k_combo_test_i3c_ch, &i3c_cfg));
    try std.testing.expect(c.ra8_i3c_scan(k_combo_test_i3c_ch, k_combo_test_probe, null) != c.k_ra8_ok);
}

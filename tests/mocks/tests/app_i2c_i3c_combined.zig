// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: RIIC + I3C coexistence mirrors i2c_i3c_combined main.

const std = @import("std");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const defs = @import("mock_test_defs.zig");
const fw_core = @import("fw_core");

const combo_test_bus_hz: u32 = 100_000;
const combo_test_pclka_hz: u32 = 125_000_000;
const combo_test_pclkb_hz: u32 = 62_500_000;

const combo_test_i2c_ch: u8 = 1;
const combo_test_i3c_ch: u8 = 0;
const combo_test_probe: u8 = 0x43;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = hal.abi.ra8_mstp_init();
}

fn makeI2cCfg() defs.Ra8I2cCfg {
    var cfg: defs.Ra8I2cCfg = .{ .bus_hz = 0, .pclkb_hz = 0 };
    cfg.bus_hz = combo_test_bus_hz;
    cfg.pclkb_hz = combo_test_pclkb_hz;
    return cfg;
}

fn makeI3cCfg() defs.Ra8I3cCfg {
    var cfg: defs.Ra8I3cCfg = .{};
    cfg.mode = defs.ra8_i3c_mode_i2c;
    cfg.bus_hz = combo_test_bus_hz;
    cfg.pclka_hz = combo_test_pclka_hz;
    return cfg;
}

// MC/DC: Decision `ra8_i2c_init()==ok && ra8_i3c_init()==ok`.
test "i2c_i3c_combined: RIIC ch1 + I3C ch0 init ok" {
    resetWorld();
    const i2c_cfg = makeI2cCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_init(combo_test_i2c_ch, &i2c_cfg));
    const i3c_cfg = makeI3cCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i3c_init(combo_test_i3c_ch, &i3c_cfg));
}

// MC/DC: Decision `out_acked == nullptr` in each scan.
test "i2c_i3c_combined: both scans reject NULL out_acked" {
    resetWorld();
    const i2c_cfg = makeI2cCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_init(combo_test_i2c_ch, &i2c_cfg));
    try std.testing.expect(hal.abi.ra8_i2c_scan(combo_test_i2c_ch, combo_test_probe, null) != err.ok);
    const i3c_cfg = makeI3cCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i3c_init(combo_test_i3c_ch, &i3c_cfg));
    try std.testing.expect(hal.direct.ra8_i3c_scan(combo_test_i3c_ch, combo_test_probe, null) != err.ok);
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: IIC_B init + scan path mirrors i3c_loopback main.

const std = @import("std");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const defs = @import("mock_test_defs.zig");
const fw_core = @import("fw_core");

const test_i3c_app_bus_hz: u32 = 100_000;
const test_i3c_app_pclka_hz: u32 = 125_000_000;

const test_i3c_app_channel: u8 = 0;
const test_i3c_app_probe_addr: u8 = 0x43;
const test_i3c_app_bad_channel: u8 = 99;

const test_i3c_app_pin_scl: defs.Ra8PortPin = (@as(u16, defs.ra8_port_4) << 8) | @as(u16, defs.ra8_pin_0);
const test_i3c_app_pin_sda: defs.Ra8PortPin = (@as(u16, defs.ra8_port_4) << 8) | @as(u16, defs.ra8_pin_1);

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

fn makeCfg() defs.Ra8I3cCfg {
    var cfg: defs.Ra8I3cCfg = .{};
    cfg.mode = defs.ra8_i3c_mode_i2c;
    cfg.bus_hz = test_i3c_app_bus_hz;
    cfg.pclka_hz = test_i3c_app_pclka_hz;
    return cfg;
}

// Golden-path bring-up replays main.zig i2c_demo_setup_or_halt.
test "i3c_loopback: PFS + iic_b_init ok" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_pfs_route_peripheral(test_i3c_app_pin_scl, defs.ra8_psel_iic, "test.scl0"),
    );
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_pfs_route_peripheral(test_i3c_app_pin_sda, defs.ra8_psel_iic, "test.sda0"),
    );
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i3c_init(test_i3c_app_channel, &cfg));
}

// NULL config rejected by ra8_i3c_init.
test "i3c_loopback: NULL cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_i3c_init(test_i3c_app_channel, null));
}

// Bad channel rejected by ra8_i3c_init.
test "i3c_loopback: bad channel rejected" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expect(hal.abi.ra8_i3c_init(test_i3c_app_bad_channel, &cfg) != err.ok);
}

// ra8_i3c_scan with NULL out_acked is rejected.
test "i3c_loopback: scan rejects NULL out_acked" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i3c_init(test_i3c_app_channel, &cfg));
    try std.testing.expect(
        hal.direct.ra8_i3c_scan(test_i3c_app_channel, test_i3c_app_probe_addr, null) != err.ok,
    );
}

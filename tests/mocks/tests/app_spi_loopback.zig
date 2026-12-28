// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: SPI_B init + SPCR2.SPLP loopback bit + xfer8.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");

const test_spi_app_baud_hz: u32 = 1_000_000;
const test_spi_app_pclka_hz: u32 = 125_000_000;
const test_spi_app_channel: u8 = 0;
const test_spi_app_bad_channel: u8 = 99;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

// MC/DC: Decision `ra8_spi_init != ok` (valid vector).
test "spi_loopback: ra8_spi_init ok" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_mstp_init());
    const cfg: defs.Ra8SpiCfg = .{
        .baud_hz = test_spi_app_baud_hz,
        .pclka_hz = test_spi_app_pclka_hz,
        .mode = defs.ra8_spi_mode_0,
        .lsb_first = false,
        .loopback = false,
    };
    try std.testing.expectEqual(err.ok, hal.abi.ra8_spi_init(test_spi_app_channel, &cfg));
}

// MC/DC: Decision `cfg->loopback ? SPLP : 0` (loopback=true vector).
test "spi_loopback: SPCR2.SPLP programmed by init" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_mstp_init());
    const cfg: defs.Ra8SpiCfg = .{
        .baud_hz = test_spi_app_baud_hz,
        .pclka_hz = test_spi_app_pclka_hz,
        .mode = defs.ra8_spi_mode_0,
        .lsb_first = false,
        .loopback = true,
    };
    try std.testing.expectEqual(err.ok, hal.abi.ra8_spi_init(test_spi_app_channel, &cfg));
    const reg = soc.spi.ra8_spi(test_spi_app_channel);
    try std.testing.expect(reg != null);
    try std.testing.expect((reg.?.SPCR2 & @as(u32, soc.spi.ra8_spcr2_mask_splp2)) != 0);
}

// MC/DC: Decision `cfg == nullptr` (NULL vector).
test "spi_loopback: NULL cfg rejected" {
    resetWorld();
    try std.testing.expect(hal.abi.ra8_spi_init(test_spi_app_channel, null) != err.ok);
}

// MC/DC: Decision `channel out-of-range` (out-of-range vector).
test "spi_loopback: bad channel rejected" {
    resetWorld();
    const cfg: defs.Ra8SpiCfg = .{
        .baud_hz = test_spi_app_baud_hz,
        .pclka_hz = test_spi_app_pclka_hz,
        .mode = defs.ra8_spi_mode_0,
        .lsb_first = false,
        .loopback = false,
    };
    try std.testing.expect(hal.abi.ra8_spi_init(test_spi_app_bad_channel, &cfg) != err.ok);
}

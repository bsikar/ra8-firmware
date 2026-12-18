// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: SPI_B init + SPCR2.SPLP loopback bit + xfer8.

const std = @import("std");
const c = @import("mocks_part2_compat");

const k_test_spi_app_baud_hz: u32 = 1_000_000;
const k_test_spi_app_pclka_hz: u32 = 125_000_000;
const k_test_spi_app_channel: u8 = 0;
const k_test_spi_app_bad_channel: u8 = 99;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

// MC/DC: Decision `ra8_spi_init != ok` (valid vector).
test "spi_loopback: ra8_spi_init ok" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    const cfg: c.ra8_spi_cfg_t = .{
        .baud_hz = k_test_spi_app_baud_hz,
        .pclka_hz = k_test_spi_app_pclka_hz,
        .mode = c.k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_spi_init(k_test_spi_app_channel, &cfg));
}

// MC/DC: Decision `cfg->loopback ? SPLP : 0` (loopback=true vector).
test "spi_loopback: SPCR2.SPLP programmed by init" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    const cfg: c.ra8_spi_cfg_t = .{
        .baud_hz = k_test_spi_app_baud_hz,
        .pclka_hz = k_test_spi_app_pclka_hz,
        .mode = c.k_ra8_spi_mode_0,
        .lsb_first = false,
        .loopback = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_spi_init(k_test_spi_app_channel, &cfg));
    const reg = c.ra8_spi(k_test_spi_app_channel);
    try std.testing.expect(reg != null);
    try std.testing.expect((reg.?.SPCR2 & @as(u32, c.k_ra8_spcr2_mask_splp2)) != 0);
}

// MC/DC: Decision `cfg == nullptr` (NULL vector).
test "spi_loopback: NULL cfg rejected" {
    resetWorld();
    try std.testing.expect(c.ra8_spi_init(k_test_spi_app_channel, null) != c.k_ra8_ok);
}

// MC/DC: Decision `channel out-of-range` (out-of-range vector).
test "spi_loopback: bad channel rejected" {
    resetWorld();
    const cfg: c.ra8_spi_cfg_t = .{
        .baud_hz = k_test_spi_app_baud_hz,
        .pclka_hz = k_test_spi_app_pclka_hz,
        .mode = c.k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expect(c.ra8_spi_init(k_test_spi_app_bad_channel, &cfg) != c.k_ra8_ok);
}

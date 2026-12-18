//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage tests for the SPI_B target-mode SPCMD encoding paths.

const std = @import("std");
const c = @import("hal_part2_compat");

const k_cov_channel_0: u8 = 0;
const k_cov_spcmd_mode1: u32 = 0x00070001;
const k_cov_spcmd_mode2: u32 = 0x00070002;
const k_cov_spcmd_mode3: u32 = 0x00070003;
const k_cov_spcmd_mode0_lsbf: u32 = 0x00071000;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

test "spi_b_target_cov: mode 1 -> SPCMD[0] has CPHA set" {
    prep();
    const cfg: c.ra8_spi_cfg_t = .{
        .baud_hz = 0,
        .pclka_hz = 0,
        .mode = c.k_ra8_spi_mode_1,
        .lsb_first = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_spi_b_target_init(k_cov_channel_0, &cfg));
    try std.testing.expectEqual(k_cov_spcmd_mode1, c.ra8_spi(k_cov_channel_0).*.SPCMD[0]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_spi_deinit(k_cov_channel_0));
}

test "spi_b_target_cov: mode 2 -> SPCMD[0] has CPOL set" {
    prep();
    const cfg: c.ra8_spi_cfg_t = .{
        .baud_hz = 0,
        .pclka_hz = 0,
        .mode = c.k_ra8_spi_mode_2,
        .lsb_first = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_spi_b_target_init(k_cov_channel_0, &cfg));
    try std.testing.expectEqual(k_cov_spcmd_mode2, c.ra8_spi(k_cov_channel_0).*.SPCMD[0]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_spi_deinit(k_cov_channel_0));
}

test "spi_b_target_cov: mode 3 -> SPCMD[0] has CPHA and CPOL set" {
    prep();
    const cfg: c.ra8_spi_cfg_t = .{
        .baud_hz = 0,
        .pclka_hz = 0,
        .mode = c.k_ra8_spi_mode_3,
        .lsb_first = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_spi_b_target_init(k_cov_channel_0, &cfg));
    try std.testing.expectEqual(k_cov_spcmd_mode3, c.ra8_spi(k_cov_channel_0).*.SPCMD[0]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_spi_deinit(k_cov_channel_0));
}

test "spi_b_target_cov: lsb_first=true -> SPCMD[0] has LSBF set" {
    prep();
    const cfg: c.ra8_spi_cfg_t = .{
        .baud_hz = 0,
        .pclka_hz = 0,
        .mode = c.k_ra8_spi_mode_0,
        .lsb_first = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_spi_b_target_init(k_cov_channel_0, &cfg));
    try std.testing.expectEqual(k_cov_spcmd_mode0_lsbf, c.ra8_spi(k_cov_channel_0).*.SPCMD[0]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_spi_deinit(k_cov_channel_0));
}

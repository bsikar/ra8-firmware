//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage tests for the SPI_B target-mode SPCMD encoding paths.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const cov_channel_0: u8 = 0;
const cov_spcmd_mode1: u32 = 0x00070001;
const cov_spcmd_mode2: u32 = 0x00070002;
const cov_spcmd_mode3: u32 = 0x00070003;
const cov_spcmd_mode0_lsbf: u32 = 0x00071000;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

test "spi_b_target_cov: mode 1 -> SPCMD[0] has CPHA set" {
    prep();
    const cfg: ht.Ra8SpiCfg = .{
        .baud_hz = 0,
        .pclka_hz = 0,
        .mode = ht.ra8_spi_mode_1,
        .lsb_first = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_b_target_init(cov_channel_0, &cfg));
    try std.testing.expectEqual(cov_spcmd_mode1, soc.spi.ra8_spi(cov_channel_0).?.*.SPCMD[0]);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(cov_channel_0));
}

test "spi_b_target_cov: mode 2 -> SPCMD[0] has CPOL set" {
    prep();
    const cfg: ht.Ra8SpiCfg = .{
        .baud_hz = 0,
        .pclka_hz = 0,
        .mode = ht.ra8_spi_mode_2,
        .lsb_first = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_b_target_init(cov_channel_0, &cfg));
    try std.testing.expectEqual(cov_spcmd_mode2, soc.spi.ra8_spi(cov_channel_0).?.*.SPCMD[0]);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(cov_channel_0));
}

test "spi_b_target_cov: mode 3 -> SPCMD[0] has CPHA and CPOL set" {
    prep();
    const cfg: ht.Ra8SpiCfg = .{
        .baud_hz = 0,
        .pclka_hz = 0,
        .mode = ht.ra8_spi_mode_3,
        .lsb_first = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_b_target_init(cov_channel_0, &cfg));
    try std.testing.expectEqual(cov_spcmd_mode3, soc.spi.ra8_spi(cov_channel_0).?.*.SPCMD[0]);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(cov_channel_0));
}

test "spi_b_target_cov: lsb_first=true -> SPCMD[0] has LSBF set" {
    prep();
    const cfg: ht.Ra8SpiCfg = .{
        .baud_hz = 0,
        .pclka_hz = 0,
        .mode = ht.ra8_spi_mode_0,
        .lsb_first = true,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_b_target_init(cov_channel_0, &cfg));
    try std.testing.expectEqual(cov_spcmd_mode0_lsbf, soc.spi.ra8_spi(cov_channel_0).?.*.SPCMD[0]);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(cov_channel_0));
}

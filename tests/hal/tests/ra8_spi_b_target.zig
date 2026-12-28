//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the SPI_B target (peripheral) mode driver.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const t_rx_unset: u8 = 0xEE;
const test_channel_0: u8 = 0;
const test_channel_oor: u8 = 2;
const test_tx_byte: u8 = 0xA5;
const test_tx_alt: u8 = 0x5A;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn initTargetCh0() !void {
    const cfg: ht.Ra8SpiCfg = .{
        .baud_hz = 0,
        .pclka_hz = 0,
        .mode = ht.ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_b_target_init(test_channel_0, &cfg));
}

test "spi_b_target: SPCR register image after init" {
    prep();
    try initTargetCh0();

    const spcr = soc.spi.ra8_spi(test_channel_0).?.*.SPCR;
    try std.testing.expect((spcr & @as(u32, soc.spi.ra8_spcr_mask_spe)) != 0);
    try std.testing.expect((spcr & @as(u32, soc.spi.ra8_spcr_mask_modfen)) != 0);
    try std.testing.expectEqual(@as(u32, 0), spcr & @as(u32, soc.spi.ra8_spcr_mask_mstr));
    try std.testing.expectEqual(@as(u32, 0), spcr & @as(u32, soc.spi.ra8_spcr_mask_sckase));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b_target: xfer roundtrip -- SPSR pre-staged" {
    prep();
    try initTargetCh0();

    soc.spi.ra8_spi(test_channel_0).?.*.SPSR = @as(u32, soc.spi.ra8_spsr_mask_sptef) | @as(u32, soc.spi.ra8_spsr_mask_sprf);

    var rx: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_b_target_xfer(test_channel_0, test_tx_byte, &rx));
    try std.testing.expectEqual(@as(u32, test_tx_byte), soc.spi.ra8_spi(test_channel_0).?.*.SPDR);
    try std.testing.expectEqual(test_tx_byte, rx);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b_target: init null cfg -> k_ra8_err_null_ptr" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_b_target_init(test_channel_0, null));
}

test "spi_b_target: init OOR channel -> k_ra8_err_invalid_arg" {
    prep();
    const cfg: ht.Ra8SpiCfg = .{
        .baud_hz = 0,
        .pclka_hz = 0,
        .mode = ht.ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_b_target_init(test_channel_oor, &cfg));
}

test "spi_b_target: xfer OOR channel -> k_ra8_err_null_ptr" {
    prep();
    var rx: u8 = 0;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_b_target_xfer(test_channel_oor, test_tx_byte, &rx));
}

test "spi_b_target: xfer null rx -> k_ra8_ok (discard)" {
    prep();
    try initTargetCh0();

    soc.spi.ra8_spi(test_channel_0).?.*.SPSR = @as(u32, soc.spi.ra8_spsr_mask_sptef) | @as(u32, soc.spi.ra8_spsr_mask_sprf);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_b_target_xfer(test_channel_0, test_tx_alt, null));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b_target: SPSR wait armed to fail -> timeout on SPTEF" {
    prep();
    try initTargetCh0();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.spi.ra8_spi(test_channel_0).?.*.SPSR));

    var rx: u8 = 0;
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_spi_b_target_xfer(test_channel_0, test_tx_byte, &rx));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b_target: SPSR wait armed to fail -> timeout, rx untouched" {
    prep();
    try initTargetCh0();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.spi.ra8_spi(test_channel_0).?.*.SPSR));

    var rx: u8 = t_rx_unset;
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_spi_b_target_xfer(test_channel_0, test_tx_byte, &rx));
    try std.testing.expectEqual(@as(u8, 0xEE), rx);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

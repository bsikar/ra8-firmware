//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the SCI Simple-SPI controller driver.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const spi_test_ch: u8 = 0;
const spi_test_ch_alt: u8 = 3;
const spi_test_ch_bad: u8 = 99;
const spi_test_baud: u32 = 1000000;
const spi_test_pclk: u32 = 60000000;
const spi_test_baud_slow: u32 = 1;
const spi_test_baud_fast: u32 = 20000000;
const spi_test_baud_zero: u32 = 0;
const spi_test_tx_byte: u8 = 0xA5;
const spi_test_rx_byte: u8 = 0x5A;

const spi_cfg: ht.Ra8SciSpiCfg = .{
    .baud_hz = spi_test_baud,
    .pclk_hz = spi_test_pclk,
    .mode = ht.ra8_spi_mode_0,
    .lsb_first = false,
};

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn seedReady(channel: u8) void {
    soc.sci.ra8_sci(channel).?.*.CSR = (@as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_tdre)) |
        (@as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_rdrf));
}

test "ra8_sci_spi_init: mode 0 enables TE+RE in Simple-SPI mode" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_init(spi_test_ch, &spi_cfg));

    const reg = soc.sci.ra8_sci(spi_test_ch);
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_te))) != 0);
    try std.testing.expect((reg.?.*.CCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr0_bit_re))) != 0);
    const mod = (reg.?.*.CCR3 >> @intCast(soc.sci.ra8_sci_ccr3_shift_mod)) & 0x7;
    try std.testing.expectEqual(@as(u32, soc.sci.ra8_sci_ccr3_mod_simple_spi), mod);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR3 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr3_bit_cpol)));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR3 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr3_bit_cpha)));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CCR3 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr3_bit_lsbf)));
}

test "ra8_sci_spi_init: mode 3 + LSB-first sets CPOL, CPHA, LSBF" {
    prep();
    const cfg: ht.Ra8SciSpiCfg = .{
        .baud_hz = spi_test_baud,
        .pclk_hz = spi_test_pclk,
        .mode = ht.ra8_spi_mode_3,
        .lsb_first = true,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_init(spi_test_ch, &cfg));

    const reg = soc.sci.ra8_sci(spi_test_ch);
    try std.testing.expect((reg.?.*.CCR3 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr3_bit_cpol))) != 0);
    try std.testing.expect((reg.?.*.CCR3 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr3_bit_cpha))) != 0);
    try std.testing.expect((reg.?.*.CCR3 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr3_bit_lsbf))) != 0);
}

test "ra8_sci_spi_init: null cfg / bad channel / zero baud rejected" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_spi_init(spi_test_ch, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_spi_init(spi_test_ch_bad, &spi_cfg));

    const cfg_zero: ht.Ra8SciSpiCfg = .{
        .baud_hz = spi_test_baud_zero,
        .pclk_hz = spi_test_pclk,
        .mode = ht.ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_spi_init(spi_test_ch, &cfg_zero));
}

test "ra8_sci_spi_set_clock: normal / clamp / fast rate resolution" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_init(spi_test_ch, &spi_cfg));

    const reg = soc.sci.ra8_sci(spi_test_ch);
    reg.?.*.CCR2 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_set_clock(spi_test_ch, spi_test_baud, spi_test_pclk));
    try std.testing.expect(reg.?.*.CCR2 != 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_set_clock(spi_test_ch, spi_test_baud_slow, spi_test_pclk));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_set_clock(spi_test_ch, spi_test_baud_fast, spi_test_pclk));
}

test "ra8_sci_spi_set_clock: bad channel + zero baud rejected" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_init(spi_test_ch, &spi_cfg));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_spi_set_clock(spi_test_ch_bad, spi_test_baud, spi_test_pclk));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_spi_set_clock(spi_test_ch, spi_test_baud_zero, spi_test_pclk));
}

test "ra8_sci_spi_deinit: clears CCR0 and releases MSTP" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_init(spi_test_ch_alt, &spi_cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_deinit(spi_test_ch_alt));
    try std.testing.expectEqual(@as(u32, 0), soc.sci.ra8_sci(spi_test_ch_alt).?.*.CCR0);

    var stopped: bool = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_is_stopped(soc.mstp.ra8_mstp_sci3, &stopped));
    try std.testing.expect(stopped);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_spi_deinit(spi_test_ch_bad));
}

test "ra8_sci_spi_xfer8: full-duplex frame round trip" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_init(spi_test_ch, &spi_cfg));

    const reg = soc.sci.ra8_sci(spi_test_ch);
    seedReady(spi_test_ch);
    reg.?.*.RDR = spi_test_rx_byte;

    var rx: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_xfer8(spi_test_ch, spi_test_tx_byte, &rx));
    try std.testing.expectEqual(@as(u32, spi_test_tx_byte), reg.?.*.TDR & 0xFF);
    try std.testing.expectEqual(spi_test_rx_byte, rx);

    seedReady(spi_test_ch);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_xfer8(spi_test_ch, spi_test_tx_byte, null));
}

test "ra8_sci_spi_xfer8: bad channel rejected" {
    prep();
    var rx: u8 = 0;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_spi_xfer8(spi_test_ch_bad, spi_test_tx_byte, &rx));
}

test "ra8_sci_spi_xfer8: TDRE poll times out" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_init(spi_test_ch, &spi_cfg));

    soc.sci.ra8_sci(spi_test_ch).?.*.CSR = 0;
    var rx: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.sci.ra8_sci(spi_test_ch).?.*.CSR));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_sci_spi_xfer8(spi_test_ch, spi_test_tx_byte, &rx));
}

test "ra8_sci_spi_xfer8: CSR poll times out despite a staged bit" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_init(spi_test_ch, &spi_cfg));

    soc.sci.ra8_sci(spi_test_ch).?.*.CSR = @as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_tdre);
    var rx: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.sci.ra8_sci(spi_test_ch).?.*.CSR));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_sci_spi_xfer8(spi_test_ch, spi_test_tx_byte, &rx));
}

test "ra8_sci_spi_xfer: multi-byte full-duplex loop" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_init(spi_test_ch, &spi_cfg));

    const reg = soc.sci.ra8_sci(spi_test_ch);
    seedReady(spi_test_ch);
    reg.?.*.RDR = spi_test_rx_byte;

    const tx = [_]u8{ 0x11, 0x22, 0x33, 0x44 };
    var rx: [4]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_xfer(spi_test_ch, &tx, &rx, 4));
    try std.testing.expectEqual(@as(u32, 0x44), reg.?.*.TDR & 0xFF);
    for (rx) |b| {
        try std.testing.expectEqual(spi_test_rx_byte, b);
    }

    seedReady(spi_test_ch);
    reg.?.*.RDR = spi_test_rx_byte;
    var rx2: [3]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_xfer(spi_test_ch, null, &rx2, 3));
    try std.testing.expectEqual(@as(u32, 0xFF), reg.?.*.TDR & 0xFF);
    try std.testing.expectEqual(spi_test_rx_byte, rx2[0]);

    seedReady(spi_test_ch);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_xfer(spi_test_ch, &tx, null, 2));
}

test "ra8_sci_spi_xfer: len 0 no-op + bad channel rejected" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_init(spi_test_ch, &spi_cfg));

    var rx = [_]u8{0};
    const tx = [_]u8{0x77};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_xfer(spi_test_ch, &tx, &rx, 0));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_spi_xfer(spi_test_ch_bad, &tx, &rx, 1));
}

test "ra8_sci_spi_xfer: forwards per-frame timeout" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_spi_init(spi_test_ch, &spi_cfg));

    soc.sci.ra8_sci(spi_test_ch).?.*.CSR = 0;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.sci.ra8_sci(spi_test_ch).?.*.CSR));
    const tx = [_]u8{ 0x01, 0x02 };
    var rx = [_]u8{ 0, 0 };
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_sci_spi_xfer(spi_test_ch, &tx, &rx, 2));
}

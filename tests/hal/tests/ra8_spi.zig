//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the SPI_B controller driver (spi_b_*_abi.zig).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const t_channel_bad: u8 = 9;
const t_rx_unset: u8 = 0xFF;
const t_spdr_byte: u8 = 0x66;

const ch_zero: u8 = 0;
const ch_one: u8 = 1;
const ch_oor: u8 = 2;
const ch_huge: u8 = 200;

const tx_byte: u8 = 0xA5;
const spsr_both: u32 = 0x20000000 | 0x80000000;
const spcr_en: u32 = 0x40001001;

const buf16: usize = 16;
const buf8: usize = 8;
const buf4: usize = 4;
const seed8: u8 = 0x10;
const seed16: u16 = 0xC100;
const seed32: u32 = 0xCAFE0000;

var spi_cb_count: i32 = 0;
var spi_cb_err: i32 = 0;
var spi_dma_done: i32 = 0;

fn stubSpiCb(ctx: ?*anyopaque, err_mask: u8) callconv(.c) void {
    _ = ctx;
    spi_cb_count += 1;
    spi_cb_err = @as(i32, err_mask);
}

fn stubSpiDmaDone(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
    spi_dma_done += 1;
}

fn prepW33() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
    spi_cb_count = 0;
    spi_cb_err = 0;
}

fn prepSpsrBoth(channel: u8) void {
    soc.spi.ra8_spi(channel).?.*.SPSR = spsr_both;
}

const spi_cfg: ht.Ra8SpiCfg = .{
    .baud_hz = 10000000,
    .pclka_hz = 120000000,
    .mode = ht.ra8_spi_mode_0,
    .lsb_first = false,
};

test "spi controller_init ch0" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_controller_init(ch_zero));

    const reg = soc.spi.ra8_spi(ch_zero);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(spcr_en, reg.?.*.SPCR);
    try std.testing.expect((reg.?.*.SPCR3 & @as(u32, soc.spi.ra8_spcr3_mask_spbr)) != 0);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.SPCR2);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.SPDECR);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.SPDCR);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.SPDCR2);
}

test "spi controller_init ch1" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_controller_init(ch_one));
}

test "spi controller_init bad channel" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_controller_init(ch_oor));
}

test "spi controller_init huge channel" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_controller_init(ch_huge));
}

test "spi xfer8 happy with rx" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    const reg = soc.spi.ra8_spi(ch_zero);
    try std.testing.expect(reg != null);
    reg.?.*.SPSR = spsr_both;

    var rx: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_xfer8(ch_zero, tx_byte, &rx));
    try std.testing.expectEqual(tx_byte, rx);
}

test "spi xfer8 happy null rx" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    const reg = soc.spi.ra8_spi(ch_one);
    try std.testing.expect(reg != null);
    reg.?.*.SPSR = spsr_both;

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_xfer8(ch_one, tx_byte, null));
}

test "spi xfer8 timeout sptef" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.spi.ra8_spi(ch_zero).?.*.SPSR));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_spi_xfer8(ch_zero, tx_byte, null));
}

test "spi xfer8 timeout sprf" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    const reg = soc.spi.ra8_spi(ch_zero);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.?.*.SPSR));

    var rx: u8 = t_rx_unset;
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_spi_xfer8(ch_zero, tx_byte, &rx));
}

test "spi xfer8 bad channel" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    var rx: u8 = 0;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_xfer8(ch_oor, tx_byte, &rx));
}

test "ra8_spi_init: SPCR.SPE set" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &spi_cfg));
    const reg = soc.spi.ra8_spi(0);
    try std.testing.expect((reg.?.*.SPCR & @as(u32, soc.spi.ra8_spcr_mask_spe)) != 0);
    try std.testing.expect((reg.?.*.SPCR & @as(u32, soc.spi.ra8_spcr_mask_mstr)) != 0);
    try std.testing.expect((reg.?.*.SPCR3 & @as(u32, soc.spi.ra8_spcr3_mask_spbr)) != 0);
    const spb_field = (reg.?.*.SPCMD[0] & @as(u32, soc.spi.ra8_spcmd_mask_spb)) >> @intCast(soc.spi.ra8_spcmd_bit_spb_lo);
    try std.testing.expectEqual(@as(u32, soc.spi.ra8_spcmd_spb_8bit), spb_field);
}

test "ra8_spi_init: mode 1/2/3 programme SPCMD bits" {
    prepW33();
    var cfg = spi_cfg;

    cfg.mode = ht.ra8_spi_mode_1;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &cfg));
    try std.testing.expect((soc.spi.ra8_spi(0).?.*.SPCMD[0] & @as(u32, soc.spi.ra8_spcmd_mask_cpha)) != 0);

    cfg.mode = ht.ra8_spi_mode_2;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(1, &cfg));
    try std.testing.expect((soc.spi.ra8_spi(1).?.*.SPCMD[0] & @as(u32, soc.spi.ra8_spcmd_mask_cpol)) != 0);

    cfg.mode = ht.ra8_spi_mode_3;
    cfg.lsb_first = true;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &cfg));
    try std.testing.expect((soc.spi.ra8_spi(0).?.*.SPCMD[0] & @as(u32, soc.spi.ra8_spcmd_mask_lsbf)) != 0);
}

test "ra8_spi_init: bad inputs rejected" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_init(0, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_init(9, &spi_cfg));
}

test "ra8_spi_deinit: SPCR cleared, MSTP released" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &spi_cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(0));
    var stopped: bool = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_is_stopped(soc.mstp.ra8_mstp_spi0, &stopped));
    try std.testing.expect(stopped);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_deinit(9));
}

test "ra8_spi_set_clock: updates SPCR3.SPBR" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &spi_cfg));
    const before_spbr = soc.spi.ra8_spi(0).?.*.SPCR3 & @as(u32, soc.spi.ra8_spcr3_mask_spbr);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_set_clock(0, 500000, 120000000));
    const after_spbr = soc.spi.ra8_spi(0).?.*.SPCR3 & @as(u32, soc.spi.ra8_spcr3_mask_spbr);
    try std.testing.expect(after_spbr != before_spbr);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_set_clock(0, 0, 120000000));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_set_clock(9, 1000000, 120000000));
}

test "ra8_spi_get/clear_errors" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &spi_cfg));
    const reg = soc.spi.ra8_spi(0);
    reg.?.*.SPSR = @as(u32, soc.spi.ra8_spsr_mask_errs);

    var mask: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_get_errors(0, &mask));
    try std.testing.expectEqual(
        @as(u8, ht.ra8_spi_err_overrun) | @as(u8, ht.ra8_spi_err_mode) |
            @as(u8, ht.ra8_spi_err_parity) | @as(u8, ht.ra8_spi_err_underrun),
        mask,
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_clear_errors(0));
    reg.?.*.SPSR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_get_errors(0, &mask));
    try std.testing.expectEqual(@as(u8, ht.ra8_spi_err_none), mask);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_get_errors(0, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_get_errors(9, &mask));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_clear_errors(9));
}

test "ra8_spi_attach_transfer_handler: dispatch fires callback" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &spi_cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_attach_transfer_handler(0, stubSpiCb, null));

    soc.spi.ra8_spi(0).?.*.SPSR = @as(u32, soc.spi.ra8_spsr_mask_ovrf);
    hal.direct.ra8_spi_dispatch_spei(0);
    try std.testing.expectEqual(@as(i32, 1), spi_cb_count);
    try std.testing.expectEqual(@as(i32, ht.ra8_spi_err_overrun), spi_cb_err);

    soc.spi.ra8_spi(0).?.*.SPSR = 0;
    spi_cb_count = 0;
    hal.direct.ra8_spi_dispatch_spei(0);
    try std.testing.expectEqual(@as(i32, 0), spi_cb_count);

    hal.direct.ra8_spi_dispatch_spei(t_channel_bad);
    hal.direct.ra8_spi_dispatch_spti(0);
    hal.direct.ra8_spi_dispatch_spti(t_channel_bad);
    hal.direct.ra8_spi_dispatch_spri(0);
    hal.direct.ra8_spi_dispatch_spri(t_channel_bad);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_attach_transfer_handler(9, stubSpiCb, null));
}

test "ra8_spi_enter_stop / exit_stop" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(1, &spi_cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_enter_stop(1));
    var stopped: bool = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_is_stopped(soc.mstp.ra8_mstp_spi1, &stopped));
    try std.testing.expect(stopped);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_exit_stop(1));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_enter_stop(9));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_exit_stop(9));
}

test "ra8_spi_write_dma: buffer streams into SPDR" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &spi_cfg));

    const src = [_]u8{ 0x77, 0x88, 0x99 };
    var dch: u8 = t_rx_unset;
    spi_dma_done = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_write_dma(0, &src, src.len, stubSpiDmaDone, null, &dch));
    try std.testing.expect(dch < 8);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_dma_memcpy(dch));
    try std.testing.expectEqual(@as(u32, 0x99), soc.spi.ra8_spi(0).?.*.SPDR & 0xFF);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_dma_complete(dch));
    try std.testing.expectEqual(@as(i32, 1), spi_dma_done);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_release(dch));
}

test "ra8_spi_read_dma: SPDR streams into buffer" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &spi_cfg));

    soc.spi.ra8_spi(0).?.*.SPDR = t_spdr_byte;
    var out = [_]u8{ 0, 0 };
    var dch: u8 = t_rx_unset;
    spi_dma_done = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_read_dma(0, &out, out.len, stubSpiDmaDone, null, &dch));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_dma_memcpy(dch));
    try std.testing.expectEqual(@as(u8, 0x66), out[0]);
    try std.testing.expectEqual(@as(u8, 0x66), out[1]);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_dma_complete(dch));
    try std.testing.expectEqual(@as(i32, 1), spi_dma_done);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_release(dch));
}

test "ra8_spi_{write,read}_dma: arg validation" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &spi_cfg));

    var dch: u8 = 0;
    const src = [_]u8{0x12};
    var dst = [_]u8{0};

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_write_dma(0, null, 1, null, null, &dch));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_write_dma(0, &src, 1, null, null, null));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_read_dma(0, null, 1, null, null, &dch));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_read_dma(0, &dst, 1, null, null, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_write_dma(99, &src, 1, null, null, &dch));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_read_dma(99, &dst, 1, null, null, &dch));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_write_dma(0, &src, 0, null, null, &dch));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_read_dma(0, &dst, 0, null, null, &dch));
}

test "ra8_spi_write: 8-bit, 16-byte payload" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &spi_cfg));
    prepSpsrBoth(0);

    var tx: [buf16]u8 = undefined;
    for (&tx, 0..) |*b, i| {
        b.* = seed8 + @as(u8, @intCast(i));
    }
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_write(0, &tx, buf16, ht.ra8_spi_width_8));
    try std.testing.expectEqual(@as(u32, tx[buf16 - 1]), soc.spi.ra8_spi(0).?.*.SPDR & 0xFF);
}

test "ra8_spi_read: 8-bit, 16-byte payload" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &spi_cfg));
    prepSpsrBoth(0);

    var rx: [buf16]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_read(0, &rx, buf16, ht.ra8_spi_width_8));
    for (rx) |b| {
        try std.testing.expectEqual(@as(u8, 0xFF), b);
    }
}

test "ra8_spi_write_read: 16-bit, 8-word full-duplex" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &spi_cfg));
    prepSpsrBoth(0);

    var tx: [buf8]u16 = undefined;
    var rx: [buf8]u16 = @splat(0);
    for (&tx, 0..) |*w, i| {
        w.* = seed16 + @as(u16, @intCast(i));
    }
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_write_read(0, &tx, &rx, buf8, ht.ra8_spi_width_16));
    for (tx, rx) |expected, got| {
        try std.testing.expectEqual(expected, got);
    }
    const spb_field = (soc.spi.ra8_spi(0).?.*.SPCMD[0] & @as(u32, soc.spi.ra8_spcmd_mask_spb)) >>
        @intCast(soc.spi.ra8_spcmd_bit_spb_lo);
    try std.testing.expectEqual(@as(u32, soc.spi.ra8_spcmd_spb_16bit), spb_field);
}

test "ra8_spi_write_read: 32-bit, 4-word full-duplex" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &spi_cfg));
    prepSpsrBoth(0);

    var tx: [buf4]u32 = undefined;
    var rx: [buf4]u32 = @splat(0);
    for (&tx, 0..) |*w, i| {
        w.* = seed32 + @as(u32, @intCast(i));
    }
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_write_read(0, &tx, &rx, buf4, ht.ra8_spi_width_32));
    for (tx, rx) |expected, got| {
        try std.testing.expectEqual(expected, got);
    }
    const spb_field = (soc.spi.ra8_spi(0).?.*.SPCMD[0] & @as(u32, soc.spi.ra8_spcmd_mask_spb)) >>
        @intCast(soc.spi.ra8_spcmd_bit_spb_lo);
    try std.testing.expectEqual(@as(u32, soc.spi.ra8_spcmd_spb_32bit), spb_field);
}

test "ra8_spi_{write,read,write_read}: NULL-arg rejection" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &spi_cfg));
    var buf = [_]u8{0};
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_write(0, null, 1, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_read(0, null, 1, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_write_read(0, null, &buf, 1, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_write_read(0, &buf, null, 1, ht.ra8_spi_width_8));
}

test "ra8_spi_{write,read,write_read}: len==0 is no-op success" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &spi_cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_write(0, null, 0, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_read(0, null, 0, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_write_read(0, null, null, 0, ht.ra8_spi_width_8));
}

test "ra8_spi_{write,read,write_read}: invalid bit_width rejected" {
    prepW33();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(0, &spi_cfg));
    var buf = [_]u8{0};
    const bogus = @as(ht.Ra8SpiBitWidth, 0xAA);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_write(0, &buf, 1, bogus));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_read(0, &buf, 1, bogus));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_write_read(0, &buf, &buf, 1, bogus));
}

test "ra8_spi_{write,read,write_read}: invalid channel rejected" {
    prepW33();
    var buf = [_]u8{0};
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_write(9, &buf, 1, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_read(9, &buf, 1, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_write_read(9, &buf, &buf, 1, ht.ra8_spi_width_8));
}

test "spi_b MC/DC: write/read/dma/dispatch_spei vectors" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_controller_init(ch_zero));
    prepSpsrBoth(ch_zero);
    const one_byte = [_]u8{tx_byte};

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_write(ch_zero, &one_byte, 0, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_write(ch_zero, null, 0, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_write(ch_zero, null, 1, ht.ra8_spi_width_8));

    var rxbuf = [_]u8{0};
    prepSpsrBoth(ch_zero);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_read(ch_zero, &rxbuf, 0, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_read(ch_zero, null, 0, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_read(ch_zero, null, 1, ht.ra8_spi_width_8));

    const txdma = [_]u8{ 1, 2, 3, 4 };
    var dma_ch: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_write_dma(ch_zero, &txdma, 4, null, null, &dma_ch));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_write_dma(ch_huge, &txdma, 4, null, null, &dma_ch));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_write_dma(ch_zero, &txdma, 0, null, null, &dma_ch));

    var rxdma = [_]u8{ 0, 0, 0, 0 };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_read_dma(ch_zero, &rxdma, 4, null, null, &dma_ch));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_read_dma(ch_huge, &rxdma, 4, null, null, &dma_ch));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_read_dma(ch_zero, &rxdma, 0, null, null, &dma_ch));

    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_controller_init(ch_zero));
    spi_cb_count = 0;
    hal.direct.ra8_spi_dispatch_spei(ch_zero);
    try std.testing.expectEqual(@as(i32, 0), spi_cb_count);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_attach_transfer_handler(ch_zero, stubSpiCb, null));
    hal.direct.ra8_spi_dispatch_spei(ch_zero);
    try std.testing.expectEqual(@as(i32, 0), spi_cb_count);

    soc.spi.ra8_spi(ch_zero).?.*.SPSR = @as(u32, soc.spi.ra8_spsr_mask_ovrf);
    hal.direct.ra8_spi_dispatch_spei(ch_zero);
    try std.testing.expectEqual(@as(i32, 1), spi_cb_count);
}

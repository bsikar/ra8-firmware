//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC unit tests for the SPI_B controller driver (spi_b_*_abi.zig).

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part2_api");

const t_tx_byte_a: u8 = 0xA5;
const t_tx_byte_b: u8 = 0xC3;
const t_dma_ch_unset: u8 = 0xFF;

const test_baud_hz: u32 = 1000000;
const test_pclka_hz: u32 = 100000000;
const test_channel_0: u8 = 0;
const test_channel_oor: u8 = 2;

var spei_calls: u32 = 0;
var spei_last_mask: u8 = 0;

fn stubSpeiCb(ctx: ?*anyopaque, mask: u8) callconv(.c) void {
    _ = ctx;
    spei_calls += 1;
    spei_last_mask = mask;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = hal.direct.ra8_dma_init();
    spei_calls = 0;
    spei_last_mask = 0;
}

test "spi_b MC/DC internal_spbr: baud||pclka == 0" {
    prep();
    var cfg: c.Ra8SpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclka_hz = test_pclka_hz,
        .mode = c.k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expect((c.ra8_spi(test_channel_0).?.*.SPCR3 & @as(u32, c.k_ra8_spcr3_mask_spbr)) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_deinit(test_channel_0));

    cfg.baud_hz = 0;
    cfg.pclka_hz = test_pclka_hz;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_spi(test_channel_0).?.*.SPCR3 & @as(u32, c.k_ra8_spcr3_mask_spbr));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_deinit(test_channel_0));

    cfg.baud_hz = test_baud_hz;
    cfg.pclka_hz = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_spi(test_channel_0).?.*.SPCR3 & @as(u32, c.k_ra8_spcr3_mask_spbr));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b MC/DC internal_spcmd: CPHA selector" {
    prep();
    var cfg: c.Ra8SpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclka_hz = test_pclka_hz,
        .mode = c.k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_spi(test_channel_0).?.*.SPCMD[0] & @as(u32, c.k_ra8_spcmd_mask_cpha));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_deinit(test_channel_0));

    cfg.mode = c.k_ra8_spi_mode_1;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expect((c.ra8_spi(test_channel_0).?.*.SPCMD[0] & @as(u32, c.k_ra8_spcmd_mask_cpha)) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_deinit(test_channel_0));

    cfg.mode = c.k_ra8_spi_mode_3;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expect((c.ra8_spi(test_channel_0).?.*.SPCMD[0] & @as(u32, c.k_ra8_spcmd_mask_cpha)) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b MC/DC internal_spcmd: CPOL selector" {
    prep();
    var cfg: c.Ra8SpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclka_hz = test_pclka_hz,
        .mode = c.k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_spi(test_channel_0).?.*.SPCMD[0] & @as(u32, c.k_ra8_spcmd_mask_cpol));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_deinit(test_channel_0));

    cfg.mode = c.k_ra8_spi_mode_2;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expect((c.ra8_spi(test_channel_0).?.*.SPCMD[0] & @as(u32, c.k_ra8_spcmd_mask_cpol)) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_deinit(test_channel_0));

    cfg.mode = c.k_ra8_spi_mode_3;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expect((c.ra8_spi(test_channel_0).?.*.SPCMD[0] & @as(u32, c.k_ra8_spcmd_mask_cpol)) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b MC/DC xfer_common: tx==NULL && rx==NULL" {
    prep();
    const cfg: c.Ra8SpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclka_hz = test_pclka_hz,
        .mode = c.k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    const ready: u32 = @as(u32, c.k_ra8_spsr_mask_sptef) | @as(u32, c.k_ra8_spsr_mask_sprf);
    c.ra8_spi(test_channel_0).?.*.SPSR = ready;

    const tx_buf = [_]u8{t_tx_byte_a};
    var rx_buf = [_]u8{0};

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_write_read(test_channel_0, &tx_buf, &rx_buf, 1, c.k_ra8_spi_width_8));
    c.ra8_spi(test_channel_0).?.*.SPSR = ready;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_read(test_channel_0, &rx_buf, 1, c.k_ra8_spi_width_8));
    c.ra8_spi(test_channel_0).?.*.SPSR = ready;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_write(test_channel_0, &tx_buf, 1, c.k_ra8_spi_width_8));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_spi_write_read(test_channel_0, null, null, 1, c.k_ra8_spi_width_8));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b MC/DC ra8_spi_write: tx==NULL && len>0" {
    prep();
    const cfg: c.Ra8SpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclka_hz = test_pclka_hz,
        .mode = c.k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    c.ra8_spi(test_channel_0).?.*.SPSR = @as(u32, c.k_ra8_spsr_mask_sptef) | @as(u32, c.k_ra8_spsr_mask_sprf);

    const tx_buf = [_]u8{t_tx_byte_b};
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_write(test_channel_0, &tx_buf, 1, c.k_ra8_spi_width_8));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_spi_write(test_channel_0, null, 1, c.k_ra8_spi_width_8));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_write(test_channel_0, null, 0, c.k_ra8_spi_width_8));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b MC/DC ra8_spi_read: rx==NULL && len>0" {
    prep();
    const cfg: c.Ra8SpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclka_hz = test_pclka_hz,
        .mode = c.k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    c.ra8_spi(test_channel_0).?.*.SPSR = @as(u32, c.k_ra8_spsr_mask_sptef) | @as(u32, c.k_ra8_spsr_mask_sprf);

    var rx_buf = [_]u8{0};
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_read(test_channel_0, &rx_buf, 1, c.k_ra8_spi_width_8));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_spi_read(test_channel_0, null, 1, c.k_ra8_spi_width_8));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_read(test_channel_0, null, 0, c.k_ra8_spi_width_8));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b ra8_spi_write_dma sequential channel and length guards" {
    prep();
    var out_dma_ch: u8 = t_dma_ch_unset;
    const buf = [_]u8{0x01};
    const e = hal.direct.ra8_spi_write_dma(test_channel_0, &buf, 1, null, null, &out_dma_ch);
    try std.testing.expect(e != c.k_ra8_err_invalid_arg);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_spi_write_dma(test_channel_oor, &buf, 1, null, null, &out_dma_ch));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_spi_write_dma(test_channel_0, &buf, 0, null, null, &out_dma_ch));
}

test "spi_b ra8_spi_read_dma sequential channel and length guards" {
    prep();
    var out_dma_ch: u8 = t_dma_ch_unset;
    var buf = [_]u8{0};
    const e = hal.direct.ra8_spi_read_dma(test_channel_0, &buf, 1, null, null, &out_dma_ch);
    try std.testing.expect(e != c.k_ra8_err_invalid_arg);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_spi_read_dma(test_channel_oor, &buf, 1, null, null, &out_dma_ch));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_spi_read_dma(test_channel_0, &buf, 0, null, null, &out_dma_ch));
}

test "spi_b MC/DC dispatch_spei: mask && cb" {
    prep();
    const cfg: c.Ra8SpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclka_hz = test_pclka_hz,
        .mode = c.k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_attach_transfer_handler(test_channel_0, stubSpeiCb, @ptrFromInt(0xCAFE)));
    c.ra8_spi(test_channel_0).?.*.SPSR = @as(u32, c.k_ra8_spsr_mask_ovrf);
    spei_calls = 0;
    hal.direct.ra8_spi_dispatch_spei(test_channel_0);
    try std.testing.expectEqual(@as(u32, 1), spei_calls);
    try std.testing.expect(spei_last_mask != 0);

    c.ra8_spi(test_channel_0).?.*.SPSR = 0;
    spei_calls = 0;
    hal.direct.ra8_spi_dispatch_spei(test_channel_0);
    try std.testing.expectEqual(@as(u32, 0), spei_calls);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_attach_transfer_handler(test_channel_0, null, null));
    c.ra8_spi(test_channel_0).?.*.SPSR = @as(u32, c.k_ra8_spsr_mask_modf);
    spei_calls = 0;
    hal.direct.ra8_spi_dispatch_spei(test_channel_0);
    try std.testing.expectEqual(@as(u32, 0), spei_calls);

    hal.direct.ra8_spi_dispatch_spei(test_channel_oor);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

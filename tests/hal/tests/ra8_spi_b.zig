//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC unit tests for the SPI_B controller driver (spi_b_*_abi.zig).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const t_tx_byte_a: u8 = 0xA5;
const t_tx_byte_b: u8 = 0xC3;
const t_dma_ch_unset: u8 = 0xFF;

const test_baud_hz: u32 = 1000000;
const test_pclka_hz: u32 = 100000000;
const test_channel_0: u8 = 0;
const test_channel_oor: u8 = 2;

var spei_calls: u32 = 0;
var spei_last_mask: u8 = 0;

fn stubSpeiCb(ctx: ?*anyopaque, mask: u8) void {
    _ = ctx;
    spei_calls += 1;
    spei_last_mask = mask;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.direct.ra8_dma_init();
    spei_calls = 0;
    spei_last_mask = 0;
}

test "spi_b MC/DC internal_spbr: baud||pclka == 0" {
    prep();
    var cfg: ht.Ra8SpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclka_hz = test_pclka_hz,
        .mode = ht.ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expect((soc.spi.ra8_spi(test_channel_0).?.*.SPCR3 & @as(u32, soc.spi.ra8_spcr3_mask_spbr)) != 0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));

    cfg.baud_hz = 0;
    cfg.pclka_hz = test_pclka_hz;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expectEqual(@as(u32, 0), soc.spi.ra8_spi(test_channel_0).?.*.SPCR3 & @as(u32, soc.spi.ra8_spcr3_mask_spbr));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));

    cfg.baud_hz = test_baud_hz;
    cfg.pclka_hz = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expectEqual(@as(u32, 0), soc.spi.ra8_spi(test_channel_0).?.*.SPCR3 & @as(u32, soc.spi.ra8_spcr3_mask_spbr));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b MC/DC internal_spcmd: CPHA selector" {
    prep();
    var cfg: ht.Ra8SpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclka_hz = test_pclka_hz,
        .mode = ht.ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expectEqual(@as(u32, 0), soc.spi.ra8_spi(test_channel_0).?.*.SPCMD[0] & @as(u32, soc.spi.ra8_spcmd_mask_cpha));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));

    cfg.mode = ht.ra8_spi_mode_1;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expect((soc.spi.ra8_spi(test_channel_0).?.*.SPCMD[0] & @as(u32, soc.spi.ra8_spcmd_mask_cpha)) != 0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));

    cfg.mode = ht.ra8_spi_mode_3;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expect((soc.spi.ra8_spi(test_channel_0).?.*.SPCMD[0] & @as(u32, soc.spi.ra8_spcmd_mask_cpha)) != 0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b MC/DC internal_spcmd: CPOL selector" {
    prep();
    var cfg: ht.Ra8SpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclka_hz = test_pclka_hz,
        .mode = ht.ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expectEqual(@as(u32, 0), soc.spi.ra8_spi(test_channel_0).?.*.SPCMD[0] & @as(u32, soc.spi.ra8_spcmd_mask_cpol));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));

    cfg.mode = ht.ra8_spi_mode_2;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expect((soc.spi.ra8_spi(test_channel_0).?.*.SPCMD[0] & @as(u32, soc.spi.ra8_spcmd_mask_cpol)) != 0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));

    cfg.mode = ht.ra8_spi_mode_3;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expect((soc.spi.ra8_spi(test_channel_0).?.*.SPCMD[0] & @as(u32, soc.spi.ra8_spcmd_mask_cpol)) != 0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b MC/DC xfer_common: tx==NULL && rx==NULL" {
    prep();
    const cfg: ht.Ra8SpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclka_hz = test_pclka_hz,
        .mode = ht.ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    const ready: u32 = @as(u32, soc.spi.ra8_spsr_mask_sptef) | @as(u32, soc.spi.ra8_spsr_mask_sprf);
    soc.spi.ra8_spi(test_channel_0).?.*.SPSR = ready;

    const tx_buf = [_]u8{t_tx_byte_a};
    var rx_buf = [_]u8{0};

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_write_read(test_channel_0, &tx_buf, &rx_buf, 1, ht.ra8_spi_width_8));
    soc.spi.ra8_spi(test_channel_0).?.*.SPSR = ready;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_read(test_channel_0, &rx_buf, 1, ht.ra8_spi_width_8));
    soc.spi.ra8_spi(test_channel_0).?.*.SPSR = ready;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_write(test_channel_0, &tx_buf, 1, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_write_read(test_channel_0, null, null, 1, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b MC/DC ra8_spi_write: tx==NULL && len>0" {
    prep();
    const cfg: ht.Ra8SpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclka_hz = test_pclka_hz,
        .mode = ht.ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    soc.spi.ra8_spi(test_channel_0).?.*.SPSR = @as(u32, soc.spi.ra8_spsr_mask_sptef) | @as(u32, soc.spi.ra8_spsr_mask_sprf);

    const tx_buf = [_]u8{t_tx_byte_b};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_write(test_channel_0, &tx_buf, 1, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_write(test_channel_0, null, 1, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_write(test_channel_0, null, 0, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b MC/DC ra8_spi_read: rx==NULL && len>0" {
    prep();
    const cfg: ht.Ra8SpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclka_hz = test_pclka_hz,
        .mode = ht.ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    soc.spi.ra8_spi(test_channel_0).?.*.SPSR = @as(u32, soc.spi.ra8_spsr_mask_sptef) | @as(u32, soc.spi.ra8_spsr_mask_sprf);

    var rx_buf = [_]u8{0};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_read(test_channel_0, &rx_buf, 1, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_spi_read(test_channel_0, null, 1, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_read(test_channel_0, null, 0, ht.ra8_spi_width_8));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b ra8_spi_write_dma sequential channel and length guards" {
    prep();
    var out_dma_ch: u8 = t_dma_ch_unset;
    const buf = [_]u8{0x01};
    const e = hal.direct.ra8_spi_write_dma(test_channel_0, &buf, 1, null, null, &out_dma_ch);
    try std.testing.expect(e != fw_core.err.invalid_arg);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_write_dma(test_channel_oor, &buf, 1, null, null, &out_dma_ch));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_write_dma(test_channel_0, &buf, 0, null, null, &out_dma_ch));
}

test "spi_b ra8_spi_read_dma sequential channel and length guards" {
    prep();
    var out_dma_ch: u8 = t_dma_ch_unset;
    var buf = [_]u8{0};
    const e = hal.direct.ra8_spi_read_dma(test_channel_0, &buf, 1, null, null, &out_dma_ch);
    try std.testing.expect(e != fw_core.err.invalid_arg);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_read_dma(test_channel_oor, &buf, 1, null, null, &out_dma_ch));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_spi_read_dma(test_channel_0, &buf, 0, null, null, &out_dma_ch));
}

test "spi_b MC/DC dispatch_spei: mask && cb" {
    prep();
    const cfg: ht.Ra8SpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclka_hz = test_pclka_hz,
        .mode = ht.ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_attach_transfer_handler(test_channel_0, stubSpeiCb, @ptrFromInt(0xCAFE)));
    soc.spi.ra8_spi(test_channel_0).?.*.SPSR = @as(u32, soc.spi.ra8_spsr_mask_ovrf);
    spei_calls = 0;
    hal.direct.ra8_spi_dispatch_spei(test_channel_0);
    try std.testing.expectEqual(@as(u32, 1), spei_calls);
    try std.testing.expect(spei_last_mask != 0);

    soc.spi.ra8_spi(test_channel_0).?.*.SPSR = 0;
    spei_calls = 0;
    hal.direct.ra8_spi_dispatch_spei(test_channel_0);
    try std.testing.expectEqual(@as(u32, 0), spei_calls);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_attach_transfer_handler(test_channel_0, null, null));
    soc.spi.ra8_spi(test_channel_0).?.*.SPSR = @as(u32, soc.spi.ra8_spsr_mask_modf);
    spei_calls = 0;
    hal.direct.ra8_spi_dispatch_spei(test_channel_0);
    try std.testing.expectEqual(@as(u32, 0), spei_calls);

    hal.direct.ra8_spi_dispatch_spei(test_channel_oor);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

test "spi_b dispatch_spti and dispatch_spri clear SPSR flags and notify handler" {
    prep();
    const cfg: ht.Ra8SpiCfg = .{
        .baud_hz = test_baud_hz,
        .pclka_hz = test_pclka_hz,
        .mode = ht.ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_init(test_channel_0, &cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_attach_transfer_handler(test_channel_0, stubSpeiCb, @ptrFromInt(0xBEEF)));

    const regs = soc.spi.ra8_spi(test_channel_0).?;

    // SPTI with SPTEF set clears SPTEFC and dispatches callback with err_mask=0.
    regs.*.SPSR = @as(u32, soc.spi.ra8_spsr_mask_sptef);
    regs.*.SPSRC = 0;
    spei_calls = 0;
    spei_last_mask = 0xFF;
    hal.direct.ra8_spi_dispatch_spti(test_channel_0);
    try std.testing.expectEqual(@as(u32, soc.spi.ra8_spsrc_mask_sptefc), regs.*.SPSRC);
    try std.testing.expectEqual(@as(u32, 1), spei_calls);
    try std.testing.expectEqual(@as(u8, 0), spei_last_mask);

    // SPTI with SPTEF clear does nothing.
    regs.*.SPSR = 0;
    regs.*.SPSRC = 0;
    spei_calls = 0;
    hal.direct.ra8_spi_dispatch_spti(test_channel_0);
    try std.testing.expectEqual(@as(u32, 0), regs.*.SPSRC);
    try std.testing.expectEqual(@as(u32, 0), spei_calls);

    // SPRI with SPRF set clears SPRFC and dispatches callback with err_mask=0.
    regs.*.SPSR = @as(u32, soc.spi.ra8_spsr_mask_sprf);
    regs.*.SPSRC = 0;
    spei_calls = 0;
    spei_last_mask = 0xFF;
    hal.direct.ra8_spi_dispatch_spri(test_channel_0);
    try std.testing.expectEqual(@as(u32, soc.spi.ra8_spsrc_mask_sprfc), regs.*.SPSRC);
    try std.testing.expectEqual(@as(u32, 1), spei_calls);
    try std.testing.expectEqual(@as(u8, 0), spei_last_mask);

    // SPRI with SPRF clear does nothing.
    regs.*.SPSR = 0;
    regs.*.SPSRC = 0;
    spei_calls = 0;
    hal.direct.ra8_spi_dispatch_spri(test_channel_0);
    try std.testing.expectEqual(@as(u32, 0), regs.*.SPSRC);
    try std.testing.expectEqual(@as(u32, 0), spei_calls);

    // Null handler still clears flags safely; out-of-range channel is a no-op.
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_attach_transfer_handler(test_channel_0, null, null));
    regs.*.SPSR = @as(u32, soc.spi.ra8_spsr_mask_sptef);
    regs.*.SPSRC = 0;
    hal.direct.ra8_spi_dispatch_spti(test_channel_0);
    try std.testing.expectEqual(@as(u32, soc.spi.ra8_spsrc_mask_sptefc), regs.*.SPSRC);
    regs.*.SPSR = @as(u32, soc.spi.ra8_spsr_mask_sprf);
    regs.*.SPSRC = 0;
    hal.direct.ra8_spi_dispatch_spri(test_channel_0);
    try std.testing.expectEqual(@as(u32, soc.spi.ra8_spsrc_mask_sprfc), regs.*.SPSRC);
    hal.direct.ra8_spi_dispatch_spti(test_channel_oor);
    hal.direct.ra8_spi_dispatch_spri(test_channel_oor);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_spi_deinit(test_channel_0));
}

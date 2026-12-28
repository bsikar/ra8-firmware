// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_ssie_mcdc`.

const std = @import("std");
const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const p = @import("periph_test_helpers.zig");
const soc = @import("ra8_regs");

const ssie_mcdc_thresh_in: u8 = 0x10;
const ssie_mcdc_thresh_over: u8 = 0x40;
const ssie_mcdc_dma_valid: u8 = 3;
const ssie_mcdc_dma_bad: u8 = 100;
const ssie_mcdc_dir_bad: p.Ra8SsieDir = 5;

var txbuf: [4]u32 = @splat(0);
var rxbuf: [4]u32 = @splat(0);

fn ssieRegs(ch: u8) *volatile soc.ssie.RSsieRegs {
    return @ptrCast(soc.ssie.ra8_ssie(ch).?);
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn makeControllerI2sCfg() p.Ra8SsieCfg {
    return .{
        .role = p.ra8_ssie_role_controller,
        .format = p.ra8_ssie_format_i2s,
        .data_word = p.ra8_ssie_dwl_16,
        .system_word = p.ra8_ssie_swl_32,
        .bclk_div = p.ra8_ssie_bclk_div_4,
        .use_gpt_clk = false,
        .long_frame = false,
        .bckp_rising = false,
        .lrckp_low = false,
        .spdp_high = false,
        .byte_swap = false,
        .lr_continue = false,
        .bck_idle_stop = false,
        .enable_aucke = false,
        .tx_threshold = 0,
        .rx_threshold = 0,
    };
}

test "ssie MC/DC build_ssiofr lrcont && controller" {
    prep();
    var cfg = makeControllerI2sCfg();
    cfg.lr_continue = true;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));
    try std.testing.expect((ssieRegs(p.ra8_ssie_test_ch0).SSIOFR & @as(u32, soc.ssie.ra8_ssie_mask_lrcont)) != 0);

    prep();
    cfg = makeControllerI2sCfg();
    cfg.lr_continue = false;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(
        @as(u32, 0),
        ssieRegs(p.ra8_ssie_test_ch0).SSIOFR & @as(u32, soc.ssie.ra8_ssie_mask_lrcont),
    );

    prep();
    cfg = makeControllerI2sCfg();
    cfg.lr_continue = true;
    cfg.role = p.ra8_ssie_role_peripheral;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(
        @as(u32, 0),
        ssieRegs(p.ra8_ssie_test_ch0).SSIOFR & @as(u32, soc.ssie.ra8_ssie_mask_lrcont),
    );
}

test "ssie MC/DC build_ssiofr bckastp && controller && !lrcont" {
    prep();
    var cfg = makeControllerI2sCfg();
    cfg.bck_idle_stop = true;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));
    try std.testing.expect((ssieRegs(p.ra8_ssie_test_ch0).SSIOFR & @as(u32, soc.ssie.ra8_ssie_mask_bckastp)) != 0);

    prep();
    cfg = makeControllerI2sCfg();
    cfg.bck_idle_stop = false;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(
        @as(u32, 0),
        ssieRegs(p.ra8_ssie_test_ch0).SSIOFR & @as(u32, soc.ssie.ra8_ssie_mask_bckastp),
    );

    prep();
    cfg = makeControllerI2sCfg();
    cfg.bck_idle_stop = true;
    cfg.role = p.ra8_ssie_role_peripheral;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(
        @as(u32, 0),
        ssieRegs(p.ra8_ssie_test_ch0).SSIOFR & @as(u32, soc.ssie.ra8_ssie_mask_bckastp),
    );

    prep();
    cfg = makeControllerI2sCfg();
    cfg.bck_idle_stop = true;
    cfg.lr_continue = true;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(
        @as(u32, 0),
        ssieRegs(p.ra8_ssie_test_ch0).SSIOFR & @as(u32, soc.ssie.ra8_ssie_mask_bckastp),
    );
}

test "ssie MC/DC build_ssifcr aucke && controller" {
    prep();
    var cfg = makeControllerI2sCfg();
    cfg.enable_aucke = true;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));
    try std.testing.expect((ssieRegs(p.ra8_ssie_test_ch0).SSIFCR & @as(u32, soc.ssie.ra8_ssie_mask_aucke)) != 0);

    prep();
    cfg = makeControllerI2sCfg();
    cfg.enable_aucke = false;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(
        @as(u32, 0),
        ssieRegs(p.ra8_ssie_test_ch0).SSIFCR & @as(u32, soc.ssie.ra8_ssie_mask_aucke),
    );

    prep();
    cfg = makeControllerI2sCfg();
    cfg.enable_aucke = true;
    cfg.role = p.ra8_ssie_role_peripheral;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(
        @as(u32, 0),
        ssieRegs(p.ra8_ssie_test_ch0).SSIFCR & @as(u32, soc.ssie.ra8_ssie_mask_aucke),
    );
}

test "ssie MC/DC init threshold range" {
    prep();
    var cfg = makeControllerI2sCfg();
    cfg.tx_threshold = ssie_mcdc_thresh_in;
    cfg.rx_threshold = ssie_mcdc_thresh_in;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));

    prep();
    cfg = makeControllerI2sCfg();
    cfg.tx_threshold = ssie_mcdc_thresh_over;
    cfg.rx_threshold = ssie_mcdc_thresh_in;
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));

    prep();
    cfg = makeControllerI2sCfg();
    cfg.tx_threshold = ssie_mcdc_thresh_in;
    cfg.rx_threshold = ssie_mcdc_thresh_over;
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));
}

test "ssie MC/DC start dir != rx && != tx && != tx_rx" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));

    const r1 = hal.abi.ra8_ssie_start(p.ra8_ssie_test_ch0, p.ra8_ssie_dir_rx);
    try std.testing.expect(r1 != err.invalid_arg);
    const r2 = hal.abi.ra8_ssie_start(p.ra8_ssie_test_ch0, p.ra8_ssie_dir_tx);
    try std.testing.expect(r2 != err.invalid_arg);
    const r3 = hal.abi.ra8_ssie_start(p.ra8_ssie_test_ch0, p.ra8_ssie_dir_tx_rx);
    try std.testing.expect(r3 != err.invalid_arg);
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.abi.ra8_ssie_start(p.ra8_ssie_test_ch0, ssie_mcdc_dir_bad),
    );
}

test "ssie MC/DC set_thresholds range" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_ssie_set_thresholds(p.ra8_ssie_test_ch0, ssie_mcdc_thresh_in, ssie_mcdc_thresh_in),
    );
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.abi.ra8_ssie_set_thresholds(p.ra8_ssie_test_ch0, ssie_mcdc_thresh_over, ssie_mcdc_thresh_in),
    );
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.abi.ra8_ssie_set_thresholds(p.ra8_ssie_test_ch0, ssie_mcdc_thresh_in, ssie_mcdc_thresh_over),
    );
}

test "ssie MC/DC validate_dma_cfg !want_tx && !want_rx" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));

    const dma1: p.Ra8SsieDmaCfg = .{
        .tx_dma_channel = ssie_mcdc_dma_valid,
        .rx_dma_channel = ssie_mcdc_dma_valid,
        .tx_buffer = &txbuf,
        .rx_buffer = &rxbuf,
        .tx_samples = 4,
        .rx_samples = 4,
    };
    _ = hal.abi.ra8_ssie_attach_dma(p.ra8_ssie_test_ch0, &dma1);

    const dma2: p.Ra8SsieDmaCfg = .{
        .tx_dma_channel = ssie_mcdc_dma_bad,
        .rx_dma_channel = ssie_mcdc_dma_valid,
        .tx_buffer = null,
        .rx_buffer = &rxbuf,
        .tx_samples = 0,
        .rx_samples = 4,
    };
    _ = hal.abi.ra8_ssie_attach_dma(p.ra8_ssie_test_ch0, &dma2);

    const dma3: p.Ra8SsieDmaCfg = .{
        .tx_dma_channel = ssie_mcdc_dma_bad,
        .rx_dma_channel = ssie_mcdc_dma_bad,
        .tx_buffer = null,
        .rx_buffer = null,
        .tx_samples = 0,
        .rx_samples = 0,
    };
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_ssie_attach_dma(p.ra8_ssie_test_ch0, &dma3));
}

test "ssie MC/DC validate_dma_cfg want_tx && (buf==NULL || samples==0)" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));

    const v1cfg: p.Ra8SsieDmaCfg = .{
        .tx_dma_channel = ssie_mcdc_dma_valid,
        .rx_dma_channel = ssie_mcdc_dma_valid,
        .tx_buffer = &txbuf,
        .rx_buffer = &rxbuf,
        .tx_samples = 4,
        .rx_samples = 4,
    };
    _ = hal.abi.ra8_ssie_attach_dma(p.ra8_ssie_test_ch0, &v1cfg);

    const v2cfg: p.Ra8SsieDmaCfg = .{
        .tx_dma_channel = ssie_mcdc_dma_bad,
        .rx_dma_channel = ssie_mcdc_dma_valid,
        .tx_buffer = null,
        .rx_buffer = &rxbuf,
        .tx_samples = 0,
        .rx_samples = 4,
    };
    _ = hal.abi.ra8_ssie_attach_dma(p.ra8_ssie_test_ch0, &v2cfg);

    const v3cfg: p.Ra8SsieDmaCfg = .{
        .tx_dma_channel = ssie_mcdc_dma_valid,
        .rx_dma_channel = ssie_mcdc_dma_valid,
        .tx_buffer = null,
        .rx_buffer = &rxbuf,
        .tx_samples = 4,
        .rx_samples = 4,
    };
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_ssie_attach_dma(p.ra8_ssie_test_ch0, &v3cfg));

    const v4cfg: p.Ra8SsieDmaCfg = .{
        .tx_dma_channel = ssie_mcdc_dma_valid,
        .rx_dma_channel = ssie_mcdc_dma_valid,
        .tx_buffer = &txbuf,
        .rx_buffer = &rxbuf,
        .tx_samples = 0,
        .rx_samples = 4,
    };
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_ssie_attach_dma(p.ra8_ssie_test_ch0, &v4cfg));
}

test "ssie MC/DC validate_dma_cfg want_rx && (buf==NULL || samples==0)" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(p.ra8_ssie_test_ch0, &cfg));

    const v1cfg: p.Ra8SsieDmaCfg = .{
        .tx_dma_channel = ssie_mcdc_dma_valid,
        .rx_dma_channel = ssie_mcdc_dma_valid,
        .tx_buffer = &txbuf,
        .rx_buffer = &rxbuf,
        .tx_samples = 4,
        .rx_samples = 4,
    };
    _ = hal.abi.ra8_ssie_attach_dma(p.ra8_ssie_test_ch0, &v1cfg);

    const v2cfg: p.Ra8SsieDmaCfg = .{
        .tx_dma_channel = ssie_mcdc_dma_valid,
        .rx_dma_channel = ssie_mcdc_dma_bad,
        .tx_buffer = &txbuf,
        .rx_buffer = null,
        .tx_samples = 4,
        .rx_samples = 0,
    };
    _ = hal.abi.ra8_ssie_attach_dma(p.ra8_ssie_test_ch0, &v2cfg);

    const v3cfg: p.Ra8SsieDmaCfg = .{
        .tx_dma_channel = ssie_mcdc_dma_valid,
        .rx_dma_channel = ssie_mcdc_dma_valid,
        .tx_buffer = &txbuf,
        .rx_buffer = null,
        .tx_samples = 4,
        .rx_samples = 4,
    };
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_ssie_attach_dma(p.ra8_ssie_test_ch0, &v3cfg));

    const v4cfg: p.Ra8SsieDmaCfg = .{
        .tx_dma_channel = ssie_mcdc_dma_valid,
        .rx_dma_channel = ssie_mcdc_dma_valid,
        .tx_buffer = &txbuf,
        .rx_buffer = &rxbuf,
        .tx_samples = 4,
        .rx_samples = 0,
    };
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_ssie_attach_dma(p.ra8_ssie_test_ch0, &v4cfg));
}

test "ssie MC/DC attach_dma_pair both-out-of-range guard" {
    prep();
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_ssie_attach_dma_pair(p.ra8_ssie_test_ch0, ssie_mcdc_dma_valid, ssie_mcdc_dma_valid),
    );
    prep();
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_ssie_attach_dma_pair(p.ra8_ssie_test_ch0, ssie_mcdc_dma_bad, ssie_mcdc_dma_valid),
    );
    prep();
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_ssie_attach_dma_pair(p.ra8_ssie_test_ch0, ssie_mcdc_dma_valid, ssie_mcdc_dma_bad),
    );
    prep();
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.abi.ra8_ssie_attach_dma_pair(p.ra8_ssie_test_ch0, ssie_mcdc_dma_bad, ssie_mcdc_dma_bad),
    );
}

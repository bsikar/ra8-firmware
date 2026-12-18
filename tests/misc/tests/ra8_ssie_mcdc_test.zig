// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_ssie_mcdc.c`.

const std = @import("std");
const c = @import("misc_part2_periph_compat");
const soc = @import("soc_ra8");

const k_ssie_mcdc_thresh_in: u8 = 0x10;
const k_ssie_mcdc_thresh_over: u8 = 0x40;
const k_ssie_mcdc_dma_valid: u8 = 3;
const k_ssie_mcdc_dma_bad: u8 = 100;
const k_ssie_mcdc_dir_bad: c.ra8_ssie_dir_t = 5;

var s_txbuf: [4]u32 = @splat(0);
var s_rxbuf: [4]u32 = @splat(0);

fn ssieRegs(ch: u8) *volatile soc.ssie.r_ssie_regs_t {
    return @ptrCast(soc.ssie.ra8_ssie(ch).?);
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

fn makeControllerI2sCfg() c.ra8_ssie_cfg_t {
    return .{
        .role = c.k_ra8_ssie_role_controller,
        .format = c.k_ra8_ssie_format_i2s,
        .data_word = c.k_ra8_ssie_dwl_16,
        .system_word = c.k_ra8_ssie_swl_32,
        .bclk_div = c.k_ra8_ssie_bclk_div_4,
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
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
    try std.testing.expect((ssieRegs(c.k_ra8_ssie_test_ch0).SSIOFR & @as(u32, soc.ssie.k_ra8_ssie_mask_lrcont)) != 0);

    prep();
    cfg = makeControllerI2sCfg();
    cfg.lr_continue = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(
        @as(u32, 0),
        ssieRegs(c.k_ra8_ssie_test_ch0).SSIOFR & @as(u32, soc.ssie.k_ra8_ssie_mask_lrcont),
    );

    prep();
    cfg = makeControllerI2sCfg();
    cfg.lr_continue = true;
    cfg.role = c.k_ra8_ssie_role_peripheral;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(
        @as(u32, 0),
        ssieRegs(c.k_ra8_ssie_test_ch0).SSIOFR & @as(u32, soc.ssie.k_ra8_ssie_mask_lrcont),
    );
}

test "ssie MC/DC build_ssiofr bckastp && controller && !lrcont" {
    prep();
    var cfg = makeControllerI2sCfg();
    cfg.bck_idle_stop = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
    try std.testing.expect((ssieRegs(c.k_ra8_ssie_test_ch0).SSIOFR & @as(u32, soc.ssie.k_ra8_ssie_mask_bckastp)) != 0);

    prep();
    cfg = makeControllerI2sCfg();
    cfg.bck_idle_stop = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(
        @as(u32, 0),
        ssieRegs(c.k_ra8_ssie_test_ch0).SSIOFR & @as(u32, soc.ssie.k_ra8_ssie_mask_bckastp),
    );

    prep();
    cfg = makeControllerI2sCfg();
    cfg.bck_idle_stop = true;
    cfg.role = c.k_ra8_ssie_role_peripheral;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(
        @as(u32, 0),
        ssieRegs(c.k_ra8_ssie_test_ch0).SSIOFR & @as(u32, soc.ssie.k_ra8_ssie_mask_bckastp),
    );

    prep();
    cfg = makeControllerI2sCfg();
    cfg.bck_idle_stop = true;
    cfg.lr_continue = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(
        @as(u32, 0),
        ssieRegs(c.k_ra8_ssie_test_ch0).SSIOFR & @as(u32, soc.ssie.k_ra8_ssie_mask_bckastp),
    );
}

test "ssie MC/DC build_ssifcr aucke && controller" {
    prep();
    var cfg = makeControllerI2sCfg();
    cfg.enable_aucke = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
    try std.testing.expect((ssieRegs(c.k_ra8_ssie_test_ch0).SSIFCR & @as(u32, soc.ssie.k_ra8_ssie_mask_aucke)) != 0);

    prep();
    cfg = makeControllerI2sCfg();
    cfg.enable_aucke = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(
        @as(u32, 0),
        ssieRegs(c.k_ra8_ssie_test_ch0).SSIFCR & @as(u32, soc.ssie.k_ra8_ssie_mask_aucke),
    );

    prep();
    cfg = makeControllerI2sCfg();
    cfg.enable_aucke = true;
    cfg.role = c.k_ra8_ssie_role_peripheral;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(
        @as(u32, 0),
        ssieRegs(c.k_ra8_ssie_test_ch0).SSIFCR & @as(u32, soc.ssie.k_ra8_ssie_mask_aucke),
    );
}

test "ssie MC/DC init threshold range" {
    prep();
    var cfg = makeControllerI2sCfg();
    cfg.tx_threshold = k_ssie_mcdc_thresh_in;
    cfg.rx_threshold = k_ssie_mcdc_thresh_in;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    prep();
    cfg = makeControllerI2sCfg();
    cfg.tx_threshold = k_ssie_mcdc_thresh_over;
    cfg.rx_threshold = k_ssie_mcdc_thresh_in;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    prep();
    cfg = makeControllerI2sCfg();
    cfg.tx_threshold = k_ssie_mcdc_thresh_in;
    cfg.rx_threshold = k_ssie_mcdc_thresh_over;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
}

test "ssie MC/DC start dir != rx && != tx && != tx_rx" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    const r1 = c.ra8_ssie_start(c.k_ra8_ssie_test_ch0, c.k_ra8_ssie_dir_rx);
    try std.testing.expect(r1 != c.k_ra8_err_invalid_arg);
    const r2 = c.ra8_ssie_start(c.k_ra8_ssie_test_ch0, c.k_ra8_ssie_dir_tx);
    try std.testing.expect(r2 != c.k_ra8_err_invalid_arg);
    const r3 = c.ra8_ssie_start(c.k_ra8_ssie_test_ch0, c.k_ra8_ssie_dir_tx_rx);
    try std.testing.expect(r3 != c.k_ra8_err_invalid_arg);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ssie_start(c.k_ra8_ssie_test_ch0, k_ssie_mcdc_dir_bad),
    );
}

test "ssie MC/DC set_thresholds range" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ssie_set_thresholds(c.k_ra8_ssie_test_ch0, k_ssie_mcdc_thresh_in, k_ssie_mcdc_thresh_in),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ssie_set_thresholds(c.k_ra8_ssie_test_ch0, k_ssie_mcdc_thresh_over, k_ssie_mcdc_thresh_in),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ssie_set_thresholds(c.k_ra8_ssie_test_ch0, k_ssie_mcdc_thresh_in, k_ssie_mcdc_thresh_over),
    );
}

test "ssie MC/DC validate_dma_cfg !want_tx && !want_rx" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    const dma1: c.ra8_ssie_dma_cfg_t = .{
        .tx_dma_channel = k_ssie_mcdc_dma_valid,
        .rx_dma_channel = k_ssie_mcdc_dma_valid,
        .tx_buffer = &s_txbuf,
        .rx_buffer = &s_rxbuf,
        .tx_samples = 4,
        .rx_samples = 4,
    };
    _ = c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, &dma1);

    const dma2: c.ra8_ssie_dma_cfg_t = .{
        .tx_dma_channel = k_ssie_mcdc_dma_bad,
        .rx_dma_channel = k_ssie_mcdc_dma_valid,
        .tx_buffer = null,
        .rx_buffer = &s_rxbuf,
        .tx_samples = 0,
        .rx_samples = 4,
    };
    _ = c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, &dma2);

    const dma3: c.ra8_ssie_dma_cfg_t = .{
        .tx_dma_channel = k_ssie_mcdc_dma_bad,
        .rx_dma_channel = k_ssie_mcdc_dma_bad,
        .tx_buffer = null,
        .rx_buffer = null,
        .tx_samples = 0,
        .rx_samples = 0,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, &dma3));
}

test "ssie MC/DC validate_dma_cfg want_tx && (buf==NULL || samples==0)" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    const v1cfg: c.ra8_ssie_dma_cfg_t = .{
        .tx_dma_channel = k_ssie_mcdc_dma_valid,
        .rx_dma_channel = k_ssie_mcdc_dma_valid,
        .tx_buffer = &s_txbuf,
        .rx_buffer = &s_rxbuf,
        .tx_samples = 4,
        .rx_samples = 4,
    };
    _ = c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, &v1cfg);

    const v2cfg: c.ra8_ssie_dma_cfg_t = .{
        .tx_dma_channel = k_ssie_mcdc_dma_bad,
        .rx_dma_channel = k_ssie_mcdc_dma_valid,
        .tx_buffer = null,
        .rx_buffer = &s_rxbuf,
        .tx_samples = 0,
        .rx_samples = 4,
    };
    _ = c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, &v2cfg);

    const v3cfg: c.ra8_ssie_dma_cfg_t = .{
        .tx_dma_channel = k_ssie_mcdc_dma_valid,
        .rx_dma_channel = k_ssie_mcdc_dma_valid,
        .tx_buffer = null,
        .rx_buffer = &s_rxbuf,
        .tx_samples = 4,
        .rx_samples = 4,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, &v3cfg));

    const v4cfg: c.ra8_ssie_dma_cfg_t = .{
        .tx_dma_channel = k_ssie_mcdc_dma_valid,
        .rx_dma_channel = k_ssie_mcdc_dma_valid,
        .tx_buffer = &s_txbuf,
        .rx_buffer = &s_rxbuf,
        .tx_samples = 0,
        .rx_samples = 4,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, &v4cfg));
}

test "ssie MC/DC validate_dma_cfg want_rx && (buf==NULL || samples==0)" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    const v1cfg: c.ra8_ssie_dma_cfg_t = .{
        .tx_dma_channel = k_ssie_mcdc_dma_valid,
        .rx_dma_channel = k_ssie_mcdc_dma_valid,
        .tx_buffer = &s_txbuf,
        .rx_buffer = &s_rxbuf,
        .tx_samples = 4,
        .rx_samples = 4,
    };
    _ = c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, &v1cfg);

    const v2cfg: c.ra8_ssie_dma_cfg_t = .{
        .tx_dma_channel = k_ssie_mcdc_dma_valid,
        .rx_dma_channel = k_ssie_mcdc_dma_bad,
        .tx_buffer = &s_txbuf,
        .rx_buffer = null,
        .tx_samples = 4,
        .rx_samples = 0,
    };
    _ = c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, &v2cfg);

    const v3cfg: c.ra8_ssie_dma_cfg_t = .{
        .tx_dma_channel = k_ssie_mcdc_dma_valid,
        .rx_dma_channel = k_ssie_mcdc_dma_valid,
        .tx_buffer = &s_txbuf,
        .rx_buffer = null,
        .tx_samples = 4,
        .rx_samples = 4,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, &v3cfg));

    const v4cfg: c.ra8_ssie_dma_cfg_t = .{
        .tx_dma_channel = k_ssie_mcdc_dma_valid,
        .rx_dma_channel = k_ssie_mcdc_dma_valid,
        .tx_buffer = &s_txbuf,
        .rx_buffer = &s_rxbuf,
        .tx_samples = 4,
        .rx_samples = 0,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, &v4cfg));
}

test "ssie MC/DC attach_dma_pair both-out-of-range guard" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ssie_attach_dma_pair(c.k_ra8_ssie_test_ch0, k_ssie_mcdc_dma_valid, k_ssie_mcdc_dma_valid),
    );
    prep();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ssie_attach_dma_pair(c.k_ra8_ssie_test_ch0, k_ssie_mcdc_dma_bad, k_ssie_mcdc_dma_valid),
    );
    prep();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ssie_attach_dma_pair(c.k_ra8_ssie_test_ch0, k_ssie_mcdc_dma_valid, k_ssie_mcdc_dma_bad),
    );
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ssie_attach_dma_pair(c.k_ra8_ssie_test_ch0, k_ssie_mcdc_dma_bad, k_ssie_mcdc_dma_bad),
    );
}

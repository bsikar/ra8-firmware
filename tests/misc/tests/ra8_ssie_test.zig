// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_ssie.c`.

const std = @import("std");
const c = @import("misc_part2_periph_compat");
const soc = @import("soc_ra8");

const k_ssie_cfg_tx_threshold: u8 = 7;
const k_ssie_cfg_tx_threshold2: u8 = 0x40;
const k_ssie_cfg_rx_threshold: u8 = 0x40;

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

test "ssie init happy (controller I2S)" {
    prep();

    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    const reg_ptr = soc.ssie.ra8_ssie(c.k_ra8_ssie_test_ch0);
    try std.testing.expect(reg_ptr != null);
    const reg: *volatile soc.ssie.r_ssie_regs_t = @ptrCast(reg_ptr);

    try std.testing.expect((reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_mst)) != 0);
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_ssie_bclk_div_4) << @intCast(soc.ssie.k_ra8_ssie_bit_ckdv0),
        reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_ckdv),
    );
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_ssie_swl_32) << @intCast(soc.ssie.k_ra8_ssie_bit_swl0),
        reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_swl),
    );
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_ssie_dwl_16) << @intCast(soc.ssie.k_ra8_ssie_bit_dwl0),
        reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_dwl),
    );

    try std.testing.expectEqual(@as(u32, 0), reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_ren_ten));
    try std.testing.expectEqual(@as(u32, 0), reg.SSIOFR & @as(u32, soc.ssie.k_ra8_ssie_mask_omod));
}

test "ssie init propagates MSTP timeout" {
    prep();
    c.ra8_fake_mmio_reset();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRC));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    prep();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_deinit(c.k_ra8_ssie_test_ch0));
}

test "ssie init peripheral TDM-4 24-bit" {
    prep();

    var cfg = makeControllerI2sCfg();
    cfg.role = c.k_ra8_ssie_role_peripheral;
    cfg.format = c.k_ra8_ssie_format_tdm_4;
    cfg.data_word = c.k_ra8_ssie_dwl_24;
    cfg.system_word = c.k_ra8_ssie_swl_32;
    cfg.use_gpt_clk = true;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch1, &cfg));

    const reg_ptr = soc.ssie.ra8_ssie(c.k_ra8_ssie_test_ch1);
    try std.testing.expect(reg_ptr != null);
    const reg: *volatile soc.ssie.r_ssie_regs_t = @ptrCast(reg_ptr);
    try std.testing.expectEqual(@as(u32, 0), reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_mst));
    try std.testing.expect((reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_cks)) != 0);
    try std.testing.expectEqual(@as(u32, soc.ssie.k_ra8_ssie_omod_tdm), reg.SSIOFR & @as(u32, soc.ssie.k_ra8_ssie_mask_omod));
    try std.testing.expectEqual(
        @as(u32, soc.ssie.k_ra8_ssie_frm_alt1) << @intCast(soc.ssie.k_ra8_ssie_bit_frm0),
        reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_frm),
    );
}

test "ssie init covers all seven formats" {
    const Case = struct {
        fmt: c.ra8_ssie_format_t,
        omod: u32,
        frm: u32,
        expect_pdta: bool,
    };
    const cases = [_]Case{
        .{ .fmt = c.k_ra8_ssie_format_i2s, .omod = soc.ssie.k_ra8_ssie_omod_i2s, .frm = soc.ssie.k_ra8_ssie_frm_default, .expect_pdta = false },
        .{ .fmt = c.k_ra8_ssie_format_left_just, .omod = soc.ssie.k_ra8_ssie_omod_i2s, .frm = soc.ssie.k_ra8_ssie_frm_default, .expect_pdta = false },
        .{ .fmt = c.k_ra8_ssie_format_right_just, .omod = soc.ssie.k_ra8_ssie_omod_i2s, .frm = soc.ssie.k_ra8_ssie_frm_default, .expect_pdta = true },
        .{ .fmt = c.k_ra8_ssie_format_monaural, .omod = soc.ssie.k_ra8_ssie_omod_monaural, .frm = soc.ssie.k_ra8_ssie_frm_default, .expect_pdta = false },
        .{ .fmt = c.k_ra8_ssie_format_tdm_4, .omod = soc.ssie.k_ra8_ssie_omod_tdm, .frm = soc.ssie.k_ra8_ssie_frm_alt1, .expect_pdta = false },
        .{ .fmt = c.k_ra8_ssie_format_tdm_6, .omod = soc.ssie.k_ra8_ssie_omod_tdm, .frm = soc.ssie.k_ra8_ssie_frm_alt2, .expect_pdta = false },
        .{ .fmt = c.k_ra8_ssie_format_tdm_8, .omod = soc.ssie.k_ra8_ssie_omod_tdm, .frm = soc.ssie.k_ra8_ssie_frm_alt3, .expect_pdta = false },
    };

    for (cases) |tc| {
        prep();
        var cfg = makeControllerI2sCfg();
        cfg.format = tc.fmt;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

        const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
        try std.testing.expectEqual(tc.omod, reg.SSIOFR & @as(u32, soc.ssie.k_ra8_ssie_mask_omod));
        try std.testing.expectEqual(
            tc.frm << @intCast(soc.ssie.k_ra8_ssie_bit_frm0),
            reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_frm),
        );
        try std.testing.expectEqual(tc.expect_pdta, (reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_pdta)) != 0);
    }
}

test "ssie init walks all 13 CKDV values" {
    const divs = [_]c.ra8_ssie_bclk_div_t{
        c.k_ra8_ssie_bclk_div_1,
        c.k_ra8_ssie_bclk_div_2,
        c.k_ra8_ssie_bclk_div_4,
        c.k_ra8_ssie_bclk_div_8,
        c.k_ra8_ssie_bclk_div_16,
        c.k_ra8_ssie_bclk_div_32,
        c.k_ra8_ssie_bclk_div_64,
        c.k_ra8_ssie_bclk_div_128,
        c.k_ra8_ssie_bclk_div_6,
        c.k_ra8_ssie_bclk_div_12,
        c.k_ra8_ssie_bclk_div_24,
        c.k_ra8_ssie_bclk_div_48,
        c.k_ra8_ssie_bclk_div_96,
    };

    for (divs) |div| {
        prep();
        var cfg = makeControllerI2sCfg();
        cfg.bclk_div = div;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

        const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
        try std.testing.expectEqual(
            @as(u32, @intCast(div)) << @intCast(soc.ssie.k_ra8_ssie_bit_ckdv0),
            reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_ckdv),
        );
    }
}

test "ssie init covers every SWL+DWL combination" {
    const sw = [_]c.ra8_ssie_system_word_t{
        c.k_ra8_ssie_swl_8,
        c.k_ra8_ssie_swl_16,
        c.k_ra8_ssie_swl_24,
        c.k_ra8_ssie_swl_32,
        c.k_ra8_ssie_swl_48,
        c.k_ra8_ssie_swl_64,
        c.k_ra8_ssie_swl_128,
        c.k_ra8_ssie_swl_256,
    };
    const dw = [_]c.ra8_ssie_data_word_t{
        c.k_ra8_ssie_dwl_8,
        c.k_ra8_ssie_dwl_16,
        c.k_ra8_ssie_dwl_18,
        c.k_ra8_ssie_dwl_20,
        c.k_ra8_ssie_dwl_22,
        c.k_ra8_ssie_dwl_24,
        c.k_ra8_ssie_dwl_32,
    };

    for (sw) |s| {
        for (dw) |d| {
            prep();
            var cfg = makeControllerI2sCfg();
            cfg.system_word = s;
            cfg.data_word = d;
            try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

            const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
            try std.testing.expectEqual(
                @as(u32, @intCast(s)) << @intCast(soc.ssie.k_ra8_ssie_bit_swl0),
                reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_swl),
            );
            try std.testing.expectEqual(
                @as(u32, @intCast(d)) << @intCast(soc.ssie.k_ra8_ssie_bit_dwl0),
                reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_dwl),
            );
        }
    }
}

test "ssie init exposes every polarity flag" {
    prep();
    var cfg = makeControllerI2sCfg();
    cfg.long_frame = true;
    cfg.bckp_rising = true;
    cfg.lrckp_low = true;
    cfg.spdp_high = true;
    cfg.byte_swap = true;
    cfg.enable_aucke = true;
    cfg.tx_threshold = k_ssie_cfg_tx_threshold;
    cfg.rx_threshold = 1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    try std.testing.expect((reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_del)) != 0);
    try std.testing.expect((reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_bckp)) != 0);
    try std.testing.expect((reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_lrckp)) != 0);
    try std.testing.expect((reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_spdp)) != 0);
    try std.testing.expect((reg.SSIFCR & @as(u32, soc.ssie.k_ra8_ssie_mask_bsw)) != 0);
    try std.testing.expect((reg.SSIFCR & @as(u32, soc.ssie.k_ra8_ssie_mask_aucke)) != 0);

    try std.testing.expectEqual((@as(u32, 7) << @intCast(soc.ssie.k_ra8_ssie_shift_tdes)) | 1, reg.SSISCR);
}

test "ssie init: LRCONT wins over BCKASTP when both requested" {
    prep();
    var cfg = makeControllerI2sCfg();
    cfg.lr_continue = true;
    cfg.bck_idle_stop = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    try std.testing.expect((reg.SSIOFR & @as(u32, soc.ssie.k_ra8_ssie_mask_lrcont)) != 0);
    try std.testing.expectEqual(@as(u32, 0), reg.SSIOFR & @as(u32, soc.ssie.k_ra8_ssie_mask_bckastp));
}

test "ssie init: BCKASTP alone is honoured" {
    prep();
    var cfg = makeControllerI2sCfg();
    cfg.bck_idle_stop = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    try std.testing.expect((reg.SSIOFR & @as(u32, soc.ssie.k_ra8_ssie_mask_bckastp)) != 0);
}

test "ssie init null cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, null));
}

test "ssie init bad channel" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_init(c.k_ra8_ssie_test_ch_bad, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_init(c.k_ra8_ssie_test_ch_way, &cfg));
}

test "ssie init rejects threshold > 0x1F" {
    prep();
    var cfg = makeControllerI2sCfg();
    cfg.tx_threshold = k_ssie_cfg_tx_threshold2;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
    cfg = makeControllerI2sCfg();
    cfg.rx_threshold = k_ssie_cfg_rx_threshold;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
}

test "ssie deinit clears TEN/REN + AUCKE" {
    prep();

    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    reg.SSICR = reg.SSICR | @as(u32, soc.ssie.k_ra8_ssie_mask_ren_ten);
    reg.SSIFCR = reg.SSIFCR | @as(u32, soc.ssie.k_ra8_ssie_mask_aucke);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_deinit(c.k_ra8_ssie_test_ch0));
    try std.testing.expectEqual(@as(u32, 0), reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_ren_ten));
    try std.testing.expectEqual(@as(u32, 0), reg.SSIFCR & @as(u32, soc.ssie.k_ra8_ssie_mask_aucke));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_deinit(c.k_ra8_ssie_test_ch_bad));
}

test "ssie start TX sets TEN + TIE + TUIEN" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    reg.SSISR = soc.ssie.k_ra8_ssie_mask_iirq;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_start(c.k_ra8_ssie_test_ch0, c.k_ra8_ssie_dir_tx));
    try std.testing.expect((reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_ten)) != 0);
    try std.testing.expectEqual(@as(u32, 0), reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_ren));
    try std.testing.expect((reg.SSICR & (@as(u32, 1) << @intCast(soc.ssie.k_ra8_ssie_bit_tuien))) != 0);
    try std.testing.expect((reg.SSIFCR & @as(u32, soc.ssie.k_ra8_ssie_mask_tie)) != 0);
    try std.testing.expectEqual(@as(u32, 0), reg.SSIFCR & @as(u32, soc.ssie.k_ra8_ssie_mask_rie));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_stop(c.k_ra8_ssie_test_ch0));
    try std.testing.expectEqual(@as(u32, 0), reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_ren_ten));
    try std.testing.expectEqual(@as(u32, 0), reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_err_ien));
    try std.testing.expect((reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_iien)) != 0);
    try std.testing.expectEqual(@as(u32, 0), reg.SSIFCR & @as(u32, soc.ssie.k_ra8_ssie_mask_rie_tie));
}

test "ssie start refuses when SSIE not idle" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    reg.SSISR = 0;
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_ssie_start(c.k_ra8_ssie_test_ch0, c.k_ra8_ssie_dir_rx));

    reg.SSISR = soc.ssie.k_ra8_ssie_mask_iirq;
    reg.SSICR = reg.SSICR | @as(u32, soc.ssie.k_ra8_ssie_mask_ten);
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_ssie_start(c.k_ra8_ssie_test_ch0, c.k_ra8_ssie_dir_rx));
}

test "ssie start is idempotent when already in mode" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    reg.SSISR = soc.ssie.k_ra8_ssie_mask_iirq;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_start(c.k_ra8_ssie_test_ch0, c.k_ra8_ssie_dir_tx));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_start(c.k_ra8_ssie_test_ch0, c.k_ra8_ssie_dir_tx));
}

test "ssie start rejects bad dir / bad channel" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ssie_start(c.k_ra8_ssie_test_ch_bad, c.k_ra8_ssie_dir_tx),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_start(c.k_ra8_ssie_test_ch0, 0));
}

test "ssie stop bad channel" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_stop(c.k_ra8_ssie_test_ch_bad));
}

test "ssie start_recovery clears error flags + SSIRST" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    reg.SSISR = @as(u32, soc.ssie.k_ra8_ssie_mask_err_all) | @as(u32, soc.ssie.k_ra8_ssie_mask_iirq);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_start_recovery(c.k_ra8_ssie_test_ch0));
    try std.testing.expectEqual(@as(u32, 0), reg.SSISR & @as(u32, soc.ssie.k_ra8_ssie_mask_err_all));
    try std.testing.expectEqual(@as(u32, 0), reg.SSIFCR & @as(u32, soc.ssie.k_ra8_ssie_mask_ssirst));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_start_recovery(c.k_ra8_ssie_test_ch_bad));
}

test "ssie mute toggles SSICR.MUEN" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_mute(c.k_ra8_ssie_test_ch0, true));
    try std.testing.expect((reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_muen)) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_mute(c.k_ra8_ssie_test_ch0, false));
    try std.testing.expectEqual(@as(u32, 0), reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_muen));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_mute(c.k_ra8_ssie_test_ch_bad, true));
}

test "ssie set_thresholds writes SSISCR" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_set_thresholds(c.k_ra8_ssie_test_ch0, 0x10, 0x05));
    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    try std.testing.expectEqual((@as(u32, 0x10) << @intCast(soc.ssie.k_ra8_ssie_shift_tdes)) | 0x05, reg.SSISCR);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ssie_set_thresholds(c.k_ra8_ssie_test_ch0, 0x40, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ssie_set_thresholds(c.k_ra8_ssie_test_ch_bad, 0, 0),
    );
}

test "ssie reset wait timeouts" {
    prep();
    c.ra8_fake_mmio_reset();
    const cfg = makeControllerI2sCfg();
    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.SSIFCR));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    prep();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
    reg.SSISR = soc.ssie.k_ra8_ssie_mask_iirq;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.SSIFCR));
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_ssie_start(c.k_ra8_ssie_test_ch0, c.k_ra8_ssie_dir_tx),
    );

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.SSIFCR));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_ssie_start_recovery(c.k_ra8_ssie_test_ch0));
    c.ra8_fake_mmio_reset();
}

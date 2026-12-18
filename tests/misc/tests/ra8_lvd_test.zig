// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_lvd.c`.

const std = @import("std");
const c = @import("misc_part2_periph_compat");
const soc = @import("soc_ra8");

const k_lvd_probe_cr1: u8 = 0xA5;
const k_ra8_lvd_test_bogus_ch: u8 = 99;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_lvd_attach_handler(null, null);
    _ = c.ra8_lvd_attach_channel_handler(c.k_ra8_lvd_ch1, null, null);
    _ = c.ra8_lvd_attach_channel_handler(c.k_ra8_lvd_ch2, null, null);
}

fn makeCfg() c.ra8_lvd_cfg_t {
    return .{
        .threshold = c.k_ra8_lvd_pvdlvl_2_85v,
        .edge = c.k_ra8_lvd_edge_fall,
        .irq_type = c.k_ra8_lvd_irq_maskable,
        .response = c.k_ra8_lvd_response_interrupt,
        .negate = c.k_ra8_lvd_negate_after_voltage,
        .hysteresis = c.k_ra8_lvd_hysteresis_lvd,
        .filter_div = c.k_ra8_lvd_loco_div_2,
        .filter_en = true,
        .irq_enable = true,
        .clear_status = true,
    };
}

test "lvd init happy ch1" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));

    const cmpcr = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cmpcr_off).*;
    try std.testing.expect((cmpcr & soc.lvd.k_ra8_lvd_cmpcr_mask_pvde) != 0);
    try std.testing.expectEqual(c.k_ra8_lvd_pvdlvl_2_85v, cmpcr & soc.lvd.k_ra8_lvd_cmpcr_mask_pvdlvl);

    const cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_cmpe) != 0);
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_rie) != 0);
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_bit3) != 0);
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_dfdis) == 0);

    const cr1 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr1_off).*;
    try std.testing.expect((cr1 & soc.lvd.k_ra8_lvd_cr1_mask_irqsel) != 0);
    try std.testing.expectEqual(c.k_ra8_lvd_edge_fall, cr1 & soc.lvd.k_ra8_lvd_cr1_mask_idtsel);
}

test "lvd init n-channel: no CR1 / SR write" {
    prep();

    soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd2_cr1_off).* = k_lvd_probe_cr1;

    var cfg = makeCfg();
    cfg.response = c.k_ra8_lvd_response_reset;
    cfg.irq_enable = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch4, &cfg));

    const cmpcr = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd4_cmpcr_off).*;
    try std.testing.expect((cmpcr & soc.lvd.k_ra8_lvd_cmpcr_mask_pvde) != 0);
    try std.testing.expectEqual(k_lvd_probe_cr1, soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd2_cr1_off).*);

    const cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd4_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_n_bit6) != 0);
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_re) != 0);
}

test "lvd init n-channel rejects IRQ/NMI response" {
    prep();

    var cfg = makeCfg();
    cfg.response = c.k_ra8_lvd_response_interrupt;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch4, &cfg));

    cfg.response = c.k_ra8_lvd_response_nmi;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch5, &cfg));
}

test "lvd init null cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, null));
}

test "lvd init bad channel" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_channel_init(k_ra8_lvd_test_bogus_ch, &cfg));
}

test "lvd init bad threshold" {
    prep();

    var cfg = makeCfg();
    cfg.threshold = 0x00;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));

    cfg.threshold = 0x10;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));
}

test "lvd init bad edge (0b11 prohibited)" {
    prep();

    var cfg = makeCfg();
    cfg.edge = 0x3;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));
}

test "lvd init bad filter_div" {
    prep();

    var cfg = makeCfg();
    cfg.filter_div = 0x4;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));
}

test "lvd init RN=1 + RHSEL=HVD conflict rejected" {
    prep();

    var cfg = makeCfg();
    cfg.hysteresis = c.k_ra8_lvd_hysteresis_hvd;
    cfg.negate = c.k_ra8_lvd_negate_after_assert;
    cfg.response = c.k_ra8_lvd_response_reset_on_rise;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));
}

test "lvd init response=none leaves RIE clear" {
    prep();

    var cfg = makeCfg();
    cfg.response = c.k_ra8_lvd_response_none;
    cfg.irq_enable = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));

    const cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_rie) == 0);
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_cmpe) != 0);
}

test "lvd init filter_en=false sets DFDIS" {
    prep();

    var cfg = makeCfg();
    cfg.filter_en = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));

    const cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_dfdis) != 0);
}

test "lvd init response=reset sets RI on m channel" {
    prep();

    var cfg = makeCfg();
    cfg.response = c.k_ra8_lvd_response_reset;
    cfg.irq_enable = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));

    const cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_ri) != 0);
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_rie) != 0);
}

test "lvd deinit clears regs" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch2, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_deinit(c.k_ra8_lvd_ch2));

    try std.testing.expectEqual(@as(u8, 0), soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd2_cmpcr_off).*);
    const cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd2_cr0_off).*;
    try std.testing.expectEqual(@as(u8, soc.lvd.k_ra8_lvd_cr0_mask_bit3), cr0 & soc.lvd.k_ra8_lvd_cr0_mask_bit3);
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_cmpe) == 0);
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_rie) == 0);
    try std.testing.expectEqual(@as(u8, 0), soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd2_cr1_off).*);
    try std.testing.expectEqual(@as(u8, 0), soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd2_sr_off).*);
    try std.testing.expectEqual(@as(u8, 0), soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd2_fcr_off).*);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_channel_deinit(k_ra8_lvd_test_bogus_ch));
}

test "lvd set_threshold preserves PVDE" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_set_threshold(c.k_ra8_lvd_ch1, c.k_ra8_lvd_pvdlvl_1_71v));

    const cmpcr = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cmpcr_off).*;
    try std.testing.expect((cmpcr & soc.lvd.k_ra8_lvd_cmpcr_mask_pvde) != 0);
    try std.testing.expectEqual(c.k_ra8_lvd_pvdlvl_1_71v, cmpcr & soc.lvd.k_ra8_lvd_cmpcr_mask_pvdlvl);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_set_threshold(c.k_ra8_lvd_ch1, 0x20));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_lvd_set_threshold(k_ra8_lvd_test_bogus_ch, c.k_ra8_lvd_pvdlvl_2_85v),
    );
}

test "lvd set_irq_edge happy + reject 0b11 + n-chan unsupported" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_set_irq_edge(c.k_ra8_lvd_ch1, c.k_ra8_lvd_edge_both));
    const cr1 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr1_off).*;
    try std.testing.expectEqual(c.k_ra8_lvd_edge_both, cr1 & soc.lvd.k_ra8_lvd_cr1_mask_idtsel);
    try std.testing.expect((cr1 & soc.lvd.k_ra8_lvd_cr1_mask_irqsel) != 0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_set_irq_edge(c.k_ra8_lvd_ch1, 0x3));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_lvd_set_irq_edge(c.k_ra8_lvd_ch4, c.k_ra8_lvd_edge_rise));
}

test "lvd set_irq_kind nmi/maskable preserves IDTSEL" {
    prep();

    var cfg = makeCfg();
    cfg.edge = c.k_ra8_lvd_edge_rise;
    cfg.irq_type = c.k_ra8_lvd_irq_maskable;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_set_irq_kind(c.k_ra8_lvd_ch1, c.k_ra8_lvd_irq_nmi));
    const cr1 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr1_off).*;
    try std.testing.expect((cr1 & soc.lvd.k_ra8_lvd_cr1_mask_irqsel) == 0);
    try std.testing.expectEqual(c.k_ra8_lvd_edge_rise, cr1 & soc.lvd.k_ra8_lvd_cr1_mask_idtsel);

    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_lvd_set_irq_kind(c.k_ra8_lvd_ch5, c.k_ra8_lvd_irq_maskable));
}

test "lvd enable_irq / disable_irq" {
    prep();

    var cfg = makeCfg();
    cfg.irq_enable = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));

    var cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_rie) == 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_enable_irq(c.k_ra8_lvd_ch1));
    cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_rie) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_disable_irq(c.k_ra8_lvd_ch1));
    cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_rie) == 0);

    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_lvd_enable_irq(c.k_ra8_lvd_ch4));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_lvd_disable_irq(c.k_ra8_lvd_ch5));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_enable_irq(k_ra8_lvd_test_bogus_ch));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_disable_irq(k_ra8_lvd_test_bogus_ch));
}

test "lvd enable_reset / disable_reset (m channel)" {
    prep();

    var cfg = makeCfg();
    cfg.response = c.k_ra8_lvd_response_none;
    cfg.irq_enable = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_enable_reset(c.k_ra8_lvd_ch1));
    var cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_ri) != 0);
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_rie) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_disable_reset(c.k_ra8_lvd_ch1));
    cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_rie) == 0);
}

test "lvd enable_reset / disable_reset (n channel uses RE)" {
    prep();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_unlock_n_channels());

    var cfg = makeCfg();
    cfg.response = c.k_ra8_lvd_response_reset;
    cfg.irq_enable = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch4, &cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_enable_reset(c.k_ra8_lvd_ch4));
    var cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd4_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_re) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_disable_reset(c.k_ra8_lvd_ch4));
    cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd4_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_re) == 0);
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_n_bit6) != 0);
}

test "lvd enable_cmpe / disable_cmpe" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_channel_init(c.k_ra8_lvd_ch1, &cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_disable_cmpe(c.k_ra8_lvd_ch1));
    var cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_cmpe) == 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lvd_enable_cmpe(c.k_ra8_lvd_ch1));
    cr0 = soc.lvd.ra8_lvd_reg8(soc.lvd.k_ra8_lvd_pvd1_cr0_off).*;
    try std.testing.expect((cr0 & soc.lvd.k_ra8_lvd_cr0_mask_cmpe) != 0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_enable_cmpe(k_ra8_lvd_test_bogus_ch));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_lvd_disable_cmpe(k_ra8_lvd_test_bogus_ch));
}

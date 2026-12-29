//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_lpm ABI (libs/hal/ra8_hal/src/lpm_abi.zig).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const lpm_probe_dpsifr3: u8 = 0x55;
const lpm_probe_dpsifr0: u8 = 0xAA;
const lpm_probe_lpscr: u8 = 0x05;
const lpm_probe_dpsier0: u8 = 0x11;
const lpm_probe_dpsier1: u8 = 0x22;
const lpm_probe_dpsiegr0: u8 = 0x33;
const lpm_probe_sbycr: u8 = 0x40;
const lpm_probe_dpsbycr: u8 = 0x54;
const lpm_probe_top_bit: u8 = 0x80;
const lpm_all_ones: u8 = 0xFF;

const ra8_lpm_test_wupen0_pattern: u32 = 0x0123ABCD;
const ra8_lpm_test_wupen1_pattern: u32 = 0xDEADBEEF;
const ra8_lpm_test_bad_mode_value: u32 = 0x77;
const ra8_lpm_test_poll_budget: u32 = 16;
const ra8_lpm_test_pd_budget: u32 = 8;
const ra8_lpm_test_scr_sleeponexit: u32 = 0x00000002;

const lpm_ulpt_test_bad_prio: u8 = 16;
const lpm_ulpt_test_standby_ms: u32 = 250;
const lpm_ulpt_test_500ms: u32 = 500;
const lpm_ulpt_test_100ms: u32 = 100;
const lpm_ulpt_test_exp_250ms: u32 = 8192;
const lpm_ulpt_test_exp_500ms: u32 = 16384;
const lpm_ulpt_test_raw_ticks: u32 = 1024;
const lpm_ulpt_test_overflow_ms: u32 = 131072000;
const lpm_ulpt_test_loco_stop_bm: u8 = 0x01;

var lpm_ulpt_cb_calls: u32 = 0;

fn makeDefaultCfg() ht.Ra8LpmConfig {
    return .{
        .io_port_keep = true,
        .opa_bus_keep = true,
        .sscr_fast_return = true,
        .dcdc_softstart = soc.lpm.ra8_lpm_dcssmode_256us,
        .sscr_low_power = soc.lpm.ra8_lpm_ss2lp_low,
    };
}

fn testUlptWakeCb(ctx: ?*anyopaque) void {
    if (ctx) |ptr| {
        const count: *u32 = @ptrCast(@alignCast(ptr));
        count.* += 1;
    }
    lpm_ulpt_cb_calls += 1;
}

test "lpm init happy" {
    mocks.ra8_fake_mmap_reset();

    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_init(&cfg));

    try std.testing.expectEqual(@as(u8, soc.lpm.ra8_lpm_sbycr_ope_mask), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_sbycr_off).*);

    const expected_dpsbycr: u8 = @as(u8, soc.lpm.ra8_lpm_dpsbycr_iokeep_mask) |
        (@as(u8, soc.lpm.ra8_lpm_dcssmode_256us) << @intCast(soc.lpm.ra8_lpm_dpsbycr_dcssmode_shift));
    try std.testing.expectEqual(expected_dpsbycr, soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsbycr_off).*);

    const expected_sscr1: u8 = @as(u8, soc.lpm.ra8_lpm_sscr1_ss2fr_mask) |
        (@as(u8, soc.lpm.ra8_lpm_ss2lp_low) << @intCast(soc.lpm.ra8_lpm_sscr1_ss2lp_shift));
    try std.testing.expectEqual(expected_sscr1, soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_sscr1_off).*);

    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_lpscr_off).*);
}

test "lpm init null cfg" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_lpm_init(null));
}

test "lpm init no keep no bus" {
    mocks.ra8_fake_mmap_reset();

    var cfg = makeDefaultCfg();
    cfg.io_port_keep = false;
    cfg.opa_bus_keep = false;
    cfg.sscr_fast_return = false;
    cfg.dcdc_softstart = soc.lpm.ra8_lpm_dcssmode_128us;
    cfg.sscr_low_power = soc.lpm.ra8_lpm_ss2lp_default;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_init(&cfg));

    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_sbycr_off).*);
    const expected: u8 = @as(u8, soc.lpm.ra8_lpm_dcssmode_128us) << @intCast(soc.lpm.ra8_lpm_dpsbycr_dcssmode_shift);
    try std.testing.expectEqual(expected, soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsbycr_off).*);
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_sscr1_off).*);
}

test "lpm set_wakeup_sources" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_lpm_set_wakeup_sources(ra8_lpm_test_wupen0_pattern, ra8_lpm_test_wupen1_pattern),
    );

    try std.testing.expectEqual(ra8_lpm_test_wupen0_pattern, soc.lpm.ra8_lpm_icu_reg32(soc.lpm.ra8_lpm_wupen0_off).*);
    try std.testing.expectEqual(ra8_lpm_test_wupen1_pattern, soc.lpm.ra8_lpm_icu_reg32(soc.lpm.ra8_lpm_wupen1_off).*);
}

test "lpm arm/clear wupen0" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_arm_wupen0_bits(soc.lpm.ra8_lpm_wupen0_irq3));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_arm_wupen0_bits(soc.lpm.ra8_lpm_wupen0_rtcalm));
    try std.testing.expectEqual(
        @as(u32, soc.lpm.ra8_lpm_wupen0_irq3) | @as(u32, soc.lpm.ra8_lpm_wupen0_rtcalm),
        soc.lpm.ra8_lpm_icu_reg32(soc.lpm.ra8_lpm_wupen0_off).*,
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_clear_wupen0_bits(soc.lpm.ra8_lpm_wupen0_irq3));
    try std.testing.expectEqual(@as(u32, soc.lpm.ra8_lpm_wupen0_rtcalm), soc.lpm.ra8_lpm_icu_reg32(soc.lpm.ra8_lpm_wupen0_off).*);
}

test "lpm arm/clear wupen1" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_arm_wupen1_bits(soc.lpm.ra8_lpm_wupen1_ulpt0u));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_arm_wupen1_bits(soc.lpm.ra8_lpm_wupen1_i3c0));
    try std.testing.expectEqual(
        @as(u32, soc.lpm.ra8_lpm_wupen1_ulpt0u) | @as(u32, soc.lpm.ra8_lpm_wupen1_i3c0),
        soc.lpm.ra8_lpm_icu_reg32(soc.lpm.ra8_lpm_wupen1_off).*,
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_clear_wupen1_bits(soc.lpm.ra8_lpm_wupen1_i3c0));
    try std.testing.expectEqual(@as(u32, soc.lpm.ra8_lpm_wupen1_ulpt0u), soc.lpm.ra8_lpm_icu_reg32(soc.lpm.ra8_lpm_wupen1_off).*);
}

test "lpm arm_dpsier all four banks" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_arm_dpsier(soc.lpm.ra8_lpm_dpsier_idx_0, 0xFF));
    try std.testing.expectEqual(@as(u8, 0xFF), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsier0_off).*);
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsifr0_off).*);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_arm_dpsier(soc.lpm.ra8_lpm_dpsier_idx_1, 0xAA));
    try std.testing.expectEqual(@as(u8, 0xAA), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsier1_off).*);

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_lpm_arm_dpsier(soc.lpm.ra8_lpm_dpsier_idx_2, @as(u8, soc.lpm.ra8_lpm_dpsier2_drtcaie_mask)),
    );
    try std.testing.expectEqual(
        @as(u8, soc.lpm.ra8_lpm_dpsier2_drtcaie_mask),
        soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsier2_off).*,
    );

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_lpm_arm_dpsier(soc.lpm.ra8_lpm_dpsier_idx_3, @as(u8, soc.lpm.ra8_lpm_dpsier3_diwdtie_mask)),
    );
    try std.testing.expectEqual(
        @as(u8, soc.lpm.ra8_lpm_dpsier3_diwdtie_mask),
        soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsier3_off).*,
    );

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_lpm_arm_dpsier(@as(soc.lpm.Ra8LpmDpsierIdx, 5), 0x01),
    );
}

test "lpm clear_dpsifr" {
    mocks.ra8_fake_mmap_reset();

    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsifr0_off).* = lpm_all_ones;
    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsifr3_off).* = lpm_probe_top_bit;

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_clear_dpsifr(soc.lpm.ra8_lpm_dpsier_idx_0));
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsifr0_off).*);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_clear_dpsifr(soc.lpm.ra8_lpm_dpsier_idx_3));
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsifr3_off).*);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_lpm_clear_dpsifr(@as(soc.lpm.Ra8LpmDpsierIdx, 9)));
}

test "lpm set_dpsiegr" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_set_dpsiegr(soc.lpm.ra8_lpm_dpsier_idx_0, 0x55));
    try std.testing.expectEqual(@as(u8, 0x55), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsiegr0_off).*);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_set_dpsiegr(soc.lpm.ra8_lpm_dpsier_idx_1, 0xAA));
    try std.testing.expectEqual(@as(u8, 0xAA), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsiegr1_off).*);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_set_dpsiegr(soc.lpm.ra8_lpm_dpsier_idx_2, 0x10));
    try std.testing.expectEqual(@as(u8, 0x10), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsiegr2_off).*);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_set_dpsiegr(soc.lpm.ra8_lpm_dpsier_idx_3, 0x05));
    try std.testing.expectEqual(@as(u8, 0x05), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsiegr3_off).*);
    try std.testing.expectEqual(@as(u8, 0x10), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsiegr2_off).*);

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_lpm_set_dpsiegr(@as(soc.lpm.Ra8LpmDpsierIdx, 4), 0xFF),
    );
}

test "lpm snooze_set_request_sources" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_snooze_set_request_sources(true, true, true));

    const want_w1: u32 = @as(u32, soc.lpm.ra8_lpm_wupen1_ulpt0u) | @as(u32, soc.lpm.ra8_lpm_wupen1_ulpt1u);
    try std.testing.expectEqual(want_w1, soc.lpm.ra8_lpm_icu_reg32(soc.lpm.ra8_lpm_wupen1_off).*);
    try std.testing.expectEqual(@as(u32, soc.lpm.ra8_lpm_wupen0_acmphs0), soc.lpm.ra8_lpm_icu_reg32(soc.lpm.ra8_lpm_wupen0_off).*);
}

test "lpm snooze_set_end_sources" {
    mocks.ra8_fake_mmap_reset();

    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsifr3_off).* = lpm_all_ones;

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_snooze_set_end_sources(true, false, true, false));

    const want: u8 = @as(u8, soc.lpm.ra8_lpm_dpsier3_dulpt0ie_mask) | @as(u8, soc.lpm.ra8_lpm_dpsier3_dusbfsie_mask);
    try std.testing.expectEqual(want, soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsier3_off).*);
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsifr3_off).*);
}

test "lpm set_ram_retention" {
    mocks.ra8_fake_mmap_reset();

    var cfg: ht.Ra8LpmRamRetention = .{
        .pdramscr0_bits = @as(u16, soc.lpm.ra8_lpm_pdramscr0_all_keep),
        .cpu0_tcm_keep = true,
        .cpu1_tcm_keep = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_set_ram_retention(&cfg));
    try std.testing.expectEqual(
        @as(u16, soc.lpm.ra8_lpm_pdramscr0_all_keep),
        soc.lpm.ra8_lpm_sysc_reg16(soc.lpm.ra8_lpm_pdramscr0_off).*,
    );
    try std.testing.expectEqual(
        @as(u8, soc.lpm.ra8_lpm_pdramscr1_rkeep0_mask),
        soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_pdramscr1_off).*,
    );

    cfg.cpu0_tcm_keep = false;
    cfg.cpu1_tcm_keep = true;
    cfg.pdramscr0_bits = @as(u16, soc.lpm.ra8_lpm_pdramscr0_sram1_keep);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_set_ram_retention(&cfg));
    try std.testing.expectEqual(
        @as(u16, soc.lpm.ra8_lpm_pdramscr0_sram1_keep),
        soc.lpm.ra8_lpm_sysc_reg16(soc.lpm.ra8_lpm_pdramscr0_off).*,
    );
    try std.testing.expectEqual(
        @as(u8, soc.lpm.ra8_lpm_pdramscr1_rkeep1_mask),
        soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_pdramscr1_off).*,
    );

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_lpm_set_ram_retention(null));
}

test "lpm set_ldo_standby" {
    mocks.ra8_fake_mmap_reset();

    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_opccr_off).* = 0;

    const cfg: ht.Ra8LpmLdoCfg = .{
        .pll1 = soc.lpm.ra8_lpm_ldo_retained,
        .pll2 = soc.lpm.ra8_lpm_ldo_disabled,
        .hoco = soc.lpm.ra8_lpm_ldo_retained,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_set_ldo_standby(&cfg));
    try std.testing.expectEqual(
        @as(u8, soc.lpm.ra8_lpm_ldocr_skeep_mask),
        soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_pll1ldocr_off).* & @as(u8, soc.lpm.ra8_lpm_ldocr_skeep_mask),
    );
    try std.testing.expectEqual(
        @as(u8, 0),
        soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_pll2ldocr_off).* & @as(u8, soc.lpm.ra8_lpm_ldocr_skeep_mask),
    );
    try std.testing.expectEqual(
        @as(u8, soc.lpm.ra8_lpm_ldocr_skeep_mask),
        soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_hocoldocr_off).* & @as(u8, soc.lpm.ra8_lpm_ldocr_skeep_mask),
    );

    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_opccr_off).* = 0x01;
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_lpm_set_ldo_standby(&cfg));

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_lpm_set_ldo_standby(null));
}

test "lpm set_clock_stop / get_clock_stop" {
    mocks.ra8_fake_mmap_reset();

    var v = false;
    const clocks = [_]ht.Ra8LpmClock{
        ht.ra8_lpm_clock_moco,
        ht.ra8_lpm_clock_hoco,
        ht.ra8_lpm_clock_loco,
        ht.ra8_lpm_clock_main,
        ht.ra8_lpm_clock_sub,
    };
    for (clocks) |clk| {
        try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_set_clock_stop(clk, true));
        try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_get_clock_stop(clk, &v));
        try std.testing.expect(v);
        try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_set_clock_stop(clk, false));
        try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_get_clock_stop(clk, &v));
        try std.testing.expect(!v);
    }

    const prcr_after: u16 = soc.lpm.ra8_lpm_sysc_reg16(soc.lpm.ra8_lpm_prcr_off).*;
    try std.testing.expectEqual(@as(u16, soc.lpm.ra8_lpm_prcr_key), prcr_after);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_lpm_set_clock_stop(ht.ra8_lpm_clock_count, true));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_lpm_get_clock_stop(ht.ra8_lpm_clock_count, &v));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_lpm_get_clock_stop(ht.ra8_lpm_clock_moco, null));
}

test "lpm get_opccr + wait_for_opccr" {
    mocks.ra8_fake_mmap_reset();

    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_opccr_off).* = 0x00;
    var v: u8 = lpm_all_ones;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_get_opccr(&v));
    try std.testing.expectEqual(@as(u8, 0x00), v);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_wait_for_opccr(ra8_lpm_test_poll_budget));

    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_opccr_off).* = @as(u8, soc.lpm.ra8_lpm_opccr_opcmtsf_msk);
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_lpm_wait_for_opccr(ra8_lpm_test_poll_budget));

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_lpm_wait_for_opccr(0));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_lpm_get_opccr(null));
}

test "lpm graphics_power_on" {
    mocks.ra8_fake_mmap_reset();

    const pdctrgd = soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_pdctrgd_off);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_lpm_graphics_power_on(0));

    pdctrgd.* = 0x00;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_graphics_power_on(ra8_lpm_test_pd_budget));

    pdctrgd.* = @as(u8, soc.lpm.ra8_lpm_pdctr_pdpgsf_mask);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_graphics_power_on(ra8_lpm_test_pd_budget));
    try std.testing.expectEqual(@as(u8, 0x00), pdctrgd.*);

    pdctrgd.* = @as(u8, soc.lpm.ra8_lpm_pdctr_pdpgsf_mask) | @as(u8, soc.lpm.ra8_lpm_pdctr_pdcsf_mask);
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_lpm_graphics_power_on(ra8_lpm_test_pd_budget));
}

test "lpm prcr unlock/relock" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_prcr_unlock());
    const prcr_after_unlock: u16 = soc.lpm.ra8_lpm_sysc_reg16(soc.lpm.ra8_lpm_prcr_off).*;
    try std.testing.expectEqual(@as(u16, soc.lpm.ra8_lpm_prcr_key), prcr_after_unlock & @as(u16, 0xFF00));
    try std.testing.expect((prcr_after_unlock & @as(u16, soc.lpm.ra8_lpm_prcr_prc1_msk)) != 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_prcr_relock());
    const prcr_after_relock: u16 = soc.lpm.ra8_lpm_sysc_reg16(soc.lpm.ra8_lpm_prcr_off).*;
    try std.testing.expectEqual(@as(u16, soc.lpm.ra8_lpm_prcr_key), prcr_after_relock & @as(u16, 0xFF00));
    try std.testing.expect((prcr_after_relock & @as(u16, soc.lpm.ra8_lpm_prcr_prc1_msk)) == 0);
}

test "lpm enter sleep modes" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_enter_sleep(soc.lpm.ra8_sleep_mode_sleep));
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_lpscr_off).*);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_enter_sleep(soc.lpm.ra8_sleep_mode_deep_sleep));
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_lpscr_off).*);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_enter_sleep(soc.lpm.ra8_sleep_mode_software_std));
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_lpscr_off).*);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_enter_sleep(soc.lpm.ra8_sleep_mode_deep_standby_1));
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_lpscr_off).*);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_enter_sleep(soc.lpm.ra8_sleep_mode_deep_standby_2));
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_lpscr_off).*);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_enter_sleep(soc.lpm.ra8_sleep_mode_deep_standby_3));
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_lpscr_off).*);
}

test "lpm enter_sleep drives SCR.SLEEPDEEP as RMW" {
    mocks.ra8_fake_mmap_reset();

    const scr = soc.lpm.ra8_lpm_scb_scr();
    scr.* = ra8_lpm_test_scr_sleeponexit;

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_enter_sleep(soc.lpm.ra8_sleep_mode_deep_sleep));
    try std.testing.expectEqual(ra8_lpm_test_scr_sleeponexit, scr.*);

    scr.* = ra8_lpm_test_scr_sleeponexit | @as(u32, soc.lpm.ra8_lpm_scb_scr_sleepdeep);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_enter_sleep(soc.lpm.ra8_sleep_mode_sleep));
    try std.testing.expectEqual(ra8_lpm_test_scr_sleeponexit, scr.*);

    scr.* = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_enter_sleep(soc.lpm.ra8_sleep_mode_software_std));
    try std.testing.expectEqual(@as(u32, 0), scr.*);
}

test "lpm enter_deep_standby helper" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_enter_deep_standby());
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_lpscr_off).*);
}

test "lpm enter sleep bad mode" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_lpm_enter_sleep(@as(soc.lpm.Ra8SleepMode, ra8_lpm_test_bad_mode_value)),
    );
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_lpscr_off).*);
}

test "lpm get_status packs SBYCR/DPSBYCR/LPSCR/SSCR1" {
    mocks.ra8_fake_mmap_reset();

    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_sbycr_off).* = lpm_probe_sbycr;
    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsbycr_off).* = lpm_probe_dpsbycr;
    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_lpscr_off).* = lpm_probe_lpscr;
    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_sscr1_off).* = lpm_probe_lpscr;

    var status: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_get_status(&status));
    try std.testing.expectEqual(@as(u32, 0x05055440), status);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_lpm_get_status(null));
}

test "lpm get_exit_cause packs WUPEN0/WUPEN1" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_lpm_set_wakeup_sources(ra8_lpm_test_wupen0_pattern, ra8_lpm_test_wupen1_pattern),
    );
    var cause: u64 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_get_exit_cause(&cause));

    const expected: u64 = @as(u64, ra8_lpm_test_wupen0_pattern) | (@as(u64, ra8_lpm_test_wupen1_pattern) << 32);
    try std.testing.expectEqual(expected, cause);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_lpm_get_exit_cause(null));
}

test "lpm get_dpsi_state snapshots all banks" {
    mocks.ra8_fake_mmap_reset();

    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsier0_off).* = lpm_probe_dpsier0;
    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsier1_off).* = lpm_probe_dpsier1;
    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsier2_off).* = 0x03;
    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsier3_off).* = lpm_probe_top_bit;
    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsifr0_off).* = lpm_probe_dpsifr0;
    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsifr3_off).* = lpm_probe_dpsifr3;
    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsiegr0_off).* = lpm_probe_dpsiegr0;
    soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsiegr2_off).* = 0x10;

    var enables: [4]u8 = @splat(0);
    var flags: [4]u8 = @splat(0);
    var edges: [3]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_get_dpsi_state(&enables, &flags, &edges));
    try std.testing.expectEqual(@as(u8, 0x11), enables[0]);
    try std.testing.expectEqual(@as(u8, 0x22), enables[1]);
    try std.testing.expectEqual(@as(u8, 0x03), enables[2]);
    try std.testing.expectEqual(@as(u8, 0x80), enables[3]);
    try std.testing.expectEqual(@as(u8, 0xAA), flags[0]);
    try std.testing.expectEqual(@as(u8, 0x55), flags[3]);
    try std.testing.expectEqual(@as(u8, 0x33), edges[0]);
    try std.testing.expectEqual(@as(u8, 0x10), edges[2]);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_lpm_get_dpsi_state(null, &flags, &edges));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_lpm_get_dpsi_state(&enables, null, &edges));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_lpm_get_dpsi_state(&enables, &flags, null));
}

test "lpm deinit resets registers" {
    mocks.ra8_fake_mmap_reset();

    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_set_wakeup_sources(0xFFFFFFFF, 0xFFFFFFFF));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_arm_dpsier(soc.lpm.ra8_lpm_dpsier_idx_0, 0xFF));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_enter_sleep(soc.lpm.ra8_sleep_mode_software_std));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_deinit());
    try std.testing.expectEqual(@as(u32, 0), soc.lpm.ra8_lpm_icu_reg32(soc.lpm.ra8_lpm_wupen0_off).*);
    try std.testing.expectEqual(@as(u32, 0), soc.lpm.ra8_lpm_icu_reg32(soc.lpm.ra8_lpm_wupen1_off).*);
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_lpscr_off).*);
    try std.testing.expectEqual(@as(u8, soc.lpm.ra8_lpm_sbycr_reset_val), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_sbycr_off).*);
    try std.testing.expectEqual(@as(u8, soc.lpm.ra8_lpm_dpsbycr_reset_val), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsbycr_off).*);
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_sscr1_off).*);
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsier0_off).*);
}

test "lpm ulpt ms_to_ticks conversions and bounds" {
    var ticks: u32 = 0;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_lpm_ulpt_ms_to_ticks(lpm_ulpt_test_100ms, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_lpm_ulpt_ms_to_ticks(0, &ticks));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_ulpt_ms_to_ticks(lpm_ulpt_test_500ms, &ticks));
    try std.testing.expectEqual(lpm_ulpt_test_exp_500ms, ticks);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_lpm_ulpt_ms_to_ticks(lpm_ulpt_test_overflow_ms, &ticks));
}

test "lpm ulpt prepare, standby cycle, timeout guard, and disarm" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_lpm_ulpt_wake_prepare(null, null, lpm_ulpt_test_bad_prio));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_ulpt_wake_prepare(null, null, ht.ra8_lpm_ulpt_default_isr_prio));
    var ctx_count: u32 = 0;
    lpm_ulpt_cb_calls = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_lpm_ulpt_wake_prepare(testUlptWakeCb, &ctx_count, ht.ra8_lpm_ulpt_default_isr_prio),
    );

    var slot: u16 = @as(u16, ht.ra8_isr_slot_count);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_lookup_slot(soc.elc.ra8_elc_event_ulpt0_ulpti, &slot));
    try std.testing.expect(slot != @as(u16, ht.ra8_isr_slot_none));
    try std.testing.expect((soc.lpm.ra8_lpm_icu_reg32(soc.lpm.ra8_lpm_wupen1_off).* & @as(u32, soc.lpm.ra8_lpm_wupen1_ulpt0u)) != 0);
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_lococr_off).* & lpm_ulpt_test_loco_stop_bm);

    hal.abi.ra8_isr_dispatch(slot);
    try std.testing.expectEqual(@as(u32, 1), ctx_count);
    try std.testing.expectEqual(@as(u32, 1), lpm_ulpt_cb_calls);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_lpm_ulpt_standby_ticks(0));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_lpm_ulpt_standby_ms(0));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_ulpt_standby_ms(lpm_ulpt_test_standby_ms));
    const reg = soc.ulpt.ra8_ulpt(0);
    try std.testing.expectEqual(lpm_ulpt_test_exp_250ms, reg.?.*.ULPTCNT);
    try std.testing.expectEqual(@as(u8, 0), reg.?.*.ULPTCR);
    try std.testing.expectEqual(
        @as(u16, 0),
        soc.lpm.ra8_lpm_sysc_reg16(soc.lpm.ra8_lpm_prcr_off).* & @as(u16, soc.lpm.ra8_lpm_prcr_prc1_msk),
    );

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(&reg.?.*.ULPTCR, 0));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_lpm_ulpt_standby_ticks(lpm_ulpt_test_raw_ticks));
    try std.testing.expectEqual(
        @as(u16, 0),
        soc.lpm.ra8_lpm_sysc_reg16(soc.lpm.ra8_lpm_prcr_off).* & @as(u16, soc.lpm.ra8_lpm_prcr_prc1_msk),
    );

    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_lpm_ulpt_wake_disarm());
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_lookup_slot(soc.elc.ra8_elc_event_ulpt0_ulpti, &slot));
    try std.testing.expectEqual(@as(u16, ht.ra8_isr_slot_none), slot);
    try std.testing.expectEqual(
        @as(u32, 0),
        soc.lpm.ra8_lpm_icu_reg32(soc.lpm.ra8_lpm_wupen1_off).* & @as(u32, soc.lpm.ra8_lpm_wupen1_ulpt0u),
    );
}

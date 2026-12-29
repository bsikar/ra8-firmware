//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for adc (ADC_B polling driver, FSP-verified layout).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const adc_resolution_invalid: u8 = 9;
const adc_trigger_invalid: u8 = 7;
const adc_poison_out: u16 = 0xBEEF;

const ra8_adc_test_ch_zero: u8 = 0;
const ra8_adc_test_ch_valid: u8 = 5;
const ra8_adc_test_ch_max: u8 = 22;
const ra8_adc_test_ch_hcr_no_addr: u8 = 23;
const ra8_adc_test_ch_oor: u8 = 24;
const ra8_adc_test_ch_huge: u8 = 200;

const ra8_adc_test_result_a: u16 = 0x1234;
const ra8_adc_test_result_b: u16 = 0x0BEE;

const ra8_adc_test_default_group_mask: u32 = 0x00000001;
const ra8_adc_test_trgen_group_bit: u32 = 0x00000001;
const ra8_adc_test_trgen_all: u32 = 0xFFFFFFFF;
const ra8_adc_test_admd0_single_scan: u32 = 0x00000000;
const ra8_adc_test_admd0_continuous: u32 = 0x00000001;

var adc_cb_count: u32 = 0;
var adc_cb_last_result: u16 = 0;
var adc_cb_last_ctx: ?*anyopaque = null;

fn stubAdcCb(ctx: ?*anyopaque, result: u16) void {
    adc_cb_count += 1;
    adc_cb_last_result = result;
    adc_cb_last_ctx = ctx;
}

fn adcAdprcOf(ch: u8) u32 {
    const opcrc = soc.adc_b.ra8_adc_b_addopcrc(ch).?.*;
    return (opcrc & soc.adc_b.ra8_addopcrc_mask_adprc) >> @intCast(soc.adc_b.ra8_addopcrc_bit_adprc);
}

fn makeCfg() ht.Ra8AdcCfg {
    return .{
        .resolution = ht.ra8_adc_res_14bit,
        .trigger = ht.ra8_adc_trig_software,
        .right_aligned = true,
        .scan_mode = false,
    };
}

test "adc init happy" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    try std.testing.expect((soc.adc_b.ra8_adc_b_adclkenr().* & soc.adc_b.ra8_adclkenr_mask_clken) != 0);
    try std.testing.expectEqual(@as(u32, soc.adc_b.ra8_adclkcr_pclka_div3), soc.adc_b.ra8_adc_b_adclkcr().*);
    try std.testing.expectEqual(@as(u32, soc.adc_b.ra8_adcnvstr_default), soc.adc_b.ra8_adc_b_adcnvstr().*);
    try std.testing.expectEqual(@as(u32, soc.adc_b.ra8_adsstr0_default), soc.adc_b.ra8_adc_b_adsstr0().*);
    try std.testing.expectEqual(@as(u32, soc.adc_b.ra8_adcalstcr_default), soc.adc_b.ra8_adc_b_adcalstcr().*);
    try std.testing.expectEqual(
        ra8_adc_test_admd0_single_scan,
        soc.adc_b.ra8_adc_b_admdr().* & soc.adc_b.ra8_admdr_mask_admd0,
    );
    try std.testing.expectEqual(
        ra8_adc_test_default_group_mask,
        soc.adc_b.ra8_adc_b_adsger().* & soc.adc_b.ra8_adsger_mask_sgren,
    );
}

test "adc read_channel null out" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_zero, null),
    );
}

test "adc read_channel out of range" {
    mocks.ra8_fake_mmap_reset();

    var raw: u16 = 0;
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_oor, &raw),
    );
}

test "adc read_channel huge ch" {
    mocks.ra8_fake_mmap_reset();

    var raw: u16 = 0;
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_huge, &raw),
    );
}

test "adc read_channel: ch 23 (hcr valid, addr oob)" {
    mocks.ra8_fake_mmap_reset();
    var raw: u16 = 0;
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_hcr_no_addr, &raw),
    );
}

test "adc read_channel: ADACT0 idle -> completes" {
    mocks.ra8_fake_mmap_reset();

    soc.adc_b.ra8_adc_b_addr(ra8_adc_test_ch_zero).?.* = ra8_adc_test_result_a;

    var raw: u16 = 0;
    const err = hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_zero, &raw);

    try std.testing.expectEqual(fw_core.err.ok, err);
    try std.testing.expectEqual(ra8_adc_test_result_a, raw);

    const chcr = soc.adc_b.ra8_adc_b_adchcr(ra8_adc_test_ch_zero).?.*;
    try std.testing.expectEqual(
        @as(u32, 0),
        (chcr & soc.adc_b.ra8_adchcr_mask_cnvcs) >> @intCast(soc.adc_b.ra8_adchcr_bit_cnvcs),
    );
    try std.testing.expectEqual(
        @as(u32, soc.adc_b.ra8_adchcr_sgsel_base),
        (chcr & soc.adc_b.ra8_adchcr_mask_sgsel) >> @intCast(soc.adc_b.ra8_adchcr_bit_sgsel),
    );
}

test "adc read_channel: poll timeout" {
    mocks.ra8_fake_mmap_reset();

    soc.adc_b.ra8_adc_b_adsr().* = soc.adc_b.ra8_adsr_mask_adact0;

    var raw: u16 = adc_poison_out;
    const err = hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_valid, &raw);
    try std.testing.expectEqual(fw_core.err.hw_timeout, err);
    try std.testing.expectEqual(@as(u16, 0), raw);
}

test "adc init configured: 14b right-aligned" {
    mocks.ra8_fake_mmap_reset();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init_configured(&cfg));

    try std.testing.expectEqual(
        ra8_adc_test_admd0_single_scan,
        soc.adc_b.ra8_adc_b_admdr().* & soc.adc_b.ra8_admdr_mask_admd0,
    );
    for (0..soc.adc_b.ra8_adc_b_max_channels) |ch| {
        try std.testing.expectEqual(@as(u32, 0), soc.adc_b.ra8_adc_b_adchcr(@intCast(ch)).?.*);
    }
}

test "adc init configured null" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_adc_init_configured(null));
}

test "adc init configured: scan mode" {
    mocks.ra8_fake_mmap_reset();

    var cfg = makeCfg();
    cfg.scan_mode = true;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(
        ra8_adc_test_admd0_continuous,
        soc.adc_b.ra8_adc_b_admdr().* & soc.adc_b.ra8_admdr_mask_admd0,
    );
}

test "adc init configured: software trigger clears STTRGEN" {
    mocks.ra8_fake_mmap_reset();

    soc.adc_b.ra8_adc_b_adtrgenr().* = ra8_adc_test_trgen_all;

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(
        @as(u32, 0),
        soc.adc_b.ra8_adc_b_adtrgenr().* & ra8_adc_test_trgen_group_bit,
    );
}

test "adc init configured: external-pin trigger arms STTRGEN" {
    mocks.ra8_fake_mmap_reset();

    var cfg = makeCfg();
    cfg.trigger = ht.ra8_adc_trig_external;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(
        ra8_adc_test_trgen_group_bit,
        soc.adc_b.ra8_adc_b_adtrgenr().* & ra8_adc_test_trgen_group_bit,
    );
}

test "adc init configured: ELC trigger arms STTRGEN" {
    mocks.ra8_fake_mmap_reset();

    var cfg = makeCfg();
    cfg.trigger = ht.ra8_adc_trig_elc;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(
        ra8_adc_test_trgen_group_bit,
        soc.adc_b.ra8_adc_b_adtrgenr().* & ra8_adc_test_trgen_group_bit,
    );
}

test "adc init configured: unknown trigger rejected" {
    mocks.ra8_fake_mmap_reset();

    var cfg = makeCfg();
    cfg.trigger = @as(ht.Ra8AdcTrigger, adc_trigger_invalid);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(@as(u32, 0), soc.adc_b.ra8_adc_b_admdr().*);
}

test "adc init configured: left-aligned rejected" {
    mocks.ra8_fake_mmap_reset();

    var cfg = makeCfg();
    cfg.right_aligned = false;
    try std.testing.expectEqual(fw_core.err.not_supported, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(@as(u32, 0), soc.adc_b.ra8_adc_b_admdr().*);
    try std.testing.expectEqual(
        @as(u32, 0),
        soc.adc_b.ra8_adc_b_adclkenr().* & soc.adc_b.ra8_adclkenr_mask_clken,
    );
}

test "adc init legacy: software trigger clears STTRGEN" {
    mocks.ra8_fake_mmap_reset();

    soc.adc_b.ra8_adc_b_adtrgenr().* = ra8_adc_test_trgen_all;

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    try std.testing.expectEqual(
        @as(u32, 0),
        soc.adc_b.ra8_adc_b_adtrgenr().* & ra8_adc_test_trgen_group_bit,
    );
}

test "adc deinit" {
    mocks.ra8_fake_mmap_reset();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_deinit());
    try std.testing.expectEqual(@as(u32, 0), soc.adc_b.ra8_adc_b_admdr().*);
    try std.testing.expectEqual(@as(u32, 0), soc.adc_b.ra8_adc_b_adsger().*);
    try std.testing.expectEqual(@as(u32, 0), soc.adc_b.ra8_adc_b_adclkenr().*);
}

test "adc set_resolution updates ADDOPCRC.ADPRC" {
    mocks.ra8_fake_mmap_reset();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(
        @as(u32, soc.adc_b.ra8_addopcrc_adprc_14bit),
        adcAdprcOf(ra8_adc_test_ch_zero),
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_set_resolution(ht.ra8_adc_res_16bit));
    try std.testing.expectEqual(
        @as(u32, soc.adc_b.ra8_addopcrc_adprc_16bit),
        adcAdprcOf(ra8_adc_test_ch_zero),
    );
    try std.testing.expectEqual(
        @as(u32, soc.adc_b.ra8_addopcrc_adprc_16bit),
        adcAdprcOf(ra8_adc_test_ch_valid),
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_set_resolution(ht.ra8_adc_res_12bit));
    try std.testing.expectEqual(
        @as(u32, soc.adc_b.ra8_addopcrc_adprc_12bit),
        adcAdprcOf(ra8_adc_test_ch_valid),
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_set_resolution(ht.ra8_adc_res_10bit));
    try std.testing.expectEqual(
        @as(u32, soc.adc_b.ra8_addopcrc_adprc_10bit),
        adcAdprcOf(ra8_adc_test_ch_max),
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_set_resolution(ht.ra8_adc_res_14bit));
    try std.testing.expectEqual(
        @as(u32, soc.adc_b.ra8_addopcrc_adprc_14bit),
        adcAdprcOf(ra8_adc_test_ch_valid),
    );

    try std.testing.expectEqual(
        ra8_adc_test_admd0_single_scan,
        soc.adc_b.ra8_adc_b_admdr().* & soc.adc_b.ra8_admdr_mask_admd0,
    );
}

test "adc set_resolution bad" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_adc_set_resolution(@as(ht.Ra8AdcResolution, adc_resolution_invalid)),
    );
}

test "adc init configured: 16-bit ADPRC" {
    mocks.ra8_fake_mmap_reset();

    var cfg = makeCfg();
    cfg.resolution = ht.ra8_adc_res_16bit;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(
        @as(u32, soc.adc_b.ra8_addopcrc_adprc_16bit),
        adcAdprcOf(ra8_adc_test_ch_zero),
    );
    try std.testing.expectEqual(
        @as(u32, soc.adc_b.ra8_addopcrc_adprc_16bit),
        adcAdprcOf(ra8_adc_test_ch_max),
    );
}

test "adc init configured: bad resolution rejected" {
    mocks.ra8_fake_mmap_reset();

    var cfg = makeCfg();
    cfg.resolution = @as(ht.Ra8AdcResolution, adc_resolution_invalid);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_adc_init_configured(&cfg));
}

test "adc status read + clear" {
    mocks.ra8_fake_mmap_reset();

    soc.adc_b.ra8_adc_b_adsr().* = soc.adc_b.ra8_adsr_mask_adact0;
    soc.adc_b.ra8_adc_b_adintcr().* = 1;

    var mask: u16 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_get_status(&mask));
    try std.testing.expect((mask & ht.ra8_adc_status_busy) != 0);
    try std.testing.expect((mask & ht.ra8_adc_status_ie) != 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_clear_status());
    try std.testing.expectEqual(@as(u32, soc.adc_b.ra8_adsr_mask_adact0), soc.adc_b.ra8_adc_b_adsr().*);
    try std.testing.expectEqual(@as(u32, soc.adc_b.ra8_adscanendsr_all), soc.adc_b.ra8_adc_b_adscanendscr().*);
    try std.testing.expectEqual(@as(u32, soc.adc_b.ra8_aderscr_mask_all), soc.adc_b.ra8_adc_b_aderscr().*);
    try std.testing.expectEqual(@as(u32, 0x3), soc.adc_b.ra8_adc_b_adcalendscr().*);
}

test "adc status null" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_adc_get_status(null));
}

test "adc attach + dispatch" {
    mocks.ra8_fake_mmap_reset();
    adc_cb_count = 0;
    adc_cb_last_result = 0;
    adc_cb_last_ctx = null;

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_attach_handler(stubAdcCb, @ptrFromInt(0xA5A5)),
    );

    const addr = soc.adc_b.ra8_adc_b_addr(ra8_adc_test_ch_valid);
    addr.?.* = ra8_adc_test_result_a;

    hal.direct.ra8_adc_dispatch_cnv_end(ra8_adc_test_ch_valid);
    try std.testing.expectEqual(@as(u32, 1), adc_cb_count);
    try std.testing.expectEqual(ra8_adc_test_result_a, adc_cb_last_result);
}

test "adc dispatch no handler" {
    mocks.ra8_fake_mmap_reset();
    adc_cb_count = 0;

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_attach_handler(null, null));
    hal.direct.ra8_adc_dispatch_cnv_end(ra8_adc_test_ch_valid);
    hal.direct.ra8_adc_dispatch_cnv_end(ra8_adc_test_ch_oor);
    try std.testing.expectEqual(@as(u32, 0), adc_cb_count);
}

test "adc power transition" {
    mocks.ra8_fake_mmap_reset();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_enter_stop());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_exit_stop());
}

test "adc live-clock: calibration + scan-end handshake" {
    mocks.ra8_fake_mmap_reset();

    soc.adc_b.ra8_adc_b_adclksr().* = soc.adc_b.ra8_adclksr_mask_clksr;
    soc.adc_b.ra8_adc_b_adcalendsr().* = soc.adc_b.ra8_adcalendsr_adc0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    try std.testing.expectEqual(@as(u32, soc.adc_b.ra8_adcalendsr_adc0), soc.adc_b.ra8_adc_b_adcalendscr().*);

    soc.adc_b.ra8_adc_b_adscanendsr().* = ra8_adc_test_default_group_mask;
    soc.adc_b.ra8_adc_b_addr(ra8_adc_test_ch_valid).?.* = ra8_adc_test_result_b;
    var raw: u16 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_valid, &raw));
    try std.testing.expectEqual(ra8_adc_test_result_b, raw);
    try std.testing.expectEqual(ra8_adc_test_default_group_mask, soc.adc_b.ra8_adc_b_adscanendscr().*);

    soc.adc_b.ra8_adc_b_adscanendsr().* = 0;
    raw = adc_poison_out;
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_valid, &raw),
    );
    try std.testing.expectEqual(@as(u16, 0), raw);
}

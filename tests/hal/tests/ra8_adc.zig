//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for adc (ADC_B polling driver, FSP-verified layout).

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part1_api");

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

fn stubAdcCb(ctx: ?*anyopaque, result: u16) callconv(.c) void {
    adc_cb_count += 1;
    adc_cb_last_result = result;
    adc_cb_last_ctx = ctx;
}

fn adcAdprcOf(ch: u8) u32 {
    const opcrc = c.ra8_adc_b_addopcrc(ch).?.*;
    return (opcrc & c.k_ra8_addopcrc_mask_adprc) >> @intCast(c.k_ra8_addopcrc_bit_adprc);
}

fn makeCfg() c.Ra8AdcCfg {
    return .{
        .resolution = c.k_ra8_adc_res_14bit,
        .trigger = c.k_ra8_adc_trig_software,
        .right_aligned = true,
        .scan_mode = false,
    };
}

test "adc init happy" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init());
    try std.testing.expect((c.ra8_adc_b_adclkenr().* & c.k_ra8_adclkenr_mask_clken) != 0);
    try std.testing.expectEqual(@as(u32, c.k_ra8_adclkcr_pclka_div3), c.ra8_adc_b_adclkcr().*);
    try std.testing.expectEqual(@as(u32, c.k_ra8_adcnvstr_default), c.ra8_adc_b_adcnvstr().*);
    try std.testing.expectEqual(@as(u32, c.k_ra8_adsstr0_default), c.ra8_adc_b_adsstr0().*);
    try std.testing.expectEqual(@as(u32, c.k_ra8_adcalstcr_default), c.ra8_adc_b_adcalstcr().*);
    try std.testing.expectEqual(
        ra8_adc_test_admd0_single_scan,
        c.ra8_adc_b_admdr().* & c.k_ra8_admdr_mask_admd0,
    );
    try std.testing.expectEqual(
        ra8_adc_test_default_group_mask,
        c.ra8_adc_b_adsger().* & c.k_ra8_adsger_mask_sgren,
    );
}

test "adc read_channel null out" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_zero, null),
    );
}

test "adc read_channel out of range" {
    c.ra8_fake_mmap_reset();

    var raw: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_oor, &raw),
    );
}

test "adc read_channel huge ch" {
    c.ra8_fake_mmap_reset();

    var raw: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_huge, &raw),
    );
}

test "adc read_channel: ch 23 (hcr valid, addr oob)" {
    c.ra8_fake_mmap_reset();
    var raw: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_hcr_no_addr, &raw),
    );
}

test "adc read_channel: ADACT0 idle -> completes" {
    c.ra8_fake_mmap_reset();

    c.ra8_adc_b_addr(ra8_adc_test_ch_zero).?.* = ra8_adc_test_result_a;

    var raw: u16 = 0;
    const err = hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_zero, &raw);

    try std.testing.expectEqual(c.k_ra8_ok, err);
    try std.testing.expectEqual(ra8_adc_test_result_a, raw);

    const chcr = c.ra8_adc_b_adchcr(ra8_adc_test_ch_zero).?.*;
    try std.testing.expectEqual(
        @as(u32, 0),
        (chcr & c.k_ra8_adchcr_mask_cnvcs) >> @intCast(c.k_ra8_adchcr_bit_cnvcs),
    );
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_adchcr_sgsel_base),
        (chcr & c.k_ra8_adchcr_mask_sgsel) >> @intCast(c.k_ra8_adchcr_bit_sgsel),
    );
}

test "adc read_channel: poll timeout" {
    c.ra8_fake_mmap_reset();

    c.ra8_adc_b_adsr().* = c.k_ra8_adsr_mask_adact0;

    var raw: u16 = adc_poison_out;
    const err = hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_valid, &raw);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, err);
    try std.testing.expectEqual(@as(u16, 0), raw);
}

test "adc init configured: 14b right-aligned" {
    c.ra8_fake_mmap_reset();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init_configured(&cfg));

    try std.testing.expectEqual(
        ra8_adc_test_admd0_single_scan,
        c.ra8_adc_b_admdr().* & c.k_ra8_admdr_mask_admd0,
    );
    for (0..c.k_ra8_adc_b_max_channels) |ch| {
        try std.testing.expectEqual(@as(u32, 0), c.ra8_adc_b_adchcr(@intCast(ch)).?.*);
    }
}

test "adc init configured null" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_adc_init_configured(null));
}

test "adc init configured: scan mode" {
    c.ra8_fake_mmap_reset();

    var cfg = makeCfg();
    cfg.scan_mode = true;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(
        ra8_adc_test_admd0_continuous,
        c.ra8_adc_b_admdr().* & c.k_ra8_admdr_mask_admd0,
    );
}

test "adc init configured: software trigger clears STTRGEN" {
    c.ra8_fake_mmap_reset();

    c.ra8_adc_b_adtrgenr().* = ra8_adc_test_trgen_all;

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(
        @as(u32, 0),
        c.ra8_adc_b_adtrgenr().* & ra8_adc_test_trgen_group_bit,
    );
}

test "adc init configured: external-pin trigger arms STTRGEN" {
    c.ra8_fake_mmap_reset();

    var cfg = makeCfg();
    cfg.trigger = c.k_ra8_adc_trig_external;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(
        ra8_adc_test_trgen_group_bit,
        c.ra8_adc_b_adtrgenr().* & ra8_adc_test_trgen_group_bit,
    );
}

test "adc init configured: ELC trigger arms STTRGEN" {
    c.ra8_fake_mmap_reset();

    var cfg = makeCfg();
    cfg.trigger = c.k_ra8_adc_trig_elc;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(
        ra8_adc_test_trgen_group_bit,
        c.ra8_adc_b_adtrgenr().* & ra8_adc_test_trgen_group_bit,
    );
}

test "adc init configured: unknown trigger rejected" {
    c.ra8_fake_mmap_reset();

    var cfg = makeCfg();
    cfg.trigger = @as(c.Ra8AdcTrigger, adc_trigger_invalid);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_adc_b_admdr().*);
}

test "adc init configured: left-aligned rejected" {
    c.ra8_fake_mmap_reset();

    var cfg = makeCfg();
    cfg.right_aligned = false;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_adc_b_admdr().*);
    try std.testing.expectEqual(
        @as(u32, 0),
        c.ra8_adc_b_adclkenr().* & c.k_ra8_adclkenr_mask_clken,
    );
}

test "adc init legacy: software trigger clears STTRGEN" {
    c.ra8_fake_mmap_reset();

    c.ra8_adc_b_adtrgenr().* = ra8_adc_test_trgen_all;

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init());
    try std.testing.expectEqual(
        @as(u32, 0),
        c.ra8_adc_b_adtrgenr().* & ra8_adc_test_trgen_group_bit,
    );
}

test "adc deinit" {
    c.ra8_fake_mmap_reset();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_deinit());
    try std.testing.expectEqual(@as(u32, 0), c.ra8_adc_b_admdr().*);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_adc_b_adsger().*);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_adc_b_adclkenr().*);
}

test "adc set_resolution updates ADDOPCRC.ADPRC" {
    c.ra8_fake_mmap_reset();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_addopcrc_adprc_14bit),
        adcAdprcOf(ra8_adc_test_ch_zero),
    );

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_set_resolution(c.k_ra8_adc_res_16bit));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_addopcrc_adprc_16bit),
        adcAdprcOf(ra8_adc_test_ch_zero),
    );
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_addopcrc_adprc_16bit),
        adcAdprcOf(ra8_adc_test_ch_valid),
    );

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_set_resolution(c.k_ra8_adc_res_12bit));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_addopcrc_adprc_12bit),
        adcAdprcOf(ra8_adc_test_ch_valid),
    );

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_set_resolution(c.k_ra8_adc_res_10bit));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_addopcrc_adprc_10bit),
        adcAdprcOf(ra8_adc_test_ch_max),
    );

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_set_resolution(c.k_ra8_adc_res_14bit));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_addopcrc_adprc_14bit),
        adcAdprcOf(ra8_adc_test_ch_valid),
    );

    try std.testing.expectEqual(
        ra8_adc_test_admd0_single_scan,
        c.ra8_adc_b_admdr().* & c.k_ra8_admdr_mask_admd0,
    );
}

test "adc set_resolution bad" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_adc_set_resolution(@as(c.Ra8AdcResolution, adc_resolution_invalid)),
    );
}

test "adc init configured: 16-bit ADPRC" {
    c.ra8_fake_mmap_reset();

    var cfg = makeCfg();
    cfg.resolution = c.k_ra8_adc_res_16bit;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_addopcrc_adprc_16bit),
        adcAdprcOf(ra8_adc_test_ch_zero),
    );
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_addopcrc_adprc_16bit),
        adcAdprcOf(ra8_adc_test_ch_max),
    );
}

test "adc init configured: bad resolution rejected" {
    c.ra8_fake_mmap_reset();

    var cfg = makeCfg();
    cfg.resolution = @as(c.Ra8AdcResolution, adc_resolution_invalid);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_adc_init_configured(&cfg));
}

test "adc status read + clear" {
    c.ra8_fake_mmap_reset();

    c.ra8_adc_b_adsr().* = c.k_ra8_adsr_mask_adact0;
    c.ra8_adc_b_adintcr().* = 1;

    var mask: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_get_status(&mask));
    try std.testing.expect((mask & c.k_ra8_adc_status_busy) != 0);
    try std.testing.expect((mask & c.k_ra8_adc_status_ie) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_clear_status());
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_get_status(&mask));
    try std.testing.expect((mask & c.k_ra8_adc_status_busy) == 0);
}

test "adc status null" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_adc_get_status(null));
}

test "adc attach + dispatch" {
    c.ra8_fake_mmap_reset();
    adc_cb_count = 0;
    adc_cb_last_result = 0;
    adc_cb_last_ctx = null;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_adc_attach_handler(stubAdcCb, @ptrFromInt(0xA5A5)),
    );

    const addr = c.ra8_adc_b_addr(ra8_adc_test_ch_valid);
    addr.?.* = ra8_adc_test_result_a;

    hal.direct.ra8_adc_dispatch_cnv_end(ra8_adc_test_ch_valid);
    try std.testing.expectEqual(@as(u32, 1), adc_cb_count);
    try std.testing.expectEqual(ra8_adc_test_result_a, adc_cb_last_result);
}

test "adc dispatch no handler" {
    c.ra8_fake_mmap_reset();
    adc_cb_count = 0;

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_attach_handler(null, null));
    hal.direct.ra8_adc_dispatch_cnv_end(ra8_adc_test_ch_valid);
    hal.direct.ra8_adc_dispatch_cnv_end(ra8_adc_test_ch_oor);
    try std.testing.expectEqual(@as(u32, 0), adc_cb_count);
}

test "adc power transition" {
    c.ra8_fake_mmap_reset();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_enter_stop());
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_exit_stop());
}

test "adc live-clock: calibration + scan-end handshake" {
    c.ra8_fake_mmap_reset();

    c.ra8_adc_b_adclksr().* = c.k_ra8_adclksr_mask_clksr;
    c.ra8_adc_b_adcalendsr().* = c.k_ra8_adcalendsr_adc0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init());
    try std.testing.expectEqual(@as(u32, c.k_ra8_adcalendsr_adc0), c.ra8_adc_b_adcalendscr().*);

    c.ra8_adc_b_adscanendsr().* = ra8_adc_test_default_group_mask;
    c.ra8_adc_b_addr(ra8_adc_test_ch_valid).?.* = ra8_adc_test_result_b;
    var raw: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_valid, &raw));
    try std.testing.expectEqual(ra8_adc_test_result_b, raw);
    try std.testing.expectEqual(ra8_adc_test_default_group_mask, c.ra8_adc_b_adscanendscr().*);

    c.ra8_adc_b_adscanendsr().* = 0;
    raw = adc_poison_out;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_valid, &raw),
    );
    try std.testing.expectEqual(@as(u16, 0), raw);
}

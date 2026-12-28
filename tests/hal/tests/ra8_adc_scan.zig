//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Scan-group / comparator / oversample tests for adc (ADC_B driver).

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part1_api");

const adc_second_channel: u8 = 5;
const adc_code_ch0: u16 = 0x0111;
const adc_code_ch1: u16 = 0x0222;
const adc_code_ch2: u16 = 0x0333;

const ra8_adc_test_ch_valid: u8 = 5;
const ra8_adc_test_ch_hcr_no_addr: u8 = 23;
const ra8_adc_test_ch_oor: u8 = 24;

const ra8_adc_test_admd0_single_scan: u32 = 0x00000000;
const ra8_adc_test_admd0_continuous: u32 = 0x00000001;
const ra8_adc_test_mdr1_sentinel: u32 = 0x5A5A5A5A;

const ra8_adc_test_cmpmdr_sel0: u8 = 0;
const ra8_adc_test_cmpmdr_sel1: u8 = 1;
const ra8_adc_test_cmpmdr_oor: u8 = 2;
const ra8_adc_test_cmptbr_oor: u8 = 8;
const ra8_adc_test_sgdcr_oor: u8 = 9;
const ra8_adc_test_opcrc_oor: u8 = 24;
const ra8_adc_test_adexdr_oor: u8 = 23;
const ra8_adc_test_cnvcs_below: u8 = 0x5F;

const ra8_adc_test_group_one: u8 = 1;
const ra8_adc_test_group_oor: u8 = 9;
const ra8_adc_test_group_huge: u8 = 200;
const ra8_adc_test_cmp_table: u8 = 3;
const ra8_adc_test_cmp_oor: u8 = 8;

const ra8_adc_test_window_low: u16 = 0x0100;
const ra8_adc_test_window_high: u16 = 0x0FFF;

fn makeScanCfg() c.Ra8AdcScanGroupCfg {
    var cfg: c.Ra8AdcScanGroupCfg = .{};
    cfg.num_channels = 3;
    cfg.channels[0] = 4;
    cfg.channels[1] = adc_second_channel;
    cfg.channels[2] = 6;
    cfg.trigger = c.k_ra8_adc_trig_src_software;
    cfg.priority = c.k_ra8_adc_priority_high;
    return cfg;
}

test "adc scan-group: configure happy" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init());
    const cfg = makeScanCfg();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_adc_configure_scan_group(ra8_adc_test_group_one, &cfg),
    );

    const expected: u32 = (@as(u32, 1) << @intCast(ra8_adc_test_group_one)) | 1;
    try std.testing.expect((c.ra8_adc_b_adsger().* & expected) == expected);

    for (0..cfg.num_channels) |i| {
        const chcr = c.ra8_adc_b_adchcr(cfg.channels[i]).?.*;
        const sg = (chcr & c.k_ra8_adchcr_mask_sgsel) >> @intCast(c.k_ra8_adchcr_bit_sgsel);
        const cs = (chcr & c.k_ra8_adchcr_mask_cnvcs) >> @intCast(c.k_ra8_adchcr_bit_cnvcs);
        try std.testing.expectEqual(
            @as(u32, ra8_adc_test_group_one) + @as(u32, c.k_ra8_adchcr_sgsel_base),
            sg,
        );
        try std.testing.expectEqual(@as(u32, cfg.channels[i]), cs);
    }
    try std.testing.expect(
        (c.ra8_adc_b_adtrgenr().* & (@as(u32, 1) << @intCast(ra8_adc_test_group_one))) == 0,
    );
}

test "adc scan-group: ELC trigger arms ADTRGENR" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init());
    var cfg = makeScanCfg();
    cfg.trigger = c.k_ra8_adc_trig_src_elc;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_adc_configure_scan_group(ra8_adc_test_group_one, &cfg),
    );
    try std.testing.expect(
        (c.ra8_adc_b_adtrgenr().* & (@as(u32, 1) << @intCast(ra8_adc_test_group_one))) != 0,
    );
}

test "adc scan-group: null cfg" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.direct.ra8_adc_configure_scan_group(0, null),
    );
}

test "adc scan-group: out-of-range group/channels" {
    c.ra8_fake_mmap_reset();
    const cfg = makeScanCfg();
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_configure_scan_group(ra8_adc_test_group_oor, &cfg),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_configure_scan_group(ra8_adc_test_group_huge, &cfg),
    );

    var bad_cfg = makeScanCfg();
    bad_cfg.num_channels = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_configure_scan_group(0, &bad_cfg),
    );

    bad_cfg = makeScanCfg();
    bad_cfg.channels[0] = @intCast(c.k_ra8_adc_b_max_channels);
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_configure_scan_group(0, &bad_cfg),
    );
}

test "adc scan-group: start/stop sets ADSTR" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_start_group(ra8_adc_test_group_one));
    try std.testing.expect(
        (c.ra8_adc_b_adstr(ra8_adc_test_group_one).?.* & c.k_ra8_adstr_mask_adst) != 0,
    );
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_stop_group(ra8_adc_test_group_one));
    try std.testing.expect(
        (c.ra8_adc_b_adstr(ra8_adc_test_group_one).?.* & c.k_ra8_adstr_mask_adst) == 0,
    );
    try std.testing.expect(
        (c.ra8_adc_b_adstopr().* & (c.k_ra8_adstopr_mask_adstop0 | c.k_ra8_adstopr_mask_adstop1)) != 0,
    );

    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_start_group(ra8_adc_test_group_oor),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_stop_group(ra8_adc_test_group_huge),
    );
}

test "adc scan-group: read multi-channel results" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init());
    const cfg = makeScanCfg();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_adc_configure_scan_group(ra8_adc_test_group_one, &cfg),
    );

    c.ra8_adc_b_addr(cfg.channels[0]).?.* = adc_code_ch0;
    c.ra8_adc_b_addr(cfg.channels[1]).?.* = adc_code_ch1;
    c.ra8_adc_b_addr(cfg.channels[2]).?.* = adc_code_ch2;

    var buf: [8]u16 = @splat(0);
    var count: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_adc_read_group_results(ra8_adc_test_group_one, &buf, &count),
    );
    try std.testing.expectEqual(cfg.num_channels, count);
    try std.testing.expectEqual(adc_code_ch0, buf[0]);
    try std.testing.expectEqual(adc_code_ch1, buf[1]);
    try std.testing.expectEqual(adc_code_ch2, buf[2]);
}

test "adc scan-group: read rejects null/oor/unconfigured" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init());
    var buf = [_]u16{0};
    var count: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.direct.ra8_adc_read_group_results(0, null, &count),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.direct.ra8_adc_read_group_results(0, &buf, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_read_group_results(ra8_adc_test_group_oor, &buf, &count),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_read_group_results(ra8_adc_test_group_one, &buf, &count),
    );
}

test "adc scan-group: continuous-scan toggles ADMDR" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init());
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_adc_set_continuous_scan(ra8_adc_test_group_one, true),
    );
    try std.testing.expectEqual(
        ra8_adc_test_admd0_continuous,
        c.ra8_adc_b_admdr().* & c.k_ra8_admdr_mask_admd0,
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_adc_set_continuous_scan(ra8_adc_test_group_one, false),
    );
    try std.testing.expectEqual(
        ra8_adc_test_admd0_single_scan,
        c.ra8_adc_b_admdr().* & c.k_ra8_admdr_mask_admd0,
    );

    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_set_continuous_scan(ra8_adc_test_group_oor, true),
    );
}

test "adc compare-window: programs ADCMPTBR/MDR/ENR" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init());
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_adc_set_compare_window(
            ra8_adc_test_cmp_table,
            ra8_adc_test_window_low,
            ra8_adc_test_window_high,
        ),
    );

    const tbl = c.ra8_adc_b_adcmptbr(ra8_adc_test_cmp_table).?.*;
    const low = (tbl & c.k_ra8_adcmptbr_mask_low) >> @intCast(c.k_ra8_adcmptbr_bit_low);
    const high = (tbl & c.k_ra8_adcmptbr_mask_high) >> @intCast(c.k_ra8_adcmptbr_bit_high);
    try std.testing.expectEqual(@as(u32, ra8_adc_test_window_low), low);
    try std.testing.expectEqual(@as(u32, ra8_adc_test_window_high), high);
    try std.testing.expect(
        (c.ra8_adc_b_adcmpenr().* & (@as(u32, 1) << @intCast(ra8_adc_test_cmp_table))) != 0,
    );

    const mdr0 = c.ra8_adc_b_adcmpmdr(0).?.*;
    const shift: u32 = @as(u32, ra8_adc_test_cmp_table) * @as(u32, c.k_ra8_adcmpmd_field_step);
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_adcmpmd_inside),
        (mdr0 >> @intCast(shift)) & 0x3,
    );

    const opcrb = c.ra8_adc_b_addopcrb(ra8_adc_test_cmp_table).?.*;
    try std.testing.expect((opcrb & c.k_ra8_addopcrb_mask_cmptblem) != 0);
}

test "adc compare-window: rejects high<low and oor table" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_adc_set_compare_window(0, ra8_adc_test_window_high, ra8_adc_test_window_low),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_set_compare_window(
            ra8_adc_test_cmp_oor,
            ra8_adc_test_window_low,
            ra8_adc_test_window_high,
        ),
    );
}

test "adc oversampling: AVEMD/ADC encoding" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init());

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_adc_set_oversampling(ra8_adc_test_ch_valid, c.k_ra8_adc_oversample_16x),
    );
    const opcrb = c.ra8_adc_b_addopcrb(ra8_adc_test_ch_valid).?.*;
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_avemd_average),
        (opcrb & c.k_ra8_addopcrb_mask_avemd) >> @intCast(c.k_ra8_addopcrb_bit_avemd),
    );
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_adc_avg_16x),
        (opcrb & c.k_ra8_addopcrb_mask_adc) >> @intCast(c.k_ra8_addopcrb_bit_adc),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_adc_set_oversampling(ra8_adc_test_ch_valid, c.k_ra8_adc_oversample_off),
    );
    const opcrb_after = c.ra8_adc_b_addopcrb(ra8_adc_test_ch_valid).?.*;
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_avemd_off),
        opcrb_after & c.k_ra8_addopcrb_mask_avemd,
    );
}

test "adc oversampling: rejects bad mode and oor channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_adc_set_oversampling(0, @as(c.Ra8AdcOversample, 0xFF)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_set_oversampling(ra8_adc_test_ch_oor, c.k_ra8_adc_oversample_4x),
    );
}

test "adc MC/DC: read_channel OR + validate_group_cfg OR" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init());
    var raw: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_valid, &raw));
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_hcr_no_addr, &raw),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_oor, &raw),
    );

    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_adc_init());
    const good = makeScanCfg();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_adc_configure_scan_group(ra8_adc_test_group_one, &good),
    );

    var zero = makeScanCfg();
    zero.num_channels = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_configure_scan_group(ra8_adc_test_group_one, &zero),
    );

    var big = makeScanCfg();
    big.num_channels = @intCast(c.k_ra8_adc_scan_group_max_channels + 1);
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.direct.ra8_adc_configure_scan_group(ra8_adc_test_group_one, &big),
    );
}

test "adc header accessors: out-of-range guard legs" {
    c.ra8_fake_mmap_reset();

    const mdr0 = c.ra8_adc_b_adcmpmdr(ra8_adc_test_cmpmdr_sel0);
    const mdr1 = c.ra8_adc_b_adcmpmdr(ra8_adc_test_cmpmdr_sel1);
    try std.testing.expect(mdr0 != null);
    try std.testing.expect(mdr1 != null);
    try std.testing.expectEqual(
        @as(usize, c.k_ra8_adc_b_off_adcmpmdr1) - @as(usize, c.k_ra8_adc_b_off_adcmpmdr0),
        @intFromPtr(mdr1) - @intFromPtr(mdr0),
    );
    mdr1.?.* = ra8_adc_test_mdr1_sentinel;
    try std.testing.expectEqual(ra8_adc_test_mdr1_sentinel, mdr1.?.*);
    try std.testing.expect(c.ra8_adc_b_adcmpmdr(ra8_adc_test_cmpmdr_oor) == null);

    try std.testing.expect(c.ra8_adc_b_adcmptbr(ra8_adc_test_cmptbr_oor) == null);
    try std.testing.expect(c.ra8_adc_b_adsgdcr(ra8_adc_test_sgdcr_oor) == null);
    try std.testing.expect(c.ra8_adc_b_addopcrc(ra8_adc_test_opcrc_oor) == null);
    try std.testing.expect(c.ra8_adc_b_adexdr(ra8_adc_test_adexdr_oor) == null);

    try std.testing.expectEqual(
        c.k_ra8_adc_b_adexdr_no_index,
        c.ra8_adc_b_adexdr_index_for_chan(ra8_adc_test_cnvcs_below),
    );
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Scan-group / comparator / oversample tests for adc (ADC_B driver).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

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

fn makeScanCfg() ht.Ra8AdcScanGroupCfg {
    var cfg: ht.Ra8AdcScanGroupCfg = .{};
    cfg.num_channels = 3;
    cfg.channels[0] = 4;
    cfg.channels[1] = adc_second_channel;
    cfg.channels[2] = 6;
    cfg.trigger = ht.ra8_adc_trig_src_software;
    cfg.priority = ht.ra8_adc_priority_high;
    return cfg;
}

test "adc scan-group: configure happy" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    const cfg = makeScanCfg();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_configure_scan_group(ra8_adc_test_group_one, &cfg),
    );

    const expected: u32 = (@as(u32, 1) << @intCast(ra8_adc_test_group_one)) | 1;
    try std.testing.expect((soc.adc_b.ra8_adc_b_adsger().* & expected) == expected);

    for (0..cfg.num_channels) |i| {
        const chcr = soc.adc_b.ra8_adc_b_adchcr(cfg.channels[i]).?.*;
        const sg = (chcr & soc.adc_b.ra8_adchcr_mask_sgsel) >> @intCast(soc.adc_b.ra8_adchcr_bit_sgsel);
        const cs = (chcr & soc.adc_b.ra8_adchcr_mask_cnvcs) >> @intCast(soc.adc_b.ra8_adchcr_bit_cnvcs);
        try std.testing.expectEqual(
            @as(u32, ra8_adc_test_group_one) + @as(u32, soc.adc_b.ra8_adchcr_sgsel_base),
            sg,
        );
        try std.testing.expectEqual(@as(u32, cfg.channels[i]), cs);
    }
    try std.testing.expect(
        (soc.adc_b.ra8_adc_b_adtrgenr().* & (@as(u32, 1) << @intCast(ra8_adc_test_group_one))) == 0,
    );
}

test "adc scan-group: ELC trigger arms ADTRGENR" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    var cfg = makeScanCfg();
    cfg.trigger = ht.ra8_adc_trig_src_elc;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_configure_scan_group(ra8_adc_test_group_one, &cfg),
    );
    try std.testing.expect(
        (soc.adc_b.ra8_adc_b_adtrgenr().* & (@as(u32, 1) << @intCast(ra8_adc_test_group_one))) != 0,
    );
}

test "adc scan-group: null cfg" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_adc_configure_scan_group(0, null),
    );
}

test "adc scan-group: out-of-range group/channels" {
    mocks.ra8_fake_mmap_reset();
    const cfg = makeScanCfg();
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_configure_scan_group(ra8_adc_test_group_oor, &cfg),
    );
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_configure_scan_group(ra8_adc_test_group_huge, &cfg),
    );

    var bad_cfg = makeScanCfg();
    bad_cfg.num_channels = 0;
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_configure_scan_group(0, &bad_cfg),
    );

    bad_cfg = makeScanCfg();
    bad_cfg.channels[0] = @intCast(soc.adc_b.ra8_adc_b_max_channels);
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_configure_scan_group(0, &bad_cfg),
    );
}

test "adc scan-group: start/stop sets ADSTR" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_start_group(ra8_adc_test_group_one));
    try std.testing.expect(
        (soc.adc_b.ra8_adc_b_adstr(ra8_adc_test_group_one).?.* & soc.adc_b.ra8_adstr_mask_adst) != 0,
    );
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_stop_group(ra8_adc_test_group_one));
    try std.testing.expect(
        (soc.adc_b.ra8_adc_b_adstr(ra8_adc_test_group_one).?.* & soc.adc_b.ra8_adstr_mask_adst) == 0,
    );
    try std.testing.expect(
        (soc.adc_b.ra8_adc_b_adstopr().* & (soc.adc_b.ra8_adstopr_mask_adstop0 | soc.adc_b.ra8_adstopr_mask_adstop1)) != 0,
    );

    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_start_group(ra8_adc_test_group_oor),
    );
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_stop_group(ra8_adc_test_group_huge),
    );
}

test "adc scan-group: read multi-channel results" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    const cfg = makeScanCfg();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_configure_scan_group(ra8_adc_test_group_one, &cfg),
    );

    soc.adc_b.ra8_adc_b_addr(cfg.channels[0]).?.* = adc_code_ch0;
    soc.adc_b.ra8_adc_b_addr(cfg.channels[1]).?.* = adc_code_ch1;
    soc.adc_b.ra8_adc_b_addr(cfg.channels[2]).?.* = adc_code_ch2;

    var buf: [8]u16 = @splat(0);
    var count: u8 = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_read_group_results(ra8_adc_test_group_one, &buf, &count),
    );
    try std.testing.expectEqual(cfg.num_channels, count);
    try std.testing.expectEqual(adc_code_ch0, buf[0]);
    try std.testing.expectEqual(adc_code_ch1, buf[1]);
    try std.testing.expectEqual(adc_code_ch2, buf[2]);
}

test "adc scan-group: read rejects null/oor/unconfigured" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    var buf = [_]u16{0};
    var count: u8 = 0;
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_adc_read_group_results(0, null, &count),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_adc_read_group_results(0, &buf, null),
    );
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_read_group_results(ra8_adc_test_group_oor, &buf, &count),
    );
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_read_group_results(ra8_adc_test_group_one, &buf, &count),
    );
}

test "adc scan-group: continuous-scan toggles ADMDR" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_set_continuous_scan(ra8_adc_test_group_one, true),
    );
    try std.testing.expectEqual(
        ra8_adc_test_admd0_continuous,
        soc.adc_b.ra8_adc_b_admdr().* & soc.adc_b.ra8_admdr_mask_admd0,
    );

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_set_continuous_scan(ra8_adc_test_group_one, false),
    );
    try std.testing.expectEqual(
        ra8_adc_test_admd0_single_scan,
        soc.adc_b.ra8_adc_b_admdr().* & soc.adc_b.ra8_admdr_mask_admd0,
    );

    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_set_continuous_scan(ra8_adc_test_group_oor, true),
    );
}

test "adc compare-window: programs ADCMPTBR/MDR/ENR" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_set_compare_window(
            ra8_adc_test_cmp_table,
            ra8_adc_test_window_low,
            ra8_adc_test_window_high,
        ),
    );

    const tbl = soc.adc_b.ra8_adc_b_adcmptbr(ra8_adc_test_cmp_table).?.*;
    const low = (tbl & soc.adc_b.ra8_adcmptbr_mask_low) >> @intCast(soc.adc_b.ra8_adcmptbr_bit_low);
    const high = (tbl & soc.adc_b.ra8_adcmptbr_mask_high) >> @intCast(soc.adc_b.ra8_adcmptbr_bit_high);
    try std.testing.expectEqual(@as(u32, ra8_adc_test_window_low), low);
    try std.testing.expectEqual(@as(u32, ra8_adc_test_window_high), high);
    try std.testing.expect(
        (soc.adc_b.ra8_adc_b_adcmpenr().* & (@as(u32, 1) << @intCast(ra8_adc_test_cmp_table))) != 0,
    );

    const mdr0 = soc.adc_b.ra8_adc_b_adcmpmdr(0).?.*;
    const shift: u32 = @as(u32, ra8_adc_test_cmp_table) * @as(u32, soc.adc_b.ra8_adcmpmd_field_step);
    try std.testing.expectEqual(
        @as(u32, soc.adc_b.ra8_adcmpmd_inside),
        (mdr0 >> @intCast(shift)) & 0x3,
    );

    const opcrb = soc.adc_b.ra8_adc_b_addopcrb(ra8_adc_test_cmp_table).?.*;
    try std.testing.expect((opcrb & soc.adc_b.ra8_addopcrb_mask_cmptblem) != 0);
}

test "adc compare-window: rejects high<low and oor table" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_adc_set_compare_window(0, ra8_adc_test_window_high, ra8_adc_test_window_low),
    );
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_set_compare_window(
            ra8_adc_test_cmp_oor,
            ra8_adc_test_window_low,
            ra8_adc_test_window_high,
        ),
    );
}

test "adc oversampling: AVEMD/ADC encoding" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_set_oversampling(ra8_adc_test_ch_valid, ht.ra8_adc_oversample_16x),
    );
    const opcrb = soc.adc_b.ra8_adc_b_addopcrb(ra8_adc_test_ch_valid).?.*;
    try std.testing.expectEqual(
        @as(u32, soc.adc_b.ra8_avemd_average),
        (opcrb & soc.adc_b.ra8_addopcrb_mask_avemd) >> @intCast(soc.adc_b.ra8_addopcrb_bit_avemd),
    );
    try std.testing.expectEqual(
        @as(u32, soc.adc_b.ra8_adc_avg_16x),
        (opcrb & soc.adc_b.ra8_addopcrb_mask_adc) >> @intCast(soc.adc_b.ra8_addopcrb_bit_adc),
    );

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_set_oversampling(ra8_adc_test_ch_valid, ht.ra8_adc_oversample_off),
    );
    const opcrb_after = soc.adc_b.ra8_adc_b_addopcrb(ra8_adc_test_ch_valid).?.*;
    try std.testing.expectEqual(
        @as(u32, soc.adc_b.ra8_avemd_off),
        opcrb_after & soc.adc_b.ra8_addopcrb_mask_avemd,
    );
}

test "adc oversampling: rejects bad mode and oor channel" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_adc_set_oversampling(0, @as(ht.Ra8AdcOversample, 0xFF)),
    );
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_set_oversampling(ra8_adc_test_ch_oor, ht.ra8_adc_oversample_4x),
    );
}

test "adc MC/DC: read_channel OR + validate_group_cfg OR" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    var raw: u16 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_valid, &raw));
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_hcr_no_addr, &raw),
    );
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_read_channel(ra8_adc_test_ch_oor, &raw),
    );

    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_adc_init());
    const good = makeScanCfg();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_adc_configure_scan_group(ra8_adc_test_group_one, &good),
    );

    var zero = makeScanCfg();
    zero.num_channels = 0;
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_configure_scan_group(ra8_adc_test_group_one, &zero),
    );

    var big = makeScanCfg();
    big.num_channels = @intCast(ht.ra8_adc_scan_group_max_channels + 1);
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_adc_configure_scan_group(ra8_adc_test_group_one, &big),
    );
}

test "adc header accessors: out-of-range guard legs" {
    mocks.ra8_fake_mmap_reset();

    const mdr0 = soc.adc_b.ra8_adc_b_adcmpmdr(ra8_adc_test_cmpmdr_sel0);
    const mdr1 = soc.adc_b.ra8_adc_b_adcmpmdr(ra8_adc_test_cmpmdr_sel1);
    try std.testing.expect(mdr0 != null);
    try std.testing.expect(mdr1 != null);
    try std.testing.expectEqual(
        @as(usize, soc.adc_b.ra8_adc_b_off_adcmpmdr1) - @as(usize, soc.adc_b.ra8_adc_b_off_adcmpmdr0),
        @intFromPtr(mdr1) - @intFromPtr(mdr0),
    );
    mdr1.?.* = ra8_adc_test_mdr1_sentinel;
    try std.testing.expectEqual(ra8_adc_test_mdr1_sentinel, mdr1.?.*);
    try std.testing.expect(soc.adc_b.ra8_adc_b_adcmpmdr(ra8_adc_test_cmpmdr_oor) == null);

    try std.testing.expect(soc.adc_b.ra8_adc_b_adcmptbr(ra8_adc_test_cmptbr_oor) == null);
    try std.testing.expect(soc.adc_b.ra8_adc_b_adsgdcr(ra8_adc_test_sgdcr_oor) == null);
    try std.testing.expect(soc.adc_b.ra8_adc_b_addopcrc(ra8_adc_test_opcrc_oor) == null);
    try std.testing.expect(soc.adc_b.ra8_adc_b_adexdr(ra8_adc_test_adexdr_oor) == null);

    try std.testing.expectEqual(
        soc.adc_b.ra8_adc_b_adexdr_no_index,
        soc.adc_b.ra8_adc_b_adexdr_index_for_chan(ra8_adc_test_cnvcs_below),
    );
}

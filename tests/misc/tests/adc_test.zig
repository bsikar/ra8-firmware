// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_adc.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");

const k_test_adc_ch_in_range: u8 = 0;
const k_test_adc_ch_max_idx: u8 = 23;
const k_test_adc_ch_oob: u8 = 24;
const k_test_adc_ch_huge: u8 = 200;
const k_test_adc_group_zero: u8 = 0;
const k_test_adc_chan_count_zero: u8 = 0;
const k_test_adc_chan_count_one: u8 = 1;
const k_test_adc_chan_count_max: u8 = 8;
const k_test_adc_chan_count_over: u8 = 9;

fn testSetup() !void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_adc_init());
}

test "adc read_channel MC/DC: (chcr==NULL || addr==NULL)" {
    try testSetup();
    var raw: u16 = 0;
    try std.testing.expect(c.ra8_adc_read_channel(k_test_adc_ch_in_range, &raw) != c.k_ra8_err_out_of_range);
    // k_test_adc_ch_max_idx == 23: ADCHCR[23] exists but ADDR[23] does not.
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_adc_read_channel(k_test_adc_ch_max_idx, &raw));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_adc_read_channel(k_test_adc_ch_oob, &raw));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_adc_read_channel(k_test_adc_ch_huge, &raw));
}

test "adc validate_group_cfg MC/DC: num==0 || num>max" {
    try testSetup();
    var cfg = std.mem.zeroes(c.ra8_adc_scan_group_cfg_t);
    cfg.channels[0] = k_test_adc_ch_in_range;
    cfg.trigger = c.k_ra8_adc_trig_src_software;
    cfg.priority = c.k_ra8_adc_priority_low;
    cfg.num_channels = k_test_adc_chan_count_one;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_adc_configure_scan_group(k_test_adc_group_zero, &cfg));
    for (0..k_test_adc_chan_count_max) |i| {
        cfg.channels[i] = k_test_adc_ch_in_range;
    }
    cfg.num_channels = k_test_adc_chan_count_max;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_adc_configure_scan_group(k_test_adc_group_zero, &cfg));
    cfg.num_channels = k_test_adc_chan_count_zero;
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_adc_configure_scan_group(k_test_adc_group_zero, &cfg),
    );
    cfg.num_channels = k_test_adc_chan_count_over;
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_adc_configure_scan_group(k_test_adc_group_zero, &cfg),
    );
}

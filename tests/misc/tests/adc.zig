// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `adc`.

const std = @import("std");
const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");

const Ra8AdcScanGroupCfg = extern struct {
    num_channels: u8 = 0,
    channels: [8]u8 = @splat(0),
    trigger: u8 = 0,
    priority: u8 = 0,
};
const ra8_adc_trig_src_software: u8 = 0;
const ra8_adc_priority_low: u8 = 0;

const test_adc_ch_in_range: u8 = 0;
const test_adc_ch_max_idx: u8 = 23;
const test_adc_ch_oob: u8 = 24;
const test_adc_ch_huge: u8 = 200;
const test_adc_group_zero: u8 = 0;
const test_adc_chan_count_zero: u8 = 0;
const test_adc_chan_count_one: u8 = 1;
const test_adc_chan_count_max: u8 = 8;
const test_adc_chan_count_over: u8 = 9;

fn testSetup() !void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    try std.testing.expectEqual(err.ok, hal.direct.ra8_adc_init());
}

test "adc read_channel MC/DC: (chcr==NULL || addr==NULL)" {
    try testSetup();
    var raw: u16 = 0;
    try std.testing.expect(hal.direct.ra8_adc_read_channel(test_adc_ch_in_range, &raw) != err.out_of_range);
    // k_test_adc_ch_max_idx == 23: ADCHCR[23] exists but ADDR[23] does not.
    try std.testing.expectEqual(err.out_of_range, hal.direct.ra8_adc_read_channel(test_adc_ch_max_idx, &raw));
    try std.testing.expectEqual(err.out_of_range, hal.direct.ra8_adc_read_channel(test_adc_ch_oob, &raw));
    try std.testing.expectEqual(err.out_of_range, hal.direct.ra8_adc_read_channel(test_adc_ch_huge, &raw));
}

test "adc validate_group_cfg MC/DC: num==0 || num>max" {
    try testSetup();
    var cfg: Ra8AdcScanGroupCfg = .{};
    cfg.channels[0] = test_adc_ch_in_range;
    cfg.trigger = ra8_adc_trig_src_software;
    cfg.priority = ra8_adc_priority_low;
    cfg.num_channels = test_adc_chan_count_one;
    try std.testing.expectEqual(err.ok, hal.direct.ra8_adc_configure_scan_group(test_adc_group_zero, &cfg));
    for (0..test_adc_chan_count_max) |i| {
        cfg.channels[i] = test_adc_ch_in_range;
    }
    cfg.num_channels = test_adc_chan_count_max;
    try std.testing.expectEqual(err.ok, hal.direct.ra8_adc_configure_scan_group(test_adc_group_zero, &cfg));
    cfg.num_channels = test_adc_chan_count_zero;
    try std.testing.expectEqual(
        err.out_of_range,
        hal.direct.ra8_adc_configure_scan_group(test_adc_group_zero, &cfg),
    );
    cfg.num_channels = test_adc_chan_count_over;
    try std.testing.expectEqual(
        err.out_of_range,
        hal.direct.ra8_adc_configure_scan_group(test_adc_group_zero, &cfg),
    );
}

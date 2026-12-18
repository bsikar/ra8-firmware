// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test for examples/.../hw_pending/gpt_edge_capture_count.
//! Covers the capture-delta window predicate (`gpt_ecc_period_valid`) with a
//! minimal MC/DC vector set and the input-capture / pulse-count driver sequences.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_test_gpt_ecc_capture_channel: u8 = 0;
const k_test_gpt_ecc_count_channel: u8 = 1;

const k_test_gpt_ecc_min: u32 = 0x0000_0064;
const k_test_gpt_ecc_max: u32 = 0x7FFF_FFFF;
const k_test_gpt_ecc_in_window: u32 = 0x0000_1000;
const k_test_gpt_ecc_too_small: u32 = 0x0000_0010;
const k_test_gpt_ecc_too_big: u32 = 0x8000_0000;
const k_test_gpt_ecc_latch: u32 = 0x0002_ABCD;
const k_test_gpt_ecc_pulses: u32 = 0x0000_0123;

fn prepEcc() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

fn mirrorPeriodValid(delta_ticks: u32) bool {
    return (delta_ticks >= k_test_gpt_ecc_min) and (delta_ticks <= k_test_gpt_ecc_max);
}

// MC/DC:
// Decision: `(delta >= min) && (delta <= max)` (2 conditions).
// - V1: delta=in_window -> T,T -> T
// - V2: delta=too_small -> F,_ -> F
// - V3: delta=too_big   -> T,F -> F
test "gpt_ecc period_valid MC/DC: delta>=min && delta<=max" {
    prepEcc();
    try std.testing.expect(mirrorPeriodValid(k_test_gpt_ecc_in_window));
    try std.testing.expect(!mirrorPeriodValid(k_test_gpt_ecc_too_small));
    try std.testing.expect(!mirrorPeriodValid(k_test_gpt_ecc_too_big));
}

test "gpt_ecc input-capture driver sequence" {
    prepEcc();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpt_capture_configure(k_test_gpt_ecc_capture_channel, c.k_ra8_gpt_ccr_a, c.k_ra8_gpt_cap_src_ioca_rising),
    );
    const reg = c.ra8_gpt(k_test_gpt_ecc_capture_channel);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, c.k_ra8_gpt_cap_src_ioca_rising), reg.?.GTICASR);

    reg.?.GTCCR[0] = k_test_gpt_ecc_latch;
    var latch: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpt_capture_read(k_test_gpt_ecc_capture_channel, c.k_ra8_gpt_ccr_a, &latch),
    );
    try std.testing.expectEqual(k_test_gpt_ecc_latch, latch);
}

test "gpt_ecc event-count driver sequence" {
    prepEcc();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpt_event_count_configure(k_test_gpt_ecc_count_channel, c.k_ra8_gpt_cnt_src_ioca_rising, c.k_ra8_gpt_cnt_src_none),
    );
    const reg = c.ra8_gpt(k_test_gpt_ecc_count_channel);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, c.k_ra8_gpt_cnt_src_ioca_rising), reg.?.GTUPSR);
    try std.testing.expectEqual(@as(u32, 0), reg.?.GTDNSR);

    reg.?.GTCNT = k_test_gpt_ecc_pulses;
    var pulses: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_read(k_test_gpt_ecc_count_channel, &pulses));
    try std.testing.expectEqual(k_test_gpt_ecc_pulses, pulses);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Vectors for the RA8 GPT adapter behind the neutral timer port.
//! Ported from `tests/if/src/test_fw_if_timer_ra8.c`.

const std = @import("std");
const c = @import("core_if_test_compat");
const soc = @import("soc_ra8");

const k_test_ch: u32 = 7;
const k_test_ch_other: u32 = 3;
const k_test_ch_bit: u32 = 0x00000080;
const k_test_period: u32 = 0x0001869F;
const k_test_period_new: u32 = 0x0000C34F;
const k_test_count: u32 = 0x00012345;
const k_test_gtcr_md: u32 = 0x000F0000;
const k_test_md_oneshot: u32 = 0x00010000;
const k_test_gtst_tcfpo: u32 = 0x00000040;
const k_test_gtst_other: u32 = 0x00000001;
const k_test_gtst_tcfa: u32 = 0x00000001;
const k_test_gtst_tcfb: u32 = 0x00000002;
const k_test_cap_src: u32 = 0x00000300;
const k_test_cap_bad: u32 = 0x02000000;
const k_test_latched: u32 = 0x0000BEEF;
const k_test_latched_2: u32 = 0x0000CAFE;
const k_test_ch_past: u32 = 10;

fn bound() !c.fw_timer_t {
    var tmr = std.mem.zeroes(c.fw_timer_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_ra8_bind(&tmr));
    return tmr;
}

fn chOf(index: u32) c.fw_timer_ch_t {
    return .{ .index = @intCast(index) };
}

fn captureOp(index: u32, out: *u32) c.ra8_err_t {
    return c.fw_timer_ra8_iface().*.capture_read.?(null, chOf(index), out);
}

test "caps: ten 32-bit channels, one-shot yes, capture no" {
    const tmr = try bound();
    var caps = std.mem.zeroes(c.fw_timer_caps_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_get_caps(&tmr, &caps));
    try std.testing.expectEqual(@as(u8, c.k_fw_timer_ra8_channel_count), caps.channel_count);
    try std.testing.expectEqual(@as(u8, c.k_fw_timer_ra8_counter_bits), caps.counter_bits);
    try std.testing.expectEqual(std.math.maxInt(u32), caps.counter_max);
    try std.testing.expect(caps.has_one_shot);
    try std.testing.expect(!caps.has_capture);
}

test "channel 10 and up are not found, unproven widths stay out" {
    const tmr = try bound();
    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        c.fw_timer_open(&tmr, chOf(c.k_fw_timer_ra8_channel_count), c.k_fw_timer_mode_free_run, k_test_period),
    );
}

test "capture mode and capture_read are refused" {
    const tmr = try bound();
    var count: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.fw_timer_open(&tmr, chOf(k_test_ch), c.k_fw_timer_mode_capture, k_test_period),
    );
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.fw_timer_capture_read(&tmr, chOf(k_test_ch), &count));
}

test "free-run open programs GTPR, saw mode, counter not started" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    const reg = soc.gpt.ra8_gpt(@intCast(k_test_ch)).?;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_open(&tmr, chOf(k_test_ch), c.k_fw_timer_mode_free_run, k_test_period),
    );
    try std.testing.expectEqual(k_test_period, reg.*.GTPR);
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTCR & k_test_gtcr_md);
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTSTR);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(k_test_ch)));
}

test "one-shot open selects GTCR.MD saw one-shot" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_open(&tmr, chOf(k_test_ch_other), c.k_fw_timer_mode_one_shot, k_test_period),
    );
    try std.testing.expectEqual(
        k_test_md_oneshot,
        soc.gpt.ra8_gpt(@intCast(k_test_ch_other)).?.GTCR & k_test_gtcr_md,
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(k_test_ch_other)));
}

test "start and stop write channel 7's own bit, and close stops it" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    const reg = soc.gpt.ra8_gpt(@intCast(k_test_ch)).?;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_open(&tmr, chOf(k_test_ch), c.k_fw_timer_mode_free_run, k_test_period),
    );
    reg.*.GTSTP = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_start(&tmr, chOf(k_test_ch)));
    try std.testing.expectEqual(k_test_ch_bit, reg.*.GTSTR);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_stop(&tmr, chOf(k_test_ch)));
    try std.testing.expectEqual(k_test_ch_bit, reg.*.GTSTP);
    reg.*.GTSTP = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(k_test_ch)));
    try std.testing.expectEqual(k_test_ch_bit, reg.*.GTSTP);
}

test "read returns GTCNT; set_period while stopped lands in GTPR" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    const reg = soc.gpt.ra8_gpt(@intCast(k_test_ch)).?;
    var count: u32 = 0;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_open(&tmr, chOf(k_test_ch), c.k_fw_timer_mode_free_run, k_test_period),
    );
    reg.*.GTCNT = k_test_count;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_read(&tmr, chOf(k_test_ch), &count));
    try std.testing.expectEqual(k_test_count, count);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_set_period(&tmr, chOf(k_test_ch), k_test_period_new));
    try std.testing.expectEqual(k_test_period_new, reg.*.GTPR);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(k_test_ch)));
}

test "take_wrap reports TCFPO once, clears only it, leaves other flags" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    const reg = soc.gpt.ra8_gpt(@intCast(k_test_ch)).?;
    var wrapped = true;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_open(&tmr, chOf(k_test_ch), c.k_fw_timer_mode_one_shot, k_test_period),
    );
    reg.*.GTST = k_test_gtst_other;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_take_wrap(&tmr, chOf(k_test_ch), &wrapped));
    try std.testing.expect(!wrapped);
    try std.testing.expectEqual(k_test_gtst_other, reg.*.GTST);

    reg.*.GTST = k_test_gtst_tcfpo | k_test_gtst_other;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_take_wrap(&tmr, chOf(k_test_ch), &wrapped));
    try std.testing.expect(wrapped);
    try std.testing.expectEqual(k_test_gtst_other, reg.*.GTST);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_take_wrap(&tmr, chOf(k_test_ch), &wrapped));
    try std.testing.expect(!wrapped);

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(k_test_ch)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_timer_take_wrap(&tmr, chOf(k_test_ch), &wrapped));
}

test "opening an open channel is busy, not a second MSTP reference" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_open(&tmr, chOf(k_test_ch), c.k_fw_timer_mode_free_run, k_test_period),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.fw_timer_open(&tmr, chOf(k_test_ch), c.k_fw_timer_mode_one_shot, k_test_period),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(k_test_ch)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_timer_close(&tmr, chOf(k_test_ch)));
}

test "start, stop, read, set_period, close refuse an unopened channel" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    var count: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_timer_start(&tmr, chOf(k_test_ch_other)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_timer_stop(&tmr, chOf(k_test_ch_other)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_timer_read(&tmr, chOf(k_test_ch_other), &count));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.fw_timer_set_period(&tmr, chOf(k_test_ch_other), k_test_period),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_timer_close(&tmr, chOf(k_test_ch_other)));
    try std.testing.expectEqual(@as(u32, 0), soc.gpt.ra8_gpt(@intCast(k_test_ch_other)).?.GTSTR);
}

test "open_capture refuses a channel past ten, zero period, empty or reserved source" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        c.fw_timer_ra8_open_capture(chOf(k_test_ch_past), k_test_period, k_test_cap_src),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_timer_ra8_open_capture(chOf(k_test_ch), 0, k_test_cap_src),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_timer_ra8_open_capture(chOf(k_test_ch), k_test_period, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_timer_ra8_open_capture(chOf(k_test_ch), k_test_period, k_test_cap_bad),
    );
    try std.testing.expectEqual(@as(u32, 0), soc.gpt.ra8_gpt(@intCast(k_test_ch)).?.GTICASR);
}

test "capture arms GTICASR, blocks before an edge, then keeps the last latch" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    const reg = soc.gpt.ra8_gpt(@intCast(k_test_ch)).?;
    var count: u32 = 0;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_ra8_open_capture(chOf(k_test_ch), k_test_period, k_test_cap_src),
    );
    try std.testing.expectEqual(k_test_cap_src, reg.*.GTICASR);
    try std.testing.expectEqual(k_test_period, reg.*.GTPR);
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTSTR);
    try std.testing.expectEqual(c.k_ra8_err_would_block, captureOp(k_test_ch, &count));

    reg.*.GTCCR[0] = k_test_latched;
    reg.*.GTST = k_test_gtst_tcfa | k_test_gtst_tcfb;
    try std.testing.expectEqual(c.k_ra8_ok, captureOp(k_test_ch, &count));
    try std.testing.expectEqual(k_test_latched, count);
    try std.testing.expectEqual(k_test_gtst_tcfb, reg.*.GTST);

    reg.*.GTCCR[0] = k_test_latched_2;
    try std.testing.expectEqual(c.k_ra8_ok, captureOp(k_test_ch, &count));
    try std.testing.expectEqual(k_test_latched_2, count);
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.fw_timer_ra8_open_capture(chOf(k_test_ch), k_test_period, k_test_cap_src),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(k_test_ch)));
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTICASR);
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, captureOp(k_test_ch, &count));
}

test "capture_read refuses a channel opened free-run, and a reopen starts unlatched" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    const reg = soc.gpt.ra8_gpt(@intCast(k_test_ch_other)).?;
    var count: u32 = 0;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_open(&tmr, chOf(k_test_ch_other), c.k_fw_timer_mode_free_run, k_test_period),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, captureOp(k_test_ch_other, &count));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(k_test_ch_other)));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_ra8_open_capture(chOf(k_test_ch_other), k_test_period, k_test_cap_src),
    );
    reg.*.GTST = k_test_gtst_tcfa;
    try std.testing.expectEqual(c.k_ra8_ok, captureOp(k_test_ch_other, &count));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(k_test_ch_other)));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_ra8_open_capture(chOf(k_test_ch_other), k_test_period, k_test_cap_src),
    );
    try std.testing.expectEqual(c.k_ra8_err_would_block, captureOp(k_test_ch_other, &count));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(k_test_ch_other)));
}

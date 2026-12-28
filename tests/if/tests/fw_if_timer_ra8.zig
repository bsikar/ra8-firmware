//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Vectors for the RA8 GPT adapter behind the neutral timer port.

const std = @import("std");
const c = @import("core_if_api");
const soc = @import("ra8_regs");

const test_ch: u32 = 7;
const test_ch_other: u32 = 3;
const test_ch_bit: u32 = 0x00000080;
const test_period: u32 = 0x0001869F;
const test_period_new: u32 = 0x0000C34F;
const test_count: u32 = 0x00012345;
const test_gtcr_md: u32 = 0x000F0000;
const test_md_oneshot: u32 = 0x00010000;
const test_gtst_tcfpo: u32 = 0x00000040;
const test_gtst_other: u32 = 0x00000001;
const test_gtst_tcfa: u32 = 0x00000001;
const test_gtst_tcfb: u32 = 0x00000002;
const test_cap_src: u32 = 0x00000300;
const test_cap_bad: u32 = 0x02000000;
const test_latched: u32 = 0x0000BEEF;
const test_latched_2: u32 = 0x0000CAFE;
const test_ch_past: u32 = 10;

fn bound() !c.FwTimer {
    var tmr: c.FwTimer = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_ra8_bind(&tmr));
    return tmr;
}

fn chOf(index: u32) c.FwTimerCh {
    return .{ .index = @intCast(index) };
}

fn captureOp(index: u32, out: *u32) c.Ra8Err {
    return c.fw_timer_ra8_iface().*.capture_read.?(null, chOf(index), out);
}

test "caps: ten 32-bit channels, one-shot yes, capture no" {
    const tmr = try bound();
    var caps: c.FwTimerCaps = .{};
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
        c.fw_timer_open(&tmr, chOf(c.k_fw_timer_ra8_channel_count), c.k_fw_timer_mode_free_run, test_period),
    );
}

test "capture mode and capture_read are refused" {
    const tmr = try bound();
    var count: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.fw_timer_open(&tmr, chOf(test_ch), c.k_fw_timer_mode_capture, test_period),
    );
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.fw_timer_capture_read(&tmr, chOf(test_ch), &count));
}

test "free-run open programs GTPR, saw mode, counter not started" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    const reg = soc.gpt.ra8_gpt(@intCast(test_ch)).?;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_open(&tmr, chOf(test_ch), c.k_fw_timer_mode_free_run, test_period),
    );
    try std.testing.expectEqual(test_period, reg.*.GTPR);
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTCR & test_gtcr_md);
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTSTR);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(test_ch)));
}

test "one-shot open selects GTCR.MD saw one-shot" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_open(&tmr, chOf(test_ch_other), c.k_fw_timer_mode_one_shot, test_period),
    );
    try std.testing.expectEqual(
        test_md_oneshot,
        soc.gpt.ra8_gpt(@intCast(test_ch_other)).?.GTCR & test_gtcr_md,
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(test_ch_other)));
}

test "start and stop write channel 7's own bit, and close stops it" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    const reg = soc.gpt.ra8_gpt(@intCast(test_ch)).?;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_open(&tmr, chOf(test_ch), c.k_fw_timer_mode_free_run, test_period),
    );
    reg.*.GTSTP = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_start(&tmr, chOf(test_ch)));
    try std.testing.expectEqual(test_ch_bit, reg.*.GTSTR);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_stop(&tmr, chOf(test_ch)));
    try std.testing.expectEqual(test_ch_bit, reg.*.GTSTP);
    reg.*.GTSTP = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(test_ch)));
    try std.testing.expectEqual(test_ch_bit, reg.*.GTSTP);
}

test "read returns GTCNT; set_period while stopped lands in GTPR" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    const reg = soc.gpt.ra8_gpt(@intCast(test_ch)).?;
    var count: u32 = 0;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_open(&tmr, chOf(test_ch), c.k_fw_timer_mode_free_run, test_period),
    );
    reg.*.GTCNT = test_count;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_read(&tmr, chOf(test_ch), &count));
    try std.testing.expectEqual(test_count, count);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_set_period(&tmr, chOf(test_ch), test_period_new));
    try std.testing.expectEqual(test_period_new, reg.*.GTPR);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(test_ch)));
}

test "take_wrap reports TCFPO once, clears only it, leaves other flags" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    const reg = soc.gpt.ra8_gpt(@intCast(test_ch)).?;
    var wrapped = true;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_open(&tmr, chOf(test_ch), c.k_fw_timer_mode_one_shot, test_period),
    );
    reg.*.GTST = test_gtst_other;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_take_wrap(&tmr, chOf(test_ch), &wrapped));
    try std.testing.expect(!wrapped);
    try std.testing.expectEqual(test_gtst_other, reg.*.GTST);

    reg.*.GTST = test_gtst_tcfpo | test_gtst_other;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_take_wrap(&tmr, chOf(test_ch), &wrapped));
    try std.testing.expect(wrapped);
    try std.testing.expectEqual(test_gtst_other, reg.*.GTST);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_take_wrap(&tmr, chOf(test_ch), &wrapped));
    try std.testing.expect(!wrapped);

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(test_ch)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_timer_take_wrap(&tmr, chOf(test_ch), &wrapped));
}

test "opening an open channel is busy, not a second MSTP reference" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_open(&tmr, chOf(test_ch), c.k_fw_timer_mode_free_run, test_period),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.fw_timer_open(&tmr, chOf(test_ch), c.k_fw_timer_mode_one_shot, test_period),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(test_ch)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_timer_close(&tmr, chOf(test_ch)));
}

test "start, stop, read, set_period, close refuse an unopened channel" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    var count: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_timer_start(&tmr, chOf(test_ch_other)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_timer_stop(&tmr, chOf(test_ch_other)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_timer_read(&tmr, chOf(test_ch_other), &count));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.fw_timer_set_period(&tmr, chOf(test_ch_other), test_period),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_timer_close(&tmr, chOf(test_ch_other)));
    try std.testing.expectEqual(@as(u32, 0), soc.gpt.ra8_gpt(@intCast(test_ch_other)).?.GTSTR);
}

test "open_capture refuses a channel past ten, zero period, empty or reserved source" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        c.fw_timer_ra8_open_capture(chOf(test_ch_past), test_period, test_cap_src),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_timer_ra8_open_capture(chOf(test_ch), 0, test_cap_src),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_timer_ra8_open_capture(chOf(test_ch), test_period, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_timer_ra8_open_capture(chOf(test_ch), test_period, test_cap_bad),
    );
    try std.testing.expectEqual(@as(u32, 0), soc.gpt.ra8_gpt(@intCast(test_ch)).?.GTICASR);
}

test "capture arms GTICASR, blocks before an edge, then keeps the last latch" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    const reg = soc.gpt.ra8_gpt(@intCast(test_ch)).?;
    var count: u32 = 0;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_ra8_open_capture(chOf(test_ch), test_period, test_cap_src),
    );
    try std.testing.expectEqual(test_cap_src, reg.*.GTICASR);
    try std.testing.expectEqual(test_period, reg.*.GTPR);
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTSTR);
    try std.testing.expectEqual(c.k_ra8_err_would_block, captureOp(test_ch, &count));

    reg.*.GTCCR[0] = test_latched;
    reg.*.GTST = test_gtst_tcfa | test_gtst_tcfb;
    try std.testing.expectEqual(c.k_ra8_ok, captureOp(test_ch, &count));
    try std.testing.expectEqual(test_latched, count);
    try std.testing.expectEqual(test_gtst_tcfb, reg.*.GTST);

    reg.*.GTCCR[0] = test_latched_2;
    try std.testing.expectEqual(c.k_ra8_ok, captureOp(test_ch, &count));
    try std.testing.expectEqual(test_latched_2, count);
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.fw_timer_ra8_open_capture(chOf(test_ch), test_period, test_cap_src),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(test_ch)));
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTICASR);
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, captureOp(test_ch, &count));
}

test "capture_read refuses a channel opened free-run, and a reopen starts unlatched" {
    c.ra8_fake_mmap_reset();
    const tmr = try bound();
    const reg = soc.gpt.ra8_gpt(@intCast(test_ch_other)).?;
    var count: u32 = 0;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_open(&tmr, chOf(test_ch_other), c.k_fw_timer_mode_free_run, test_period),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, captureOp(test_ch_other, &count));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(test_ch_other)));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_ra8_open_capture(chOf(test_ch_other), test_period, test_cap_src),
    );
    reg.*.GTST = test_gtst_tcfa;
    try std.testing.expectEqual(c.k_ra8_ok, captureOp(test_ch_other, &count));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(test_ch_other)));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_ra8_open_capture(chOf(test_ch_other), test_period, test_cap_src),
    );
    try std.testing.expectEqual(c.k_ra8_err_would_block, captureOp(test_ch_other, &count));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, chOf(test_ch_other)));
}

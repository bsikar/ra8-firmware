//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the GPT input-capture and external-event-count API.

const std = @import("std");
const c = @import("hal_part1_compat");

const k_ch_valid: u8 = 0;
const k_ch_last: u8 = 13;
const k_ch_bad: u8 = 14;
const k_ch_huge: u8 = 200;

const k_latched_a: u32 = 0x0001ABCD;
const k_latched_b: u32 = 0x00027654;
const k_reserved: u32 = 0x80000000;
const k_gtwp_lock: u32 = 0x0000A501;
const k_bad_select: c.ra8_gpt_ccr_sel_t = 9;

fn prepCapture() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

test "gpt capture_configure A -> GTICASR" {
    prepCapture();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpt_capture_configure(k_ch_valid, c.k_ra8_gpt_ccr_a, c.k_ra8_gpt_cap_src_ioca_rising),
    );
    const reg = c.ra8_gpt(k_ch_valid);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, c.k_ra8_gpt_cap_src_ioca_rising), reg.?.*.GTICASR);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.GTICBSR);
    try std.testing.expectEqual(k_gtwp_lock, reg.?.*.GTWP);
}

test "gpt capture_configure B -> GTICBSR" {
    prepCapture();

    const mask: u32 = @as(u32, c.k_ra8_gpt_cap_src_iocb_falling) | @as(u32, c.k_ra8_gpt_cap_src_elc_a);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpt_capture_configure(k_ch_last, c.k_ra8_gpt_ccr_b, mask),
    );
    const reg = c.ra8_gpt(k_ch_last);
    try std.testing.expectEqual(mask, reg.?.*.GTICBSR);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.GTICASR);
}

test "gpt capture_configure none clears GTICASR" {
    prepCapture();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpt_capture_configure(k_ch_valid, c.k_ra8_gpt_ccr_a, c.k_ra8_gpt_cap_src_ioca_rising),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpt_capture_configure(k_ch_valid, c.k_ra8_gpt_ccr_a, c.k_ra8_gpt_cap_src_none),
    );
    const reg = c.ra8_gpt(k_ch_valid);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.GTICASR);
}

test "gpt capture_configure bad channel" {
    prepCapture();

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_gpt_capture_configure(k_ch_bad, c.k_ra8_gpt_ccr_a, c.k_ra8_gpt_cap_src_ioca_rising),
    );
}

test "gpt capture_read A/B returns latched GTCNT" {
    prepCapture();

    const reg = c.ra8_gpt(k_ch_valid);
    reg.?.*.GTCCR[0] = k_latched_a;
    reg.?.*.GTCCR[1] = k_latched_b;

    var value_a: u32 = 0;
    var value_b: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_capture_read(k_ch_valid, c.k_ra8_gpt_ccr_a, &value_a));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_capture_read(k_ch_valid, c.k_ra8_gpt_ccr_b, &value_b));
    try std.testing.expectEqual(k_latched_a, value_a);
    try std.testing.expectEqual(k_latched_b, value_b);
}

test "gpt capture_read arg guards" {
    prepCapture();

    var value: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_gpt_capture_read(k_ch_valid, c.k_ra8_gpt_ccr_a, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_gpt_capture_read(k_ch_huge, c.k_ra8_gpt_ccr_a, &value),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_gpt_capture_read(k_ch_valid, k_bad_select, &value),
    );
}

test "gpt event_count_configure -> GTUPSR/GTDNSR" {
    prepCapture();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpt_event_count_configure(
            k_ch_valid,
            c.k_ra8_gpt_cnt_src_ioca_rising,
            c.k_ra8_gpt_cnt_src_ioca_falling,
        ),
    );
    const reg = c.ra8_gpt(k_ch_valid);
    try std.testing.expectEqual(@as(u32, c.k_ra8_gpt_cnt_src_ioca_rising), reg.?.*.GTUPSR);
    try std.testing.expectEqual(@as(u32, c.k_ra8_gpt_cnt_src_ioca_falling), reg.?.*.GTDNSR);
    try std.testing.expectEqual(k_gtwp_lock, reg.?.*.GTWP);
}

test "gpt event_count_configure none clears GTUPSR/GTDNSR" {
    prepCapture();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpt_event_count_configure(
            k_ch_valid,
            c.k_ra8_gpt_cnt_src_gtetrga_rising,
            c.k_ra8_gpt_cnt_src_gtetrgb_falling,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpt_event_count_configure(
            k_ch_valid,
            c.k_ra8_gpt_cnt_src_none,
            c.k_ra8_gpt_cnt_src_none,
        ),
    );
    const reg = c.ra8_gpt(k_ch_valid);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.GTUPSR);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.GTDNSR);
}

test "gpt event_count_configure bad channel" {
    prepCapture();

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_gpt_event_count_configure(
            k_ch_bad,
            c.k_ra8_gpt_cnt_src_gtetrga_rising,
            c.k_ra8_gpt_cnt_src_none,
        ),
    );
}

test "gpt capture_configure MC/DC: which>B || mask&~valid" {
    prepCapture();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpt_capture_configure(k_ch_valid, c.k_ra8_gpt_ccr_a, c.k_ra8_gpt_cap_src_ioca_rising),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_gpt_capture_configure(k_ch_valid, k_bad_select, c.k_ra8_gpt_cap_src_ioca_rising),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_gpt_capture_configure(k_ch_valid, c.k_ra8_gpt_ccr_a, k_reserved),
    );
}

test "gpt event_count_configure MC/DC: up&~valid || down&~valid" {
    prepCapture();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpt_event_count_configure(
            k_ch_valid,
            c.k_ra8_gpt_cnt_src_ioca_rising,
            c.k_ra8_gpt_cnt_src_ioca_falling,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_gpt_event_count_configure(
            k_ch_valid,
            k_reserved,
            c.k_ra8_gpt_cnt_src_ioca_falling,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_gpt_event_count_configure(
            k_ch_valid,
            c.k_ra8_gpt_cnt_src_ioca_rising,
            k_reserved,
        ),
    );
}

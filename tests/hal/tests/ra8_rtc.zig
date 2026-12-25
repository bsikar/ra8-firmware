//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the BCD RTC driver (libs/hal/ra8_hal/src/rtc_*_abi.zig).

const std = @import("std");
const c = @import("hal_part2_api");
const hal_rtc = @import("ra8_hal_ext").rtc(c);

const k_t_hour_over: u8 = 24;
const k_t_min_sec_over: u8 = 60;
const k_t_year_valid: u16 = 2026;
const k_test_rcr2_hr24_start: u8 = 0x41;
const k_test_rtc_year: u16 = 2026;

var s_rtc_cb_count: u32 = 0;
var s_rtc_cb_last_mask: u8 = 0;

fn stubRtcCb(ctx: ?*anyopaque, mask: u8) callconv(.c) void {
    _ = ctx;
    s_rtc_cb_count += 1;
    s_rtc_cb_last_mask = mask;
}

test "ra8_rtc_init writes RCR2 HR24+START" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_init());

    const rtc = c.ra8_rtc();
    try std.testing.expectEqual(k_test_rcr2_hr24_start, rtc.*.RCR2);
    try std.testing.expectEqual(@as(u8, 0), rtc.*.RCR1);
}

test "ra8_rtc_init wait seam delayed and exhausted" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    const rtc = c.ra8_rtc();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&rtc.*.RCR2, 2));
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_init());

    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&rtc.*.RCR2));
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_init());
    c.ra8_fake_mmio_reset();
}

test "ra8_rtc_clock_init oscillator timeouts" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(c.ra8_sys_lococr()));
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, hal_rtc.ra8_rtc_clock_init(hal_rtc.k_ra8_rtc_clk_loco));

    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(c.ra8_sys_sosccr()));
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, hal_rtc.ra8_rtc_clock_init(hal_rtc.k_ra8_rtc_clk_subclock));
    c.ra8_fake_mmio_reset();
}

test "ra8_rtc_set rejects NULL" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_rtc.ra8_rtc_set(null));
}

test "ra8_rtc_get rejects NULL" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_rtc.ra8_rtc_get(null));
}

test "ra8_rtc_set rejects year < 2000" {
    c.ra8_fake_mmap_reset();
    const dt: hal_rtc.ra8_rtc_datetime_t = .{
        .year = 1999,
        .month = 1,
        .day = 1,
        .weekday = 0,
        .hour = 0,
        .minute = 0,
        .second = 0,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_rtc.ra8_rtc_set(&dt));
}

test "ra8_rtc_set then ra8_rtc_get round-trips" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_init());

    const in: hal_rtc.ra8_rtc_datetime_t = .{
        .year = k_test_rtc_year,
        .month = 4,
        .day = 12,
        .weekday = 0,
        .hour = 13,
        .minute = 37,
        .second = 42,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_set(&in));

    var out: hal_rtc.ra8_rtc_datetime_t = std.mem.zeroes(hal_rtc.ra8_rtc_datetime_t);
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_get(&out));

    try std.testing.expectEqual(in.year, out.year);
    try std.testing.expectEqual(in.month, out.month);
    try std.testing.expectEqual(in.day, out.day);
    try std.testing.expectEqual(in.weekday, out.weekday);
    try std.testing.expectEqual(in.hour, out.hour);
    try std.testing.expectEqual(in.minute, out.minute);
    try std.testing.expectEqual(in.second, out.second);
}

test "ra8_rtc BCD 59 max" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_init());

    const in: hal_rtc.ra8_rtc_datetime_t = .{
        .year = 2099,
        .month = 12,
        .day = 31,
        .weekday = 6,
        .hour = 23,
        .minute = 59,
        .second = 59,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_set(&in));

    var out: hal_rtc.ra8_rtc_datetime_t = std.mem.zeroes(hal_rtc.ra8_rtc_datetime_t);
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_get(&out));
    try std.testing.expectEqual(@as(u8, 59), out.second);
    try std.testing.expectEqual(@as(u8, 59), out.minute);
    try std.testing.expectEqual(@as(u8, 23), out.hour);
    try std.testing.expectEqual(@as(u8, 12), out.month);
    try std.testing.expectEqual(@as(u16, 2099), out.year);
}

test "ra8_rtc BCD 0 minimum" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_init());

    const in: hal_rtc.ra8_rtc_datetime_t = .{
        .year = 2000,
        .month = 1,
        .day = 1,
        .weekday = 0,
        .hour = 0,
        .minute = 0,
        .second = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_set(&in));

    var out: hal_rtc.ra8_rtc_datetime_t = std.mem.zeroes(hal_rtc.ra8_rtc_datetime_t);
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_get(&out));
    try std.testing.expectEqual(@as(u8, 0), out.second);
    try std.testing.expectEqual(@as(u8, 0), out.minute);
    try std.testing.expectEqual(@as(u8, 0), out.hour);
    try std.testing.expectEqual(@as(u16, 2000), out.year);
}

test "rtc deinit" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_deinit());
    try std.testing.expectEqual(@as(u8, 0), c.ra8_rtc().*.RCR1);
    try std.testing.expectEqual(@as(u8, 0), c.ra8_rtc().*.RCR2);
}

test "rtc irq enable + status" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal_rtc.ra8_rtc_set_irq_enable(@as(u8, hal_rtc.k_ra8_rtc_irq_alarm) | @as(u8, hal_rtc.k_ra8_rtc_irq_periodic)),
    );

    var mask: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_get_status(&mask));
    try std.testing.expectEqual(@as(u8, hal_rtc.k_ra8_rtc_irq_alarm) | @as(u8, hal_rtc.k_ra8_rtc_irq_periodic), mask);

    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_clear_status(@as(u8, hal_rtc.k_ra8_rtc_irq_alarm)));
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_get_status(&mask));
    try std.testing.expectEqual(@as(u8, hal_rtc.k_ra8_rtc_irq_periodic), mask);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_rtc.ra8_rtc_get_status(null));
}

test "rtc attach + dispatch" {
    c.ra8_fake_mmap_reset();
    s_rtc_cb_count = 0;
    s_rtc_cb_last_mask = 0;

    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_attach_handler(stubRtcCb, @ptrFromInt(0x42)));
    c.ra8_rtc().*.RCR1 = @as(u8, hal_rtc.k_ra8_rtc_irq_alarm);
    hal_rtc.ra8_rtc_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_rtc_cb_count);
    try std.testing.expectEqual(@as(u8, hal_rtc.k_ra8_rtc_irq_alarm), s_rtc_cb_last_mask);

    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_attach_handler(null, null));
    hal_rtc.ra8_rtc_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_rtc_cb_count);
}

test "rtc power transition" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_enter_stop());
    try std.testing.expect((c.ra8_rtc().*.RCR2 & 0x01) == 0);
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_exit_stop());
    try std.testing.expect((c.ra8_rtc().*.RCR2 & 0x01) != 0);
}

test "mcdc rtc_set_alarm range guard" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_init());
    var a: hal_rtc.ra8_rtc_datetime_t = .{
        .year = k_t_year_valid,
        .month = 1,
        .day = 1,
        .weekday = 0,
        .hour = 0,
        .minute = 0,
        .second = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_set_alarm(&a));

    a.hour = k_t_hour_over;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_rtc.ra8_rtc_set_alarm(&a));

    a.hour = 0;
    a.minute = k_t_min_sec_over;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_rtc.ra8_rtc_set_alarm(&a));

    a.minute = 0;
    a.second = k_t_min_sec_over;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_rtc.ra8_rtc_set_alarm(&a));
}

test "ra8_rtc_clock_init sub-clock" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_clock_init(hal_rtc.k_ra8_rtc_clk_subclock));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_sys_sosccr().* & @as(u8, c.k_ra8_sosccr_sostp_mask));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_rtc().*.RCR4);
}

test "ra8_rtc_clock_init loco" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_clock_init(hal_rtc.k_ra8_rtc_clk_loco));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_sys_lococr().* & @as(u8, c.k_ra8_lococr_lcstp_mask));
    try std.testing.expectEqual(@as(u8, 1), c.ra8_rtc().*.RCR4);
    try std.testing.expectEqual(@as(u16, 0x00FF), c.ra8_rtc().*.RFRL);
}

test "ra8_rtc_clock_init rejects bad src" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_rtc.ra8_rtc_clock_init(@as(hal_rtc.ra8_rtc_clk_src_t, 2)));
}

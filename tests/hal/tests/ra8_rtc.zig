//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the BCD RTC driver (libs/hal/ra8_hal/src/rtc_*_abi.zig).

const std = @import("std");
const fw_core = @import("fw_core");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");

const t_hour_over: u8 = 24;
const t_min_sec_over: u8 = 60;
const t_year_valid: u16 = 2026;
const test_rcr2_hr24_start: u8 = 0x41;
const test_rtc_year: u16 = 2026;

var rtc_cb_count: u32 = 0;
var rtc_cb_last_mask: u8 = 0;

fn stubRtcCb(ctx: ?*anyopaque, mask: u8) callconv(.c) void {
    _ = ctx;
    rtc_cb_count += 1;
    rtc_cb_last_mask = mask;
}

test "ra8_rtc_init writes RCR2 HR24+START" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_init());

    const rtc = soc.rtc.ra8_rtc();
    try std.testing.expectEqual(test_rcr2_hr24_start, rtc.*.RCR2);
    try std.testing.expectEqual(@as(u8, 0), rtc.*.RCR1);
}

test "ra8_rtc_init wait seam delayed and exhausted" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    const rtc = soc.rtc.ra8_rtc();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&rtc.*.RCR2, 2));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_init());

    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&rtc.*.RCR2));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_init());
    mocks.ra8_fake_mmio_reset();
}

test "ra8_rtc_clock_init oscillator timeouts" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(soc.system.ra8_sys_lococr()));
    try std.testing.expectEqual(fw_core.err.hw_init_failed, hal.direct.ra8_rtc_clock_init(ht.ra8_rtc_clk_loco));

    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(soc.system.ra8_sys_sosccr()));
    try std.testing.expectEqual(fw_core.err.hw_init_failed, hal.direct.ra8_rtc_clock_init(ht.ra8_rtc_clk_subclock));
    mocks.ra8_fake_mmio_reset();
}

test "ra8_rtc_set rejects NULL" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_rtc_set(null));
}

test "ra8_rtc_get rejects NULL" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_rtc_get(null));
}

test "ra8_rtc_set rejects year < 2000" {
    mocks.ra8_fake_mmap_reset();
    const dt: ht.Ra8RtcDatetime = .{
        .year = 1999,
        .month = 1,
        .day = 1,
        .weekday = 0,
        .hour = 0,
        .minute = 0,
        .second = 0,
    };
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_rtc_set(&dt));
}

test "ra8_rtc_set then ra8_rtc_get round-trips" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_init());

    const in: ht.Ra8RtcDatetime = .{
        .year = test_rtc_year,
        .month = 4,
        .day = 12,
        .weekday = 0,
        .hour = 13,
        .minute = 37,
        .second = 42,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_set(&in));

    var out: ht.Ra8RtcDatetime = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_get(&out));

    try std.testing.expectEqual(in.year, out.year);
    try std.testing.expectEqual(in.month, out.month);
    try std.testing.expectEqual(in.day, out.day);
    try std.testing.expectEqual(in.weekday, out.weekday);
    try std.testing.expectEqual(in.hour, out.hour);
    try std.testing.expectEqual(in.minute, out.minute);
    try std.testing.expectEqual(in.second, out.second);
}

test "ra8_rtc BCD 59 max" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_init());

    const in: ht.Ra8RtcDatetime = .{
        .year = 2099,
        .month = 12,
        .day = 31,
        .weekday = 6,
        .hour = 23,
        .minute = 59,
        .second = 59,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_set(&in));

    var out: ht.Ra8RtcDatetime = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_get(&out));
    try std.testing.expectEqual(@as(u8, 59), out.second);
    try std.testing.expectEqual(@as(u8, 59), out.minute);
    try std.testing.expectEqual(@as(u8, 23), out.hour);
    try std.testing.expectEqual(@as(u8, 12), out.month);
    try std.testing.expectEqual(@as(u16, 2099), out.year);
}

test "ra8_rtc BCD 0 minimum" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_init());

    const in: ht.Ra8RtcDatetime = .{
        .year = 2000,
        .month = 1,
        .day = 1,
        .weekday = 0,
        .hour = 0,
        .minute = 0,
        .second = 0,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_set(&in));

    var out: ht.Ra8RtcDatetime = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_get(&out));
    try std.testing.expectEqual(@as(u8, 0), out.second);
    try std.testing.expectEqual(@as(u8, 0), out.minute);
    try std.testing.expectEqual(@as(u8, 0), out.hour);
    try std.testing.expectEqual(@as(u16, 2000), out.year);
}

test "rtc deinit" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_deinit());
    try std.testing.expectEqual(@as(u8, 0), soc.rtc.ra8_rtc().*.RCR1);
    try std.testing.expectEqual(@as(u8, 0), soc.rtc.ra8_rtc().*.RCR2);
}

test "rtc irq enable + status" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.abi.ra8_rtc_set_irq_enable(@as(u8, ht.ra8_rtc_irq_alarm) | @as(u8, ht.ra8_rtc_irq_periodic)),
    );

    var mask: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_get_status(&mask));
    try std.testing.expectEqual(@as(u8, ht.ra8_rtc_irq_alarm) | @as(u8, ht.ra8_rtc_irq_periodic), mask);

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_clear_status(@as(u8, ht.ra8_rtc_irq_alarm)));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_get_status(&mask));
    try std.testing.expectEqual(@as(u8, ht.ra8_rtc_irq_periodic), mask);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_rtc_get_status(null));
}

test "rtc attach + dispatch" {
    mocks.ra8_fake_mmap_reset();
    rtc_cb_count = 0;
    rtc_cb_last_mask = 0;

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_attach_handler(stubRtcCb, @ptrFromInt(0x42)));
    soc.rtc.ra8_rtc().*.RCR1 = @as(u8, ht.ra8_rtc_irq_alarm);
    hal.abi.ra8_rtc_dispatch();
    try std.testing.expectEqual(@as(u32, 1), rtc_cb_count);
    try std.testing.expectEqual(@as(u8, ht.ra8_rtc_irq_alarm), rtc_cb_last_mask);

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_attach_handler(null, null));
    hal.abi.ra8_rtc_dispatch();
    try std.testing.expectEqual(@as(u32, 1), rtc_cb_count);
}

test "rtc power transition" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_enter_stop());
    try std.testing.expect((soc.rtc.ra8_rtc().*.RCR2 & 0x01) == 0);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_exit_stop());
    try std.testing.expect((soc.rtc.ra8_rtc().*.RCR2 & 0x01) != 0);
}

test "mcdc rtc_set_alarm range guard" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_init());
    var a: ht.Ra8RtcDatetime = .{
        .year = t_year_valid,
        .month = 1,
        .day = 1,
        .weekday = 0,
        .hour = 0,
        .minute = 0,
        .second = 0,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_rtc_set_alarm(&a));

    a.hour = t_hour_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_rtc_set_alarm(&a));

    a.hour = 0;
    a.minute = t_min_sec_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_rtc_set_alarm(&a));

    a.minute = 0;
    a.second = t_min_sec_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_rtc_set_alarm(&a));
}

test "ra8_rtc_clock_init sub-clock" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_rtc_clock_init(ht.ra8_rtc_clk_subclock));
    try std.testing.expectEqual(@as(u8, 0), soc.system.ra8_sys_sosccr().* & @as(u8, soc.system.ra8_sosccr_sostp_mask));
    try std.testing.expectEqual(@as(u8, 0), soc.rtc.ra8_rtc().*.RCR4);
}

test "ra8_rtc_clock_init loco" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_rtc_clock_init(ht.ra8_rtc_clk_loco));
    try std.testing.expectEqual(@as(u8, 0), soc.system.ra8_sys_lococr().* & @as(u8, soc.system.ra8_lococr_lcstp_mask));
    try std.testing.expectEqual(@as(u8, 1), soc.rtc.ra8_rtc().*.RCR4);
    try std.testing.expectEqual(@as(u16, 0x00FF), soc.rtc.ra8_rtc().*.RFRL);
}

test "ra8_rtc_clock_init rejects bad src" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_rtc_clock_init(@as(ht.Ra8RtcClkSrc, 2)));
}

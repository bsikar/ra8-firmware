// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_ulpt.c`.

const std = @import("std");
const c = @import("misc_part2_periph_compat");
const soc = @import("soc_ra8");

const k_t_ulptcr_all_ones: u8 = 0xFF;
const k_ra8_ulpt_test_ch_0: u8 = 0;
const k_ra8_ulpt_test_ch_1: u8 = 1;
const k_ra8_ulpt_test_ch_bad: u8 = 2;
const k_ra8_ulpt_test_ch_way: u8 = 200;
const k_ra8_ulpt_test_period: u32 = 0x00ABCDEF;

var s_ulpt_cb_count: u32 = 0;
var s_ulpt_cb_last_ch: u8 = 0;

fn ulptRegs(ch: u8) *volatile soc.ulpt.r_ulpt_regs_t {
    return @ptrCast(soc.ulpt.ra8_ulpt(ch).?);
}

fn stubUlptCb(ctx: ?*anyopaque, ch: u8) callconv(.c) void {
    _ = ctx;
    s_ulpt_cb_count += 1;
    s_ulpt_cb_last_ch = ch;
}

fn prepW43() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    s_ulpt_cb_count = 0;
    s_ulpt_cb_last_ch = 0;
}

test "ulpt init clears regs" {
    c.ra8_fake_mmap_reset();

    const reg_ptr = soc.ulpt.ra8_ulpt(k_ra8_ulpt_test_ch_0);
    try std.testing.expect(reg_ptr != null);
    const reg: *volatile soc.ulpt.r_ulpt_regs_t = @ptrCast(reg_ptr);
    reg.ULPTCR = k_t_ulptcr_all_ones;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_init());
    try std.testing.expectEqual(@as(u8, 0), reg.ULPTCR);
}

test "ulpt start channel 0" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_start(k_ra8_ulpt_test_ch_0, k_ra8_ulpt_test_period));

    const reg = ulptRegs(k_ra8_ulpt_test_ch_0);
    try std.testing.expectEqual(k_ra8_ulpt_test_period, reg.ULPTCNT);
    try std.testing.expectEqual(@as(u8, soc.ulpt.k_ra8_ulpt_mask_tstart), reg.ULPTCR);
}

test "ulpt start channel 1" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_start(k_ra8_ulpt_test_ch_1, k_ra8_ulpt_test_period));
}

test "ulpt start bad channel" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ulpt_start(k_ra8_ulpt_test_ch_bad, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ulpt_start(k_ra8_ulpt_test_ch_way, 0));
}

test "ulpt stop happy" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_start(k_ra8_ulpt_test_ch_0, k_ra8_ulpt_test_period));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_stop(k_ra8_ulpt_test_ch_0));

    const reg = ulptRegs(k_ra8_ulpt_test_ch_0);
    try std.testing.expectEqual(@as(u8, 0), reg.ULPTCR);
}

test "ulpt stop bad channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ulpt_stop(k_ra8_ulpt_test_ch_bad));
}

test "ulpt stop confirms TCSTF low" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_start(k_ra8_ulpt_test_ch_0, k_ra8_ulpt_test_period));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_stop(k_ra8_ulpt_test_ch_0));

    const reg_ptr = soc.ulpt.ra8_ulpt(k_ra8_ulpt_test_ch_0);
    try std.testing.expect(reg_ptr != null);
    const reg: *volatile soc.ulpt.r_ulpt_regs_t = @ptrCast(reg_ptr);
    try std.testing.expectEqual(@as(u8, 0), reg.ULPTCR & @as(u8, soc.ulpt.k_ra8_ulpt_mask_tcstf));
}

test "ulpt stop TCSTF stuck -> timeout" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();

    const reg_ptr = soc.ulpt.ra8_ulpt(k_ra8_ulpt_test_ch_0);
    try std.testing.expect(reg_ptr != null);
    const reg: *volatile soc.ulpt.r_ulpt_regs_t = @ptrCast(reg_ptr);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.ULPTCR));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_ulpt_stop(k_ra8_ulpt_test_ch_0));

    c.ra8_fake_mmio_reset();
}

test "ulpt deinit" {
    prepW43();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_deinit(k_ra8_ulpt_test_ch_0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ulpt_deinit(k_ra8_ulpt_test_ch_bad));
}

test "ulpt set_period + status" {
    prepW43();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_set_period(k_ra8_ulpt_test_ch_0, 0x1234));
    try std.testing.expectEqual(@as(u32, 0x1234), ulptRegs(k_ra8_ulpt_test_ch_0).ULPTCNT);

    var mask: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_get_status(k_ra8_ulpt_test_ch_0, &mask));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ulpt_get_status(k_ra8_ulpt_test_ch_0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ulpt_set_period(k_ra8_ulpt_test_ch_bad, 0));
}

test "ulpt attach + dispatch" {
    prepW43();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ulpt_attach_handler(stubUlptCb, @ptrFromInt(0x77)),
    );
    c.ra8_ulpt_dispatch(k_ra8_ulpt_test_ch_1);
    try std.testing.expectEqual(@as(u32, 1), s_ulpt_cb_count);
    try std.testing.expectEqual(k_ra8_ulpt_test_ch_1, s_ulpt_cb_last_ch);

    c.ra8_ulpt_dispatch(k_ra8_ulpt_test_ch_bad);
    try std.testing.expectEqual(@as(u32, 1), s_ulpt_cb_count);
}

test "ulpt power transition" {
    prepW43();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_enter_stop(k_ra8_ulpt_test_ch_0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_exit_stop(k_ra8_ulpt_test_ch_0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ulpt_enter_stop(k_ra8_ulpt_test_ch_bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ulpt_exit_stop(k_ra8_ulpt_test_ch_bad));
}

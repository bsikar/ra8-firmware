// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_ulpt`.

const std = @import("std");
const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const soc = @import("ra8_regs");

const t_ulptcr_all_ones: u8 = 0xFF;
const ra8_ulpt_test_ch_0: u8 = 0;
const ra8_ulpt_test_ch_1: u8 = 1;
const ra8_ulpt_test_ch_bad: u8 = 2;
const ra8_ulpt_test_ch_way: u8 = 200;
const ra8_ulpt_test_period: u32 = 0x00ABCDEF;

var ulpt_cb_count: u32 = 0;
var ulpt_cb_last_ch: u8 = 0;

fn ulptRegs(ch: u8) *volatile soc.ulpt.RUlptRegs {
    return @ptrCast(soc.ulpt.ra8_ulpt(ch).?);
}

fn stubUlptCb(ctx: ?*anyopaque, ch: u8) callconv(.c) void {
    _ = ctx;
    ulpt_cb_count += 1;
    ulpt_cb_last_ch = ch;
}

fn prepW43() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    ulpt_cb_count = 0;
    ulpt_cb_last_ch = 0;
}

test "ulpt init clears regs" {
    mocks.ra8_fake_mmap_reset();

    const reg_ptr = soc.ulpt.ra8_ulpt(ra8_ulpt_test_ch_0);
    try std.testing.expect(reg_ptr != null);
    const reg: *volatile soc.ulpt.RUlptRegs = @ptrCast(reg_ptr);
    reg.ULPTCR = t_ulptcr_all_ones;

    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_init());
    try std.testing.expectEqual(@as(u8, 0), reg.ULPTCR);
}

test "ulpt start channel 0" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_start(ra8_ulpt_test_ch_0, ra8_ulpt_test_period));

    const reg = ulptRegs(ra8_ulpt_test_ch_0);
    try std.testing.expectEqual(ra8_ulpt_test_period, reg.ULPTCNT);
    try std.testing.expectEqual(@as(u8, soc.ulpt.ra8_ulpt_mask_tstart), reg.ULPTCR);
}

test "ulpt start channel 1" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_start(ra8_ulpt_test_ch_1, ra8_ulpt_test_period));
}

test "ulpt start bad channel" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_ulpt_start(ra8_ulpt_test_ch_bad, 0));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_ulpt_start(ra8_ulpt_test_ch_way, 0));
}

test "ulpt stop happy" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_start(ra8_ulpt_test_ch_0, ra8_ulpt_test_period));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_stop(ra8_ulpt_test_ch_0));

    const reg = ulptRegs(ra8_ulpt_test_ch_0);
    try std.testing.expectEqual(@as(u8, 0), reg.ULPTCR);
}

test "ulpt stop bad channel" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_ulpt_stop(ra8_ulpt_test_ch_bad));
}

test "ulpt stop confirms TCSTF low" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_start(ra8_ulpt_test_ch_0, ra8_ulpt_test_period));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_stop(ra8_ulpt_test_ch_0));

    const reg_ptr = soc.ulpt.ra8_ulpt(ra8_ulpt_test_ch_0);
    try std.testing.expect(reg_ptr != null);
    const reg: *volatile soc.ulpt.RUlptRegs = @ptrCast(reg_ptr);
    try std.testing.expectEqual(@as(u8, 0), reg.ULPTCR & @as(u8, soc.ulpt.ra8_ulpt_mask_tcstf));
}

test "ulpt stop TCSTF stuck -> timeout" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    const reg_ptr = soc.ulpt.ra8_ulpt(ra8_ulpt_test_ch_0);
    try std.testing.expect(reg_ptr != null);
    const reg: *volatile soc.ulpt.RUlptRegs = @ptrCast(reg_ptr);

    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.ULPTCR));
    try std.testing.expectEqual(err.hw_timeout, hal.abi.ra8_ulpt_stop(ra8_ulpt_test_ch_0));

    mocks.ra8_fake_mmio_reset();
}

test "ulpt deinit" {
    prepW43();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_init());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_deinit(ra8_ulpt_test_ch_0));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_ulpt_deinit(ra8_ulpt_test_ch_bad));
}

test "ulpt set_period + status" {
    prepW43();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_init());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_set_period(ra8_ulpt_test_ch_0, 0x1234));
    try std.testing.expectEqual(@as(u32, 0x1234), ulptRegs(ra8_ulpt_test_ch_0).ULPTCNT);

    var mask: u8 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_get_status(ra8_ulpt_test_ch_0, &mask));
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_ulpt_get_status(ra8_ulpt_test_ch_0, null));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_ulpt_set_period(ra8_ulpt_test_ch_bad, 0));
}

test "ulpt attach + dispatch" {
    prepW43();

    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_ulpt_attach_handler(stubUlptCb, @ptrFromInt(0x77)),
    );
    hal.abi.ra8_ulpt_dispatch(ra8_ulpt_test_ch_1);
    try std.testing.expectEqual(@as(u32, 1), ulpt_cb_count);
    try std.testing.expectEqual(ra8_ulpt_test_ch_1, ulpt_cb_last_ch);

    hal.abi.ra8_ulpt_dispatch(ra8_ulpt_test_ch_bad);
    try std.testing.expectEqual(@as(u32, 1), ulpt_cb_count);
}

test "ulpt power transition" {
    prepW43();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_init());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_enter_stop(ra8_ulpt_test_ch_0));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_exit_stop(ra8_ulpt_test_ch_0));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_ulpt_enter_stop(ra8_ulpt_test_ch_bad));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_ulpt_exit_stop(ra8_ulpt_test_ch_bad));
}

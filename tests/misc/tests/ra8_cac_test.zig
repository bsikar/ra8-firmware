// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_cac.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_ra8_cac_test_upper: u16 = 0xAAAA;
const k_ra8_cac_test_lower: u16 = 0x5555;
const k_ra8_cac_test_captured: u16 = 0xBEEF;
const k_ra8_cac_test_mendf_bit: u3 = 1;
const k_castr_to_caicr_shift: u3 = 4;

var s_cac_cb_count: u32 = 0;
var s_cac_cb_last_mask: u8 = 0;

fn stubCacCb(ctx: ?*anyopaque, mask: u8) callconv(.c) void {
    _ = ctx;
    s_cac_cb_count += 1;
    s_cac_cb_last_mask = mask;
}

fn prepW43() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    s_cac_cb_count = 0;
    s_cac_cb_last_mask = 0;
}

test "cac init writes limits" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal.cac.ra8_cac_init(k_ra8_cac_test_upper, k_ra8_cac_test_lower));

    const reg = soc.cac.ra8_cac();
    try std.testing.expectEqual(k_ra8_cac_test_upper, reg.*.CAULVR);
    try std.testing.expectEqual(k_ra8_cac_test_lower, reg.*.CALLVR);
    try std.testing.expectEqual(@as(u8, 0), reg.*.CACR0);
    try std.testing.expectEqual(@as(u8, 0), reg.*.CACR1);
    try std.testing.expectEqual(@as(u8, 0), reg.*.CACR2);
}

test "cac measure null out pointer" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.cac.ra8_cac_measure(null));
}

test "cac init wait seam delayed and exhausted" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    const reg = soc.cac.ra8_cac();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&reg.*.CACR0, 2));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cac.ra8_cac_init(1, 0));

    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.*.CACR0));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cac.ra8_cac_init(1, 0));
    c.ra8_fake_mmio_reset();
}

test "cac init propagates MSTP timeout" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRC));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.cac.ra8_cac_init(1, 0));

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cac.ra8_cac_init(1, 0));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cac.ra8_cac_deinit());
}

test "cac measure happy path" {
    c.ra8_fake_mmap_reset();

    const reg = soc.cac.ra8_cac();
    reg.*.CASTR = @as(u8, 1) << k_ra8_cac_test_mendf_bit;
    reg.*.CACNTBR = k_ra8_cac_test_captured;

    var captured: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.cac.ra8_cac_measure(&captured));
    try std.testing.expectEqual(k_ra8_cac_test_captured, captured);
    try std.testing.expectEqual(@as(u8, 0), reg.*.CACR0);
}

test "cac measure timeout" {
    c.ra8_fake_mmap_reset();

    var captured: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.cac.ra8_cac_measure(&captured));
}

test "cac deinit" {
    prepW43();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cac.ra8_cac_init(k_ra8_cac_test_upper, k_ra8_cac_test_lower));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cac.ra8_cac_deinit());
    try std.testing.expectEqual(@as(u8, 0), soc.cac.ra8_cac().*.CACR0);
}

test "cac status read + clear" {
    prepW43();

    soc.cac.ra8_cac().*.CASTR = @as(u8, hal.cac.status_mendf) | @as(u8, hal.cac.status_ferrf);
    var mask: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.cac.ra8_cac_get_status(&mask));
    try std.testing.expectEqual(@as(u8, hal.cac.status_mendf) | @as(u8, hal.cac.status_ferrf), mask);

    soc.cac.ra8_cac().*.CAICR = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.cac.ra8_cac_clear_status(@as(u8, hal.cac.status_mendf)));
    try std.testing.expectEqual(@as(u8, hal.cac.status_mendf) << k_castr_to_caicr_shift, soc.cac.ra8_cac().*.CAICR);

    soc.cac.ra8_cac().*.CAICR = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.cac.ra8_cac_clear_status(@as(u8, hal.cac.status_ferrf)));
    try std.testing.expectEqual(@as(u8, hal.cac.status_ferrf) << k_castr_to_caicr_shift, soc.cac.ra8_cac().*.CAICR);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.cac.ra8_cac_get_status(null));
}

test "cac attach + dispatch" {
    prepW43();

    try std.testing.expectEqual(c.k_ra8_ok, hal.cac.ra8_cac_attach_handler(&stubCacCb, @ptrFromInt(0xC0)));
    soc.cac.ra8_cac().*.CASTR = @as(u8, hal.cac.status_mendf);
    soc.cac.ra8_cac().*.CAICR = 0;
    hal.cac.ra8_cac_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_cac_cb_count);
    try std.testing.expectEqual(@as(u8, hal.cac.status_mendf), s_cac_cb_last_mask);
    try std.testing.expectEqual(@as(u8, hal.cac.status_mendf) << k_castr_to_caicr_shift, soc.cac.ra8_cac().*.CAICR);

    try std.testing.expectEqual(c.k_ra8_ok, hal.cac.ra8_cac_attach_handler(null, null));
    soc.cac.ra8_cac().*.CASTR = @as(u8, hal.cac.status_ovff);
    hal.cac.ra8_cac_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_cac_cb_count);
}

test "cac power transition" {
    prepW43();

    try std.testing.expectEqual(c.k_ra8_ok, hal.cac.ra8_cac_init(k_ra8_cac_test_upper, k_ra8_cac_test_lower));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cac.ra8_cac_enter_stop());
    try std.testing.expectEqual(c.k_ra8_ok, hal.cac.ra8_cac_exit_stop());
}

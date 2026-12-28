// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_cac`.

const std = @import("std");
const err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");
const soc = @import("ra8_regs");
const hal = @import("ra8_hal");

const ra8_cac_test_upper: u16 = 0xAAAA;
const ra8_cac_test_lower: u16 = 0x5555;
const ra8_cac_test_captured: u16 = 0xBEEF;
const ra8_cac_test_mendf_bit: u3 = 1;
const castr_to_caicr_shift: u3 = 4;

var cac_cb_count: u32 = 0;
var cac_cb_last_mask: u8 = 0;

fn stubCacCb(ctx: ?*anyopaque, mask: u8) callconv(.c) void {
    _ = ctx;
    cac_cb_count += 1;
    cac_cb_last_mask = mask;
}

fn prepW43() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    cac_cb_count = 0;
    cac_cb_last_mask = 0;
}

test "cac init writes limits" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(err.ok, hal.cac.ra8_cac_init(ra8_cac_test_upper, ra8_cac_test_lower));

    const reg = soc.cac.ra8_cac();
    try std.testing.expectEqual(ra8_cac_test_upper, reg.*.CAULVR);
    try std.testing.expectEqual(ra8_cac_test_lower, reg.*.CALLVR);
    try std.testing.expectEqual(@as(u8, 0), reg.*.CACR0);
    try std.testing.expectEqual(@as(u8, 0), reg.*.CACR1);
    try std.testing.expectEqual(@as(u8, 0), reg.*.CACR2);
}

test "cac measure null out pointer" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.null_ptr, hal.cac.ra8_cac_measure(null));
}

test "cac init wait seam delayed and exhausted" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    const reg = soc.cac.ra8_cac();
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.*.CACR0, 2));
    try std.testing.expectEqual(err.ok, hal.cac.ra8_cac_init(1, 0));

    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.*.CACR0));
    try std.testing.expectEqual(err.ok, hal.cac.ra8_cac_init(1, 0));
    mocks.ra8_fake_mmio_reset();
}

test "cac init propagates MSTP timeout" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRC));
    try std.testing.expectEqual(err.hw_timeout, hal.cac.ra8_cac_init(1, 0));

    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(err.ok, hal.cac.ra8_cac_init(1, 0));
    try std.testing.expectEqual(err.ok, hal.cac.ra8_cac_deinit());
}

test "cac measure happy path" {
    mocks.ra8_fake_mmap_reset();

    const reg = soc.cac.ra8_cac();
    reg.*.CASTR = @as(u8, 1) << ra8_cac_test_mendf_bit;
    reg.*.CACNTBR = ra8_cac_test_captured;

    var captured: u16 = 0;
    try std.testing.expectEqual(err.ok, hal.cac.ra8_cac_measure(&captured));
    try std.testing.expectEqual(ra8_cac_test_captured, captured);
    try std.testing.expectEqual(@as(u8, 0), reg.*.CACR0);
}

test "cac measure timeout" {
    mocks.ra8_fake_mmap_reset();

    var captured: u16 = 0;
    try std.testing.expectEqual(err.hw_timeout, hal.cac.ra8_cac_measure(&captured));
}

test "cac deinit" {
    prepW43();
    try std.testing.expectEqual(err.ok, hal.cac.ra8_cac_init(ra8_cac_test_upper, ra8_cac_test_lower));
    try std.testing.expectEqual(err.ok, hal.cac.ra8_cac_deinit());
    try std.testing.expectEqual(@as(u8, 0), soc.cac.ra8_cac().*.CACR0);
}

test "cac status read + clear" {
    prepW43();

    soc.cac.ra8_cac().*.CASTR = @as(u8, hal.cac.status_mendf) | @as(u8, hal.cac.status_ferrf);
    var mask: u8 = 0;
    try std.testing.expectEqual(err.ok, hal.cac.ra8_cac_get_status(&mask));
    try std.testing.expectEqual(@as(u8, hal.cac.status_mendf) | @as(u8, hal.cac.status_ferrf), mask);

    soc.cac.ra8_cac().*.CAICR = 0;
    try std.testing.expectEqual(err.ok, hal.cac.ra8_cac_clear_status(@as(u8, hal.cac.status_mendf)));
    try std.testing.expectEqual(@as(u8, hal.cac.status_mendf) << castr_to_caicr_shift, soc.cac.ra8_cac().*.CAICR);

    soc.cac.ra8_cac().*.CAICR = 0;
    try std.testing.expectEqual(err.ok, hal.cac.ra8_cac_clear_status(@as(u8, hal.cac.status_ferrf)));
    try std.testing.expectEqual(@as(u8, hal.cac.status_ferrf) << castr_to_caicr_shift, soc.cac.ra8_cac().*.CAICR);

    try std.testing.expectEqual(err.null_ptr, hal.cac.ra8_cac_get_status(null));
}

test "cac attach + dispatch" {
    prepW43();

    try std.testing.expectEqual(err.ok, hal.cac.ra8_cac_attach_handler(&stubCacCb, @ptrFromInt(0xC0)));
    soc.cac.ra8_cac().*.CASTR = @as(u8, hal.cac.status_mendf);
    soc.cac.ra8_cac().*.CAICR = 0;
    hal.cac.ra8_cac_dispatch();
    try std.testing.expectEqual(@as(u32, 1), cac_cb_count);
    try std.testing.expectEqual(@as(u8, hal.cac.status_mendf), cac_cb_last_mask);
    try std.testing.expectEqual(@as(u8, hal.cac.status_mendf) << castr_to_caicr_shift, soc.cac.ra8_cac().*.CAICR);

    try std.testing.expectEqual(err.ok, hal.cac.ra8_cac_attach_handler(null, null));
    soc.cac.ra8_cac().*.CASTR = @as(u8, hal.cac.status_ovff);
    hal.cac.ra8_cac_dispatch();
    try std.testing.expectEqual(@as(u32, 1), cac_cb_count);
}

test "cac power transition" {
    prepW43();

    try std.testing.expectEqual(err.ok, hal.cac.ra8_cac_init(ra8_cac_test_upper, ra8_cac_test_lower));
    try std.testing.expectEqual(err.ok, hal.cac.ra8_cac_enter_stop());
    try std.testing.expectEqual(err.ok, hal.cac.ra8_cac_exit_stop());
}

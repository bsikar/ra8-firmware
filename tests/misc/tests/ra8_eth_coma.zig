// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_eth_coma`.

const std = @import("std");
const c = @import("misc_eth_api");
const soc = @import("ra8_regs");
const hal = @import("ra8_hal");

const coma_probe_sts_a: u32 = 0x1234;
const coma_probe_sts_b: u32 = 0x5678;
const coma_probe_sts_wide: u32 = 0xC0FFEE00;

var coma_cb_count: u32 = 0;
var coma_cb_last_mask: u32 = 0;

fn stubComaCb(ctx: ?*anyopaque, mask: u32) callconv(.c) void {
    _ = ctx;
    coma_cb_count += 1;
    coma_cb_last_mask = mask;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
    coma_cb_count = 0;
    coma_cb_last_mask = 0;
}

test "coma init" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.coma.ra8_eth_coma_init());
}

test "coma deinit" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.coma.ra8_eth_coma_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.coma.ra8_eth_coma_deinit());
}

test "coma status read + clear" {
    prep();
    soc.ether.ra8_coma().*.COMA_STS = coma_probe_sts_wide;
    var mask: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.coma.ra8_eth_coma_get_status(&mask));
    try std.testing.expectEqual(@as(u32, 0xC0FFEE00), mask);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.coma.ra8_eth_coma_clear_status(0x00FF00FF));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.coma.ra8_eth_coma_get_status(null));
}

test "coma attach + dispatch" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.eth.coma.ra8_eth_coma_attach_handler(stubComaCb, @ptrFromInt(0xC0)),
    );
    soc.ether.ra8_coma().*.COMA_STS = coma_probe_sts_a;
    hal.eth.coma.ra8_eth_coma_dispatch();
    try std.testing.expectEqual(@as(u32, 1), coma_cb_count);
    try std.testing.expectEqual(@as(u32, 0x1234), coma_cb_last_mask);

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.coma.ra8_eth_coma_attach_handler(null, null));
    soc.ether.ra8_coma().*.COMA_STS = coma_probe_sts_b;
    hal.eth.coma.ra8_eth_coma_dispatch();
    try std.testing.expectEqual(@as(u32, 1), coma_cb_count);
}

test "coma power transition" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.coma.ra8_eth_coma_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.coma.ra8_eth_coma_enter_stop());
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.coma.ra8_eth_coma_exit_stop());
}

test "coma bringup happy path" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.coma.ra8_eth_coma_bringup());
    try std.testing.expectEqual(
        soc.ether.k_ra8_coma_rcec_rce | @as(u32, soc.ether.k_ra8_coma_rcec_ace_mask),
        soc.ether.ra8_coma_rcec().*,
    );
    try std.testing.expectEqual(
        soc.ether.k_ra8_coma_cabpirm_bpiog,
        soc.ether.ra8_coma_cabpirm().* & @as(u32, soc.ether.k_ra8_coma_cabpirm_bpiog),
    );
}

test "coma bringup CABPIRM.BPR timeout" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(soc.ether.ra8_coma_cabpirm()));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.eth.coma.ra8_eth_coma_bringup());
    c.ra8_fake_mmio_reset();
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_eth_mfwd.c`.

const std = @import("std");
const c = @import("misc_part2_eth_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_mfwd_probe_sts_a: u32 = 0xABCD;
const k_mfwd_probe_sts_b: u32 = 0xDEAD;
const k_mfwd_probe_sts_wide: u32 = 0xFEEDFACE;

var s_mfwd_cb_count: u32 = 0;
var s_mfwd_cb_last_mask: u32 = 0;

fn stubMfwdCb(ctx: ?*anyopaque, mask: u32) callconv(.c) void {
    _ = ctx;
    s_mfwd_cb_count += 1;
    s_mfwd_cb_last_mask = mask;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    s_mfwd_cb_count = 0;
    s_mfwd_cb_last_mask = 0;
}

test "mfwd init" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.mfwd.ra8_eth_mfwd_init());
}

test "mfwd deinit" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.mfwd.ra8_eth_mfwd_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.mfwd.ra8_eth_mfwd_deinit());
}

test "mfwd status read + clear" {
    prep();
    soc.ether.ra8_mfwd().*.MFWD_STS = k_mfwd_probe_sts_wide;
    var mask: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.mfwd.ra8_eth_mfwd_get_status(&mask));
    try std.testing.expectEqual(@as(u32, 0xFEEDFACE), mask);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.mfwd.ra8_eth_mfwd_clear_status(0x0F0F0F0F));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.mfwd.ra8_eth_mfwd_get_status(null));
}

test "mfwd attach + dispatch" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.eth.mfwd.ra8_eth_mfwd_attach_handler(stubMfwdCb, @ptrFromInt(0xA0)),
    );
    soc.ether.ra8_mfwd().*.MFWD_STS = k_mfwd_probe_sts_a;
    hal.eth.mfwd.ra8_eth_mfwd_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_mfwd_cb_count);
    try std.testing.expectEqual(@as(u32, 0xABCD), s_mfwd_cb_last_mask);

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.mfwd.ra8_eth_mfwd_attach_handler(null, null));
    soc.ether.ra8_mfwd().*.MFWD_STS = k_mfwd_probe_sts_b;
    hal.eth.mfwd.ra8_eth_mfwd_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_mfwd_cb_count);
}

test "mfwd power transition" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.mfwd.ra8_eth_mfwd_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.mfwd.ra8_eth_mfwd_enter_stop());
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.mfwd.ra8_eth_mfwd_exit_stop());
}

test "mfwd route_queue MC/DC bounds" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.mfwd.ra8_eth_mfwd_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.mfwd.ra8_eth_mfwd_route_queue(0, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.mfwd.ra8_eth_mfwd_route_queue(2, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.mfwd.ra8_eth_mfwd_route_queue(0, 32));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.mfwd.ra8_eth_mfwd_route_queue(1, 31));
}

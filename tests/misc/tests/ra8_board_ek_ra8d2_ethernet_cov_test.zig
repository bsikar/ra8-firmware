// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_board_ek_ra8d2_ethernet_cov.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");
const soc = @import("soc_ra8");

fn resetState() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    fw_core.pin_validator.reset();
}

test "ethernet ESWM bring-up rejects null out_eswclk_hz" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, board.internal.ethEswmBringUp(null));
}

test "eth_phy_hw_reset: gpio conflict on RSTN pin" {
    resetState();
    const rstn_pin: c.ra8_port_pin_t = @intCast(c.k_ra8_board_eth_pin_rstn);
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.claim(rstn_pin, "test"));
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, c.ra8_board_ethernet_init());
}

test "eth_route_alt_pins: pfs conflict on MDC pin" {
    resetState();
    const mdc_pin: c.ra8_port_pin_t = @intCast(c.k_ra8_board_eth_pin_mdc);
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.claim(mdc_pin, "test"));
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, c.ra8_board_ethernet_init());
}

test "ethernet ESWM bring-up propagates both MSTP failures" {
    var hz: u32 = 0;
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(&soc.mstp.ra8_mstp().*.MSTPCRC, 0));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, board.internal.ethEswmBringUp(&hz));

    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(&soc.mstp.ra8_mstp().*.MSTPCRC, 1));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, board.internal.ethEswmBringUp(&hz));

    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, board.internal.ethEswmBringUp(&hz));
    try std.testing.expect(hz > 0);
}

test "ethernet ETHA init and mode failures propagate" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRC));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, board.internal.ethEthaToConfig());

    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.etha.ra8_etha(1).*.EAMS));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, board.internal.ethEthaToConfig());

    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, board.internal.ethEthaToConfig());
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_eth_hal_bringup.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/eth_hal_bringup/src/main.c`.

const std = @import("std");
const c = @import("mocks_part1_compat");
const hal = @import("ra8_hal");

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
}

// Golden bring-up: eswclk -> ESWM MSTP -> COMA -> RGMII port 1.
test "eth_hal_bringup: eswclk + coma + rgmii golden" {
    resetWorld();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_eswclk_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_eswm));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.coma.ra8_eth_coma_bringup());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_eth_rgmii_select(c.k_ra8_eth_mii_port_1));

    try std.testing.expectEqual(
        @as(u32, c.k_ra8_coma_rcec_rce | c.k_ra8_coma_rcec_ace_mask),
        c.ra8_coma_rcec().*,
    );
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_coma_cabpirm_bpiog),
        c.ra8_coma_cabpirm().* & @as(u32, c.k_ra8_coma_cabpirm_bpiog),
    );
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_eswm_miicr_txcide | c.k_ra8_eswm_miicr_miisel_rgmii),
        c.ra8_eswm_miicr1().*,
    );
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_eswm_miirr_rgrst1),
        c.ra8_eswm_miirr().* & @as(u32, c.k_ra8_eswm_miirr_rgrst1),
    );
    try std.testing.expectEqual(@as(u32, 0), c.ra8_eswm_miicr0().*);
}

// Failure vector: the COMA CABPIRM.BPR wait times out.
test "eth_hal_bringup: COMA CABPIRM.BPR timeout aborts the flow" {
    resetWorld();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_eswclk_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_eswm));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(c.ra8_coma_cabpirm()));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.eth.coma.ra8_eth_coma_bringup());
    try std.testing.expectEqual(@as(u32, 0), c.ra8_eswm_miicr1().*);

    c.ra8_fake_mmio_reset();
}

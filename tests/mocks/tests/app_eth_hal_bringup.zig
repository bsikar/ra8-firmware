// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_eth_hal_bringup`.
//! Mirrors `examples/ek_ra8d2/eth_hal_bringup/src/main`.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");
const hal = @import("ra8_hal");

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
}

// Golden bring-up: eswclk -> ESWM MSTP -> COMA -> RGMII port 1.
test "eth_hal_bringup: eswclk + coma + rgmii golden" {
    resetWorld();

    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_eswclk_init());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_eswm));
    try std.testing.expectEqual(err.ok, hal.eth.coma.ra8_eth_coma_bringup());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_rgmii_select(defs.ra8_eth_mii_port_1));

    try std.testing.expectEqual(
        @as(u32, soc.ether.ra8_coma_rcec_rce | soc.ether.ra8_coma_rcec_ace_mask),
        soc.ether.ra8_coma_rcec().*,
    );
    try std.testing.expectEqual(
        @as(u32, soc.ether.ra8_coma_cabpirm_bpiog),
        soc.ether.ra8_coma_cabpirm().* & @as(u32, soc.ether.ra8_coma_cabpirm_bpiog),
    );
    try std.testing.expectEqual(
        @as(u32, soc.ether.ra8_eswm_miicr_txcide | soc.ether.ra8_eswm_miicr_miisel_rgmii),
        soc.ether.ra8_eswm_miicr1().*,
    );
    try std.testing.expectEqual(
        @as(u32, soc.ether.ra8_eswm_miirr_rgrst1),
        soc.ether.ra8_eswm_miirr().* & @as(u32, soc.ether.ra8_eswm_miirr_rgrst1),
    );
    try std.testing.expectEqual(@as(u32, 0), soc.ether.ra8_eswm_miicr0().*);
}

// Failure vector: the COMA CABPIRM.BPR wait times out.
test "eth_hal_bringup: COMA CABPIRM.BPR timeout aborts the flow" {
    resetWorld();

    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_eswclk_init());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_eswm));
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_wait(soc.ether.ra8_coma_cabpirm()));
    try std.testing.expectEqual(err.hw_timeout, hal.eth.coma.ra8_eth_coma_bringup());
    try std.testing.expectEqual(@as(u32, 0), soc.ether.ra8_eswm_miicr1().*);

    mocks.ra8_fake_mmio_reset();
}

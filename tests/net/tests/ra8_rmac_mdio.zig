//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_rmac PHY management side: MDIO C22/C45 transactions,
//! PHY reset / auto-negotiation / link status, and their MC/DC vector suites.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_regs = @import("ra8_regs");
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;
const rmac_regs = ra8_regs.rmac;

const RmacPhyLink = extern struct {
    up: bool = false,
    speed: u8 = 0,
};

const rmac_mdio_cfg_err_irq_enable: u32 = 0xCAFEBABE;
const rmac_mdio_cfg_mon0_irq_enable: u32 = 0x00001FFF;
const rmac_mdio_cfg_mon1_irq_enable: u32 = 0x0000000F;
const rmac_mdio_cfg_mon2_irq_enable: u32 = 0x00000007;
const rmac_mdio_lit_xcafe: u32 = 0xCAFE;
const rmac_mdio_cfg_eswclk_hz: u32 = 125000000;
const rmac_mdio_cfg_mdc_hz: u32 = 1000000;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn defaultCfg() hal.eth.RmacConfig {
    var cfg: hal.eth.RmacConfig = std.mem.zeroInit(hal.eth.RmacConfig, .{});
    cfg.rx_filter = rmac_regs.ra8_rmac_mrafc_unicast_match;
    cfg.err_irq_enable = rmac_mdio_cfg_err_irq_enable;
    cfg.mon0_irq_enable = rmac_mdio_cfg_mon0_irq_enable;
    cfg.mon1_irq_enable = rmac_mdio_cfg_mon1_irq_enable;
    cfg.mon2_irq_enable = rmac_mdio_cfg_mon2_irq_enable;
    cfg.phy_interface = rmac_regs.ra8_rmac_pis_gmii;
    cfg.link_speed = rmac_regs.ra8_rmac_lsc_1000mbit;
    cfg.duplex = rmac_regs.ra8_rmac_duplex_full;
    return cfg;
}

fn primeMdio(port: rmac_regs.Ra8RmacPort, mpsm_prd: u16) void {
    const rmac: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(port));
    rmac.MPSM = @as(u32, mpsm_prd) << 16;
}

test "rmac mdio c22" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_mdio_c22_write(rmac_regs.ra8_rmac_port_0, 0x1F, 0x1A, 0xBEEF));
    const mpsm_w = rmac0.MPSM;
    try std.testing.expectEqual(@as(u32, 1), mpsm_w & 0x1); // PSME
    try std.testing.expectEqual(@as(u32, 0xBEEF), mpsm_w >> 16); // PRD
    try std.testing.expectEqual(@as(u32, rmac_regs.ra8_rmac_mdio_op_c22_write) << 13, mpsm_w & (0x3 << 13)); // POP

    rmac0.MPSM = rmac_mdio_lit_xcafe << 16;
    var v: u16 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_mdio_c22_read(rmac_regs.ra8_rmac_port_0, 0x05, 0x10, &v));
    try std.testing.expectEqual(@as(u16, 0), v);

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_rmac_mdio_c22_read(rmac_regs.ra8_rmac_port_0, 0, 0, null));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_mdio_c22_write(rmac_regs.ra8_rmac_port_count, 0, 0, 0));
}

test "rmac mdio c45" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));

    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_satisfy_after(&rmac0.MPSM, 2));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_mdio_c45_write(rmac_regs.ra8_rmac_port_0, 0x07, 0x03, 0x1234, 0xABCD));

    var v: u16 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_mdio_c45_read(rmac_regs.ra8_rmac_port_0, 0x07, 0x03, 0x1234, &v));

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_rmac_mdio_c45_read(rmac_regs.ra8_rmac_port_0, 0, 0, 0, null));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_mdio_c45_write(rmac_regs.ra8_rmac_port_count, 0, 0, 0, 0));
}

test "rmac mdio drain + post-wait timeout legs (c22 + c45 stages)" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const mpsm: *volatile u32 = &@as(*volatile rmac_regs.RRmacRegs, @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0))).MPSM;

    // Wait-loop 0: c22 write's pre-issue drain times out.
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_nth_wait(mpsm, 0));
    try std.testing.expectEqual(fw_err.hw_timeout, hal.abi.ra8_rmac_mdio_c22_write(rmac_regs.ra8_rmac_port_0, 0x1F, 0x1A, 0xBEEF));

    // Wait-loop 1: c22 write's post-issue PSME wait times out.
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_nth_wait(mpsm, 1));
    try std.testing.expectEqual(fw_err.hw_timeout, hal.abi.ra8_rmac_mdio_c22_write(rmac_regs.ra8_rmac_port_0, 0x1F, 0x1A, 0xBEEF));

    // Wait-loop 2: c45 read's data-phase drain times out.
    var v: u16 = 0;
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_nth_wait(mpsm, 2));
    try std.testing.expectEqual(fw_err.hw_timeout, hal.abi.ra8_rmac_mdio_c45_read(rmac_regs.ra8_rmac_port_0, 0x07, 0x03, 0x1234, &v));

    // Wait-loop 3: c45 write's data-phase post-issue wait times out.
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_nth_wait(mpsm, 3));
    try std.testing.expectEqual(fw_err.hw_timeout, hal.abi.ra8_rmac_mdio_c45_write(rmac_regs.ra8_rmac_port_0, 0x07, 0x03, 0x1234, 0xABCD));
}

test "rmac phy reset happy" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    primeMdio(rmac_regs.ra8_rmac_port_0, 0x0000);
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_satisfy_after(&rmac0.MPSM, 2));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_phy_reset(rmac_regs.ra8_rmac_port_0, 5));
}

test "rmac phy reset bad args" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_phy_reset(rmac_regs.ra8_rmac_port_count, 0));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_phy_reset(rmac_regs.ra8_rmac_port_0, 32));
}

test "rmac phy set_advertise" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    primeMdio(rmac_regs.ra8_rmac_port_0, 0);
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_rmac_phy_set_advertise(
            rmac_regs.ra8_rmac_port_0,
            7,
            @as(u16, 0x0100) | @as(u16, 0x0040),
        ),
    );
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));
    const prd: u16 = @intCast((rmac0.MPSM >> 16) & 0xFFFF);
    try std.testing.expect((prd & @as(u16, 0x0100)) != 0);
    try std.testing.expect((prd & @as(u16, 0x0040)) != 0);
    try std.testing.expect((prd & 0x0001) != 0); // selector
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_phy_set_advertise(rmac_regs.ra8_rmac_port_0, 32, 0));
}

test "rmac phy auto_neg_start" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    primeMdio(rmac_regs.ra8_rmac_port_0, 0);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_phy_auto_neg_start(rmac_regs.ra8_rmac_port_0, 1));
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));
    const prd: u16 = @intCast((rmac0.MPSM >> 16) & 0xFFFF);
    try std.testing.expect((prd & 0x1000) != 0); // AN_ENABLE
    try std.testing.expect((prd & 0x0200) != 0); // AN_RESTART
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_phy_auto_neg_start(rmac_regs.ra8_rmac_port_count, 0));
}

test "rmac phy auto_neg_wait MPSM transaction shape" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    primeMdio(rmac_regs.ra8_rmac_port_0, 0);
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_satisfy_after(&rmac0.MPSM, 2));
    var link: RmacPhyLink = .{};
    const r = hal.abi.ra8_rmac_phy_auto_neg_wait(rmac_regs.ra8_rmac_port_0, 0, 1, &link);
    try std.testing.expectEqual(fw_err.hw_timeout, r);
    try std.testing.expect(!link.up);
    const mpsm = rmac0.MPSM;
    try std.testing.expectEqual(@as(u32, 1), mpsm & 0x1); // PSME
    try std.testing.expectEqual(@as(u32, 1), (mpsm >> 8) & 0x1F); // PRA = BMSR
}

test "rmac phy auto_neg_wait timeout" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_satisfy_after(&rmac0.MPSM, 2));
    var link: RmacPhyLink = .{
        .up = true,
        .speed = @as(u8, 4),
    };
    const r = hal.abi.ra8_rmac_phy_auto_neg_wait(rmac_regs.ra8_rmac_port_0, 1, 1, &link);
    try std.testing.expectEqual(fw_err.hw_timeout, r);
    try std.testing.expect(!link.up);
    try std.testing.expectEqual(@as(u8, 0), link.speed);
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_rmac_phy_auto_neg_wait(rmac_regs.ra8_rmac_port_0, 0, 0, null));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_phy_auto_neg_wait(rmac_regs.ra8_rmac_port_count, 0, 0, &link));
}

test "rmac phy link_status" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    primeMdio(rmac_regs.ra8_rmac_port_0, 0);
    var link: RmacPhyLink = .{
        .up = true,
        .speed = @as(u8, 4),
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_phy_link_status(rmac_regs.ra8_rmac_port_0, 3, &link));
    try std.testing.expect(!link.up);
    try std.testing.expectEqual(@as(u8, 0), link.speed);
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_rmac_phy_link_status(rmac_regs.ra8_rmac_port_0, 0, null));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_phy_link_status(rmac_regs.ra8_rmac_port_0, 32, &link));
}

// MC/DC:
// Decision A: `internal_phy_args_ok`: `internal_port_ok(port) && (phy_addr <= 31)`
// N+1 = 3: V1=(0,5)->T, V2=(COUNT,5)->F, V3=(0,32)->F.
// Decision B: `ra8_rmac_phy_link_status`: `if (out_link->up && ((bmsr & an_done) != 0U))`
// Fake MDIO returns 0 -> V1 (C1=F short-circuit).
test "rmac MC/DC: phy_args_ok + link_status decisions" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    primeMdio(rmac_regs.ra8_rmac_port_0, 0);
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_satisfy_after(&rmac0.MPSM, 2));
    var link: RmacPhyLink = .{
        .up = true,
        .speed = @as(u8, 4),
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_phy_link_status(rmac_regs.ra8_rmac_port_0, 5, &link));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_phy_link_status(rmac_regs.ra8_rmac_port_count, 5, &link));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_phy_link_status(rmac_regs.ra8_rmac_port_0, 32, &link));
    link = .{ .up = true, .speed = @as(u8, 4) };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_phy_link_status(rmac_regs.ra8_rmac_port_0, 3, &link));
    try std.testing.expect(!link.up);
    try std.testing.expectEqual(@as(u8, 0), link.speed);
}

// MC/DC:
// Two sequential 1-condition decisions in internal_calc_psmcs:
// D1: `if (eswclk_hz == 0U)` -> clamped PSMCS=127.
// D2: `if (mdc_hz == 0U)` -> clamped PSMCS=127 (unreachable from public API).
test "rmac MC/DC: psmcs clamp on zero clock inputs" {
    prep();
    const psmcs_shift: u5 = 16;
    const psmcs_mask: u32 = 0x7F;
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));

    // V1: eswclk=125M, mdc=1M -> PSMCS = (125M/1M/2)-1 = 61.
    var cfg = defaultCfg();
    cfg.eswclk_hz = rmac_mdio_cfg_eswclk_hz;
    cfg.mdc_hz = rmac_mdio_cfg_mdc_hz;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    var psmcs_read = (rmac0.MPIC >> psmcs_shift) & psmcs_mask;
    try std.testing.expectEqual(@as(u32, 61), psmcs_read);

    // V2: eswclk=0 -> D1=T -> PSMCS clamps to max (0x7F).
    prep();
    cfg = defaultCfg();
    cfg.eswclk_hz = 0;
    cfg.mdc_hz = rmac_mdio_cfg_mdc_hz;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    psmcs_read = (rmac0.MPIC >> psmcs_shift) & psmcs_mask;
    try std.testing.expectEqual(@as(u32, 0x7F), psmcs_read);
}

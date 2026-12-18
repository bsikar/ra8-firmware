//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_rmac PHY management side: MDIO C22/C45 transactions,
//! PHY reset / auto-negotiation / link status, and their MC/DC vector suites.

const std = @import("std");
const c = @import("net_test_compat");

const k_rmac_mdio_cfg_err_irq_enable: u32 = 0xCAFEBABE;
const k_rmac_mdio_cfg_mon0_irq_enable: u32 = 0x00001FFF;
const k_rmac_mdio_cfg_mon1_irq_enable: u32 = 0x0000000F;
const k_rmac_mdio_cfg_mon2_irq_enable: u32 = 0x00000007;
const k_rmac_mdio_lit_xcafe: u32 = 0xCAFE;
const k_rmac_mdio_cfg_eswclk_hz: u32 = 125000000;
const k_rmac_mdio_cfg_mdc_hz: u32 = 1000000;

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
}

fn defaultCfg() c.ra8_rmac_config_t {
    var cfg = std.mem.zeroes(c.ra8_rmac_config_t);
    cfg.rx_filter = c.k_ra8_rmac_mrafc_unicast_match;
    cfg.err_irq_enable = k_rmac_mdio_cfg_err_irq_enable;
    cfg.mon0_irq_enable = k_rmac_mdio_cfg_mon0_irq_enable;
    cfg.mon1_irq_enable = k_rmac_mdio_cfg_mon1_irq_enable;
    cfg.mon2_irq_enable = k_rmac_mdio_cfg_mon2_irq_enable;
    cfg.phy_interface = c.k_ra8_rmac_pis_gmii;
    cfg.link_speed = c.k_ra8_rmac_lsc_1000mbit;
    cfg.duplex = c.k_ra8_rmac_duplex_full;
    return cfg;
}

fn primeMdio(port: c.ra8_rmac_port_t, mpsm_prd: u16) void {
    const rmac: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(port));
    rmac.MPSM = @as(u32, mpsm_prd) << 16;
}

test "rmac mdio c22" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_mdio_c22_write(c.k_ra8_rmac_port_0, 0x1F, 0x1A, 0xBEEF));
    const mpsm_w = rmac0.MPSM;
    try std.testing.expectEqual(@as(u32, 1), mpsm_w & 0x1); // PSME
    try std.testing.expectEqual(@as(u32, 0xBEEF), mpsm_w >> 16); // PRD
    try std.testing.expectEqual(@as(u32, c.k_ra8_rmac_mdio_op_c22_write) << 13, mpsm_w & (0x3 << 13)); // POP

    rmac0.MPSM = k_rmac_mdio_lit_xcafe << 16;
    var v: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_mdio_c22_read(c.k_ra8_rmac_port_0, 0x05, 0x10, &v));
    try std.testing.expectEqual(@as(u16, 0), v);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_rmac_mdio_c22_read(c.k_ra8_rmac_port_0, 0, 0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_mdio_c22_write(c.k_ra8_rmac_port_count, 0, 0, 0));
}

test "rmac mdio c45" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&rmac0.MPSM, 2));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_mdio_c45_write(c.k_ra8_rmac_port_0, 0x07, 0x03, 0x1234, 0xABCD));

    var v: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_mdio_c45_read(c.k_ra8_rmac_port_0, 0x07, 0x03, 0x1234, &v));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_rmac_mdio_c45_read(c.k_ra8_rmac_port_0, 0, 0, 0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_mdio_c45_write(c.k_ra8_rmac_port_count, 0, 0, 0, 0));
}

test "rmac mdio drain + post-wait timeout legs (c22 + c45 stages)" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const mpsm: *volatile u32 = &@as(*volatile c.r_rmac_regs_t, @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0))).MPSM;

    // Wait-loop 0: c22 write's pre-issue drain times out.
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(mpsm, 0));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_rmac_mdio_c22_write(c.k_ra8_rmac_port_0, 0x1F, 0x1A, 0xBEEF));

    // Wait-loop 1: c22 write's post-issue PSME wait times out.
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(mpsm, 1));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_rmac_mdio_c22_write(c.k_ra8_rmac_port_0, 0x1F, 0x1A, 0xBEEF));

    // Wait-loop 2: c45 read's data-phase drain times out.
    var v: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(mpsm, 2));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_rmac_mdio_c45_read(c.k_ra8_rmac_port_0, 0x07, 0x03, 0x1234, &v));

    // Wait-loop 3: c45 write's data-phase post-issue wait times out.
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(mpsm, 3));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_rmac_mdio_c45_write(c.k_ra8_rmac_port_0, 0x07, 0x03, 0x1234, 0xABCD));
}

test "rmac phy reset happy" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    primeMdio(c.k_ra8_rmac_port_0, 0x0000);
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&rmac0.MPSM, 2));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_reset(c.k_ra8_rmac_port_0, 5));
}

test "rmac phy reset bad args" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_phy_reset(c.k_ra8_rmac_port_count, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_phy_reset(c.k_ra8_rmac_port_0, 32));
}

test "rmac phy set_advertise" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    primeMdio(c.k_ra8_rmac_port_0, 0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_rmac_phy_set_advertise(
            c.k_ra8_rmac_port_0,
            7,
            c.k_ra8_rmac_phy_advert_100_fd | c.k_ra8_rmac_phy_advert_10_fd,
        ),
    );
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));
    const prd: u16 = @intCast((rmac0.MPSM >> 16) & 0xFFFF);
    try std.testing.expect((prd & c.k_ra8_rmac_phy_advert_100_fd) != 0);
    try std.testing.expect((prd & c.k_ra8_rmac_phy_advert_10_fd) != 0);
    try std.testing.expect((prd & 0x0001) != 0); // selector
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_phy_set_advertise(c.k_ra8_rmac_port_0, 32, 0));
}

test "rmac phy auto_neg_start" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    primeMdio(c.k_ra8_rmac_port_0, 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_auto_neg_start(c.k_ra8_rmac_port_0, 1));
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));
    const prd: u16 = @intCast((rmac0.MPSM >> 16) & 0xFFFF);
    try std.testing.expect((prd & 0x1000) != 0); // AN_ENABLE
    try std.testing.expect((prd & 0x0200) != 0); // AN_RESTART
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_phy_auto_neg_start(c.k_ra8_rmac_port_count, 0));
}

test "rmac phy auto_neg_wait MPSM transaction shape" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    primeMdio(c.k_ra8_rmac_port_0, 0);
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&rmac0.MPSM, 2));
    var link = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    const r = c.ra8_rmac_phy_auto_neg_wait(c.k_ra8_rmac_port_0, 0, 1, &link);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, r);
    try std.testing.expect(!link.up);
    const mpsm = rmac0.MPSM;
    try std.testing.expectEqual(@as(u32, 1), mpsm & 0x1); // PSME
    try std.testing.expectEqual(@as(u32, 1), (mpsm >> 8) & 0x1F); // PRA = BMSR
}

test "rmac phy auto_neg_wait timeout" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&rmac0.MPSM, 2));
    var link: c.ra8_rmac_phy_link_t = .{
        .up = true,
        .speed = c.k_ra8_rmac_phy_speed_100_fd,
    };
    const r = c.ra8_rmac_phy_auto_neg_wait(c.k_ra8_rmac_port_0, 1, 1, &link);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, r);
    try std.testing.expect(!link.up);
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_unknown, link.speed);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_rmac_phy_auto_neg_wait(c.k_ra8_rmac_port_0, 0, 0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_phy_auto_neg_wait(c.k_ra8_rmac_port_count, 0, 0, &link));
}

test "rmac phy link_status" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    primeMdio(c.k_ra8_rmac_port_0, 0);
    var link: c.ra8_rmac_phy_link_t = .{
        .up = true,
        .speed = c.k_ra8_rmac_phy_speed_100_fd,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status(c.k_ra8_rmac_port_0, 3, &link));
    try std.testing.expect(!link.up);
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_unknown, link.speed);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_rmac_phy_link_status(c.k_ra8_rmac_port_0, 0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_phy_link_status(c.k_ra8_rmac_port_0, 32, &link));
}

// MC/DC:
// Decision A: `internal_phy_args_ok`: `internal_port_ok(port) && (phy_addr <= 31)`
// N+1 = 3: V1=(0,5)->T, V2=(COUNT,5)->F, V3=(0,32)->F.
// Decision B: `ra8_rmac_phy_link_status`: `if (out_link->up && ((bmsr & an_done) != 0U))`
// Fake MDIO returns 0 -> V1 (C1=F short-circuit).
test "rmac MC/DC: phy_args_ok + link_status decisions" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    primeMdio(c.k_ra8_rmac_port_0, 0);
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&rmac0.MPSM, 2));
    var link: c.ra8_rmac_phy_link_t = .{
        .up = true,
        .speed = c.k_ra8_rmac_phy_speed_100_fd,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status(c.k_ra8_rmac_port_0, 5, &link));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_phy_link_status(c.k_ra8_rmac_port_count, 5, &link));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_phy_link_status(c.k_ra8_rmac_port_0, 32, &link));
    link = .{ .up = true, .speed = c.k_ra8_rmac_phy_speed_100_fd };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status(c.k_ra8_rmac_port_0, 3, &link));
    try std.testing.expect(!link.up);
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_unknown, link.speed);
}

// MC/DC:
// Two sequential 1-condition decisions in internal_calc_psmcs:
// D1: `if (eswclk_hz == 0U)` -> clamped PSMCS=127.
// D2: `if (mdc_hz == 0U)` -> clamped PSMCS=127 (unreachable from public API).
test "rmac MC/DC: psmcs clamp on zero clock inputs" {
    prep();
    const psmcs_shift: u5 = 16;
    const psmcs_mask: u32 = 0x7F;
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));

    // V1: eswclk=125M, mdc=1M -> PSMCS = (125M/1M/2)-1 = 61.
    var cfg = defaultCfg();
    cfg.eswclk_hz = k_rmac_mdio_cfg_eswclk_hz;
    cfg.mdc_hz = k_rmac_mdio_cfg_mdc_hz;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    var psmcs_read = (rmac0.MPIC >> psmcs_shift) & psmcs_mask;
    try std.testing.expectEqual(@as(u32, 61), psmcs_read);

    // V2: eswclk=0 -> D1=T -> PSMCS clamps to max (0x7F).
    prep();
    cfg = defaultCfg();
    cfg.eswclk_hz = 0;
    cfg.mdc_hz = k_rmac_mdio_cfg_mdc_hz;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    psmcs_read = (rmac0.MPIC >> psmcs_shift) & psmcs_mask;
    try std.testing.expectEqual(@as(u32, 0x7F), psmcs_read);
}

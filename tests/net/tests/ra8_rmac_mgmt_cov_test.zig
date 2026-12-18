//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-focused unit tests for ra8_rmac_mgmt host-reachable legs.

const std = @import("std");
const c = @import("net_test_compat");

const k_t_mon0_irq_all: u32 = 0x00001FFF;
const k_t_mon1_irq_all: u32 = 0x0000000F;
const k_t_mon2_irq_all: u32 = 0x00000007;
const k_t_err_irq_pattern: u32 = 0xCAFEBABE;

const k_test_phy_addr: u8 = 1;
const k_test_cap_wrap_ms: u32 = 0x40000000;

const k_test_bmcr_reset: u16 = 0x8000;
const k_test_bmsr_ready: u16 = 0x0024;
const k_test_anlpar_100_fd: u16 = 0x0100;

const k_test_mdio_response_capacity: usize = 4;

var s_mdio_responses: [k_test_mdio_response_capacity]u16 = @splat(0);
var s_mdio_response_count: u8 = 0;
var s_mdio_response_index: u8 = 0;
var s_mdio_response_repeat: bool = false;

fn scriptedMdioReadComplete(reg: ?*const volatile anyopaque, iter: u32) callconv(.c) void {
    const mpsm: *volatile u32 = &@as(*volatile c.r_rmac_regs_t, @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0))).MPSM;
    if (reg != @as(?*const volatile anyopaque, @ptrCast(mpsm))) return;
    if (iter != 0) return;

    const current = mpsm.*;
    if ((current & @as(u32, c.k_ra8_rmac_mpsm_psme)) == 0) return;

    const op = (current >> @intCast(c.k_ra8_rmac_shift_mpsm_pop)) & @as(u32, c.k_ra8_rmac_mask_mpsm_op);
    if (op != @as(u32, c.k_ra8_rmac_mdio_op_c22_read)) return;

    if (s_mdio_response_count == 0) return;
    if (s_mdio_response_index >= s_mdio_response_count) {
        if (!s_mdio_response_repeat) return;
        s_mdio_response_index = s_mdio_response_count - 1;
    }

    const response = s_mdio_responses[s_mdio_response_index];
    const retained = current & ~(@as(u32, c.k_ra8_rmac_mask_mpsm_data) << @intCast(c.k_ra8_rmac_shift_mpsm_prd));
    mpsm.* = retained | (@as(u32, response) << @intCast(c.k_ra8_rmac_shift_mpsm_prd));
    mpsm.* &= ~@as(u32, c.k_ra8_rmac_mpsm_psme);

    if (s_mdio_response_index < s_mdio_response_count - 1) {
        s_mdio_response_index += 1;
    } else if (!s_mdio_response_repeat) {
        s_mdio_response_index = s_mdio_response_count;
    }
}

fn installMdioResponses(values: []const u16, repeat_last: bool) !void {
    try std.testing.expect(values.len <= k_test_mdio_response_capacity);
    for (values, 0..) |v, i| {
        s_mdio_responses[i] = v;
    }
    s_mdio_response_count = @intCast(values.len);
    s_mdio_response_index = 0;
    s_mdio_response_repeat = repeat_last;
    c.ra8_fake_mmio_set_wait_hook(scriptedMdioReadComplete);
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    s_mdio_response_count = 0;
    s_mdio_response_index = 0;
    s_mdio_response_repeat = false;
    _ = c.ra8_mstp_init();
}

fn defaultCfg() c.ra8_rmac_config_t {
    var cfg = std.mem.zeroes(c.ra8_rmac_config_t);
    cfg.rx_filter = c.k_ra8_rmac_mrafc_unicast_match;
    cfg.err_irq_enable = k_t_err_irq_pattern;
    cfg.mon0_irq_enable = k_t_mon0_irq_all;
    cfg.mon1_irq_enable = k_t_mon1_irq_all;
    cfg.mon2_irq_enable = k_t_mon2_irq_all;
    cfg.phy_interface = c.k_ra8_rmac_pis_gmii;
    cfg.link_speed = c.k_ra8_rmac_lsc_1000mbit;
    cfg.duplex = c.k_ra8_rmac_duplex_full;
    return cfg;
}

test "rmac_get_status rejects out-of-range port" {
    prep();
    var snap = std.mem.zeroes(c.ra8_rmac_status_t);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_get_status(c.k_ra8_rmac_port_count, &snap));
}

test "rmac_clear_status rejects out-of-range port" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_rmac_clear_status(c.k_ra8_rmac_port_count, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF),
    );
}

test "rmac_phy_auto_neg_wait clamps wrapped poll budget to 1" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));

    var link = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    const r = c.ra8_rmac_phy_auto_neg_wait(c.k_ra8_rmac_port_0, k_test_phy_addr, k_test_cap_wrap_ms, &link);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, r);
    try std.testing.expect(!link.up);
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_unknown, link.speed);
}

test "rmac_phy_reset surfaces the BMCR write- and read-error legs" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const mpsm: *volatile u32 = &@as(*volatile c.r_rmac_regs_t, @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0))).MPSM;

    // Write leg: BMCR write's drain (wait-loop 0) times out.
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(mpsm, 0));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_rmac_phy_reset(c.k_ra8_rmac_port_0, k_test_phy_addr));

    // Read leg: write completes (loops 0-1), first BMCR read's drain (wait-loop 2) times out.
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(mpsm, 2));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_rmac_phy_reset(c.k_ra8_rmac_port_0, k_test_phy_addr));
}

test "rmac_phy_reset times out while BMCR.RESET remains asserted" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    try installMdioResponses(&.{k_test_bmcr_reset}, true);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_rmac_phy_reset(c.k_ra8_rmac_port_0, k_test_phy_addr));
}

test "rmac_phy_auto_neg_wait propagates an MDIO read error" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&rmac0.MPSM));
    var link: c.ra8_rmac_phy_link_t = .{
        .up = true,
        .speed = c.k_ra8_rmac_phy_speed_100_fd,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_rmac_phy_auto_neg_wait(c.k_ra8_rmac_port_0, k_test_phy_addr, 1, &link),
    );
    try std.testing.expect(!link.up);
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_unknown, link.speed);
}

test "rmac_phy_auto_neg_wait decodes scripted BMSR and ANLPAR" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    try installMdioResponses(&.{ k_test_bmsr_ready, k_test_anlpar_100_fd }, false);
    var link = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_rmac_phy_auto_neg_wait(c.k_ra8_rmac_port_0, k_test_phy_addr, 1, &link),
    );
    try std.testing.expect(link.up);
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_100_fd, link.speed);
}

test "rmac_phy_auto_neg_wait propagates the ANLPAR MDIO error" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    try installMdioResponses(&.{k_test_bmsr_ready}, false);
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(&rmac0.MPSM, 2));
    var link = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_rmac_phy_auto_neg_wait(c.k_ra8_rmac_port_0, k_test_phy_addr, 1, &link),
    );
}

test "rmac_phy_link_status propagates an MDIO read error" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&rmac0.MPSM));
    var link: c.ra8_rmac_phy_link_t = .{
        .up = true,
        .speed = c.k_ra8_rmac_phy_speed_100_fd,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_rmac_phy_link_status(c.k_ra8_rmac_port_0, k_test_phy_addr, &link),
    );
    try std.testing.expect(!link.up);
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_unknown, link.speed);
}

// MC/DC:
// For `libs/ra8_hal/src/internal/rmac_phy.zig@linkStatus`, ready BMSR supplies
// C1=T,C2=T for `link_up && an_done`.
test "rmac_phy_link_status decodes scripted BMSR and ANLPAR" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    try installMdioResponses(&.{ k_test_bmsr_ready, k_test_anlpar_100_fd }, false);
    var link = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status(c.k_ra8_rmac_port_0, k_test_phy_addr, &link));
    try std.testing.expect(link.up);
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_100_fd, link.speed);
}

test "rmac_phy_link_status propagates the ANLPAR MDIO error" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(c.k_ra8_rmac_port_0, &cfg));
    try installMdioResponses(&.{k_test_bmsr_ready}, false);
    const rmac0: *volatile c.r_rmac_regs_t = @ptrCast(c.ra8_rmac(c.k_ra8_rmac_port_0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(&rmac0.MPSM, 2));
    var link = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_rmac_phy_link_status(c.k_ra8_rmac_port_0, k_test_phy_addr, &link),
    );
    try std.testing.expect(link.up);
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_unknown, link.speed);
}

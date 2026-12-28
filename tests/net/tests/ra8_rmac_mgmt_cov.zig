//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-focused unit tests for ra8_rmac_mgmt host-reachable legs.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_regs = @import("ra8_regs");
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;
const rmac_regs = ra8_regs.rmac;

const RmacStatus = extern struct {
    err_status: u32 = 0,
    mon_status: [3]u32 = @splat(0),
    phy_monitor: u32 = 0,
    mrmac0: u32 = 0,
    mrmac1: u32 = 0,
};

const RmacPhyLink = extern struct {
    up: bool = false,
    speed: u8 = 0,
};

const t_mon0_irq_all: u32 = 0x00001FFF;
const t_mon1_irq_all: u32 = 0x0000000F;
const t_mon2_irq_all: u32 = 0x00000007;
const t_err_irq_pattern: u32 = 0xCAFEBABE;

const test_phy_addr: u8 = 1;
const test_cap_wrap_ms: u32 = 0x40000000;

const test_bmcr_reset: u16 = 0x8000;
const test_bmsr_ready: u16 = 0x0024;
const test_anlpar_100_fd: u16 = 0x0100;

const test_mdio_response_capacity: usize = 4;

var mdio_responses: [test_mdio_response_capacity]u16 = @splat(0);
var mdio_response_count: u8 = 0;
var mdio_response_index: u8 = 0;
var mdio_response_repeat: bool = false;

fn scriptedMdioReadComplete(reg: ?*const volatile anyopaque, iter: u32) void {
    const mpsm: *volatile u32 = &@as(*volatile rmac_regs.RRmacRegs, @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0))).MPSM;
    if (reg != @as(?*const volatile anyopaque, @ptrCast(mpsm))) return;
    if (iter != 0) return;

    const current = mpsm.*;
    if ((current & @as(u32, rmac_regs.ra8_rmac_mpsm_psme)) == 0) return;

    const op = (current >> @intCast(rmac_regs.ra8_rmac_shift_mpsm_pop)) & @as(u32, rmac_regs.ra8_rmac_mask_mpsm_op);
    if (op != @as(u32, rmac_regs.ra8_rmac_mdio_op_c22_read)) return;

    if (mdio_response_count == 0) return;
    if (mdio_response_index >= mdio_response_count) {
        if (!mdio_response_repeat) return;
        mdio_response_index = mdio_response_count - 1;
    }

    const response = mdio_responses[mdio_response_index];
    const retained = current & ~(@as(u32, rmac_regs.ra8_rmac_mask_mpsm_data) << @intCast(rmac_regs.ra8_rmac_shift_mpsm_prd));
    mpsm.* = retained | (@as(u32, response) << @intCast(rmac_regs.ra8_rmac_shift_mpsm_prd));
    mpsm.* &= ~@as(u32, rmac_regs.ra8_rmac_mpsm_psme);

    if (mdio_response_index < mdio_response_count - 1) {
        mdio_response_index += 1;
    } else if (!mdio_response_repeat) {
        mdio_response_index = mdio_response_count;
    }
}

fn installMdioResponses(values: []const u16, repeat_last: bool) !void {
    try std.testing.expect(values.len <= test_mdio_response_capacity);
    for (values, 0..) |v, i| {
        mdio_responses[i] = v;
    }
    mdio_response_count = @intCast(values.len);
    mdio_response_index = 0;
    mdio_response_repeat = repeat_last;
    mocks.ra8_fake_mmio_set_wait_hook(scriptedMdioReadComplete);
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    mdio_response_count = 0;
    mdio_response_index = 0;
    mdio_response_repeat = false;
    _ = hal.abi.ra8_mstp_init();
}

fn defaultCfg() hal.eth.RmacConfig {
    var cfg: hal.eth.RmacConfig = std.mem.zeroInit(hal.eth.RmacConfig, .{});
    cfg.rx_filter = rmac_regs.ra8_rmac_mrafc_unicast_match;
    cfg.err_irq_enable = t_err_irq_pattern;
    cfg.mon0_irq_enable = t_mon0_irq_all;
    cfg.mon1_irq_enable = t_mon1_irq_all;
    cfg.mon2_irq_enable = t_mon2_irq_all;
    cfg.phy_interface = rmac_regs.ra8_rmac_pis_gmii;
    cfg.link_speed = rmac_regs.ra8_rmac_lsc_1000mbit;
    cfg.duplex = rmac_regs.ra8_rmac_duplex_full;
    return cfg;
}

test "rmac_get_status rejects out-of-range port" {
    prep();
    var snap: RmacStatus = .{};
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rmac_get_status(rmac_regs.ra8_rmac_port_count, &snap));
}

test "rmac_clear_status rejects out-of-range port" {
    prep();
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_rmac_clear_status(rmac_regs.ra8_rmac_port_count, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF),
    );
}

test "rmac_phy_auto_neg_wait clamps wrapped poll budget to 1" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));

    var link: RmacPhyLink = .{};
    const r = hal.abi.ra8_rmac_phy_auto_neg_wait(rmac_regs.ra8_rmac_port_0, test_phy_addr, test_cap_wrap_ms, &link);
    try std.testing.expectEqual(fw_err.hw_timeout, r);
    try std.testing.expect(!link.up);
    try std.testing.expectEqual(@as(u8, 0), link.speed);
}

test "rmac_phy_reset surfaces the BMCR write- and read-error legs" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const mpsm: *volatile u32 = &@as(*volatile rmac_regs.RRmacRegs, @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0))).MPSM;

    // Write leg: BMCR write's drain (wait-loop 0) times out.
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_nth_wait(mpsm, 0));
    try std.testing.expectEqual(fw_err.hw_timeout, hal.abi.ra8_rmac_phy_reset(rmac_regs.ra8_rmac_port_0, test_phy_addr));

    // Read leg: write completes (loops 0-1), first BMCR read's drain (wait-loop 2) times out.
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_nth_wait(mpsm, 2));
    try std.testing.expectEqual(fw_err.hw_timeout, hal.abi.ra8_rmac_phy_reset(rmac_regs.ra8_rmac_port_0, test_phy_addr));
}

test "rmac_phy_reset times out while BMCR.RESET remains asserted" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    try installMdioResponses(&.{test_bmcr_reset}, true);
    try std.testing.expectEqual(fw_err.hw_timeout, hal.abi.ra8_rmac_phy_reset(rmac_regs.ra8_rmac_port_0, test_phy_addr));
}

test "rmac_phy_auto_neg_wait propagates an MDIO read error" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));

    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_wait(&rmac0.MPSM));
    var link: RmacPhyLink = .{
        .up = true,
        .speed = @as(u8, 4),
    };
    try std.testing.expectEqual(
        fw_err.hw_timeout,
        hal.abi.ra8_rmac_phy_auto_neg_wait(rmac_regs.ra8_rmac_port_0, test_phy_addr, 1, &link),
    );
    try std.testing.expect(!link.up);
    try std.testing.expectEqual(@as(u8, 0), link.speed);
}

test "rmac_phy_auto_neg_wait decodes scripted BMSR and ANLPAR" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    try installMdioResponses(&.{ test_bmsr_ready, test_anlpar_100_fd }, false);
    var link: RmacPhyLink = .{};
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_rmac_phy_auto_neg_wait(rmac_regs.ra8_rmac_port_0, test_phy_addr, 1, &link),
    );
    try std.testing.expect(link.up);
    try std.testing.expectEqual(@as(u8, 4), link.speed);
}

test "rmac_phy_auto_neg_wait propagates the ANLPAR MDIO error" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    try installMdioResponses(&.{test_bmsr_ready}, false);
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_nth_wait(&rmac0.MPSM, 2));
    var link: RmacPhyLink = .{};
    try std.testing.expectEqual(
        fw_err.hw_timeout,
        hal.abi.ra8_rmac_phy_auto_neg_wait(rmac_regs.ra8_rmac_port_0, test_phy_addr, 1, &link),
    );
}

test "rmac_phy_link_status propagates an MDIO read error" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));

    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_wait(&rmac0.MPSM));
    var link: RmacPhyLink = .{
        .up = true,
        .speed = @as(u8, 4),
    };
    try std.testing.expectEqual(
        fw_err.hw_timeout,
        hal.abi.ra8_rmac_phy_link_status(rmac_regs.ra8_rmac_port_0, test_phy_addr, &link),
    );
    try std.testing.expect(!link.up);
    try std.testing.expectEqual(@as(u8, 0), link.speed);
}

// MC/DC:
// For `libs/hal/ra8_hal/src/internal/rmac_phy.zig@linkStatus`, ready BMSR supplies
// C1=T,C2=T for `link_up && an_done`.
test "rmac_phy_link_status decodes scripted BMSR and ANLPAR" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    try installMdioResponses(&.{ test_bmsr_ready, test_anlpar_100_fd }, false);
    var link: RmacPhyLink = .{};
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_phy_link_status(rmac_regs.ra8_rmac_port_0, test_phy_addr, &link));
    try std.testing.expect(link.up);
    try std.testing.expectEqual(@as(u8, 4), link.speed);
}

test "rmac_phy_link_status propagates the ANLPAR MDIO error" {
    prep();
    const cfg = defaultCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rmac_init(rmac_regs.ra8_rmac_port_0, &cfg));
    try installMdioResponses(&.{test_bmsr_ready}, false);
    const rmac0: *volatile rmac_regs.RRmacRegs = @ptrCast(rmac_regs.ra8_rmac(rmac_regs.ra8_rmac_port_0));
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_nth_wait(&rmac0.MPSM, 2));
    var link: RmacPhyLink = .{};
    try std.testing.expectEqual(
        fw_err.hw_timeout,
        hal.abi.ra8_rmac_phy_link_status(rmac_regs.ra8_rmac_port_0, test_phy_addr, &link),
    );
    try std.testing.expect(link.up);
    try std.testing.expectEqual(@as(u8, 0), link.speed);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_ether_phy (generic MDIO PHY driver).

const std = @import("std");
const fw_core = @import("fw_core");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const phy_reset_wait_us: u16 = 100;
const phy_reg_link_partner: u8 = 5;
const phy_ability_100_full: u16 = 0x0100;
const phy_bmcr_reset: u16 = 0x8000;

const test_phy_addr: u8 = 1;
const test_reg_count: u8 = 32;
const test_phy_addr_high: u8 = 31;

const TestIoState = struct {
    regs: [test_reg_count]u16 = @splat(0),
    reset_reads_remaining: u16 = 0,
    fail_next_read: u8 = 0,
    fail_next_write: u8 = 0,
};

var state_io: TestIoState = .{};

fn busRead(ctx: ?*anyopaque, phy: u8, reg: u8, out: ?*u16) callconv(.c) fw_core.err.Err {
    _ = phy;
    const st: *TestIoState = @ptrCast(@alignCast(ctx.?));
    if (st.fail_next_read != 0) {
        st.fail_next_read = 0;
        return fw_core.err.hw_error;
    }
    if (reg >= test_reg_count) {
        return fw_core.err.invalid_arg;
    }
    if (reg == 0) {
        if (st.reset_reads_remaining > 0) {
            st.reset_reads_remaining -= 1;
        } else {
            st.regs[0] &= ~phy_bmcr_reset;
        }
    }
    out.?.* = st.regs[reg];
    return fw_core.err.ok;
}

fn busWrite(ctx: ?*anyopaque, phy: u8, reg: u8, data: u16) callconv(.c) fw_core.err.Err {
    _ = phy;
    const st: *TestIoState = @ptrCast(@alignCast(ctx.?));
    if (st.fail_next_write != 0) {
        st.fail_next_write = 0;
        return fw_core.err.hw_error;
    }
    if (reg >= test_reg_count) {
        return fw_core.err.invalid_arg;
    }
    st.regs[reg] = data;
    return fw_core.err.ok;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.direct.ra8_ether_phy_close();
    state_io = .{ .reset_reads_remaining = 1 };
}

fn makeCfg() ht.Ra8EtherPhyCfg {
    return .{
        .io = .{
            .read = busRead,
            .write = busWrite,
            .ctx = &state_io,
        },
        .phy_address = test_phy_addr,
        .mii_type = ht.ra8_ether_phy_rmii,
        .reset_wait_us = phy_reset_wait_us,
    };
}

test "open rejects NULL cfg + NULL callbacks" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ether_phy_open(null));
    var cfg = makeCfg();
    cfg.io.read = null;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ether_phy_open(&cfg));
    cfg = makeCfg();
    cfg.io.write = null;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ether_phy_open(&cfg));
}

test "open rejects out-of-range PHY address" {
    prep();
    var cfg = makeCfg();
    cfg.phy_address = test_phy_addr_high + 1;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ether_phy_open(&cfg));
}

test "open / re-open / close" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_open(&cfg));
    try std.testing.expectEqual(fw_core.err.exists, hal.direct.ra8_ether_phy_open(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_close());
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_ether_phy_close());
}

test "mdio read / write round-trip" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_open(&cfg));

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ether_phy_mdio_write(test_reg_count, 0xABCD));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_mdio_write(5, 0xBEEF));

    var v: u16 = 0;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ether_phy_mdio_read(5, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_ether_phy_mdio_read(test_reg_count, &v));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_mdio_read(5, &v));
    try std.testing.expectEqual(@as(u16, 0xBEEF), v);
}

test "link_status_get reflects BMSR + LPA" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_open(&cfg));

    state_io.regs[1] = 0x0004 | 0x0020;
    state_io.regs[phy_reg_link_partner] = phy_ability_100_full;

    var link: ht.Ra8EtherPhyLink = .{};
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_ether_phy_link_status_get(null));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_link_status_get(&link));
    try std.testing.expectEqual(@as(u8, 1), link.link_up);
    try std.testing.expectEqual(@as(u8, 1), link.auto_neg_done);
    try std.testing.expectEqual(ht.ra8_ether_phy_speed_100f, link.speed);
}

test "auto_negotiate_start writes BMCR" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_open(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_auto_negotiate_start());
    try std.testing.expectEqual(@as(u16, 0x1200), state_io.regs[0]);
}

test "ops fail with not_initialized when closed" {
    prep();
    var v: u16 = 0;
    try std.testing.expectEqual(fw_core.err.not_initialized, hal.direct.ra8_ether_phy_mdio_read(0, &v));
    try std.testing.expectEqual(fw_core.err.not_initialized, hal.direct.ra8_ether_phy_mdio_write(0, 0));
    try std.testing.expectEqual(fw_core.err.not_initialized, hal.direct.ra8_ether_phy_auto_negotiate_start());
    var link: ht.Ra8EtherPhyLink = .{};
    try std.testing.expectEqual(fw_core.err.not_initialized, hal.direct.ra8_ether_phy_link_status_get(&link));
}

test "ra8_ether_phy_link_status_get MC/DC: link_up && auto_neg_done" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_open(&cfg));

    var link: ht.Ra8EtherPhyLink = .{};

    // V1: BMSR=0 -> link_up=0 -> C1=F, decision F. Speed stays no_link.
    state_io.regs[1] = 0x0000;
    state_io.regs[phy_reg_link_partner] = phy_ability_100_full;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_link_status_get(&link));
    try std.testing.expectEqual(@as(u8, 0), link.link_up);
    try std.testing.expectEqual(@as(u8, 0), link.auto_neg_done);
    try std.testing.expectEqual(ht.ra8_ether_phy_speed_no_link, link.speed);

    // V2: BMSR=link_up only (no an_complete) -> C1=T, C2=F. Decision F.
    state_io.regs[1] = 0x0004;
    state_io.regs[phy_reg_link_partner] = phy_ability_100_full;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_link_status_get(&link));
    try std.testing.expectEqual(@as(u8, 1), link.link_up);
    try std.testing.expectEqual(@as(u8, 0), link.auto_neg_done);
    try std.testing.expectEqual(ht.ra8_ether_phy_speed_no_link, link.speed);

    // V3: BMSR=link_up | an_complete -> C1=T, C2=T. Decision T. LPA read.
    state_io.regs[1] = 0x0004 | 0x0020;
    state_io.regs[phy_reg_link_partner] = phy_ability_100_full;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_link_status_get(&link));
    try std.testing.expectEqual(@as(u8, 1), link.link_up);
    try std.testing.expectEqual(@as(u8, 1), link.auto_neg_done);
    try std.testing.expectEqual(ht.ra8_ether_phy_speed_100f, link.speed);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_ether_phy.c (generic MDIO PHY driver).

const std = @import("std");
const c = @import("hal_part1_compat");

const k_phy_reset_wait_us: u16 = 100;
const k_phy_reg_link_partner: u8 = 5;
const k_phy_ability_100_full: u16 = 0x0100;
const k_phy_bmcr_reset: u16 = 0x8000;

const k_test_phy_addr: u8 = 1;
const k_test_reg_count: u8 = 32;
const k_test_phy_addr_high: u8 = 31;

const TestIoState = struct {
    regs: [k_test_reg_count]u16 = @splat(0),
    reset_reads_remaining: u16 = 0,
    fail_next_read: u8 = 0,
    fail_next_write: u8 = 0,
};

var s_io: TestIoState = .{};

fn busRead(ctx: ?*anyopaque, phy: u8, reg: u8, out: [*c]u16) callconv(.c) c.ra8_err_t {
    _ = phy;
    const st: *TestIoState = @ptrCast(@alignCast(ctx.?));
    if (st.fail_next_read != 0) {
        st.fail_next_read = 0;
        return c.k_ra8_err_hw_error;
    }
    if (reg >= k_test_reg_count) {
        return c.k_ra8_err_invalid_arg;
    }
    if (reg == 0) {
        if (st.reset_reads_remaining > 0) {
            st.reset_reads_remaining -= 1;
        } else {
            st.regs[0] &= ~k_phy_bmcr_reset;
        }
    }
    out.* = st.regs[reg];
    return c.k_ra8_ok;
}

fn busWrite(ctx: ?*anyopaque, phy: u8, reg: u8, data: u16) callconv(.c) c.ra8_err_t {
    _ = phy;
    const st: *TestIoState = @ptrCast(@alignCast(ctx.?));
    if (st.fail_next_write != 0) {
        st.fail_next_write = 0;
        return c.k_ra8_err_hw_error;
    }
    if (reg >= k_test_reg_count) {
        return c.k_ra8_err_invalid_arg;
    }
    st.regs[reg] = data;
    return c.k_ra8_ok;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_ether_phy_close();
    s_io = .{ .reset_reads_remaining = 1 };
}

fn makeCfg() c.ra8_ether_phy_cfg_t {
    return .{
        .io = .{
            .read = busRead,
            .write = busWrite,
            .ctx = &s_io,
        },
        .phy_address = k_test_phy_addr,
        .mii_type = c.k_ra8_ether_phy_rmii,
        .reset_wait_us = k_phy_reset_wait_us,
    };
}

test "open rejects NULL cfg + NULL callbacks" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ether_phy_open(null));
    var cfg = makeCfg();
    cfg.io.read = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ether_phy_open(&cfg));
    cfg = makeCfg();
    cfg.io.write = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ether_phy_open(&cfg));
}

test "open rejects out-of-range PHY address" {
    prep();
    var cfg = makeCfg();
    cfg.phy_address = k_test_phy_addr_high + 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ether_phy_open(&cfg));
}

test "open / re-open / close" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_ether_phy_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_close());
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_ether_phy_close());
}

test "mdio read / write round-trip" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_open(&cfg));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ether_phy_mdio_write(k_test_reg_count, 0xABCD));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_mdio_write(5, 0xBEEF));

    var v: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ether_phy_mdio_read(5, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ether_phy_mdio_read(k_test_reg_count, &v));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_mdio_read(5, &v));
    try std.testing.expectEqual(@as(u16, 0xBEEF), v);
}

test "link_status_get reflects BMSR + LPA" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_open(&cfg));

    s_io.regs[1] = 0x0004 | 0x0020;
    s_io.regs[k_phy_reg_link_partner] = k_phy_ability_100_full;

    var link: c.ra8_ether_phy_link_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ether_phy_link_status_get(null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_link_status_get(&link));
    try std.testing.expectEqual(@as(u8, 1), link.link_up);
    try std.testing.expectEqual(@as(u8, 1), link.auto_neg_done);
    try std.testing.expectEqual(c.k_ra8_ether_phy_speed_100f, link.speed);
}

test "auto_negotiate_start writes BMCR" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_auto_negotiate_start());
    try std.testing.expectEqual(@as(u16, 0x1200), s_io.regs[0]);
}

test "ops fail with not_initialized when closed" {
    prep();
    var v: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_ether_phy_mdio_read(0, &v));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_ether_phy_mdio_write(0, 0));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_ether_phy_auto_negotiate_start());
    var link: c.ra8_ether_phy_link_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_ether_phy_link_status_get(&link));
}

test "ra8_ether_phy_link_status_get MC/DC: link_up && auto_neg_done" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_open(&cfg));

    var link: c.ra8_ether_phy_link_t = .{};

    // V1: BMSR=0 -> link_up=0 -> C1=F, decision F. Speed stays no_link.
    s_io.regs[1] = 0x0000;
    s_io.regs[k_phy_reg_link_partner] = k_phy_ability_100_full;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_link_status_get(&link));
    try std.testing.expectEqual(@as(u8, 0), link.link_up);
    try std.testing.expectEqual(@as(u8, 0), link.auto_neg_done);
    try std.testing.expectEqual(c.k_ra8_ether_phy_speed_no_link, link.speed);

    // V2: BMSR=link_up only (no an_complete) -> C1=T, C2=F. Decision F.
    s_io.regs[1] = 0x0004;
    s_io.regs[k_phy_reg_link_partner] = k_phy_ability_100_full;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_link_status_get(&link));
    try std.testing.expectEqual(@as(u8, 1), link.link_up);
    try std.testing.expectEqual(@as(u8, 0), link.auto_neg_done);
    try std.testing.expectEqual(c.k_ra8_ether_phy_speed_no_link, link.speed);

    // V3: BMSR=link_up | an_complete -> C1=T, C2=T. Decision T. LPA read.
    s_io.regs[1] = 0x0004 | 0x0020;
    s_io.regs[k_phy_reg_link_partner] = k_phy_ability_100_full;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_link_status_get(&link));
    try std.testing.expectEqual(@as(u8, 1), link.link_up);
    try std.testing.expectEqual(@as(u8, 1), link.auto_neg_done);
    try std.testing.expectEqual(c.k_ra8_ether_phy_speed_100f, link.speed);
}

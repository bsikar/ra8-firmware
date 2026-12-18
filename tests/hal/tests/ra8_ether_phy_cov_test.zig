//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-extension unit tests for ra8_ether_phy.c.

const std = @import("std");
const c = @import("hal_part1_compat");

const k_phy_ability_half_duplex: u16 = 0x0040;
const k_phy_ability_full_duplex: u16 = 0x0080;
const k_phy_reset_wait_us: u16 = 100;
const k_phy_reg_1000base_status: u8 = 5;
const k_phy_bmcr_reset: u16 = 0x8000;

const k_cov_phy_addr: u8 = 2;
const k_cov_reg_count: u8 = 32;
const k_cov_timeout_remaining: u16 = 33;

const TestCovIo = struct {
    regs: [k_cov_reg_count]u16 = @splat(0),
    reset_reads_remaining: u16 = 0,
    fail_next_read: u8 = 0,
    fail_next_write: u8 = 0,
};

var s_cov_io: TestCovIo = .{};

fn covBusRead(ctx: ?*anyopaque, phy: u8, reg: u8, out: [*c]u16) callconv(.c) c.ra8_err_t {
    _ = phy;
    const st: *TestCovIo = @ptrCast(@alignCast(ctx.?));
    if (st.fail_next_read != 0) {
        st.fail_next_read = 0;
        return c.k_ra8_err_hw_error;
    }
    if (reg >= k_cov_reg_count) {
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

fn covBusWrite(ctx: ?*anyopaque, phy: u8, reg: u8, data: u16) callconv(.c) c.ra8_err_t {
    _ = phy;
    const st: *TestCovIo = @ptrCast(@alignCast(ctx.?));
    if (st.fail_next_write != 0) {
        st.fail_next_write = 0;
        return c.k_ra8_err_hw_error;
    }
    if (reg >= k_cov_reg_count) {
        return c.k_ra8_err_invalid_arg;
    }
    st.regs[reg] = data;
    return c.k_ra8_ok;
}

fn covPrep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_ether_phy_close();
    s_cov_io = .{ .reset_reads_remaining = 1 };
}

fn covMakeCfg() c.ra8_ether_phy_cfg_t {
    return .{
        .io = .{
            .read = covBusRead,
            .write = covBusWrite,
            .ctx = &s_cov_io,
        },
        .phy_address = k_cov_phy_addr,
        .mii_type = c.k_ra8_ether_phy_rmii,
        .reset_wait_us = k_phy_reset_wait_us,
    };
}

test "open: BMCR write failure propagates and rolls back opened flag" {
    covPrep();
    const cfg = covMakeCfg();

    s_cov_io.fail_next_write = 1;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_ether_phy_open(&cfg));

    s_cov_io.reset_reads_remaining = 1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_close());
}

test "open: BMCR poll read failure propagates and rolls back opened flag" {
    covPrep();
    const cfg = covMakeCfg();

    s_cov_io.fail_next_read = 1;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_ether_phy_open(&cfg));

    s_cov_io.reset_reads_remaining = 1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_close());
}

test "open: reset-poll timeout returns k_ra8_err_hw_timeout" {
    covPrep();
    const cfg = covMakeCfg();

    s_cov_io.reset_reads_remaining = k_cov_timeout_remaining;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_ether_phy_open(&cfg));

    s_cov_io.reset_reads_remaining = 1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_close());
}

test "link_status_get: BMSR read failure propagates error" {
    covPrep();
    const cfg = covMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_open(&cfg));

    s_cov_io.fail_next_read = 1;
    var link: c.ra8_ether_phy_link_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_ether_phy_link_status_get(&link));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_close());
}

test "link_status_get: LPA 100half resolves speed to k_ra8_ether_phy_speed_100h" {
    covPrep();
    const cfg = covMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_open(&cfg));

    s_cov_io.regs[1] = 0x0004 | 0x0020;
    s_cov_io.regs[k_phy_reg_1000base_status] = k_phy_ability_full_duplex;

    var link: c.ra8_ether_phy_link_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_link_status_get(&link));
    try std.testing.expectEqual(@as(u8, 1), link.link_up);
    try std.testing.expectEqual(@as(u8, 1), link.auto_neg_done);
    try std.testing.expectEqual(c.k_ra8_ether_phy_speed_100h, link.speed);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_close());
}

test "link_status_get: LPA 10full resolves speed to k_ra8_ether_phy_speed_10f" {
    covPrep();
    const cfg = covMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_open(&cfg));

    s_cov_io.regs[1] = 0x0004 | 0x0020;
    s_cov_io.regs[k_phy_reg_1000base_status] = k_phy_ability_half_duplex;

    var link: c.ra8_ether_phy_link_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_link_status_get(&link));
    try std.testing.expectEqual(@as(u8, 1), link.link_up);
    try std.testing.expectEqual(@as(u8, 1), link.auto_neg_done);
    try std.testing.expectEqual(c.k_ra8_ether_phy_speed_10f, link.speed);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_close());
}

test "link_status_get: LPA 10half resolves speed to k_ra8_ether_phy_speed_10h" {
    covPrep();
    const cfg = covMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_open(&cfg));

    s_cov_io.regs[1] = 0x0004 | 0x0020;
    s_cov_io.regs[k_phy_reg_1000base_status] = 0x0020;

    var link: c.ra8_ether_phy_link_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_link_status_get(&link));
    try std.testing.expectEqual(@as(u8, 1), link.link_up);
    try std.testing.expectEqual(@as(u8, 1), link.auto_neg_done);
    try std.testing.expectEqual(c.k_ra8_ether_phy_speed_10h, link.speed);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ether_phy_close());
}

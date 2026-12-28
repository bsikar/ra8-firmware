//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-extension unit tests for ra8_ether_phy.

const std = @import("std");
const fw_core = @import("fw_core");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const phy_ability_half_duplex: u16 = 0x0040;
const phy_ability_full_duplex: u16 = 0x0080;
const phy_reset_wait_us: u16 = 100;
const phy_reg_1000base_status: u8 = 5;
const phy_bmcr_reset: u16 = 0x8000;

const cov_phy_addr: u8 = 2;
const cov_reg_count: u8 = 32;
const cov_timeout_remaining: u16 = 33;

const TestCovIo = struct {
    regs: [cov_reg_count]u16 = @splat(0),
    reset_reads_remaining: u16 = 0,
    fail_next_read: u8 = 0,
    fail_next_write: u8 = 0,
};

var cov_io: TestCovIo = .{};

fn covBusRead(ctx: ?*anyopaque, phy: u8, reg: u8, out: ?*u16) callconv(.c) fw_core.err.Err {
    _ = phy;
    const st: *TestCovIo = @ptrCast(@alignCast(ctx.?));
    if (st.fail_next_read != 0) {
        st.fail_next_read = 0;
        return fw_core.err.hw_error;
    }
    if (reg >= cov_reg_count) {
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

fn covBusWrite(ctx: ?*anyopaque, phy: u8, reg: u8, data: u16) callconv(.c) fw_core.err.Err {
    _ = phy;
    const st: *TestCovIo = @ptrCast(@alignCast(ctx.?));
    if (st.fail_next_write != 0) {
        st.fail_next_write = 0;
        return fw_core.err.hw_error;
    }
    if (reg >= cov_reg_count) {
        return fw_core.err.invalid_arg;
    }
    st.regs[reg] = data;
    return fw_core.err.ok;
}

fn covPrep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.direct.ra8_ether_phy_close();
    cov_io = .{ .reset_reads_remaining = 1 };
}

fn covMakeCfg() ht.Ra8EtherPhyCfg {
    return .{
        .io = .{
            .read = covBusRead,
            .write = covBusWrite,
            .ctx = &cov_io,
        },
        .phy_address = cov_phy_addr,
        .mii_type = ht.ra8_ether_phy_rmii,
        .reset_wait_us = phy_reset_wait_us,
    };
}

test "open: BMCR write failure propagates and rolls back opened flag" {
    covPrep();
    const cfg = covMakeCfg();

    cov_io.fail_next_write = 1;
    try std.testing.expectEqual(fw_core.err.hw_error, hal.direct.ra8_ether_phy_open(&cfg));

    cov_io.reset_reads_remaining = 1;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_open(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_close());
}

test "open: BMCR poll read failure propagates and rolls back opened flag" {
    covPrep();
    const cfg = covMakeCfg();

    cov_io.fail_next_read = 1;
    try std.testing.expectEqual(fw_core.err.hw_error, hal.direct.ra8_ether_phy_open(&cfg));

    cov_io.reset_reads_remaining = 1;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_open(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_close());
}

test "open: reset-poll timeout returns k_ra8_err_hw_timeout" {
    covPrep();
    const cfg = covMakeCfg();

    cov_io.reset_reads_remaining = cov_timeout_remaining;
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_ether_phy_open(&cfg));

    cov_io.reset_reads_remaining = 1;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_open(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_close());
}

test "link_status_get: BMSR read failure propagates error" {
    covPrep();
    const cfg = covMakeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_open(&cfg));

    cov_io.fail_next_read = 1;
    var link: ht.Ra8EtherPhyLink = .{};
    try std.testing.expectEqual(fw_core.err.hw_error, hal.direct.ra8_ether_phy_link_status_get(&link));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_close());
}

test "link_status_get: LPA 100half resolves speed to k_ra8_ether_phy_speed_100h" {
    covPrep();
    const cfg = covMakeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_open(&cfg));

    cov_io.regs[1] = 0x0004 | 0x0020;
    cov_io.regs[phy_reg_1000base_status] = phy_ability_full_duplex;

    var link: ht.Ra8EtherPhyLink = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_link_status_get(&link));
    try std.testing.expectEqual(@as(u8, 1), link.link_up);
    try std.testing.expectEqual(@as(u8, 1), link.auto_neg_done);
    try std.testing.expectEqual(ht.ra8_ether_phy_speed_100h, link.speed);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_close());
}

test "link_status_get: LPA 10full resolves speed to k_ra8_ether_phy_speed_10f" {
    covPrep();
    const cfg = covMakeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_open(&cfg));

    cov_io.regs[1] = 0x0004 | 0x0020;
    cov_io.regs[phy_reg_1000base_status] = phy_ability_half_duplex;

    var link: ht.Ra8EtherPhyLink = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_link_status_get(&link));
    try std.testing.expectEqual(@as(u8, 1), link.link_up);
    try std.testing.expectEqual(@as(u8, 1), link.auto_neg_done);
    try std.testing.expectEqual(ht.ra8_ether_phy_speed_10f, link.speed);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_close());
}

test "link_status_get: LPA 10half resolves speed to k_ra8_ether_phy_speed_10h" {
    covPrep();
    const cfg = covMakeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_open(&cfg));

    cov_io.regs[1] = 0x0004 | 0x0020;
    cov_io.regs[phy_reg_1000base_status] = 0x0020;

    var link: ht.Ra8EtherPhyLink = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_link_status_get(&link));
    try std.testing.expectEqual(@as(u8, 1), link.link_up);
    try std.testing.expectEqual(@as(u8, 1), link.auto_neg_done);
    try std.testing.expectEqual(ht.ra8_ether_phy_speed_10h, link.speed);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_ether_phy_close());
}

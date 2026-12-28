//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Line-coverage top-up for the RMAC PHY driver (rmac_phy_drv_abi.zig).

const std = @import("std");
const c = @import("net_api").rmac_phy;

const t_bmcr_reset: u16 = 0x8000;
const t_advertise_local: u16 = 0x01E1;
const t_advertise_gbit: u16 = 0x0300;

const test_phy_addr: u8 = 1;
const test_reg_count: usize = 32;

const reg_control: u8 = 0;
const reg_status: u8 = 1;
const reg_an_advert: u8 = 4;
const reg_an_partner: u8 = 5;
const reg_1000t_ctrl: u8 = 9;
const reg_1000t_status: u8 = 10;

const bmsr_link_up: u16 = 0x0004;
const bmsr_an_complete: u16 = 0x0020;
const msr_1000half: u16 = 0x0400;
const lpa_100full: u16 = 0x0100;
const lpa_10full: u16 = 0x0040;
const lpa_10half: u16 = 0x0020;

const TestRmacCovIo = struct {
    regs: [test_reg_count]u16 = @splat(0),
    reset_reads_remaining: u16 = 0,
    read_fail_en: bool = false,
    read_fail_reg: u8 = 0,
    write_fail_en: bool = false,
    write_fail_reg: u8 = 0,
};

var test_io: TestRmacCovIo = .{};

fn busRead(ctx: ?*anyopaque, phy: u8, reg: u8, out: ?*u16) callconv(.c) c.Ra8Err {
    _ = phy;
    const st: *TestRmacCovIo = @ptrCast(@alignCast(ctx.?));
    if (st.read_fail_en and reg == st.read_fail_reg) {
        return c.k_ra8_err_hw_error;
    }
    if (reg == reg_control) {
        if (st.reset_reads_remaining > 0) {
            st.reset_reads_remaining -= 1;
        } else {
            st.regs[reg_control] &= ~t_bmcr_reset;
        }
    }
    out.?.* = st.regs[reg];
    return c.k_ra8_ok;
}

fn busWrite(ctx: ?*anyopaque, phy: u8, reg: u8, data: u16) callconv(.c) c.Ra8Err {
    _ = phy;
    const st: *TestRmacCovIo = @ptrCast(@alignCast(ctx.?));
    if (st.write_fail_en and reg == st.write_fail_reg) {
        return c.k_ra8_err_hw_error;
    }
    st.regs[reg] = data;
    return c.k_ra8_ok;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_rmac_phy_close();
    test_io = .{};
}

fn makeCfg() c.Ra8RmacPhyCfg {
    var cfg: c.Ra8RmacPhyCfg = .{};
    cfg.io.read = busRead;
    cfg.io.write = busWrite;
    cfg.io.ctx = &test_io;
    cfg.lsi_type = c.k_ra8_rmac_phy_lsi_ksz8091rnb;
    cfg.phy_address = test_phy_addr;
    cfg.reset_poll_max = 4;
    cfg.local_advertise = t_advertise_local;
    cfg.gbit_advertise = t_advertise_gbit;
    return cfg;
}

test "open propagates BMCR.RESET write failure" {
    prep();
    test_io.write_fail_en = true;
    test_io.write_fail_reg = reg_control;
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_rmac_phy_open(&cfg));
    // opened rolled back -> re-open must succeed.
    test_io.write_fail_en = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));
}

test "open propagates reset-poll read failure" {
    prep();
    test_io.read_fail_en = true;
    test_io.read_fail_reg = reg_control;
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_rmac_phy_open(&cfg));
}

test "open propagates ANAR write failure" {
    prep();
    test_io.write_fail_en = true;
    test_io.write_fail_reg = reg_an_advert;
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_rmac_phy_open(&cfg));
    // Rollback: re-open must succeed, proving opened==false.
    test_io.write_fail_en = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));
}

test "open propagates 1000T-CTRL write failure" {
    prep();
    test_io.write_fail_en = true;
    test_io.write_fail_reg = reg_1000t_ctrl;
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_rmac_phy_open(&cfg));
}

test "link_status propagates BMSR read failure" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));
    test_io.read_fail_en = true;
    test_io.read_fail_reg = reg_status;
    var lk: c.Ra8RmacPhyLink = .{};
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_rmac_phy_link_status_get(&lk));
}

test "link_status resolves 1000Base-T half-duplex from MSR" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));
    test_io.regs[reg_status] = bmsr_link_up | bmsr_an_complete;
    test_io.regs[reg_1000t_status] = msr_1000half;
    var lk: c.Ra8RmacPhyLink = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(@as(u8, 1), lk.link_up);
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_1000h, lk.speed);
}

test "link_status falls through MSR to LPA 100Base-TX full" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));
    test_io.regs[reg_status] = bmsr_link_up | bmsr_an_complete;
    test_io.regs[reg_1000t_status] = 0x0000;
    test_io.regs[reg_an_partner] = lpa_100full;
    var lk: c.Ra8RmacPhyLink = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_100f, lk.speed);
    try std.testing.expectEqual(lpa_100full, lk.partner_ability);
}

test "link_status resolves LPA 10Base-T full-duplex" {
    prep();
    var cfg = makeCfg();
    cfg.gbit_advertise = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));
    test_io.regs[reg_status] = bmsr_link_up | bmsr_an_complete;
    test_io.regs[reg_an_partner] = lpa_10full;
    var lk: c.Ra8RmacPhyLink = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_10f, lk.speed);
}

test "link_status resolves LPA 10Base-T half-duplex" {
    prep();
    var cfg = makeCfg();
    cfg.gbit_advertise = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));
    test_io.regs[reg_status] = bmsr_link_up | bmsr_an_complete;
    test_io.regs[reg_an_partner] = lpa_10half;
    var lk: c.Ra8RmacPhyLink = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_10h, lk.speed);
}

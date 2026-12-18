//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Line-coverage top-up for the RMAC PHY driver (rmac_phy_drv_abi.zig).

const std = @import("std");
const c = @import("net_test_compat").rmac_phy;

const k_t_bmcr_reset: u16 = 0x8000;
const k_t_advertise_local: u16 = 0x01E1;
const k_t_advertise_gbit: u16 = 0x0300;

const k_test_phy_addr: u8 = 1;
const k_test_reg_count: usize = 32;

const k_reg_control: u8 = 0;
const k_reg_status: u8 = 1;
const k_reg_an_advert: u8 = 4;
const k_reg_an_partner: u8 = 5;
const k_reg_1000t_ctrl: u8 = 9;
const k_reg_1000t_status: u8 = 10;

const k_bmsr_link_up: u16 = 0x0004;
const k_bmsr_an_complete: u16 = 0x0020;
const k_msr_1000half: u16 = 0x0400;
const k_lpa_100full: u16 = 0x0100;
const k_lpa_10full: u16 = 0x0040;
const k_lpa_10half: u16 = 0x0020;

const TestRmacCovIo = struct {
    regs: [k_test_reg_count]u16 = @splat(0),
    reset_reads_remaining: u16 = 0,
    read_fail_en: bool = false,
    read_fail_reg: u8 = 0,
    write_fail_en: bool = false,
    write_fail_reg: u8 = 0,
};

var s_io: TestRmacCovIo = .{};

fn busRead(ctx: ?*anyopaque, phy: u8, reg: u8, out: [*c]u16) callconv(.c) c.ra8_err_t {
    _ = phy;
    const st: *TestRmacCovIo = @ptrCast(@alignCast(ctx.?));
    if (st.read_fail_en and reg == st.read_fail_reg) {
        return c.k_ra8_err_hw_error;
    }
    if (reg == k_reg_control) {
        if (st.reset_reads_remaining > 0) {
            st.reset_reads_remaining -= 1;
        } else {
            st.regs[k_reg_control] &= ~k_t_bmcr_reset;
        }
    }
    out[0] = st.regs[reg];
    return c.k_ra8_ok;
}

fn busWrite(ctx: ?*anyopaque, phy: u8, reg: u8, data: u16) callconv(.c) c.ra8_err_t {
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
    s_io = .{};
}

fn makeCfg() c.ra8_rmac_phy_cfg_t {
    var cfg = std.mem.zeroes(c.ra8_rmac_phy_cfg_t);
    cfg.io.read = busRead;
    cfg.io.write = busWrite;
    cfg.io.ctx = &s_io;
    cfg.lsi_type = c.k_ra8_rmac_phy_lsi_ksz8091rnb;
    cfg.phy_address = k_test_phy_addr;
    cfg.reset_poll_max = 4;
    cfg.local_advertise = k_t_advertise_local;
    cfg.gbit_advertise = k_t_advertise_gbit;
    return cfg;
}

test "open propagates BMCR.RESET write failure" {
    prep();
    s_io.write_fail_en = true;
    s_io.write_fail_reg = k_reg_control;
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_rmac_phy_open(&cfg));
    // opened rolled back -> re-open must succeed.
    s_io.write_fail_en = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));
}

test "open propagates reset-poll read failure" {
    prep();
    s_io.read_fail_en = true;
    s_io.read_fail_reg = k_reg_control;
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_rmac_phy_open(&cfg));
}

test "open propagates ANAR write failure" {
    prep();
    s_io.write_fail_en = true;
    s_io.write_fail_reg = k_reg_an_advert;
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_rmac_phy_open(&cfg));
    // Rollback: re-open must succeed, proving opened==false.
    s_io.write_fail_en = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));
}

test "open propagates 1000T-CTRL write failure" {
    prep();
    s_io.write_fail_en = true;
    s_io.write_fail_reg = k_reg_1000t_ctrl;
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_rmac_phy_open(&cfg));
}

test "link_status propagates BMSR read failure" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));
    s_io.read_fail_en = true;
    s_io.read_fail_reg = k_reg_status;
    var lk = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_rmac_phy_link_status_get(&lk));
}

test "link_status resolves 1000Base-T half-duplex from MSR" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));
    s_io.regs[k_reg_status] = k_bmsr_link_up | k_bmsr_an_complete;
    s_io.regs[k_reg_1000t_status] = k_msr_1000half;
    var lk = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(@as(u8, 1), lk.link_up);
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_1000h, lk.speed);
}

test "link_status falls through MSR to LPA 100Base-TX full" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));
    s_io.regs[k_reg_status] = k_bmsr_link_up | k_bmsr_an_complete;
    s_io.regs[k_reg_1000t_status] = 0x0000;
    s_io.regs[k_reg_an_partner] = k_lpa_100full;
    var lk = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_100f, lk.speed);
    try std.testing.expectEqual(k_lpa_100full, lk.partner_ability);
}

test "link_status resolves LPA 10Base-T full-duplex" {
    prep();
    var cfg = makeCfg();
    cfg.gbit_advertise = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));
    s_io.regs[k_reg_status] = k_bmsr_link_up | k_bmsr_an_complete;
    s_io.regs[k_reg_an_partner] = k_lpa_10full;
    var lk = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_10f, lk.speed);
}

test "link_status resolves LPA 10Base-T half-duplex" {
    prep();
    var cfg = makeCfg();
    cfg.gbit_advertise = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));
    s_io.regs[k_reg_status] = k_bmsr_link_up | k_bmsr_an_complete;
    s_io.regs[k_reg_an_partner] = k_lpa_10half;
    var lk = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_10h, lk.speed);
}

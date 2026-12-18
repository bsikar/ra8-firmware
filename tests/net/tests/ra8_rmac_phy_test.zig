//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the RMAC PHY driver (rmac_phy_drv_abi.zig, RA8FW-765).
//! Exercises PHY management, negotiation, reset, timeout, and link-mode decoding
//! with a deterministic MDIO fixture.

const std = @import("std");
const c = @import("net_test_compat").rmac_phy;
const hal = @import("ra8_hal");

const k_t_reg_lp_ability: u8 = 5;
const k_t_reg_gbit_status: u8 = 10;
const k_t_bmcr_reset: u16 = 0x8000;
const k_t_lpa_100_half: u16 = 0x0080;
const k_t_gbit_1000_full: u16 = 0x0800;
const k_t_advertise_local: u16 = 0x01E1;
const k_t_advertise_gbit: u16 = 0x0300;
const k_t_reset_never_ends: u16 = 0xFFFF;

const k_test_phy_addr: u8 = 1;
const k_test_reg_count: usize = 32;
const k_test_addr_high: u8 = 31;

const TestRmacIo = struct {
    regs: [k_test_reg_count]u16 = @splat(0),
    reset_reads_remaining: u16 = 0,
    fail_next_read: u8 = 0,
    fail_next_write: u8 = 0,
};

var s_io: TestRmacIo = .{};

fn internalBusRead(ctx: ?*anyopaque, phy: u8, reg: u8, out: [*c]u16) callconv(.c) c.ra8_err_t {
    _ = phy;
    const st: *TestRmacIo = @ptrCast(@alignCast(ctx.?));
    if (st.fail_next_read != 0) {
        st.fail_next_read = 0;
        return c.k_ra8_err_hw_error;
    }
    if (reg == 0) {
        if (st.reset_reads_remaining > 0) {
            st.reset_reads_remaining -= 1;
        } else {
            st.regs[0] &= ~k_t_bmcr_reset;
        }
    }
    out[0] = st.regs[reg];
    return c.k_ra8_ok;
}

fn internalBusWrite(ctx: ?*anyopaque, phy: u8, reg: u8, data: u16) callconv(.c) c.ra8_err_t {
    _ = phy;
    const st: *TestRmacIo = @ptrCast(@alignCast(ctx.?));
    if (st.fail_next_write != 0) {
        st.fail_next_write = 0;
        return c.k_ra8_err_hw_error;
    }
    st.regs[reg] = data;
    return c.k_ra8_ok;
}

fn internalPrep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_rmac_phy_close();
    s_io = .{};
    s_io.reset_reads_remaining = 1;
}

fn internalMakeCfg() c.ra8_rmac_phy_cfg_t {
    var cfg = std.mem.zeroes(c.ra8_rmac_phy_cfg_t);
    cfg.io.read = internalBusRead;
    cfg.io.write = internalBusWrite;
    cfg.io.ctx = &s_io;
    cfg.lsi_type = c.k_ra8_rmac_phy_lsi_ksz8091rnb;
    cfg.phy_address = k_test_phy_addr;
    cfg.reset_poll_max = 4;
    cfg.local_advertise = k_t_advertise_local;
    cfg.gbit_advertise = k_t_advertise_gbit;
    return cfg;
}

test "open rejects NULL cfg / callbacks" {
    internalPrep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_rmac_phy_open(null));
    var cfg = internalMakeCfg();
    cfg.io.read = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_rmac_phy_open(&cfg));
    cfg.io.read = internalBusRead;
    cfg.io.write = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_rmac_phy_open(&cfg));
}

test "open rejects bad PHY addr / lsi" {
    internalPrep();
    var cfg = internalMakeCfg();
    cfg.phy_address = k_test_addr_high + 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_phy_open(&cfg));
    cfg = internalMakeCfg();
    cfg.lsi_type = c.k_ra8_rmac_phy_lsi_count;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_phy_open(&cfg));
}

test "open / re-open / close + advertisement written" {
    internalPrep();
    const cfg = internalMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));
    try std.testing.expectEqual(@as(u16, 0x01E1), s_io.regs[4]);
    try std.testing.expectEqual(@as(u16, 0x0300), s_io.regs[9]);
    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_rmac_phy_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_close());
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_rmac_phy_close());
}

test "open returns hw_timeout if BMCR.RESET never clears" {
    internalPrep();
    s_io.reset_reads_remaining = k_t_reset_never_ends;
    var cfg = internalMakeCfg();
    cfg.reset_poll_max = 2;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_rmac_phy_open(&cfg));
}

test "mdio read/write validation" {
    internalPrep();
    const cfg = internalMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_phy_mdio_write(@intCast(k_test_reg_count), 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_mdio_write(11, 0xDEAD));

    var v: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_rmac_phy_mdio_read(11, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rmac_phy_mdio_read(@intCast(k_test_reg_count), &v));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_mdio_read(11, &v));
    try std.testing.expectEqual(@as(u16, 0xDEAD), v);
}

test "link_status resolves 1000Base-T full-duplex from MSR" {
    internalPrep();
    const cfg = internalMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));

    s_io.regs[1] = 0x0004 | 0x0020; // link + AN done
    s_io.regs[k_t_reg_gbit_status] = k_t_gbit_1000_full; // 1000F

    var lk = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_rmac_phy_link_status_get(null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(@as(u8, 1), lk.link_up);
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_1000f, lk.speed);
}

test "link_status falls back to LPA when no gbit advertised" {
    internalPrep();
    var cfg = internalMakeCfg();
    cfg.gbit_advertise = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));

    s_io.regs[1] = 0x0004 | 0x0020;
    s_io.regs[k_t_reg_lp_ability] = k_t_lpa_100_half;

    var lk = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_100h, lk.speed);
}

test "lsi_get + auto_negotiate_start" {
    internalPrep();
    const cfg = internalMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));

    var lsi: c.ra8_rmac_phy_lsi_t = c.k_ra8_rmac_phy_lsi_default;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_rmac_phy_lsi_get(null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_lsi_get(&lsi));
    try std.testing.expectEqual(c.k_ra8_rmac_phy_lsi_ksz8091rnb, lsi);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_auto_negotiate_start());
    try std.testing.expectEqual(@as(u16, 0x1200), s_io.regs[0]);
}

test "ops fail with not_initialized when closed" {
    internalPrep();
    var v: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_rmac_phy_mdio_read(0, &v));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_rmac_phy_mdio_write(0, 0));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_rmac_phy_auto_negotiate_start());
    var lk = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_rmac_phy_link_status_get(&lk));
    var lsi: c.ra8_rmac_phy_lsi_t = c.k_ra8_rmac_phy_lsi_default;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_rmac_phy_lsi_get(&lsi));
}

// MC/DC:
// Decision: `if ((out->link_up != 0U) && (out->auto_neg_done != 0U))`
// - Vector 1: BMSR=0x0000 -> link_up=0, an_done=0 -> C1=F short-circuit -> speed=no_link.
// - Vector 2: BMSR=0x0004 -> link_up=1, an_done=0 -> C1=T, C2=F -> speed=no_link.
// - Vector 3: BMSR=0x0024 -> link_up=1, an_done=1 -> C1=T, C2=T -> resolves via LPA.
test "rmac_phy link_status MC/DC: link_up && auto_neg_done" {
    internalPrep();
    var cfg = internalMakeCfg();
    cfg.gbit_advertise = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_open(&cfg));

    var lk = std.mem.zeroes(c.ra8_rmac_phy_link_t);

    // Vector 1
    s_io.regs[1] = 0x0000;
    s_io.regs[k_t_reg_lp_ability] = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_no_link, lk.speed);

    // Vector 2
    s_io.regs[1] = 0x0004;
    s_io.regs[k_t_reg_lp_ability] = k_t_lpa_100_half;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_no_link, lk.speed);

    // Vector 3
    s_io.regs[1] = 0x0004 | 0x0020;
    s_io.regs[k_t_reg_lp_ability] = k_t_lpa_100_half;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(c.k_ra8_rmac_phy_speed_100h, lk.speed);
}

// MC/DC:
// Decision: `err == k_ra8_ok && (reg & mask) != 0` (2 conditions, AND).
// - V1: err=ok, mask&val=0 -> false
// - V2: err=ok, mask&val!=0 -> true
// - V3: err=fail, mask&val!=0 -> false
test "rmac_phy MC/DC: speed_ok AND" {
    try std.testing.expect(!hal.eth.priv_ra8_rmac_phy_internal_speed_ok(c.k_ra8_ok, 0x0000, 0x0800));
    try std.testing.expect(hal.eth.priv_ra8_rmac_phy_internal_speed_ok(c.k_ra8_ok, 0x0800, 0x0800));
    try std.testing.expect(!hal.eth.priv_ra8_rmac_phy_internal_speed_ok(c.k_ra8_err_invalid_arg, 0x0800, 0x0800));
}

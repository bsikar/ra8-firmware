//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the RMAC PHY driver (rmac_phy_drv_abi.zig, RA8FW-765).
//! Exercises PHY management, negotiation, reset, timeout, and link-mode decoding
//! with a deterministic MDIO fixture.

const std = @import("std");
const fw_core = @import("fw_core");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;

const RmacPhyIo = extern struct {
    read: ?*const fn (?*anyopaque, u8, u8, ?*u16) fw_err.Err = null,
    write: ?*const fn (?*anyopaque, u8, u8, u16) fw_err.Err = null,
    ctx: ?*anyopaque = null,
};

const RmacPhyLink = extern struct {
    link_up: u8 = 0,
    auto_neg_done: u8 = 0,
    speed: u8 = 0,
    bmsr: u16 = 0,
    partner_ability: u16 = 0,
};

const RmacPhyCfg = extern struct {
    io: RmacPhyIo = .{},
    lsi_type: u8 = 0,
    phy_address: u8 = 0,
    reset_poll_max: u16 = 0,
    local_advertise: u16 = 0,
    gbit_advertise: u16 = 0,
};
const ext_ic = @import("ra8_ext_ic");

const t_reg_lp_ability: u8 = 5;
const t_reg_gbit_status: u8 = 10;
const t_bmcr_reset: u16 = 0x8000;
const t_lpa_100_half: u16 = 0x0080;
const t_gbit_1000_full: u16 = 0x0800;
const t_advertise_local: u16 = 0x01E1;
const t_advertise_gbit: u16 = 0x0300;
const t_reset_never_ends: u16 = 0xFFFF;

const test_phy_addr: u8 = 1;
const test_reg_count: usize = 32;
const test_addr_high: u8 = 31;

const TestRmacIo = struct {
    regs: [test_reg_count]u16 = @splat(0),
    reset_reads_remaining: u16 = 0,
    fail_next_read: u8 = 0,
    fail_next_write: u8 = 0,
};

var test_io: TestRmacIo = .{};

fn internalBusRead(ctx: ?*anyopaque, phy: u8, reg: u8, out: ?*u16) fw_err.Err {
    _ = phy;
    const st: *TestRmacIo = @ptrCast(@alignCast(ctx.?));
    if (st.fail_next_read != 0) {
        st.fail_next_read = 0;
        return fw_err.hw_error;
    }
    if (reg == 0) {
        if (st.reset_reads_remaining > 0) {
            st.reset_reads_remaining -= 1;
        } else {
            st.regs[0] &= ~t_bmcr_reset;
        }
    }
    out.?.* = st.regs[reg];
    return fw_err.ok;
}

fn internalBusWrite(ctx: ?*anyopaque, phy: u8, reg: u8, data: u16) fw_err.Err {
    _ = phy;
    const st: *TestRmacIo = @ptrCast(@alignCast(ctx.?));
    if (st.fail_next_write != 0) {
        st.fail_next_write = 0;
        return fw_err.hw_error;
    }
    st.regs[reg] = data;
    return fw_err.ok;
}

fn internalPrep() void {
    mocks.ra8_fake_mmap_reset();
    _ = ext_ic.abi.ra8_rmac_phy_close();
    test_io = .{};
    test_io.reset_reads_remaining = 1;
}

fn internalMakeCfg() RmacPhyCfg {
    var cfg: RmacPhyCfg = .{};
    cfg.io.read = internalBusRead;
    cfg.io.write = internalBusWrite;
    cfg.io.ctx = &test_io;
    cfg.lsi_type = @as(u8, 1);
    cfg.phy_address = test_phy_addr;
    cfg.reset_poll_max = 4;
    cfg.local_advertise = t_advertise_local;
    cfg.gbit_advertise = t_advertise_gbit;
    return cfg;
}

test "open rejects NULL cfg / callbacks" {
    internalPrep();
    try std.testing.expectEqual(fw_err.null_ptr, ext_ic.abi.ra8_rmac_phy_open(null));
    var cfg = internalMakeCfg();
    cfg.io.read = null;
    try std.testing.expectEqual(fw_err.null_ptr, ext_ic.abi.ra8_rmac_phy_open(&cfg));
    cfg.io.read = internalBusRead;
    cfg.io.write = null;
    try std.testing.expectEqual(fw_err.null_ptr, ext_ic.abi.ra8_rmac_phy_open(&cfg));
}

test "open rejects bad PHY addr / lsi" {
    internalPrep();
    var cfg = internalMakeCfg();
    cfg.phy_address = test_addr_high + 1;
    try std.testing.expectEqual(fw_err.invalid_arg, ext_ic.abi.ra8_rmac_phy_open(&cfg));
    cfg = internalMakeCfg();
    cfg.lsi_type = @as(u8, 8);
    try std.testing.expectEqual(fw_err.invalid_arg, ext_ic.abi.ra8_rmac_phy_open(&cfg));
}

test "open / re-open / close + advertisement written" {
    internalPrep();
    const cfg = internalMakeCfg();
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_rmac_phy_open(&cfg));
    try std.testing.expectEqual(@as(u16, 0x01E1), test_io.regs[4]);
    try std.testing.expectEqual(@as(u16, 0x0300), test_io.regs[9]);
    try std.testing.expectEqual(fw_err.exists, ext_ic.abi.ra8_rmac_phy_open(&cfg));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_rmac_phy_close());
    try std.testing.expectEqual(fw_err.invalid_state, ext_ic.abi.ra8_rmac_phy_close());
}

test "open returns hw_timeout if BMCR.RESET never clears" {
    internalPrep();
    test_io.reset_reads_remaining = t_reset_never_ends;
    var cfg = internalMakeCfg();
    cfg.reset_poll_max = 2;
    try std.testing.expectEqual(fw_err.hw_timeout, ext_ic.abi.ra8_rmac_phy_open(&cfg));
}

test "mdio read/write validation" {
    internalPrep();
    const cfg = internalMakeCfg();
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_rmac_phy_open(&cfg));

    try std.testing.expectEqual(fw_err.invalid_arg, ext_ic.abi.ra8_rmac_phy_mdio_write(@intCast(test_reg_count), 0));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_rmac_phy_mdio_write(11, 0xDEAD));

    var v: u16 = 0;
    try std.testing.expectEqual(fw_err.null_ptr, ext_ic.abi.ra8_rmac_phy_mdio_read(11, null));
    try std.testing.expectEqual(fw_err.invalid_arg, ext_ic.abi.ra8_rmac_phy_mdio_read(@intCast(test_reg_count), &v));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_rmac_phy_mdio_read(11, &v));
    try std.testing.expectEqual(@as(u16, 0xDEAD), v);
}

test "link_status resolves 1000Base-T full-duplex from MSR" {
    internalPrep();
    const cfg = internalMakeCfg();
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_rmac_phy_open(&cfg));

    test_io.regs[1] = 0x0004 | 0x0020; // link + AN done
    test_io.regs[t_reg_gbit_status] = t_gbit_1000_full; // 1000F

    var lk: RmacPhyLink = .{};
    try std.testing.expectEqual(fw_err.null_ptr, ext_ic.abi.ra8_rmac_phy_link_status_get(null));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(@as(u8, 1), lk.link_up);
    try std.testing.expectEqual(@as(u8, 6), lk.speed);
}

test "link_status falls back to LPA when no gbit advertised" {
    internalPrep();
    var cfg = internalMakeCfg();
    cfg.gbit_advertise = 0;
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_rmac_phy_open(&cfg));

    test_io.regs[1] = 0x0004 | 0x0020;
    test_io.regs[t_reg_lp_ability] = t_lpa_100_half;

    var lk: RmacPhyLink = .{};
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(@as(u8, 3), lk.speed);
}

test "lsi_get + auto_negotiate_start" {
    internalPrep();
    const cfg = internalMakeCfg();
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_rmac_phy_open(&cfg));

    var lsi: u8 = @as(u8, 0);
    try std.testing.expectEqual(fw_err.null_ptr, ext_ic.abi.ra8_rmac_phy_lsi_get(null));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_rmac_phy_lsi_get(&lsi));
    try std.testing.expectEqual(@as(u8, 1), lsi);

    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_rmac_phy_auto_negotiate_start());
    try std.testing.expectEqual(@as(u16, 0x1200), test_io.regs[0]);
}

test "ops fail with not_initialized when closed" {
    internalPrep();
    var v: u16 = 0;
    try std.testing.expectEqual(fw_err.not_initialized, ext_ic.abi.ra8_rmac_phy_mdio_read(0, &v));
    try std.testing.expectEqual(fw_err.not_initialized, ext_ic.abi.ra8_rmac_phy_mdio_write(0, 0));
    try std.testing.expectEqual(fw_err.not_initialized, ext_ic.abi.ra8_rmac_phy_auto_negotiate_start());
    var lk: RmacPhyLink = .{};
    try std.testing.expectEqual(fw_err.not_initialized, ext_ic.abi.ra8_rmac_phy_link_status_get(&lk));
    var lsi: u8 = @as(u8, 0);
    try std.testing.expectEqual(fw_err.not_initialized, ext_ic.abi.ra8_rmac_phy_lsi_get(&lsi));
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
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_rmac_phy_open(&cfg));

    var lk: RmacPhyLink = .{};

    // Vector 1
    test_io.regs[1] = 0x0000;
    test_io.regs[t_reg_lp_ability] = 0;
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(@as(u8, 0), lk.speed);

    // Vector 2
    test_io.regs[1] = 0x0004;
    test_io.regs[t_reg_lp_ability] = t_lpa_100_half;
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(@as(u8, 0), lk.speed);

    // Vector 3
    test_io.regs[1] = 0x0004 | 0x0020;
    test_io.regs[t_reg_lp_ability] = t_lpa_100_half;
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_rmac_phy_link_status_get(&lk));
    try std.testing.expectEqual(@as(u8, 3), lk.speed);
}

// MC/DC:
// Decision: `err == ra8_ok && (reg & mask) != 0` (2 conditions, AND).
// - V1: err=ok, mask&val=0 -> false
// - V2: err=ok, mask&val!=0 -> true
// - V3: err=fail, mask&val!=0 -> false
test "rmac_phy MC/DC: speed_ok AND" {
    try std.testing.expect(!ext_ic.rmac_phy_drv.speedOk(fw_err.ok, 0x0000, 0x0800));
    try std.testing.expect(ext_ic.rmac_phy_drv.speedOk(fw_err.ok, 0x0800, 0x0800));
    try std.testing.expect(!ext_ic.rmac_phy_drv.speedOk(fw_err.invalid_arg, 0x0800, 0x0800));
}

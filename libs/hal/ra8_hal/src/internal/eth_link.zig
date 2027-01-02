//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! PHY link status and MAC speed resync for ra8_eth (RA8FW-617). The PHY
//! and MAC are reached through a `phy` ops value so host tests can stand
//! in for MDIO, ETHA and RMAC.

pub const ok: u16 = 0;
pub const not_initialized: u16 = 0x10F;
pub const null_ptr: u16 = 0x504;

pub const phy_addr: u8 = 0;
pub const reg_bmcr: u8 = 0;
pub const reg_bmsr: u8 = 1;
pub const reg_anlpar: u8 = 5;
const reg_gbsr: u8 = 10;
pub const bmsr_link_up: u16 = 0x0004;
pub const bmsr_an_done: u16 = 0x0020;
/// All-ones MDIO bus-float word (0xFFFF) decoded as `null`.
fn decodeMdio(raw: u16) ?u16 {
    return if (raw == 0xFFFF) null else raw;
}
pub const bmcr_speed100: u16 = 0x2000;
pub const bmcr_duplex: u16 = 0x0100;

const lsc_10: u8 = 0;
const lsc_100: u8 = 1;
const lsc_1000: u8 = 2;
pub const half: u8 = 0;
pub const full: u8 = 1;
pub const pis_mii: u8 = 0;
pub const pis_gmii: u8 = 2;
pub const opc_disable: u8 = 1;
pub const opc_config: u8 = 2;
pub const opc_operation: u8 = 3;

pub const an_poll_period_ms: u32 = 50;
pub const an_poll_max_iters: u32 = 80;

/// ra8_eth_link_t: u8, u16, u8, u16 with natural C padding.
pub const Link = extern struct {
    link_up: u8 = 0,
    speed_mbps: u16 = 0,
    full_duplex: u8 = 0,
    bmsr: u16 = 0,
};

const Neg = struct { speed: u8, duplex: u8 };

/// Later matches win, so the highest advertised mode is kept.
fn pickSpeed(anlpar: u16, gbsr: u16) Neg {
    var n = Neg{ .speed = lsc_10, .duplex = half };
    if (anlpar & 0x0020 != 0) n = .{ .speed = lsc_10, .duplex = half };
    if (anlpar & 0x0040 != 0) n = .{ .speed = lsc_10, .duplex = full };
    if (anlpar & 0x0080 != 0) n = .{ .speed = lsc_100, .duplex = half };
    if (anlpar & 0x0100 != 0) n = .{ .speed = lsc_100, .duplex = full };
    if (gbsr & 0x0400 != 0) n = .{ .speed = lsc_1000, .duplex = half };
    if (gbsr & 0x0800 != 0) n = .{ .speed = lsc_1000, .duplex = full };
    return n;
}

pub fn channelToPort(channel: u8) u8 {
    return if (channel == 0) 0 else 1;
}

fn waitForAutoneg(phy: anytype, port: u8) void {
    var bmsr: u16 = 0;
    var i: u32 = 0;
    while (i < an_poll_max_iters) : (i += 1) {
        if (phy.mdioRead(port, reg_bmsr, &bmsr) != ok) break;
        if (decodeMdio(bmsr)) |v| {
            if ((v & bmsr_an_done) != 0) break;
        }
        phy.delayMs(an_poll_period_ms);
    }
    phy.traceBmsr(bmsr);
}

/// MPIC.PIS tracks link speed (GMII only at 1000). set_link's error wins
/// over the two trailing mode switches, which always run.
fn programMpic(phy: anytype, port: u8, n: Neg) u16 {
    var e = phy.ethaSetMode(port, opc_disable);
    if (e != ok) return e;
    e = phy.ethaSetMode(port, opc_config);
    if (e != ok) return e;
    const pis = if (n.speed == lsc_1000) pis_gmii else pis_mii;
    const set_err = phy.setLink(port, pis, n.speed, n.duplex);
    const dis_err = phy.ethaSetMode(port, opc_disable);
    const op_err = phy.ethaSetMode(port, opc_operation);
    if (set_err != ok) return set_err;
    if (dis_err != ok) return dis_err;
    return op_err;
}

fn resync(phy: anytype, port: u8, out: *Link, resynced: *bool) u16 {
    waitForAutoneg(phy, port);
    var n = Neg{ .speed = lsc_10, .duplex = half };
    var anlpar: u16 = 0;
    const a_err = phy.mdioRead(port, reg_anlpar, &anlpar);
    if (a_err != ok) return a_err;
    var gbsr: u16 = 0;
    const g_err = phy.mdioRead(port, reg_gbsr, &gbsr);
    if (g_err != ok) return g_err;
    phy.traceAdvert(anlpar, gbsr);
    const valid_anlpar = decodeMdio(anlpar) orelse {
        out.link_up = 0;
        resynced.* = false;
        return ok;
    };
    const valid_gbsr = decodeMdio(gbsr) orelse {
        out.link_up = 0;
        resynced.* = false;
        return ok;
    };
    n = pickSpeed(valid_anlpar, valid_gbsr);
    phy.traceResync(n.speed, n.duplex);
    const m_err = programMpic(phy, port, n);
    if (m_err != ok) return m_err;
    resynced.* = true;
    phy.info("link_status: MPIC resynced to PHY speed/duplex");
    return ok;
}

fn checked(phy: anytype, e: u16, msg: [:0]const u8) u16 {
    if (e != ok) {
        phy.err(msg);
        phy.errVal("Error", e);
    }
    return e;
}

fn readLink(phy: anytype, port: u8, out: *Link, bmcr_out: *u16) u16 {
    var bmsr: u16 = 0;
    // IEEE 802.3 Clause 22 BMSR.link_status is latch-low: discard first read.
    var e = checked(phy, phy.mdioRead(port, reg_bmsr, &bmsr), "link_status: bmsr read");
    if (e != ok) return e;
    e = checked(phy, phy.mdioRead(port, reg_bmsr, &bmsr), "link_status: bmsr read");
    if (e != ok) return e;
    const valid_bmsr = decodeMdio(bmsr) orelse {
        out.bmsr = 0xFFFF;
        out.link_up = 0;
        out.full_duplex = 0;
        out.speed_mbps = 0;
        bmcr_out.* = 0;
        return ok;
    };
    var bmcr: u16 = 0;
    e = checked(phy, phy.mdioRead(port, reg_bmcr, &bmcr), "link_status: bmcr read");
    if (e != ok) return e;
    out.bmsr = valid_bmsr;
    out.link_up = @intFromBool(valid_bmsr & bmsr_link_up != 0);
    out.full_duplex = @intFromBool(bmcr & bmcr_duplex != 0);
    out.speed_mbps = if (bmcr & bmcr_speed100 != 0) 100 else 10;
    bmcr_out.* = bmcr;
    return ok;
}

pub fn linkStatus(phy: anytype, out: ?*Link, opened: bool, channel: u8, resynced: *bool) u16 {
    const o = out orelse {
        phy.err("link_status: out must not be nullptr");
        return null_ptr;
    };
    if (!opened) return not_initialized;
    const port = channelToPort(channel);
    var bmcr: u16 = 0;
    const e = checked(phy, readLink(phy, port, o, &bmcr), "link_status: phy read");
    if (e != ok) return e;
    if (o.link_up == 0) {
        resynced.* = false;
        return ok;
    }
    if (resynced.*) return ok;
    return resync(phy, port, o, resynced);
}

const std = @import("std");
const el = @This();

const Fake = struct {
    regs: [16]u16 = @splat(0),
    first_bmsr: ?u16 = null,
    bmsr_reads: u8 = 0,
    fail_reg: ?u8 = null,
    set_link_ret: u16 = 0,
    modes: [8]u8 = @splat(0),
    n_modes: usize = 0,
    pis: ?u8 = null,
    delays: u32 = 0,
    bmsr_trace: ?u16 = null,
    speed_trace: ?u8 = null,
    errs: u8 = 0,
    infos: u8 = 0,

    pub fn mdioRead(f: *Fake, _: u8, reg: u8, out: *u16) u16 {
        if (f.fail_reg == reg) return 0x203;
        if (reg == el.reg_bmsr) {
            if (f.first_bmsr) |latched| {
                if (f.bmsr_reads == 0) {
                    f.bmsr_reads += 1;
                    out.* = latched;
                    return 0;
                }
            }
            f.bmsr_reads += 1;
        }
        out.* = f.regs[reg];
        return 0;
    }
    pub fn setLink(f: *Fake, _: u8, pis: u8, _: u8, _: u8) u16 {
        f.pis = pis;
        return f.set_link_ret;
    }
    pub fn ethaSetMode(f: *Fake, _: u8, mode: u8) u16 {
        f.modes[f.n_modes] = mode;
        f.n_modes += 1;
        return 0;
    }
    pub fn delayMs(f: *Fake, _: u32) void {
        f.delays += 1;
    }
    pub fn traceBmsr(f: *Fake, v: u16) void {
        f.bmsr_trace = v;
    }
    pub fn traceAdvert(_: *Fake, _: u16, _: u16) void {}
    pub fn traceResync(f: *Fake, speed: u8, _: u8) void {
        f.speed_trace = speed;
    }
    pub fn info(f: *Fake, _: [:0]const u8) void {
        f.infos += 1;
    }
    pub fn err(f: *Fake, _: [:0]const u8) void {
        f.errs += 1;
    }
    pub fn errVal(f: *Fake, _: [:0]const u8, _: u32) void {
        f.errs += 1;
    }
};

var link: el.Link = undefined;

test "pickSpeed keeps the highest advertised mode" {
    try std.testing.expectEqual(el.Neg{ .speed = el.lsc_10, .duplex = el.half }, el.pickSpeed(0, 0));
    try std.testing.expectEqual(el.Neg{ .speed = el.lsc_100, .duplex = el.full }, el.pickSpeed(0x01E0, 0));
    try std.testing.expectEqual(el.Neg{ .speed = el.lsc_1000, .duplex = el.half }, el.pickSpeed(0x0100, 0x0400));
    try std.testing.expectEqual(el.Neg{ .speed = el.lsc_1000, .duplex = el.full }, el.pickSpeed(0, 0x0C00));
}

test "null out and closed NIC are rejected in that order" {
    var f = Fake{};
    var r = false;
    try std.testing.expectEqual(el.null_ptr, el.linkStatus(&f, null, false, 0, &r));
    try std.testing.expectEqual(@as(u8, 1), f.errs);
    try std.testing.expectEqual(el.not_initialized, el.linkStatus(&f, &link, false, 0, &r));
}

test "link down reports BMSR/BMCR and skips the resync" {
    var f = Fake{};
    f.regs[el.reg_bmcr] = 0x2100;
    var r = false;
    try std.testing.expectEqual(el.ok, el.linkStatus(&f, &link, true, 1, &r));
    try std.testing.expectEqual(@as(u8, 0), link.link_up);
    try std.testing.expectEqual(@as(u16, 100), link.speed_mbps);
    try std.testing.expectEqual(@as(u8, 1), link.full_duplex);
    try std.testing.expect(!r and f.n_modes == 0);
}

test "a BMCR read failure logs twice per layer and returns the code" {
    var f = Fake{ .fail_reg = el.reg_bmcr };
    var r = false;
    try std.testing.expectEqual(@as(u16, 0x203), el.linkStatus(&f, &link, true, 0, &r));
    try std.testing.expectEqual(@as(u8, 4), f.errs);
}

test "link up resyncs the MAC once, GMII at 1000" {
    var f = Fake{};
    f.regs[el.reg_bmsr] = el.bmsr_link_up | el.bmsr_an_done;
    f.regs[el.reg_gbsr] = 0x0800;
    var r = false;
    try std.testing.expectEqual(el.ok, el.linkStatus(&f, &link, true, 0, &r));
    try std.testing.expect(r);
    try std.testing.expectEqual(@as(?u8, el.pis_gmii), f.pis);
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 1, 3 }, f.modes[0..f.n_modes]);
    try std.testing.expectEqual(@as(?u8, el.lsc_1000), f.speed_trace);
    try std.testing.expectEqual(@as(u8, 1), f.infos);
    f.n_modes = 0;
    try std.testing.expectEqual(el.ok, el.linkStatus(&f, &link, true, 0, &r));
    try std.testing.expectEqual(@as(usize, 0), f.n_modes);
}

test "autoneg wait polls 80 times when AN never completes" {
    var f = Fake{};
    f.regs[el.reg_bmsr] = el.bmsr_link_up;
    var r = false;
    try std.testing.expectEqual(el.ok, el.linkStatus(&f, &link, true, 0, &r));
    try std.testing.expectEqual(@as(u32, 80), f.delays);
    try std.testing.expectEqual(@as(?u16, el.bmsr_link_up), f.bmsr_trace);
    try std.testing.expectEqual(@as(?u8, el.pis_mii), f.pis);
}

test "set_link failure still runs both mode switches and wins" {
    var f = Fake{ .set_link_ret = 0x104 };
    f.regs[el.reg_bmsr] = el.bmsr_link_up | el.bmsr_an_done;
    var r = false;
    try std.testing.expectEqual(@as(u16, 0x104), el.linkStatus(&f, &link, true, 0, &r));
    try std.testing.expectEqual(@as(usize, 4), f.n_modes);
    try std.testing.expect(!r);
}

test "an ANLPAR read failure stops before the MAC is touched" {
    var f = Fake{ .fail_reg = el.reg_anlpar };
    f.regs[el.reg_bmsr] = el.bmsr_link_up | el.bmsr_an_done;
    var r = false;
    try std.testing.expectEqual(@as(u16, 0x203), el.linkStatus(&f, &link, true, 0, &r));
    try std.testing.expectEqual(@as(usize, 0), f.n_modes);
    try std.testing.expectEqual(@as(u8, 1), el.channelToPort(7));
}

test "all-ones BMSR is rejected as floating MDIO instead of resyncing" {
    var f = Fake{};
    f.regs[el.reg_bmsr] = 0xFFFF;
    var r = true;
    try std.testing.expectEqual(el.ok, el.linkStatus(&f, &link, true, 0, &r));
    try std.testing.expectEqual(@as(u8, 0), link.link_up);
    try std.testing.expect(!r);
    try std.testing.expectEqual(@as(usize, 0), f.n_modes);
}

test "all-ones ANLPAR or GBSR refuses to program MPIC or latch resync" {
    var f = Fake{};
    f.regs[el.reg_bmsr] = el.bmsr_link_up | el.bmsr_an_done;
    f.regs[el.reg_anlpar] = 0xFFFF;
    var r = false;
    try std.testing.expectEqual(el.ok, el.linkStatus(&f, &link, true, 0, &r));
    try std.testing.expectEqual(@as(u8, 0), link.link_up);
    try std.testing.expect(!r);
    try std.testing.expectEqual(@as(usize, 0), f.n_modes);
}

test "double BMSR read clears latch-low and link bounce re-arms resync" {
    var f = Fake{};
    f.first_bmsr = 0;
    f.regs[el.reg_bmsr] = el.bmsr_link_up | el.bmsr_an_done;
    f.regs[el.reg_anlpar] = 0x0100;
    var r = false;
    try std.testing.expectEqual(el.ok, el.linkStatus(&f, &link, true, 0, &r));
    try std.testing.expectEqual(@as(u8, 1), link.link_up);
    try std.testing.expect(r);
    try std.testing.expectEqual(@as(?u8, el.lsc_100), f.speed_trace);

    f.first_bmsr = null;
    f.regs[el.reg_bmsr] = 0;
    try std.testing.expectEqual(el.ok, el.linkStatus(&f, &link, true, 0, &r));
    try std.testing.expect(!r);

    f.regs[el.reg_bmsr] = el.bmsr_link_up | el.bmsr_an_done;
    f.n_modes = 0;
    try std.testing.expectEqual(el.ok, el.linkStatus(&f, &link, true, 0, &r));
    try std.testing.expect(r);
    try std.testing.expectEqual(@as(usize, 4), f.n_modes);
}

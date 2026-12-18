//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USBHS UTMI PHY + USBFS module bring-up and common init defaults
//! (was ra8_usb_phy.c).

pub const ok: u16 = 0;
pub const err_hw_timeout: u16 = 0x203;

pub const off_syscfg: usize = 0x000;
pub const off_buswait: usize = 0x002;
pub const off_pllsta: usize = 0x006;
pub const off_cfifosel: usize = 0x020;
pub const off_d0fifosel: usize = 0x028;
pub const off_d1fifosel: usize = 0x02C;
pub const off_intenb0: usize = 0x030;
pub const off_intenb1: usize = 0x032;
pub const off_brdyenb: usize = 0x036;
pub const off_nrdyenb: usize = 0x038;
pub const off_bempenb: usize = 0x03A;
pub const off_physet: usize = 0x03E;
pub const off_intsts0: usize = 0x040;
pub const off_dcpcfg: usize = 0x05C;
pub const off_dcpmaxp: usize = 0x05E;
pub const off_dcpctr: usize = 0x060;
pub const off_lpsts: usize = 0x102;

pub const syscfg_usbe: u16 = 1 << 0;
pub const syscfg_drpd: u16 = 1 << 5;
pub const syscfg_hse: u16 = 1 << 7;
pub const syscfg_scke: u16 = 1 << 10;

pub const physet_dirpd: u16 = 0x0001;
pub const physet_pllreset: u16 = 0x0002;
pub const physet_clksel: u16 = 0x0030;
const physet_clksel_24: u16 = 0x0030;
pub const physet_repsel_16: u16 = 0x0100;

pub const lpsts_suspendm: u16 = 0x4000;
pub const pllsta_plllock: u16 = 0x0001;
const buswait_default: u16 = 0x0F04;

pub const fifosel_mbw_16: u16 = 0x0400;
pub const dcp_max_packet: u16 = 64;
pub const int0_default_mask: u16 = 0x9F00;

pub const delay_1us_iters: u32 = 2000;
pub const pll_lock_attempt_limit: u32 = 500_000;
pub const scke_poll_limit: u32 = 200_000;

pub const ProbeState = struct {
    phy_step: u8 = 0,
    usbhs_init: u32 = 0,
    pllsta: u16 = 0,
    clksel_winner: u8 = 0xFF,
    clksel_attempt_pllsta: [4]u16 = .{ 0, 0, 0, 0 },
};

fn enableHsSyscfg(io: anytype, probes: *volatile ProbeState) void {
    io.write16(off_syscfg, io.read16(off_syscfg) & ~syscfg_drpd);
    io.write16(off_syscfg, io.read16(off_syscfg) | syscfg_usbe);
    const lo = probes.usbhs_init & 0x0000_FFFF;
    const hi = @as(u32, io.read16(off_syscfg)) << 16;
    probes.usbhs_init = lo | hi;
}

fn waitPllLockShort(hs: anytype, probes: *volatile ProbeState) u16 {
    var lock: u16 = err_hw_timeout;
    var i: u32 = 0;
    while (i < pll_lock_attempt_limit) : (i += 1) {
        const locked = (hs.read16(off_pllsta) & pllsta_plllock) != 0;
        if (hs.evalPllsta(i, locked)) {
            lock = ok;
            break;
        }
    }
    probes.pllsta = hs.read16(off_pllsta);
    return lock;
}

fn armPhyReset(hs: anytype, clksel_value: u16) void {
    var v = hs.read16(off_physet);
    v |= physet_dirpd | physet_pllreset;
    v &= ~physet_clksel;
    v |= clksel_value & physet_clksel;
    hs.write16(off_physet, v);
}

fn tryClksel(hs: anytype, ops: anytype, probes: *volatile ProbeState, clksel_value: u16) u16 {
    hs.write16(off_lpsts, hs.read16(off_lpsts) & ~lpsts_suspendm);
    ops.delay1Us();
    armPhyReset(hs, clksel_value);
    ops.delay1Us();
    hs.write16(off_physet, hs.read16(off_physet) & ~physet_dirpd);
    ops.delayMs(1);
    hs.write16(off_physet, hs.read16(off_physet) & ~physet_pllreset);
    hs.write16(off_lpsts, hs.read16(off_lpsts) | lpsts_suspendm);
    return waitPllLockShort(hs, probes);
}

pub fn usbhsPhyBringup(io: anytype, hs: anytype, ops: anytype, probes: *volatile ProbeState) u16 {
    io.write16(off_syscfg, io.read16(off_syscfg) | syscfg_hse);
    probes.phy_step = 1;
    probes.phy_step = 2;

    const lock_err = tryClksel(hs, ops, probes, physet_clksel_24);
    probes.clksel_attempt_pllsta[0] = probes.pllsta;
    probes.usbhs_init = hs.read16(off_physet);
    if (lock_err != ok) {
        probes.clksel_winner = 0xFF;
        ops.err("usbhs: PHY PLL lock timeout (CLKSEL=24)");
    } else {
        probes.clksel_winner = @truncate(physet_clksel_24);
        probes.phy_step = 7;
        enableHsSyscfg(io, probes);
        probes.phy_step = 5;
        io.write16(off_buswait, buswait_default);
        hs.write16(off_physet, hs.read16(off_physet) | physet_repsel_16);
    }
    return lock_err;
}

pub fn initCommon(io: anytype) void {
    io.write16(off_cfifosel, fifosel_mbw_16);
    io.write16(off_d0fifosel, fifosel_mbw_16);
    io.write16(off_d1fifosel, fifosel_mbw_16);
    io.write16(off_dcpcfg, 0);
    io.write16(off_dcpmaxp, dcp_max_packet);
    io.write16(off_dcpctr, 0);
    io.write16(off_intsts0, 0);
    io.write16(off_intenb0, int0_default_mask);
    io.write16(off_intenb1, 0);
    io.write16(off_brdyenb, 0);
    io.write16(off_nrdyenb, 0);
    io.write16(off_bempenb, 0);
}

pub fn usbfsModuleBringup(io: anytype) u16 {
    io.write16(off_syscfg, io.read16(off_syscfg) | syscfg_scke);
    var i: u32 = 0;
    while (i < scke_poll_limit) : (i += 1) {
        const scke_set = (io.read16(off_syscfg) & syscfg_scke) != 0;
        if (io.evalSckePoll(i, scke_set)) {
            io.write16(off_syscfg, io.read16(off_syscfg) & ~syscfg_drpd);
            io.write16(off_syscfg, io.read16(off_syscfg) | syscfg_usbe);
            return ok;
        }
    }
    return err_hw_timeout;
}

// --- tests ---

const std = @import("std");
const phy = @This();

const FakeIo = struct {
    mem: [0x120]u8 = @splat(0),
    lock_ok: bool = true,
    scke_ok: bool = true,
    delay_ms_calls: u32 = 0,

    pub fn read16(self: *FakeIo, off: usize) u16 {
        return std.mem.readInt(u16, self.mem[off..][0..2], .little);
    }
    pub fn write16(self: *FakeIo, off: usize, val: u16) void {
        std.mem.writeInt(u16, self.mem[off..][0..2], val, .little);
    }
    pub fn evalPllsta(self: *FakeIo, _: u32, _: bool) bool {
        return self.lock_ok;
    }
    pub fn evalSckePoll(self: *FakeIo, _: u32, _: bool) bool {
        return self.scke_ok;
    }
    pub fn delay1Us(_: *FakeIo) void {}
    pub fn delayMs(self: *FakeIo, ms: u32) void {
        self.delay_ms_calls += ms;
    }
    pub fn err(_: *FakeIo, _: [*:0]const u8) void {}
};

test "usbhsPhyBringup success and lock timeout" {
    var io = FakeIo{};
    var hs = FakeIo{};
    var probes = phy.ProbeState{};

    try std.testing.expectEqual(phy.ok, phy.usbhsPhyBringup(&io, &hs, &io, &probes));
    try std.testing.expectEqual(@as(u16, phy.syscfg_hse | phy.syscfg_usbe), io.read16(phy.off_syscfg));
    try std.testing.expectEqual(phy.buswait_default, io.read16(phy.off_buswait));
    try std.testing.expectEqual(@as(u8, phy.physet_clksel_24), probes.clksel_winner);

    hs.lock_ok = false;
    try std.testing.expectEqual(phy.err_hw_timeout, phy.usbhsPhyBringup(&io, &hs, &io, &probes));
    try std.testing.expectEqual(@as(u8, 0xFF), probes.clksel_winner);
}

test "usbfsModuleBringup and initCommon" {
    var io = FakeIo{};
    io.write16(phy.off_syscfg, phy.syscfg_drpd);
    try std.testing.expectEqual(phy.ok, phy.usbfsModuleBringup(&io));
    try std.testing.expectEqual(@as(u16, phy.syscfg_scke | phy.syscfg_usbe), io.read16(phy.off_syscfg));

    io.scke_ok = false;
    try std.testing.expectEqual(phy.err_hw_timeout, phy.usbfsModuleBringup(&io));

    phy.initCommon(&io);
    try std.testing.expectEqual(phy.int0_default_mask, io.read16(phy.off_intenb0));
    try std.testing.expectEqual(phy.dcp_max_packet, io.read16(phy.off_dcpmaxp));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! PLL2 and USB-FS / USB-HS clock bring-up (was ra8_cgc_usb.c).
//! Pure: R_SYSTEM + MSTPCRB register access and OSCSF wait/log calls are
//! injected through `regs` and `ops`.

const prcr = @import("prcr.zig");

pub const system_base: usize = 0x4001_E000;
pub const off_hococr: usize = 0x036;
pub const off_oscsf: usize = 0x03C;
pub const off_pll2cr: usize = 0x04A;
const off_pll2ccr2: usize = 0x04E;
const off_usbckdivcr: usize = 0x06C;
const off_usb60ckdivcr: usize = 0x06F;
const off_usbckcr: usize = 0x074;
const off_usb60ckcr: usize = 0x077;
const off_pll2ccr: usize = 0x0C8;
pub const off_prcr: usize = prcr.addr - system_base;

pub const oscsf_hocosf: u8 = 0;
pub const oscsf_moscsf: u8 = 3;
const oscsf_pll2sf: u8 = 6;

pub const pll2cr_run: u8 = 0x00;
pub const pll2cr_stop: u8 = 0x01;

pub const hococr_hcstp_mask: u8 = 1 << 0;

pub const pll2ccr_shift_plidiv: u5 = 0;
pub const pll2ccr_shift_plsrcsel: u5 = 4;
pub const pll2ccr_shift_quarters: u5 = 6;
pub const pll2ccr_mask_plidiv: u32 = 0x0000_0003;
pub const pll2ccr_mask_quarters: u32 = 0x0000_07FF;
pub const plidiv_div2: u32 = 1;
pub const plsrcsel_main: u32 = 0;

pub const pll2ccr2_shift_plodivp: u4 = 0;
pub const pll2ccr2_shift_plodivq: u4 = 4;
pub const pll2ccr2_shift_plodivr: u4 = 8;
const plodiv_div4: u8 = 3;
pub const plodiv_div6: u16 = 5;

pub const usbckcr_mask_sel: u8 = 0x0F;
const usbckcr_sreq: u8 = 1 << 6;
const usbckcr_srdy: u8 = 1 << 7;
const usbcksel_pll2p: u8 = 6;

const usbfs_div5_code: u8 = 6;
const usbhs_div4_code: u8 = 2;
pub const srdy_poll_limit: u32 = 200_000;

const mstpb11_usbfs_mask: u32 = 1 << 11;
const mstpb12_usbhs_mask: u32 = 1 << 12;

pub const pll2_max_quarters: u8 = 3;
pub const pll2_usbfs_mul: u8 = 80;
pub const pll2_usbfs_quarters: u8 = 0;
pub const quarters_per_unit: u32 = 4;

pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_hw_timeout: u16 = 0x203;

fn waitSrdy(regs: anytype, off: usize, expected: bool) u16 {
    var i: u32 = 0;
    while (i < srdy_poll_limit) : (i += 1) {
        const cond = ((regs.read8(off) & usbckcr_srdy) != 0) == expected;
        if (regs.eval8(off, i, cond)) return ok;
    }
    return err_hw_timeout;
}

fn programPll2Protected(regs: anytype, ops: anytype, pll2ccr: u32, pll2ccr2: u16) u16 {
    regs.write16(off_prcr, prcr.unlock_cgc);
    defer regs.write16(off_prcr, prcr.lock_all);

    regs.write8(off_pll2cr, pll2cr_stop);
    var err = ops.waitOscsfClear(oscsf_pll2sf);
    if (err != ok) {
        ops.err("pll2: stop wait timeout");
        return err;
    }

    regs.write32(off_pll2ccr, pll2ccr);
    regs.write16(off_pll2ccr2, pll2ccr2);
    regs.write8(off_pll2cr, pll2cr_run);
    err = ops.waitOscsfSet(oscsf_pll2sf);
    if (err != ok) {
        ops.err("pll2: lock wait timeout");
        return err;
    }
    return ok;
}

/// Configure and start PLL2 (idempotent if OSCSF.PLL2SF is already set).
pub fn pll2Enable(regs: anytype, ops: anytype, mul_int: u8, mul_quarters: u8, p_div_code: u8) u16 {
    if (mul_int == 0 or mul_quarters > pll2_max_quarters) {
        return err_invalid_arg;
    }
    ops.infoVal("pll2 enable mul_int", mul_int);
    if ((regs.read8(off_oscsf) & (@as(u8, 1) << oscsf_pll2sf)) != 0) {
        ops.info("pll2 already locked -- skip re-program");
        return ok;
    }

    const mul_q = (@as(u32, mul_int) * quarters_per_unit) + @as(u32, mul_quarters);
    const pll2ccr: u32 =
        ((mul_q & pll2ccr_mask_quarters) << pll2ccr_shift_quarters) |
        (plsrcsel_main << pll2ccr_shift_plsrcsel) |
        (plidiv_div2 & pll2ccr_mask_plidiv);
    const pll2ccr2: u16 =
        (plodiv_div6 << pll2ccr2_shift_plodivr) |
        (plodiv_div6 << pll2ccr2_shift_plodivq) |
        (@as(u16, p_div_code) << pll2ccr2_shift_plodivp);

    const err = programPll2Protected(regs, ops, pll2ccr, pll2ccr2);
    if (err != ok) return err;
    ops.info("pll2 locked");
    return ok;
}

fn switchUsbckToPll2pDiv5(regs: anytype, ops: anytype) u16 {
    regs.write16(off_prcr, prcr.unlock_cgc);
    defer regs.write16(off_prcr, prcr.lock_all);

    regs.write8(off_usbckcr, usbckcr_sreq);
    var err = waitSrdy(regs, off_usbckcr, true);
    if (err != ok) {
        ops.err("usbfs: SRDY=1 timeout");
        return err;
    }
    regs.write8(off_usbckdivcr, usbfs_div5_code);
    const src = usbcksel_pll2p & usbckcr_mask_sel;
    regs.write8(off_usbckcr, src | usbckcr_sreq);
    regs.write8(off_usbckcr, src);
    err = waitSrdy(regs, off_usbckcr, false);
    if (err != ok) {
        ops.err("usbfs: SRDY=0 timeout");
        return err;
    }
    return ok;
}

/// Ensure HOCO is running and stabilized for SREQ->SRDY clock switch.
pub fn ensureHocoRunning(regs: anytype, ops: anytype) u16 {
    {
        regs.write16(off_prcr, prcr.unlock_cgc);
        defer regs.write16(off_prcr, prcr.lock_all);
        const cur = regs.read8(off_hococr);
        if ((cur & hococr_hcstp_mask) != 0) {
            regs.write8(off_hococr, cur & ~hococr_hcstp_mask);
        }
    }
    return ops.waitOscsfSet(oscsf_hocosf);
}

/// Bring up PLL2 (240 MHz) and USBCKCR (/5 = 48 MHz) for USBFS.
pub fn usbfsClockEnable(regs: anytype, ops: anytype) u16 {
    ops.info("usbfs clock enable");
    const pll2_err = pll2Enable(regs, ops, pll2_usbfs_mul, pll2_usbfs_quarters, plodiv_div4);
    if (pll2_err != ok) {
        ops.errVal("usbfs: pll2 enable failed", pll2_err);
        return pll2_err;
    }
    regs.setMstpStop(mstpb11_usbfs_mask);

    const hoco_err = ensureHocoRunning(regs, ops);
    if (hoco_err != ok) {
        ops.err("usbfs: HOCO stabilization timeout");
        return hoco_err;
    }
    ops.info("usbfs: HOCO running for USBCKCR source");

    const err = switchUsbckToPll2pDiv5(regs, ops);
    if (err != ok) return err;
    ops.info("usbfs clock ready (PLL2P/5 = 48 MHz)");
    return ok;
}

fn switchUsb60ckProtected(regs: anytype, ops: anytype) u16 {
    regs.write16(off_prcr, prcr.unlock_cgc);
    defer regs.write16(off_prcr, prcr.lock_all);

    regs.write8(off_usb60ckcr, regs.read8(off_usb60ckcr) | usbckcr_sreq);
    var err = waitSrdy(regs, off_usb60ckcr, true);
    if (err != ok) {
        ops.err("usbhs: SRDY=1 timeout");
        return err;
    }
    regs.write8(off_usb60ckdivcr, usbhs_div4_code);
    const src = usbcksel_pll2p & usbckcr_mask_sel;
    regs.write8(off_usb60ckcr, src | usbckcr_sreq | usbckcr_srdy);
    regs.write8(off_usb60ckcr, regs.read8(off_usb60ckcr) & ~usbckcr_sreq);
    err = waitSrdy(regs, off_usb60ckcr, false);
    if (err != ok) {
        ops.err("usbhs: SRDY=0 timeout");
        return err;
    }
    return ok;
}

/// Bring up PLL2 (240 MHz) and USB60CKCR (/4 = 60 MHz) for USBHS.
pub fn usbhsPllEnable(regs: anytype, ops: anytype, usb60ckcr_probe: *volatile u8, pll2_probe: *volatile u8) u16 {
    ops.info("usbhs phy clock enable");
    const osc_err = ops.waitOscsfSet(oscsf_moscsf);
    if (osc_err != ok) {
        ops.errVal("usbhs: main xtal not stable", osc_err);
        return osc_err;
    }
    const pll2_err = pll2Enable(regs, ops, pll2_usbfs_mul, pll2_usbfs_quarters, plodiv_div4);
    if (pll2_err != ok) {
        ops.errVal("usbhs: pll2 enable failed", pll2_err);
        return pll2_err;
    }
    regs.setMstpStop(mstpb12_usbhs_mask);

    const hoco_err = ensureHocoRunning(regs, ops);
    if (hoco_err != ok) {
        ops.err("usbhs: HOCO stabilization timeout");
        return hoco_err;
    }

    const err = switchUsb60ckProtected(regs, ops);
    usb60ckcr_probe.* = regs.read8(off_usb60ckcr);
    pll2_probe.* = regs.read8(off_oscsf);
    if (err != ok) return err;
    ops.info("usbhs phy clock ready (PLL2P/4 = 60 MHz)");
    return ok;
}

// --- tests ---

const std = @import("std");
const cgc_usb = @This();
const test_prcr = @This().off_prcr;

const FakeRegs = struct {
    mem8: [0x100]u8 = @splat(0),
    pll2ccr: u32 = 0,
    pll2ccr2: u16 = 0,
    prcr_val: u16 = 0xA500,
    mstp_stop: u32 = 0,
    srdy_mode: enum { auto_ok, stuck_low, stuck_high } = .auto_ok,
    hococr_writes: u32 = 0,

    pub fn read8(self: *FakeRegs, off: usize) u8 {
        return self.mem8[off];
    }
    pub fn write8(self: *FakeRegs, off: usize, val: u8) void {
        self.mem8[off] = val;
        if (off == cgc_usb.off_hococr) self.hococr_writes += 1;
    }
    pub fn write16(self: *FakeRegs, off: usize, val: u16) void {
        if (off == test_prcr) {
            self.prcr_val = val;
        } else if (off == cgc_usb.off_pll2ccr2) {
            self.pll2ccr2 = val;
        }
    }
    pub fn write32(self: *FakeRegs, off: usize, val: u32) void {
        if (off == cgc_usb.off_pll2ccr) self.pll2ccr = val;
    }
    pub fn eval8(self: *FakeRegs, off: usize, iter: u32, cond: bool) bool {
        _ = cond;
        if (self.srdy_mode == .auto_ok) return true;
        if (self.srdy_mode == .stuck_low) return false;
        // stuck_high: first wait (SRDY=1 when SREQ is still set in CKCR) passes on iter 0;
        // second wait (SRDY=0 after SREQ cleared) times out.
        if (off == cgc_usb.off_usbckcr or off == cgc_usb.off_usb60ckcr) {
            return (self.mem8[off] & cgc_usb.usbckcr_sreq) != 0 and iter == 0;
        }
        return false;
    }
    pub fn setMstpStop(self: *FakeRegs, mask: u32) void {
        self.mstp_stop |= mask;
    }
};

const FakeOps = struct {
    clear_err: u16 = 0,
    set_fail_bit: ?u8 = null,

    pub fn waitOscsfClear(self: *FakeOps, bit: u8) u16 {
        _ = bit;
        return self.clear_err;
    }
    pub fn waitOscsfSet(self: *FakeOps, bit: u8) u16 {
        if (self.set_fail_bit) |f| {
            if (f == bit) return cgc_usb.err_hw_timeout;
        }
        return cgc_usb.ok;
    }
    pub fn info(_: *FakeOps, _: [*:0]const u8) void {}
    pub fn infoVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
    pub fn err(_: *FakeOps, _: [*:0]const u8) void {}
    pub fn errVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
};

test "pll2Enable validates arguments and honors idempotency" {
    var regs = FakeRegs{};
    var ops = FakeOps{};
    try std.testing.expectEqual(cgc_usb.err_invalid_arg, cgc_usb.pll2Enable(&regs, &ops, 0, 0, cgc_usb.plodiv_div4));
    try std.testing.expectEqual(cgc_usb.err_invalid_arg, cgc_usb.pll2Enable(&regs, &ops, 80, 4, cgc_usb.plodiv_div4));

    regs.mem8[cgc_usb.off_oscsf] = @as(u8, 1) << cgc_usb.oscsf_pll2sf;
    try std.testing.expectEqual(cgc_usb.ok, cgc_usb.pll2Enable(&regs, &ops, 80, 0, cgc_usb.plodiv_div4));
    try std.testing.expectEqual(@as(u32, 0), regs.pll2ccr);
}

test "pll2Enable full program and stop/lock timeouts keep PRCR locked" {
    var regs = FakeRegs{};
    var ops = FakeOps{};
    try std.testing.expectEqual(cgc_usb.ok, cgc_usb.pll2Enable(&regs, &ops, 80, 2, cgc_usb.plodiv_div4));
    const expected_mul_q: u32 = 80 * 4 + 2;
    try std.testing.expectEqual((expected_mul_q << 6) | 1, regs.pll2ccr);
    try std.testing.expectEqual(@as(u16, 0x0553), regs.pll2ccr2);
    try std.testing.expectEqual(@as(u16, 0xA500), regs.prcr_val);

    ops.clear_err = cgc_usb.err_hw_timeout;
    try std.testing.expectEqual(cgc_usb.err_hw_timeout, cgc_usb.pll2Enable(&regs, &ops, 80, 0, cgc_usb.plodiv_div4));
    try std.testing.expectEqual(@as(u16, 0xA500), regs.prcr_val);

    ops.clear_err = cgc_usb.ok;
    ops.set_fail_bit = cgc_usb.oscsf_pll2sf;
    try std.testing.expectEqual(cgc_usb.err_hw_timeout, cgc_usb.pll2Enable(&regs, &ops, 80, 0, cgc_usb.plodiv_div4));
    try std.testing.expectEqual(@as(u16, 0xA500), regs.prcr_val);
}

test "ensureHocoRunning restarts HCSTP and propagates HOCOSF timeout" {
    var regs = FakeRegs{};
    var ops = FakeOps{};
    regs.mem8[cgc_usb.off_hococr] = cgc_usb.hococr_hcstp_mask;
    try std.testing.expectEqual(cgc_usb.ok, cgc_usb.ensureHocoRunning(&regs, &ops));
    try std.testing.expectEqual(@as(u8, 0), regs.mem8[cgc_usb.off_hococr]);
    try std.testing.expectEqual(@as(u32, 1), regs.hococr_writes);

    // Already running: skips write
    try std.testing.expectEqual(cgc_usb.ok, cgc_usb.ensureHocoRunning(&regs, &ops));
    try std.testing.expectEqual(@as(u32, 1), regs.hococr_writes);

    ops.set_fail_bit = cgc_usb.oscsf_hocosf;
    try std.testing.expectEqual(cgc_usb.err_hw_timeout, cgc_usb.ensureHocoRunning(&regs, &ops));
}

test "usbfsClockEnable covers full path and all failure legs" {
    var regs = FakeRegs{};
    var ops = FakeOps{};

    ops.set_fail_bit = cgc_usb.oscsf_pll2sf;
    try std.testing.expectEqual(cgc_usb.err_hw_timeout, cgc_usb.usbfsClockEnable(&regs, &ops));

    ops.set_fail_bit = cgc_usb.oscsf_hocosf;
    try std.testing.expectEqual(cgc_usb.err_hw_timeout, cgc_usb.usbfsClockEnable(&regs, &ops));

    ops.set_fail_bit = null;
    regs.srdy_mode = .stuck_low;
    try std.testing.expectEqual(cgc_usb.err_hw_timeout, cgc_usb.usbfsClockEnable(&regs, &ops));
    try std.testing.expectEqual(@as(u16, 0xA500), regs.prcr_val);

    regs.srdy_mode = .stuck_high;
    try std.testing.expectEqual(cgc_usb.err_hw_timeout, cgc_usb.usbfsClockEnable(&regs, &ops));
    try std.testing.expectEqual(@as(u16, 0xA500), regs.prcr_val);

    regs = FakeRegs{};
    regs.mem8[cgc_usb.off_hococr] = cgc_usb.hococr_hcstp_mask;
    try std.testing.expectEqual(cgc_usb.ok, cgc_usb.usbfsClockEnable(&regs, &ops));
    try std.testing.expectEqual(cgc_usb.mstpb11_usbfs_mask, regs.mstp_stop);
    try std.testing.expectEqual(cgc_usb.usbfs_div5_code, regs.mem8[cgc_usb.off_usbckdivcr]);
    try std.testing.expectEqual(cgc_usb.usbcksel_pll2p, regs.mem8[cgc_usb.off_usbckcr]);
}

test "usbhsPllEnable covers full path and all failure legs" {
    var regs = FakeRegs{};
    var ops = FakeOps{};
    var ck_probe: u8 = 0;
    var pll_probe: u8 = 0;

    ops.set_fail_bit = cgc_usb.oscsf_moscsf;
    try std.testing.expectEqual(cgc_usb.err_hw_timeout, cgc_usb.usbhsPllEnable(&regs, &ops, &ck_probe, &pll_probe));

    ops.set_fail_bit = cgc_usb.oscsf_pll2sf;
    try std.testing.expectEqual(cgc_usb.err_hw_timeout, cgc_usb.usbhsPllEnable(&regs, &ops, &ck_probe, &pll_probe));

    ops.set_fail_bit = cgc_usb.oscsf_hocosf;
    try std.testing.expectEqual(cgc_usb.err_hw_timeout, cgc_usb.usbhsPllEnable(&regs, &ops, &ck_probe, &pll_probe));

    ops.set_fail_bit = null;
    regs.srdy_mode = .stuck_low;
    try std.testing.expectEqual(cgc_usb.err_hw_timeout, cgc_usb.usbhsPllEnable(&regs, &ops, &ck_probe, &pll_probe));

    regs.srdy_mode = .stuck_high;
    try std.testing.expectEqual(cgc_usb.err_hw_timeout, cgc_usb.usbhsPllEnable(&regs, &ops, &ck_probe, &pll_probe));

    regs = FakeRegs{};
    regs.mem8[cgc_usb.off_hococr] = cgc_usb.hococr_hcstp_mask;
    regs.mem8[cgc_usb.off_oscsf] = 0x48;
    try std.testing.expectEqual(cgc_usb.ok, cgc_usb.usbhsPllEnable(&regs, &ops, &ck_probe, &pll_probe));
    try std.testing.expectEqual(cgc_usb.mstpb12_usbhs_mask, regs.mstp_stop);
    try std.testing.expectEqual(cgc_usb.usbhs_div4_code, regs.mem8[cgc_usb.off_usb60ckdivcr]);
    try std.testing.expectEqual(@as(u8, cgc_usb.usbcksel_pll2p | cgc_usb.usbckcr_srdy), ck_probe);
    try std.testing.expectEqual(@as(u8, 0x48), pll_probe);
}

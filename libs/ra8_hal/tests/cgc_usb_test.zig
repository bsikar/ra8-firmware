//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const cgc_usb = @import("cgc_usb");
const prcr = @import("cgc_usb").off_prcr;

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
        if (off == prcr) {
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

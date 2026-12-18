//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ESWM clock bring-up: ESWCLK = PLL1P/4 (250 MHz), ESWPHYCLK = PLL1P/2
//! (RA8FW-584, was ra8_cgc_eswclk.c). Pure: R_SYSTEM comes in through a
//! `regs` value (read8/write8/write16 by offset) and the HOCO helper, MSTP
//! and logging through an `ops` value. Sequence from FSP bsp_clocks.c
//! bsp_peripheral_clock_set; offsets from inc/ra8_system_regs.h.

const prcr = @import("prcr.zig");

/// R_SYSTEM base and the byte registers this file drives.
pub const system_base: usize = 0x4001_E000;
const off_eswckdivcr: usize = 0x0D5;
const off_eswpckdivcr: usize = 0x0D6;
const off_eswckcr: usize = 0x0DB;
const off_eswpckcr: usize = 0x0DC;
const off_pdctreswm: usize = 0x118;
pub const off_prcr: usize = prcr.addr - system_base;

/// ESWCKCR / ESWPCKCR: CKSEL[3:0], CKSREQ (bit 6), CKSRDY (bit 7).
pub const sel_mask: u8 = 0x0F;
const sel_pll1p: u8 = 5;
pub const sreq: u8 = 1 << 6;
pub const srdy: u8 = 1 << 7;
/// ESWCKDIVCR codes: /2 and /4.
pub const div2: u8 = 1;
const div4: u8 = 2;
/// PDCTRESWM: PDDE (bit 0), PDCSF (bit 6), PDPGSF (bit 7).
const pdde: u8 = 1 << 0;
const pdcsf: u8 = 1 << 6;
const pdpgsf: u8 = 1 << 7;

/// MSTPC28 ETHPHYCLK: (k_ra8_mstp_reg_c << 8) | 28.
const mstp_ethphyclk: u16 = (2 << 8) | 28;
pub const poll_limit: u32 = 200_000;
pub const eswclk_hz: u32 = 250_000_000;

pub const ok: u16 = 0;
pub const hw_timeout: u16 = 0x203;

/// Poll `off` until `regs.eval(off, iter, cond)` returns true, at most
/// poll_limit reads (ra8_hw_wait_flag_set8 / ra8_hw_wait_flag_clear8).
fn wait(regs: anytype, off: usize, mask: u8, set: bool) u16 {
    var i: u32 = 0;
    while (i < poll_limit) : (i += 1) {
        const cond = (regs.read8(off) & mask != 0) == set;
        if (regs.eval(off, i, cond)) return ok;
    }
    return hw_timeout;
}

/// Switch one clock to PLL1P with divider `div`: SREQ, wait SRDY, divider,
/// source|SREQ|SRDY (SRDY in the same write is mandatory), clear SREQ,
/// wait SRDY clear.
fn switchToPll1p(regs: anytype, ckcr: usize, divcr: usize, div: u8) u16 {
    regs.write8(ckcr, regs.read8(ckcr) | sreq);
    const err = wait(regs, ckcr, srdy, true);
    if (err != ok) return err;
    regs.write8(divcr, div);
    regs.write8(ckcr, (sel_pll1p & sel_mask) | sreq | srdy);
    regs.write8(ckcr, regs.read8(ckcr) & ~sreq);
    return wait(regs, ckcr, srdy, false);
}

/// Power the ESWM domain on when it is gated (PDCSF=0, PDPGSF=1), then wait
/// for both status flags to clear outside the PRCR window.
fn powerOnDomain(regs: anytype, ops: anytype) u16 {
    regs.write16(off_prcr, prcr.unlock_lpm);
    const state = regs.read8(off_pdctreswm);
    if (state & pdcsf == 0 and state & pdpgsf != 0) {
        regs.write8(off_pdctreswm, state & ~pdde);
    }
    regs.write16(off_prcr, prcr.lock_all);
    if (wait(regs, off_pdctreswm, pdcsf, false) != ok) {
        ops.err("eswclk: PDCSF stuck");
        return hw_timeout;
    }
    if (wait(regs, off_pdctreswm, pdpgsf, false) != ok) {
        ops.err("eswclk: PDPGSF stuck");
        return hw_timeout;
    }
    return ok;
}

/// ESWCKCR to PLL1P/4, then ESWPCKCR to PLL1P/2, under the CGC unlock.
/// PRCR is re-locked on every path (the C `break` skipped the re-lock).
pub fn programClocks(regs: anytype, ops: anytype) u16 {
    regs.write16(off_prcr, prcr.unlock_cgc);
    defer regs.write16(off_prcr, prcr.lock_all);
    var err = switchToPll1p(regs, off_eswckcr, off_eswckdivcr, div4);
    if (err != ok) {
        ops.err("eswclk: ESWCKCR handshake timeout");
        return err;
    }
    err = switchToPll1p(regs, off_eswpckcr, off_eswpckdivcr, div2);
    if (err != ok) ops.err("eswclk: ESWPCKCR handshake timeout");
    return err;
}

/// ra8_cgc_eswclk_init: HOCO, power domain, MSTPC28, clock switch. On
/// success `hz` becomes 250 MHz; on any error it is left as it was.
pub fn init(regs: anytype, ops: anytype, hz: *u32) u16 {
    ops.info("eswclk init (PLL1P/4 = 250 MHz, eswphyclk PLL1P/2 = 500 MHz)");
    const hoco = ops.hoco();
    if (hoco != ok) {
        ops.err("eswclk: HOCO stabilization timeout");
        return hoco;
    }
    const pd = powerOnDomain(regs, ops);
    if (pd != ok) return pd;
    const mstp = ops.mstpEnable(mstp_ethphyclk);
    if (mstp != ok) {
        ops.err("eswclk: ethphyclk MSTP release failed");
        return mstp;
    }
    const cks = programClocks(regs, ops);
    if (cks != ok) return cks;
    hz.* = eswclk_hz;
    ops.info("eswclk ready");
    return ok;
}

// --- tests ---

const std = @import("std");
const e = @This();

/// R_SYSTEM bytes with the two handshakes modelled: CKSRDY follows CKSREQ
/// and clearing PDDE powers the domain (PDCSF/PDPGSF clear) unless stuck.
const Regs = struct {
    mem: [0x400]u8 = @splat(0),
    prcr: [8]u16 = undefined,
    np: usize = 0,
    ck: [8]u8 = undefined,
    nck: usize = 0,
    stuck_ckcr: usize = 0,
    stuck_pd: u8 = 0,
    pd_writes: usize = 0,
    force_eval: ?bool = null,
    eval_calls: usize = 0,

    pub fn read8(self: *Regs, off: usize) u8 {
        return self.mem[off];
    }
    pub fn write8(self: *Regs, off: usize, value: u8) void {
        var v = value;
        if (off == e.off_eswckcr or off == e.off_eswpckcr) {
            if (off == e.off_eswckcr) {
                self.ck[self.nck] = value;
                self.nck += 1;
            }
            if (off != self.stuck_ckcr) v = if (v & e.sreq != 0) v | e.srdy else v & ~e.srdy;
        }
        if (off == e.off_pdctreswm) {
            self.pd_writes += 1;
            if (v & e.pdde == 0) v &= ~((e.pdcsf | e.pdpgsf) & ~self.stuck_pd);
        }
        self.mem[off] = v;
    }
    pub fn write16(self: *Regs, off: usize, value: u16) void {
        std.debug.assert(off == e.off_prcr);
        self.prcr[self.np] = value;
        self.np += 1;
    }
    pub fn eval(self: *Regs, _: usize, _: u32, cond: bool) bool {
        self.eval_calls += 1;
        return self.force_eval orelse cond;
    }
};

const Ops = struct {
    hoco_err: u16 = e.ok,
    mstp_err: u16 = e.ok,
    mstp_id: u16 = 0,
    infos: usize = 0,
    last_err: ?[]const u8 = null,

    pub fn hoco(self: *Ops) u16 {
        return self.hoco_err;
    }
    pub fn mstpEnable(self: *Ops, id: u16) u16 {
        self.mstp_id = id;
        return self.mstp_err;
    }
    pub fn info(self: *Ops, _: [*:0]const u8) void {
        self.infos += 1;
    }
    pub fn err(self: *Ops, msg: [*:0]const u8) void {
        self.last_err = std.mem.span(msg);
    }
};

/// The reset state: domain gated (PDCSF=0, PDPGSF=1, PDDE=1).
fn gated() Regs {
    var r = Regs{};
    r.mem[e.off_pdctreswm] = e.pdpgsf | e.pdde;
    return r;
}

test "init powers the domain, releases MSTPC28 and switches both clocks" {
    var r = gated();
    var o = Ops{};
    var hz: u32 = 0;
    try std.testing.expectEqual(e.ok, e.init(&r, &o, &hz));
    try std.testing.expectEqual(e.eswclk_hz, hz);
    try std.testing.expectEqual(e.sel_pll1p, r.mem[e.off_eswckcr]);
    try std.testing.expectEqual(e.sel_pll1p, r.mem[e.off_eswpckcr]);
    try std.testing.expectEqual(e.div4, r.mem[e.off_eswckdivcr]);
    try std.testing.expectEqual(e.div2, r.mem[e.off_eswpckdivcr]);
    try std.testing.expectEqual(@as(u8, 0), r.mem[e.off_pdctreswm]);
    try std.testing.expectEqual(e.mstp_ethphyclk, o.mstp_id);
    try std.testing.expectEqual(@as(usize, 2), o.infos);
    try std.testing.expectEqual(@as(?[]const u8, null), o.last_err);
    const want = [_]u16{ 0xA502, 0xA500, 0xA501, 0xA500 };
    try std.testing.expectEqualSlices(u16, &want, r.prcr[0..r.np]);
}

test "the clock switch follows the FSP SREQ/SRDY write order" {
    var r = Regs{};
    r.mem[e.off_eswckcr] = 0x01;
    try std.testing.expectEqual(e.ok, e.switchToPll1p(&r, e.off_eswckcr, e.off_eswckdivcr, e.div4));
    const want = [_]u8{ 0x01 | e.sreq, e.sel_pll1p | e.sreq | e.srdy, e.sel_pll1p | e.srdy };
    try std.testing.expectEqualSlices(u8, &want, r.ck[0..r.nck]);
}

test "a HOCO failure is returned before any register is touched" {
    var r = gated();
    var o = Ops{ .hoco_err = e.hw_timeout };
    var hz: u32 = 7;
    try std.testing.expectEqual(e.hw_timeout, e.init(&r, &o, &hz));
    try std.testing.expectEqual(@as(u32, 7), hz);
    try std.testing.expectEqual(@as(usize, 0), r.np);
    try std.testing.expectEqualStrings("eswclk: HOCO stabilization timeout", o.last_err.?);
}

test "a domain that is already on is not written" {
    var r = Regs{};
    var o = Ops{};
    try std.testing.expectEqual(e.ok, e.powerOnDomain(&r, &o));
    try std.testing.expectEqual(@as(usize, 0), r.pd_writes);
}

test "a stuck PDCSF or PDPGSF times out and names the flag" {
    inline for (.{ .{ e.pdcsf, "eswclk: PDCSF stuck" }, .{ e.pdpgsf, "eswclk: PDPGSF stuck" } }) |c| {
        var r = gated();
        r.mem[e.off_pdctreswm] |= c[0];
        r.stuck_pd = c[0];
        var o = Ops{};
        var hz: u32 = 0;
        try std.testing.expectEqual(e.hw_timeout, e.init(&r, &o, &hz));
        try std.testing.expectEqual(@as(u16, 0), o.mstp_id);
        try std.testing.expectEqualStrings(c[1], o.last_err.?);
    }
}

test "the PDCSF check skips power-on when the domain reports busy" {
    var r = Regs{};
    r.mem[e.off_pdctreswm] = e.pdcsf | e.pdpgsf | e.pdde;
    r.stuck_pd = e.pdcsf;
    var o = Ops{};
    try std.testing.expectEqual(e.hw_timeout, e.powerOnDomain(&r, &o));
    try std.testing.expectEqual(@as(usize, 0), r.pd_writes);
}

test "an MSTP failure is returned and logged" {
    var r = gated();
    var o = Ops{ .mstp_err = 0x104 };
    var hz: u32 = 0;
    try std.testing.expectEqual(@as(u16, 0x104), e.init(&r, &o, &hz));
    try std.testing.expectEqual(@as(u32, 0), hz);
    try std.testing.expectEqualStrings("eswclk: ethphyclk MSTP release failed", o.last_err.?);
}

test "an ESWCKCR handshake timeout re-locks PRCR and leaves ESWPCKCR alone" {
    var r = gated();
    r.stuck_ckcr = e.off_eswckcr;
    var o = Ops{};
    var hz: u32 = 0;
    try std.testing.expectEqual(e.hw_timeout, e.init(&r, &o, &hz));
    try std.testing.expectEqual(@as(u32, 0), hz);
    try std.testing.expectEqual(@as(u8, 0), r.mem[e.off_eswpckcr]);
    try std.testing.expectEqual(@as(u16, 0xA500), r.prcr[r.np - 1]);
    try std.testing.expectEqualStrings("eswclk: ESWCKCR handshake timeout", o.last_err.?);
}

test "an ESWPCKCR handshake timeout is reported after ESWCKCR switched" {
    var r = gated();
    r.stuck_ckcr = e.off_eswpckcr;
    var o = Ops{};
    var hz: u32 = 0;
    try std.testing.expectEqual(e.hw_timeout, e.init(&r, &o, &hz));
    try std.testing.expectEqual(e.sel_pll1p, r.mem[e.off_eswckcr]);
    try std.testing.expectEqual(@as(u16, 0xA500), r.prcr[r.np - 1]);
    try std.testing.expectEqualStrings("eswclk: ESWPCKCR handshake timeout", o.last_err.?);
}

test "wait delegates loop exit to Regs.eval override" {
    var r_ok = gated();
    r_ok.stuck_ckcr = e.off_eswckcr;
    r_ok.force_eval = true;
    var o_ok = Ops{};
    var hz_ok: u32 = 0;
    try std.testing.expectEqual(e.ok, e.init(&r_ok, &o_ok, &hz_ok));
    try std.testing.expectEqual(@as(u32, 250_000_000), hz_ok);
    try std.testing.expect(r_ok.eval_calls > 0);

    var r_fail = gated();
    r_fail.force_eval = false;
    var o_fail = Ops{};
    var hz_fail: u32 = 0;
    try std.testing.expectEqual(e.hw_timeout, e.init(&r_fail, &o_fail, &hz_fail));
    try std.testing.expectEqual(@as(u32, 0), hz_fail);
    try std.testing.expect(r_fail.eval_calls >= e.poll_limit);
}

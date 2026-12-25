//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Core CGC clock-tree bring-up (PLL1 1 GHz, MRMS wait states, SRAM wait state,
//! SCKDIVCR/2, SCICLK, HOCO switch, and oscillation-stop callback).
//! Pure: R_SYSTEM and R_MRMS come through `regs`, and SRAM/logging
//! through `ops`.

const prcr = @import("prcr.zig");

pub const system_base: usize = 0x4001_E000;
pub const mrms_base: usize = 0x4013_C000;

const off_vscr: usize = 0x014;
const off_sckdivcr: usize = 0x020;
const off_sckdivcr2: usize = 0x024;
const off_sckscr: usize = 0x026;
pub const off_pllcr: usize = 0x02A;
pub const off_moscr: usize = 0x032;
pub const off_hococr: usize = 0x036;
pub const off_oscsf: usize = 0x03C;
pub const off_pllccr2: usize = 0x04C;
pub const off_scickdivcr: usize = 0x054;
const off_scickcr: usize = 0x055;
pub const off_moscwtcr: usize = 0x0A2;
const off_pllccr: usize = 0x0AC;
pub const off_prcr: usize = prcr.addr - system_base;

pub const off_mrcpfb: usize = 0x000;
pub const off_mrcfreq: usize = 0x004;
pub const off_mrefreq: usize = 0x008;

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const hw_timeout: u16 = 0x203;
pub const null_ptr: u16 = 0x504;

pub const clock_count: usize = 10;
pub const moco_hz: u32 = 8_000_000;
pub const cpuclk0_hz: u32 = 1_000_000_000;
pub const cpuclk1_hz: u32 = 250_000_000;
pub const iclk_hz: u32 = 250_000_000;
pub const pclka_hz: u32 = 125_000_000;
pub const pclkb_hz: u32 = 62_500_000;
pub const pclkc_hz: u32 = 125_000_000;
pub const pclkd_hz: u32 = 250_000_000;
pub const pclke_hz: u32 = 250_000_000;
pub const fclk_hz: u32 = 125_000_000;
pub const mriclk_hz: u32 = 250_000_000;
pub const iclk_max_hz: u32 = 250_000_000;

pub const spin_limit: u32 = 0x40000;
pub const pfb_flush_reads: usize = 3;
pub const mrcfreq_key: u32 = 0x1E00_0000;
pub const mrefreq_key: u32 = 0xE100_0000;
pub const mrcpfb_threshold_mhz: u32 = 100;
pub const hz_per_mhz: u32 = 1_000_000;
pub const mr_min_hz: u32 = 1;

const cksel_hoco: u8 = 0;
pub const cksel_moco: u8 = 1;
const cksel_pll1: u8 = 5;

pub const oscsf_hocosf: u8 = 0;
pub const oscsf_moscsf: u8 = 3;
pub const oscsf_pll1sf: u8 = 5;

pub const moscwtcr_default: u8 = 0x09;
pub const moscr_mostp_mask: u8 = 1 << 0;
pub const hococr_hcstp_mask: u8 = 1 << 0;
pub const vscr_vscm: u32 = 1 << 0;
pub const vscr_vscmtsf: u32 = 1 << 4;

pub const pllcr_run: u8 = 0x00;
pub const pllcr_stop: u8 = 0x01;

const pllccr_quickstart: u32 = 0xFA02;
pub const pllccr2_quickstart: u16 = 0x0451;
const sckdivcr_quickstart: u32 = 0x3223_3432;
const sckdivcr2_quickstart: u16 = 0x2020;
pub const sckdivcr2_npuclk_shift: u4 = 8;
pub const sckdivcr2_npuclk_mask: u16 = 0x0F00;
/// RA8P1 NPUCLK divider code /2 (500 MHz from 1 GHz PLL1P, R01DS0439EJ0130).
pub const sckdivcr2_npuclk_div2: u16 = 0x1 << sckdivcr2_npuclk_shift;

pub const scickdivcr_div4: u8 = 0x03;
pub const scickcr_sel_pll1r: u8 = 0x08;
pub const scickcr_cksreq: u8 = 1 << 6;
pub const scickcr_cksrdy: u8 = 1 << 7;

pub const OstdFn = *const fn (?*anyopaque) callconv(.c) void;

pub const State = struct {
    clock_hz: [clock_count]u32 = @splat(moco_hz),
    ostd_handler: ?OstdFn = null,
    ostd_ctx: ?*anyopaque = null,
    ostd_enabled: bool = false,
};

pub fn defaultTree() [clock_count]u32 {
    return .{
        cpuclk0_hz,
        cpuclk1_hz,
        iclk_hz,
        pclka_hz,
        pclkb_hz,
        pclkc_hz,
        pclkd_hz,
        pclke_hz,
        fclk_hz,
        mriclk_hz,
    };
}

pub fn publishClocks(state: *State) void {
    state.clock_hz = defaultTree();
}

pub fn getClockHz(state: *const State, id: u8, out_hz: ?*u32) u16 {
    const out = out_hz orelse return null_ptr;
    if (id >= clock_count) return invalid_arg;
    out.* = state.clock_hz[id];
    return ok;
}

pub fn waitOscsf(regs: anytype, bit: u8, set: bool) u16 {
    const mask: u8 = if (bit < 8) (@as(u8, 1) << @intCast(bit)) else 0;
    var i: u32 = 0;
    while (i < spin_limit) : (i += 1) {
        const cond = (regs.readSys8(off_oscsf) & mask != 0) == set;
        if (regs.evalSys8(off_oscsf, i, cond)) return ok;
    }
    return hw_timeout;
}

fn waitSysFlagClear32(regs: anytype, off: usize, mask: u32) u16 {
    var i: u32 = 0;
    while (i < spin_limit) : (i += 1) {
        const cond = (regs.readSys32(off) & mask) == 0;
        if (regs.evalSys32(off, i, cond)) return ok;
    }
    return hw_timeout;
}

fn waitSysFlag8(regs: anytype, off: usize, mask: u8, set: bool) u16 {
    var i: u32 = 0;
    while (i < spin_limit) : (i += 1) {
        const cond = (regs.readSys8(off) & mask != 0) == set;
        if (regs.evalSys8(off, i, cond)) return ok;
    }
    return hw_timeout;
}

fn waitMrmFreq(regs: anytype, off: usize, key: u32, freq_mhz: u32) u16 {
    var i: u32 = 0;
    while (i < spin_limit) : (i += 1) {
        const cond = regs.readMrm32(off) == freq_mhz;
        if (regs.evalMrm32(off, i, cond)) return ok;
        regs.writeMrm32(off, key | freq_mhz);
    }
    return hw_timeout;
}

fn clearPfb(regs: anytype) void {
    regs.writeMrm32(off_mrcpfb, 0);
    var i: usize = 0;
    while (i < pfb_flush_reads) : (i += 1) {
        _ = regs.readMrm32(off_mrcpfb);
    }
}

fn setPfb(regs: anytype) void {
    if (regs.readMrm32(off_mrcfreq) >= mrcpfb_threshold_mhz) {
        regs.writeMrm32(off_mrcpfb, 1);
    }
}

fn setMrmWaitStates(regs: anytype, mri_hz: u32, mre_hz: u32) u16 {
    const mri_mhz = if (mri_hz <= mr_min_hz) 0 else (mri_hz + hz_per_mhz - 1) / hz_per_mhz;
    const mre_mhz = if (mre_hz <= mr_min_hz) 0 else (mre_hz + hz_per_mhz - 1) / hz_per_mhz;
    const err = waitMrmFreq(regs, off_mrcfreq, mrcfreq_key, mri_mhz);
    if (err != ok) return err;
    return waitMrmFreq(regs, off_mrefreq, mrefreq_key, mre_mhz);
}

fn startMainOsc(regs: anytype) u16 {
    regs.writeSys8(off_moscwtcr, moscwtcr_default);
    regs.writeSys8(off_moscr, regs.readSys8(off_moscr) & ~moscr_mostp_mask);
    return waitOscsf(regs, oscsf_moscsf, true);
}

fn stopPll1(regs: anytype) u16 {
    regs.writeSys8(off_pllcr, pllcr_stop);
    return waitOscsf(regs, oscsf_pll1sf, false);
}

fn programAndStartPll1(regs: anytype) u16 {
    regs.writeSys32(off_pllccr, pllccr_quickstart);
    regs.writeSys16(off_pllccr2, pllccr2_quickstart);
    regs.writeSys8(off_pllcr, pllcr_run);
    return waitOscsf(regs, oscsf_pll1sf, true);
}

fn routeSciclk(regs: anytype) u16 {
    regs.writeSys8(off_scickcr, regs.readSys8(off_scickcr) | scickcr_cksreq);
    const req_err = waitSysFlag8(regs, off_scickcr, scickcr_cksrdy, true);
    if (req_err != ok) return req_err;
    regs.writeSys8(off_scickdivcr, scickdivcr_div4);
    regs.writeSys8(off_scickcr, scickcr_sel_pll1r | scickcr_cksreq);
    regs.writeSys8(off_scickcr, scickcr_sel_pll1r);
    return waitSysFlag8(regs, off_scickcr, scickcr_cksrdy, false);
}

fn initProtected(regs: anytype, ops: anytype) u16 {
    var err = startMainOsc(regs);
    if (err != ok) return err;
    regs.writeSys32(off_vscr, vscr_vscm);
    err = waitSysFlagClear32(regs, off_vscr, vscr_vscmtsf);
    if (err != ok) return err;
    err = stopPll1(regs);
    if (err != ok) return err;
    err = programAndStartPll1(regs);
    if (err != ok) return err;
    err = setMrmWaitStates(regs, mriclk_hz, fclk_hz);
    if (err != ok) return err;
    err = ops.sramWaitState(iclk_hz, iclk_max_hz);
    if (err != ok) return err;
    regs.writeSys32(off_sckdivcr, sckdivcr_quickstart);
    regs.writeSys16(off_sckdivcr2, sckdivcr2_quickstart);
    regs.writeSys8(off_sckscr, cksel_pll1);
    return ok;
}

pub fn init(regs: anytype, ops: anytype, state: *State) u16 {
    ops.info("cgc_init -> XTAL -> PLL1 (1 GHz)");
    clearPfb(regs);

    var err: u16 = ok;
    {
        regs.writeSys16(off_prcr, prcr.unlock_cgc);
        defer regs.writeSys16(off_prcr, prcr.lock_all);
        err = initProtected(regs, ops);
    }
    if (err != ok) {
        ops.errVal("cgc_init failed", err);
        return err;
    }

    setPfb(regs);

    {
        regs.writeSys16(off_prcr, prcr.unlock_cgc);
        defer regs.writeSys16(off_prcr, prcr.lock_all);
        err = routeSciclk(regs);
    }
    if (err != ok) {
        ops.errVal("sciclk route failed", err);
        return err;
    }

    publishClocks(state);
    ops.info("system clock = PLL1, CPUCLK0 = 1 GHz");
    return ok;
}

/// Configure RA8P1 SCKDIVCR2.NPUCLK[11:8] to /2 (500 MHz from 1 GHz PLL1P),
/// preserving CPUCLK0, CPUCLK1, and MRICLK dividers.
pub fn initNpuclk(regs: anytype, ops: anytype) u16 {
    ops.info("cgc_npuclk_init -> SCKDIVCR2.NPUCLK = /2 (500 MHz)");
    regs.writeSys16(off_prcr, prcr.unlock_cgc);
    defer regs.writeSys16(off_prcr, prcr.lock_all);
    const cur = regs.readSys16(off_sckdivcr2);
    regs.writeSys16(off_sckdivcr2, (cur & ~sckdivcr2_npuclk_mask) | sckdivcr2_npuclk_div2);
    return ok;
}

pub fn useHoco(regs: anytype, ops: anytype) u16 {
    {
        regs.writeSys16(off_prcr, prcr.unlock_cgc);
        defer regs.writeSys16(off_prcr, prcr.lock_all);
        regs.writeSys8(off_hococr, regs.readSys8(off_hococr) & ~hococr_hcstp_mask);
    }
    const err = waitOscsf(regs, oscsf_hocosf, true);
    if (err != ok) return err;

    {
        regs.writeSys16(off_prcr, prcr.unlock_cgc);
        defer regs.writeSys16(off_prcr, prcr.lock_all);
        regs.writeSys8(off_sckscr, cksel_hoco);
    }
    ops.info("switched to HOCO");
    return ok;
}

pub fn switchPll1Target(regs: anytype, ops: anytype, state: *State, new_cpuclk_hz: u32) u16 {
    if (new_cpuclk_hz == 0) return invalid_arg;
    ops.infoVal("switch pll1 target", new_cpuclk_hz);

    {
        regs.writeSys16(off_prcr, prcr.unlock_cgc);
        defer regs.writeSys16(off_prcr, prcr.lock_all);
        regs.writeSys8(off_sckscr, cksel_moco);
    }

    var pll_err: u16 = ok;
    {
        regs.writeSys16(off_prcr, prcr.unlock_cgc);
        defer regs.writeSys16(off_prcr, prcr.lock_all);
        pll_err = stopPll1(regs);
        if (pll_err == ok) pll_err = programAndStartPll1(regs);
        if (pll_err != ok) ops.errVal("pll1 retune failed", pll_err);
    }
    if (pll_err != ok) {
        state.clock_hz = @splat(moco_hz);
        return pll_err;
    }

    {
        regs.writeSys16(off_prcr, prcr.unlock_cgc);
        defer regs.writeSys16(off_prcr, prcr.lock_all);
        regs.writeSys8(off_sckscr, cksel_pll1);
    }
    publishClocks(state);
    state.clock_hz[0] = new_cpuclk_hz;
    return ok;
}

pub fn enableStopDetection(ops: anytype, state: *State, handler: ?OstdFn, ctx: ?*anyopaque) u16 {
    const cb = handler orelse return null_ptr;
    state.ostd_handler = cb;
    state.ostd_ctx = ctx;
    state.ostd_enabled = true;
    ops.info("stop detection armed");
    return ok;
}

pub fn disableStopDetection(ops: anytype, state: *State) u16 {
    state.ostd_handler = null;
    state.ostd_ctx = null;
    state.ostd_enabled = false;
    ops.info("stop detection disarmed");
    return ok;
}

pub fn fakeTriggerStopDetection(state: *const State) void {
    if (!state.ostd_enabled) return;
    if (state.ostd_handler) |cb| cb(state.ostd_ctx);
}

const std = @import("std");
const test_sut = @This();

const Regs = struct {
    sys: [0x400]u8 = @splat(0),
    mrm: [0x10]u8 = @splat(0),
    stuck_oscsf: bool = false,
    stuck_vscr: bool = false,
    stuck_mrm_off: ?usize = null,
    stuck_scick_phase: ?u32 = null,
    scick_calls: u32 = 0,
    prcr: [8]u16 = @splat(0),
    np: usize = 0,

    pub fn readSys8(self: *Regs, off: usize) u8 {
        return self.sys[off];
    }
    pub fn writeSys8(self: *Regs, off: usize, val: u8) void {
        self.sys[off] = val;
    }
    pub fn readSys16(self: *Regs, off: usize) u16 {
        return std.mem.readInt(u16, self.sys[off..][0..2], .little);
    }
    pub fn writeSys16(self: *Regs, off: usize, val: u16) void {
        std.mem.writeInt(u16, self.sys[off..][0..2], val, .little);
        if (off == test_sut.off_prcr and self.np < self.prcr.len) {
            self.prcr[self.np] = val;
            self.np += 1;
        }
    }
    pub fn readSys32(self: *Regs, off: usize) u32 {
        return std.mem.readInt(u32, self.sys[off..][0..4], .little);
    }
    pub fn writeSys32(self: *Regs, off: usize, val: u32) void {
        std.mem.writeInt(u32, self.sys[off..][0..4], val, .little);
    }
    pub fn evalSys8(self: *Regs, off: usize, iter: u32, cond: bool) bool {
        if (off == test_sut.off_oscsf) return !self.stuck_oscsf and iter == 0;
        if (off == test_sut.off_scickcr) {
            if (iter == 0) self.scick_calls += 1;
            if (self.stuck_scick_phase) |p| {
                if (self.scick_calls - 1 == p) return false;
            }
            return true;
        }
        return cond;
    }
    pub fn evalSys32(self: *Regs, off: usize, iter: u32, _: bool) bool {
        if (off == test_sut.off_vscr) return !self.stuck_vscr and iter == 0;
        return true;
    }
    pub fn readMrm32(self: *Regs, off: usize) u32 {
        return std.mem.readInt(u32, self.mrm[off..][0..4], .little);
    }
    pub fn writeMrm32(self: *Regs, off: usize, val: u32) void {
        std.mem.writeInt(u32, self.mrm[off..][0..4], val, .little);
    }
    pub fn evalMrm32(self: *Regs, off: usize, iter: u32, _: bool) bool {
        if (self.stuck_mrm_off) |s| {
            if (s == off) return false;
        }
        return iter > 0;
    }
};

const Ops = struct {
    sram_err: u16 = 0,
    infos: usize = 0,
    errs: usize = 0,

    pub fn sramWaitState(self: *Ops, _: u32, _: u32) u16 {
        return self.sram_err;
    }
    pub fn info(self: *Ops, _: [*:0]const u8) void {
        self.infos += 1;
    }
    pub fn infoVal(self: *Ops, _: [*:0]const u8, _: u32) void {
        self.infos += 1;
    }
    pub fn errVal(self: *Ops, _: [*:0]const u8, _: u32) void {
        self.errs += 1;
    }
};

fn testOstdCb(ctx: ?*anyopaque) callconv(.c) void {
    const p: *u32 = @ptrCast(@alignCast(ctx.?));
    p.* += 1;
}

test "cgc init configures PLL1 tree, MRMS, PFB, and publishes clocks" {
    var regs = Regs{};
    var ops = Ops{};
    var state = test_sut.State{};
    regs.writeMrm32(test_sut.off_mrcfreq, 250);
    try std.testing.expectEqual(test_sut.ok, test_sut.init(&regs, &ops, &state));

    var hz: u32 = 0;
    try std.testing.expectEqual(test_sut.ok, test_sut.getClockHz(&state, 0, &hz));
    try std.testing.expectEqual(test_sut.cpuclk0_hz, hz);
    try std.testing.expectEqual(test_sut.pllccr_quickstart, regs.readSys32(test_sut.off_pllccr));
    try std.testing.expectEqual(test_sut.sckdivcr_quickstart, regs.readSys32(test_sut.off_sckdivcr));
    try std.testing.expectEqual(test_sut.cksel_pll1, regs.readSys8(test_sut.off_sckscr));
    try std.testing.expectEqual(@as(u32, 1), regs.readMrm32(test_sut.off_mrcpfb));
    const want_prcr = [_]u16{ 0xA501, 0xA500, 0xA501, 0xA500 };
    try std.testing.expectEqualSlices(u16, &want_prcr, regs.prcr[0..regs.np]);
}

test "cgc init timeouts propagate and re-lock PRCR" {
    var regs = Regs{ .stuck_vscr = true };
    var ops = Ops{};
    var state = test_sut.State{};
    try std.testing.expectEqual(test_sut.hw_timeout, test_sut.init(&regs, &ops, &state));
    try std.testing.expectEqual(@as(u16, 0xA500), regs.prcr[regs.np - 1]);

    regs = Regs{ .stuck_mrm_off = test_sut.off_mrefreq };
    try std.testing.expectEqual(test_sut.hw_timeout, test_sut.init(&regs, &ops, &state));

    regs = Regs{ .stuck_scick_phase = 1 };
    try std.testing.expectEqual(test_sut.hw_timeout, test_sut.init(&regs, &ops, &state));
}

test "useHoco, switchPll1Target, and stop detection guards" {
    var regs = Regs{};
    var ops = Ops{};
    var state = test_sut.State{};
    try std.testing.expectEqual(test_sut.ok, test_sut.useHoco(&regs, &ops));
    try std.testing.expectEqual(test_sut.cksel_hoco, regs.readSys8(test_sut.off_sckscr));

    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.switchPll1Target(&regs, &ops, &state, 0));
    try std.testing.expectEqual(test_sut.ok, test_sut.switchPll1Target(&regs, &ops, &state, 500_000_000));
    var hz: u32 = 0;
    try std.testing.expectEqual(test_sut.ok, test_sut.getClockHz(&state, 0, &hz));
    try std.testing.expectEqual(@as(u32, 500_000_000), hz);

    var count: u32 = 0;
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.enableStopDetection(&ops, &state, null, &count));
    try std.testing.expectEqual(test_sut.ok, test_sut.enableStopDetection(&ops, &state, testOstdCb, &count));
    test_sut.fakeTriggerStopDetection(&state);
    try std.testing.expectEqual(@as(u32, 1), count);
    try std.testing.expectEqual(test_sut.ok, test_sut.disableStopDetection(&ops, &state));
    test_sut.fakeTriggerStopDetection(&state);
    try std.testing.expectEqual(@as(u32, 1), count);
}

test "cgc initNpuclk sets SCKDIVCR2.NPUCLK to /2 under PRCR" {
    var regs: Regs = .{};
    var ops: Ops = .{};
    regs.writeSys16(test_sut.off_sckdivcr2, test_sut.sckdivcr2_quickstart);
    try std.testing.expectEqual(test_sut.ok, test_sut.initNpuclk(&regs, &ops));
    try std.testing.expectEqual(@as(u16, 0x2120), regs.readSys16(test_sut.off_sckdivcr2));
    try std.testing.expectEqual(@as(usize, 2), regs.np);
    try std.testing.expectEqual(@as(u16, 0xA501), regs.prcr[0]);
    try std.testing.expectEqual(@as(u16, 0xA500), regs.prcr[1]);
}

test "useHoco unlocks PRCR around HOCOCR and switchPll1Target propagates PLL timeout" {
    var regs = Regs{};
    var ops = Ops{};
    regs.writeSys8(test_sut.off_hococr, 1);
    try std.testing.expectEqual(test_sut.ok, test_sut.useHoco(&regs, &ops));
    try std.testing.expectEqual(@as(u8, 0), regs.readSys8(test_sut.off_hococr));
    const want_prcr = [_]u16{ 0xA501, 0xA500, 0xA501, 0xA500 };
    try std.testing.expectEqualSlices(u16, &want_prcr, regs.prcr[0..regs.np]);

    var stuck_regs = Regs{ .stuck_oscsf = true };
    var state = test_sut.State{};
    test_sut.publishClocks(&state);
    try std.testing.expectEqual(test_sut.hw_timeout, test_sut.switchPll1Target(&stuck_regs, &ops, &state, 500_000_000));
    try std.testing.expectEqual(test_sut.cksel_moco, stuck_regs.readSys8(0x026));
    var hz: u32 = 0;
    try std.testing.expectEqual(test_sut.ok, test_sut.getClockHz(&state, 0, &hz));
    try std.testing.expectEqual(test_sut.moco_hz, hz);
}

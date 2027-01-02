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
pub const off_ostdcr: usize = 0x040;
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
pub const hoco_hz: u32 = 48_000_000;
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
/// VSCR is an 8-bit register at SYSC+0x014 protected by PRCR.PRC1 (HUM Ch 11/13, RA8FW-2457).
pub const vscr_vscm: u8 = 1 << 0;
pub const vscr_vscmtsf: u8 = 1 << 4;
pub const unlock_cgc_lpm: u16 = prcr.key | prcr.grp0_cgc | prcr.grp1_lpm;

/// SYSC.OSTDCR (0x040, PRCR.PRC0): OSTDE[7] enables main oscillation stop
/// detection; OSTDIE[0] enables the oscillation stop interrupt (HUM p 346, RA8FW-2462).
pub const ostdcr_ostde: u8 = 1 << 7;
pub const ostdcr_ostdie: u8 = 1 << 0;
pub const ostdcr_enable: u8 = ostdcr_ostde | ostdcr_ostdie;

pub const pllcr_run: u8 = 0x00;
pub const pllcr_stop: u8 = 0x01;

/// Exact 1000 MHz PLL1P from 24 MHz XTAL: PLIDIV=/3 (0x2 -> 8 MHz ref),
/// PLLMUL = 249 (0xF9 -> x250 = 2000 MHz VCO), PLL1P=/2 -> 1000 MHz (RA8FW-2457).
const pllccr_quickstart: u32 = 0xF902;
pub const pllccr2_quickstart: u16 = 0x0451;
const sckdivcr_quickstart: u32 = 0x3223_3432;
/// SCKDIVCR2: MRICK=/4 (2), [11:8]=/4 (2, matching MRICK rule & safe 250 MHz NPUCLK),
/// CPUCK1=/4 (2), CPUCK=/1 (0) (RA8FW-2457).
const sckdivcr2_quickstart: u16 = 0x2220;
const sckdivcr2_cpuck_mask: u16 = 0x000F;
const pllccr_pllmul_shift: u5 = 8;
const pllccr_pllmul_mask: u32 = 0x03FF << pllccr_pllmul_shift;
const pll1_ref_hz: u32 = 8_000_000;
const pll1p_div: u32 = 2;
const pll1_step_hz: u32 = pll1_ref_hz / pll1p_div; // 4 MHz per PLLMUL step
const pll1_mul_min: u32 = 149; // 150 * 8 MHz = 1200 MHz VCO -> 600 MHz PLL1P
const pll1_mul_max: u32 = 299; // 300 * 8 MHz = 2400 MHz VCO -> 1200 MHz PLL1P
pub const sckdivcr2_npuclk_shift: u4 = 8;
pub const sckdivcr2_npuclk_mask: u16 = 0x0F00;
/// RA8P1 NPUCLK divider code /2 (500 MHz from 1 GHz PLL1P, R01DS0439EJ0130).
pub const sckdivcr2_npuclk_div2: u16 = 0x1 << sckdivcr2_npuclk_shift;

pub const scickdivcr_div4: u8 = 0x03;
pub const scickcr_sel_pll1r: u8 = 0x08;
pub const scickcr_cksreq: u8 = 1 << 6;
pub const scickcr_cksrdy: u8 = 1 << 7;

pub const OstdFn = *const fn (?*anyopaque) void;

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

pub fn dividerValue(code: u4) u32 {
    return switch (code) {
        0 => 1,
        1 => 2,
        2 => 4,
        3 => 8,
        4 => 16,
        5 => 32,
        6 => 64,
        else => 1,
    };
}

pub fn publishTreeFromSource(state: *State, src_hz: u32, sckdivcr: u32, sckdivcr2: u16) void {
    const fck_div = dividerValue(@truncate(sckdivcr >> 28));
    const ick_div = dividerValue(@truncate(sckdivcr >> 24));
    const pcke_div = dividerValue(@truncate(sckdivcr >> 20));
    const pcka_div = dividerValue(@truncate(sckdivcr >> 16));
    const pckb_div = dividerValue(@truncate(sckdivcr >> 8));
    const pckc_div = dividerValue(@truncate(sckdivcr >> 4));
    const pckd_div = dividerValue(@truncate(sckdivcr));
    const cpuck0_div = dividerValue(@truncate(sckdivcr2));
    const cpuck1_div = dividerValue(@truncate(sckdivcr2 >> 4));
    const mrick_div = dividerValue(@truncate(sckdivcr2 >> 12));
    state.clock_hz = .{
        src_hz / cpuck0_div,
        src_hz / cpuck1_div,
        src_hz / ick_div,
        src_hz / pcka_div,
        src_hz / pckb_div,
        src_hz / pckc_div,
        src_hz / pckd_div,
        src_hz / pcke_div,
        src_hz / fck_div,
        src_hz / mrick_div,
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

fn programAndStartPll1With(regs: anytype, pllccr_val: u32) u16 {
    regs.writeSys32(off_pllccr, pllccr_val);
    regs.writeSys16(off_pllccr2, pllccr2_quickstart);
    regs.writeSys8(off_pllcr, pllcr_run);
    return waitOscsf(regs, oscsf_pll1sf, true);
}

fn programAndStartPll1(regs: anytype) u16 {
    return programAndStartPll1With(regs, pllccr_quickstart);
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
    {
        // Quiesce Cortex-M85 L1 caches and MSCR.{ICACTIVE,DCACTIVE} across the
        // VSCR voltage-scaling transition (Renesas TN-RA*-A0151B/E).
        const saved_caches = ops.quiesceCachesForVscr();
        defer ops.restoreCachesAfterVscr(saved_caches);
        regs.writeSys8(off_vscr, vscr_vscm);
        err = waitSysFlag8(regs, off_vscr, vscr_vscmtsf, false);
    }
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
        // Unlock both PRC0 (CGC) and PRC1 (VSCR) across initProtected (RA8FW-2457).
        regs.writeSys16(off_prcr, unlock_cgc_lpm);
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

pub fn useHoco(regs: anytype, ops: anytype, state: *State) u16 {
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
    publishTreeFromSource(state, hoco_hz, regs.readSys32(off_sckdivcr), regs.readSys16(off_sckdivcr2));
    ops.info("switched to HOCO");
    return ok;
}

const Pll1Plan = struct {
    pllccr: u32,
    cpuck_div_code: u4,
    pll1p_hz: u32,
};

/// Solve for a valid PLL1P + SCKDIVCR2.CPUCLK0 divider achieving `target_hz`.
/// Prefers keeping PLL1P at 1 GHz when an exact power-of-2 CPUCLK0 divider
/// exists (preserving all bus clocks); otherwise retunes PLLMUL within the
/// VCO envelope [1200 MHz, 2400 MHz] (PLL1P [600 MHz, 1000 MHz], 4 MHz step).
pub fn planPll1Target(target_hz: u32) ?Pll1Plan {
    if (target_hz == 0 or target_hz > cpuclk0_hz) return null;
    var code: u4 = 0;
    while (code <= 6) : (code += 1) {
        const div = dividerValue(code);
        if (cpuclk0_hz / div == target_hz and cpuclk0_hz % div == 0) {
            return .{ .pllccr = pllccr_quickstart, .cpuck_div_code = code, .pll1p_hz = cpuclk0_hz };
        }
    }
    code = 0;
    while (code <= 6) : (code += 1) {
        const div = dividerValue(code);
        const need_pll1p: u64 = @as(u64, target_hz) * @as(u64, div);
        if (need_pll1p < @as(u64, pll1_mul_min + 1) * pll1_step_hz or need_pll1p > cpuclk0_hz) continue;
        const mul_plus_1: u32 = @intCast((need_pll1p + pll1_step_hz / 2) / pll1_step_hz);
        if (mul_plus_1 < pll1_mul_min + 1 or mul_plus_1 > pll1_mul_max + 1) continue;
        const pllmul: u32 = mul_plus_1 - 1;
        const pllccr_val = (pllccr_quickstart & ~pllccr_pllmul_mask) | ((pllmul << pllccr_pllmul_shift) & pllccr_pllmul_mask);
        return .{ .pllccr = pllccr_val, .cpuck_div_code = code, .pll1p_hz = mul_plus_1 * pll1_step_hz };
    }
    return null;
}

pub fn switchPll1Target(regs: anytype, ops: anytype, state: *State, new_cpuclk_hz: u32) u16 {
    const plan = planPll1Target(new_cpuclk_hz) orelse return invalid_arg;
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
        if (pll_err == ok) pll_err = programAndStartPll1With(regs, plan.pllccr);
        if (pll_err != ok) ops.errVal("pll1 retune failed", pll_err);
    }
    if (pll_err != ok) {
        state.clock_hz = @splat(moco_hz);
        return pll_err;
    }

    const cur_div1 = regs.readSys32(off_sckdivcr);
    const sckdivcr_val = if (cur_div1 == 0) sckdivcr_quickstart else cur_div1;
    const cur_div2 = regs.readSys16(off_sckdivcr2);
    const base_div2 = if (cur_div2 == 0) sckdivcr2_quickstart else cur_div2;
    const new_div2 = (base_div2 & ~sckdivcr2_cpuck_mask) | @as(u16, plan.cpuck_div_code);
    {
        regs.writeSys16(off_prcr, prcr.unlock_cgc);
        defer regs.writeSys16(off_prcr, prcr.lock_all);
        regs.writeSys32(off_sckdivcr, sckdivcr_val);
        regs.writeSys16(off_sckdivcr2, new_div2);
        regs.writeSys8(off_sckscr, cksel_pll1);
    }
    publishTreeFromSource(state, plan.pll1p_hz, sckdivcr_val, new_div2);
    return ok;
}

pub fn enableStopDetection(regs: anytype, ops: anytype, state: *State, handler: ?OstdFn, ctx: ?*anyopaque) u16 {
    const cb = handler orelse return null_ptr;
    state.ostd_handler = cb;
    state.ostd_ctx = ctx;
    state.ostd_enabled = true;
    {
        regs.writeSys16(off_prcr, prcr.unlock_cgc);
        defer regs.writeSys16(off_prcr, prcr.lock_all);
        regs.writeSys8(off_ostdcr, ostdcr_enable);
    }
    ops.info("stop detection armed");
    return ok;
}

pub fn disableStopDetection(regs: anytype, ops: anytype, state: *State) u16 {
    {
        regs.writeSys16(off_prcr, prcr.unlock_cgc);
        defer regs.writeSys16(off_prcr, prcr.lock_all);
        regs.writeSys8(off_ostdcr, 0);
    }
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
    ops_ref: ?*const Ops = null,
    vscr_wrote_while_quiesced: bool = false,
    vscr_polled_while_quiesced: bool = false,

    pub fn readSys8(self: *Regs, off: usize) u8 {
        return self.sys[off];
    }
    pub fn writeSys8(self: *Regs, off: usize, val: u8) void {
        self.sys[off] = val;
        if (off == test_sut.off_vscr) {
            if (self.ops_ref) |o| self.vscr_wrote_while_quiesced = o.vscr_quiesced;
        }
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
        if (off == test_sut.off_vscr) {
            if (self.ops_ref) |o| self.vscr_polled_while_quiesced = o.vscr_quiesced;
            return !self.stuck_vscr and iter == 0;
        }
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
    vscr_quiesced: bool = false,
    quiesce_calls: usize = 0,
    restore_calls: usize = 0,

    pub fn quiesceCachesForVscr(self: *Ops) bool {
        self.vscr_quiesced = true;
        self.quiesce_calls += 1;
        return true;
    }
    pub fn restoreCachesAfterVscr(self: *Ops, saved: bool) void {
        std.debug.assert(saved);
        self.vscr_quiesced = false;
        self.restore_calls += 1;
    }
    pub fn sramWaitState(self: *Ops, _: u32, _: u32) u16 {
        return self.sram_err;
    }
    pub fn info(self: *Ops, _: [:0]const u8) void {
        self.infos += 1;
    }
    pub fn infoVal(self: *Ops, _: [:0]const u8, _: u32) void {
        self.infos += 1;
    }
    pub fn errVal(self: *Ops, _: [:0]const u8, _: u32) void {
        self.errs += 1;
    }
};

fn testOstdCb(ctx: ?*anyopaque) void {
    const p: *u32 = @ptrCast(@alignCast(ctx.?));
    p.* += 1;
}

test "cgc init configures PLL1 tree, MRMS, PFB, and publishes clocks" {
    var ops = Ops{};
    var regs = Regs{ .ops_ref = &ops };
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
    try std.testing.expectEqual(@as(u32, 0xF902), regs.readSys32(test_sut.off_pllccr));
    try std.testing.expectEqual(@as(u16, 0x2220), regs.readSys16(test_sut.off_sckdivcr2));
    try std.testing.expectEqual(test_sut.vscr_vscm, regs.readSys8(test_sut.off_vscr));
    // Adjacent bytes at 0x015..0x017 must not be clobbered by an 8-bit VSCR write.
    try std.testing.expectEqual(@as(u8, 0), regs.readSys8(test_sut.off_vscr + 1));
    const want_prcr = [_]u16{ 0xA503, 0xA500, 0xA501, 0xA500 };
    try std.testing.expectEqualSlices(u16, &want_prcr, regs.prcr[0..regs.np]);
    try std.testing.expectEqual(@as(usize, 1), ops.quiesce_calls);
    try std.testing.expectEqual(@as(usize, 1), ops.restore_calls);
    try std.testing.expect(regs.vscr_wrote_while_quiesced);
    try std.testing.expect(regs.vscr_polled_while_quiesced);
    try std.testing.expect(!ops.vscr_quiesced);
}

test "cgc init timeouts propagate and re-lock PRCR" {
    var regs = Regs{ .stuck_vscr = true };
    var ops = Ops{};
    var state = test_sut.State{};
    try std.testing.expectEqual(test_sut.hw_timeout, test_sut.init(&regs, &ops, &state));
    try std.testing.expectEqual(@as(u16, 0xA500), regs.prcr[regs.np - 1]);
    try std.testing.expectEqual(@as(usize, 1), ops.quiesce_calls);
    try std.testing.expectEqual(@as(usize, 1), ops.restore_calls);
    try std.testing.expect(!ops.vscr_quiesced);

    regs = Regs{ .stuck_mrm_off = test_sut.off_mrefreq };
    try std.testing.expectEqual(test_sut.hw_timeout, test_sut.init(&regs, &ops, &state));

    regs = Regs{ .stuck_scick_phase = 1 };
    try std.testing.expectEqual(test_sut.hw_timeout, test_sut.init(&regs, &ops, &state));
}

test "useHoco, switchPll1Target, and stop detection guards" {
    var regs = Regs{};
    var ops = Ops{};
    var state = test_sut.State{};
    try std.testing.expectEqual(test_sut.ok, test_sut.useHoco(&regs, &ops, &state));
    try std.testing.expectEqual(test_sut.cksel_hoco, regs.readSys8(test_sut.off_sckscr));
    var hz: u32 = 0;
    try std.testing.expectEqual(test_sut.ok, test_sut.getClockHz(&state, 0, &hz));
    try std.testing.expectEqual(test_sut.hoco_hz, hz);

    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.switchPll1Target(&regs, &ops, &state, 0));
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.switchPll1Target(&regs, &ops, &state, 1_500_000_000));
    try std.testing.expectEqual(test_sut.ok, test_sut.switchPll1Target(&regs, &ops, &state, 500_000_000));
    try std.testing.expectEqual(test_sut.ok, test_sut.getClockHz(&state, 0, &hz));
    try std.testing.expectEqual(@as(u32, 500_000_000), hz);
    try std.testing.expectEqual(@as(u16, 0x2221), regs.readSys16(test_sut.off_sckdivcr2));

    // Non-power-of-two target retunes PLLMUL and updates all derived bus clocks.
    try std.testing.expectEqual(test_sut.ok, test_sut.switchPll1Target(&regs, &ops, &state, 800_000_000));
    try std.testing.expectEqual(test_sut.ok, test_sut.getClockHz(&state, 0, &hz));
    try std.testing.expectEqual(@as(u32, 800_000_000), hz);
    try std.testing.expectEqual(@as(u32, (199 << 8) | 0x02), regs.readSys32(test_sut.off_pllccr));
    try std.testing.expectEqual(test_sut.ok, test_sut.getClockHz(&state, 2, &hz));
    try std.testing.expectEqual(@as(u32, 200_000_000), hz);

    var count: u32 = 0;
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.enableStopDetection(&regs, &ops, &state, null, &count));
    try std.testing.expectEqual(test_sut.ok, test_sut.enableStopDetection(&regs, &ops, &state, testOstdCb, &count));
    try std.testing.expectEqual(test_sut.ostdcr_enable, regs.readSys8(test_sut.off_ostdcr));
    test_sut.fakeTriggerStopDetection(&state);
    try std.testing.expectEqual(@as(u32, 1), count);
    try std.testing.expectEqual(test_sut.ok, test_sut.disableStopDetection(&regs, &ops, &state));
    try std.testing.expectEqual(@as(u8, 0), regs.readSys8(test_sut.off_ostdcr));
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
    var hoco_state = test_sut.State{};
    regs.writeSys8(test_sut.off_hococr, 1);
    try std.testing.expectEqual(test_sut.ok, test_sut.useHoco(&regs, &ops, &hoco_state));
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

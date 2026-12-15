//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Core CGC clock-tree bring-up (PLL1 1 GHz, MRMS wait states, SRAM wait state,
//! SCKDIVCR/2, SCICLK, HOCO switch, and oscillation-stop callback), replacing
//! ra8_cgc.c. Pure: R_SYSTEM and R_MRMS come through `regs`, and SRAM/logging
//! through `ops`.

const prcr = @import("prcr.zig");

pub const system_base: usize = 0x4001_E000;
pub const mrms_base: usize = 0x4013_C000;

pub const off_vscr: usize = 0x014;
pub const off_sckdivcr: usize = 0x020;
pub const off_sckdivcr2: usize = 0x024;
pub const off_sckscr: usize = 0x026;
pub const off_pllcr: usize = 0x02A;
pub const off_moscr: usize = 0x032;
pub const off_hococr: usize = 0x036;
pub const off_oscsf: usize = 0x03C;
pub const off_pllccr2: usize = 0x04C;
pub const off_scickdivcr: usize = 0x054;
pub const off_scickcr: usize = 0x055;
pub const off_moscwtcr: usize = 0x0A2;
pub const off_pllccr: usize = 0x0AC;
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

pub const cksel_hoco: u8 = 0;
pub const cksel_moco: u8 = 1;
pub const cksel_pll1: u8 = 5;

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

pub const pllccr_quickstart: u32 = 0xFA02;
pub const pllccr2_quickstart: u16 = 0x0451;
pub const sckdivcr_quickstart: u32 = 0x3223_3432;
pub const sckdivcr2_quickstart: u16 = 0x2020;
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
    regs.writeSys8(off_hococr, regs.readSys8(off_hococr) & ~hococr_hcstp_mask);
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

    {
        regs.writeSys16(off_prcr, prcr.unlock_cgc);
        defer regs.writeSys16(off_prcr, prcr.lock_all);
        if (pll_err == ok) regs.writeSys8(off_sckscr, cksel_pll1);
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

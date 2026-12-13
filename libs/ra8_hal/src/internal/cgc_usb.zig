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
pub const off_pll2ccr2: usize = 0x04E;
pub const off_usbckdivcr: usize = 0x06C;
pub const off_usb60ckdivcr: usize = 0x06F;
pub const off_usbckcr: usize = 0x074;
pub const off_usb60ckcr: usize = 0x077;
pub const off_pll2ccr: usize = 0x0C8;
pub const off_prcr: usize = prcr.addr - system_base;

pub const oscsf_hocosf: u8 = 0;
pub const oscsf_moscsf: u8 = 3;
pub const oscsf_pll2sf: u8 = 6;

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
pub const plodiv_div4: u8 = 3;
pub const plodiv_div6: u16 = 5;

pub const usbckcr_mask_sel: u8 = 0x0F;
pub const usbckcr_sreq: u8 = 1 << 6;
pub const usbckcr_srdy: u8 = 1 << 7;
pub const usbcksel_pll2p: u8 = 6;

pub const usbfs_div5_code: u8 = 6;
pub const usbhs_div4_code: u8 = 2;
pub const srdy_poll_limit: u32 = 200_000;

pub const mstpb11_usbfs_mask: u32 = 1 << 11;
pub const mstpb12_usbhs_mask: u32 = 1 << 12;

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

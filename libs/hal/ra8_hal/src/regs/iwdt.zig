//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `iwdt` peripheral register definitions and MMIO accessors.

pub const Ra8IwdtAddr = usize;
pub const k_ra8_iwdt_base_addr: Ra8IwdtAddr = 0x40202200;

pub const Ra8IwdtRefresh = u8;
pub const k_ra8_iwdt_refresh_a: Ra8IwdtRefresh = 0x00;
pub const k_ra8_iwdt_refresh_b: Ra8IwdtRefresh = 0xFF;

pub const Ra8IwdtIwdtcrLayout = u16;
pub const k_ra8_iwdt_mask_tops: Ra8IwdtIwdtcrLayout = 0x0003;
pub const k_ra8_iwdt_mask_cks: Ra8IwdtIwdtcrLayout = 0x000F;
pub const k_ra8_iwdt_mask_rpes: Ra8IwdtIwdtcrLayout = 0x0003;
pub const k_ra8_iwdt_mask_rpss: Ra8IwdtIwdtcrLayout = 0x0003;
pub const k_ra8_iwdt_shift_tops: Ra8IwdtIwdtcrLayout = 0;
pub const k_ra8_iwdt_shift_cks: Ra8IwdtIwdtcrLayout = 4;
pub const k_ra8_iwdt_shift_rpes: Ra8IwdtIwdtcrLayout = 8;
pub const k_ra8_iwdt_shift_rpss: Ra8IwdtIwdtcrLayout = 12;

pub const Ra8IwdtIwdtsrLayout = u16;
pub const k_ra8_iwdt_sr_cnt_mask: Ra8IwdtIwdtsrLayout = 0x3FFF;
pub const k_ra8_iwdt_sr_undff: Ra8IwdtIwdtsrLayout = 0x4000;
pub const k_ra8_iwdt_sr_refef: Ra8IwdtIwdtsrLayout = 0x8000;
pub const k_ra8_iwdt_sr_status_shift: Ra8IwdtIwdtsrLayout = 14;

pub const Ra8IwdtIwdtrcrLayout = u8;
pub const k_ra8_iwdt_rcr_rstirqs: Ra8IwdtIwdtrcrLayout = 0x80;

pub const Ra8IwdtIwdtcstprLayout = u8;
pub const k_ra8_iwdt_cstpr_slcstp: Ra8IwdtIwdtcstprLayout = 0x80;

pub const Ra8IwdtOfs0Layout = u32;
pub const k_ra8_iwdt_ofs0_shift_strt: Ra8IwdtOfs0Layout = 1;
pub const k_ra8_iwdt_ofs0_shift_tops: Ra8IwdtOfs0Layout = 2;
pub const k_ra8_iwdt_ofs0_shift_cks: Ra8IwdtOfs0Layout = 4;
pub const k_ra8_iwdt_ofs0_mask_strt: Ra8IwdtOfs0Layout = 0x00000002;
pub const k_ra8_iwdt_ofs0_mask_tops: Ra8IwdtOfs0Layout = 0x00000003;
pub const k_ra8_iwdt_ofs0_mask_cks: Ra8IwdtOfs0Layout = 0x0000000F;
pub const k_ra8_iwdt_ofs0_mask_nmi: Ra8IwdtOfs0Layout = 0x00001000;

pub const RIwdtRegs = extern struct {
    IWDTRR: u8,
    _r0: u8,
    IWDTCR: u16,
    IWDTSR: u16,
    IWDTRCR: u8,
    _r1: u8,
    IWDTCSTPR: u8,
    _r2: u8,
    _r3: u16,
};

pub inline fn ra8_iwdt() *volatile RIwdtRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_iwdt_base_addr)));
}

pub inline fn ra8_iwdt_refresh() void {
    const w = ra8_iwdt();
    w.IWDTRR = k_ra8_iwdt_refresh_a;
    w.IWDTRR = k_ra8_iwdt_refresh_b;
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_iwdt_regs_t = RIwdtRegs;

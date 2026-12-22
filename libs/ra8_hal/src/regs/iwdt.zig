//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `iwdt` peripheral register definitions and MMIO accessors.

pub const ra8_iwdt_addr_t = usize;
pub const k_ra8_iwdt_base_addr: ra8_iwdt_addr_t = 0x40202200;

pub const ra8_iwdt_refresh_t = u8;
pub const k_ra8_iwdt_refresh_a: ra8_iwdt_refresh_t = 0x00;
pub const k_ra8_iwdt_refresh_b: ra8_iwdt_refresh_t = 0xFF;

pub const ra8_iwdt_iwdtcr_layout_t = u16;
pub const k_ra8_iwdt_mask_tops: ra8_iwdt_iwdtcr_layout_t = 0x0003;
pub const k_ra8_iwdt_mask_cks: ra8_iwdt_iwdtcr_layout_t = 0x000F;
pub const k_ra8_iwdt_mask_rpes: ra8_iwdt_iwdtcr_layout_t = 0x0003;
pub const k_ra8_iwdt_mask_rpss: ra8_iwdt_iwdtcr_layout_t = 0x0003;
pub const k_ra8_iwdt_shift_tops: ra8_iwdt_iwdtcr_layout_t = 0;
pub const k_ra8_iwdt_shift_cks: ra8_iwdt_iwdtcr_layout_t = 4;
pub const k_ra8_iwdt_shift_rpes: ra8_iwdt_iwdtcr_layout_t = 8;
pub const k_ra8_iwdt_shift_rpss: ra8_iwdt_iwdtcr_layout_t = 12;

pub const ra8_iwdt_iwdtsr_layout_t = u16;
pub const k_ra8_iwdt_sr_cnt_mask: ra8_iwdt_iwdtsr_layout_t = 0x3FFF;
pub const k_ra8_iwdt_sr_undff: ra8_iwdt_iwdtsr_layout_t = 0x4000;
pub const k_ra8_iwdt_sr_refef: ra8_iwdt_iwdtsr_layout_t = 0x8000;
pub const k_ra8_iwdt_sr_status_shift: ra8_iwdt_iwdtsr_layout_t = 14;

pub const ra8_iwdt_iwdtrcr_layout_t = u8;
pub const k_ra8_iwdt_rcr_rstirqs: ra8_iwdt_iwdtrcr_layout_t = 0x80;

pub const ra8_iwdt_iwdtcstpr_layout_t = u8;
pub const k_ra8_iwdt_cstpr_slcstp: ra8_iwdt_iwdtcstpr_layout_t = 0x80;

pub const ra8_iwdt_ofs0_layout_t = u32;
pub const k_ra8_iwdt_ofs0_shift_strt: ra8_iwdt_ofs0_layout_t = 1;
pub const k_ra8_iwdt_ofs0_shift_tops: ra8_iwdt_ofs0_layout_t = 2;
pub const k_ra8_iwdt_ofs0_shift_cks: ra8_iwdt_ofs0_layout_t = 4;
pub const k_ra8_iwdt_ofs0_mask_strt: ra8_iwdt_ofs0_layout_t = 0x00000002;
pub const k_ra8_iwdt_ofs0_mask_tops: ra8_iwdt_ofs0_layout_t = 0x00000003;
pub const k_ra8_iwdt_ofs0_mask_cks: ra8_iwdt_ofs0_layout_t = 0x0000000F;
pub const k_ra8_iwdt_ofs0_mask_nmi: ra8_iwdt_ofs0_layout_t = 0x00001000;

pub const r_iwdt_regs_t = extern struct {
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

pub inline fn ra8_iwdt() *volatile r_iwdt_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_iwdt_base_addr)));
}

pub inline fn ra8_iwdt_refresh() void {
    const w = ra8_iwdt();
    w.IWDTRR = k_ra8_iwdt_refresh_a;
    w.IWDTRR = k_ra8_iwdt_refresh_b;
}

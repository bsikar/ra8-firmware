//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `dtc` peripheral register definitions and MMIO accessors.

pub const Ra8DtcAddr = usize;
pub const k_ra8_dtc_base_addr: Ra8DtcAddr = 0x4000AC00;

pub const Ra8DtcLayout = u8;
pub const k_ra8_dtc_xfer_info_size: Ra8DtcLayout = 16;
pub const k_ra8_dtc_vector_align: Ra8DtcLayout = 16;

pub const Ra8DtcVectorAlign = u16;
pub const k_ra8_dtc_vector_table_align: Ra8DtcVectorAlign = 1024;

pub const Ra8DtcDtccrBits = u8;
pub const k_ra8_dtccr_rrs_pos: Ra8DtcDtccrBits = 4;
pub const k_ra8_dtccr_rrs_msk: Ra8DtcDtccrBits = 0x10;
pub const k_ra8_dtccr_reserved3: Ra8DtcDtccrBits = 0x08;
pub const k_ra8_dtccr_rrs_disable: Ra8DtcDtccrBits = 0x08;
pub const k_ra8_dtccr_rrs_enable: Ra8DtcDtccrBits = 0x18;

pub const Ra8DtcDtcstBits = u8;
pub const k_ra8_dtcst_dtcst_pos: Ra8DtcDtcstBits = 0;
pub const k_ra8_dtcst_dtcst_msk: Ra8DtcDtcstBits = 0x1;

pub const Ra8DtcDtcstsBits = u16;
pub const k_ra8_dtcsts_vecn_msk: Ra8DtcDtcstsBits = 0x00FF;
pub const k_ra8_dtcsts_act_msk: Ra8DtcDtcstsBits = 0x8000;

pub const Ra8DtcMrLayout = u8;
pub const k_ra8_dtc_mra_byte_pos: Ra8DtcMrLayout = 24;
pub const k_ra8_dtc_mrb_byte_pos: Ra8DtcMrLayout = 16;
pub const k_ra8_dtc_mra_md_pos: Ra8DtcMrLayout = 6;
pub const k_ra8_dtc_mra_sz_pos: Ra8DtcMrLayout = 4;
pub const k_ra8_dtc_mra_sm_pos: Ra8DtcMrLayout = 2;
pub const k_ra8_dtc_mrb_dm_pos: Ra8DtcMrLayout = 2;
pub const k_ra8_dtc_mr_2bit_msk: Ra8DtcMrLayout = 0x3;
pub const k_ra8_dtc_cra_high_pos: Ra8DtcMrLayout = 8;

pub const Ra8DtcDtcadmodBits = u8;
pub const k_ra8_dtcadmod_short_msk: Ra8DtcDtcadmodBits = 0x1;

pub const RDtcRegs = extern struct {
    DTCCR: u8,
    _r0: u8,
    _r1: u16,
    DTCVBR: u32,
    DTCADMOD: u8,
    _r2: u8,
    _r3: u16,
    DTCST: u8,
    _r4: u8,
    DTCSTS: u16,
    DTCCR_SEC: u8,
    _r5: u8,
    _r6: u16,
    DTCVBR_SEC: u32,
    DTCDISP: u32,
    _r7: u32,
    DTEVR: u32,
    DTCIBR: u32,
    DTCOR: u8,
    _r8: u8,
    _r9: u16,
    DTCSQE: u16,
    _r10: u16,
};

pub const RDtcXferInfo = extern struct {
    MR: u32,
    SAR: u32,
    DAR: u32,
    CRB: u16,
    CRA: u16,
};

pub inline fn ra8_dtc() *volatile RDtcRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_dtc_base_addr)));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_dtc_regs_t = RDtcRegs;
pub const r_dtc_xfer_info_t = RDtcXferInfo;

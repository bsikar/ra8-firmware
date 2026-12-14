//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `dtc` peripheral register definitions and MMIO accessors.

pub const ra8_dtc_addr_t = usize;
pub const k_ra8_dtc_base_addr: ra8_dtc_addr_t = 0x4000AC00;

pub const ra8_dtc_layout_t = u8;
pub const k_ra8_dtc_xfer_info_size: ra8_dtc_layout_t = 16;
pub const k_ra8_dtc_vector_align: ra8_dtc_layout_t = 16;

pub const ra8_dtc_vector_align_t = u16;
pub const k_ra8_dtc_vector_table_align: ra8_dtc_vector_align_t = 1024;

pub const ra8_dtc_dtccr_bits_t = u8;
pub const k_ra8_dtccr_rrs_pos: ra8_dtc_dtccr_bits_t = 4;
pub const k_ra8_dtccr_rrs_msk: ra8_dtc_dtccr_bits_t = 0x10;
pub const k_ra8_dtccr_reserved3: ra8_dtc_dtccr_bits_t = 0x08;
pub const k_ra8_dtccr_rrs_disable: ra8_dtc_dtccr_bits_t = 0x08;
pub const k_ra8_dtccr_rrs_enable: ra8_dtc_dtccr_bits_t = 0x18;

pub const ra8_dtc_dtcst_bits_t = u8;
pub const k_ra8_dtcst_dtcst_pos: ra8_dtc_dtcst_bits_t = 0;
pub const k_ra8_dtcst_dtcst_msk: ra8_dtc_dtcst_bits_t = 0x1;

pub const ra8_dtc_dtcsts_bits_t = u16;
pub const k_ra8_dtcsts_vecn_msk: ra8_dtc_dtcsts_bits_t = 0x00FF;
pub const k_ra8_dtcsts_act_msk: ra8_dtc_dtcsts_bits_t = 0x8000;

pub const ra8_dtc_mr_layout_t = u8;
pub const k_ra8_dtc_mra_byte_pos: ra8_dtc_mr_layout_t = 24;
pub const k_ra8_dtc_mrb_byte_pos: ra8_dtc_mr_layout_t = 16;
pub const k_ra8_dtc_mra_md_pos: ra8_dtc_mr_layout_t = 6;
pub const k_ra8_dtc_mra_sz_pos: ra8_dtc_mr_layout_t = 4;
pub const k_ra8_dtc_mra_sm_pos: ra8_dtc_mr_layout_t = 2;
pub const k_ra8_dtc_mrb_dm_pos: ra8_dtc_mr_layout_t = 2;
pub const k_ra8_dtc_mr_2bit_msk: ra8_dtc_mr_layout_t = 0x3;
pub const k_ra8_dtc_cra_high_pos: ra8_dtc_mr_layout_t = 8;

pub const ra8_dtc_dtcadmod_bits_t = u8;
pub const k_ra8_dtcadmod_short_msk: ra8_dtc_dtcadmod_bits_t = 0x1;

pub const r_dtc_regs_t = extern struct {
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

pub const r_dtc_xfer_info_t = extern struct {
    MR: u32,
    SAR: u32,
    DAR: u32,
    CRB: u16,
    CRA: u16,
};

pub inline fn ra8_dtc() *volatile r_dtc_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_dtc_base_addr)));
}

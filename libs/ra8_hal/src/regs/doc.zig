//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `doc` peripheral register definitions and MMIO accessors.

pub const ra8_doc_addr_t = usize;
pub const k_ra8_doc_base_addr: ra8_doc_addr_t = 0x40311000;

pub const ra8_docr_oms_t = u8;
pub const k_ra8_doc_mode_compare: ra8_docr_oms_t = 0;
pub const k_ra8_doc_mode_add: ra8_docr_oms_t = 1;
pub const k_ra8_doc_mode_subtract: ra8_docr_oms_t = 2;
pub const k_ra8_doc_mode_reserved: ra8_docr_oms_t = 3;

pub const ra8_docr_bit_t = u8;
pub const k_ra8_doc_bit_oms0: ra8_docr_bit_t = 0;
pub const k_ra8_doc_bit_oms1: ra8_docr_bit_t = 1;
pub const k_ra8_doc_bit_dobw: ra8_docr_bit_t = 3;
pub const k_ra8_doc_bit_dcsel: ra8_docr_bit_t = 4;

pub const ra8_docr_mask_t = u8;
pub const k_ra8_doc_mask_oms: ra8_docr_mask_t = 0x03;
pub const k_ra8_doc_mask_dobw: ra8_docr_mask_t = 0x08;
pub const k_ra8_doc_mask_dcsel: ra8_docr_mask_t = 0x70;

pub const ra8_docr_field_mask_t = u8;
pub const k_ra8_doc_mask_dcsel_field: ra8_docr_field_mask_t = 0x07;

pub const ra8_docr_dcsel_t = u8;
pub const k_ra8_doc_dcsel_mismatch: ra8_docr_dcsel_t = 0;
pub const k_ra8_doc_dcsel_match: ra8_docr_dcsel_t = 1;
pub const k_ra8_doc_dcsel_lower: ra8_docr_dcsel_t = 2;
pub const k_ra8_doc_dcsel_upper: ra8_docr_dcsel_t = 3;
pub const k_ra8_doc_dcsel_inside: ra8_docr_dcsel_t = 4;
pub const k_ra8_doc_dcsel_outside: ra8_docr_dcsel_t = 5;

pub const ra8_dosr_mask_t = u8;
pub const k_ra8_doc_mask_dopcf: ra8_dosr_mask_t = 0x01;

pub const ra8_doscr_mask_t = u8;
pub const k_ra8_doc_mask_dopcfcl: ra8_doscr_mask_t = 0x01;

pub const r_doc_regs_t = extern struct {
    DOCR: u8,
    _r0: u8,
    _r1: u16,
    DOSR: u8,
    _r2: u8,
    _r3: u16,
    DOSCR: u8,
    _r4: u8,
    _r5: u16,
    DODIR: u32,
    DODSR0: u32,
    DODSR1: u32,
};

pub inline fn ra8_doc() *volatile r_doc_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_doc_base_addr)));
}

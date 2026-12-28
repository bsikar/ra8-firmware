//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `doc` peripheral register definitions and MMIO accessors.

pub const Ra8DocAddr = usize;
pub const k_ra8_doc_base_addr: Ra8DocAddr = 0x40311000;

pub const Ra8DocrOms = u8;
pub const k_ra8_doc_mode_compare: Ra8DocrOms = 0;
pub const k_ra8_doc_mode_add: Ra8DocrOms = 1;
pub const k_ra8_doc_mode_subtract: Ra8DocrOms = 2;
pub const k_ra8_doc_mode_reserved: Ra8DocrOms = 3;

pub const Ra8DocrBit = u8;
pub const k_ra8_doc_bit_oms0: Ra8DocrBit = 0;
pub const k_ra8_doc_bit_oms1: Ra8DocrBit = 1;
pub const k_ra8_doc_bit_dobw: Ra8DocrBit = 3;
pub const k_ra8_doc_bit_dcsel: Ra8DocrBit = 4;

pub const Ra8DocrMask = u8;
pub const k_ra8_doc_mask_oms: Ra8DocrMask = 0x03;
pub const k_ra8_doc_mask_dobw: Ra8DocrMask = 0x08;
pub const k_ra8_doc_mask_dcsel: Ra8DocrMask = 0x70;

pub const Ra8DocrFieldMask = u8;
pub const k_ra8_doc_mask_dcsel_field: Ra8DocrFieldMask = 0x07;

pub const Ra8DocrDcsel = u8;
pub const k_ra8_doc_dcsel_mismatch: Ra8DocrDcsel = 0;
pub const k_ra8_doc_dcsel_match: Ra8DocrDcsel = 1;
pub const k_ra8_doc_dcsel_lower: Ra8DocrDcsel = 2;
pub const k_ra8_doc_dcsel_upper: Ra8DocrDcsel = 3;
pub const k_ra8_doc_dcsel_inside: Ra8DocrDcsel = 4;
pub const k_ra8_doc_dcsel_outside: Ra8DocrDcsel = 5;

pub const Ra8DosrMask = u8;
pub const k_ra8_doc_mask_dopcf: Ra8DosrMask = 0x01;

pub const Ra8DoscrMask = u8;
pub const k_ra8_doc_mask_dopcfcl: Ra8DoscrMask = 0x01;

pub const RDocRegs = extern struct {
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

pub inline fn ra8_doc() *volatile RDocRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_doc_base_addr)));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_doc_regs_t = RDocRegs;

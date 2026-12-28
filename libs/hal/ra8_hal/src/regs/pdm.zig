//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `pdm` peripheral register definitions and MMIO accessors.

pub const Ra8PdmAddr = usize;
pub const k_ra8_pdm_base_addr: Ra8PdmAddr = 0x40256000;

pub const Ra8PdmFifo = u8;
pub const k_ra8_pdm_fifo_depth: Ra8PdmFifo = 32;

pub const Ra8PdmArrayCount = u8;
pub const k_ra8_pdm_cfch_count: Ra8PdmArrayCount = 11;
pub const k_ra8_pdm_lfch1_count: Ra8PdmArrayCount = 20;
pub const k_ra8_pdm_common_rsvd1_words: Ra8PdmArrayCount = 21;
pub const k_ra8_pdm_common_rsvd2_words: Ra8PdmArrayCount = 31;

pub const Ra8PdmChOff = u32;
pub const k_ra8_pdm_off_pdmdsr: Ra8PdmChOff = 0x20;
pub const k_ra8_pdm_off_pdsfcr: Ra8PdmChOff = 0x24;
pub const k_ra8_pdm_off_pdcfchr: Ra8PdmChOff = 0x38;
pub const k_ra8_pdm_off_pdlfch010r: Ra8PdmChOff = 0x64;
pub const k_ra8_pdm_off_pddrcr: Ra8PdmChOff = 0xE0;
pub const k_ra8_pdm_off_pddrr: Ra8PdmChOff = 0xE8;
pub const k_ra8_pdm_off_pddsr: Ra8PdmChOff = 0xEC;
pub const k_ra8_pdm_ch_bank_bytes: Ra8PdmChOff = 0x100;

pub const Ra8PdmCommonOff = u32;
pub const k_ra8_pdm_off_pdcsr: Ra8PdmCommonOff = 0x10;
pub const k_ra8_pdm_off_pdvr: Ra8PdmCommonOff = 0x80;
pub const k_ra8_pdm_off_ch: Ra8PdmCommonOff = 0x100;
pub const k_ra8_pdm_block_bytes: Ra8PdmCommonOff = 0x400;

pub const RPdmChRegs = extern struct {
    PDSTRTR: u32,
    PDSTPTR: u32,
    PDCHGTR: u32,
    PDICR: u32,
    PDSDCR: u32,
    PDSR: u32,
    PDSCR: u32,
    RESERVED0: u32,
    PDMDSR: u32,
    PDSFCR: u32,
    PDHFCS0R: u32,
    PDHFCK1R: u32,
    PDHFCHR: [2]u32,
    PDCFCHR: [k_ra8_pdm_cfch_count]u32,
    PDLFCH010R: u32,
    PDLFCH1R: [k_ra8_pdm_lfch1_count]u32,
    PDSDLTR: u32,
    PDSDUTR: u32,
    PDDBCR: u32,
    PDSCTSR: u32,
    PDOVLTR: u32,
    PDOVUTR: u32,
    RESERVED1: [4]u32,
    PDDRCR: u32,
    PDDCR: u32,
    PDDRR: u32,
    PDDSR: u32,
    RESERVED2: [4]u32,
};

pub const RPdmRegs = extern struct {
    PDCSTRTR: u32,
    PDCSTPTR: u32,
    PDCCHGTR: u32,
    PDCICR: u32,
    PDCSR: u32,
    PDCSCR: u32,
    RESERVED0: [2]u32,
    PDCSDCR: u32,
    PDCDRCR: u32,
    PDCDCR: u32,
    RESERVED1: [k_ra8_pdm_common_rsvd1_words]u32,
    PDVR: u32,
    RESERVED2: [k_ra8_pdm_common_rsvd2_words]u32,
    CH: [3]RPdmChRegs,
};

pub const Ra8PdmPdmdsrBits = u32;
pub const k_ra8_pdm_pdmdsr_inpsel: Ra8PdmPdmdsrBits = 0x1;
pub const k_ra8_pdm_pdmdsr_sfmd_pos: Ra8PdmPdmdsrBits = 4;
pub const k_ra8_pdm_pdmdsr_hfis_pos: Ra8PdmPdmdsrBits = 8;
pub const k_ra8_pdm_pdmdsr_cfis_pos: Ra8PdmPdmdsrBits = 12;
pub const k_ra8_pdm_pdmdsr_lfis_pos: Ra8PdmPdmdsrBits = 16;
pub const k_ra8_pdm_pdmdsr_sdma_pos: Ra8PdmPdmdsrBits = 24;
pub const k_ra8_pdm_pdmdsr_dbis_pos: Ra8PdmPdmdsrBits = 28;

pub const Ra8PdmPdsfcrBits = u32;
pub const k_ra8_pdm_pdsfcr_ckdiv_pos: Ra8PdmPdsfcrBits = 0;
pub const k_ra8_pdm_pdsfcr_sincdec_pos: Ra8PdmPdsfcrBits = 16;
pub const k_ra8_pdm_pdsfcr_sincrng_pos: Ra8PdmPdsfcrBits = 24;

pub const Ra8PdmStatusBits = u32;
pub const k_ra8_pdm_pdsr_state: Ra8PdmStatusBits = 0x1;
pub const k_ra8_pdm_pdsr_drf: Ra8PdmStatusBits = 0x4;
pub const k_ra8_pdm_pdscr_clr_all: Ra8PdmStatusBits = 0x08070002;
pub const k_ra8_pdm_pdstrtr_strt: Ra8PdmStatusBits = 0x1;
pub const k_ra8_pdm_pdstptr_stp: Ra8PdmStatusBits = 0x1;
pub const k_ra8_pdm_pdicr_idre: Ra8PdmStatusBits = 0x4;
pub const k_ra8_pdm_pddrcr_datre: Ra8PdmStatusBits = 0x1;

pub const Ra8PdmDataBits = u32;
pub const k_ra8_pdm_pddrr_dat_mask: Ra8PdmDataBits = 0x000FFFFF;
pub const k_ra8_pdm_pddrr_sign_bit: Ra8PdmDataBits = 0x00080000;
pub const k_ra8_pdm_pddrr_sign_ext: Ra8PdmDataBits = 0xFFF00000;
pub const k_ra8_pdm_pddsr_num_mask: Ra8PdmDataBits = 0x000000FF;

pub inline fn ra8_pdm() *volatile RPdmRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_pdm_base_addr)));
}

pub inline fn ra8_pdm_ch(ch: u8) *volatile RPdmChRegs {
    return &ra8_pdm().CH[ch];
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_pdm_regs_t = RPdmRegs;

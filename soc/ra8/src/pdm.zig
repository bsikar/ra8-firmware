//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `pdm` peripheral register definitions and MMIO accessors.

pub const ra8_pdm_addr_t = usize;
pub const k_ra8_pdm_base_addr: ra8_pdm_addr_t = 0x40256000;

pub const ra8_pdm_fifo_t = u8;
pub const k_ra8_pdm_fifo_depth: ra8_pdm_fifo_t = 32;

pub const ra8_pdm_array_count_t = u8;
pub const k_ra8_pdm_cfch_count: ra8_pdm_array_count_t = 11;
pub const k_ra8_pdm_lfch1_count: ra8_pdm_array_count_t = 20;
pub const k_ra8_pdm_common_rsvd1_words: ra8_pdm_array_count_t = 21;
pub const k_ra8_pdm_common_rsvd2_words: ra8_pdm_array_count_t = 31;

pub const ra8_pdm_ch_off_t = u32;
pub const k_ra8_pdm_off_pdmdsr: ra8_pdm_ch_off_t = 0x20;
pub const k_ra8_pdm_off_pdsfcr: ra8_pdm_ch_off_t = 0x24;
pub const k_ra8_pdm_off_pdcfchr: ra8_pdm_ch_off_t = 0x38;
pub const k_ra8_pdm_off_pdlfch010r: ra8_pdm_ch_off_t = 0x64;
pub const k_ra8_pdm_off_pddrcr: ra8_pdm_ch_off_t = 0xE0;
pub const k_ra8_pdm_off_pddrr: ra8_pdm_ch_off_t = 0xE8;
pub const k_ra8_pdm_off_pddsr: ra8_pdm_ch_off_t = 0xEC;
pub const k_ra8_pdm_ch_bank_bytes: ra8_pdm_ch_off_t = 0x100;

pub const ra8_pdm_common_off_t = u32;
pub const k_ra8_pdm_off_pdcsr: ra8_pdm_common_off_t = 0x10;
pub const k_ra8_pdm_off_pdvr: ra8_pdm_common_off_t = 0x80;
pub const k_ra8_pdm_off_ch: ra8_pdm_common_off_t = 0x100;
pub const k_ra8_pdm_block_bytes: ra8_pdm_common_off_t = 0x400;

pub const r_pdm_ch_regs_t = extern struct {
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

pub const r_pdm_regs_t = extern struct {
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
    CH: [3]r_pdm_ch_regs_t,
};

pub const ra8_pdm_pdmdsr_bits_t = u32;
pub const k_ra8_pdm_pdmdsr_inpsel: ra8_pdm_pdmdsr_bits_t = 0x1;
pub const k_ra8_pdm_pdmdsr_sfmd_pos: ra8_pdm_pdmdsr_bits_t = 4;
pub const k_ra8_pdm_pdmdsr_hfis_pos: ra8_pdm_pdmdsr_bits_t = 8;
pub const k_ra8_pdm_pdmdsr_cfis_pos: ra8_pdm_pdmdsr_bits_t = 12;
pub const k_ra8_pdm_pdmdsr_lfis_pos: ra8_pdm_pdmdsr_bits_t = 16;
pub const k_ra8_pdm_pdmdsr_sdma_pos: ra8_pdm_pdmdsr_bits_t = 24;
pub const k_ra8_pdm_pdmdsr_dbis_pos: ra8_pdm_pdmdsr_bits_t = 28;

pub const ra8_pdm_pdsfcr_bits_t = u32;
pub const k_ra8_pdm_pdsfcr_ckdiv_pos: ra8_pdm_pdsfcr_bits_t = 0;
pub const k_ra8_pdm_pdsfcr_sincdec_pos: ra8_pdm_pdsfcr_bits_t = 16;
pub const k_ra8_pdm_pdsfcr_sincrng_pos: ra8_pdm_pdsfcr_bits_t = 24;

pub const ra8_pdm_status_bits_t = u32;
pub const k_ra8_pdm_pdsr_state: ra8_pdm_status_bits_t = 0x1;
pub const k_ra8_pdm_pdsr_drf: ra8_pdm_status_bits_t = 0x4;
pub const k_ra8_pdm_pdscr_clr_all: ra8_pdm_status_bits_t = 0x08070002;
pub const k_ra8_pdm_pdstrtr_strt: ra8_pdm_status_bits_t = 0x1;
pub const k_ra8_pdm_pdstptr_stp: ra8_pdm_status_bits_t = 0x1;
pub const k_ra8_pdm_pdicr_idre: ra8_pdm_status_bits_t = 0x4;
pub const k_ra8_pdm_pddrcr_datre: ra8_pdm_status_bits_t = 0x1;

pub const ra8_pdm_data_bits_t = u32;
pub const k_ra8_pdm_pddrr_dat_mask: ra8_pdm_data_bits_t = 0x000FFFFF;
pub const k_ra8_pdm_pddrr_sign_bit: ra8_pdm_data_bits_t = 0x00080000;
pub const k_ra8_pdm_pddrr_sign_ext: ra8_pdm_data_bits_t = 0xFFF00000;
pub const k_ra8_pdm_pddsr_num_mask: ra8_pdm_data_bits_t = 0x000000FF;

pub inline fn ra8_pdm() *volatile r_pdm_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_pdm_base_addr)));
}

pub inline fn ra8_pdm_ch(ch: u8) *volatile r_pdm_ch_regs_t {
    return &ra8_pdm().CH[ch];
}

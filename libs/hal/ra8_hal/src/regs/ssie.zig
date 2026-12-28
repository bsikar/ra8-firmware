//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `ssie` peripheral register definitions and MMIO accessors.

pub const Ra8SsieAddr = usize;
pub const k_ra8_ssie0_base_addr: Ra8SsieAddr = 0x4025D000;
pub const k_ra8_ssie1_base_addr: Ra8SsieAddr = 0x4025D100;

pub const Ra8SsieLimits = u16;
pub const k_ra8_ssie_channel_count: Ra8SsieLimits = 2;
pub const k_ra8_ssie_channel_stride: Ra8SsieLimits = 0x100;
pub const k_ra8_ssie_fifo_depth: Ra8SsieLimits = 32;
pub const k_ra8_ssie_fifo_half_water: Ra8SsieLimits = 15;
pub const k_ra8_ssie_fifo_block_size: Ra8SsieLimits = 2;
pub const k_ra8_ssie_reset_poll_max: Ra8SsieLimits = 32;

pub const Ra8SsicrBit = u8;
pub const k_ra8_ssie_bit_ren: Ra8SsicrBit = 0;
pub const k_ra8_ssie_bit_ten: Ra8SsicrBit = 1;
pub const k_ra8_ssie_bit_muen: Ra8SsicrBit = 3;
pub const k_ra8_ssie_bit_ckdv0: Ra8SsicrBit = 4;
pub const k_ra8_ssie_bit_del: Ra8SsicrBit = 8;
pub const k_ra8_ssie_bit_pdta: Ra8SsicrBit = 9;
pub const k_ra8_ssie_bit_sdta: Ra8SsicrBit = 10;
pub const k_ra8_ssie_bit_spdp: Ra8SsicrBit = 11;
pub const k_ra8_ssie_bit_lrckp: Ra8SsicrBit = 12;
pub const k_ra8_ssie_bit_bckp: Ra8SsicrBit = 13;
pub const k_ra8_ssie_bit_mst: Ra8SsicrBit = 14;
pub const k_ra8_ssie_bit_swl0: Ra8SsicrBit = 16;
pub const k_ra8_ssie_bit_dwl0: Ra8SsicrBit = 19;
pub const k_ra8_ssie_bit_frm0: Ra8SsicrBit = 22;
pub const k_ra8_ssie_bit_iien: Ra8SsicrBit = 25;
pub const k_ra8_ssie_bit_roien: Ra8SsicrBit = 26;
pub const k_ra8_ssie_bit_ruien: Ra8SsicrBit = 27;
pub const k_ra8_ssie_bit_toien: Ra8SsicrBit = 28;
pub const k_ra8_ssie_bit_tuien: Ra8SsicrBit = 29;
pub const k_ra8_ssie_bit_cks: Ra8SsicrBit = 30;

pub const Ra8SsicrMask = u32;
pub const k_ra8_ssie_mask_ren: Ra8SsicrMask = 0x00000001;
pub const k_ra8_ssie_mask_ten: Ra8SsicrMask = 0x00000002;
pub const k_ra8_ssie_mask_ren_ten: Ra8SsicrMask = 0x00000003;
pub const k_ra8_ssie_mask_muen: Ra8SsicrMask = 0x00000008;
pub const k_ra8_ssie_mask_ckdv: Ra8SsicrMask = 0x000000F0;
pub const k_ra8_ssie_mask_del: Ra8SsicrMask = 0x00000100;
pub const k_ra8_ssie_mask_pdta: Ra8SsicrMask = 0x00000200;
pub const k_ra8_ssie_mask_sdta: Ra8SsicrMask = 0x00000400;
pub const k_ra8_ssie_mask_spdp: Ra8SsicrMask = 0x00000800;
pub const k_ra8_ssie_mask_lrckp: Ra8SsicrMask = 0x00001000;
pub const k_ra8_ssie_mask_bckp: Ra8SsicrMask = 0x00002000;
pub const k_ra8_ssie_mask_mst: Ra8SsicrMask = 0x00004000;
pub const k_ra8_ssie_mask_swl: Ra8SsicrMask = 0x00070000;
pub const k_ra8_ssie_mask_dwl: Ra8SsicrMask = 0x00380000;
pub const k_ra8_ssie_mask_frm: Ra8SsicrMask = 0x00C00000;
pub const k_ra8_ssie_mask_iien: Ra8SsicrMask = 0x02000000;
pub const k_ra8_ssie_mask_roien: Ra8SsicrMask = 0x04000000;
pub const k_ra8_ssie_mask_ruien: Ra8SsicrMask = 0x08000000;
pub const k_ra8_ssie_mask_toien: Ra8SsicrMask = 0x10000000;
pub const k_ra8_ssie_mask_tuien: Ra8SsicrMask = 0x20000000;
pub const k_ra8_ssie_mask_cks: Ra8SsicrMask = 0x40000000;
pub const k_ra8_ssie_mask_irq_all: Ra8SsicrMask = 0x3E000000;
pub const k_ra8_ssie_mask_err_ien: Ra8SsicrMask = 0x3C000000;

pub const Ra8SsisrMask = u32;
pub const k_ra8_ssie_mask_idst: Ra8SsisrMask = 0x00000001;
pub const k_ra8_ssie_mask_iirq: Ra8SsisrMask = 0x02000000;
pub const k_ra8_ssie_mask_roirq: Ra8SsisrMask = 0x04000000;
pub const k_ra8_ssie_mask_ruirq: Ra8SsisrMask = 0x08000000;
pub const k_ra8_ssie_mask_toirq: Ra8SsisrMask = 0x10000000;
pub const k_ra8_ssie_mask_tuirq: Ra8SsisrMask = 0x20000000;
pub const k_ra8_ssie_mask_err_all: Ra8SsisrMask = 0x3C000000;
pub const k_ra8_ssie_mask_evt_all: Ra8SsisrMask = 0x3E000000;

pub const Ra8SsifcrMask = u32;
pub const k_ra8_ssie_mask_rfrst: Ra8SsifcrMask = 0x00000001;
pub const k_ra8_ssie_mask_tfrst: Ra8SsifcrMask = 0x00000002;
pub const k_ra8_ssie_mask_rfrst_tfrst: Ra8SsifcrMask = 0x00000003;
pub const k_ra8_ssie_mask_rie: Ra8SsifcrMask = 0x00000004;
pub const k_ra8_ssie_mask_tie: Ra8SsifcrMask = 0x00000008;
pub const k_ra8_ssie_mask_rie_tie: Ra8SsifcrMask = 0x0000000C;
pub const k_ra8_ssie_mask_rtrg: Ra8SsifcrMask = 0x00000030;
pub const k_ra8_ssie_mask_ttrg: Ra8SsifcrMask = 0x000000C0;
pub const k_ra8_ssie_mask_bsw: Ra8SsifcrMask = 0x00000800;
pub const k_ra8_ssie_mask_ssirst: Ra8SsifcrMask = 0x00010000;
pub const k_ra8_ssie_mask_aucke: Ra8SsifcrMask = 0x80000000;

pub const Ra8SsifcrShift = u8;
pub const k_ra8_ssie_shift_rtrg: Ra8SsifcrShift = 4;
pub const k_ra8_ssie_shift_ttrg: Ra8SsifcrShift = 6;

pub const Ra8SsifsrMask = u32;
pub const k_ra8_ssie_mask_rdf: Ra8SsifsrMask = 0x00000001;
pub const k_ra8_ssie_mask_rdc: Ra8SsifsrMask = 0x00003F00;
pub const k_ra8_ssie_mask_tde: Ra8SsifsrMask = 0x00010000;
pub const k_ra8_ssie_mask_tdc: Ra8SsifsrMask = 0x3F000000;
pub const k_ra8_ssie_mask_rdf_clear: Ra8SsifsrMask = 0x00010000;
pub const k_ra8_ssie_mask_tde_clear: Ra8SsifsrMask = 0x00000001;

pub const Ra8SsifsrShift = u8;
pub const k_ra8_ssie_shift_rdc: Ra8SsifsrShift = 8;
pub const k_ra8_ssie_shift_tdc: Ra8SsifsrShift = 24;

pub const Ra8SsiofrMask = u32;
pub const k_ra8_ssie_mask_omod: Ra8SsiofrMask = 0x00000003;
pub const k_ra8_ssie_mask_lrcont: Ra8SsiofrMask = 0x00000100;
pub const k_ra8_ssie_mask_bckastp: Ra8SsiofrMask = 0x00000200;

pub const Ra8SsiscrMask = u32;
pub const k_ra8_ssie_mask_rdfs: Ra8SsiscrMask = 0x0000001F;
pub const k_ra8_ssie_mask_tdes: Ra8SsiscrMask = 0x00001F00;

pub const Ra8SsiscrShift = u8;
pub const k_ra8_ssie_shift_rdfs: Ra8SsiscrShift = 0;
pub const k_ra8_ssie_shift_tdes: Ra8SsiscrShift = 8;

pub const Ra8SsieOmod = u8;
pub const k_ra8_ssie_omod_i2s: Ra8SsieOmod = 0;
pub const k_ra8_ssie_omod_tdm: Ra8SsieOmod = 1;
pub const k_ra8_ssie_omod_monaural: Ra8SsieOmod = 2;

pub const Ra8SsieFrm = u8;
pub const k_ra8_ssie_frm_default: Ra8SsieFrm = 0;
pub const k_ra8_ssie_frm_alt1: Ra8SsieFrm = 1;
pub const k_ra8_ssie_frm_alt2: Ra8SsieFrm = 2;
pub const k_ra8_ssie_frm_alt3: Ra8SsieFrm = 3;

pub const RSsieRegs = extern struct {
    SSICR: u32,
    SSISR: u32,
    _r0: [8]u8,
    SSIFCR: u32,
    SSIFSR: u32,
    SSIFTDR: u32,
    SSIFRDR: u32,
    SSIOFR: u32,
    SSISCR: u32,
};

pub inline fn ra8_ssie(channel: u8) ?*volatile RSsieRegs {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(k_ra8_ssie_channel_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_ssie0_base_addr + (channel) * @as(usize, @intCast(k_ra8_ssie_channel_stride)))));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_ssie_regs_t = RSsieRegs;

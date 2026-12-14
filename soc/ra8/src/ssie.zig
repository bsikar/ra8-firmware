//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `ssie` peripheral register definitions and MMIO accessors.

pub const ra8_ssie_addr_t = usize;
pub const k_ra8_ssie0_base_addr: ra8_ssie_addr_t = 0x4025D000;
pub const k_ra8_ssie1_base_addr: ra8_ssie_addr_t = 0x4025D100;

pub const ra8_ssie_limits_t = u16;
pub const k_ra8_ssie_channel_count: ra8_ssie_limits_t = 2;
pub const k_ra8_ssie_channel_stride: ra8_ssie_limits_t = 0x100;
pub const k_ra8_ssie_fifo_depth: ra8_ssie_limits_t = 32;
pub const k_ra8_ssie_fifo_half_water: ra8_ssie_limits_t = 15;
pub const k_ra8_ssie_fifo_block_size: ra8_ssie_limits_t = 2;
pub const k_ra8_ssie_reset_poll_max: ra8_ssie_limits_t = 32;

pub const ra8_ssicr_bit_t = u8;
pub const k_ra8_ssie_bit_ren: ra8_ssicr_bit_t = 0;
pub const k_ra8_ssie_bit_ten: ra8_ssicr_bit_t = 1;
pub const k_ra8_ssie_bit_muen: ra8_ssicr_bit_t = 3;
pub const k_ra8_ssie_bit_ckdv0: ra8_ssicr_bit_t = 4;
pub const k_ra8_ssie_bit_del: ra8_ssicr_bit_t = 8;
pub const k_ra8_ssie_bit_pdta: ra8_ssicr_bit_t = 9;
pub const k_ra8_ssie_bit_sdta: ra8_ssicr_bit_t = 10;
pub const k_ra8_ssie_bit_spdp: ra8_ssicr_bit_t = 11;
pub const k_ra8_ssie_bit_lrckp: ra8_ssicr_bit_t = 12;
pub const k_ra8_ssie_bit_bckp: ra8_ssicr_bit_t = 13;
pub const k_ra8_ssie_bit_mst: ra8_ssicr_bit_t = 14;
pub const k_ra8_ssie_bit_swl0: ra8_ssicr_bit_t = 16;
pub const k_ra8_ssie_bit_dwl0: ra8_ssicr_bit_t = 19;
pub const k_ra8_ssie_bit_frm0: ra8_ssicr_bit_t = 22;
pub const k_ra8_ssie_bit_iien: ra8_ssicr_bit_t = 25;
pub const k_ra8_ssie_bit_roien: ra8_ssicr_bit_t = 26;
pub const k_ra8_ssie_bit_ruien: ra8_ssicr_bit_t = 27;
pub const k_ra8_ssie_bit_toien: ra8_ssicr_bit_t = 28;
pub const k_ra8_ssie_bit_tuien: ra8_ssicr_bit_t = 29;
pub const k_ra8_ssie_bit_cks: ra8_ssicr_bit_t = 30;

pub const ra8_ssicr_mask_t = u32;
pub const k_ra8_ssie_mask_ren: ra8_ssicr_mask_t = 0x00000001;
pub const k_ra8_ssie_mask_ten: ra8_ssicr_mask_t = 0x00000002;
pub const k_ra8_ssie_mask_ren_ten: ra8_ssicr_mask_t = 0x00000003;
pub const k_ra8_ssie_mask_muen: ra8_ssicr_mask_t = 0x00000008;
pub const k_ra8_ssie_mask_ckdv: ra8_ssicr_mask_t = 0x000000F0;
pub const k_ra8_ssie_mask_del: ra8_ssicr_mask_t = 0x00000100;
pub const k_ra8_ssie_mask_pdta: ra8_ssicr_mask_t = 0x00000200;
pub const k_ra8_ssie_mask_sdta: ra8_ssicr_mask_t = 0x00000400;
pub const k_ra8_ssie_mask_spdp: ra8_ssicr_mask_t = 0x00000800;
pub const k_ra8_ssie_mask_lrckp: ra8_ssicr_mask_t = 0x00001000;
pub const k_ra8_ssie_mask_bckp: ra8_ssicr_mask_t = 0x00002000;
pub const k_ra8_ssie_mask_mst: ra8_ssicr_mask_t = 0x00004000;
pub const k_ra8_ssie_mask_swl: ra8_ssicr_mask_t = 0x00070000;
pub const k_ra8_ssie_mask_dwl: ra8_ssicr_mask_t = 0x00380000;
pub const k_ra8_ssie_mask_frm: ra8_ssicr_mask_t = 0x00C00000;
pub const k_ra8_ssie_mask_iien: ra8_ssicr_mask_t = 0x02000000;
pub const k_ra8_ssie_mask_roien: ra8_ssicr_mask_t = 0x04000000;
pub const k_ra8_ssie_mask_ruien: ra8_ssicr_mask_t = 0x08000000;
pub const k_ra8_ssie_mask_toien: ra8_ssicr_mask_t = 0x10000000;
pub const k_ra8_ssie_mask_tuien: ra8_ssicr_mask_t = 0x20000000;
pub const k_ra8_ssie_mask_cks: ra8_ssicr_mask_t = 0x40000000;
pub const k_ra8_ssie_mask_irq_all: ra8_ssicr_mask_t = 0x3E000000;
pub const k_ra8_ssie_mask_err_ien: ra8_ssicr_mask_t = 0x3C000000;

pub const ra8_ssisr_mask_t = u32;
pub const k_ra8_ssie_mask_idst: ra8_ssisr_mask_t = 0x00000001;
pub const k_ra8_ssie_mask_iirq: ra8_ssisr_mask_t = 0x02000000;
pub const k_ra8_ssie_mask_roirq: ra8_ssisr_mask_t = 0x04000000;
pub const k_ra8_ssie_mask_ruirq: ra8_ssisr_mask_t = 0x08000000;
pub const k_ra8_ssie_mask_toirq: ra8_ssisr_mask_t = 0x10000000;
pub const k_ra8_ssie_mask_tuirq: ra8_ssisr_mask_t = 0x20000000;
pub const k_ra8_ssie_mask_err_all: ra8_ssisr_mask_t = 0x3C000000;
pub const k_ra8_ssie_mask_evt_all: ra8_ssisr_mask_t = 0x3E000000;

pub const ra8_ssifcr_mask_t = u32;
pub const k_ra8_ssie_mask_rfrst: ra8_ssifcr_mask_t = 0x00000001;
pub const k_ra8_ssie_mask_tfrst: ra8_ssifcr_mask_t = 0x00000002;
pub const k_ra8_ssie_mask_rfrst_tfrst: ra8_ssifcr_mask_t = 0x00000003;
pub const k_ra8_ssie_mask_rie: ra8_ssifcr_mask_t = 0x00000004;
pub const k_ra8_ssie_mask_tie: ra8_ssifcr_mask_t = 0x00000008;
pub const k_ra8_ssie_mask_rie_tie: ra8_ssifcr_mask_t = 0x0000000C;
pub const k_ra8_ssie_mask_rtrg: ra8_ssifcr_mask_t = 0x00000030;
pub const k_ra8_ssie_mask_ttrg: ra8_ssifcr_mask_t = 0x000000C0;
pub const k_ra8_ssie_mask_bsw: ra8_ssifcr_mask_t = 0x00000800;
pub const k_ra8_ssie_mask_ssirst: ra8_ssifcr_mask_t = 0x00010000;
pub const k_ra8_ssie_mask_aucke: ra8_ssifcr_mask_t = 0x80000000;

pub const ra8_ssifcr_shift_t = u8;
pub const k_ra8_ssie_shift_rtrg: ra8_ssifcr_shift_t = 4;
pub const k_ra8_ssie_shift_ttrg: ra8_ssifcr_shift_t = 6;

pub const ra8_ssifsr_mask_t = u32;
pub const k_ra8_ssie_mask_rdf: ra8_ssifsr_mask_t = 0x00000001;
pub const k_ra8_ssie_mask_rdc: ra8_ssifsr_mask_t = 0x00003F00;
pub const k_ra8_ssie_mask_tde: ra8_ssifsr_mask_t = 0x00010000;
pub const k_ra8_ssie_mask_tdc: ra8_ssifsr_mask_t = 0x3F000000;
pub const k_ra8_ssie_mask_rdf_clear: ra8_ssifsr_mask_t = 0x00010000;
pub const k_ra8_ssie_mask_tde_clear: ra8_ssifsr_mask_t = 0x00000001;

pub const ra8_ssifsr_shift_t = u8;
pub const k_ra8_ssie_shift_rdc: ra8_ssifsr_shift_t = 8;
pub const k_ra8_ssie_shift_tdc: ra8_ssifsr_shift_t = 24;

pub const ra8_ssiofr_mask_t = u32;
pub const k_ra8_ssie_mask_omod: ra8_ssiofr_mask_t = 0x00000003;
pub const k_ra8_ssie_mask_lrcont: ra8_ssiofr_mask_t = 0x00000100;
pub const k_ra8_ssie_mask_bckastp: ra8_ssiofr_mask_t = 0x00000200;

pub const ra8_ssiscr_mask_t = u32;
pub const k_ra8_ssie_mask_rdfs: ra8_ssiscr_mask_t = 0x0000001F;
pub const k_ra8_ssie_mask_tdes: ra8_ssiscr_mask_t = 0x00001F00;

pub const ra8_ssiscr_shift_t = u8;
pub const k_ra8_ssie_shift_rdfs: ra8_ssiscr_shift_t = 0;
pub const k_ra8_ssie_shift_tdes: ra8_ssiscr_shift_t = 8;

pub const ra8_ssie_omod_t = u8;
pub const k_ra8_ssie_omod_i2s: ra8_ssie_omod_t = 0;
pub const k_ra8_ssie_omod_tdm: ra8_ssie_omod_t = 1;
pub const k_ra8_ssie_omod_monaural: ra8_ssie_omod_t = 2;

pub const ra8_ssie_frm_t = u8;
pub const k_ra8_ssie_frm_default: ra8_ssie_frm_t = 0;
pub const k_ra8_ssie_frm_alt1: ra8_ssie_frm_t = 1;
pub const k_ra8_ssie_frm_alt2: ra8_ssie_frm_t = 2;
pub const k_ra8_ssie_frm_alt3: ra8_ssie_frm_t = 3;

pub const r_ssie_regs_t = extern struct {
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

pub inline fn ra8_ssie(channel: u8) ?*volatile r_ssie_regs_t {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(k_ra8_ssie_channel_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_ssie0_base_addr + (channel) * @as(usize, @intCast(k_ra8_ssie_channel_stride)))));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `sci` peripheral register definitions and MMIO accessors.

pub const ra8_sci_base_addr_t = usize;
pub const k_ra8_sci0_base_addr: ra8_sci_base_addr_t = 0x40358000;
pub const k_ra8_sci1_base_addr: ra8_sci_base_addr_t = 0x40358100;
pub const k_ra8_sci2_base_addr: ra8_sci_base_addr_t = 0x40358200;
pub const k_ra8_sci3_base_addr: ra8_sci_base_addr_t = 0x40358300;
pub const k_ra8_sci4_base_addr: ra8_sci_base_addr_t = 0x40358400;
pub const k_ra8_sci5_base_addr: ra8_sci_base_addr_t = 0x40358500;
pub const k_ra8_sci6_base_addr: ra8_sci_base_addr_t = 0x40358600;
pub const k_ra8_sci7_base_addr: ra8_sci_base_addr_t = 0x40358700;
pub const k_ra8_sci8_base_addr: ra8_sci_base_addr_t = 0x40358800;
pub const k_ra8_sci9_base_addr: ra8_sci_base_addr_t = 0x40358900;

pub const ra8_sci_limits_t = u16;
pub const k_ra8_sci_channel_count: ra8_sci_limits_t = 10;
pub const k_ra8_sci_channel_max: ra8_sci_limits_t = 9;
pub const k_ra8_sci_channel_stride: ra8_sci_limits_t = 0x100;

pub const r_sci_regs_t = extern struct {
    RDR: u32,
    TDR: u32,
    CCR0: u32,
    CCR1: u32,
    CCR2: u32,
    CCR3: u32,
    CCR4: u32,
    CESR: u32,
    ICR: u32,
    FCR: u32,
    _r_28: u32,
    MCR: u32,
    DCR: u32,
    XCR0: u32,
    XCR1: u32,
    XCR2: u32,
    _r_40: [2]u32,
    CSR: u32,
    ISR: u32,
    FRSR: u32,
    FTSR: u32,
    MSR: u32,
    XSR0: u32,
    XSR1: u32,
    _r_64: u32,
    CFCLR: u32,
    ICFCLR: u32,
    FFCLR: u32,
    MFCLR: u32,
    XFCLR: u32,
};

pub inline fn ra8_sci(channel: u8) ?*volatile r_sci_regs_t {
    if (@as(u32, @intCast(channel)) > @as(u32, @intCast(k_ra8_sci_channel_max))) return null;
    return @ptrFromInt((@as(usize, k_ra8_sci0_base_addr + (channel) * @as(usize, @intCast(k_ra8_sci_channel_stride)))));
}

pub const ra8_sci_ccr0_bit_t = u8;
pub const k_ra8_sci_ccr0_bit_re: ra8_sci_ccr0_bit_t = 0;
pub const k_ra8_sci_ccr0_bit_te: ra8_sci_ccr0_bit_t = 4;
pub const k_ra8_sci_ccr0_bit_mpie: ra8_sci_ccr0_bit_t = 8;
pub const k_ra8_sci_ccr0_bit_dcme: ra8_sci_ccr0_bit_t = 9;
pub const k_ra8_sci_ccr0_bit_idsel: ra8_sci_ccr0_bit_t = 10;
pub const k_ra8_sci_ccr0_bit_rie: ra8_sci_ccr0_bit_t = 16;
pub const k_ra8_sci_ccr0_bit_tie: ra8_sci_ccr0_bit_t = 20;
pub const k_ra8_sci_ccr0_bit_teie: ra8_sci_ccr0_bit_t = 21;
pub const k_ra8_sci_ccr0_bit_sse: ra8_sci_ccr0_bit_t = 24;

pub const ra8_sci_ccr1_bit_t = u8;
pub const k_ra8_sci_ccr1_bit_ctse: ra8_sci_ccr1_bit_t = 0;
pub const k_ra8_sci_ccr1_bit_ctspen: ra8_sci_ccr1_bit_t = 1;
pub const k_ra8_sci_ccr1_bit_spb2dt: ra8_sci_ccr1_bit_t = 4;
pub const k_ra8_sci_ccr1_bit_spb2io: ra8_sci_ccr1_bit_t = 5;
pub const k_ra8_sci_ccr1_bit_pe: ra8_sci_ccr1_bit_t = 8;
pub const k_ra8_sci_ccr1_bit_pm: ra8_sci_ccr1_bit_t = 9;
pub const k_ra8_sci_ccr1_bit_tinv: ra8_sci_ccr1_bit_t = 12;
pub const k_ra8_sci_ccr1_bit_rinv: ra8_sci_ccr1_bit_t = 13;
pub const k_ra8_sci_ccr1_bit_splp: ra8_sci_ccr1_bit_t = 16;
pub const k_ra8_sci_ccr1_bit_sharps: ra8_sci_ccr1_bit_t = 20;
pub const k_ra8_sci_ccr1_bit_nfen: ra8_sci_ccr1_bit_t = 28;
pub const k_ra8_sci_ccr1_bit_nfm: ra8_sci_ccr1_bit_t = 29;

pub const ra8_sci_ccr2_bit_t = u8;
pub const k_ra8_sci_ccr2_bit_bgdm: ra8_sci_ccr2_bit_t = 4;
pub const k_ra8_sci_ccr2_bit_abcs: ra8_sci_ccr2_bit_t = 5;
pub const k_ra8_sci_ccr2_bit_abcse: ra8_sci_ccr2_bit_t = 6;
pub const k_ra8_sci_ccr2_bit_abcse2: ra8_sci_ccr2_bit_t = 7;
pub const k_ra8_sci_ccr2_shift_brr: ra8_sci_ccr2_bit_t = 8;
pub const k_ra8_sci_ccr2_bit_brme: ra8_sci_ccr2_bit_t = 16;
pub const k_ra8_sci_ccr2_shift_cks: ra8_sci_ccr2_bit_t = 20;
pub const k_ra8_sci_ccr2_shift_mddr: ra8_sci_ccr2_bit_t = 24;

pub const ra8_sci_ccr2_mask_t = u32;
pub const k_ra8_sci_ccr2_mask_brr_field: ra8_sci_ccr2_mask_t = @as(u32, 0x000000FF) << 8;
pub const k_ra8_sci_ccr2_mask_brr_byte: ra8_sci_ccr2_mask_t = 0xFF;
pub const k_ra8_sci_ccr2_mask_cks_field: ra8_sci_ccr2_mask_t = @as(u32, 0x3) << 20;
pub const k_ra8_sci_ccr2_mask_mddr_field: ra8_sci_ccr2_mask_t = @as(u32, 0xFF) << 24;

pub const ra8_sci_ccr2_brr_const_t = u32;
pub const k_ra8_sci_brr_async_divisor: ra8_sci_ccr2_brr_const_t = 32;

pub const ra8_sci_ccr2_mddr_const_t = u32;
pub const k_ra8_sci_mddr_default: ra8_sci_ccr2_mddr_const_t = 0xFF;

pub const ra8_sci_ccr3_bit_t = u8;
pub const k_ra8_sci_ccr3_bit_cpha: ra8_sci_ccr3_bit_t = 0;
pub const k_ra8_sci_ccr3_bit_cpol: ra8_sci_ccr3_bit_t = 1;
pub const k_ra8_sci_ccr3_bit_bpen: ra8_sci_ccr3_bit_t = 7;
pub const k_ra8_sci_ccr3_shift_chr: ra8_sci_ccr3_bit_t = 8;
pub const k_ra8_sci_ccr3_bit_lsbf: ra8_sci_ccr3_bit_t = 12;
pub const k_ra8_sci_ccr3_bit_sinv: ra8_sci_ccr3_bit_t = 13;
pub const k_ra8_sci_ccr3_bit_stp: ra8_sci_ccr3_bit_t = 14;
pub const k_ra8_sci_ccr3_bit_rxdesel: ra8_sci_ccr3_bit_t = 15;
pub const k_ra8_sci_ccr3_shift_mod: ra8_sci_ccr3_bit_t = 16;
pub const k_ra8_sci_ccr3_bit_mp: ra8_sci_ccr3_bit_t = 19;
pub const k_ra8_sci_ccr3_bit_fm: ra8_sci_ccr3_bit_t = 20;
pub const k_ra8_sci_ccr3_bit_den: ra8_sci_ccr3_bit_t = 21;
pub const k_ra8_sci_ccr3_shift_cke: ra8_sci_ccr3_bit_t = 24;
pub const k_ra8_sci_ccr3_bit_acs0: ra8_sci_ccr3_bit_t = 26;
pub const k_ra8_sci_ccr3_bit_gm: ra8_sci_ccr3_bit_t = 28;
pub const k_ra8_sci_ccr3_bit_blk: ra8_sci_ccr3_bit_t = 29;

pub const ra8_sci_ccr3_chr_t = u32;
pub const k_ra8_sci_ccr3_chr_9bit_a: ra8_sci_ccr3_chr_t = 0x0;
pub const k_ra8_sci_ccr3_chr_9bit_b: ra8_sci_ccr3_chr_t = 0x1;
pub const k_ra8_sci_ccr3_chr_8bit: ra8_sci_ccr3_chr_t = 0x2;
pub const k_ra8_sci_ccr3_chr_7bit: ra8_sci_ccr3_chr_t = 0x3;

pub const ra8_sci_ccr3_mod_t = u32;
pub const k_ra8_sci_ccr3_mod_async: ra8_sci_ccr3_mod_t = 0x0;
pub const k_ra8_sci_ccr3_mod_smartcard: ra8_sci_ccr3_mod_t = 0x1;
pub const k_ra8_sci_ccr3_mod_clocksync: ra8_sci_ccr3_mod_t = 0x2;
pub const k_ra8_sci_ccr3_mod_simple_spi: ra8_sci_ccr3_mod_t = 0x3;
pub const k_ra8_sci_ccr3_mod_simple_iic: ra8_sci_ccr3_mod_t = 0x4;
pub const k_ra8_sci_ccr3_mod_manchester: ra8_sci_ccr3_mod_t = 0x5;
pub const k_ra8_sci_ccr3_mod_simple_lin: ra8_sci_ccr3_mod_t = 0x6;

pub const ra8_sci_ccr3_mod_mask_t = u32;
pub const k_ra8_sci_ccr3_mask_mod: ra8_sci_ccr3_mod_mask_t = 0x00070000;

pub const ra8_sci_xcr0_bit_t = u8;
pub const k_ra8_sci_xcr0_shift_tcss: ra8_sci_xcr0_bit_t = 0;
pub const k_ra8_sci_xcr0_bit_bfe: ra8_sci_xcr0_bit_t = 8;
pub const k_ra8_sci_xcr0_bit_cf0re: ra8_sci_xcr0_bit_t = 9;
pub const k_ra8_sci_xcr0_shift_cf1ds: ra8_sci_xcr0_bit_t = 10;
pub const k_ra8_sci_xcr0_bit_pibe: ra8_sci_xcr0_bit_t = 12;
pub const k_ra8_sci_xcr0_shift_pibs: ra8_sci_xcr0_bit_t = 13;
pub const k_ra8_sci_xcr0_bit_bfoie: ra8_sci_xcr0_bit_t = 16;
pub const k_ra8_sci_xcr0_bit_bcdie: ra8_sci_xcr0_bit_t = 17;
pub const k_ra8_sci_xcr0_bit_bfdie: ra8_sci_xcr0_bit_t = 20;
pub const k_ra8_sci_xcr0_bit_cofie: ra8_sci_xcr0_bit_t = 21;
pub const k_ra8_sci_xcr0_bit_aedie: ra8_sci_xcr0_bit_t = 22;
pub const k_ra8_sci_xcr0_shift_bccs: ra8_sci_xcr0_bit_t = 24;

pub const ra8_sci_xcr0_tcss_t = u32;
pub const k_ra8_sci_xcr0_tcss_div4: ra8_sci_xcr0_tcss_t = 0x1;
pub const k_ra8_sci_xcr0_tcss_div16: ra8_sci_xcr0_tcss_t = 0x2;
pub const k_ra8_sci_xcr0_tcss_div64: ra8_sci_xcr0_tcss_t = 0x3;

pub const ra8_sci_xcr1_bit_t = u8;
pub const k_ra8_sci_xcr1_bit_tcst: ra8_sci_xcr1_bit_t = 0;
pub const k_ra8_sci_xcr1_bit_sdst: ra8_sci_xcr1_bit_t = 4;
pub const k_ra8_sci_xcr1_bit_bmen: ra8_sci_xcr1_bit_t = 5;
pub const k_ra8_sci_xcr1_shift_pcf1d: ra8_sci_xcr1_bit_t = 8;
pub const k_ra8_sci_xcr1_shift_scf1d: ra8_sci_xcr1_bit_t = 16;
pub const k_ra8_sci_xcr1_shift_cf1ce: ra8_sci_xcr1_bit_t = 24;

pub const ra8_sci_xcr2_bit_t = u8;
pub const k_ra8_sci_xcr2_shift_cf0d: ra8_sci_xcr2_bit_t = 0;
pub const k_ra8_sci_xcr2_shift_cf0ce: ra8_sci_xcr2_bit_t = 8;
pub const k_ra8_sci_xcr2_shift_bflw: ra8_sci_xcr2_bit_t = 16;

pub const ra8_sci_xcr2_bflw_t = u32;
pub const k_ra8_sci_xcr2_bflw_reset: ra8_sci_xcr2_bflw_t = 0xFFFE;
pub const k_ra8_sci_xcr2_bflw_max: ra8_sci_xcr2_bflw_t = 0xFFFE;

pub const ra8_sci_xsr0_bit_t = u8;
pub const k_ra8_sci_xsr0_bit_sfsf: ra8_sci_xsr0_bit_t = 0;
pub const k_ra8_sci_xsr0_bit_rxdsf: ra8_sci_xsr0_bit_t = 1;
pub const k_ra8_sci_xsr0_bit_bfof: ra8_sci_xsr0_bit_t = 8;
pub const k_ra8_sci_xsr0_bit_bcdf: ra8_sci_xsr0_bit_t = 9;
pub const k_ra8_sci_xsr0_bit_bfdf: ra8_sci_xsr0_bit_t = 10;
pub const k_ra8_sci_xsr0_bit_cf0mf: ra8_sci_xsr0_bit_t = 11;
pub const k_ra8_sci_xsr0_bit_cf1mf: ra8_sci_xsr0_bit_t = 12;
pub const k_ra8_sci_xsr0_bit_pibdf: ra8_sci_xsr0_bit_t = 13;
pub const k_ra8_sci_xsr0_bit_cof: ra8_sci_xsr0_bit_t = 14;
pub const k_ra8_sci_xsr0_bit_aedf: ra8_sci_xsr0_bit_t = 15;

pub const ra8_sci_xsr1_field_t = u32;
pub const k_ra8_sci_xsr1_shift_tcnt: ra8_sci_xsr1_field_t = 0;
pub const k_ra8_sci_xsr1_mask_tcnt: ra8_sci_xsr1_field_t = 0xFFFF;

pub const ra8_sci_xfclr_bit_t = u8;
pub const k_ra8_sci_xfclr_bit_bfoc: ra8_sci_xfclr_bit_t = 8;
pub const k_ra8_sci_xfclr_bit_bcdc: ra8_sci_xfclr_bit_t = 9;
pub const k_ra8_sci_xfclr_bit_bfdc: ra8_sci_xfclr_bit_t = 10;
pub const k_ra8_sci_xfclr_bit_cf0mc: ra8_sci_xfclr_bit_t = 11;
pub const k_ra8_sci_xfclr_bit_cf1mc: ra8_sci_xfclr_bit_t = 12;
pub const k_ra8_sci_xfclr_bit_pibdc: ra8_sci_xfclr_bit_t = 13;
pub const k_ra8_sci_xfclr_bit_cofc: ra8_sci_xfclr_bit_t = 14;
pub const k_ra8_sci_xfclr_bit_aedc: ra8_sci_xfclr_bit_t = 15;

pub const ra8_sci_xfclr_default_t = u32;
pub const k_ra8_sci_xfclr_default: ra8_sci_xfclr_default_t = 0x0000FF00;

pub const ra8_sci_csr_bit_t = u8;
pub const k_ra8_sci_csr_bit_ers: ra8_sci_csr_bit_t = 4;
pub const k_ra8_sci_csr_bit_rxdmon: ra8_sci_csr_bit_t = 15;
pub const k_ra8_sci_csr_bit_dcmf: ra8_sci_csr_bit_t = 16;
pub const k_ra8_sci_csr_bit_dper: ra8_sci_csr_bit_t = 17;
pub const k_ra8_sci_csr_bit_dfer: ra8_sci_csr_bit_t = 18;
pub const k_ra8_sci_csr_bit_orer: ra8_sci_csr_bit_t = 24;
pub const k_ra8_sci_csr_bit_mff: ra8_sci_csr_bit_t = 26;
pub const k_ra8_sci_csr_bit_per: ra8_sci_csr_bit_t = 27;
pub const k_ra8_sci_csr_bit_fer: ra8_sci_csr_bit_t = 28;
pub const k_ra8_sci_csr_bit_tdre: ra8_sci_csr_bit_t = 29;
pub const k_ra8_sci_csr_bit_tend: ra8_sci_csr_bit_t = 30;
pub const k_ra8_sci_csr_bit_rdrf: ra8_sci_csr_bit_t = 31;

pub const ra8_sci_cfclr_bit_t = u8;
pub const k_ra8_sci_cfclr_bit_ersc: ra8_sci_cfclr_bit_t = 4;
pub const k_ra8_sci_cfclr_bit_dcmfc: ra8_sci_cfclr_bit_t = 16;
pub const k_ra8_sci_cfclr_bit_dperc: ra8_sci_cfclr_bit_t = 17;
pub const k_ra8_sci_cfclr_bit_dferc: ra8_sci_cfclr_bit_t = 18;
pub const k_ra8_sci_cfclr_bit_orerc: ra8_sci_cfclr_bit_t = 24;
pub const k_ra8_sci_cfclr_bit_mffc: ra8_sci_cfclr_bit_t = 26;
pub const k_ra8_sci_cfclr_bit_perc: ra8_sci_cfclr_bit_t = 27;
pub const k_ra8_sci_cfclr_bit_ferc: ra8_sci_cfclr_bit_t = 28;
pub const k_ra8_sci_cfclr_bit_tdrec: ra8_sci_cfclr_bit_t = 29;
pub const k_ra8_sci_cfclr_bit_rdrfc: ra8_sci_cfclr_bit_t = 31;

pub const ra8_sci_cfclr_default_t = u32;
pub const k_ra8_sci_cfclr_default: ra8_sci_cfclr_default_t = 0x9D070010;

pub const ra8_sci_ffclr_bit_t = u8;
pub const k_ra8_sci_ffclr_bit_drc: ra8_sci_ffclr_bit_t = 0;

pub const ra8_sci_ffclr_default_t = u32;
pub const k_ra8_sci_ffclr_default: ra8_sci_ffclr_default_t = 0x00000001;

pub const ra8_sci_data_mask_t = u32;
pub const k_ra8_sci_rdr_mask_data8: ra8_sci_data_mask_t = 0xFF;
pub const k_ra8_sci_tdr_mask_data8: ra8_sci_data_mask_t = 0xFF;

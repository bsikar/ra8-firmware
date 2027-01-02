//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `sci` peripheral register definitions and MMIO accessors.

pub const Ra8SciBaseAddr = usize;
pub const ra8_sci0_base_addr: Ra8SciBaseAddr = 0x40358000;
pub const ra8_sci0_ns_base_addr: Ra8SciBaseAddr = 0x50358000;
pub const ra8_sci1_base_addr: Ra8SciBaseAddr = 0x40358100;
pub const ra8_sci1_ns_base_addr: Ra8SciBaseAddr = 0x50358100;
pub const ra8_sci2_base_addr: Ra8SciBaseAddr = 0x40358200;
pub const ra8_sci2_ns_base_addr: Ra8SciBaseAddr = 0x50358200;
pub const ra8_sci3_base_addr: Ra8SciBaseAddr = 0x40358300;
pub const ra8_sci3_ns_base_addr: Ra8SciBaseAddr = 0x50358300;
pub const ra8_sci4_base_addr: Ra8SciBaseAddr = 0x40358400;
pub const ra8_sci4_ns_base_addr: Ra8SciBaseAddr = 0x50358400;
pub const ra8_sci5_base_addr: Ra8SciBaseAddr = 0x40358500;
pub const ra8_sci5_ns_base_addr: Ra8SciBaseAddr = 0x50358500;
pub const ra8_sci6_base_addr: Ra8SciBaseAddr = 0x40358600;
pub const ra8_sci6_ns_base_addr: Ra8SciBaseAddr = 0x50358600;
pub const ra8_sci7_base_addr: Ra8SciBaseAddr = 0x40358700;
pub const ra8_sci7_ns_base_addr: Ra8SciBaseAddr = 0x50358700;
pub const ra8_sci8_base_addr: Ra8SciBaseAddr = 0x40358800;
pub const ra8_sci8_ns_base_addr: Ra8SciBaseAddr = 0x50358800;
pub const ra8_sci9_base_addr: Ra8SciBaseAddr = 0x40358900;
pub const ra8_sci9_ns_base_addr: Ra8SciBaseAddr = 0x50358900;

pub const Ra8SciLimits = u16;
pub const ra8_sci_channel_count: Ra8SciLimits = 10;
pub const ra8_sci_channel_max: Ra8SciLimits = 9;
pub const ra8_sci_channel_stride: Ra8SciLimits = 0x100;

pub const RSciRegs = extern struct {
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

pub inline fn ra8_sci(channel: u8) ?*volatile RSciRegs {
    if (@as(u32, @intCast(channel)) > @as(u32, @intCast(ra8_sci_channel_max))) return null;
    return @ptrFromInt((@as(usize, ra8_sci0_base_addr + (channel) * @as(usize, @intCast(ra8_sci_channel_stride)))));
}

pub const Ra8SciCcr0Bit = u8;
pub const ra8_sci_ccr0_bit_re: Ra8SciCcr0Bit = 0;
pub const ra8_sci_ccr0_bit_te: Ra8SciCcr0Bit = 4;
pub const ra8_sci_ccr0_bit_mpie: Ra8SciCcr0Bit = 8;
pub const ra8_sci_ccr0_bit_dcme: Ra8SciCcr0Bit = 9;
pub const ra8_sci_ccr0_bit_idsel: Ra8SciCcr0Bit = 10;
pub const ra8_sci_ccr0_bit_rie: Ra8SciCcr0Bit = 16;
pub const ra8_sci_ccr0_bit_tie: Ra8SciCcr0Bit = 20;
pub const ra8_sci_ccr0_bit_teie: Ra8SciCcr0Bit = 21;
pub const ra8_sci_ccr0_bit_sse: Ra8SciCcr0Bit = 24;

pub const Ra8SciCcr1Bit = u8;
pub const ra8_sci_ccr1_bit_ctse: Ra8SciCcr1Bit = 0;
pub const ra8_sci_ccr1_bit_ctspen: Ra8SciCcr1Bit = 1;
pub const ra8_sci_ccr1_bit_spb2dt: Ra8SciCcr1Bit = 4;
pub const ra8_sci_ccr1_bit_spb2io: Ra8SciCcr1Bit = 5;
pub const ra8_sci_ccr1_bit_pe: Ra8SciCcr1Bit = 8;
pub const ra8_sci_ccr1_bit_pm: Ra8SciCcr1Bit = 9;
pub const ra8_sci_ccr1_bit_tinv: Ra8SciCcr1Bit = 12;
pub const ra8_sci_ccr1_bit_rinv: Ra8SciCcr1Bit = 13;
pub const ra8_sci_ccr1_bit_splp: Ra8SciCcr1Bit = 16;
pub const ra8_sci_ccr1_bit_sharps: Ra8SciCcr1Bit = 20;
pub const ra8_sci_ccr1_bit_nfen: Ra8SciCcr1Bit = 28;
pub const ra8_sci_ccr1_bit_nfm: Ra8SciCcr1Bit = 29;

pub const Ra8SciCcr2Bit = u8;
pub const ra8_sci_ccr2_bit_bgdm: Ra8SciCcr2Bit = 4;
pub const ra8_sci_ccr2_bit_abcs: Ra8SciCcr2Bit = 5;
pub const ra8_sci_ccr2_bit_abcse: Ra8SciCcr2Bit = 6;
pub const ra8_sci_ccr2_bit_abcse2: Ra8SciCcr2Bit = 7;
pub const ra8_sci_ccr2_shift_brr: Ra8SciCcr2Bit = 8;
pub const ra8_sci_ccr2_bit_brme: Ra8SciCcr2Bit = 16;
pub const ra8_sci_ccr2_shift_cks: Ra8SciCcr2Bit = 20;
pub const ra8_sci_ccr2_shift_mddr: Ra8SciCcr2Bit = 24;

pub const Ra8SciCcr2Mask = u32;
pub const ra8_sci_ccr2_mask_brr_field: Ra8SciCcr2Mask = @as(u32, 0x000000FF) << 8;
pub const ra8_sci_ccr2_mask_brr_byte: Ra8SciCcr2Mask = 0xFF;
pub const ra8_sci_ccr2_mask_cks_field: Ra8SciCcr2Mask = @as(u32, 0x3) << 20;
pub const ra8_sci_ccr2_mask_mddr_field: Ra8SciCcr2Mask = @as(u32, 0xFF) << 24;

pub const Ra8SciCcr2BrrConst = u32;
pub const ra8_sci_brr_async_divisor: Ra8SciCcr2BrrConst = 32;

pub const Ra8SciCcr2MddrConst = u32;
pub const ra8_sci_mddr_default: Ra8SciCcr2MddrConst = 0xFF;

pub const Ra8SciCcr3Bit = u8;
pub const ra8_sci_ccr3_bit_cpha: Ra8SciCcr3Bit = 0;
pub const ra8_sci_ccr3_bit_cpol: Ra8SciCcr3Bit = 1;
pub const ra8_sci_ccr3_bit_bpen: Ra8SciCcr3Bit = 7;
pub const ra8_sci_ccr3_shift_chr: Ra8SciCcr3Bit = 8;
pub const ra8_sci_ccr3_bit_lsbf: Ra8SciCcr3Bit = 12;
pub const ra8_sci_ccr3_bit_sinv: Ra8SciCcr3Bit = 13;
pub const ra8_sci_ccr3_bit_stp: Ra8SciCcr3Bit = 14;
pub const ra8_sci_ccr3_bit_rxdesel: Ra8SciCcr3Bit = 15;
pub const ra8_sci_ccr3_shift_mod: Ra8SciCcr3Bit = 16;
pub const ra8_sci_ccr3_bit_mp: Ra8SciCcr3Bit = 19;
pub const ra8_sci_ccr3_bit_fm: Ra8SciCcr3Bit = 20;
pub const ra8_sci_ccr3_bit_den: Ra8SciCcr3Bit = 21;
pub const ra8_sci_ccr3_shift_cke: Ra8SciCcr3Bit = 24;
pub const ra8_sci_ccr3_bit_acs0: Ra8SciCcr3Bit = 26;
pub const ra8_sci_ccr3_bit_gm: Ra8SciCcr3Bit = 28;
pub const ra8_sci_ccr3_bit_blk: Ra8SciCcr3Bit = 29;

pub const Ra8SciCcr3Chr = u32;
pub const ra8_sci_ccr3_chr_9bit_a: Ra8SciCcr3Chr = 0x0;
pub const ra8_sci_ccr3_chr_9bit_b: Ra8SciCcr3Chr = 0x1;
pub const ra8_sci_ccr3_chr_8bit: Ra8SciCcr3Chr = 0x2;
pub const ra8_sci_ccr3_chr_7bit: Ra8SciCcr3Chr = 0x3;

pub const Ra8SciCcr3Mod = u32;
pub const ra8_sci_ccr3_mod_async: Ra8SciCcr3Mod = 0x0;
pub const ra8_sci_ccr3_mod_smartcard: Ra8SciCcr3Mod = 0x1;
pub const ra8_sci_ccr3_mod_clocksync: Ra8SciCcr3Mod = 0x2;
pub const ra8_sci_ccr3_mod_simple_spi: Ra8SciCcr3Mod = 0x3;
pub const ra8_sci_ccr3_mod_simple_iic: Ra8SciCcr3Mod = 0x4;
pub const ra8_sci_ccr3_mod_manchester: Ra8SciCcr3Mod = 0x5;
pub const ra8_sci_ccr3_mod_simple_lin: Ra8SciCcr3Mod = 0x6;

pub const Ra8SciCcr3ModMask = u32;
pub const ra8_sci_ccr3_mask_mod: Ra8SciCcr3ModMask = 0x00070000;

pub const Ra8SciXcr0Bit = u8;
pub const ra8_sci_xcr0_shift_tcss: Ra8SciXcr0Bit = 0;
pub const ra8_sci_xcr0_bit_bfe: Ra8SciXcr0Bit = 8;
pub const ra8_sci_xcr0_bit_cf0re: Ra8SciXcr0Bit = 9;
pub const ra8_sci_xcr0_shift_cf1ds: Ra8SciXcr0Bit = 10;
pub const ra8_sci_xcr0_bit_pibe: Ra8SciXcr0Bit = 12;
pub const ra8_sci_xcr0_shift_pibs: Ra8SciXcr0Bit = 13;
pub const ra8_sci_xcr0_bit_bfoie: Ra8SciXcr0Bit = 16;
pub const ra8_sci_xcr0_bit_bcdie: Ra8SciXcr0Bit = 17;
pub const ra8_sci_xcr0_bit_bfdie: Ra8SciXcr0Bit = 20;
pub const ra8_sci_xcr0_bit_cofie: Ra8SciXcr0Bit = 21;
pub const ra8_sci_xcr0_bit_aedie: Ra8SciXcr0Bit = 22;
pub const ra8_sci_xcr0_shift_bccs: Ra8SciXcr0Bit = 24;

pub const Ra8SciXcr0Tcss = u32;
pub const ra8_sci_xcr0_tcss_div4: Ra8SciXcr0Tcss = 0x1;
pub const ra8_sci_xcr0_tcss_div16: Ra8SciXcr0Tcss = 0x2;
pub const ra8_sci_xcr0_tcss_div64: Ra8SciXcr0Tcss = 0x3;

pub const Ra8SciXcr1Bit = u8;
pub const ra8_sci_xcr1_bit_tcst: Ra8SciXcr1Bit = 0;
pub const ra8_sci_xcr1_bit_sdst: Ra8SciXcr1Bit = 4;
pub const ra8_sci_xcr1_bit_bmen: Ra8SciXcr1Bit = 5;
pub const ra8_sci_xcr1_shift_pcf1d: Ra8SciXcr1Bit = 8;
pub const ra8_sci_xcr1_shift_scf1d: Ra8SciXcr1Bit = 16;
pub const ra8_sci_xcr1_shift_cf1ce: Ra8SciXcr1Bit = 24;

pub const Ra8SciXcr2Bit = u8;
pub const ra8_sci_xcr2_shift_cf0d: Ra8SciXcr2Bit = 0;
pub const ra8_sci_xcr2_shift_cf0ce: Ra8SciXcr2Bit = 8;
pub const ra8_sci_xcr2_shift_bflw: Ra8SciXcr2Bit = 16;

pub const Ra8SciXcr2Bflw = u32;
pub const ra8_sci_xcr2_bflw_reset: Ra8SciXcr2Bflw = 0xFFFE;
pub const ra8_sci_xcr2_bflw_max: Ra8SciXcr2Bflw = 0xFFFE;

pub const Ra8SciXsr0Bit = u8;
pub const ra8_sci_xsr0_bit_sfsf: Ra8SciXsr0Bit = 0;
pub const ra8_sci_xsr0_bit_rxdsf: Ra8SciXsr0Bit = 1;
pub const ra8_sci_xsr0_bit_bfof: Ra8SciXsr0Bit = 8;
pub const ra8_sci_xsr0_bit_bcdf: Ra8SciXsr0Bit = 9;
pub const ra8_sci_xsr0_bit_bfdf: Ra8SciXsr0Bit = 10;
pub const ra8_sci_xsr0_bit_cf0mf: Ra8SciXsr0Bit = 11;
pub const ra8_sci_xsr0_bit_cf1mf: Ra8SciXsr0Bit = 12;
pub const ra8_sci_xsr0_bit_pibdf: Ra8SciXsr0Bit = 13;
pub const ra8_sci_xsr0_bit_cof: Ra8SciXsr0Bit = 14;
pub const ra8_sci_xsr0_bit_aedf: Ra8SciXsr0Bit = 15;

pub const Ra8SciXsr1Field = u32;
pub const ra8_sci_xsr1_shift_tcnt: Ra8SciXsr1Field = 0;
pub const ra8_sci_xsr1_mask_tcnt: Ra8SciXsr1Field = 0xFFFF;

pub const Ra8SciXfclrBit = u8;
pub const ra8_sci_xfclr_bit_bfoc: Ra8SciXfclrBit = 8;
pub const ra8_sci_xfclr_bit_bcdc: Ra8SciXfclrBit = 9;
pub const ra8_sci_xfclr_bit_bfdc: Ra8SciXfclrBit = 10;
pub const ra8_sci_xfclr_bit_cf0mc: Ra8SciXfclrBit = 11;
pub const ra8_sci_xfclr_bit_cf1mc: Ra8SciXfclrBit = 12;
pub const ra8_sci_xfclr_bit_pibdc: Ra8SciXfclrBit = 13;
pub const ra8_sci_xfclr_bit_cofc: Ra8SciXfclrBit = 14;
pub const ra8_sci_xfclr_bit_aedc: Ra8SciXfclrBit = 15;

pub const Ra8SciXfclrDefault = u32;
pub const ra8_sci_xfclr_default: Ra8SciXfclrDefault = 0x0000FF00;

pub const Ra8SciCsrBit = u8;
pub const ra8_sci_csr_bit_ers: Ra8SciCsrBit = 4;
pub const ra8_sci_csr_bit_rxdmon: Ra8SciCsrBit = 15;
pub const ra8_sci_csr_bit_dcmf: Ra8SciCsrBit = 16;
pub const ra8_sci_csr_bit_dper: Ra8SciCsrBit = 17;
pub const ra8_sci_csr_bit_dfer: Ra8SciCsrBit = 18;
pub const ra8_sci_csr_bit_orer: Ra8SciCsrBit = 24;
pub const ra8_sci_csr_bit_mff: Ra8SciCsrBit = 26;
pub const ra8_sci_csr_bit_per: Ra8SciCsrBit = 27;
pub const ra8_sci_csr_bit_fer: Ra8SciCsrBit = 28;
pub const ra8_sci_csr_bit_tdre: Ra8SciCsrBit = 29;
pub const ra8_sci_csr_bit_tend: Ra8SciCsrBit = 30;
pub const ra8_sci_csr_bit_rdrf: Ra8SciCsrBit = 31;

pub const Ra8SciCfclrBit = u8;
pub const ra8_sci_cfclr_bit_ersc: Ra8SciCfclrBit = 4;
pub const ra8_sci_cfclr_bit_dcmfc: Ra8SciCfclrBit = 16;
pub const ra8_sci_cfclr_bit_dperc: Ra8SciCfclrBit = 17;
pub const ra8_sci_cfclr_bit_dferc: Ra8SciCfclrBit = 18;
pub const ra8_sci_cfclr_bit_orerc: Ra8SciCfclrBit = 24;
pub const ra8_sci_cfclr_bit_mffc: Ra8SciCfclrBit = 26;
pub const ra8_sci_cfclr_bit_perc: Ra8SciCfclrBit = 27;
pub const ra8_sci_cfclr_bit_ferc: Ra8SciCfclrBit = 28;
pub const ra8_sci_cfclr_bit_tdrec: Ra8SciCfclrBit = 29;
pub const ra8_sci_cfclr_bit_rdrfc: Ra8SciCfclrBit = 31;

pub const Ra8SciCfclrDefault = u32;
pub const ra8_sci_cfclr_default: Ra8SciCfclrDefault = 0x9D070010;

pub const Ra8SciFfclrBit = u8;
pub const ra8_sci_ffclr_bit_drc: Ra8SciFfclrBit = 0;

pub const Ra8SciFfclrDefault = u32;
pub const ra8_sci_ffclr_default: Ra8SciFfclrDefault = 0x00000001;

pub const Ra8SciDataMask = u32;
pub const ra8_sci_rdr_mask_data8: Ra8SciDataMask = 0xFF;
pub const ra8_sci_tdr_mask_data8: Ra8SciDataMask = 0xFF;

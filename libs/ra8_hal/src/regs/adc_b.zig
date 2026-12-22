//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `adc_b` peripheral register definitions and MMIO accessors.

pub const ra8_adc_b_addr_t = usize;
pub const k_ra8_adc_b_base_addr: ra8_adc_b_addr_t = 0x40338000;

pub const ra8_adc_b_limits_t = u8;
pub const k_ra8_adc_b_unit_count: ra8_adc_b_limits_t = 2;
pub const k_ra8_adc_b_max_channels: ra8_adc_b_limits_t = 24;
pub const k_ra8_adc_b_result_regs: ra8_adc_b_limits_t = 23;
pub const k_ra8_adc_b_scan_groups: ra8_adc_b_limits_t = 9;
pub const k_ra8_adc_b_cmp_tables: ra8_adc_b_limits_t = 8;
pub const k_ra8_adc_b_adchcr_stride: ra8_adc_b_limits_t = 0x10;
pub const k_ra8_adc_b_addr_stride: ra8_adc_b_limits_t = 0x4;
pub const k_ra8_adc_b_adstr_stride: ra8_adc_b_limits_t = 0x4;
pub const k_ra8_adc_b_cmptbr_stride: ra8_adc_b_limits_t = 0x4;
pub const k_ra8_adc_b_adsgdcr_stride: ra8_adc_b_limits_t = 0x4;
pub const k_ra8_adc_b_adexdr_stride: ra8_adc_b_limits_t = 0x4;
pub const k_ra8_adc_b_ext_data_regs: ra8_adc_b_limits_t = 23;

pub const ra8_adc_b_off_t = u16;
pub const k_ra8_adc_b_off_adclkenr: ra8_adc_b_off_t = 0x0000;
pub const k_ra8_adc_b_off_adclksr: ra8_adc_b_off_t = 0x0004;
pub const k_ra8_adc_b_off_adclkcr: ra8_adc_b_off_t = 0x0008;
pub const k_ra8_adc_b_off_adsycr: ra8_adc_b_off_t = 0x000C;
pub const k_ra8_adc_b_off_aderintcr: ra8_adc_b_off_t = 0x0020;
pub const k_ra8_adc_b_off_admdr: ra8_adc_b_off_t = 0x0040;
pub const k_ra8_adc_b_off_adsger: ra8_adc_b_off_t = 0x0048;
pub const k_ra8_adc_b_off_adsgcr0: ra8_adc_b_off_t = 0x004C;
pub const k_ra8_adc_b_off_adsgcr1: ra8_adc_b_off_t = 0x0050;
pub const k_ra8_adc_b_off_adsgcr2: ra8_adc_b_off_t = 0x0054;
pub const k_ra8_adc_b_off_adintcr: ra8_adc_b_off_t = 0x005C;
pub const k_ra8_adc_b_off_adsgdcr0: ra8_adc_b_off_t = 0x0200;
pub const k_ra8_adc_b_off_adsstr0: ra8_adc_b_off_t = 0x0240;
pub const k_ra8_adc_b_off_adcnvstr: ra8_adc_b_off_t = 0x0260;
pub const k_ra8_adc_b_off_adcalstcr: ra8_adc_b_off_t = 0x0264;
pub const k_ra8_adc_b_off_adrefcr: ra8_adc_b_off_t = 0x0320;
pub const k_ra8_adc_b_off_adcmpenr: ra8_adc_b_off_t = 0x0400;
pub const k_ra8_adc_b_off_adcmpintcr: ra8_adc_b_off_t = 0x0404;
pub const k_ra8_adc_b_off_adcmpmdr0: ra8_adc_b_off_t = 0x0448;
pub const k_ra8_adc_b_off_adcmpmdr1: ra8_adc_b_off_t = 0x044C;
pub const k_ra8_adc_b_off_adcmptbr0: ra8_adc_b_off_t = 0x0458;
pub const k_ra8_adc_b_off_adchcr0: ra8_adc_b_off_t = 0x0600;
pub const k_ra8_adc_b_off_addopcrb0: ra8_adc_b_off_t = 0x0608;
pub const k_ra8_adc_b_off_addopcrc0: ra8_adc_b_off_t = 0x060C;
pub const k_ra8_adc_b_off_adcalstr: ra8_adc_b_off_t = 0x0C00;
pub const k_ra8_adc_b_off_adtrgenr: ra8_adc_b_off_t = 0x0C08;
pub const k_ra8_adc_b_off_adsystr: ra8_adc_b_off_t = 0x0C10;
pub const k_ra8_adc_b_off_adstr0: ra8_adc_b_off_t = 0x0C20;
pub const k_ra8_adc_b_off_adstopr: ra8_adc_b_off_t = 0x0C60;
pub const k_ra8_adc_b_off_adsr: ra8_adc_b_off_t = 0x0C80;
pub const k_ra8_adc_b_off_aderscr: ra8_adc_b_off_t = 0x0C8C;
pub const k_ra8_adc_b_off_adcalendsr: ra8_adc_b_off_t = 0x0C98;
pub const k_ra8_adc_b_off_adcalendscr: ra8_adc_b_off_t = 0x0C9C;
pub const k_ra8_adc_b_off_adscanendsr: ra8_adc_b_off_t = 0x0D50;
pub const k_ra8_adc_b_off_adscanendscr: ra8_adc_b_off_t = 0x0D54;
pub const k_ra8_adc_b_off_addr0: ra8_adc_b_off_t = 0x2000;
pub const k_ra8_adc_b_off_adexdr0: ra8_adc_b_off_t = 0x2180;

pub const ra8_adclkenr_bit_t = u8;
pub const k_ra8_adclkenr_bit_clken: ra8_adclkenr_bit_t = 0;

pub const ra8_adclkenr_mask_t = u32;
pub const k_ra8_adclkenr_mask_clken: ra8_adclkenr_mask_t = 0x00000001;

pub const ra8_adclksr_mask_t = u32;
pub const k_ra8_adclksr_mask_clksr: ra8_adclksr_mask_t = 0x00000001;

pub const ra8_adclkcr_t = u32;
pub const k_ra8_adclkcr_clksel_adcclk: ra8_adclkcr_t = 0x00000000;
pub const k_ra8_adclkcr_clksel_gptclk: ra8_adclkcr_t = 0x00000001;
pub const k_ra8_adclkcr_clksel_pclka: ra8_adclkcr_t = 0x00000002;
pub const k_ra8_adclkcr_divr_div1: ra8_adclkcr_t = 0x00000000;
pub const k_ra8_adclkcr_divr_div2: ra8_adclkcr_t = 0x00010000;
pub const k_ra8_adclkcr_divr_div3: ra8_adclkcr_t = 0x00020000;
pub const k_ra8_adclkcr_pclka_div3: ra8_adclkcr_t = 0x00020002;

pub const ra8_admdr_bit_t = u8;
pub const k_ra8_admdr_bit_admd0: ra8_admdr_bit_t = 0;
pub const k_ra8_admdr_bit_admd1: ra8_admdr_bit_t = 8;

pub const ra8_admdr_mask_t = u32;
pub const k_ra8_admdr_mask_admd0: ra8_admdr_mask_t = 0x0000000F;
pub const k_ra8_admdr_mask_admd1: ra8_admdr_mask_t = 0x00000F00;

pub const ra8_admdr_mode_t = u8;
pub const k_ra8_admdr_mode_single_scan: ra8_admdr_mode_t = 0x0;
pub const k_ra8_admdr_mode_continuous: ra8_admdr_mode_t = 0x1;

pub const ra8_adchcr_bit_t = u8;
pub const k_ra8_adchcr_bit_sgsel: ra8_adchcr_bit_t = 0;
pub const k_ra8_adchcr_bit_cnvcs: ra8_adchcr_bit_t = 8;
pub const k_ra8_adchcr_bit_ainmd: ra8_adchcr_bit_t = 15;
pub const k_ra8_adchcr_bit_sstsel: ra8_adchcr_bit_t = 16;

pub const ra8_adchcr_sgsel_t = u8;
pub const k_ra8_adchcr_sgsel_none: ra8_adchcr_sgsel_t = 0;
pub const k_ra8_adchcr_sgsel_base: ra8_adchcr_sgsel_t = 1;

pub const ra8_adchcr_mask_t = u32;
pub const k_ra8_adchcr_mask_sgsel: ra8_adchcr_mask_t = 0x0000001F;
pub const k_ra8_adchcr_mask_cnvcs: ra8_adchcr_mask_t = 0x00007F00;
pub const k_ra8_adchcr_mask_ainmd: ra8_adchcr_mask_t = 0x00008000;
pub const k_ra8_adchcr_mask_sstsel: ra8_adchcr_mask_t = 0x000F0000;

pub const ra8_adchcr_ainmd_t = u8;
pub const k_ra8_adchcr_ainmd_single_ended: ra8_adchcr_ainmd_t = 0;
pub const k_ra8_adchcr_ainmd_differential: ra8_adchcr_ainmd_t = 1;

pub const ra8_adc_b_ext_chan_t = u8;
pub const k_ra8_adc_b_chan_selfdiag_adc0: ra8_adc_b_ext_chan_t = 0x60;
pub const k_ra8_adc_b_chan_selfdiag_adc1: ra8_adc_b_ext_chan_t = 0x61;
pub const k_ra8_adc_b_chan_temperature: ra8_adc_b_ext_chan_t = 0x64;
pub const k_ra8_adc_b_chan_int_ref_volt: ra8_adc_b_ext_chan_t = 0x65;
pub const k_ra8_adc_b_chan_vbatt_div6: ra8_adc_b_ext_chan_t = 0x66;
pub const k_ra8_adc_b_chan_dac0: ra8_adc_b_ext_chan_t = 0x68;
pub const k_ra8_adc_b_chan_dac1: ra8_adc_b_ext_chan_t = 0x69;

pub const ra8_adc_b_ext_chan_base_t = u8;
pub const k_ra8_adc_b_ext_chan_base: ra8_adc_b_ext_chan_base_t = 0x60;

pub const ra8_adsgdcr_bit_t = u8;
pub const k_ra8_adsgdcr_bit_diagval: ra8_adsgdcr_bit_t = 0;

pub const ra8_adsgdcr_mask_t = u32;
pub const k_ra8_adsgdcr_mask_diagval: ra8_adsgdcr_mask_t = 0x00000007;

pub const ra8_adsgdcr_diag_t = u8;
pub const k_ra8_adsgdcr_diag_off: ra8_adsgdcr_diag_t = 0x0;
pub const k_ra8_adsgdcr_diag_mode1: ra8_adsgdcr_diag_t = 0x4;
pub const k_ra8_adsgdcr_diag_mode2: ra8_adsgdcr_diag_t = 0x5;
pub const k_ra8_adsgdcr_diag_mode3: ra8_adsgdcr_diag_t = 0x6;

pub const ra8_addopcrc_bit_t = u8;
pub const k_ra8_addopcrc_bit_adprc: ra8_addopcrc_bit_t = 16;
pub const k_ra8_addopcrc_bit_signsel: ra8_addopcrc_bit_t = 20;

pub const ra8_addopcrc_mask_t = u32;
pub const k_ra8_addopcrc_mask_adprc: ra8_addopcrc_mask_t = 0x00030000;
pub const k_ra8_addopcrc_mask_signsel: ra8_addopcrc_mask_t = 0x00100000;

pub const ra8_addopcrc_adprc_t = u8;
pub const k_ra8_addopcrc_adprc_16bit: ra8_addopcrc_adprc_t = 0x0;
pub const k_ra8_addopcrc_adprc_14bit: ra8_addopcrc_adprc_t = 0x1;
pub const k_ra8_addopcrc_adprc_12bit: ra8_addopcrc_adprc_t = 0x2;
pub const k_ra8_addopcrc_adprc_10bit: ra8_addopcrc_adprc_t = 0x3;

pub const ra8_addopcrc_signsel_t = u8;
pub const k_ra8_addopcrc_signsel_signed: ra8_addopcrc_signsel_t = 0;
pub const k_ra8_addopcrc_signsel_unsigned: ra8_addopcrc_signsel_t = 1;

pub const ra8_adexdr_bit_t = u8;
pub const k_ra8_adexdr_bit_diagsr: ra8_adexdr_bit_t = 24;
pub const k_ra8_adexdr_bit_err: ra8_adexdr_bit_t = 31;

pub const ra8_adexdr_mask_t = u32;
pub const k_ra8_adexdr_mask_data: ra8_adexdr_mask_t = 0x0000FFFF;
pub const k_ra8_adexdr_mask_diagsr: ra8_adexdr_mask_t = 0x07000000;
pub const k_ra8_adexdr_mask_err: ra8_adexdr_mask_t = 0x80000000;

pub const ra8_adsger_mask_t = u32;
pub const k_ra8_adsger_mask_sgren: ra8_adsger_mask_t = 0x000001FF;

pub const ra8_adsystr_mask_t = u32;
pub const k_ra8_adsystr_mask_adsystn: ra8_adsystr_mask_t = 0x000001FF;

pub const ra8_adstr_mask_t = u32;
pub const k_ra8_adstr_mask_adst: ra8_adstr_mask_t = 0x00000001;

pub const ra8_adsr_bit_t = u8;
pub const k_ra8_adsr_bit_adact0: ra8_adsr_bit_t = 0;
pub const k_ra8_adsr_bit_adact1: ra8_adsr_bit_t = 1;
pub const k_ra8_adsr_bit_calact0: ra8_adsr_bit_t = 16;
pub const k_ra8_adsr_bit_calact1: ra8_adsr_bit_t = 17;

pub const ra8_adsr_mask_t = u32;
pub const k_ra8_adsr_mask_adact0: ra8_adsr_mask_t = 0x00000001;
pub const k_ra8_adsr_mask_adact1: ra8_adsr_mask_t = 0x00000002;
pub const k_ra8_adsr_mask_adact: ra8_adsr_mask_t = 0x00000003;
pub const k_ra8_adsr_mask_calact0: ra8_adsr_mask_t = 0x00010000;
pub const k_ra8_adsr_mask_calact1: ra8_adsr_mask_t = 0x00020000;

pub const ra8_adstopr_mask_t = u32;
pub const k_ra8_adstopr_mask_adstop0: ra8_adstopr_mask_t = 0x00000001;
pub const k_ra8_adstopr_mask_adstop1: ra8_adstopr_mask_t = 0x00000100;

pub const ra8_addr_mask_t = u32;
pub const k_ra8_addr_mask_data: ra8_addr_mask_t = 0x0000FFFF;
pub const k_ra8_addr_mask_err: ra8_addr_mask_t = 0x80000000;

pub const ra8_adtrgenr_mask_t = u32;
pub const k_ra8_adtrgenr_mask_sttrgen: ra8_adtrgenr_mask_t = 0x000001FF;

pub const ra8_adcmpenr_mask_t = u32;
pub const k_ra8_adcmpenr_mask_cmpen: ra8_adcmpenr_mask_t = 0x000000FF;

pub const ra8_adcmptbr_bit_t = u8;
pub const k_ra8_adcmptbr_bit_low: ra8_adcmptbr_bit_t = 0;
pub const k_ra8_adcmptbr_bit_high: ra8_adcmptbr_bit_t = 16;

pub const ra8_adcmptbr_mask_t = u32;
pub const k_ra8_adcmptbr_mask_low: ra8_adcmptbr_mask_t = 0x0000FFFF;
pub const k_ra8_adcmptbr_mask_high: ra8_adcmptbr_mask_t = 0xFFFF0000;

pub const ra8_adcmpmd_t = u8;
pub const k_ra8_adcmpmd_disabled: ra8_adcmpmd_t = 0x0;
pub const k_ra8_adcmpmd_inside: ra8_adcmpmd_t = 0x1;
pub const k_ra8_adcmpmd_outside: ra8_adcmpmd_t = 0x2;
pub const k_ra8_adcmpmd_greater_eq: ra8_adcmpmd_t = 0x3;

pub const ra8_adcmpmd_layout_t = u8;
pub const k_ra8_adcmpmd_field_width: ra8_adcmpmd_layout_t = 2;
pub const k_ra8_adcmpmd_field_step: ra8_adcmpmd_layout_t = 8;
pub const k_ra8_adcmpmd_per_reg: ra8_adcmpmd_layout_t = 4;

pub const ra8_addopcrb_bit_t = u8;
pub const k_ra8_addopcrb_bit_avemd: ra8_addopcrb_bit_t = 0;
pub const k_ra8_addopcrb_bit_adc: ra8_addopcrb_bit_t = 8;
pub const k_ra8_addopcrb_bit_cmptblem: ra8_addopcrb_bit_t = 16;

pub const ra8_addopcrb_mask_t = u32;
pub const k_ra8_addopcrb_mask_avemd: ra8_addopcrb_mask_t = 0x00000003;
pub const k_ra8_addopcrb_mask_adc: ra8_addopcrb_mask_t = 0x00000F00;
pub const k_ra8_addopcrb_mask_cmptblem: ra8_addopcrb_mask_t = 0x00FF0000;

pub const ra8_addopcrb_avemd_t = u8;
pub const k_ra8_avemd_off: ra8_addopcrb_avemd_t = 0x0;
pub const k_ra8_avemd_add: ra8_addopcrb_avemd_t = 0x1;
pub const k_ra8_avemd_average: ra8_addopcrb_avemd_t = 0x2;

pub const ra8_addopcrb_adc_t = u8;
pub const k_ra8_adc_avg_1x: ra8_addopcrb_adc_t = 0x0;
pub const k_ra8_adc_avg_2x: ra8_addopcrb_adc_t = 0x1;
pub const k_ra8_adc_avg_4x: ra8_addopcrb_adc_t = 0x2;
pub const k_ra8_adc_avg_8x: ra8_addopcrb_adc_t = 0x3;
pub const k_ra8_adc_avg_16x: ra8_addopcrb_adc_t = 0x4;
pub const k_ra8_adc_avg_64x: ra8_addopcrb_adc_t = 0x6;

pub const ra8_adc_timing_cfg_t = u32;
pub const k_ra8_adsstr0_default: ra8_adc_timing_cfg_t = ((@as(u32, 250) << 16) | 32);
pub const k_ra8_adcnvstr_default: ra8_adc_timing_cfg_t = ((@as(u32, 5) << 8) | 5);
pub const k_ra8_adcalstcr_default: ra8_adc_timing_cfg_t = ((@as(u32, 5) << 16) | 16);
pub const k_ra8_adrefcr_mask_vde: ra8_adc_timing_cfg_t = 0x00000001;
pub const k_ra8_adcalstr_adc0_cal: ra8_adc_timing_cfg_t = 0x00000003;
pub const k_ra8_aderscr_mask_all: ra8_adc_timing_cfg_t = 0x00000003;
pub const k_ra8_adcalendsr_adc0: ra8_adc_timing_cfg_t = 0x00000001;
pub const k_ra8_adscanendsr_all: ra8_adc_timing_cfg_t = 0x000001FF;

pub inline fn ra8_adc_b_reg32(off: ra8_adc_b_off_t) *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_adc_b_base_addr + off)));
}

pub inline fn ra8_adc_b_adsstr0() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adsstr0);
}

pub inline fn ra8_adc_b_adcnvstr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adcnvstr);
}

pub inline fn ra8_adc_b_adcalstcr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adcalstcr);
}

pub inline fn ra8_adc_b_adrefcr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adrefcr);
}

pub inline fn ra8_adc_b_adcalstr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adcalstr);
}

pub inline fn ra8_adc_b_aderscr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_aderscr);
}

pub inline fn ra8_adc_b_adcalendsr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adcalendsr);
}

pub inline fn ra8_adc_b_adcalendscr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adcalendscr);
}

pub inline fn ra8_adc_b_adscanendsr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adscanendsr);
}

pub inline fn ra8_adc_b_adscanendscr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adscanendscr);
}

pub inline fn ra8_adc_b_adclkenr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adclkenr);
}

pub inline fn ra8_adc_b_adclksr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adclksr);
}

pub inline fn ra8_adc_b_adclkcr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adclkcr);
}

pub inline fn ra8_adc_b_admdr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_admdr);
}

pub inline fn ra8_adc_b_adsger() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adsger);
}

pub inline fn ra8_adc_b_adintcr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adintcr);
}

pub inline fn ra8_adc_b_adsystr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adsystr);
}

pub inline fn ra8_adc_b_adstopr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adstopr);
}

pub inline fn ra8_adc_b_adsr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adsr);
}

pub inline fn ra8_adc_b_adchcr(ch: u8) ?*volatile u32 {
    if (@as(u32, @intCast(ch)) >= @as(u32, @intCast(k_ra8_adc_b_max_channels))) return null;
    return @ptrFromInt((@as(usize, k_ra8_adc_b_base_addr + k_ra8_adc_b_off_adchcr0 + (ch) * @as(usize, @intCast(k_ra8_adc_b_adchcr_stride)))));
}

pub inline fn ra8_adc_b_adstr(group: u8) ?*volatile u32 {
    if (@as(u32, @intCast(group)) >= @as(u32, @intCast(k_ra8_adc_b_scan_groups))) return null;
    return @ptrFromInt((@as(usize, k_ra8_adc_b_base_addr + k_ra8_adc_b_off_adstr0 + (group) * @as(usize, @intCast(k_ra8_adc_b_adstr_stride)))));
}

pub inline fn ra8_adc_b_adtrgenr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adtrgenr);
}

pub inline fn ra8_adc_b_adcmpenr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adcmpenr);
}

pub inline fn ra8_adc_b_adcmpintcr() *volatile u32 {
    return ra8_adc_b_reg32(k_ra8_adc_b_off_adcmpintcr);
}

pub inline fn ra8_adc_b_adcmpmdr(which: u8) ?*volatile u32 {
    if (which == 0) return @ptrFromInt(k_ra8_adc_b_base_addr + @as(usize, k_ra8_adc_b_off_adcmpmdr0));
    if (which == 1) return @ptrFromInt(k_ra8_adc_b_base_addr + @as(usize, k_ra8_adc_b_off_adcmpmdr1));
    return null;
}

pub inline fn ra8_adc_b_adcmptbr(table: u8) ?*volatile u32 {
    if (@as(u32, @intCast(table)) >= @as(u32, @intCast(k_ra8_adc_b_cmp_tables))) return null;
    return @ptrFromInt((@as(usize, k_ra8_adc_b_base_addr + k_ra8_adc_b_off_adcmptbr0 + (table) * @as(usize, @intCast(k_ra8_adc_b_cmptbr_stride)))));
}

pub inline fn ra8_adc_b_addopcrb(ch: u8) ?*volatile u32 {
    if (@as(u32, @intCast(ch)) >= @as(u32, @intCast(k_ra8_adc_b_max_channels))) return null;
    return @ptrFromInt((@as(usize, k_ra8_adc_b_base_addr + k_ra8_adc_b_off_addopcrb0 + (ch) * @as(usize, @intCast(k_ra8_adc_b_adchcr_stride)))));
}

pub inline fn ra8_adc_b_addr(ch: u8) ?*volatile u32 {
    if (@as(u32, @intCast(ch)) >= @as(u32, @intCast(k_ra8_adc_b_result_regs))) return null;
    return @ptrFromInt((@as(usize, k_ra8_adc_b_base_addr + k_ra8_adc_b_off_addr0 + (ch) * @as(usize, @intCast(k_ra8_adc_b_addr_stride)))));
}

pub inline fn ra8_adc_b_adsgdcr(group: u8) ?*volatile u32 {
    if (@as(u32, @intCast(group)) >= @as(u32, @intCast(k_ra8_adc_b_scan_groups))) return null;
    return @ptrFromInt((@as(usize, k_ra8_adc_b_base_addr + k_ra8_adc_b_off_adsgdcr0 + (group) * @as(usize, @intCast(k_ra8_adc_b_adsgdcr_stride)))));
}

pub inline fn ra8_adc_b_addopcrc(ch: u8) ?*volatile u32 {
    if (@as(u32, @intCast(ch)) >= @as(u32, @intCast(k_ra8_adc_b_max_channels))) return null;
    return @ptrFromInt((@as(usize, k_ra8_adc_b_base_addr + k_ra8_adc_b_off_addopcrc0 + (ch) * @as(usize, @intCast(k_ra8_adc_b_adchcr_stride)))));
}

pub inline fn ra8_adc_b_adexdr(n: u8) ?*volatile u32 {
    if (@as(u32, @intCast(n)) >= @as(u32, @intCast(k_ra8_adc_b_ext_data_regs))) return null;
    return @ptrFromInt((@as(usize, k_ra8_adc_b_base_addr + k_ra8_adc_b_off_adexdr0 + (n) * @as(usize, @intCast(k_ra8_adc_b_adexdr_stride)))));
}

pub const ra8_adc_b_adexdr_sentinel_t = u8;
pub const k_ra8_adc_b_adexdr_no_index: ra8_adc_b_adexdr_sentinel_t = 0xFF;

pub inline fn ra8_adc_b_adexdr_index_for_chan(cnvcs: u8) u8 {
    if (cnvcs < @as(u8, @intCast(k_ra8_adc_b_ext_chan_base))) return @intCast(k_ra8_adc_b_adexdr_no_index);
    return cnvcs - @as(u8, @intCast(k_ra8_adc_b_ext_chan_base));
}

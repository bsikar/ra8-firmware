//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `adc_b` peripheral register definitions and MMIO accessors.

pub const Ra8AdcBAddr = usize;
pub const k_ra8_adc_b_base_addr: Ra8AdcBAddr = 0x40338000;

pub const Ra8AdcBLimits = u8;
pub const k_ra8_adc_b_unit_count: Ra8AdcBLimits = 2;
pub const k_ra8_adc_b_max_channels: Ra8AdcBLimits = 24;
pub const k_ra8_adc_b_result_regs: Ra8AdcBLimits = 23;
pub const k_ra8_adc_b_scan_groups: Ra8AdcBLimits = 9;
pub const k_ra8_adc_b_cmp_tables: Ra8AdcBLimits = 8;
pub const k_ra8_adc_b_adchcr_stride: Ra8AdcBLimits = 0x10;
pub const k_ra8_adc_b_addr_stride: Ra8AdcBLimits = 0x4;
pub const k_ra8_adc_b_adstr_stride: Ra8AdcBLimits = 0x4;
pub const k_ra8_adc_b_cmptbr_stride: Ra8AdcBLimits = 0x4;
pub const k_ra8_adc_b_adsgdcr_stride: Ra8AdcBLimits = 0x4;
pub const k_ra8_adc_b_adexdr_stride: Ra8AdcBLimits = 0x4;
pub const k_ra8_adc_b_ext_data_regs: Ra8AdcBLimits = 23;

pub const Ra8AdcBOff = u16;
pub const k_ra8_adc_b_off_adclkenr: Ra8AdcBOff = 0x0000;
pub const k_ra8_adc_b_off_adclksr: Ra8AdcBOff = 0x0004;
pub const k_ra8_adc_b_off_adclkcr: Ra8AdcBOff = 0x0008;
pub const k_ra8_adc_b_off_adsycr: Ra8AdcBOff = 0x000C;
pub const k_ra8_adc_b_off_aderintcr: Ra8AdcBOff = 0x0020;
pub const k_ra8_adc_b_off_admdr: Ra8AdcBOff = 0x0040;
pub const k_ra8_adc_b_off_adsger: Ra8AdcBOff = 0x0048;
pub const k_ra8_adc_b_off_adsgcr0: Ra8AdcBOff = 0x004C;
pub const k_ra8_adc_b_off_adsgcr1: Ra8AdcBOff = 0x0050;
pub const k_ra8_adc_b_off_adsgcr2: Ra8AdcBOff = 0x0054;
pub const k_ra8_adc_b_off_adintcr: Ra8AdcBOff = 0x005C;
pub const k_ra8_adc_b_off_adsgdcr0: Ra8AdcBOff = 0x0200;
pub const k_ra8_adc_b_off_adsstr0: Ra8AdcBOff = 0x0240;
pub const k_ra8_adc_b_off_adcnvstr: Ra8AdcBOff = 0x0260;
pub const k_ra8_adc_b_off_adcalstcr: Ra8AdcBOff = 0x0264;
pub const k_ra8_adc_b_off_adrefcr: Ra8AdcBOff = 0x0320;
pub const k_ra8_adc_b_off_adcmpenr: Ra8AdcBOff = 0x0400;
pub const k_ra8_adc_b_off_adcmpintcr: Ra8AdcBOff = 0x0404;
pub const k_ra8_adc_b_off_adcmpmdr0: Ra8AdcBOff = 0x0448;
pub const k_ra8_adc_b_off_adcmpmdr1: Ra8AdcBOff = 0x044C;
pub const k_ra8_adc_b_off_adcmptbr0: Ra8AdcBOff = 0x0458;
pub const k_ra8_adc_b_off_adchcr0: Ra8AdcBOff = 0x0600;
pub const k_ra8_adc_b_off_addopcrb0: Ra8AdcBOff = 0x0608;
pub const k_ra8_adc_b_off_addopcrc0: Ra8AdcBOff = 0x060C;
pub const k_ra8_adc_b_off_adcalstr: Ra8AdcBOff = 0x0C00;
pub const k_ra8_adc_b_off_adtrgenr: Ra8AdcBOff = 0x0C08;
pub const k_ra8_adc_b_off_adsystr: Ra8AdcBOff = 0x0C10;
pub const k_ra8_adc_b_off_adstr0: Ra8AdcBOff = 0x0C20;
pub const k_ra8_adc_b_off_adstopr: Ra8AdcBOff = 0x0C60;
pub const k_ra8_adc_b_off_adsr: Ra8AdcBOff = 0x0C80;
pub const k_ra8_adc_b_off_aderscr: Ra8AdcBOff = 0x0C8C;
pub const k_ra8_adc_b_off_adcalendsr: Ra8AdcBOff = 0x0C98;
pub const k_ra8_adc_b_off_adcalendscr: Ra8AdcBOff = 0x0C9C;
pub const k_ra8_adc_b_off_adscanendsr: Ra8AdcBOff = 0x0D50;
pub const k_ra8_adc_b_off_adscanendscr: Ra8AdcBOff = 0x0D54;
pub const k_ra8_adc_b_off_addr0: Ra8AdcBOff = 0x2000;
pub const k_ra8_adc_b_off_adexdr0: Ra8AdcBOff = 0x2180;

pub const Ra8AdclkenrBit = u8;
pub const k_ra8_adclkenr_bit_clken: Ra8AdclkenrBit = 0;

pub const Ra8AdclkenrMask = u32;
pub const k_ra8_adclkenr_mask_clken: Ra8AdclkenrMask = 0x00000001;

pub const Ra8AdclksrMask = u32;
pub const k_ra8_adclksr_mask_clksr: Ra8AdclksrMask = 0x00000001;

pub const Ra8Adclkcr = u32;
pub const k_ra8_adclkcr_clksel_adcclk: Ra8Adclkcr = 0x00000000;
pub const k_ra8_adclkcr_clksel_gptclk: Ra8Adclkcr = 0x00000001;
pub const k_ra8_adclkcr_clksel_pclka: Ra8Adclkcr = 0x00000002;
pub const k_ra8_adclkcr_divr_div1: Ra8Adclkcr = 0x00000000;
pub const k_ra8_adclkcr_divr_div2: Ra8Adclkcr = 0x00010000;
pub const k_ra8_adclkcr_divr_div3: Ra8Adclkcr = 0x00020000;
pub const k_ra8_adclkcr_pclka_div3: Ra8Adclkcr = 0x00020002;

pub const Ra8AdmdrBit = u8;
pub const k_ra8_admdr_bit_admd0: Ra8AdmdrBit = 0;
pub const k_ra8_admdr_bit_admd1: Ra8AdmdrBit = 8;

pub const Ra8AdmdrMask = u32;
pub const k_ra8_admdr_mask_admd0: Ra8AdmdrMask = 0x0000000F;
pub const k_ra8_admdr_mask_admd1: Ra8AdmdrMask = 0x00000F00;

pub const Ra8AdmdrMode = u8;
pub const k_ra8_admdr_mode_single_scan: Ra8AdmdrMode = 0x0;
pub const k_ra8_admdr_mode_continuous: Ra8AdmdrMode = 0x1;

pub const Ra8AdchcrBit = u8;
pub const k_ra8_adchcr_bit_sgsel: Ra8AdchcrBit = 0;
pub const k_ra8_adchcr_bit_cnvcs: Ra8AdchcrBit = 8;
pub const k_ra8_adchcr_bit_ainmd: Ra8AdchcrBit = 15;
pub const k_ra8_adchcr_bit_sstsel: Ra8AdchcrBit = 16;

pub const Ra8AdchcrSgsel = u8;
pub const k_ra8_adchcr_sgsel_none: Ra8AdchcrSgsel = 0;
pub const k_ra8_adchcr_sgsel_base: Ra8AdchcrSgsel = 1;

pub const Ra8AdchcrMask = u32;
pub const k_ra8_adchcr_mask_sgsel: Ra8AdchcrMask = 0x0000001F;
pub const k_ra8_adchcr_mask_cnvcs: Ra8AdchcrMask = 0x00007F00;
pub const k_ra8_adchcr_mask_ainmd: Ra8AdchcrMask = 0x00008000;
pub const k_ra8_adchcr_mask_sstsel: Ra8AdchcrMask = 0x000F0000;

pub const Ra8AdchcrAinmd = u8;
pub const k_ra8_adchcr_ainmd_single_ended: Ra8AdchcrAinmd = 0;
pub const k_ra8_adchcr_ainmd_differential: Ra8AdchcrAinmd = 1;

pub const Ra8AdcBExtChan = u8;
pub const k_ra8_adc_b_chan_selfdiag_adc0: Ra8AdcBExtChan = 0x60;
pub const k_ra8_adc_b_chan_selfdiag_adc1: Ra8AdcBExtChan = 0x61;
pub const k_ra8_adc_b_chan_temperature: Ra8AdcBExtChan = 0x64;
pub const k_ra8_adc_b_chan_int_ref_volt: Ra8AdcBExtChan = 0x65;
pub const k_ra8_adc_b_chan_vbatt_div6: Ra8AdcBExtChan = 0x66;
pub const k_ra8_adc_b_chan_dac0: Ra8AdcBExtChan = 0x68;
pub const k_ra8_adc_b_chan_dac1: Ra8AdcBExtChan = 0x69;

pub const Ra8AdcBExtChanBase = u8;
pub const k_ra8_adc_b_ext_chan_base: Ra8AdcBExtChanBase = 0x60;

pub const Ra8AdsgdcrBit = u8;
pub const k_ra8_adsgdcr_bit_diagval: Ra8AdsgdcrBit = 0;

pub const Ra8AdsgdcrMask = u32;
pub const k_ra8_adsgdcr_mask_diagval: Ra8AdsgdcrMask = 0x00000007;

pub const Ra8AdsgdcrDiag = u8;
pub const k_ra8_adsgdcr_diag_off: Ra8AdsgdcrDiag = 0x0;
pub const k_ra8_adsgdcr_diag_mode1: Ra8AdsgdcrDiag = 0x4;
pub const k_ra8_adsgdcr_diag_mode2: Ra8AdsgdcrDiag = 0x5;
pub const k_ra8_adsgdcr_diag_mode3: Ra8AdsgdcrDiag = 0x6;

pub const Ra8AddopcrcBit = u8;
pub const k_ra8_addopcrc_bit_adprc: Ra8AddopcrcBit = 16;
pub const k_ra8_addopcrc_bit_signsel: Ra8AddopcrcBit = 20;

pub const Ra8AddopcrcMask = u32;
pub const k_ra8_addopcrc_mask_adprc: Ra8AddopcrcMask = 0x00030000;
pub const k_ra8_addopcrc_mask_signsel: Ra8AddopcrcMask = 0x00100000;

pub const Ra8AddopcrcAdprc = u8;
pub const k_ra8_addopcrc_adprc_16bit: Ra8AddopcrcAdprc = 0x0;
pub const k_ra8_addopcrc_adprc_14bit: Ra8AddopcrcAdprc = 0x1;
pub const k_ra8_addopcrc_adprc_12bit: Ra8AddopcrcAdprc = 0x2;
pub const k_ra8_addopcrc_adprc_10bit: Ra8AddopcrcAdprc = 0x3;

pub const Ra8AddopcrcSignsel = u8;
pub const k_ra8_addopcrc_signsel_signed: Ra8AddopcrcSignsel = 0;
pub const k_ra8_addopcrc_signsel_unsigned: Ra8AddopcrcSignsel = 1;

pub const Ra8AdexdrBit = u8;
pub const k_ra8_adexdr_bit_diagsr: Ra8AdexdrBit = 24;
pub const k_ra8_adexdr_bit_err: Ra8AdexdrBit = 31;

pub const Ra8AdexdrMask = u32;
pub const k_ra8_adexdr_mask_data: Ra8AdexdrMask = 0x0000FFFF;
pub const k_ra8_adexdr_mask_diagsr: Ra8AdexdrMask = 0x07000000;
pub const k_ra8_adexdr_mask_err: Ra8AdexdrMask = 0x80000000;

pub const Ra8AdsgerMask = u32;
pub const k_ra8_adsger_mask_sgren: Ra8AdsgerMask = 0x000001FF;

pub const Ra8AdsystrMask = u32;
pub const k_ra8_adsystr_mask_adsystn: Ra8AdsystrMask = 0x000001FF;

pub const Ra8AdstrMask = u32;
pub const k_ra8_adstr_mask_adst: Ra8AdstrMask = 0x00000001;

pub const Ra8AdsrBit = u8;
pub const k_ra8_adsr_bit_adact0: Ra8AdsrBit = 0;
pub const k_ra8_adsr_bit_adact1: Ra8AdsrBit = 1;
pub const k_ra8_adsr_bit_calact0: Ra8AdsrBit = 16;
pub const k_ra8_adsr_bit_calact1: Ra8AdsrBit = 17;

pub const Ra8AdsrMask = u32;
pub const k_ra8_adsr_mask_adact0: Ra8AdsrMask = 0x00000001;
pub const k_ra8_adsr_mask_adact1: Ra8AdsrMask = 0x00000002;
pub const k_ra8_adsr_mask_adact: Ra8AdsrMask = 0x00000003;
pub const k_ra8_adsr_mask_calact0: Ra8AdsrMask = 0x00010000;
pub const k_ra8_adsr_mask_calact1: Ra8AdsrMask = 0x00020000;

pub const Ra8AdstoprMask = u32;
pub const k_ra8_adstopr_mask_adstop0: Ra8AdstoprMask = 0x00000001;
pub const k_ra8_adstopr_mask_adstop1: Ra8AdstoprMask = 0x00000100;

pub const Ra8AddrMask = u32;
pub const k_ra8_addr_mask_data: Ra8AddrMask = 0x0000FFFF;
pub const k_ra8_addr_mask_err: Ra8AddrMask = 0x80000000;

pub const Ra8AdtrgenrMask = u32;
pub const k_ra8_adtrgenr_mask_sttrgen: Ra8AdtrgenrMask = 0x000001FF;

pub const Ra8AdcmpenrMask = u32;
pub const k_ra8_adcmpenr_mask_cmpen: Ra8AdcmpenrMask = 0x000000FF;

pub const Ra8AdcmptbrBit = u8;
pub const k_ra8_adcmptbr_bit_low: Ra8AdcmptbrBit = 0;
pub const k_ra8_adcmptbr_bit_high: Ra8AdcmptbrBit = 16;

pub const Ra8AdcmptbrMask = u32;
pub const k_ra8_adcmptbr_mask_low: Ra8AdcmptbrMask = 0x0000FFFF;
pub const k_ra8_adcmptbr_mask_high: Ra8AdcmptbrMask = 0xFFFF0000;

pub const Ra8Adcmpmd = u8;
pub const k_ra8_adcmpmd_disabled: Ra8Adcmpmd = 0x0;
pub const k_ra8_adcmpmd_inside: Ra8Adcmpmd = 0x1;
pub const k_ra8_adcmpmd_outside: Ra8Adcmpmd = 0x2;
pub const k_ra8_adcmpmd_greater_eq: Ra8Adcmpmd = 0x3;

pub const Ra8AdcmpmdLayout = u8;
pub const k_ra8_adcmpmd_field_width: Ra8AdcmpmdLayout = 2;
pub const k_ra8_adcmpmd_field_step: Ra8AdcmpmdLayout = 8;
pub const k_ra8_adcmpmd_per_reg: Ra8AdcmpmdLayout = 4;

pub const Ra8AddopcrbBit = u8;
pub const k_ra8_addopcrb_bit_avemd: Ra8AddopcrbBit = 0;
pub const k_ra8_addopcrb_bit_adc: Ra8AddopcrbBit = 8;
pub const k_ra8_addopcrb_bit_cmptblem: Ra8AddopcrbBit = 16;

pub const Ra8AddopcrbMask = u32;
pub const k_ra8_addopcrb_mask_avemd: Ra8AddopcrbMask = 0x00000003;
pub const k_ra8_addopcrb_mask_adc: Ra8AddopcrbMask = 0x00000F00;
pub const k_ra8_addopcrb_mask_cmptblem: Ra8AddopcrbMask = 0x00FF0000;

pub const Ra8AddopcrbAvemd = u8;
pub const k_ra8_avemd_off: Ra8AddopcrbAvemd = 0x0;
pub const k_ra8_avemd_add: Ra8AddopcrbAvemd = 0x1;
pub const k_ra8_avemd_average: Ra8AddopcrbAvemd = 0x2;

pub const Ra8AddopcrbAdc = u8;
pub const k_ra8_adc_avg_1x: Ra8AddopcrbAdc = 0x0;
pub const k_ra8_adc_avg_2x: Ra8AddopcrbAdc = 0x1;
pub const k_ra8_adc_avg_4x: Ra8AddopcrbAdc = 0x2;
pub const k_ra8_adc_avg_8x: Ra8AddopcrbAdc = 0x3;
pub const k_ra8_adc_avg_16x: Ra8AddopcrbAdc = 0x4;
pub const k_ra8_adc_avg_64x: Ra8AddopcrbAdc = 0x6;

pub const Ra8AdcTimingCfg = u32;
pub const k_ra8_adsstr0_default: Ra8AdcTimingCfg = ((@as(u32, 250) << 16) | 32);
pub const k_ra8_adcnvstr_default: Ra8AdcTimingCfg = ((@as(u32, 5) << 8) | 5);
pub const k_ra8_adcalstcr_default: Ra8AdcTimingCfg = ((@as(u32, 5) << 16) | 16);
pub const k_ra8_adrefcr_mask_vde: Ra8AdcTimingCfg = 0x00000001;
pub const k_ra8_adcalstr_adc0_cal: Ra8AdcTimingCfg = 0x00000003;
pub const k_ra8_aderscr_mask_all: Ra8AdcTimingCfg = 0x00000003;
pub const k_ra8_adcalendsr_adc0: Ra8AdcTimingCfg = 0x00000001;
pub const k_ra8_adscanendsr_all: Ra8AdcTimingCfg = 0x000001FF;

pub inline fn ra8_adc_b_reg32(off: Ra8AdcBOff) *volatile u32 {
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

pub const Ra8AdcBAdexdrSentinel = u8;
pub const k_ra8_adc_b_adexdr_no_index: Ra8AdcBAdexdrSentinel = 0xFF;

pub inline fn ra8_adc_b_adexdr_index_for_chan(cnvcs: u8) u8 {
    if (cnvcs < @as(u8, @intCast(k_ra8_adc_b_ext_chan_base))) return @intCast(k_ra8_adc_b_adexdr_no_index);
    return cnvcs - @as(u8, @intCast(k_ra8_adc_b_ext_chan_base));
}

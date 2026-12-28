//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `ceu` peripheral register definitions and MMIO accessors.

pub const glcdc = @import("glcdc.zig");

pub const Ra8CeuPlaneOff = u16;
pub const k_ra8_ceu_plane_a_off: Ra8CeuPlaneOff = 0x0000;
pub const k_ra8_ceu_plane_b_off: Ra8CeuPlaneOff = 0x1000;
pub const k_ra8_ceu_plane_mirror_off: Ra8CeuPlaneOff = 0x2000;

pub const Ra8CeuOff = u16;
pub const k_ra8_ceu_off_capsr: Ra8CeuOff = 0x0000;
pub const k_ra8_ceu_off_capcr: Ra8CeuOff = 0x0004;
pub const k_ra8_ceu_off_camcr: Ra8CeuOff = 0x0008;
pub const k_ra8_ceu_off_cmcyr: Ra8CeuOff = 0x000C;
pub const k_ra8_ceu_off_camor: Ra8CeuOff = 0x0010;
pub const k_ra8_ceu_off_capwr: Ra8CeuOff = 0x0014;
pub const k_ra8_ceu_off_caifr: Ra8CeuOff = 0x0018;
pub const k_ra8_ceu_off_crcntr: Ra8CeuOff = 0x0028;
pub const k_ra8_ceu_off_crcmpr: Ra8CeuOff = 0x002C;
pub const k_ra8_ceu_off_cflcr: Ra8CeuOff = 0x0030;
pub const k_ra8_ceu_off_cfszr: Ra8CeuOff = 0x0034;
pub const k_ra8_ceu_off_cdwdr: Ra8CeuOff = 0x0038;
pub const k_ra8_ceu_off_cdayr: Ra8CeuOff = 0x003C;
pub const k_ra8_ceu_off_cdacr: Ra8CeuOff = 0x0040;
pub const k_ra8_ceu_off_cdbyr: Ra8CeuOff = 0x0044;
pub const k_ra8_ceu_off_cdbcr: Ra8CeuOff = 0x0048;
pub const k_ra8_ceu_off_cbdsr: Ra8CeuOff = 0x004C;
pub const k_ra8_ceu_off_cfwcr: Ra8CeuOff = 0x005C;
pub const k_ra8_ceu_off_clfcr: Ra8CeuOff = 0x0060;
pub const k_ra8_ceu_off_cdocr: Ra8CeuOff = 0x0064;
pub const k_ra8_ceu_off_ceier: Ra8CeuOff = 0x0070;
pub const k_ra8_ceu_off_cetcr: Ra8CeuOff = 0x0074;
pub const k_ra8_ceu_off_cstsr: Ra8CeuOff = 0x007C;
pub const k_ra8_ceu_off_cdssr: Ra8CeuOff = 0x0084;
pub const k_ra8_ceu_off_cdayr2: Ra8CeuOff = 0x0090;
pub const k_ra8_ceu_off_cdacr2: Ra8CeuOff = 0x0094;
pub const k_ra8_ceu_off_cdbyr2: Ra8CeuOff = 0x0098;
pub const k_ra8_ceu_off_cdbcr2: Ra8CeuOff = 0x009C;

pub const Ra8CeuCapsrBit = u8;
pub const k_ra8_ceu_capsr_bit_ce: Ra8CeuCapsrBit = 0;
pub const k_ra8_ceu_capsr_bit_cpkil: Ra8CeuCapsrBit = 16;

pub const Ra8CeuCapsrMask = u32;
pub const k_ra8_ceu_capsr_mask_ce: Ra8CeuCapsrMask = (@as(u32, 1) << 0);
pub const k_ra8_ceu_capsr_mask_cpkil: Ra8CeuCapsrMask = (@as(u32, 1) << 16);

pub const Ra8CeuCapcrShift = u8;
pub const k_ra8_ceu_capcr_shift_ctncp: Ra8CeuCapcrShift = 16;
pub const k_ra8_ceu_capcr_shift_mtcm: Ra8CeuCapcrShift = 20;
pub const k_ra8_ceu_capcr_shift_fdrp: Ra8CeuCapcrShift = 24;

pub const Ra8CeuCapcrMask = u32;
pub const k_ra8_ceu_capcr_mask_ctncp: Ra8CeuCapcrMask = (@as(u32, 1) << 16);
pub const k_ra8_ceu_capcr_mask_mtcm: Ra8CeuCapcrMask = (@as(u32, 3) << 20);
pub const k_ra8_ceu_capcr_mask_fdrp: Ra8CeuCapcrMask = (@as(u32, 0xFF) << 24);

pub const Ra8CeuCamcrShift = u8;
pub const k_ra8_ceu_camcr_shift_hdpol: Ra8CeuCamcrShift = 0;
pub const k_ra8_ceu_camcr_shift_vdpol: Ra8CeuCamcrShift = 1;
pub const k_ra8_ceu_camcr_shift_jpg: Ra8CeuCamcrShift = 4;
pub const k_ra8_ceu_camcr_shift_dtary: Ra8CeuCamcrShift = 8;
pub const k_ra8_ceu_camcr_shift_dtif: Ra8CeuCamcrShift = 12;
pub const k_ra8_ceu_camcr_shift_fldpol: Ra8CeuCamcrShift = 16;
pub const k_ra8_ceu_camcr_shift_dsel: Ra8CeuCamcrShift = 24;
pub const k_ra8_ceu_camcr_shift_fldsel: Ra8CeuCamcrShift = 25;
pub const k_ra8_ceu_camcr_shift_hdsel: Ra8CeuCamcrShift = 26;
pub const k_ra8_ceu_camcr_shift_vdsel: Ra8CeuCamcrShift = 27;

pub const Ra8CeuCamcrMask = u32;
pub const k_ra8_ceu_camcr_mask_hdpol: Ra8CeuCamcrMask = (@as(u32, 1) << 0);
pub const k_ra8_ceu_camcr_mask_vdpol: Ra8CeuCamcrMask = (@as(u32, 1) << 1);
pub const k_ra8_ceu_camcr_mask_jpg: Ra8CeuCamcrMask = (@as(u32, 3) << 4);
pub const k_ra8_ceu_camcr_mask_dtary: Ra8CeuCamcrMask = (@as(u32, 3) << 8);
pub const k_ra8_ceu_camcr_mask_dtif: Ra8CeuCamcrMask = (@as(u32, 1) << 12);
pub const k_ra8_ceu_camcr_mask_fldpol: Ra8CeuCamcrMask = (@as(u32, 1) << 16);
pub const k_ra8_ceu_camcr_mask_dsel: Ra8CeuCamcrMask = (@as(u32, 1) << 24);
pub const k_ra8_ceu_camcr_mask_fldsel: Ra8CeuCamcrMask = (@as(u32, 1) << 25);
pub const k_ra8_ceu_camcr_mask_hdsel: Ra8CeuCamcrMask = (@as(u32, 1) << 26);
pub const k_ra8_ceu_camcr_mask_vdsel: Ra8CeuCamcrMask = (@as(u32, 1) << 27);

pub const Ra8CeuCmcyrShift = u8;
pub const k_ra8_ceu_cmcyr_shift_hcyl: Ra8CeuCmcyrShift = 0;
pub const k_ra8_ceu_cmcyr_shift_vcyl: Ra8CeuCmcyrShift = 16;

pub const Ra8CeuCmcyrMask = u32;
pub const k_ra8_ceu_cmcyr_mask_hcyl: Ra8CeuCmcyrMask = 0x00003FFF;
pub const k_ra8_ceu_cmcyr_mask_vcyl: Ra8CeuCmcyrMask = 0x3FFF0000;

pub const Ra8CeuCamorShift = u8;
pub const k_ra8_ceu_camor_shift_hofst: Ra8CeuCamorShift = 0;
pub const k_ra8_ceu_camor_shift_vofst: Ra8CeuCamorShift = 16;

pub const Ra8CeuCamorMask = u32;
pub const k_ra8_ceu_camor_mask_hofst: Ra8CeuCamorMask = 0x00001FFF;
pub const k_ra8_ceu_camor_mask_vofst: Ra8CeuCamorMask = 0x0FFF0000;

pub const Ra8CeuCapwrShift = u8;
pub const k_ra8_ceu_capwr_shift_hwdth: Ra8CeuCapwrShift = 0;
pub const k_ra8_ceu_capwr_shift_vwdth: Ra8CeuCapwrShift = 16;

pub const Ra8CeuCapwrMask = u32;
pub const k_ra8_ceu_capwr_mask_hwdth: Ra8CeuCapwrMask = 0x00001FFF;
pub const k_ra8_ceu_capwr_mask_vwdth: Ra8CeuCapwrMask = 0x0FFF0000;

pub const Ra8CeuCaifrShift = u8;
pub const k_ra8_ceu_caifr_shift_fci: Ra8CeuCaifrShift = 0;
pub const k_ra8_ceu_caifr_shift_cim: Ra8CeuCaifrShift = 4;
pub const k_ra8_ceu_caifr_shift_ifs: Ra8CeuCaifrShift = 8;

pub const Ra8CeuCaifrMask = u32;
pub const k_ra8_ceu_caifr_mask_fci: Ra8CeuCaifrMask = (@as(u32, 3) << 0);
pub const k_ra8_ceu_caifr_mask_cim: Ra8CeuCaifrMask = (@as(u32, 1) << 4);
pub const k_ra8_ceu_caifr_mask_ifs: Ra8CeuCaifrMask = (@as(u32, 1) << 8);

pub const Ra8CeuCrcntrMask = u32;
pub const k_ra8_ceu_crcntr_mask_rc: Ra8CeuCrcntrMask = (@as(u32, 1) << 0);
pub const k_ra8_ceu_crcntr_mask_rs: Ra8CeuCrcntrMask = (@as(u32, 1) << 1);
pub const k_ra8_ceu_crcntr_mask_rvs: Ra8CeuCrcntrMask = (@as(u32, 1) << 4);

pub const Ra8CeuCrcmprMask = u32;
pub const k_ra8_ceu_crcmpr_mask_ra: Ra8CeuCrcmprMask = (@as(u32, 1) << 0);

pub const Ra8CeuCflcrShift = u8;
pub const k_ra8_ceu_cflcr_shift_hfrac: Ra8CeuCflcrShift = 0;
pub const k_ra8_ceu_cflcr_shift_hmant: Ra8CeuCflcrShift = 12;
pub const k_ra8_ceu_cflcr_shift_vfrac: Ra8CeuCflcrShift = 16;
pub const k_ra8_ceu_cflcr_shift_vmant: Ra8CeuCflcrShift = 28;

pub const Ra8CeuCflcrMask = u32;
pub const k_ra8_ceu_cflcr_mask_hfrac: Ra8CeuCflcrMask = 0x00000FFF;
pub const k_ra8_ceu_cflcr_mask_hmant: Ra8CeuCflcrMask = 0x0000F000;
pub const k_ra8_ceu_cflcr_mask_vfrac: Ra8CeuCflcrMask = 0x0FFF0000;
pub const k_ra8_ceu_cflcr_mask_vmant: Ra8CeuCflcrMask = 0xF0000000;

pub const Ra8CeuCfszrShift = u8;
pub const k_ra8_ceu_cfszr_shift_hfclp: Ra8CeuCfszrShift = 0;
pub const k_ra8_ceu_cfszr_shift_vfclp: Ra8CeuCfszrShift = 16;

pub const Ra8CeuCfszrMask = u32;
pub const k_ra8_ceu_cfszr_mask_hfclp: Ra8CeuCfszrMask = 0x00000FFF;
pub const k_ra8_ceu_cfszr_mask_vfclp: Ra8CeuCfszrMask = 0x0FFF0000;

pub const Ra8CeuCdwdrMask = u32;
pub const k_ra8_ceu_cdwdr_mask_chdw: Ra8CeuCdwdrMask = 0x00001FFF;

pub const Ra8CeuCbdsrMask = u32;
pub const k_ra8_ceu_cbdsr_mask_cbvs: Ra8CeuCbdsrMask = 0x007FFFFF;

pub const Ra8CeuCfwcrShift = u8;
pub const k_ra8_ceu_cfwcr_shift_fwe: Ra8CeuCfwcrShift = 0;
pub const k_ra8_ceu_cfwcr_shift_fwv: Ra8CeuCfwcrShift = 5;

pub const Ra8CeuCfwcrMask = u32;
pub const k_ra8_ceu_cfwcr_mask_fwe: Ra8CeuCfwcrMask = (@as(u32, 1) << 0);
pub const k_ra8_ceu_cfwcr_mask_fwv: Ra8CeuCfwcrMask = 0xFFFFFFE0;

pub const Ra8CeuClfcrMask = u32;
pub const k_ra8_ceu_clfcr_mask_lpf: Ra8CeuClfcrMask = (@as(u32, 1) << 0);

pub const Ra8CeuCdocrShift = u8;
pub const k_ra8_ceu_cdocr_shift_cobs: Ra8CeuCdocrShift = 0;
pub const k_ra8_ceu_cdocr_shift_cows: Ra8CeuCdocrShift = 1;
pub const k_ra8_ceu_cdocr_shift_cols: Ra8CeuCdocrShift = 2;
pub const k_ra8_ceu_cdocr_shift_cds: Ra8CeuCdocrShift = 4;
pub const k_ra8_ceu_cdocr_shift_cbe: Ra8CeuCdocrShift = 16;

pub const Ra8CeuCdocrMask = u32;
pub const k_ra8_ceu_cdocr_mask_cobs: Ra8CeuCdocrMask = (@as(u32, 1) << 0);
pub const k_ra8_ceu_cdocr_mask_cows: Ra8CeuCdocrMask = (@as(u32, 1) << 1);
pub const k_ra8_ceu_cdocr_mask_cols: Ra8CeuCdocrMask = (@as(u32, 1) << 2);
pub const k_ra8_ceu_cdocr_mask_cds: Ra8CeuCdocrMask = (@as(u32, 1) << 4);
pub const k_ra8_ceu_cdocr_mask_cbe: Ra8CeuCdocrMask = (@as(u32, 1) << 16);

pub const Ra8CeuCstsrMask = u32;
pub const k_ra8_ceu_cstsr_mask_cpton: Ra8CeuCstsrMask = (@as(u32, 1) << 0);
pub const k_ra8_ceu_cstsr_mask_cpfld: Ra8CeuCstsrMask = (@as(u32, 1) << 16);
pub const k_ra8_ceu_cstsr_mask_crst: Ra8CeuCstsrMask = (@as(u32, 1) << 24);

pub const Ra8CeuCetcrMask = u32;
pub const k_ra8_ceu_evt_cpe: Ra8CeuCetcrMask = (@as(u32, 1) << 0);
pub const k_ra8_ceu_evt_cfe: Ra8CeuCetcrMask = (@as(u32, 1) << 1);
pub const k_ra8_ceu_evt_igrw: Ra8CeuCetcrMask = (@as(u32, 1) << 4);
pub const k_ra8_ceu_evt_hd: Ra8CeuCetcrMask = (@as(u32, 1) << 8);
pub const k_ra8_ceu_evt_vd: Ra8CeuCetcrMask = (@as(u32, 1) << 9);
pub const k_ra8_ceu_evt_cpbe1: Ra8CeuCetcrMask = (@as(u32, 1) << 12);
pub const k_ra8_ceu_evt_cpbe2: Ra8CeuCetcrMask = (@as(u32, 1) << 13);
pub const k_ra8_ceu_evt_cpbe3: Ra8CeuCetcrMask = (@as(u32, 1) << 14);
pub const k_ra8_ceu_evt_cpbe4: Ra8CeuCetcrMask = (@as(u32, 1) << 15);
pub const k_ra8_ceu_evt_cram_overflow: Ra8CeuCetcrMask = (@as(u32, 1) << 16);
pub const k_ra8_ceu_evt_hd_mismatch: Ra8CeuCetcrMask = (@as(u32, 1) << 17);
pub const k_ra8_ceu_evt_vd_mismatch: Ra8CeuCetcrMask = (@as(u32, 1) << 18);
pub const k_ra8_ceu_evt_vd_error: Ra8CeuCetcrMask = (@as(u32, 1) << 20);
pub const k_ra8_ceu_evt_firewall: Ra8CeuCetcrMask = (@as(u32, 1) << 23);
pub const k_ra8_ceu_evt_hd_missing: Ra8CeuCetcrMask = (@as(u32, 1) << 24);
pub const k_ra8_ceu_evt_vd_missing: Ra8CeuCetcrMask = (@as(u32, 1) << 25);

pub const Ra8CeuEvtMaskGroup = u32;
pub const k_ra8_ceu_evt_mask_all_errors: Ra8CeuEvtMaskGroup = (k_ra8_ceu_evt_igrw | k_ra8_ceu_evt_cram_overflow | k_ra8_ceu_evt_hd_mismatch | k_ra8_ceu_evt_vd_mismatch | k_ra8_ceu_evt_vd_error | k_ra8_ceu_evt_firewall | k_ra8_ceu_evt_hd_missing | k_ra8_ceu_evt_vd_missing);
pub const k_ra8_ceu_evt_mask_all_bundle: Ra8CeuEvtMaskGroup = (k_ra8_ceu_evt_cpbe1 | k_ra8_ceu_evt_cpbe2 | k_ra8_ceu_evt_cpbe3 | k_ra8_ceu_evt_cpbe4);
pub const k_ra8_ceu_evt_mask_all_sync: Ra8CeuEvtMaskGroup = (k_ra8_ceu_evt_hd | k_ra8_ceu_evt_vd);
pub const k_ra8_ceu_evt_mask_all_end: Ra8CeuEvtMaskGroup = (k_ra8_ceu_evt_cpe | k_ra8_ceu_evt_cfe);
pub const k_ra8_ceu_evt_mask_all: Ra8CeuEvtMaskGroup = 0x03F7F713;

pub const Ra8CeuCdssrMask = u32;
pub const k_ra8_ceu_cdssr_mask_cdss: Ra8CeuCdssrMask = 0xFFFFFFFF;

pub const Ra8CeuAlign = u32;
pub const k_ra8_ceu_buffer_align_bytes: Ra8CeuAlign = 8;

pub const Ra8CeuBurstAlign = u32;
pub const k_ra8_ceu_bundle_align_mask: Ra8CeuBurstAlign = 0x7;

pub const Ra8CeuFirewallAlign = u32;
pub const k_ra8_ceu_firewall_align_mask: Ra8CeuFirewallAlign = 0x1F;

pub inline fn ra8_ceu_reg32(offset: Ra8CeuOff) *volatile u32 {
    return @ptrFromInt(@as(usize, (glcdc.k_ra8_ceu_base_addr + @as(u16, offset))));
}

pub inline fn ra8_ceu_reg32_plane(offset: Ra8CeuOff, plane: Ra8CeuPlaneOff) *volatile u32 {
    return @ptrFromInt(@as(usize, (glcdc.k_ra8_ceu_base_addr + @as(u16, plane) + @as(u16, offset))));
}

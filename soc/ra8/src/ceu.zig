//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `ceu` peripheral register definitions and MMIO accessors.

pub const glcdc = @import("glcdc.zig");

pub const ra8_ceu_plane_off_t = u16;
pub const k_ra8_ceu_plane_a_off: ra8_ceu_plane_off_t = 0x0000;
pub const k_ra8_ceu_plane_b_off: ra8_ceu_plane_off_t = 0x1000;
pub const k_ra8_ceu_plane_mirror_off: ra8_ceu_plane_off_t = 0x2000;

pub const ra8_ceu_off_t = u16;
pub const k_ra8_ceu_off_capsr: ra8_ceu_off_t = 0x0000;
pub const k_ra8_ceu_off_capcr: ra8_ceu_off_t = 0x0004;
pub const k_ra8_ceu_off_camcr: ra8_ceu_off_t = 0x0008;
pub const k_ra8_ceu_off_cmcyr: ra8_ceu_off_t = 0x000C;
pub const k_ra8_ceu_off_camor: ra8_ceu_off_t = 0x0010;
pub const k_ra8_ceu_off_capwr: ra8_ceu_off_t = 0x0014;
pub const k_ra8_ceu_off_caifr: ra8_ceu_off_t = 0x0018;
pub const k_ra8_ceu_off_crcntr: ra8_ceu_off_t = 0x0028;
pub const k_ra8_ceu_off_crcmpr: ra8_ceu_off_t = 0x002C;
pub const k_ra8_ceu_off_cflcr: ra8_ceu_off_t = 0x0030;
pub const k_ra8_ceu_off_cfszr: ra8_ceu_off_t = 0x0034;
pub const k_ra8_ceu_off_cdwdr: ra8_ceu_off_t = 0x0038;
pub const k_ra8_ceu_off_cdayr: ra8_ceu_off_t = 0x003C;
pub const k_ra8_ceu_off_cdacr: ra8_ceu_off_t = 0x0040;
pub const k_ra8_ceu_off_cdbyr: ra8_ceu_off_t = 0x0044;
pub const k_ra8_ceu_off_cdbcr: ra8_ceu_off_t = 0x0048;
pub const k_ra8_ceu_off_cbdsr: ra8_ceu_off_t = 0x004C;
pub const k_ra8_ceu_off_cfwcr: ra8_ceu_off_t = 0x005C;
pub const k_ra8_ceu_off_clfcr: ra8_ceu_off_t = 0x0060;
pub const k_ra8_ceu_off_cdocr: ra8_ceu_off_t = 0x0064;
pub const k_ra8_ceu_off_ceier: ra8_ceu_off_t = 0x0070;
pub const k_ra8_ceu_off_cetcr: ra8_ceu_off_t = 0x0074;
pub const k_ra8_ceu_off_cstsr: ra8_ceu_off_t = 0x007C;
pub const k_ra8_ceu_off_cdssr: ra8_ceu_off_t = 0x0084;
pub const k_ra8_ceu_off_cdayr2: ra8_ceu_off_t = 0x0090;
pub const k_ra8_ceu_off_cdacr2: ra8_ceu_off_t = 0x0094;
pub const k_ra8_ceu_off_cdbyr2: ra8_ceu_off_t = 0x0098;
pub const k_ra8_ceu_off_cdbcr2: ra8_ceu_off_t = 0x009C;

pub const ra8_ceu_capsr_bit_t = u8;
pub const k_ra8_ceu_capsr_bit_ce: ra8_ceu_capsr_bit_t = 0;
pub const k_ra8_ceu_capsr_bit_cpkil: ra8_ceu_capsr_bit_t = 16;

pub const ra8_ceu_capsr_mask_t = u32;
pub const k_ra8_ceu_capsr_mask_ce: ra8_ceu_capsr_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_ceu_capsr_mask_cpkil: ra8_ceu_capsr_mask_t = (@as(u32, 1) << 16);

pub const ra8_ceu_capcr_shift_t = u8;
pub const k_ra8_ceu_capcr_shift_ctncp: ra8_ceu_capcr_shift_t = 16;
pub const k_ra8_ceu_capcr_shift_mtcm: ra8_ceu_capcr_shift_t = 20;
pub const k_ra8_ceu_capcr_shift_fdrp: ra8_ceu_capcr_shift_t = 24;

pub const ra8_ceu_capcr_mask_t = u32;
pub const k_ra8_ceu_capcr_mask_ctncp: ra8_ceu_capcr_mask_t = (@as(u32, 1) << 16);
pub const k_ra8_ceu_capcr_mask_mtcm: ra8_ceu_capcr_mask_t = (@as(u32, 3) << 20);
pub const k_ra8_ceu_capcr_mask_fdrp: ra8_ceu_capcr_mask_t = (@as(u32, 0xFF) << 24);

pub const ra8_ceu_camcr_shift_t = u8;
pub const k_ra8_ceu_camcr_shift_hdpol: ra8_ceu_camcr_shift_t = 0;
pub const k_ra8_ceu_camcr_shift_vdpol: ra8_ceu_camcr_shift_t = 1;
pub const k_ra8_ceu_camcr_shift_jpg: ra8_ceu_camcr_shift_t = 4;
pub const k_ra8_ceu_camcr_shift_dtary: ra8_ceu_camcr_shift_t = 8;
pub const k_ra8_ceu_camcr_shift_dtif: ra8_ceu_camcr_shift_t = 12;
pub const k_ra8_ceu_camcr_shift_fldpol: ra8_ceu_camcr_shift_t = 16;
pub const k_ra8_ceu_camcr_shift_dsel: ra8_ceu_camcr_shift_t = 24;
pub const k_ra8_ceu_camcr_shift_fldsel: ra8_ceu_camcr_shift_t = 25;
pub const k_ra8_ceu_camcr_shift_hdsel: ra8_ceu_camcr_shift_t = 26;
pub const k_ra8_ceu_camcr_shift_vdsel: ra8_ceu_camcr_shift_t = 27;

pub const ra8_ceu_camcr_mask_t = u32;
pub const k_ra8_ceu_camcr_mask_hdpol: ra8_ceu_camcr_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_ceu_camcr_mask_vdpol: ra8_ceu_camcr_mask_t = (@as(u32, 1) << 1);
pub const k_ra8_ceu_camcr_mask_jpg: ra8_ceu_camcr_mask_t = (@as(u32, 3) << 4);
pub const k_ra8_ceu_camcr_mask_dtary: ra8_ceu_camcr_mask_t = (@as(u32, 3) << 8);
pub const k_ra8_ceu_camcr_mask_dtif: ra8_ceu_camcr_mask_t = (@as(u32, 1) << 12);
pub const k_ra8_ceu_camcr_mask_fldpol: ra8_ceu_camcr_mask_t = (@as(u32, 1) << 16);
pub const k_ra8_ceu_camcr_mask_dsel: ra8_ceu_camcr_mask_t = (@as(u32, 1) << 24);
pub const k_ra8_ceu_camcr_mask_fldsel: ra8_ceu_camcr_mask_t = (@as(u32, 1) << 25);
pub const k_ra8_ceu_camcr_mask_hdsel: ra8_ceu_camcr_mask_t = (@as(u32, 1) << 26);
pub const k_ra8_ceu_camcr_mask_vdsel: ra8_ceu_camcr_mask_t = (@as(u32, 1) << 27);

pub const ra8_ceu_cmcyr_shift_t = u8;
pub const k_ra8_ceu_cmcyr_shift_hcyl: ra8_ceu_cmcyr_shift_t = 0;
pub const k_ra8_ceu_cmcyr_shift_vcyl: ra8_ceu_cmcyr_shift_t = 16;

pub const ra8_ceu_cmcyr_mask_t = u32;
pub const k_ra8_ceu_cmcyr_mask_hcyl: ra8_ceu_cmcyr_mask_t = 0x00003FFF;
pub const k_ra8_ceu_cmcyr_mask_vcyl: ra8_ceu_cmcyr_mask_t = 0x3FFF0000;

pub const ra8_ceu_camor_shift_t = u8;
pub const k_ra8_ceu_camor_shift_hofst: ra8_ceu_camor_shift_t = 0;
pub const k_ra8_ceu_camor_shift_vofst: ra8_ceu_camor_shift_t = 16;

pub const ra8_ceu_camor_mask_t = u32;
pub const k_ra8_ceu_camor_mask_hofst: ra8_ceu_camor_mask_t = 0x00001FFF;
pub const k_ra8_ceu_camor_mask_vofst: ra8_ceu_camor_mask_t = 0x0FFF0000;

pub const ra8_ceu_capwr_shift_t = u8;
pub const k_ra8_ceu_capwr_shift_hwdth: ra8_ceu_capwr_shift_t = 0;
pub const k_ra8_ceu_capwr_shift_vwdth: ra8_ceu_capwr_shift_t = 16;

pub const ra8_ceu_capwr_mask_t = u32;
pub const k_ra8_ceu_capwr_mask_hwdth: ra8_ceu_capwr_mask_t = 0x00001FFF;
pub const k_ra8_ceu_capwr_mask_vwdth: ra8_ceu_capwr_mask_t = 0x0FFF0000;

pub const ra8_ceu_caifr_shift_t = u8;
pub const k_ra8_ceu_caifr_shift_fci: ra8_ceu_caifr_shift_t = 0;
pub const k_ra8_ceu_caifr_shift_cim: ra8_ceu_caifr_shift_t = 4;
pub const k_ra8_ceu_caifr_shift_ifs: ra8_ceu_caifr_shift_t = 8;

pub const ra8_ceu_caifr_mask_t = u32;
pub const k_ra8_ceu_caifr_mask_fci: ra8_ceu_caifr_mask_t = (@as(u32, 3) << 0);
pub const k_ra8_ceu_caifr_mask_cim: ra8_ceu_caifr_mask_t = (@as(u32, 1) << 4);
pub const k_ra8_ceu_caifr_mask_ifs: ra8_ceu_caifr_mask_t = (@as(u32, 1) << 8);

pub const ra8_ceu_crcntr_mask_t = u32;
pub const k_ra8_ceu_crcntr_mask_rc: ra8_ceu_crcntr_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_ceu_crcntr_mask_rs: ra8_ceu_crcntr_mask_t = (@as(u32, 1) << 1);
pub const k_ra8_ceu_crcntr_mask_rvs: ra8_ceu_crcntr_mask_t = (@as(u32, 1) << 4);

pub const ra8_ceu_crcmpr_mask_t = u32;
pub const k_ra8_ceu_crcmpr_mask_ra: ra8_ceu_crcmpr_mask_t = (@as(u32, 1) << 0);

pub const ra8_ceu_cflcr_shift_t = u8;
pub const k_ra8_ceu_cflcr_shift_hfrac: ra8_ceu_cflcr_shift_t = 0;
pub const k_ra8_ceu_cflcr_shift_hmant: ra8_ceu_cflcr_shift_t = 12;
pub const k_ra8_ceu_cflcr_shift_vfrac: ra8_ceu_cflcr_shift_t = 16;
pub const k_ra8_ceu_cflcr_shift_vmant: ra8_ceu_cflcr_shift_t = 28;

pub const ra8_ceu_cflcr_mask_t = u32;
pub const k_ra8_ceu_cflcr_mask_hfrac: ra8_ceu_cflcr_mask_t = 0x00000FFF;
pub const k_ra8_ceu_cflcr_mask_hmant: ra8_ceu_cflcr_mask_t = 0x0000F000;
pub const k_ra8_ceu_cflcr_mask_vfrac: ra8_ceu_cflcr_mask_t = 0x0FFF0000;
pub const k_ra8_ceu_cflcr_mask_vmant: ra8_ceu_cflcr_mask_t = 0xF0000000;

pub const ra8_ceu_cfszr_shift_t = u8;
pub const k_ra8_ceu_cfszr_shift_hfclp: ra8_ceu_cfszr_shift_t = 0;
pub const k_ra8_ceu_cfszr_shift_vfclp: ra8_ceu_cfszr_shift_t = 16;

pub const ra8_ceu_cfszr_mask_t = u32;
pub const k_ra8_ceu_cfszr_mask_hfclp: ra8_ceu_cfszr_mask_t = 0x00000FFF;
pub const k_ra8_ceu_cfszr_mask_vfclp: ra8_ceu_cfszr_mask_t = 0x0FFF0000;

pub const ra8_ceu_cdwdr_mask_t = u32;
pub const k_ra8_ceu_cdwdr_mask_chdw: ra8_ceu_cdwdr_mask_t = 0x00001FFF;

pub const ra8_ceu_cbdsr_mask_t = u32;
pub const k_ra8_ceu_cbdsr_mask_cbvs: ra8_ceu_cbdsr_mask_t = 0x007FFFFF;

pub const ra8_ceu_cfwcr_shift_t = u8;
pub const k_ra8_ceu_cfwcr_shift_fwe: ra8_ceu_cfwcr_shift_t = 0;
pub const k_ra8_ceu_cfwcr_shift_fwv: ra8_ceu_cfwcr_shift_t = 5;

pub const ra8_ceu_cfwcr_mask_t = u32;
pub const k_ra8_ceu_cfwcr_mask_fwe: ra8_ceu_cfwcr_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_ceu_cfwcr_mask_fwv: ra8_ceu_cfwcr_mask_t = 0xFFFFFFE0;

pub const ra8_ceu_clfcr_mask_t = u32;
pub const k_ra8_ceu_clfcr_mask_lpf: ra8_ceu_clfcr_mask_t = (@as(u32, 1) << 0);

pub const ra8_ceu_cdocr_shift_t = u8;
pub const k_ra8_ceu_cdocr_shift_cobs: ra8_ceu_cdocr_shift_t = 0;
pub const k_ra8_ceu_cdocr_shift_cows: ra8_ceu_cdocr_shift_t = 1;
pub const k_ra8_ceu_cdocr_shift_cols: ra8_ceu_cdocr_shift_t = 2;
pub const k_ra8_ceu_cdocr_shift_cds: ra8_ceu_cdocr_shift_t = 4;
pub const k_ra8_ceu_cdocr_shift_cbe: ra8_ceu_cdocr_shift_t = 16;

pub const ra8_ceu_cdocr_mask_t = u32;
pub const k_ra8_ceu_cdocr_mask_cobs: ra8_ceu_cdocr_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_ceu_cdocr_mask_cows: ra8_ceu_cdocr_mask_t = (@as(u32, 1) << 1);
pub const k_ra8_ceu_cdocr_mask_cols: ra8_ceu_cdocr_mask_t = (@as(u32, 1) << 2);
pub const k_ra8_ceu_cdocr_mask_cds: ra8_ceu_cdocr_mask_t = (@as(u32, 1) << 4);
pub const k_ra8_ceu_cdocr_mask_cbe: ra8_ceu_cdocr_mask_t = (@as(u32, 1) << 16);

pub const ra8_ceu_cstsr_mask_t = u32;
pub const k_ra8_ceu_cstsr_mask_cpton: ra8_ceu_cstsr_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_ceu_cstsr_mask_cpfld: ra8_ceu_cstsr_mask_t = (@as(u32, 1) << 16);
pub const k_ra8_ceu_cstsr_mask_crst: ra8_ceu_cstsr_mask_t = (@as(u32, 1) << 24);

pub const ra8_ceu_cetcr_mask_t = u32;
pub const k_ra8_ceu_evt_cpe: ra8_ceu_cetcr_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_ceu_evt_cfe: ra8_ceu_cetcr_mask_t = (@as(u32, 1) << 1);
pub const k_ra8_ceu_evt_igrw: ra8_ceu_cetcr_mask_t = (@as(u32, 1) << 4);
pub const k_ra8_ceu_evt_hd: ra8_ceu_cetcr_mask_t = (@as(u32, 1) << 8);
pub const k_ra8_ceu_evt_vd: ra8_ceu_cetcr_mask_t = (@as(u32, 1) << 9);
pub const k_ra8_ceu_evt_cpbe1: ra8_ceu_cetcr_mask_t = (@as(u32, 1) << 12);
pub const k_ra8_ceu_evt_cpbe2: ra8_ceu_cetcr_mask_t = (@as(u32, 1) << 13);
pub const k_ra8_ceu_evt_cpbe3: ra8_ceu_cetcr_mask_t = (@as(u32, 1) << 14);
pub const k_ra8_ceu_evt_cpbe4: ra8_ceu_cetcr_mask_t = (@as(u32, 1) << 15);
pub const k_ra8_ceu_evt_cram_overflow: ra8_ceu_cetcr_mask_t = (@as(u32, 1) << 16);
pub const k_ra8_ceu_evt_hd_mismatch: ra8_ceu_cetcr_mask_t = (@as(u32, 1) << 17);
pub const k_ra8_ceu_evt_vd_mismatch: ra8_ceu_cetcr_mask_t = (@as(u32, 1) << 18);
pub const k_ra8_ceu_evt_vd_error: ra8_ceu_cetcr_mask_t = (@as(u32, 1) << 20);
pub const k_ra8_ceu_evt_firewall: ra8_ceu_cetcr_mask_t = (@as(u32, 1) << 23);
pub const k_ra8_ceu_evt_hd_missing: ra8_ceu_cetcr_mask_t = (@as(u32, 1) << 24);
pub const k_ra8_ceu_evt_vd_missing: ra8_ceu_cetcr_mask_t = (@as(u32, 1) << 25);

pub const ra8_ceu_evt_mask_group_t = u32;
pub const k_ra8_ceu_evt_mask_all_errors: ra8_ceu_evt_mask_group_t = (k_ra8_ceu_evt_igrw | k_ra8_ceu_evt_cram_overflow | k_ra8_ceu_evt_hd_mismatch | k_ra8_ceu_evt_vd_mismatch | k_ra8_ceu_evt_vd_error | k_ra8_ceu_evt_firewall | k_ra8_ceu_evt_hd_missing | k_ra8_ceu_evt_vd_missing);
pub const k_ra8_ceu_evt_mask_all_bundle: ra8_ceu_evt_mask_group_t = (k_ra8_ceu_evt_cpbe1 | k_ra8_ceu_evt_cpbe2 | k_ra8_ceu_evt_cpbe3 | k_ra8_ceu_evt_cpbe4);
pub const k_ra8_ceu_evt_mask_all_sync: ra8_ceu_evt_mask_group_t = (k_ra8_ceu_evt_hd | k_ra8_ceu_evt_vd);
pub const k_ra8_ceu_evt_mask_all_end: ra8_ceu_evt_mask_group_t = (k_ra8_ceu_evt_cpe | k_ra8_ceu_evt_cfe);
pub const k_ra8_ceu_evt_mask_all: ra8_ceu_evt_mask_group_t = 0x03F7F713;

pub const ra8_ceu_cdssr_mask_t = u32;
pub const k_ra8_ceu_cdssr_mask_cdss: ra8_ceu_cdssr_mask_t = 0xFFFFFFFF;

pub const ra8_ceu_align_t = u32;
pub const k_ra8_ceu_buffer_align_bytes: ra8_ceu_align_t = 8;

pub const ra8_ceu_burst_align_t = u32;
pub const k_ra8_ceu_bundle_align_mask: ra8_ceu_burst_align_t = 0x7;

pub const ra8_ceu_firewall_align_t = u32;
pub const k_ra8_ceu_firewall_align_mask: ra8_ceu_firewall_align_t = 0x1F;

pub inline fn ra8_ceu_reg32(offset: ra8_ceu_off_t) *volatile u32 {
    return @ptrFromInt(@as(usize, (glcdc.k_ra8_ceu_base_addr + @as(u16, offset))));
}

pub inline fn ra8_ceu_reg32_plane(offset: ra8_ceu_off_t, plane: ra8_ceu_plane_off_t) *volatile u32 {
    return @ptrFromInt(@as(usize, (glcdc.k_ra8_ceu_base_addr + @as(u16, plane) + @as(u16, offset))));
}

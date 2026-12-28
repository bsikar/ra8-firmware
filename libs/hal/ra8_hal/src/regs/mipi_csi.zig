//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `mipi_csi` peripheral register definitions and MMIO accessors.

pub const glcdc = @import("glcdc.zig");

pub const Ra8MipiCsiOff = u16;
pub const k_ra8_mipi_csi_off_mcg: Ra8MipiCsiOff = 0x000;
pub const k_ra8_mipi_csi_off_mct0: Ra8MipiCsiOff = 0x010;
pub const k_ra8_mipi_csi_off_mct2: Ra8MipiCsiOff = 0x018;
pub const k_ra8_mipi_csi_off_mct3: Ra8MipiCsiOff = 0x01C;
pub const k_ra8_mipi_csi_off_rtct: Ra8MipiCsiOff = 0x028;
pub const k_ra8_mipi_csi_off_rtst: Ra8MipiCsiOff = 0x02C;
pub const k_ra8_mipi_csi_off_epct: Ra8MipiCsiOff = 0x040;
pub const k_ra8_mipi_csi_off_emct: Ra8MipiCsiOff = 0x044;
pub const k_ra8_mipi_csi_off_mist: Ra8MipiCsiOff = 0x050;
pub const k_ra8_mipi_csi_off_dtel: Ra8MipiCsiOff = 0x060;
pub const k_ra8_mipi_csi_off_dteh: Ra8MipiCsiOff = 0x064;
pub const k_ra8_mipi_csi_off_rxst: Ra8MipiCsiOff = 0x070;
pub const k_ra8_mipi_csi_off_rxsc: Ra8MipiCsiOff = 0x074;
pub const k_ra8_mipi_csi_off_rxie: Ra8MipiCsiOff = 0x078;
pub const k_ra8_mipi_csi_off_dlst0: Ra8MipiCsiOff = 0x080;
pub const k_ra8_mipi_csi_off_dlsc0: Ra8MipiCsiOff = 0x084;
pub const k_ra8_mipi_csi_off_dlie0: Ra8MipiCsiOff = 0x088;
pub const k_ra8_mipi_csi_off_dlst1: Ra8MipiCsiOff = 0x090;
pub const k_ra8_mipi_csi_off_dlsc1: Ra8MipiCsiOff = 0x094;
pub const k_ra8_mipi_csi_off_dlie1: Ra8MipiCsiOff = 0x098;
pub const k_ra8_mipi_csi_off_vcst0: Ra8MipiCsiOff = 0x100;
pub const k_ra8_mipi_csi_off_vcsc0: Ra8MipiCsiOff = 0x104;
pub const k_ra8_mipi_csi_off_vcie0: Ra8MipiCsiOff = 0x108;
pub const k_ra8_mipi_csi_off_pmst: Ra8MipiCsiOff = 0x200;
pub const k_ra8_mipi_csi_off_pmsc: Ra8MipiCsiOff = 0x204;
pub const k_ra8_mipi_csi_off_pmie: Ra8MipiCsiOff = 0x208;
pub const k_ra8_mipi_csi_off_gsct: Ra8MipiCsiOff = 0x280;
pub const k_ra8_mipi_csi_off_gsst: Ra8MipiCsiOff = 0x284;
pub const k_ra8_mipi_csi_off_gssc: Ra8MipiCsiOff = 0x288;
pub const k_ra8_mipi_csi_off_gsie: Ra8MipiCsiOff = 0x28C;
pub const k_ra8_mipi_csi_off_gsht: Ra8MipiCsiOff = 0x290;
pub const k_ra8_mipi_csi_off_gsiu: Ra8MipiCsiOff = 0x294;

pub const Ra8MipiCsiLimits = u16;
pub const k_ra8_mipi_csi_vc_count: Ra8MipiCsiLimits = 16;
pub const k_ra8_mipi_csi_vc_max: Ra8MipiCsiLimits = 15;
pub const k_ra8_mipi_csi_vc_stride: Ra8MipiCsiLimits = 0x10;
pub const k_ra8_mipi_csi_dl_count: Ra8MipiCsiLimits = 2;
pub const k_ra8_mipi_csi_dl_max: Ra8MipiCsiLimits = 1;
pub const k_ra8_mipi_csi_dl_stride: Ra8MipiCsiLimits = 0x10;
pub const k_ra8_mipi_csi_data_lanes: Ra8MipiCsiLimits = 2;
pub const k_ra8_mipi_csi_short_fifo: Ra8MipiCsiLimits = 16;
pub const k_ra8_mipi_csi_window_size: Ra8MipiCsiLimits = 0x298;

pub const Ra8MipiCsiMcgBits = u32;
pub const k_ra8_mipi_csi_mcg_ver_mask: Ra8MipiCsiMcgBits = 0x0000000F;
pub const k_ra8_mipi_csi_mcg_sdln_mask: Ra8MipiCsiMcgBits = 0x00000F00;
pub const k_ra8_mipi_csi_mcg_sdln_shift: Ra8MipiCsiMcgBits = 8;
pub const k_ra8_mipi_csi_mcg_gsnm_mask: Ra8MipiCsiMcgBits = 0x00FF0000;
pub const k_ra8_mipi_csi_mcg_gsnm_shift: Ra8MipiCsiMcgBits = 16;

pub const Ra8MipiCsiMct0Bits = u32;
pub const k_ra8_mipi_csi_mct0_vdln_mask: Ra8MipiCsiMct0Bits = 0x0000000F;
pub const k_ra8_mipi_csi_mct0_zlmd_mask: Ra8MipiCsiMct0Bits = 0x00010000;
pub const k_ra8_mipi_csi_mct0_edmd_mask: Ra8MipiCsiMct0Bits = 0x00020000;
pub const k_ra8_mipi_csi_mct0_rvmd_mask: Ra8MipiCsiMct0Bits = 0x00080000;
pub const k_ra8_mipi_csi_mct0_grmd_mask: Ra8MipiCsiMct0Bits = 0x00100000;
pub const k_ra8_mipi_csi_mct0_eccv13_mask: Ra8MipiCsiMct0Bits = 0x01000000;
pub const k_ra8_mipi_csi_mct0_lfsren_mask: Ra8MipiCsiMct0Bits = 0x02000000;

pub const Ra8MipiCsiMct2Bits = u32;
pub const k_ra8_mipi_csi_mct2_frrclk_mask: Ra8MipiCsiMct2Bits = 0x000001FF;
pub const k_ra8_mipi_csi_mct2_frrclk_shift: Ra8MipiCsiMct2Bits = 0;
pub const k_ra8_mipi_csi_mct2_frrskw_mask: Ra8MipiCsiMct2Bits = 0x01FF0000;
pub const k_ra8_mipi_csi_mct2_frrskw_shift: Ra8MipiCsiMct2Bits = 16;

pub const Ra8MipiCsiMct3Bits = u32;
pub const k_ra8_mipi_csi_mct3_rxen_mask: Ra8MipiCsiMct3Bits = 0x00000001;

pub const Ra8MipiCsiRtctBits = u32;
pub const k_ra8_mipi_csi_rtct_vsrst_mask: Ra8MipiCsiRtctBits = 0x00000001;

pub const Ra8MipiCsiRtstBits = u32;
pub const k_ra8_mipi_csi_rtst_vsrsts_mask: Ra8MipiCsiRtstBits = 0x00000001;

pub const Ra8MipiCsiEpctBits = u32;
pub const k_ra8_mipi_csi_epct_slp_mask: Ra8MipiCsiEpctBits = 0x00007FFF;
pub const k_ra8_mipi_csi_epct_slp_shift: Ra8MipiCsiEpctBits = 0;
pub const k_ra8_mipi_csi_epct_epdop_mask: Ra8MipiCsiEpctBits = 0x00008000;
pub const k_ra8_mipi_csi_epct_ssp_mask: Ra8MipiCsiEpctBits = 0x7FFF0000;
pub const k_ra8_mipi_csi_epct_ssp_shift: Ra8MipiCsiEpctBits = 16;
pub const k_ra8_mipi_csi_epct_epden_mask: Ra8MipiCsiEpctBits = 0x80000000;

pub const Ra8MipiCsiEmctBits = u32;
pub const k_ra8_mipi_csi_emct_vlsien_mask: Ra8MipiCsiEmctBits = 0x00000030;
pub const k_ra8_mipi_csi_emct_vlsien_shift: Ra8MipiCsiEmctBits = 4;
pub const k_ra8_mipi_csi_emct_eotpen_mask: Ra8MipiCsiEmctBits = 0x00000040;

pub const Ra8MipiCsiVlsien = u8;
pub const k_ra8_mipi_csi_vlsien_fixed: Ra8MipiCsiVlsien = 0;
pub const k_ra8_mipi_csi_vlsien_x1: Ra8MipiCsiVlsien = 1;
pub const k_ra8_mipi_csi_vlsien_x2: Ra8MipiCsiVlsien = 2;
pub const k_ra8_mipi_csi_vlsien_x4: Ra8MipiCsiVlsien = 3;

pub const Ra8MipiCsiMistBits = u32;
pub const k_ra8_mipi_csi_mist_dl0s_mask: Ra8MipiCsiMistBits = 0x00000001;
pub const k_ra8_mipi_csi_mist_dl1s_mask: Ra8MipiCsiMistBits = 0x00000002;
pub const k_ra8_mipi_csi_mist_pms_mask: Ra8MipiCsiMistBits = 0x00000100;
pub const k_ra8_mipi_csi_mist_gsts_mask: Ra8MipiCsiMistBits = 0x00000200;
pub const k_ra8_mipi_csi_mist_rxs_mask: Ra8MipiCsiMistBits = 0x00000400;
pub const k_ra8_mipi_csi_mist_vc_mask: Ra8MipiCsiMistBits = 0xFFFF0000;
pub const k_ra8_mipi_csi_mist_vc_shift: Ra8MipiCsiMistBits = 16;

pub const Ra8MipiCsiDtLowBits = u32;
pub const k_ra8_mipi_csi_dtel_reserved_low_mask: Ra8MipiCsiDtLowBits = 0x0000000F;
pub const k_ra8_mipi_csi_dtel_eot_mask: Ra8MipiCsiDtLowBits = 0x00000010;
pub const k_ra8_mipi_csi_dtel_gsp1_mask: Ra8MipiCsiDtLowBits = 0x00000100;
pub const k_ra8_mipi_csi_dtel_gsp2_mask: Ra8MipiCsiDtLowBits = 0x00000200;
pub const k_ra8_mipi_csi_dtel_gsp3_mask: Ra8MipiCsiDtLowBits = 0x00000400;
pub const k_ra8_mipi_csi_dtel_gsp4_mask: Ra8MipiCsiDtLowBits = 0x00000800;
pub const k_ra8_mipi_csi_dtel_gsp5_mask: Ra8MipiCsiDtLowBits = 0x00001000;
pub const k_ra8_mipi_csi_dtel_gsp6_mask: Ra8MipiCsiDtLowBits = 0x00002000;
pub const k_ra8_mipi_csi_dtel_gsp7_mask: Ra8MipiCsiDtLowBits = 0x00004000;
pub const k_ra8_mipi_csi_dtel_gsp8_mask: Ra8MipiCsiDtLowBits = 0x00008000;
pub const k_ra8_mipi_csi_dtel_gsp_all_mask: Ra8MipiCsiDtLowBits = 0x0000FF00;
pub const k_ra8_mipi_csi_dtel_yuv422_8_mask: Ra8MipiCsiDtLowBits = 0x40000000;
pub const k_ra8_mipi_csi_dtel_yuv422_10_mask: Ra8MipiCsiDtLowBits = 0x80000000;

pub const Ra8MipiCsiDtHighBits = u32;
pub const k_ra8_mipi_csi_dteh_rgb888_mask: Ra8MipiCsiDtHighBits = 0x00000010;
pub const k_ra8_mipi_csi_dteh_raw8_mask: Ra8MipiCsiDtHighBits = 0x00000400;

pub const Ra8MipiCsiRxstBits = u32;
pub const k_ra8_mipi_csi_rxst_frm_mask: Ra8MipiCsiRxstBits = 0x0000FFFF;
pub const k_ra8_mipi_csi_rxst_ract_mask: Ra8MipiCsiRxstBits = 0x00010000;
pub const k_ra8_mipi_csi_rxst_ractdet_mask: Ra8MipiCsiRxstBits = 0x00020000;

pub const Ra8MipiCsiRxscBits = u32;
pub const k_ra8_mipi_csi_rxsc_ractdetc_mask: Ra8MipiCsiRxscBits = 0x00020000;

pub const Ra8MipiCsiRxieBits = u32;
pub const k_ra8_mipi_csi_rxie_ractdete_mask: Ra8MipiCsiRxieBits = 0x00020000;

pub const Ra8MipiCsiDlstBits = u32;
pub const k_ra8_mipi_csi_dlst_esh_mask: Ra8MipiCsiDlstBits = 0x00000001;
pub const k_ra8_mipi_csi_dlst_ess_mask: Ra8MipiCsiDlstBits = 0x00000002;
pub const k_ra8_mipi_csi_dlst_ect_mask: Ra8MipiCsiDlstBits = 0x00000004;
pub const k_ra8_mipi_csi_dlst_ees_mask: Ra8MipiCsiDlstBits = 0x00000008;
pub const k_ra8_mipi_csi_dlst_eul_mask: Ra8MipiCsiDlstBits = 0x00010000;
pub const k_ra8_mipi_csi_dlst_rul_mask: Ra8MipiCsiDlstBits = 0x00020000;
pub const k_ra8_mipi_csi_dlst_ulp_mask: Ra8MipiCsiDlstBits = 0x01000000;
pub const k_ra8_mipi_csi_dlst_w1c_mask: Ra8MipiCsiDlstBits = 0x0003000F;

pub const Ra8MipiCsiDlscBits = u32;
pub const k_ra8_mipi_csi_dlsc_eshc_mask: Ra8MipiCsiDlscBits = 0x00000001;
pub const k_ra8_mipi_csi_dlsc_essc_mask: Ra8MipiCsiDlscBits = 0x00000002;
pub const k_ra8_mipi_csi_dlsc_ectc_mask: Ra8MipiCsiDlscBits = 0x00000004;
pub const k_ra8_mipi_csi_dlsc_eesc_mask: Ra8MipiCsiDlscBits = 0x00000008;
pub const k_ra8_mipi_csi_dlsc_eulc_mask: Ra8MipiCsiDlscBits = 0x00010000;
pub const k_ra8_mipi_csi_dlsc_rulc_mask: Ra8MipiCsiDlscBits = 0x00020000;
pub const k_ra8_mipi_csi_dlsc_all_mask: Ra8MipiCsiDlscBits = 0x0003000F;

pub const Ra8MipiCsiDlieBits = u32;
pub const k_ra8_mipi_csi_dlie_eshe_mask: Ra8MipiCsiDlieBits = 0x00000001;
pub const k_ra8_mipi_csi_dlie_esse_mask: Ra8MipiCsiDlieBits = 0x00000002;
pub const k_ra8_mipi_csi_dlie_ecte_mask: Ra8MipiCsiDlieBits = 0x00000004;
pub const k_ra8_mipi_csi_dlie_eese_mask: Ra8MipiCsiDlieBits = 0x00000008;
pub const k_ra8_mipi_csi_dlie_eule_mask: Ra8MipiCsiDlieBits = 0x00010000;
pub const k_ra8_mipi_csi_dlie_rule_mask: Ra8MipiCsiDlieBits = 0x00020000;
pub const k_ra8_mipi_csi_dlie_all_mask: Ra8MipiCsiDlieBits = 0x0003000F;

pub const Ra8MipiCsiVcstBits = u32;
pub const k_ra8_mipi_csi_vcst_mlf_mask: Ra8MipiCsiVcstBits = 0x00000001;
pub const k_ra8_mipi_csi_vcst_ecd_mask: Ra8MipiCsiVcstBits = 0x00000002;
pub const k_ra8_mipi_csi_vcst_crc_mask: Ra8MipiCsiVcstBits = 0x00000004;
pub const k_ra8_mipi_csi_vcst_ide_mask: Ra8MipiCsiVcstBits = 0x00000008;
pub const k_ra8_mipi_csi_vcst_wce_mask: Ra8MipiCsiVcstBits = 0x00000010;
pub const k_ra8_mipi_csi_vcst_ecc_mask: Ra8MipiCsiVcstBits = 0x00000020;
pub const k_ra8_mipi_csi_vcst_ecn_mask: Ra8MipiCsiVcstBits = 0x00000040;
pub const k_ra8_mipi_csi_vcst_frs_mask: Ra8MipiCsiVcstBits = 0x00000100;
pub const k_ra8_mipi_csi_vcst_frd_mask: Ra8MipiCsiVcstBits = 0x00000200;
pub const k_ra8_mipi_csi_vcst_ovf_mask: Ra8MipiCsiVcstBits = 0x00010000;
pub const k_ra8_mipi_csi_vcst_fsr_mask: Ra8MipiCsiVcstBits = 0x01000000;
pub const k_ra8_mipi_csi_vcst_fer_mask: Ra8MipiCsiVcstBits = 0x02000000;
pub const k_ra8_mipi_csi_vcst_lsr_mask: Ra8MipiCsiVcstBits = 0x04000000;
pub const k_ra8_mipi_csi_vcst_ler_mask: Ra8MipiCsiVcstBits = 0x08000000;
pub const k_ra8_mipi_csi_vcst_etr_mask: Ra8MipiCsiVcstBits = 0x10000000;
pub const k_ra8_mipi_csi_vcst_generic_err_mask: Ra8MipiCsiVcstBits = 0x00000003;

pub const Ra8MipiCsiVcscBits = u32;
pub const k_ra8_mipi_csi_vcsc_mlfc_mask: Ra8MipiCsiVcscBits = 0x00000001;
pub const k_ra8_mipi_csi_vcsc_ecdc_mask: Ra8MipiCsiVcscBits = 0x00000002;
pub const k_ra8_mipi_csi_vcsc_crcc_mask: Ra8MipiCsiVcscBits = 0x00000004;
pub const k_ra8_mipi_csi_vcsc_idec_mask: Ra8MipiCsiVcscBits = 0x00000008;
pub const k_ra8_mipi_csi_vcsc_wcec_mask: Ra8MipiCsiVcscBits = 0x00000010;
pub const k_ra8_mipi_csi_vcsc_eccc_mask: Ra8MipiCsiVcscBits = 0x00000020;
pub const k_ra8_mipi_csi_vcsc_ecnc_mask: Ra8MipiCsiVcscBits = 0x00000040;
pub const k_ra8_mipi_csi_vcsc_frsc_mask: Ra8MipiCsiVcscBits = 0x00000100;
pub const k_ra8_mipi_csi_vcsc_frdc_mask: Ra8MipiCsiVcscBits = 0x00000200;
pub const k_ra8_mipi_csi_vcsc_amlfc_mask: Ra8MipiCsiVcscBits = 0x00004000;
pub const k_ra8_mipi_csi_vcsc_aecdc_mask: Ra8MipiCsiVcscBits = 0x00008000;
pub const k_ra8_mipi_csi_vcsc_ovfc_mask: Ra8MipiCsiVcscBits = 0x00010000;
pub const k_ra8_mipi_csi_vcsc_fsrc_mask: Ra8MipiCsiVcscBits = 0x01000000;
pub const k_ra8_mipi_csi_vcsc_ferc_mask: Ra8MipiCsiVcscBits = 0x02000000;
pub const k_ra8_mipi_csi_vcsc_lsrc_mask: Ra8MipiCsiVcscBits = 0x04000000;
pub const k_ra8_mipi_csi_vcsc_lerc_mask: Ra8MipiCsiVcscBits = 0x08000000;
pub const k_ra8_mipi_csi_vcsc_etrc_mask: Ra8MipiCsiVcscBits = 0x10000000;
pub const k_ra8_mipi_csi_vcsc_per_vc_mask: Ra8MipiCsiVcscBits = 0x1F01037F;

pub const Ra8MipiCsiVcieBits = u32;
pub const k_ra8_mipi_csi_vcie_mlfe_mask: Ra8MipiCsiVcieBits = 0x00000001;
pub const k_ra8_mipi_csi_vcie_ecde_mask: Ra8MipiCsiVcieBits = 0x00000002;
pub const k_ra8_mipi_csi_vcie_crce_mask: Ra8MipiCsiVcieBits = 0x00000004;
pub const k_ra8_mipi_csi_vcie_idee_mask: Ra8MipiCsiVcieBits = 0x00000008;
pub const k_ra8_mipi_csi_vcie_wcee_mask: Ra8MipiCsiVcieBits = 0x00000010;
pub const k_ra8_mipi_csi_vcie_ecce_mask: Ra8MipiCsiVcieBits = 0x00000020;
pub const k_ra8_mipi_csi_vcie_ecne_mask: Ra8MipiCsiVcieBits = 0x00000040;
pub const k_ra8_mipi_csi_vcie_frse_mask: Ra8MipiCsiVcieBits = 0x00000100;
pub const k_ra8_mipi_csi_vcie_frde_mask: Ra8MipiCsiVcieBits = 0x00000200;
pub const k_ra8_mipi_csi_vcie_ovfe_mask: Ra8MipiCsiVcieBits = 0x00010000;
pub const k_ra8_mipi_csi_vcie_fsre_mask: Ra8MipiCsiVcieBits = 0x01000000;
pub const k_ra8_mipi_csi_vcie_fere_mask: Ra8MipiCsiVcieBits = 0x02000000;
pub const k_ra8_mipi_csi_vcie_lsre_mask: Ra8MipiCsiVcieBits = 0x04000000;
pub const k_ra8_mipi_csi_vcie_lere_mask: Ra8MipiCsiVcieBits = 0x08000000;
pub const k_ra8_mipi_csi_vcie_etre_mask: Ra8MipiCsiVcieBits = 0x10000000;
pub const k_ra8_mipi_csi_vcie_all_mask: Ra8MipiCsiVcieBits = 0x1F01037F;

pub const Ra8MipiCsiPmstBits = u32;
pub const k_ra8_mipi_csi_pmst_dsx_mask: Ra8MipiCsiPmstBits = 0x00000001;
pub const k_ra8_mipi_csi_pmst_dsn_mask: Ra8MipiCsiPmstBits = 0x00000002;
pub const k_ra8_mipi_csi_pmst_csx_mask: Ra8MipiCsiPmstBits = 0x00000004;
pub const k_ra8_mipi_csi_pmst_csn_mask: Ra8MipiCsiPmstBits = 0x00000008;
pub const k_ra8_mipi_csi_pmst_dux_mask: Ra8MipiCsiPmstBits = 0x00000010;
pub const k_ra8_mipi_csi_pmst_dun_mask: Ra8MipiCsiPmstBits = 0x00000020;
pub const k_ra8_mipi_csi_pmst_cux_mask: Ra8MipiCsiPmstBits = 0x00000040;
pub const k_ra8_mipi_csi_pmst_cun_mask: Ra8MipiCsiPmstBits = 0x00000080;
pub const k_ra8_mipi_csi_pmst_clss_mask: Ra8MipiCsiPmstBits = 0x00004000;
pub const k_ra8_mipi_csi_pmst_clul_mask: Ra8MipiCsiPmstBits = 0x00008000;
pub const k_ra8_mipi_csi_pmst_dlss_mask: Ra8MipiCsiPmstBits = 0x00030000;
pub const k_ra8_mipi_csi_pmst_dlul_mask: Ra8MipiCsiPmstBits = 0x03000000;
pub const k_ra8_mipi_csi_pmst_w1c_mask: Ra8MipiCsiPmstBits = 0x000000FF;

pub const Ra8MipiCsiPmscBits = u32;
pub const k_ra8_mipi_csi_pmsc_dsxc_mask: Ra8MipiCsiPmscBits = 0x00000001;
pub const k_ra8_mipi_csi_pmsc_dsnc_mask: Ra8MipiCsiPmscBits = 0x00000002;
pub const k_ra8_mipi_csi_pmsc_csxc_mask: Ra8MipiCsiPmscBits = 0x00000004;
pub const k_ra8_mipi_csi_pmsc_csnc_mask: Ra8MipiCsiPmscBits = 0x00000008;
pub const k_ra8_mipi_csi_pmsc_duxc_mask: Ra8MipiCsiPmscBits = 0x00000010;
pub const k_ra8_mipi_csi_pmsc_dunc_mask: Ra8MipiCsiPmscBits = 0x00000020;
pub const k_ra8_mipi_csi_pmsc_cuxc_mask: Ra8MipiCsiPmscBits = 0x00000040;
pub const k_ra8_mipi_csi_pmsc_cunc_mask: Ra8MipiCsiPmscBits = 0x00000080;
pub const k_ra8_mipi_csi_pmsc_all_mask: Ra8MipiCsiPmscBits = 0x000000FF;

pub const Ra8MipiCsiPmieBits = u32;
pub const k_ra8_mipi_csi_pmie_dsxe_mask: Ra8MipiCsiPmieBits = 0x00000001;
pub const k_ra8_mipi_csi_pmie_dsne_mask: Ra8MipiCsiPmieBits = 0x00000002;
pub const k_ra8_mipi_csi_pmie_csxe_mask: Ra8MipiCsiPmieBits = 0x00000004;
pub const k_ra8_mipi_csi_pmie_csne_mask: Ra8MipiCsiPmieBits = 0x00000008;
pub const k_ra8_mipi_csi_pmie_duxe_mask: Ra8MipiCsiPmieBits = 0x00000010;
pub const k_ra8_mipi_csi_pmie_dune_mask: Ra8MipiCsiPmieBits = 0x00000020;
pub const k_ra8_mipi_csi_pmie_cuxe_mask: Ra8MipiCsiPmieBits = 0x00000040;
pub const k_ra8_mipi_csi_pmie_cune_mask: Ra8MipiCsiPmieBits = 0x00000080;
pub const k_ra8_mipi_csi_pmie_all_mask: Ra8MipiCsiPmieBits = 0x000000FF;

pub const Ra8MipiCsiGsctBits = u32;
pub const k_ra8_mipi_csi_gsct_shth_mask: Ra8MipiCsiGsctBits = 0x0000007F;
pub const k_ra8_mipi_csi_gsct_shth_shift: Ra8MipiCsiGsctBits = 0;
pub const k_ra8_mipi_csi_gsct_gfif_mask: Ra8MipiCsiGsctBits = 0x00010000;
pub const k_ra8_mipi_csi_gsct_shth_max: Ra8MipiCsiGsctBits = 0x0F;

pub const Ra8MipiCsiGsstBits = u32;
pub const k_ra8_mipi_csi_gsst_gne_mask: Ra8MipiCsiGsstBits = 0x00000001;
pub const k_ra8_mipi_csi_gsst_gth_mask: Ra8MipiCsiGsstBits = 0x00000002;
pub const k_ra8_mipi_csi_gsst_gov_mask: Ra8MipiCsiGsstBits = 0x00000010;
pub const k_ra8_mipi_csi_gsst_pnum_mask: Ra8MipiCsiGsstBits = 0x0000FF00;
pub const k_ra8_mipi_csi_gsst_pnum_shift: Ra8MipiCsiGsstBits = 8;
pub const k_ra8_mipi_csi_gsst_gcd_mask: Ra8MipiCsiGsstBits = 0x00010000;
pub const k_ra8_mipi_csi_gsst_strds_mask: Ra8MipiCsiGsstBits = 0x00020000;

pub const Ra8MipiCsiGsscBits = u32;
pub const k_ra8_mipi_csi_gssc_govc_mask: Ra8MipiCsiGsscBits = 0x00000010;

pub const Ra8MipiCsiGsieBits = u32;
pub const k_ra8_mipi_csi_gsie_gnee_mask: Ra8MipiCsiGsieBits = 0x00000001;
pub const k_ra8_mipi_csi_gsie_gthe_mask: Ra8MipiCsiGsieBits = 0x00000002;
pub const k_ra8_mipi_csi_gsie_gove_mask: Ra8MipiCsiGsieBits = 0x00000010;
pub const k_ra8_mipi_csi_gsie_all_mask: Ra8MipiCsiGsieBits = 0x00000013;

pub const Ra8MipiCsiGshtBits = u32;
pub const k_ra8_mipi_csi_gsht_spdt_mask: Ra8MipiCsiGshtBits = 0x0000FFFF;
pub const k_ra8_mipi_csi_gsht_spdt_shift: Ra8MipiCsiGshtBits = 0;
pub const k_ra8_mipi_csi_gsht_dtyp_mask: Ra8MipiCsiGshtBits = 0x003F0000;
pub const k_ra8_mipi_csi_gsht_dtyp_shift: Ra8MipiCsiGshtBits = 16;
pub const k_ra8_mipi_csi_gsht_spvc_mask: Ra8MipiCsiGshtBits = 0x0F000000;
pub const k_ra8_mipi_csi_gsht_spvc_shift: Ra8MipiCsiGshtBits = 24;

pub const Ra8MipiCsiGsiuBits = u32;
pub const k_ra8_mipi_csi_gsiu_finc_mask: Ra8MipiCsiGsiuBits = 0x00000001;
pub const k_ra8_mipi_csi_gsiu_gfclr_mask: Ra8MipiCsiGsiuBits = 0x00000100;
pub const k_ra8_mipi_csi_gsiu_gfen_mask: Ra8MipiCsiGsiuBits = 0x00010000;

pub inline fn ra8_mipi_csi_reg32(off: Ra8MipiCsiOff) *volatile u32 {
    return @ptrFromInt(@as(usize, (glcdc.k_ra8_mipi_csi_base_addr + @as(u16, off))));
}

pub inline fn ra8_mipi_csi_vc_off(base: Ra8MipiCsiOff, vc: u8) Ra8MipiCsiOff {
    return @intCast(@as(u16, @intCast(base)) + (@as(u16, vc) * @as(u16, @intCast(k_ra8_mipi_csi_vc_stride))));
}

pub inline fn ra8_mipi_csi_dl_off(base: Ra8MipiCsiOff, lane: u8) Ra8MipiCsiOff {
    return @intCast(@as(u16, @intCast(base)) + (@as(u16, lane) * @as(u16, @intCast(k_ra8_mipi_csi_dl_stride))));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const ra8_mipi_csi_vlsien_t = Ra8MipiCsiVlsien;

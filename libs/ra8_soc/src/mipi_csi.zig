//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `mipi_csi` peripheral register definitions and MMIO accessors.

pub const glcdc = @import("glcdc.zig");

pub const ra8_mipi_csi_off_t = u16;
pub const k_ra8_mipi_csi_off_mcg: ra8_mipi_csi_off_t = 0x000;
pub const k_ra8_mipi_csi_off_mct0: ra8_mipi_csi_off_t = 0x010;
pub const k_ra8_mipi_csi_off_mct2: ra8_mipi_csi_off_t = 0x018;
pub const k_ra8_mipi_csi_off_mct3: ra8_mipi_csi_off_t = 0x01C;
pub const k_ra8_mipi_csi_off_rtct: ra8_mipi_csi_off_t = 0x028;
pub const k_ra8_mipi_csi_off_rtst: ra8_mipi_csi_off_t = 0x02C;
pub const k_ra8_mipi_csi_off_epct: ra8_mipi_csi_off_t = 0x040;
pub const k_ra8_mipi_csi_off_emct: ra8_mipi_csi_off_t = 0x044;
pub const k_ra8_mipi_csi_off_mist: ra8_mipi_csi_off_t = 0x050;
pub const k_ra8_mipi_csi_off_dtel: ra8_mipi_csi_off_t = 0x060;
pub const k_ra8_mipi_csi_off_dteh: ra8_mipi_csi_off_t = 0x064;
pub const k_ra8_mipi_csi_off_rxst: ra8_mipi_csi_off_t = 0x070;
pub const k_ra8_mipi_csi_off_rxsc: ra8_mipi_csi_off_t = 0x074;
pub const k_ra8_mipi_csi_off_rxie: ra8_mipi_csi_off_t = 0x078;
pub const k_ra8_mipi_csi_off_dlst0: ra8_mipi_csi_off_t = 0x080;
pub const k_ra8_mipi_csi_off_dlsc0: ra8_mipi_csi_off_t = 0x084;
pub const k_ra8_mipi_csi_off_dlie0: ra8_mipi_csi_off_t = 0x088;
pub const k_ra8_mipi_csi_off_dlst1: ra8_mipi_csi_off_t = 0x090;
pub const k_ra8_mipi_csi_off_dlsc1: ra8_mipi_csi_off_t = 0x094;
pub const k_ra8_mipi_csi_off_dlie1: ra8_mipi_csi_off_t = 0x098;
pub const k_ra8_mipi_csi_off_vcst0: ra8_mipi_csi_off_t = 0x100;
pub const k_ra8_mipi_csi_off_vcsc0: ra8_mipi_csi_off_t = 0x104;
pub const k_ra8_mipi_csi_off_vcie0: ra8_mipi_csi_off_t = 0x108;
pub const k_ra8_mipi_csi_off_pmst: ra8_mipi_csi_off_t = 0x200;
pub const k_ra8_mipi_csi_off_pmsc: ra8_mipi_csi_off_t = 0x204;
pub const k_ra8_mipi_csi_off_pmie: ra8_mipi_csi_off_t = 0x208;
pub const k_ra8_mipi_csi_off_gsct: ra8_mipi_csi_off_t = 0x280;
pub const k_ra8_mipi_csi_off_gsst: ra8_mipi_csi_off_t = 0x284;
pub const k_ra8_mipi_csi_off_gssc: ra8_mipi_csi_off_t = 0x288;
pub const k_ra8_mipi_csi_off_gsie: ra8_mipi_csi_off_t = 0x28C;
pub const k_ra8_mipi_csi_off_gsht: ra8_mipi_csi_off_t = 0x290;
pub const k_ra8_mipi_csi_off_gsiu: ra8_mipi_csi_off_t = 0x294;

pub const ra8_mipi_csi_limits_t = u16;
pub const k_ra8_mipi_csi_vc_count: ra8_mipi_csi_limits_t = 16;
pub const k_ra8_mipi_csi_vc_max: ra8_mipi_csi_limits_t = 15;
pub const k_ra8_mipi_csi_vc_stride: ra8_mipi_csi_limits_t = 0x10;
pub const k_ra8_mipi_csi_dl_count: ra8_mipi_csi_limits_t = 2;
pub const k_ra8_mipi_csi_dl_max: ra8_mipi_csi_limits_t = 1;
pub const k_ra8_mipi_csi_dl_stride: ra8_mipi_csi_limits_t = 0x10;
pub const k_ra8_mipi_csi_data_lanes: ra8_mipi_csi_limits_t = 2;
pub const k_ra8_mipi_csi_short_fifo: ra8_mipi_csi_limits_t = 16;
pub const k_ra8_mipi_csi_window_size: ra8_mipi_csi_limits_t = 0x298;

pub const ra8_mipi_csi_mcg_bits_t = u32;
pub const k_ra8_mipi_csi_mcg_ver_mask: ra8_mipi_csi_mcg_bits_t = 0x0000000F;
pub const k_ra8_mipi_csi_mcg_sdln_mask: ra8_mipi_csi_mcg_bits_t = 0x00000F00;
pub const k_ra8_mipi_csi_mcg_sdln_shift: ra8_mipi_csi_mcg_bits_t = 8;
pub const k_ra8_mipi_csi_mcg_gsnm_mask: ra8_mipi_csi_mcg_bits_t = 0x00FF0000;
pub const k_ra8_mipi_csi_mcg_gsnm_shift: ra8_mipi_csi_mcg_bits_t = 16;

pub const ra8_mipi_csi_mct0_bits_t = u32;
pub const k_ra8_mipi_csi_mct0_vdln_mask: ra8_mipi_csi_mct0_bits_t = 0x0000000F;
pub const k_ra8_mipi_csi_mct0_zlmd_mask: ra8_mipi_csi_mct0_bits_t = 0x00010000;
pub const k_ra8_mipi_csi_mct0_edmd_mask: ra8_mipi_csi_mct0_bits_t = 0x00020000;
pub const k_ra8_mipi_csi_mct0_rvmd_mask: ra8_mipi_csi_mct0_bits_t = 0x00080000;
pub const k_ra8_mipi_csi_mct0_grmd_mask: ra8_mipi_csi_mct0_bits_t = 0x00100000;
pub const k_ra8_mipi_csi_mct0_eccv13_mask: ra8_mipi_csi_mct0_bits_t = 0x01000000;
pub const k_ra8_mipi_csi_mct0_lfsren_mask: ra8_mipi_csi_mct0_bits_t = 0x02000000;

pub const ra8_mipi_csi_mct2_bits_t = u32;
pub const k_ra8_mipi_csi_mct2_frrclk_mask: ra8_mipi_csi_mct2_bits_t = 0x000001FF;
pub const k_ra8_mipi_csi_mct2_frrclk_shift: ra8_mipi_csi_mct2_bits_t = 0;
pub const k_ra8_mipi_csi_mct2_frrskw_mask: ra8_mipi_csi_mct2_bits_t = 0x01FF0000;
pub const k_ra8_mipi_csi_mct2_frrskw_shift: ra8_mipi_csi_mct2_bits_t = 16;

pub const ra8_mipi_csi_mct3_bits_t = u32;
pub const k_ra8_mipi_csi_mct3_rxen_mask: ra8_mipi_csi_mct3_bits_t = 0x00000001;

pub const ra8_mipi_csi_rtct_bits_t = u32;
pub const k_ra8_mipi_csi_rtct_vsrst_mask: ra8_mipi_csi_rtct_bits_t = 0x00000001;

pub const ra8_mipi_csi_rtst_bits_t = u32;
pub const k_ra8_mipi_csi_rtst_vsrsts_mask: ra8_mipi_csi_rtst_bits_t = 0x00000001;

pub const ra8_mipi_csi_epct_bits_t = u32;
pub const k_ra8_mipi_csi_epct_slp_mask: ra8_mipi_csi_epct_bits_t = 0x00007FFF;
pub const k_ra8_mipi_csi_epct_slp_shift: ra8_mipi_csi_epct_bits_t = 0;
pub const k_ra8_mipi_csi_epct_epdop_mask: ra8_mipi_csi_epct_bits_t = 0x00008000;
pub const k_ra8_mipi_csi_epct_ssp_mask: ra8_mipi_csi_epct_bits_t = 0x7FFF0000;
pub const k_ra8_mipi_csi_epct_ssp_shift: ra8_mipi_csi_epct_bits_t = 16;
pub const k_ra8_mipi_csi_epct_epden_mask: ra8_mipi_csi_epct_bits_t = 0x80000000;

pub const ra8_mipi_csi_emct_bits_t = u32;
pub const k_ra8_mipi_csi_emct_vlsien_mask: ra8_mipi_csi_emct_bits_t = 0x00000030;
pub const k_ra8_mipi_csi_emct_vlsien_shift: ra8_mipi_csi_emct_bits_t = 4;
pub const k_ra8_mipi_csi_emct_eotpen_mask: ra8_mipi_csi_emct_bits_t = 0x00000040;

pub const ra8_mipi_csi_vlsien_t = u8;
pub const k_ra8_mipi_csi_vlsien_fixed: ra8_mipi_csi_vlsien_t = 0;
pub const k_ra8_mipi_csi_vlsien_x1: ra8_mipi_csi_vlsien_t = 1;
pub const k_ra8_mipi_csi_vlsien_x2: ra8_mipi_csi_vlsien_t = 2;
pub const k_ra8_mipi_csi_vlsien_x4: ra8_mipi_csi_vlsien_t = 3;

pub const ra8_mipi_csi_mist_bits_t = u32;
pub const k_ra8_mipi_csi_mist_dl0s_mask: ra8_mipi_csi_mist_bits_t = 0x00000001;
pub const k_ra8_mipi_csi_mist_dl1s_mask: ra8_mipi_csi_mist_bits_t = 0x00000002;
pub const k_ra8_mipi_csi_mist_pms_mask: ra8_mipi_csi_mist_bits_t = 0x00000100;
pub const k_ra8_mipi_csi_mist_gsts_mask: ra8_mipi_csi_mist_bits_t = 0x00000200;
pub const k_ra8_mipi_csi_mist_rxs_mask: ra8_mipi_csi_mist_bits_t = 0x00000400;
pub const k_ra8_mipi_csi_mist_vc_mask: ra8_mipi_csi_mist_bits_t = 0xFFFF0000;
pub const k_ra8_mipi_csi_mist_vc_shift: ra8_mipi_csi_mist_bits_t = 16;

pub const ra8_mipi_csi_dt_low_bits_t = u32;
pub const k_ra8_mipi_csi_dtel_reserved_low_mask: ra8_mipi_csi_dt_low_bits_t = 0x0000000F;
pub const k_ra8_mipi_csi_dtel_eot_mask: ra8_mipi_csi_dt_low_bits_t = 0x00000010;
pub const k_ra8_mipi_csi_dtel_gsp1_mask: ra8_mipi_csi_dt_low_bits_t = 0x00000100;
pub const k_ra8_mipi_csi_dtel_gsp2_mask: ra8_mipi_csi_dt_low_bits_t = 0x00000200;
pub const k_ra8_mipi_csi_dtel_gsp3_mask: ra8_mipi_csi_dt_low_bits_t = 0x00000400;
pub const k_ra8_mipi_csi_dtel_gsp4_mask: ra8_mipi_csi_dt_low_bits_t = 0x00000800;
pub const k_ra8_mipi_csi_dtel_gsp5_mask: ra8_mipi_csi_dt_low_bits_t = 0x00001000;
pub const k_ra8_mipi_csi_dtel_gsp6_mask: ra8_mipi_csi_dt_low_bits_t = 0x00002000;
pub const k_ra8_mipi_csi_dtel_gsp7_mask: ra8_mipi_csi_dt_low_bits_t = 0x00004000;
pub const k_ra8_mipi_csi_dtel_gsp8_mask: ra8_mipi_csi_dt_low_bits_t = 0x00008000;
pub const k_ra8_mipi_csi_dtel_gsp_all_mask: ra8_mipi_csi_dt_low_bits_t = 0x0000FF00;
pub const k_ra8_mipi_csi_dtel_yuv422_8_mask: ra8_mipi_csi_dt_low_bits_t = 0x40000000;
pub const k_ra8_mipi_csi_dtel_yuv422_10_mask: ra8_mipi_csi_dt_low_bits_t = 0x80000000;

pub const ra8_mipi_csi_dt_high_bits_t = u32;
pub const k_ra8_mipi_csi_dteh_rgb888_mask: ra8_mipi_csi_dt_high_bits_t = 0x00000010;
pub const k_ra8_mipi_csi_dteh_raw8_mask: ra8_mipi_csi_dt_high_bits_t = 0x00000400;

pub const ra8_mipi_csi_rxst_bits_t = u32;
pub const k_ra8_mipi_csi_rxst_frm_mask: ra8_mipi_csi_rxst_bits_t = 0x0000FFFF;
pub const k_ra8_mipi_csi_rxst_ract_mask: ra8_mipi_csi_rxst_bits_t = 0x00010000;
pub const k_ra8_mipi_csi_rxst_ractdet_mask: ra8_mipi_csi_rxst_bits_t = 0x00020000;

pub const ra8_mipi_csi_rxsc_bits_t = u32;
pub const k_ra8_mipi_csi_rxsc_ractdetc_mask: ra8_mipi_csi_rxsc_bits_t = 0x00020000;

pub const ra8_mipi_csi_rxie_bits_t = u32;
pub const k_ra8_mipi_csi_rxie_ractdete_mask: ra8_mipi_csi_rxie_bits_t = 0x00020000;

pub const ra8_mipi_csi_dlst_bits_t = u32;
pub const k_ra8_mipi_csi_dlst_esh_mask: ra8_mipi_csi_dlst_bits_t = 0x00000001;
pub const k_ra8_mipi_csi_dlst_ess_mask: ra8_mipi_csi_dlst_bits_t = 0x00000002;
pub const k_ra8_mipi_csi_dlst_ect_mask: ra8_mipi_csi_dlst_bits_t = 0x00000004;
pub const k_ra8_mipi_csi_dlst_ees_mask: ra8_mipi_csi_dlst_bits_t = 0x00000008;
pub const k_ra8_mipi_csi_dlst_eul_mask: ra8_mipi_csi_dlst_bits_t = 0x00010000;
pub const k_ra8_mipi_csi_dlst_rul_mask: ra8_mipi_csi_dlst_bits_t = 0x00020000;
pub const k_ra8_mipi_csi_dlst_ulp_mask: ra8_mipi_csi_dlst_bits_t = 0x01000000;
pub const k_ra8_mipi_csi_dlst_w1c_mask: ra8_mipi_csi_dlst_bits_t = 0x0003000F;

pub const ra8_mipi_csi_dlsc_bits_t = u32;
pub const k_ra8_mipi_csi_dlsc_eshc_mask: ra8_mipi_csi_dlsc_bits_t = 0x00000001;
pub const k_ra8_mipi_csi_dlsc_essc_mask: ra8_mipi_csi_dlsc_bits_t = 0x00000002;
pub const k_ra8_mipi_csi_dlsc_ectc_mask: ra8_mipi_csi_dlsc_bits_t = 0x00000004;
pub const k_ra8_mipi_csi_dlsc_eesc_mask: ra8_mipi_csi_dlsc_bits_t = 0x00000008;
pub const k_ra8_mipi_csi_dlsc_eulc_mask: ra8_mipi_csi_dlsc_bits_t = 0x00010000;
pub const k_ra8_mipi_csi_dlsc_rulc_mask: ra8_mipi_csi_dlsc_bits_t = 0x00020000;
pub const k_ra8_mipi_csi_dlsc_all_mask: ra8_mipi_csi_dlsc_bits_t = 0x0003000F;

pub const ra8_mipi_csi_dlie_bits_t = u32;
pub const k_ra8_mipi_csi_dlie_eshe_mask: ra8_mipi_csi_dlie_bits_t = 0x00000001;
pub const k_ra8_mipi_csi_dlie_esse_mask: ra8_mipi_csi_dlie_bits_t = 0x00000002;
pub const k_ra8_mipi_csi_dlie_ecte_mask: ra8_mipi_csi_dlie_bits_t = 0x00000004;
pub const k_ra8_mipi_csi_dlie_eese_mask: ra8_mipi_csi_dlie_bits_t = 0x00000008;
pub const k_ra8_mipi_csi_dlie_eule_mask: ra8_mipi_csi_dlie_bits_t = 0x00010000;
pub const k_ra8_mipi_csi_dlie_rule_mask: ra8_mipi_csi_dlie_bits_t = 0x00020000;
pub const k_ra8_mipi_csi_dlie_all_mask: ra8_mipi_csi_dlie_bits_t = 0x0003000F;

pub const ra8_mipi_csi_vcst_bits_t = u32;
pub const k_ra8_mipi_csi_vcst_mlf_mask: ra8_mipi_csi_vcst_bits_t = 0x00000001;
pub const k_ra8_mipi_csi_vcst_ecd_mask: ra8_mipi_csi_vcst_bits_t = 0x00000002;
pub const k_ra8_mipi_csi_vcst_crc_mask: ra8_mipi_csi_vcst_bits_t = 0x00000004;
pub const k_ra8_mipi_csi_vcst_ide_mask: ra8_mipi_csi_vcst_bits_t = 0x00000008;
pub const k_ra8_mipi_csi_vcst_wce_mask: ra8_mipi_csi_vcst_bits_t = 0x00000010;
pub const k_ra8_mipi_csi_vcst_ecc_mask: ra8_mipi_csi_vcst_bits_t = 0x00000020;
pub const k_ra8_mipi_csi_vcst_ecn_mask: ra8_mipi_csi_vcst_bits_t = 0x00000040;
pub const k_ra8_mipi_csi_vcst_frs_mask: ra8_mipi_csi_vcst_bits_t = 0x00000100;
pub const k_ra8_mipi_csi_vcst_frd_mask: ra8_mipi_csi_vcst_bits_t = 0x00000200;
pub const k_ra8_mipi_csi_vcst_ovf_mask: ra8_mipi_csi_vcst_bits_t = 0x00010000;
pub const k_ra8_mipi_csi_vcst_fsr_mask: ra8_mipi_csi_vcst_bits_t = 0x01000000;
pub const k_ra8_mipi_csi_vcst_fer_mask: ra8_mipi_csi_vcst_bits_t = 0x02000000;
pub const k_ra8_mipi_csi_vcst_lsr_mask: ra8_mipi_csi_vcst_bits_t = 0x04000000;
pub const k_ra8_mipi_csi_vcst_ler_mask: ra8_mipi_csi_vcst_bits_t = 0x08000000;
pub const k_ra8_mipi_csi_vcst_etr_mask: ra8_mipi_csi_vcst_bits_t = 0x10000000;
pub const k_ra8_mipi_csi_vcst_generic_err_mask: ra8_mipi_csi_vcst_bits_t = 0x00000003;

pub const ra8_mipi_csi_vcsc_bits_t = u32;
pub const k_ra8_mipi_csi_vcsc_mlfc_mask: ra8_mipi_csi_vcsc_bits_t = 0x00000001;
pub const k_ra8_mipi_csi_vcsc_ecdc_mask: ra8_mipi_csi_vcsc_bits_t = 0x00000002;
pub const k_ra8_mipi_csi_vcsc_crcc_mask: ra8_mipi_csi_vcsc_bits_t = 0x00000004;
pub const k_ra8_mipi_csi_vcsc_idec_mask: ra8_mipi_csi_vcsc_bits_t = 0x00000008;
pub const k_ra8_mipi_csi_vcsc_wcec_mask: ra8_mipi_csi_vcsc_bits_t = 0x00000010;
pub const k_ra8_mipi_csi_vcsc_eccc_mask: ra8_mipi_csi_vcsc_bits_t = 0x00000020;
pub const k_ra8_mipi_csi_vcsc_ecnc_mask: ra8_mipi_csi_vcsc_bits_t = 0x00000040;
pub const k_ra8_mipi_csi_vcsc_frsc_mask: ra8_mipi_csi_vcsc_bits_t = 0x00000100;
pub const k_ra8_mipi_csi_vcsc_frdc_mask: ra8_mipi_csi_vcsc_bits_t = 0x00000200;
pub const k_ra8_mipi_csi_vcsc_amlfc_mask: ra8_mipi_csi_vcsc_bits_t = 0x00004000;
pub const k_ra8_mipi_csi_vcsc_aecdc_mask: ra8_mipi_csi_vcsc_bits_t = 0x00008000;
pub const k_ra8_mipi_csi_vcsc_ovfc_mask: ra8_mipi_csi_vcsc_bits_t = 0x00010000;
pub const k_ra8_mipi_csi_vcsc_fsrc_mask: ra8_mipi_csi_vcsc_bits_t = 0x01000000;
pub const k_ra8_mipi_csi_vcsc_ferc_mask: ra8_mipi_csi_vcsc_bits_t = 0x02000000;
pub const k_ra8_mipi_csi_vcsc_lsrc_mask: ra8_mipi_csi_vcsc_bits_t = 0x04000000;
pub const k_ra8_mipi_csi_vcsc_lerc_mask: ra8_mipi_csi_vcsc_bits_t = 0x08000000;
pub const k_ra8_mipi_csi_vcsc_etrc_mask: ra8_mipi_csi_vcsc_bits_t = 0x10000000;
pub const k_ra8_mipi_csi_vcsc_per_vc_mask: ra8_mipi_csi_vcsc_bits_t = 0x1F01037F;

pub const ra8_mipi_csi_vcie_bits_t = u32;
pub const k_ra8_mipi_csi_vcie_mlfe_mask: ra8_mipi_csi_vcie_bits_t = 0x00000001;
pub const k_ra8_mipi_csi_vcie_ecde_mask: ra8_mipi_csi_vcie_bits_t = 0x00000002;
pub const k_ra8_mipi_csi_vcie_crce_mask: ra8_mipi_csi_vcie_bits_t = 0x00000004;
pub const k_ra8_mipi_csi_vcie_idee_mask: ra8_mipi_csi_vcie_bits_t = 0x00000008;
pub const k_ra8_mipi_csi_vcie_wcee_mask: ra8_mipi_csi_vcie_bits_t = 0x00000010;
pub const k_ra8_mipi_csi_vcie_ecce_mask: ra8_mipi_csi_vcie_bits_t = 0x00000020;
pub const k_ra8_mipi_csi_vcie_ecne_mask: ra8_mipi_csi_vcie_bits_t = 0x00000040;
pub const k_ra8_mipi_csi_vcie_frse_mask: ra8_mipi_csi_vcie_bits_t = 0x00000100;
pub const k_ra8_mipi_csi_vcie_frde_mask: ra8_mipi_csi_vcie_bits_t = 0x00000200;
pub const k_ra8_mipi_csi_vcie_ovfe_mask: ra8_mipi_csi_vcie_bits_t = 0x00010000;
pub const k_ra8_mipi_csi_vcie_fsre_mask: ra8_mipi_csi_vcie_bits_t = 0x01000000;
pub const k_ra8_mipi_csi_vcie_fere_mask: ra8_mipi_csi_vcie_bits_t = 0x02000000;
pub const k_ra8_mipi_csi_vcie_lsre_mask: ra8_mipi_csi_vcie_bits_t = 0x04000000;
pub const k_ra8_mipi_csi_vcie_lere_mask: ra8_mipi_csi_vcie_bits_t = 0x08000000;
pub const k_ra8_mipi_csi_vcie_etre_mask: ra8_mipi_csi_vcie_bits_t = 0x10000000;
pub const k_ra8_mipi_csi_vcie_all_mask: ra8_mipi_csi_vcie_bits_t = 0x1F01037F;

pub const ra8_mipi_csi_pmst_bits_t = u32;
pub const k_ra8_mipi_csi_pmst_dsx_mask: ra8_mipi_csi_pmst_bits_t = 0x00000001;
pub const k_ra8_mipi_csi_pmst_dsn_mask: ra8_mipi_csi_pmst_bits_t = 0x00000002;
pub const k_ra8_mipi_csi_pmst_csx_mask: ra8_mipi_csi_pmst_bits_t = 0x00000004;
pub const k_ra8_mipi_csi_pmst_csn_mask: ra8_mipi_csi_pmst_bits_t = 0x00000008;
pub const k_ra8_mipi_csi_pmst_dux_mask: ra8_mipi_csi_pmst_bits_t = 0x00000010;
pub const k_ra8_mipi_csi_pmst_dun_mask: ra8_mipi_csi_pmst_bits_t = 0x00000020;
pub const k_ra8_mipi_csi_pmst_cux_mask: ra8_mipi_csi_pmst_bits_t = 0x00000040;
pub const k_ra8_mipi_csi_pmst_cun_mask: ra8_mipi_csi_pmst_bits_t = 0x00000080;
pub const k_ra8_mipi_csi_pmst_clss_mask: ra8_mipi_csi_pmst_bits_t = 0x00004000;
pub const k_ra8_mipi_csi_pmst_clul_mask: ra8_mipi_csi_pmst_bits_t = 0x00008000;
pub const k_ra8_mipi_csi_pmst_dlss_mask: ra8_mipi_csi_pmst_bits_t = 0x00030000;
pub const k_ra8_mipi_csi_pmst_dlul_mask: ra8_mipi_csi_pmst_bits_t = 0x03000000;
pub const k_ra8_mipi_csi_pmst_w1c_mask: ra8_mipi_csi_pmst_bits_t = 0x000000FF;

pub const ra8_mipi_csi_pmsc_bits_t = u32;
pub const k_ra8_mipi_csi_pmsc_dsxc_mask: ra8_mipi_csi_pmsc_bits_t = 0x00000001;
pub const k_ra8_mipi_csi_pmsc_dsnc_mask: ra8_mipi_csi_pmsc_bits_t = 0x00000002;
pub const k_ra8_mipi_csi_pmsc_csxc_mask: ra8_mipi_csi_pmsc_bits_t = 0x00000004;
pub const k_ra8_mipi_csi_pmsc_csnc_mask: ra8_mipi_csi_pmsc_bits_t = 0x00000008;
pub const k_ra8_mipi_csi_pmsc_duxc_mask: ra8_mipi_csi_pmsc_bits_t = 0x00000010;
pub const k_ra8_mipi_csi_pmsc_dunc_mask: ra8_mipi_csi_pmsc_bits_t = 0x00000020;
pub const k_ra8_mipi_csi_pmsc_cuxc_mask: ra8_mipi_csi_pmsc_bits_t = 0x00000040;
pub const k_ra8_mipi_csi_pmsc_cunc_mask: ra8_mipi_csi_pmsc_bits_t = 0x00000080;
pub const k_ra8_mipi_csi_pmsc_all_mask: ra8_mipi_csi_pmsc_bits_t = 0x000000FF;

pub const ra8_mipi_csi_pmie_bits_t = u32;
pub const k_ra8_mipi_csi_pmie_dsxe_mask: ra8_mipi_csi_pmie_bits_t = 0x00000001;
pub const k_ra8_mipi_csi_pmie_dsne_mask: ra8_mipi_csi_pmie_bits_t = 0x00000002;
pub const k_ra8_mipi_csi_pmie_csxe_mask: ra8_mipi_csi_pmie_bits_t = 0x00000004;
pub const k_ra8_mipi_csi_pmie_csne_mask: ra8_mipi_csi_pmie_bits_t = 0x00000008;
pub const k_ra8_mipi_csi_pmie_duxe_mask: ra8_mipi_csi_pmie_bits_t = 0x00000010;
pub const k_ra8_mipi_csi_pmie_dune_mask: ra8_mipi_csi_pmie_bits_t = 0x00000020;
pub const k_ra8_mipi_csi_pmie_cuxe_mask: ra8_mipi_csi_pmie_bits_t = 0x00000040;
pub const k_ra8_mipi_csi_pmie_cune_mask: ra8_mipi_csi_pmie_bits_t = 0x00000080;
pub const k_ra8_mipi_csi_pmie_all_mask: ra8_mipi_csi_pmie_bits_t = 0x000000FF;

pub const ra8_mipi_csi_gsct_bits_t = u32;
pub const k_ra8_mipi_csi_gsct_shth_mask: ra8_mipi_csi_gsct_bits_t = 0x0000007F;
pub const k_ra8_mipi_csi_gsct_shth_shift: ra8_mipi_csi_gsct_bits_t = 0;
pub const k_ra8_mipi_csi_gsct_gfif_mask: ra8_mipi_csi_gsct_bits_t = 0x00010000;
pub const k_ra8_mipi_csi_gsct_shth_max: ra8_mipi_csi_gsct_bits_t = 0x0F;

pub const ra8_mipi_csi_gsst_bits_t = u32;
pub const k_ra8_mipi_csi_gsst_gne_mask: ra8_mipi_csi_gsst_bits_t = 0x00000001;
pub const k_ra8_mipi_csi_gsst_gth_mask: ra8_mipi_csi_gsst_bits_t = 0x00000002;
pub const k_ra8_mipi_csi_gsst_gov_mask: ra8_mipi_csi_gsst_bits_t = 0x00000010;
pub const k_ra8_mipi_csi_gsst_pnum_mask: ra8_mipi_csi_gsst_bits_t = 0x0000FF00;
pub const k_ra8_mipi_csi_gsst_pnum_shift: ra8_mipi_csi_gsst_bits_t = 8;
pub const k_ra8_mipi_csi_gsst_gcd_mask: ra8_mipi_csi_gsst_bits_t = 0x00010000;
pub const k_ra8_mipi_csi_gsst_strds_mask: ra8_mipi_csi_gsst_bits_t = 0x00020000;

pub const ra8_mipi_csi_gssc_bits_t = u32;
pub const k_ra8_mipi_csi_gssc_govc_mask: ra8_mipi_csi_gssc_bits_t = 0x00000010;

pub const ra8_mipi_csi_gsie_bits_t = u32;
pub const k_ra8_mipi_csi_gsie_gnee_mask: ra8_mipi_csi_gsie_bits_t = 0x00000001;
pub const k_ra8_mipi_csi_gsie_gthe_mask: ra8_mipi_csi_gsie_bits_t = 0x00000002;
pub const k_ra8_mipi_csi_gsie_gove_mask: ra8_mipi_csi_gsie_bits_t = 0x00000010;
pub const k_ra8_mipi_csi_gsie_all_mask: ra8_mipi_csi_gsie_bits_t = 0x00000013;

pub const ra8_mipi_csi_gsht_bits_t = u32;
pub const k_ra8_mipi_csi_gsht_spdt_mask: ra8_mipi_csi_gsht_bits_t = 0x0000FFFF;
pub const k_ra8_mipi_csi_gsht_spdt_shift: ra8_mipi_csi_gsht_bits_t = 0;
pub const k_ra8_mipi_csi_gsht_dtyp_mask: ra8_mipi_csi_gsht_bits_t = 0x003F0000;
pub const k_ra8_mipi_csi_gsht_dtyp_shift: ra8_mipi_csi_gsht_bits_t = 16;
pub const k_ra8_mipi_csi_gsht_spvc_mask: ra8_mipi_csi_gsht_bits_t = 0x0F000000;
pub const k_ra8_mipi_csi_gsht_spvc_shift: ra8_mipi_csi_gsht_bits_t = 24;

pub const ra8_mipi_csi_gsiu_bits_t = u32;
pub const k_ra8_mipi_csi_gsiu_finc_mask: ra8_mipi_csi_gsiu_bits_t = 0x00000001;
pub const k_ra8_mipi_csi_gsiu_gfclr_mask: ra8_mipi_csi_gsiu_bits_t = 0x00000100;
pub const k_ra8_mipi_csi_gsiu_gfen_mask: ra8_mipi_csi_gsiu_bits_t = 0x00010000;

pub inline fn ra8_mipi_csi_reg32(off: ra8_mipi_csi_off_t) *volatile u32 {
    return @ptrFromInt(@as(usize, (glcdc.k_ra8_mipi_csi_base_addr + @as(u16, off))));
}

pub inline fn ra8_mipi_csi_vc_off(base: ra8_mipi_csi_off_t, vc: u8) ra8_mipi_csi_off_t {
    return @intCast(@as(u16, @intCast(base)) + (@as(u16, vc) * @as(u16, @intCast(k_ra8_mipi_csi_vc_stride))));
}

pub inline fn ra8_mipi_csi_dl_off(base: ra8_mipi_csi_off_t, lane: u8) ra8_mipi_csi_off_t {
    return @intCast(@as(u16, @intCast(base)) + (@as(u16, lane) * @as(u16, @intCast(k_ra8_mipi_csi_dl_stride))));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `vin` peripheral register definitions and MMIO accessors.

pub const ra8_vin_addr_t = usize;
pub const k_ra8_vin0_base_addr: ra8_vin_addr_t = 0x40347400;
pub const k_ra8_vin0_ns_base_addr: ra8_vin_addr_t = 0x50347400;

pub const ra8_vin_off_t = u16;
pub const k_ra8_vin_off_mc: ra8_vin_off_t = 0x000;
pub const k_ra8_vin_off_ms: ra8_vin_off_t = 0x004;
pub const k_ra8_vin_off_fc: ra8_vin_off_t = 0x008;
pub const k_ra8_vin_off_slprc: ra8_vin_off_t = 0x00C;
pub const k_ra8_vin_off_elprc: ra8_vin_off_t = 0x010;
pub const k_ra8_vin_off_spprc: ra8_vin_off_t = 0x014;
pub const k_ra8_vin_off_epprc: ra8_vin_off_t = 0x018;
pub const k_ra8_vin_off_csi_ifmd: ra8_vin_off_t = 0x020;
pub const k_ra8_vin_off_csifld: ra8_vin_off_t = 0x024;
pub const k_ra8_vin_off_is: ra8_vin_off_t = 0x02C;
pub const k_ra8_vin_off_mb1: ra8_vin_off_t = 0x030;
pub const k_ra8_vin_off_mb2: ra8_vin_off_t = 0x034;
pub const k_ra8_vin_off_mb3: ra8_vin_off_t = 0x038;
pub const k_ra8_vin_off_lc: ra8_vin_off_t = 0x03C;
pub const k_ra8_vin_off_ie: ra8_vin_off_t = 0x040;
pub const k_ra8_vin_off_ints: ra8_vin_off_t = 0x044;
pub const k_ra8_vin_off_si: ra8_vin_off_t = 0x048;
pub const k_ra8_vin_off_mtcstop: ra8_vin_off_t = 0x054;
pub const k_ra8_vin_off_dmr: ra8_vin_off_t = 0x058;
pub const k_ra8_vin_off_uvaof: ra8_vin_off_t = 0x060;
pub const k_ra8_vin_off_uds_ctrl: ra8_vin_off_t = 0x080;
pub const k_ra8_vin_off_uds_scale: ra8_vin_off_t = 0x084;
pub const k_ra8_vin_off_uds_pass_bwidth: ra8_vin_off_t = 0x090;
pub const k_ra8_vin_off_uds_clip_size: ra8_vin_off_t = 0x0A4;
pub const k_ra8_vin_off_lutp: ra8_vin_off_t = 0x100;
pub const k_ra8_vin_off_lutd: ra8_vin_off_t = 0x104;
pub const k_ra8_vin_off_yccr1: ra8_vin_off_t = 0x228;
pub const k_ra8_vin_off_yccr2: ra8_vin_off_t = 0x22C;
pub const k_ra8_vin_off_yccr3: ra8_vin_off_t = 0x230;
pub const k_ra8_vin_off_cbccr1: ra8_vin_off_t = 0x234;
pub const k_ra8_vin_off_cbccr2: ra8_vin_off_t = 0x238;
pub const k_ra8_vin_off_cbccr3: ra8_vin_off_t = 0x23C;
pub const k_ra8_vin_off_crccr1: ra8_vin_off_t = 0x240;
pub const k_ra8_vin_off_crccr2: ra8_vin_off_t = 0x244;
pub const k_ra8_vin_off_crccr3: ra8_vin_off_t = 0x248;
pub const k_ra8_vin_off_csce1: ra8_vin_off_t = 0x300;
pub const k_ra8_vin_off_csce2: ra8_vin_off_t = 0x304;
pub const k_ra8_vin_off_csce3: ra8_vin_off_t = 0x308;
pub const k_ra8_vin_off_csce4: ra8_vin_off_t = 0x30C;

pub const ra8_vin_mc_mask_t = u32;
pub const k_ra8_vin_mc_me: ra8_vin_mc_mask_t = 0x00000001;
pub const k_ra8_vin_mc_bps: ra8_vin_mc_mask_t = 0x00000002;
pub const k_ra8_vin_mc_im: ra8_vin_mc_mask_t = 0x00000018;
pub const k_ra8_vin_mc_en: ra8_vin_mc_mask_t = 0x00000040;
pub const k_ra8_vin_mc_dc: ra8_vin_mc_mask_t = 0x0000C000;
pub const k_ra8_vin_mc_inf: ra8_vin_mc_mask_t = 0x00070000;
pub const k_ra8_vin_mc_lute: ra8_vin_mc_mask_t = 0x00100000;
pub const k_ra8_vin_mc_st: ra8_vin_mc_mask_t = 0x00400000;
pub const k_ra8_vin_mc_dc2: ra8_vin_mc_mask_t = 0x01000000;
pub const k_ra8_vin_mc_yuv444: ra8_vin_mc_mask_t = 0x02000000;
pub const k_ra8_vin_mc_scle: ra8_vin_mc_mask_t = 0x04000000;
pub const k_ra8_vin_mc_clp: ra8_vin_mc_mask_t = 0x30000000;

pub const ra8_vin_mc_shift_t = u8;
pub const k_ra8_vin_mc_shift_im: ra8_vin_mc_shift_t = 3;
pub const k_ra8_vin_mc_shift_dc: ra8_vin_mc_shift_t = 14;
pub const k_ra8_vin_mc_shift_inf: ra8_vin_mc_shift_t = 16;
pub const k_ra8_vin_mc_shift_clp: ra8_vin_mc_shift_t = 28;

pub const ra8_vin_fc_mask_t = u32;
pub const k_ra8_vin_fc_cc: ra8_vin_fc_mask_t = 0x00000002;

pub const ra8_vin_ms_mask_t = u32;
pub const k_ra8_vin_ms_ca: ra8_vin_ms_mask_t = 0x00000001;
pub const k_ra8_vin_ms_av: ra8_vin_ms_mask_t = 0x00000002;
pub const k_ra8_vin_ms_fs: ra8_vin_ms_mask_t = 0x00000004;
pub const k_ra8_vin_ms_fbs: ra8_vin_ms_mask_t = 0x00000018;
pub const k_ra8_vin_ms_ma: ra8_vin_ms_mask_t = 0x00010000;
pub const k_ra8_vin_ms_fms: ra8_vin_ms_mask_t = 0x00180000;

pub const ra8_vin_ms_shift_t = u8;
pub const k_ra8_vin_ms_shift_fbs: ra8_vin_ms_shift_t = 3;
pub const k_ra8_vin_ms_shift_fms: ra8_vin_ms_shift_t = 19;

pub const ra8_vin_ms_fbs_t = u8;
pub const k_ra8_vin_fbs_mb1: ra8_vin_ms_fbs_t = 0;
pub const k_ra8_vin_fbs_mb2: ra8_vin_ms_fbs_t = 1;
pub const k_ra8_vin_fbs_mb3: ra8_vin_ms_fbs_t = 2;
pub const k_ra8_vin_fbs_invalid: ra8_vin_ms_fbs_t = 3;

pub const ra8_vin_int_mask_t = u32;
pub const k_ra8_vin_int_fos: ra8_vin_int_mask_t = 0x00000001;
pub const k_ra8_vin_int_eof: ra8_vin_int_mask_t = 0x00000002;
pub const k_ra8_vin_int_scanline: ra8_vin_int_mask_t = 0x00000004;
pub const k_ra8_vin_int_field: ra8_vin_int_mask_t = 0x00000010;
pub const k_ra8_vin_int_fme: ra8_vin_int_mask_t = 0x00000020;
pub const k_ra8_vin_int_prcliph: ra8_vin_int_mask_t = 0x00000100;
pub const k_ra8_vin_int_prclipv: ra8_vin_int_mask_t = 0x00000200;
pub const k_ra8_vin_int_resp_ovf: ra8_vin_int_mask_t = 0x00004000;
pub const k_ra8_vin_int_axi_err: ra8_vin_int_mask_t = 0x00008000;
pub const k_ra8_vin_int_vsync_d: ra8_vin_int_mask_t = 0x00010000;
pub const k_ra8_vin_int_vsync_a: ra8_vin_int_mask_t = 0x00020000;
pub const k_ra8_vin_int_field2: ra8_vin_int_mask_t = 0x80000000;

pub const ra8_vin_int_w1c_mask_t = u32;
pub const k_ra8_vin_int_w1c_mask: ra8_vin_int_w1c_mask_t = 0x80008001;

pub const ra8_vin_int_all_mask_t = u32;
pub const k_ra8_vin_int_all_mask: ra8_vin_int_all_mask_t = 0x8003C737;

pub const ra8_vin_mtcstop_mask_t = u32;
pub const k_ra8_vin_mtcstop_req: ra8_vin_mtcstop_mask_t = 0x00000001;
pub const k_ra8_vin_mtcstop_ack: ra8_vin_mtcstop_mask_t = 0x00000002;
pub const k_ra8_vin_mtcstop_outstand: ra8_vin_mtcstop_mask_t = 0x003F0000;

pub const ra8_vin_mtcstop_shift_t = u8;
pub const k_ra8_vin_mtcstop_shift_outstand: ra8_vin_mtcstop_shift_t = 16;

pub const ra8_vin_dmr_mask_t = u32;
pub const k_ra8_vin_dmr_dtmd: ra8_vin_dmr_mask_t = 0x00000003;
pub const k_ra8_vin_dmr_abit: ra8_vin_dmr_mask_t = 0x00000004;
pub const k_ra8_vin_dmr_bpsm: ra8_vin_dmr_mask_t = 0x00000010;
pub const k_ra8_vin_dmr_exrgb: ra8_vin_dmr_mask_t = 0x00000100;
pub const k_ra8_vin_dmr_yc_thr: ra8_vin_dmr_mask_t = 0x00000800;
pub const k_ra8_vin_dmr_ymode: ra8_vin_dmr_mask_t = 0x00007000;
pub const k_ra8_vin_dmr_a8bit: ra8_vin_dmr_mask_t = 0xFF000000;

pub const ra8_vin_dmr_shift_t = u8;
pub const k_ra8_vin_dmr_shift_dtmd: ra8_vin_dmr_shift_t = 0;
pub const k_ra8_vin_dmr_shift_ymode: ra8_vin_dmr_shift_t = 12;
pub const k_ra8_vin_dmr_shift_a8bit: ra8_vin_dmr_shift_t = 24;

pub const ra8_vin_csi_ifmd_mask_t = u32;
pub const k_ra8_vin_csi_ifmd_vc_sel: ra8_vin_csi_ifmd_mask_t = 0x0000000F;
pub const k_ra8_vin_csi_ifmd_dt: ra8_vin_csi_ifmd_mask_t = 0x00003F00;
pub const k_ra8_vin_csi_ifmd_des0: ra8_vin_csi_ifmd_mask_t = 0x02000000;

pub const ra8_vin_csi_ifmd_shift_t = u8;
pub const k_ra8_vin_csi_ifmd_shift_vc_sel: ra8_vin_csi_ifmd_shift_t = 0;
pub const k_ra8_vin_csi_ifmd_shift_dt: ra8_vin_csi_ifmd_shift_t = 8;

pub const ra8_vin_csifld_mask_t = u32;
pub const k_ra8_vin_csifld_fld_en: ra8_vin_csifld_mask_t = 0x00000001;
pub const k_ra8_vin_csifld_fld_sel: ra8_vin_csifld_mask_t = 0x00000030;
pub const k_ra8_vin_csifld_fld_num: ra8_vin_csifld_mask_t = 0x00010000;

pub const ra8_vin_csifld_shift_t = u8;
pub const k_ra8_vin_csifld_shift_fld_sel: ra8_vin_csifld_shift_t = 4;

pub const ra8_vin_field_mask_t = u32;
pub const k_ra8_vin_preclip_mask: ra8_vin_field_mask_t = 0x00000FFF;

pub const ra8_vin_is_mask_t = u32;
pub const k_ra8_vin_is_mask: ra8_vin_is_mask_t = 0x00001FFF;

pub const ra8_vin_lc_mask_t = u32;
pub const k_ra8_vin_lc_mask: ra8_vin_lc_mask_t = 0x00000FFF;

pub const ra8_vin_si_mask_t = u32;
pub const k_ra8_vin_si_mask: ra8_vin_si_mask_t = 0x00000FFF;

pub const ra8_vin_mb_addr_mask_t = u32;
pub const k_ra8_vin_mb_addr_mask: ra8_vin_mb_addr_mask_t = 0xFFFFFF80;
pub const k_ra8_vin_mb_align_mask: ra8_vin_mb_addr_mask_t = 0x0000007F;

pub const ra8_vin_uvaof_mask_t = u32;
pub const k_ra8_vin_uvaof_mask: ra8_vin_uvaof_mask_t = 0xFFFFFF80;

pub const ra8_vin_uds_ctrl_mask_t = u32;
pub const k_ra8_vin_uds_ctrl_ne_bcb: ra8_vin_uds_ctrl_mask_t = 0x00010000;
pub const k_ra8_vin_uds_ctrl_ne_gy: ra8_vin_uds_ctrl_mask_t = 0x00020000;
pub const k_ra8_vin_uds_ctrl_ne_rcr: ra8_vin_uds_ctrl_mask_t = 0x00040000;
pub const k_ra8_vin_uds_ctrl_bc: ra8_vin_uds_ctrl_mask_t = 0x00100000;
pub const k_ra8_vin_uds_ctrl_bladv: ra8_vin_uds_ctrl_mask_t = 0x10000000;
pub const k_ra8_vin_uds_ctrl_amd: ra8_vin_uds_ctrl_mask_t = 0x40000000;

pub const ra8_vin_uds_scale_mask_t = u32;
pub const k_ra8_vin_uds_scale_vfrac: ra8_vin_uds_scale_mask_t = 0x00000FFF;
pub const k_ra8_vin_uds_scale_vmant: ra8_vin_uds_scale_mask_t = 0x0000F000;
pub const k_ra8_vin_uds_scale_hfrac: ra8_vin_uds_scale_mask_t = 0x0FFF0000;
pub const k_ra8_vin_uds_scale_hmant: ra8_vin_uds_scale_mask_t = 0xF0000000;

pub const ra8_vin_uds_scale_shift_t = u8;
pub const k_ra8_vin_uds_scale_shift_vfrac: ra8_vin_uds_scale_shift_t = 0;
pub const k_ra8_vin_uds_scale_shift_vmant: ra8_vin_uds_scale_shift_t = 12;
pub const k_ra8_vin_uds_scale_shift_hfrac: ra8_vin_uds_scale_shift_t = 16;
pub const k_ra8_vin_uds_scale_shift_hmant: ra8_vin_uds_scale_shift_t = 28;

pub const ra8_vin_uds_bwidth_mask_t = u32;
pub const k_ra8_vin_uds_bwidth_v: ra8_vin_uds_bwidth_mask_t = 0x0000007F;
pub const k_ra8_vin_uds_bwidth_h: ra8_vin_uds_bwidth_mask_t = 0x007F0000;

pub const ra8_vin_uds_bwidth_shift_t = u8;
pub const k_ra8_vin_uds_bwidth_shift_v: ra8_vin_uds_bwidth_shift_t = 0;
pub const k_ra8_vin_uds_bwidth_shift_h: ra8_vin_uds_bwidth_shift_t = 16;

pub const ra8_vin_uds_clip_size_mask_t = u32;
pub const k_ra8_vin_uds_clip_v: ra8_vin_uds_clip_size_mask_t = 0x00000FFF;
pub const k_ra8_vin_uds_clip_h: ra8_vin_uds_clip_size_mask_t = 0x0FFF0000;

pub const ra8_vin_uds_clip_shift_t = u8;
pub const k_ra8_vin_uds_clip_shift_v: ra8_vin_uds_clip_shift_t = 0;
pub const k_ra8_vin_uds_clip_shift_h: ra8_vin_uds_clip_shift_t = 16;

pub const ra8_vin_lutp_mask_t = u32;
pub const k_ra8_vin_lutp_ltcrpr: ra8_vin_lutp_mask_t = 0x000003FF;
pub const k_ra8_vin_lutp_ltcbpr: ra8_vin_lutp_mask_t = 0x000FFC00;
pub const k_ra8_vin_lutp_ltypr: ra8_vin_lutp_mask_t = 0x3FF00000;

pub const ra8_vin_lutp_shift_t = u8;
pub const k_ra8_vin_lutp_shift_ltcrpr: ra8_vin_lutp_shift_t = 0;
pub const k_ra8_vin_lutp_shift_ltcbpr: ra8_vin_lutp_shift_t = 10;
pub const k_ra8_vin_lutp_shift_ltypr: ra8_vin_lutp_shift_t = 20;

pub const ra8_vin_lutd_mask_t = u32;
pub const k_ra8_vin_lutd_ltcrdt: ra8_vin_lutd_mask_t = 0x000000FF;
pub const k_ra8_vin_lutd_ltcbdt: ra8_vin_lutd_mask_t = 0x0000FF00;
pub const k_ra8_vin_lutd_ltydt: ra8_vin_lutd_mask_t = 0x00FF0000;

pub const ra8_vin_lutd_shift_t = u8;
pub const k_ra8_vin_lutd_shift_ltcrdt: ra8_vin_lutd_shift_t = 0;
pub const k_ra8_vin_lutd_shift_ltcbdt: ra8_vin_lutd_shift_t = 8;
pub const k_ra8_vin_lutd_shift_ltydt: ra8_vin_lutd_shift_t = 16;

pub const ra8_vin_yccr_mask_t = u32;
pub const k_ra8_vin_yc1_rp: ra8_vin_yccr_mask_t = 0x00001FFF;
pub const k_ra8_vin_yc2_gp: ra8_vin_yccr_mask_t = 0x00001FFF;
pub const k_ra8_vin_yc2_bp: ra8_vin_yccr_mask_t = 0x1FFF0000;
pub const k_ra8_vin_yc3_ap: ra8_vin_yccr_mask_t = 0x00000FFF;
pub const k_ra8_vin_yc3_hen: ra8_vin_yccr_mask_t = 0x00800000;
pub const k_ra8_vin_yc3_sft: ra8_vin_yccr_mask_t = 0x1F000000;

pub const ra8_vin_yccr_shift_t = u8;
pub const k_ra8_vin_yccr_shift_rp: ra8_vin_yccr_shift_t = 0;
pub const k_ra8_vin_yccr_shift_gp: ra8_vin_yccr_shift_t = 0;
pub const k_ra8_vin_yccr_shift_bp: ra8_vin_yccr_shift_t = 16;
pub const k_ra8_vin_yccr_shift_ap: ra8_vin_yccr_shift_t = 0;
pub const k_ra8_vin_yccr_shift_sft: ra8_vin_yccr_shift_t = 24;

pub const ra8_vin_csce1_mask_t = u32;
pub const k_ra8_vin_csce1_ymul2: ra8_vin_csce1_mask_t = 0x00003FFF;
pub const k_ra8_vin_csce1_round: ra8_vin_csce1_mask_t = 0x00010000;

pub const ra8_vin_csce2_mask_t = u32;
pub const k_ra8_vin_csce2_csub2: ra8_vin_csce2_mask_t = 0x00000FFF;
pub const k_ra8_vin_csce2_ysub2: ra8_vin_csce2_mask_t = 0x0FFF0000;

pub const ra8_vin_csce2_shift_t = u8;
pub const k_ra8_vin_csce2_shift_ysub2: ra8_vin_csce2_shift_t = 16;

pub const ra8_vin_csce34_mask_t = u32;
pub const k_ra8_vin_csce_mul_lo: ra8_vin_csce34_mask_t = 0x00003FFF;
pub const k_ra8_vin_csce_mul_hi: ra8_vin_csce34_mask_t = 0x3FFF0000;

pub const ra8_vin_csce_shift_t = u8;
pub const k_ra8_vin_csce_shift_mul_hi: ra8_vin_csce_shift_t = 16;

pub const ra8_vin_lut_t = u16;
pub const k_ra8_vin_lut_entries: ra8_vin_lut_t = 256;

pub const ra8_vin_st_settle_t = u8;
pub const k_ra8_vin_st_settle_reads: ra8_vin_st_settle_t = 10;

pub const ra8_vin_stop_drain_t = u16;
pub const k_ra8_vin_stop_drain_max: ra8_vin_stop_drain_t = 1024;

pub const ra8_vin_im_value_t = u8;
pub const k_ra8_vin_im_odd_only: ra8_vin_im_value_t = 0;
pub const k_ra8_vin_im_odd_even: ra8_vin_im_value_t = 1;
pub const k_ra8_vin_im_even_only: ra8_vin_im_value_t = 2;

pub const ra8_vin_dc_value_t = u8;
pub const k_ra8_vin_dc_addition: ra8_vin_dc_value_t = 0;
pub const k_ra8_vin_dc_ordered_1: ra8_vin_dc_value_t = 1;
pub const k_ra8_vin_dc_ordered_2: ra8_vin_dc_value_t = 2;

pub const ra8_vin_clp_value_t = u8;
pub const k_ra8_vin_clp_default: ra8_vin_clp_value_t = 0;
pub const k_ra8_vin_clp_nibble: ra8_vin_clp_value_t = 1;
pub const k_ra8_vin_clp_disabled: ra8_vin_clp_value_t = 3;

pub const ra8_vin_dtmd_value_t = u8;
pub const k_ra8_vin_dtmd_none: ra8_vin_dtmd_value_t = 0;
pub const k_ra8_vin_dtmd_rgb_to_argb: ra8_vin_dtmd_value_t = 1;
pub const k_ra8_vin_dtmd_yc_separated: ra8_vin_dtmd_value_t = 2;

pub const ra8_vin_ymode_value_t = u8;
pub const k_ra8_vin_ymode_y_cbcr: ra8_vin_ymode_value_t = 0;
pub const k_ra8_vin_ymode_y_only: ra8_vin_ymode_value_t = 1;
pub const k_ra8_vin_ymode_y10_cbcr: ra8_vin_ymode_value_t = 2;
pub const k_ra8_vin_ymode_y10_only: ra8_vin_ymode_value_t = 3;

pub const ra8_vin_yuv444_value_t = u8;
pub const k_ra8_vin_yuv444_data_extend: ra8_vin_yuv444_value_t = 0;
pub const k_ra8_vin_yuv444_interpolate: ra8_vin_yuv444_value_t = 1;

pub const ra8_vin_uds_interp_value_t = u8;
pub const k_ra8_vin_uds_bilinear: ra8_vin_uds_interp_value_t = 0;
pub const k_ra8_vin_uds_nearest: ra8_vin_uds_interp_value_t = 1;

pub const ra8_vin_csi_dt_value_t = u8;
pub const k_ra8_vin_csi_dt_yuv422_8: ra8_vin_csi_dt_value_t = 0x1E;
pub const k_ra8_vin_csi_dt_yuv422_10: ra8_vin_csi_dt_value_t = 0x1F;
pub const k_ra8_vin_csi_dt_rgb888: ra8_vin_csi_dt_value_t = 0x24;
pub const k_ra8_vin_csi_dt_raw8: ra8_vin_csi_dt_value_t = 0x2A;

pub const ra8_vin_field_polarity_t = u8;
pub const k_ra8_vin_field_even_is_zero: ra8_vin_field_polarity_t = 0;
pub const k_ra8_vin_field_even_is_one: ra8_vin_field_polarity_t = 1;

pub const ra8_vin_lut_geometry_t = u16;
pub const k_ra8_vin_lut_max_pointer: ra8_vin_lut_geometry_t = 0x3FF;
pub const k_ra8_vin_lut_max_byte: ra8_vin_lut_geometry_t = 0xFF;

pub const ra8_vin_uds_scale_geometry_t = u16;
pub const k_ra8_vin_uds_max_mant: ra8_vin_uds_scale_geometry_t = 0xF;
pub const k_ra8_vin_uds_max_frac: ra8_vin_uds_scale_geometry_t = 0xFFF;
pub const k_ra8_vin_uds_max_clip: ra8_vin_uds_scale_geometry_t = 0xFFF;
pub const k_ra8_vin_uds_max_bw: ra8_vin_uds_scale_geometry_t = 0x7F;

pub const ra8_vin_yccr_init_t = u32;
pub const k_ra8_vin_yccr_y_setting1_init: ra8_vin_yccr_init_t = 0x00000000;
pub const k_ra8_vin_yccr_y_setting2_init: ra8_vin_yccr_init_t = 0x00000000;
pub const k_ra8_vin_yccr_y_setting3_init: ra8_vin_yccr_init_t = 0x00800000;
pub const k_ra8_vin_csce1_init: ra8_vin_yccr_init_t = 0x0001129F;
pub const k_ra8_vin_csce2_init: ra8_vin_yccr_init_t = 0x01000800;

pub inline fn ra8_vin_reg32(off: ra8_vin_off_t) *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_vin0_base_addr + @as(u16, off))));
}

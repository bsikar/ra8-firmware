//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `vin` peripheral register definitions and MMIO accessors.

pub const Ra8VinAddr = usize;
pub const k_ra8_vin0_base_addr: Ra8VinAddr = 0x40347400;
pub const k_ra8_vin0_ns_base_addr: Ra8VinAddr = 0x50347400;

pub const Ra8VinOff = u16;
pub const k_ra8_vin_off_mc: Ra8VinOff = 0x000;
pub const k_ra8_vin_off_ms: Ra8VinOff = 0x004;
pub const k_ra8_vin_off_fc: Ra8VinOff = 0x008;
pub const k_ra8_vin_off_slprc: Ra8VinOff = 0x00C;
pub const k_ra8_vin_off_elprc: Ra8VinOff = 0x010;
pub const k_ra8_vin_off_spprc: Ra8VinOff = 0x014;
pub const k_ra8_vin_off_epprc: Ra8VinOff = 0x018;
pub const k_ra8_vin_off_csi_ifmd: Ra8VinOff = 0x020;
pub const k_ra8_vin_off_csifld: Ra8VinOff = 0x024;
pub const k_ra8_vin_off_is: Ra8VinOff = 0x02C;
pub const k_ra8_vin_off_mb1: Ra8VinOff = 0x030;
pub const k_ra8_vin_off_mb2: Ra8VinOff = 0x034;
pub const k_ra8_vin_off_mb3: Ra8VinOff = 0x038;
pub const k_ra8_vin_off_lc: Ra8VinOff = 0x03C;
pub const k_ra8_vin_off_ie: Ra8VinOff = 0x040;
pub const k_ra8_vin_off_ints: Ra8VinOff = 0x044;
pub const k_ra8_vin_off_si: Ra8VinOff = 0x048;
pub const k_ra8_vin_off_mtcstop: Ra8VinOff = 0x054;
pub const k_ra8_vin_off_dmr: Ra8VinOff = 0x058;
pub const k_ra8_vin_off_uvaof: Ra8VinOff = 0x060;
pub const k_ra8_vin_off_uds_ctrl: Ra8VinOff = 0x080;
pub const k_ra8_vin_off_uds_scale: Ra8VinOff = 0x084;
pub const k_ra8_vin_off_uds_pass_bwidth: Ra8VinOff = 0x090;
pub const k_ra8_vin_off_uds_clip_size: Ra8VinOff = 0x0A4;
pub const k_ra8_vin_off_lutp: Ra8VinOff = 0x100;
pub const k_ra8_vin_off_lutd: Ra8VinOff = 0x104;
pub const k_ra8_vin_off_yccr1: Ra8VinOff = 0x228;
pub const k_ra8_vin_off_yccr2: Ra8VinOff = 0x22C;
pub const k_ra8_vin_off_yccr3: Ra8VinOff = 0x230;
pub const k_ra8_vin_off_cbccr1: Ra8VinOff = 0x234;
pub const k_ra8_vin_off_cbccr2: Ra8VinOff = 0x238;
pub const k_ra8_vin_off_cbccr3: Ra8VinOff = 0x23C;
pub const k_ra8_vin_off_crccr1: Ra8VinOff = 0x240;
pub const k_ra8_vin_off_crccr2: Ra8VinOff = 0x244;
pub const k_ra8_vin_off_crccr3: Ra8VinOff = 0x248;
pub const k_ra8_vin_off_csce1: Ra8VinOff = 0x300;
pub const k_ra8_vin_off_csce2: Ra8VinOff = 0x304;
pub const k_ra8_vin_off_csce3: Ra8VinOff = 0x308;
pub const k_ra8_vin_off_csce4: Ra8VinOff = 0x30C;

pub const Ra8VinMcMask = u32;
pub const k_ra8_vin_mc_me: Ra8VinMcMask = 0x00000001;
pub const k_ra8_vin_mc_bps: Ra8VinMcMask = 0x00000002;
pub const k_ra8_vin_mc_im: Ra8VinMcMask = 0x00000018;
pub const k_ra8_vin_mc_en: Ra8VinMcMask = 0x00000040;
pub const k_ra8_vin_mc_dc: Ra8VinMcMask = 0x0000C000;
pub const k_ra8_vin_mc_inf: Ra8VinMcMask = 0x00070000;
pub const k_ra8_vin_mc_lute: Ra8VinMcMask = 0x00100000;
pub const k_ra8_vin_mc_st: Ra8VinMcMask = 0x00400000;
pub const k_ra8_vin_mc_dc2: Ra8VinMcMask = 0x01000000;
pub const k_ra8_vin_mc_yuv444: Ra8VinMcMask = 0x02000000;
pub const k_ra8_vin_mc_scle: Ra8VinMcMask = 0x04000000;
pub const k_ra8_vin_mc_clp: Ra8VinMcMask = 0x30000000;

pub const Ra8VinMcShift = u8;
pub const k_ra8_vin_mc_shift_im: Ra8VinMcShift = 3;
pub const k_ra8_vin_mc_shift_dc: Ra8VinMcShift = 14;
pub const k_ra8_vin_mc_shift_inf: Ra8VinMcShift = 16;
pub const k_ra8_vin_mc_shift_clp: Ra8VinMcShift = 28;

pub const Ra8VinFcMask = u32;
pub const k_ra8_vin_fc_cc: Ra8VinFcMask = 0x00000002;

pub const Ra8VinMsMask = u32;
pub const k_ra8_vin_ms_ca: Ra8VinMsMask = 0x00000001;
pub const k_ra8_vin_ms_av: Ra8VinMsMask = 0x00000002;
pub const k_ra8_vin_ms_fs: Ra8VinMsMask = 0x00000004;
pub const k_ra8_vin_ms_fbs: Ra8VinMsMask = 0x00000018;
pub const k_ra8_vin_ms_ma: Ra8VinMsMask = 0x00010000;
pub const k_ra8_vin_ms_fms: Ra8VinMsMask = 0x00180000;

pub const Ra8VinMsShift = u8;
pub const k_ra8_vin_ms_shift_fbs: Ra8VinMsShift = 3;
pub const k_ra8_vin_ms_shift_fms: Ra8VinMsShift = 19;

pub const Ra8VinMsFbs = u8;
pub const k_ra8_vin_fbs_mb1: Ra8VinMsFbs = 0;
pub const k_ra8_vin_fbs_mb2: Ra8VinMsFbs = 1;
pub const k_ra8_vin_fbs_mb3: Ra8VinMsFbs = 2;
pub const k_ra8_vin_fbs_invalid: Ra8VinMsFbs = 3;

pub const Ra8VinIntMask = u32;
pub const k_ra8_vin_int_fos: Ra8VinIntMask = 0x00000001;
pub const k_ra8_vin_int_eof: Ra8VinIntMask = 0x00000002;
pub const k_ra8_vin_int_scanline: Ra8VinIntMask = 0x00000004;
pub const k_ra8_vin_int_field: Ra8VinIntMask = 0x00000010;
pub const k_ra8_vin_int_fme: Ra8VinIntMask = 0x00000020;
pub const k_ra8_vin_int_prcliph: Ra8VinIntMask = 0x00000100;
pub const k_ra8_vin_int_prclipv: Ra8VinIntMask = 0x00000200;
pub const k_ra8_vin_int_resp_ovf: Ra8VinIntMask = 0x00004000;
pub const k_ra8_vin_int_axi_err: Ra8VinIntMask = 0x00008000;
pub const k_ra8_vin_int_vsync_d: Ra8VinIntMask = 0x00010000;
pub const k_ra8_vin_int_vsync_a: Ra8VinIntMask = 0x00020000;
pub const k_ra8_vin_int_field2: Ra8VinIntMask = 0x80000000;

pub const Ra8VinIntW1cMask = u32;
pub const k_ra8_vin_int_w1c_mask: Ra8VinIntW1cMask = 0x80008001;

pub const Ra8VinIntAllMask = u32;
pub const k_ra8_vin_int_all_mask: Ra8VinIntAllMask = 0x8003C737;

pub const Ra8VinMtcstopMask = u32;
pub const k_ra8_vin_mtcstop_req: Ra8VinMtcstopMask = 0x00000001;
pub const k_ra8_vin_mtcstop_ack: Ra8VinMtcstopMask = 0x00000002;
pub const k_ra8_vin_mtcstop_outstand: Ra8VinMtcstopMask = 0x003F0000;

pub const Ra8VinMtcstopShift = u8;
pub const k_ra8_vin_mtcstop_shift_outstand: Ra8VinMtcstopShift = 16;

pub const Ra8VinDmrMask = u32;
pub const k_ra8_vin_dmr_dtmd: Ra8VinDmrMask = 0x00000003;
pub const k_ra8_vin_dmr_abit: Ra8VinDmrMask = 0x00000004;
pub const k_ra8_vin_dmr_bpsm: Ra8VinDmrMask = 0x00000010;
pub const k_ra8_vin_dmr_exrgb: Ra8VinDmrMask = 0x00000100;
pub const k_ra8_vin_dmr_yc_thr: Ra8VinDmrMask = 0x00000800;
pub const k_ra8_vin_dmr_ymode: Ra8VinDmrMask = 0x00007000;
pub const k_ra8_vin_dmr_a8bit: Ra8VinDmrMask = 0xFF000000;

pub const Ra8VinDmrShift = u8;
pub const k_ra8_vin_dmr_shift_dtmd: Ra8VinDmrShift = 0;
pub const k_ra8_vin_dmr_shift_ymode: Ra8VinDmrShift = 12;
pub const k_ra8_vin_dmr_shift_a8bit: Ra8VinDmrShift = 24;

pub const Ra8VinCsiIfmdMask = u32;
pub const k_ra8_vin_csi_ifmd_vc_sel: Ra8VinCsiIfmdMask = 0x0000000F;
pub const k_ra8_vin_csi_ifmd_dt: Ra8VinCsiIfmdMask = 0x00003F00;
pub const k_ra8_vin_csi_ifmd_des0: Ra8VinCsiIfmdMask = 0x02000000;

pub const Ra8VinCsiIfmdShift = u8;
pub const k_ra8_vin_csi_ifmd_shift_vc_sel: Ra8VinCsiIfmdShift = 0;
pub const k_ra8_vin_csi_ifmd_shift_dt: Ra8VinCsiIfmdShift = 8;

pub const Ra8VinCsifldMask = u32;
pub const k_ra8_vin_csifld_fld_en: Ra8VinCsifldMask = 0x00000001;
pub const k_ra8_vin_csifld_fld_sel: Ra8VinCsifldMask = 0x00000030;
pub const k_ra8_vin_csifld_fld_num: Ra8VinCsifldMask = 0x00010000;

pub const Ra8VinCsifldShift = u8;
pub const k_ra8_vin_csifld_shift_fld_sel: Ra8VinCsifldShift = 4;

pub const Ra8VinFieldMask = u32;
pub const k_ra8_vin_preclip_mask: Ra8VinFieldMask = 0x00000FFF;

pub const Ra8VinIsMask = u32;
pub const k_ra8_vin_is_mask: Ra8VinIsMask = 0x00001FFF;

pub const Ra8VinLcMask = u32;
pub const k_ra8_vin_lc_mask: Ra8VinLcMask = 0x00000FFF;

pub const Ra8VinSiMask = u32;
pub const k_ra8_vin_si_mask: Ra8VinSiMask = 0x00000FFF;

pub const Ra8VinMbAddrMask = u32;
pub const k_ra8_vin_mb_addr_mask: Ra8VinMbAddrMask = 0xFFFFFF80;
pub const k_ra8_vin_mb_align_mask: Ra8VinMbAddrMask = 0x0000007F;

pub const Ra8VinUvaofMask = u32;
pub const k_ra8_vin_uvaof_mask: Ra8VinUvaofMask = 0xFFFFFF80;

pub const Ra8VinUdsCtrlMask = u32;
pub const k_ra8_vin_uds_ctrl_ne_bcb: Ra8VinUdsCtrlMask = 0x00010000;
pub const k_ra8_vin_uds_ctrl_ne_gy: Ra8VinUdsCtrlMask = 0x00020000;
pub const k_ra8_vin_uds_ctrl_ne_rcr: Ra8VinUdsCtrlMask = 0x00040000;
pub const k_ra8_vin_uds_ctrl_bc: Ra8VinUdsCtrlMask = 0x00100000;
pub const k_ra8_vin_uds_ctrl_bladv: Ra8VinUdsCtrlMask = 0x10000000;
pub const k_ra8_vin_uds_ctrl_amd: Ra8VinUdsCtrlMask = 0x40000000;

pub const Ra8VinUdsScaleMask = u32;
pub const k_ra8_vin_uds_scale_vfrac: Ra8VinUdsScaleMask = 0x00000FFF;
pub const k_ra8_vin_uds_scale_vmant: Ra8VinUdsScaleMask = 0x0000F000;
pub const k_ra8_vin_uds_scale_hfrac: Ra8VinUdsScaleMask = 0x0FFF0000;
pub const k_ra8_vin_uds_scale_hmant: Ra8VinUdsScaleMask = 0xF0000000;

pub const Ra8VinUdsScaleShift = u8;
pub const k_ra8_vin_uds_scale_shift_vfrac: Ra8VinUdsScaleShift = 0;
pub const k_ra8_vin_uds_scale_shift_vmant: Ra8VinUdsScaleShift = 12;
pub const k_ra8_vin_uds_scale_shift_hfrac: Ra8VinUdsScaleShift = 16;
pub const k_ra8_vin_uds_scale_shift_hmant: Ra8VinUdsScaleShift = 28;

pub const Ra8VinUdsBwidthMask = u32;
pub const k_ra8_vin_uds_bwidth_v: Ra8VinUdsBwidthMask = 0x0000007F;
pub const k_ra8_vin_uds_bwidth_h: Ra8VinUdsBwidthMask = 0x007F0000;

pub const Ra8VinUdsBwidthShift = u8;
pub const k_ra8_vin_uds_bwidth_shift_v: Ra8VinUdsBwidthShift = 0;
pub const k_ra8_vin_uds_bwidth_shift_h: Ra8VinUdsBwidthShift = 16;

pub const Ra8VinUdsClipSizeMask = u32;
pub const k_ra8_vin_uds_clip_v: Ra8VinUdsClipSizeMask = 0x00000FFF;
pub const k_ra8_vin_uds_clip_h: Ra8VinUdsClipSizeMask = 0x0FFF0000;

pub const Ra8VinUdsClipShift = u8;
pub const k_ra8_vin_uds_clip_shift_v: Ra8VinUdsClipShift = 0;
pub const k_ra8_vin_uds_clip_shift_h: Ra8VinUdsClipShift = 16;

pub const Ra8VinLutpMask = u32;
pub const k_ra8_vin_lutp_ltcrpr: Ra8VinLutpMask = 0x000003FF;
pub const k_ra8_vin_lutp_ltcbpr: Ra8VinLutpMask = 0x000FFC00;
pub const k_ra8_vin_lutp_ltypr: Ra8VinLutpMask = 0x3FF00000;

pub const Ra8VinLutpShift = u8;
pub const k_ra8_vin_lutp_shift_ltcrpr: Ra8VinLutpShift = 0;
pub const k_ra8_vin_lutp_shift_ltcbpr: Ra8VinLutpShift = 10;
pub const k_ra8_vin_lutp_shift_ltypr: Ra8VinLutpShift = 20;

pub const Ra8VinLutdMask = u32;
pub const k_ra8_vin_lutd_ltcrdt: Ra8VinLutdMask = 0x000000FF;
pub const k_ra8_vin_lutd_ltcbdt: Ra8VinLutdMask = 0x0000FF00;
pub const k_ra8_vin_lutd_ltydt: Ra8VinLutdMask = 0x00FF0000;

pub const Ra8VinLutdShift = u8;
pub const k_ra8_vin_lutd_shift_ltcrdt: Ra8VinLutdShift = 0;
pub const k_ra8_vin_lutd_shift_ltcbdt: Ra8VinLutdShift = 8;
pub const k_ra8_vin_lutd_shift_ltydt: Ra8VinLutdShift = 16;

pub const Ra8VinYccrMask = u32;
pub const k_ra8_vin_yc1_rp: Ra8VinYccrMask = 0x00001FFF;
pub const k_ra8_vin_yc2_gp: Ra8VinYccrMask = 0x00001FFF;
pub const k_ra8_vin_yc2_bp: Ra8VinYccrMask = 0x1FFF0000;
pub const k_ra8_vin_yc3_ap: Ra8VinYccrMask = 0x00000FFF;
pub const k_ra8_vin_yc3_hen: Ra8VinYccrMask = 0x00800000;
pub const k_ra8_vin_yc3_sft: Ra8VinYccrMask = 0x1F000000;

pub const Ra8VinYccrShift = u8;
pub const k_ra8_vin_yccr_shift_rp: Ra8VinYccrShift = 0;
pub const k_ra8_vin_yccr_shift_gp: Ra8VinYccrShift = 0;
pub const k_ra8_vin_yccr_shift_bp: Ra8VinYccrShift = 16;
pub const k_ra8_vin_yccr_shift_ap: Ra8VinYccrShift = 0;
pub const k_ra8_vin_yccr_shift_sft: Ra8VinYccrShift = 24;

pub const Ra8VinCsce1Mask = u32;
pub const k_ra8_vin_csce1_ymul2: Ra8VinCsce1Mask = 0x00003FFF;
pub const k_ra8_vin_csce1_round: Ra8VinCsce1Mask = 0x00010000;

pub const Ra8VinCsce2Mask = u32;
pub const k_ra8_vin_csce2_csub2: Ra8VinCsce2Mask = 0x00000FFF;
pub const k_ra8_vin_csce2_ysub2: Ra8VinCsce2Mask = 0x0FFF0000;

pub const Ra8VinCsce2Shift = u8;
pub const k_ra8_vin_csce2_shift_ysub2: Ra8VinCsce2Shift = 16;

pub const Ra8VinCsce34Mask = u32;
pub const k_ra8_vin_csce_mul_lo: Ra8VinCsce34Mask = 0x00003FFF;
pub const k_ra8_vin_csce_mul_hi: Ra8VinCsce34Mask = 0x3FFF0000;

pub const Ra8VinCsceShift = u8;
pub const k_ra8_vin_csce_shift_mul_hi: Ra8VinCsceShift = 16;

pub const Ra8VinLut = u16;
pub const k_ra8_vin_lut_entries: Ra8VinLut = 256;

pub const Ra8VinStSettle = u8;
pub const k_ra8_vin_st_settle_reads: Ra8VinStSettle = 10;

pub const Ra8VinStopDrain = u16;
pub const k_ra8_vin_stop_drain_max: Ra8VinStopDrain = 1024;

pub const Ra8VinImValue = u8;
pub const k_ra8_vin_im_odd_only: Ra8VinImValue = 0;
pub const k_ra8_vin_im_odd_even: Ra8VinImValue = 1;
pub const k_ra8_vin_im_even_only: Ra8VinImValue = 2;

pub const Ra8VinDcValue = u8;
pub const k_ra8_vin_dc_addition: Ra8VinDcValue = 0;
pub const k_ra8_vin_dc_ordered_1: Ra8VinDcValue = 1;
pub const k_ra8_vin_dc_ordered_2: Ra8VinDcValue = 2;

pub const Ra8VinClpValue = u8;
pub const k_ra8_vin_clp_default: Ra8VinClpValue = 0;
pub const k_ra8_vin_clp_nibble: Ra8VinClpValue = 1;
pub const k_ra8_vin_clp_disabled: Ra8VinClpValue = 3;

pub const Ra8VinDtmdValue = u8;
pub const k_ra8_vin_dtmd_none: Ra8VinDtmdValue = 0;
pub const k_ra8_vin_dtmd_rgb_to_argb: Ra8VinDtmdValue = 1;
pub const k_ra8_vin_dtmd_yc_separated: Ra8VinDtmdValue = 2;

pub const Ra8VinYmodeValue = u8;
pub const k_ra8_vin_ymode_y_cbcr: Ra8VinYmodeValue = 0;
pub const k_ra8_vin_ymode_y_only: Ra8VinYmodeValue = 1;
pub const k_ra8_vin_ymode_y10_cbcr: Ra8VinYmodeValue = 2;
pub const k_ra8_vin_ymode_y10_only: Ra8VinYmodeValue = 3;

pub const Ra8VinYuv444Value = u8;
pub const k_ra8_vin_yuv444_data_extend: Ra8VinYuv444Value = 0;
pub const k_ra8_vin_yuv444_interpolate: Ra8VinYuv444Value = 1;

pub const Ra8VinUdsInterpValue = u8;
pub const k_ra8_vin_uds_bilinear: Ra8VinUdsInterpValue = 0;
pub const k_ra8_vin_uds_nearest: Ra8VinUdsInterpValue = 1;

pub const Ra8VinCsiDtValue = u8;
pub const k_ra8_vin_csi_dt_yuv422_8: Ra8VinCsiDtValue = 0x1E;
pub const k_ra8_vin_csi_dt_yuv422_10: Ra8VinCsiDtValue = 0x1F;
pub const k_ra8_vin_csi_dt_rgb888: Ra8VinCsiDtValue = 0x24;
pub const k_ra8_vin_csi_dt_raw8: Ra8VinCsiDtValue = 0x2A;

pub const Ra8VinFieldPolarity = u8;
pub const k_ra8_vin_field_even_is_zero: Ra8VinFieldPolarity = 0;
pub const k_ra8_vin_field_even_is_one: Ra8VinFieldPolarity = 1;

pub const Ra8VinLutGeometry = u16;
pub const k_ra8_vin_lut_max_pointer: Ra8VinLutGeometry = 0x3FF;
pub const k_ra8_vin_lut_max_byte: Ra8VinLutGeometry = 0xFF;

pub const Ra8VinUdsScaleGeometry = u16;
pub const k_ra8_vin_uds_max_mant: Ra8VinUdsScaleGeometry = 0xF;
pub const k_ra8_vin_uds_max_frac: Ra8VinUdsScaleGeometry = 0xFFF;
pub const k_ra8_vin_uds_max_clip: Ra8VinUdsScaleGeometry = 0xFFF;
pub const k_ra8_vin_uds_max_bw: Ra8VinUdsScaleGeometry = 0x7F;

pub const Ra8VinYccrInit = u32;
pub const k_ra8_vin_yccr_y_setting1_init: Ra8VinYccrInit = 0x00000000;
pub const k_ra8_vin_yccr_y_setting2_init: Ra8VinYccrInit = 0x00000000;
pub const k_ra8_vin_yccr_y_setting3_init: Ra8VinYccrInit = 0x00800000;
pub const k_ra8_vin_csce1_init: Ra8VinYccrInit = 0x0001129F;
pub const k_ra8_vin_csce2_init: Ra8VinYccrInit = 0x01000800;

pub inline fn ra8_vin_reg32(off: Ra8VinOff) *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_vin0_base_addr + @as(u16, off))));
}

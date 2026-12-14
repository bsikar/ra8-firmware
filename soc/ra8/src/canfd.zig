//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `canfd` peripheral register definitions and MMIO accessors.

pub const ra8_canfd_addr_t = usize;
pub const k_ra8_canfd0_base_addr: ra8_canfd_addr_t = 0x40380000;
pub const k_ra8_canfd1_base_addr: ra8_canfd_addr_t = 0x40382000;

pub const ra8_canfd_limits_t = u8;
pub const k_ra8_canfd_instance_count: ra8_canfd_limits_t = 2;
pub const k_ra8_canfd_rx_fifo_count: ra8_canfd_limits_t = 2;
pub const k_ra8_canfd_cf_count: ra8_canfd_limits_t = 1;
pub const k_ra8_canfd_tx_mb_count: ra8_canfd_limits_t = 4;
pub const k_ra8_canfd_afl_page_size: ra8_canfd_limits_t = 16;
pub const k_ra8_canfd_rm_per_cluster: ra8_canfd_limits_t = 8;
pub const k_ra8_canfd_rm_clusters: ra8_canfd_limits_t = 4;

pub const ra8_canfd_frame_limits_t = u8;
pub const k_ra8_canfd_data_bytes_max: ra8_canfd_frame_limits_t = 64;
pub const k_ra8_canfd_dlc_max: ra8_canfd_frame_limits_t = 15;

pub const ra8_canfd_pad_t = u16;
pub const k_ra8_canfd_pad_cfdc2_tail_bytes: ra8_canfd_pad_t = 12;
pub const k_ra8_canfd_pad_rm_cluster_words: ra8_canfd_pad_t = 104;
pub const k_ra8_canfd_pad_before_grstc: ra8_canfd_pad_t = 2;
pub const k_ra8_canfd_pad_after_grstc_words: ra8_canfd_pad_t = 9;
pub const k_ra8_canfd_pad_before_rpgacc: ra8_canfd_pad_t = 24;
pub const k_ra8_canfd_rpgacc_word_count: ra8_canfd_pad_t = 64;
pub const k_ra8_canfd_pad_before_rf_words: ra8_canfd_pad_t = 104;
pub const k_ra8_canfd_pad_before_thl_words: ra8_canfd_pad_t = 3;
pub const k_ra8_canfd_pad_before_rm_words: ra8_canfd_pad_t = 118;

pub const r_canfd_cfdc_t = extern struct {
    NCFG: u32,
    CTR: u32,
    STS: u32,
    ERFL: u32,
};

pub const r_canfd_cfdc2_t = extern struct {
    DCFG: u32,
    FDCFG: u32,
    FDCTR: u32,
    FDSTS: u32,
    FDCRC: u32,
    _reserved: [k_ra8_canfd_pad_cfdc2_tail_bytes]u8,
};

pub const r_canfd_cfdgafl_t = extern struct {
    ID: u32,
    M: u32,
    P0: u32,
    P1: u32,
};

pub const r_canfd_cfdrf_t = extern struct {
    ID: u32,
    PTR: u32,
    FDSTS: u32,
    DF: [k_ra8_canfd_data_bytes_max]u8,
};

pub const r_canfd_cfdcf_t = extern struct {
    ID: u32,
    PTR: u32,
    FDSTS: u32,
    DF: [k_ra8_canfd_data_bytes_max]u8,
};

pub const r_canfd_cfdtm_t = extern struct {
    ID: u32,
    PTR: u32,
    FDCTR: u32,
    DF: [k_ra8_canfd_data_bytes_max]u8,
};

pub const r_canfd_cfdthl_t = extern struct {
    ACC0: u32,
    ACC1: u32,
};

pub const r_canfd_cfdrm_entry_t = extern struct {
    ID: u32,
    PTR: u32,
    FDSTS: u32,
    DF: [k_ra8_canfd_data_bytes_max]u8,
};

pub const r_canfd_cfdrm_t = extern struct {
    RM: [k_ra8_canfd_rm_per_cluster]r_canfd_cfdrm_entry_t,
    _reserved: [k_ra8_canfd_pad_rm_cluster_words]u32,
};

pub const r_canfd_t = extern struct {
    CFDC: [1]r_canfd_cfdc_t,
    _r_after_cfdc: u32,
    CFDGCFG: u32,
    CFDGCTR: u32,
    CFDGSTS: u32,
    CFDGERFL: u32,
    CFDGTSC: u32,
    CFDGAFLECTR: u32,
    CFDGAFLCFG0: u32,
    CFDRMNB: u32,
    CFDRMND0: u32,
    CFDRMIEC: u32,
    CFDRFCC: [k_ra8_canfd_rx_fifo_count]u32,
    CFDRFSTS: [k_ra8_canfd_rx_fifo_count]u32,
    CFDRFPCTR: [k_ra8_canfd_rx_fifo_count]u32,
    CFDCFCC: [k_ra8_canfd_cf_count]u32,
    CFDCFSTS: [k_ra8_canfd_cf_count]u32,
    CFDCFPCTR: [k_ra8_canfd_cf_count]u32,
    CFDFESTS: u32,
    CFDFFSTS: u32,
    CFDFMSTS: u32,
    CFDRFISTS: u32,
    CFDTMC: [k_ra8_canfd_tx_mb_count]u8,
    CFDTMSTS: [k_ra8_canfd_tx_mb_count]u8,
    CFDTMTRSTS: [1]u32,
    CFDTMTARSTS: [1]u32,
    CFDTMTCSTS: [1]u32,
    CFDTMTASTS: [1]u32,
    CFDTMIEC: [1]u32,
    CFDTXQCC0: [1]u32,
    CFDTXQSTS0: [1]u32,
    CFDTXQPCTR0: [1]u32,
    CFDTHLCC: [1]u32,
    CFDTHLSTS: [1]u32,
    CFDTHLPCTR: [1]u32,
    CFDGTINTSTS0: u32,
    CFDGTSTCFG: u32,
    CFDGTSTCTR: u32,
    CFDGFDCFG: u32,
    _r_after_gfdcfg: u32,
    CFDGLOCKK: u32,
    _r_after_glockk: u32,
    CFDGAFLIGNENT: u32,
    CFDGAFLIGNCTR: u32,
    CFDCDTCT: u32,
    CFDCDTSTS: u32,
    _r_before_grstc: [k_ra8_canfd_pad_before_grstc]u32,
    CFDGRSTC: u32,
    _r_after_grstc: [k_ra8_canfd_pad_after_grstc_words]u32,
    CFDC2: [1]r_canfd_cfdc2_t,
    CFDGAFL: [k_ra8_canfd_afl_page_size]r_canfd_cfdgafl_t,
    _r_before_rpgacc: [k_ra8_canfd_pad_before_rpgacc]u32,
    CFDRPGACC: [k_ra8_canfd_rpgacc_word_count]u32,
    _r_before_rf: [k_ra8_canfd_pad_before_rf_words]u32,
    CFDRF: [k_ra8_canfd_rx_fifo_count]r_canfd_cfdrf_t,
    CFDCF: [k_ra8_canfd_cf_count]r_canfd_cfdcf_t,
    CFDTM: [k_ra8_canfd_tx_mb_count]r_canfd_cfdtm_t,
    _r_before_thl: [k_ra8_canfd_pad_before_thl_words]u32,
    CFDTHL: [1]r_canfd_cfdthl_t,
    _r_before_rm: [k_ra8_canfd_pad_before_rm_words]u32,
    CFDRM: [k_ra8_canfd_rm_clusters]r_canfd_cfdrm_t,
};

pub inline fn ra8_canfd(channel: u8) ?*volatile r_canfd_t {
    if (channel >= k_ra8_canfd_instance_count) return null;
    const base: usize = if (channel == 0) k_ra8_canfd0_base_addr else k_ra8_canfd1_base_addr;
    return @ptrFromInt(base);
}

pub const ra8_cnctr_bit_t = u8;
pub const k_ra8_cnctr_bit_chmdc: ra8_cnctr_bit_t = 0;
pub const k_ra8_cnctr_bit_cslpr: ra8_cnctr_bit_t = 2;
pub const k_ra8_cnctr_bit_bom: ra8_cnctr_bit_t = 21;
pub const k_ra8_cnctr_bit_ctme: ra8_cnctr_bit_t = 24;
pub const k_ra8_cnctr_bit_ctms: ra8_cnctr_bit_t = 25;

pub const ra8_cnctr_mask_t = u32;
pub const k_ra8_cnctr_mask_chmdc: ra8_cnctr_mask_t = 0x3;
pub const k_ra8_cnctr_mask_cslpr: ra8_cnctr_mask_t = 0x4;
pub const k_ra8_cnctr_mask_ctme: ra8_cnctr_mask_t = @as(u32, 1) << 24;
pub const k_ra8_cnctr_mask_ctms: ra8_cnctr_mask_t = @as(u32, 0x3) << 25;

pub const ra8_ctms_mode_t = u8;
pub const k_ra8_ctms_basic: ra8_ctms_mode_t = 0;
pub const k_ra8_ctms_listen_only: ra8_ctms_mode_t = 1;
pub const k_ra8_ctms_self_test_0: ra8_ctms_mode_t = 2;
pub const k_ra8_ctms_self_test_1: ra8_ctms_mode_t = 3;

pub const ra8_chmdc_mode_t = u8;
pub const k_ra8_chmdc_operation: ra8_chmdc_mode_t = 0;
pub const k_ra8_chmdc_reset: ra8_chmdc_mode_t = 1;
pub const k_ra8_chmdc_halt: ra8_chmdc_mode_t = 2;
pub const k_ra8_chmdc_keep: ra8_chmdc_mode_t = 3;

pub const ra8_cnsts_bit_t = u8;
pub const k_ra8_cnsts_bit_crstst: ra8_cnsts_bit_t = 0;
pub const k_ra8_cnsts_bit_chltst: ra8_cnsts_bit_t = 1;
pub const k_ra8_cnsts_bit_cslpst: ra8_cnsts_bit_t = 2;
pub const k_ra8_cnsts_bit_epst: ra8_cnsts_bit_t = 3;
pub const k_ra8_cnsts_bit_bosts: ra8_cnsts_bit_t = 4;
pub const k_ra8_cnsts_bit_rec: ra8_cnsts_bit_t = 16;
pub const k_ra8_cnsts_bit_tec: ra8_cnsts_bit_t = 24;

pub const ra8_cnsts_mask_t = u32;
pub const k_ra8_cnsts_mask_rec: ra8_cnsts_mask_t = 0xFF;
pub const k_ra8_cnsts_mask_tec: ra8_cnsts_mask_t = 0xFF;

pub const ra8_cncfg_shift_t = u8;
pub const k_ra8_cncfg_shift_nbrp: ra8_cncfg_shift_t = 0;
pub const k_ra8_cncfg_shift_nsjw: ra8_cncfg_shift_t = 10;
pub const k_ra8_cncfg_shift_ntseg1: ra8_cncfg_shift_t = 17;
pub const k_ra8_cncfg_shift_ntseg2: ra8_cncfg_shift_t = 25;

pub const ra8_cncfg_mask_t = u32;
pub const k_ra8_cncfg_mask_nbrp: ra8_cncfg_mask_t = 0x3FF;
pub const k_ra8_cncfg_mask_nsjw: ra8_cncfg_mask_t = 0x7F;
pub const k_ra8_cncfg_mask_ntseg1: ra8_cncfg_mask_t = 0xFF;
pub const k_ra8_cncfg_mask_ntseg2: ra8_cncfg_mask_t = 0x7F;

pub const ra8_dcfg_shift_t = u8;
pub const k_ra8_dcfg_shift_dbrp: ra8_dcfg_shift_t = 0;
pub const k_ra8_dcfg_shift_dtseg1: ra8_dcfg_shift_t = 8;
pub const k_ra8_dcfg_shift_dtseg2: ra8_dcfg_shift_t = 16;
pub const k_ra8_dcfg_shift_dsjw: ra8_dcfg_shift_t = 24;

pub const ra8_dcfg_mask_t = u32;
pub const k_ra8_dcfg_mask_dbrp: ra8_dcfg_mask_t = 0xFF;
pub const k_ra8_dcfg_mask_dtseg1: ra8_dcfg_mask_t = 0x1F;
pub const k_ra8_dcfg_mask_dtseg2: ra8_dcfg_mask_t = 0xF;
pub const k_ra8_dcfg_mask_dsjw: ra8_dcfg_mask_t = 0xF;

pub const ra8_canfd_bit_timing_limits_t = u32;
pub const k_ra8_canfd_tq_per_bit: ra8_canfd_bit_timing_limits_t = 20;
pub const k_ra8_canfd_prescaler_min: ra8_canfd_bit_timing_limits_t = 1;
pub const k_ra8_canfd_prescaler_max: ra8_canfd_bit_timing_limits_t = 1024;
pub const k_ra8_canfd_data_prescaler_max: ra8_canfd_bit_timing_limits_t = 256;
pub const k_ra8_canfd_sjw_max: ra8_canfd_bit_timing_limits_t = 16;
pub const k_ra8_canfd_dsjw_max: ra8_canfd_bit_timing_limits_t = 16;
pub const k_ra8_canfd_dtseg1_max: ra8_canfd_bit_timing_limits_t = 32;
pub const k_ra8_canfd_dtseg2_max: ra8_canfd_bit_timing_limits_t = 16;

pub const ra8_cnerfl_mask_t = u32;
pub const k_ra8_cnerfl_mask_bef: ra8_cnerfl_mask_t = @as(u32, 1) << 0;
pub const k_ra8_cnerfl_mask_ewf: ra8_cnerfl_mask_t = @as(u32, 1) << 1;
pub const k_ra8_cnerfl_mask_epf: ra8_cnerfl_mask_t = @as(u32, 1) << 2;
pub const k_ra8_cnerfl_mask_boef: ra8_cnerfl_mask_t = @as(u32, 1) << 3;
pub const k_ra8_cnerfl_mask_borf: ra8_cnerfl_mask_t = @as(u32, 1) << 4;
pub const k_ra8_cnerfl_mask_ovlf: ra8_cnerfl_mask_t = @as(u32, 1) << 5;
pub const k_ra8_cnerfl_mask_blf: ra8_cnerfl_mask_t = @as(u32, 1) << 6;
pub const k_ra8_cnerfl_mask_alf: ra8_cnerfl_mask_t = @as(u32, 1) << 7;
pub const k_ra8_cnerfl_mask_serr: ra8_cnerfl_mask_t = @as(u32, 1) << 8;
pub const k_ra8_cnerfl_mask_ferr: ra8_cnerfl_mask_t = @as(u32, 1) << 9;
pub const k_ra8_cnerfl_mask_aerr: ra8_cnerfl_mask_t = @as(u32, 1) << 10;
pub const k_ra8_cnerfl_mask_cerr: ra8_cnerfl_mask_t = @as(u32, 1) << 11;
pub const k_ra8_cnerfl_mask_b1err: ra8_cnerfl_mask_t = @as(u32, 1) << 12;
pub const k_ra8_cnerfl_mask_b0err: ra8_cnerfl_mask_t = @as(u32, 1) << 13;
pub const k_ra8_cnerfl_mask_aderr: ra8_cnerfl_mask_t = @as(u32, 1) << 14;
pub const k_ra8_cnerfl_mask_all_w1c: ra8_cnerfl_mask_t = 0x7FFF;

pub const ra8_gctr_bit_t = u8;
pub const k_ra8_gctr_bit_gmdc: ra8_gctr_bit_t = 0;
pub const k_ra8_gctr_bit_gslpr: ra8_gctr_bit_t = 2;

pub const ra8_gctr_value_t = u32;
pub const k_ra8_gctr_mask_gmdc: ra8_gctr_value_t = 0x3;
pub const k_ra8_gctr_mask_gslpr: ra8_gctr_value_t = @as(u32, 1) << 2;
pub const k_ra8_gctr_value_operation: ra8_gctr_value_t = 0;
pub const k_ra8_gctr_value_reset: ra8_gctr_value_t = 1;
pub const k_ra8_gctr_value_halt: ra8_gctr_value_t = 2;

pub const ra8_gsts_bit_t = u8;
pub const k_ra8_gsts_bit_grststs: ra8_gsts_bit_t = 0;
pub const k_ra8_gsts_bit_ghltsts: ra8_gsts_bit_t = 1;
pub const k_ra8_gsts_bit_gslpsts: ra8_gsts_bit_t = 2;
pub const k_ra8_gsts_bit_graminit: ra8_gsts_bit_t = 3;

pub const ra8_rfcc_bits_t = u32;
pub const k_ra8_rfcc_bit_rfe: ra8_rfcc_bits_t = @as(u32, 1) << 0;
pub const k_ra8_rfcc_bit_rfie: ra8_rfcc_bits_t = @as(u32, 1) << 1;

pub const ra8_rfsts_bits_t = u32;
pub const k_ra8_rfsts_bit_empty: ra8_rfsts_bits_t = @as(u32, 1) << 0;
pub const k_ra8_rfsts_bit_full: ra8_rfsts_bits_t = @as(u32, 1) << 1;
pub const k_ra8_rfsts_bit_mlt: ra8_rfsts_bits_t = @as(u32, 1) << 2;
pub const k_ra8_rfsts_bit_if: ra8_rfsts_bits_t = @as(u32, 1) << 3;

pub const ra8_rfpctr_bits_t = u32;
pub const k_ra8_rfpctr_value_ack: ra8_rfpctr_bits_t = 0xFF;

pub const ra8_gaflectr_bits_t = u32;
pub const k_ra8_gaflectr_mask_aflpn: ra8_gaflectr_bits_t = 0xF;
pub const k_ra8_gaflectr_bit_afldae: ra8_gaflectr_bits_t = @as(u32, 1) << 8;

pub const ra8_gaflcfg0_bits_t = u32;
pub const k_ra8_gaflcfg0_shift_rnc0: ra8_gaflcfg0_bits_t = 16;
pub const k_ra8_gaflcfg0_mask_rnc0: ra8_gaflcfg0_bits_t = 0x1F;

pub const ra8_gaflp1_bits_t = u32;
pub const k_ra8_gaflp1_bit_gaflfdp0: ra8_gaflp1_bits_t = @as(u32, 1) << 0;

pub const ra8_gaflm_bits_t = u32;
pub const k_ra8_gaflm_bit_gafllb: ra8_gaflm_bits_t = @as(u32, 1) << 29;
pub const k_ra8_gaflm_bit_gaflrtrm: ra8_gaflm_bits_t = @as(u32, 1) << 30;
pub const k_ra8_gaflm_bit_gaflidem: ra8_gaflm_bits_t = @as(u32, 1) << 31;

pub const ra8_canfd_afl_total_t = u16;
pub const k_ra8_canfd_afl_total: ra8_canfd_afl_total_t = (16 * 16);

pub const ra8_canfd_gfdcfg_bits_t = u32;
pub const k_ra8_gfdcfg_bit_niso: ra8_canfd_gfdcfg_bits_t = @as(u32, 1) << 0;

pub const ra8_canfd_id_bits_t = u32;
pub const k_ra8_canfd_id_std_mask: ra8_canfd_id_bits_t = 0x000007FF;
pub const k_ra8_canfd_id_ext_mask: ra8_canfd_id_bits_t = 0x1FFFFFFF;
pub const k_ra8_canfd_id_thlen: ra8_canfd_id_bits_t = @as(u32, 1) << 29;
pub const k_ra8_canfd_id_rtr: ra8_canfd_id_bits_t = @as(u32, 1) << 30;
pub const k_ra8_canfd_id_ide: ra8_canfd_id_bits_t = @as(u32, 1) << 31;

pub const ra8_canfd_fd_bits_t = u32;
pub const k_ra8_canfd_fd_esi: ra8_canfd_fd_bits_t = @as(u32, 1) << 0;
pub const k_ra8_canfd_fd_brs: ra8_canfd_fd_bits_t = @as(u32, 1) << 1;
pub const k_ra8_canfd_fd_fdf: ra8_canfd_fd_bits_t = @as(u32, 1) << 2;

pub const ra8_canfd_ptr_shift_t = u8;
pub const k_ra8_canfd_ptr_shift_dlc: ra8_canfd_ptr_shift_t = 28;

pub const ra8_canfd_ptr_mask_t = u32;
pub const k_ra8_canfd_ptr_mask_dlc: ra8_canfd_ptr_mask_t = 0xF;

pub const ra8_canfd_tmc_bits_t = u8;
pub const k_ra8_canfd_tmc_txreq: ra8_canfd_tmc_bits_t = @as(u8, 1) << 0;
pub const k_ra8_canfd_tmc_abort: ra8_canfd_tmc_bits_t = @as(u8, 1) << 1;
pub const k_ra8_canfd_tmc_oneshot: ra8_canfd_tmc_bits_t = @as(u8, 1) << 2;

pub const ra8_fdcfg_shift_t = u8;
pub const k_ra8_fdcfg_shift_tdco: ra8_fdcfg_shift_t = 8;
pub const k_ra8_fdcfg_shift_tdcoc: ra8_fdcfg_shift_t = 15;
pub const k_ra8_fdcfg_shift_tde: ra8_fdcfg_shift_t = 16;

pub const ra8_fdcfg_mask_t = u32;
pub const k_ra8_fdcfg_mask_tdco: ra8_fdcfg_mask_t = 0x7F;
pub const k_ra8_fdcfg_mask_tdcoc: ra8_fdcfg_mask_t = @as(u32, 1) << 15;
pub const k_ra8_fdcfg_mask_tde: ra8_fdcfg_mask_t = @as(u32, 1) << 16;

pub const ra8_canfd_tdc_limits_t = u8;
pub const k_ra8_canfd_tdc_offset_max: ra8_canfd_tdc_limits_t = 127;

pub const ra8_fdsts_mask_t = u32;
pub const k_ra8_fdsts_mask_tdcr: ra8_fdsts_mask_t = 0xFF;

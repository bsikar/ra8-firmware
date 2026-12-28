//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `canfd` peripheral register definitions and MMIO accessors.

pub const Ra8CanfdAddr = usize;
pub const k_ra8_canfd0_base_addr: Ra8CanfdAddr = 0x40380000;
pub const k_ra8_canfd1_base_addr: Ra8CanfdAddr = 0x40382000;

pub const Ra8CanfdLimits = u8;
pub const k_ra8_canfd_instance_count: Ra8CanfdLimits = 2;
pub const k_ra8_canfd_rx_fifo_count: Ra8CanfdLimits = 2;
pub const k_ra8_canfd_cf_count: Ra8CanfdLimits = 1;
pub const k_ra8_canfd_tx_mb_count: Ra8CanfdLimits = 4;
pub const k_ra8_canfd_afl_page_size: Ra8CanfdLimits = 16;
pub const k_ra8_canfd_rm_per_cluster: Ra8CanfdLimits = 8;
pub const k_ra8_canfd_rm_clusters: Ra8CanfdLimits = 4;

pub const Ra8CanfdFrameLimits = u8;
pub const k_ra8_canfd_data_bytes_max: Ra8CanfdFrameLimits = 64;
pub const k_ra8_canfd_dlc_max: Ra8CanfdFrameLimits = 15;

pub const Ra8CanfdPad = u16;
pub const k_ra8_canfd_pad_cfdc2_tail_bytes: Ra8CanfdPad = 12;
pub const k_ra8_canfd_pad_rm_cluster_words: Ra8CanfdPad = 104;
pub const k_ra8_canfd_pad_before_grstc: Ra8CanfdPad = 2;
pub const k_ra8_canfd_pad_after_grstc_words: Ra8CanfdPad = 9;
pub const k_ra8_canfd_pad_before_rpgacc: Ra8CanfdPad = 24;
pub const k_ra8_canfd_rpgacc_word_count: Ra8CanfdPad = 64;
pub const k_ra8_canfd_pad_before_rf_words: Ra8CanfdPad = 104;
pub const k_ra8_canfd_pad_before_thl_words: Ra8CanfdPad = 3;
pub const k_ra8_canfd_pad_before_rm_words: Ra8CanfdPad = 118;

pub const RCanfdCfdc = extern struct {
    NCFG: u32,
    CTR: u32,
    STS: u32,
    ERFL: u32,
};

pub const RCanfdCfdc2 = extern struct {
    DCFG: u32,
    FDCFG: u32,
    FDCTR: u32,
    FDSTS: u32,
    FDCRC: u32,
    _reserved: [k_ra8_canfd_pad_cfdc2_tail_bytes]u8,
};

pub const RCanfdCfdgafl = extern struct {
    ID: u32,
    M: u32,
    P0: u32,
    P1: u32,
};

pub const RCanfdCfdrf = extern struct {
    ID: u32,
    PTR: u32,
    FDSTS: u32,
    DF: [k_ra8_canfd_data_bytes_max]u8,
};

pub const RCanfdCfdcf = extern struct {
    ID: u32,
    PTR: u32,
    FDSTS: u32,
    DF: [k_ra8_canfd_data_bytes_max]u8,
};

pub const RCanfdCfdtm = extern struct {
    ID: u32,
    PTR: u32,
    FDCTR: u32,
    DF: [k_ra8_canfd_data_bytes_max]u8,
};

pub const RCanfdCfdthl = extern struct {
    ACC0: u32,
    ACC1: u32,
};

pub const RCanfdCfdrmEntry = extern struct {
    ID: u32,
    PTR: u32,
    FDSTS: u32,
    DF: [k_ra8_canfd_data_bytes_max]u8,
};

pub const RCanfdCfdrm = extern struct {
    RM: [k_ra8_canfd_rm_per_cluster]RCanfdCfdrmEntry,
    _reserved: [k_ra8_canfd_pad_rm_cluster_words]u32,
};

pub const RCanfd = extern struct {
    CFDC: [1]RCanfdCfdc,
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
    CFDC2: [1]RCanfdCfdc2,
    CFDGAFL: [k_ra8_canfd_afl_page_size]RCanfdCfdgafl,
    _r_before_rpgacc: [k_ra8_canfd_pad_before_rpgacc]u32,
    CFDRPGACC: [k_ra8_canfd_rpgacc_word_count]u32,
    _r_before_rf: [k_ra8_canfd_pad_before_rf_words]u32,
    CFDRF: [k_ra8_canfd_rx_fifo_count]RCanfdCfdrf,
    CFDCF: [k_ra8_canfd_cf_count]RCanfdCfdcf,
    CFDTM: [k_ra8_canfd_tx_mb_count]RCanfdCfdtm,
    _r_before_thl: [k_ra8_canfd_pad_before_thl_words]u32,
    CFDTHL: [1]RCanfdCfdthl,
    _r_before_rm: [k_ra8_canfd_pad_before_rm_words]u32,
    CFDRM: [k_ra8_canfd_rm_clusters]RCanfdCfdrm,
};

pub inline fn ra8_canfd(channel: u8) ?*volatile RCanfd {
    if (channel >= k_ra8_canfd_instance_count) return null;
    const base: usize = if (channel == 0) k_ra8_canfd0_base_addr else k_ra8_canfd1_base_addr;
    return @ptrFromInt(base);
}

pub const Ra8CnctrBit = u8;
pub const k_ra8_cnctr_bit_chmdc: Ra8CnctrBit = 0;
pub const k_ra8_cnctr_bit_cslpr: Ra8CnctrBit = 2;
pub const k_ra8_cnctr_bit_bom: Ra8CnctrBit = 21;
pub const k_ra8_cnctr_bit_ctme: Ra8CnctrBit = 24;
pub const k_ra8_cnctr_bit_ctms: Ra8CnctrBit = 25;

pub const Ra8CnctrMask = u32;
pub const k_ra8_cnctr_mask_chmdc: Ra8CnctrMask = 0x3;
pub const k_ra8_cnctr_mask_cslpr: Ra8CnctrMask = 0x4;
pub const k_ra8_cnctr_mask_ctme: Ra8CnctrMask = @as(u32, 1) << 24;
pub const k_ra8_cnctr_mask_ctms: Ra8CnctrMask = @as(u32, 0x3) << 25;

pub const Ra8CtmsMode = u8;
pub const k_ra8_ctms_basic: Ra8CtmsMode = 0;
pub const k_ra8_ctms_listen_only: Ra8CtmsMode = 1;
pub const k_ra8_ctms_self_test_0: Ra8CtmsMode = 2;
pub const k_ra8_ctms_self_test_1: Ra8CtmsMode = 3;

pub const Ra8ChmdcMode = u8;
pub const k_ra8_chmdc_operation: Ra8ChmdcMode = 0;
pub const k_ra8_chmdc_reset: Ra8ChmdcMode = 1;
pub const k_ra8_chmdc_halt: Ra8ChmdcMode = 2;
pub const k_ra8_chmdc_keep: Ra8ChmdcMode = 3;

pub const Ra8CnstsBit = u8;
pub const k_ra8_cnsts_bit_crstst: Ra8CnstsBit = 0;
pub const k_ra8_cnsts_bit_chltst: Ra8CnstsBit = 1;
pub const k_ra8_cnsts_bit_cslpst: Ra8CnstsBit = 2;
pub const k_ra8_cnsts_bit_epst: Ra8CnstsBit = 3;
pub const k_ra8_cnsts_bit_bosts: Ra8CnstsBit = 4;
pub const k_ra8_cnsts_bit_rec: Ra8CnstsBit = 16;
pub const k_ra8_cnsts_bit_tec: Ra8CnstsBit = 24;

pub const Ra8CnstsMask = u32;
pub const k_ra8_cnsts_mask_rec: Ra8CnstsMask = 0xFF;
pub const k_ra8_cnsts_mask_tec: Ra8CnstsMask = 0xFF;

pub const Ra8CncfgShift = u8;
pub const k_ra8_cncfg_shift_nbrp: Ra8CncfgShift = 0;
pub const k_ra8_cncfg_shift_nsjw: Ra8CncfgShift = 10;
pub const k_ra8_cncfg_shift_ntseg1: Ra8CncfgShift = 17;
pub const k_ra8_cncfg_shift_ntseg2: Ra8CncfgShift = 25;

pub const Ra8CncfgMask = u32;
pub const k_ra8_cncfg_mask_nbrp: Ra8CncfgMask = 0x3FF;
pub const k_ra8_cncfg_mask_nsjw: Ra8CncfgMask = 0x7F;
pub const k_ra8_cncfg_mask_ntseg1: Ra8CncfgMask = 0xFF;
pub const k_ra8_cncfg_mask_ntseg2: Ra8CncfgMask = 0x7F;

pub const Ra8DcfgShift = u8;
pub const k_ra8_dcfg_shift_dbrp: Ra8DcfgShift = 0;
pub const k_ra8_dcfg_shift_dtseg1: Ra8DcfgShift = 8;
pub const k_ra8_dcfg_shift_dtseg2: Ra8DcfgShift = 16;
pub const k_ra8_dcfg_shift_dsjw: Ra8DcfgShift = 24;

pub const Ra8DcfgMask = u32;
pub const k_ra8_dcfg_mask_dbrp: Ra8DcfgMask = 0xFF;
pub const k_ra8_dcfg_mask_dtseg1: Ra8DcfgMask = 0x1F;
pub const k_ra8_dcfg_mask_dtseg2: Ra8DcfgMask = 0xF;
pub const k_ra8_dcfg_mask_dsjw: Ra8DcfgMask = 0xF;

pub const Ra8CanfdBitTimingLimits = u32;
pub const k_ra8_canfd_tq_per_bit: Ra8CanfdBitTimingLimits = 20;
pub const k_ra8_canfd_prescaler_min: Ra8CanfdBitTimingLimits = 1;
pub const k_ra8_canfd_prescaler_max: Ra8CanfdBitTimingLimits = 1024;
pub const k_ra8_canfd_data_prescaler_max: Ra8CanfdBitTimingLimits = 256;
pub const k_ra8_canfd_sjw_max: Ra8CanfdBitTimingLimits = 16;
pub const k_ra8_canfd_dsjw_max: Ra8CanfdBitTimingLimits = 16;
pub const k_ra8_canfd_dtseg1_max: Ra8CanfdBitTimingLimits = 32;
pub const k_ra8_canfd_dtseg2_max: Ra8CanfdBitTimingLimits = 16;

pub const Ra8CnerflMask = u32;
pub const k_ra8_cnerfl_mask_bef: Ra8CnerflMask = @as(u32, 1) << 0;
pub const k_ra8_cnerfl_mask_ewf: Ra8CnerflMask = @as(u32, 1) << 1;
pub const k_ra8_cnerfl_mask_epf: Ra8CnerflMask = @as(u32, 1) << 2;
pub const k_ra8_cnerfl_mask_boef: Ra8CnerflMask = @as(u32, 1) << 3;
pub const k_ra8_cnerfl_mask_borf: Ra8CnerflMask = @as(u32, 1) << 4;
pub const k_ra8_cnerfl_mask_ovlf: Ra8CnerflMask = @as(u32, 1) << 5;
pub const k_ra8_cnerfl_mask_blf: Ra8CnerflMask = @as(u32, 1) << 6;
pub const k_ra8_cnerfl_mask_alf: Ra8CnerflMask = @as(u32, 1) << 7;
pub const k_ra8_cnerfl_mask_serr: Ra8CnerflMask = @as(u32, 1) << 8;
pub const k_ra8_cnerfl_mask_ferr: Ra8CnerflMask = @as(u32, 1) << 9;
pub const k_ra8_cnerfl_mask_aerr: Ra8CnerflMask = @as(u32, 1) << 10;
pub const k_ra8_cnerfl_mask_cerr: Ra8CnerflMask = @as(u32, 1) << 11;
pub const k_ra8_cnerfl_mask_b1err: Ra8CnerflMask = @as(u32, 1) << 12;
pub const k_ra8_cnerfl_mask_b0err: Ra8CnerflMask = @as(u32, 1) << 13;
pub const k_ra8_cnerfl_mask_aderr: Ra8CnerflMask = @as(u32, 1) << 14;
pub const k_ra8_cnerfl_mask_all_w1c: Ra8CnerflMask = 0x7FFF;

pub const Ra8GctrBit = u8;
pub const k_ra8_gctr_bit_gmdc: Ra8GctrBit = 0;
pub const k_ra8_gctr_bit_gslpr: Ra8GctrBit = 2;

pub const Ra8GctrValue = u32;
pub const k_ra8_gctr_mask_gmdc: Ra8GctrValue = 0x3;
pub const k_ra8_gctr_mask_gslpr: Ra8GctrValue = @as(u32, 1) << 2;
pub const k_ra8_gctr_value_operation: Ra8GctrValue = 0;
pub const k_ra8_gctr_value_reset: Ra8GctrValue = 1;
pub const k_ra8_gctr_value_halt: Ra8GctrValue = 2;

pub const Ra8GstsBit = u8;
pub const k_ra8_gsts_bit_grststs: Ra8GstsBit = 0;
pub const k_ra8_gsts_bit_ghltsts: Ra8GstsBit = 1;
pub const k_ra8_gsts_bit_gslpsts: Ra8GstsBit = 2;
pub const k_ra8_gsts_bit_graminit: Ra8GstsBit = 3;

pub const Ra8RfccBits = u32;
pub const k_ra8_rfcc_bit_rfe: Ra8RfccBits = @as(u32, 1) << 0;
pub const k_ra8_rfcc_bit_rfie: Ra8RfccBits = @as(u32, 1) << 1;

pub const Ra8RfstsBits = u32;
pub const k_ra8_rfsts_bit_empty: Ra8RfstsBits = @as(u32, 1) << 0;
pub const k_ra8_rfsts_bit_full: Ra8RfstsBits = @as(u32, 1) << 1;
pub const k_ra8_rfsts_bit_mlt: Ra8RfstsBits = @as(u32, 1) << 2;
pub const k_ra8_rfsts_bit_if: Ra8RfstsBits = @as(u32, 1) << 3;

pub const Ra8RfpctrBits = u32;
pub const k_ra8_rfpctr_value_ack: Ra8RfpctrBits = 0xFF;

pub const Ra8GaflectrBits = u32;
pub const k_ra8_gaflectr_mask_aflpn: Ra8GaflectrBits = 0xF;
pub const k_ra8_gaflectr_bit_afldae: Ra8GaflectrBits = @as(u32, 1) << 8;

pub const Ra8Gaflcfg0Bits = u32;
pub const k_ra8_gaflcfg0_shift_rnc0: Ra8Gaflcfg0Bits = 16;
pub const k_ra8_gaflcfg0_mask_rnc0: Ra8Gaflcfg0Bits = 0x1F;

pub const Ra8Gaflp1Bits = u32;
pub const k_ra8_gaflp1_bit_gaflfdp0: Ra8Gaflp1Bits = @as(u32, 1) << 0;

pub const Ra8GaflmBits = u32;
pub const k_ra8_gaflm_bit_gafllb: Ra8GaflmBits = @as(u32, 1) << 29;
pub const k_ra8_gaflm_bit_gaflrtrm: Ra8GaflmBits = @as(u32, 1) << 30;
pub const k_ra8_gaflm_bit_gaflidem: Ra8GaflmBits = @as(u32, 1) << 31;

pub const Ra8CanfdAflTotal = u16;
pub const k_ra8_canfd_afl_total: Ra8CanfdAflTotal = (16 * 16);

pub const Ra8CanfdGfdcfgBits = u32;
pub const k_ra8_gfdcfg_bit_niso: Ra8CanfdGfdcfgBits = @as(u32, 1) << 0;

pub const Ra8CanfdIdBits = u32;
pub const k_ra8_canfd_id_std_mask: Ra8CanfdIdBits = 0x000007FF;
pub const k_ra8_canfd_id_ext_mask: Ra8CanfdIdBits = 0x1FFFFFFF;
pub const k_ra8_canfd_id_thlen: Ra8CanfdIdBits = @as(u32, 1) << 29;
pub const k_ra8_canfd_id_rtr: Ra8CanfdIdBits = @as(u32, 1) << 30;
pub const k_ra8_canfd_id_ide: Ra8CanfdIdBits = @as(u32, 1) << 31;

pub const Ra8CanfdFdBits = u32;
pub const k_ra8_canfd_fd_esi: Ra8CanfdFdBits = @as(u32, 1) << 0;
pub const k_ra8_canfd_fd_brs: Ra8CanfdFdBits = @as(u32, 1) << 1;
pub const k_ra8_canfd_fd_fdf: Ra8CanfdFdBits = @as(u32, 1) << 2;

pub const Ra8CanfdPtrShift = u8;
pub const k_ra8_canfd_ptr_shift_dlc: Ra8CanfdPtrShift = 28;

pub const Ra8CanfdPtrMask = u32;
pub const k_ra8_canfd_ptr_mask_dlc: Ra8CanfdPtrMask = 0xF;

pub const Ra8CanfdTmcBits = u8;
pub const k_ra8_canfd_tmc_txreq: Ra8CanfdTmcBits = @as(u8, 1) << 0;
pub const k_ra8_canfd_tmc_abort: Ra8CanfdTmcBits = @as(u8, 1) << 1;
pub const k_ra8_canfd_tmc_oneshot: Ra8CanfdTmcBits = @as(u8, 1) << 2;

pub const Ra8FdcfgShift = u8;
pub const k_ra8_fdcfg_shift_tdco: Ra8FdcfgShift = 8;
pub const k_ra8_fdcfg_shift_tdcoc: Ra8FdcfgShift = 15;
pub const k_ra8_fdcfg_shift_tde: Ra8FdcfgShift = 16;

pub const Ra8FdcfgMask = u32;
pub const k_ra8_fdcfg_mask_tdco: Ra8FdcfgMask = 0x7F;
pub const k_ra8_fdcfg_mask_tdcoc: Ra8FdcfgMask = @as(u32, 1) << 15;
pub const k_ra8_fdcfg_mask_tde: Ra8FdcfgMask = @as(u32, 1) << 16;

pub const Ra8CanfdTdcLimits = u8;
pub const k_ra8_canfd_tdc_offset_max: Ra8CanfdTdcLimits = 127;

pub const Ra8FdstsMask = u32;
pub const k_ra8_fdsts_mask_tdcr: Ra8FdstsMask = 0xFF;

// Phase B compat aliases for external callers outside libs/hal.
pub const r_canfd_t = RCanfd;
pub const ra8_ctms_mode_t = Ra8CtmsMode;

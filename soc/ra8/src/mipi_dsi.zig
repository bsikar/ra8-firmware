//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `mipi_dsi` peripheral register definitions and MMIO accessors.

pub const ra8_mipi_dsi_addr_t = usize;
pub const k_ra8_mipi_dsi_base_addr_s: ra8_mipi_dsi_addr_t = 0x40346000;
pub const k_ra8_mipi_dsi_base_addr_ns: ra8_mipi_dsi_addr_t = 0x50346000;

pub const ra8_mipi_dsi_size_t = u16;
pub const k_ra8_mipi_dsi_window_bytes: ra8_mipi_dsi_size_t = 0x880;
pub const k_ra8_mipi_dsi_max_lanes: ra8_mipi_dsi_size_t = 2;
pub const k_ra8_mipi_dsi_payload_max: ra8_mipi_dsi_size_t = 16;
pub const k_ra8_mipi_dsi_rx_slots: ra8_mipi_dsi_size_t = 4;
pub const k_ra8_mipi_dsi_descriptors: ra8_mipi_dsi_size_t = 8;
pub const k_ra8_mipi_dsi_max_lp_bytes: ra8_mipi_dsi_size_t = 128;
pub const k_ra8_mipi_dsi_max_hs_bytes: ra8_mipi_dsi_size_t = 1024;

pub const ra8_mipi_dsi_busy_loop_t = u32;
pub const k_ra8_mipi_dsi_busy_loop_max: ra8_mipi_dsi_busy_loop_t = 100000;

pub const ra8_mipi_dsi_rxrinfoowscr_t = u32;
pub const k_ra8_mipi_dsi_rxrinfoow_sl0: ra8_mipi_dsi_rxrinfoowscr_t = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_rxrinfoow_sl1: ra8_mipi_dsi_rxrinfoowscr_t = @as(u32, 1) << 1;
pub const k_ra8_mipi_dsi_rxrinfoow_sl2: ra8_mipi_dsi_rxrinfoowscr_t = @as(u32, 1) << 2;
pub const k_ra8_mipi_dsi_rxrinfoow_sl3: ra8_mipi_dsi_rxrinfoowscr_t = @as(u32, 1) << 3;

pub const ra8_mipi_dsi_isr_mask_t = u32;
pub const k_ra8_mipi_dsi_isr_sq0: ra8_mipi_dsi_isr_mask_t = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_isr_sq1: ra8_mipi_dsi_isr_mask_t = @as(u32, 1) << 4;
pub const k_ra8_mipi_dsi_isr_vm: ra8_mipi_dsi_isr_mask_t = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_isr_rcv: ra8_mipi_dsi_isr_mask_t = @as(u32, 1) << 12;
pub const k_ra8_mipi_dsi_isr_ferr: ra8_mipi_dsi_isr_mask_t = @as(u32, 1) << 16;
pub const k_ra8_mipi_dsi_isr_ppi: ra8_mipi_dsi_isr_mask_t = @as(u32, 1) << 20;

pub const ra8_mipi_dsi_linksr_mask_t = u32;
pub const k_ra8_mipi_dsi_link_sq0run: ra8_mipi_dsi_linksr_mask_t = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_link_sq1run: ra8_mipi_dsi_linksr_mask_t = @as(u32, 1) << 4;
pub const k_ra8_mipi_dsi_link_vrun: ra8_mipi_dsi_linksr_mask_t = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_link_hsbusy: ra8_mipi_dsi_linksr_mask_t = @as(u32, 1) << 12;
pub const k_ra8_mipi_dsi_link_lpbusy: ra8_mipi_dsi_linksr_mask_t = @as(u32, 1) << 13;

pub const ra8_mipi_dsi_txset_t = u32;
pub const k_ra8_mipi_dsi_txset_lane1: ra8_mipi_dsi_txset_t = @as(u32, 0) << 0;
pub const k_ra8_mipi_dsi_txset_lane2: ra8_mipi_dsi_txset_t = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_txset_clen: ra8_mipi_dsi_txset_t = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_txset_dlen: ra8_mipi_dsi_txset_t = @as(u32, 1) << 9;

pub const ra8_mipi_dsi_hsclk_t = u32;
pub const k_ra8_mipi_dsi_hsclk_start: ra8_mipi_dsi_hsclk_t = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_hsclk_continuous: ra8_mipi_dsi_hsclk_t = @as(u32, 1) << 1;

pub const ra8_mipi_dsi_ulpscr_t = u32;
pub const k_ra8_mipi_dsi_ulpscr_clent: ra8_mipi_dsi_ulpscr_t = @as(u32, 1) << 24;
pub const k_ra8_mipi_dsi_ulpscr_clexit: ra8_mipi_dsi_ulpscr_t = @as(u32, 1) << 25;
pub const k_ra8_mipi_dsi_ulpscr_dlent: ra8_mipi_dsi_ulpscr_t = @as(u32, 1) << 28;
pub const k_ra8_mipi_dsi_ulpscr_dlexit: ra8_mipi_dsi_ulpscr_t = @as(u32, 1) << 29;

pub const ra8_mipi_dsi_rstcr_t = u32;
pub const k_ra8_mipi_dsi_rstcr_swrst: ra8_mipi_dsi_rstcr_t = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_rstcr_ftxstp: ra8_mipi_dsi_rstcr_t = @as(u32, 1) << 16;

pub const ra8_mipi_dsi_rstsr_t = u32;
pub const k_ra8_mipi_dsi_rstsr_rsths: ra8_mipi_dsi_rstsr_t = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_rstsr_rstlp: ra8_mipi_dsi_rstsr_t = @as(u32, 1) << 1;
pub const k_ra8_mipi_dsi_rstsr_rstapb: ra8_mipi_dsi_rstsr_t = @as(u32, 1) << 2;
pub const k_ra8_mipi_dsi_rstsr_rstaxi: ra8_mipi_dsi_rstsr_t = @as(u32, 1) << 3;
pub const k_ra8_mipi_dsi_rstsr_rstv: ra8_mipi_dsi_rstsr_t = @as(u32, 1) << 4;
pub const k_ra8_mipi_dsi_rstsr_dl0stp: ra8_mipi_dsi_rstsr_t = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_rstsr_dl1stp: ra8_mipi_dsi_rstsr_t = @as(u32, 1) << 9;
pub const k_ra8_mipi_dsi_rstsr_dl0dir: ra8_mipi_dsi_rstsr_t = @as(u32, 1) << 15;
pub const k_ra8_mipi_dsi_rstsr_all_reset: ra8_mipi_dsi_rstsr_t = (@as(u32, 1) << 0) | (@as(u32, 1) << 1) | (@as(u32, 1) << 2) | (@as(u32, 1) << 3) | (@as(u32, 1) << 4);

pub const ra8_mipi_dsi_dsisetr_t = u32;
pub const k_ra8_mipi_dsi_dsisetr_eccen: ra8_mipi_dsi_dsisetr_t = @as(u32, 1) << 16;
pub const k_ra8_mipi_dsi_dsisetr_vc0crcen: ra8_mipi_dsi_dsisetr_t = @as(u32, 1) << 20;
pub const k_ra8_mipi_dsi_dsisetr_vc1crcen: ra8_mipi_dsi_dsisetr_t = @as(u32, 1) << 21;
pub const k_ra8_mipi_dsi_dsisetr_vc2crcen: ra8_mipi_dsi_dsisetr_t = @as(u32, 1) << 22;
pub const k_ra8_mipi_dsi_dsisetr_vc3crcen: ra8_mipi_dsi_dsisetr_t = @as(u32, 1) << 23;
pub const k_ra8_mipi_dsi_dsisetr_scren: ra8_mipi_dsi_dsisetr_t = @as(u32, 1) << 29;
pub const k_ra8_mipi_dsi_dsisetr_extemd: ra8_mipi_dsi_dsisetr_t = @as(u32, 1) << 30;
pub const k_ra8_mipi_dsi_dsisetr_eotpen: ra8_mipi_dsi_dsisetr_t = @as(u32, 1) << 31;
pub const k_ra8_mipi_dsi_dsisetr_mrpsz_mask: ra8_mipi_dsi_dsisetr_t = 0xFFFF;
pub const k_ra8_mipi_dsi_dsisetr_vc_crc_mask: ra8_mipi_dsi_dsisetr_t = (@as(u32, 1) << 20) | (@as(u32, 1) << 21) | (@as(u32, 1) << 22) | (@as(u32, 1) << 23);

pub const ra8_mipi_dsi_rxsr_t = u32;
pub const k_ra8_mipi_dsi_rxsr_btarend: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_rxsr_lrxhto: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 1;
pub const k_ra8_mipi_dsi_rxsr_tato: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 2;
pub const k_ra8_mipi_dsi_rxsr_rxresp: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_rxsr_rxeotp: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 10;
pub const k_ra8_mipi_dsi_rxsr_rxte: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 13;
pub const k_ra8_mipi_dsi_rxsr_rxack: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 14;
pub const k_ra8_mipi_dsi_rxsr_extedet: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 15;
pub const k_ra8_mipi_dsi_rxsr_mlferr: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 16;
pub const k_ra8_mipi_dsi_rxsr_eccerrm: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 17;
pub const k_ra8_mipi_dsi_rxsr_unexerr: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 18;
pub const k_ra8_mipi_dsi_rxsr_wcerr: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 20;
pub const k_ra8_mipi_dsi_rxsr_crcerr: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 21;
pub const k_ra8_mipi_dsi_rxsr_iberr: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 22;
pub const k_ra8_mipi_dsi_rxsr_rxovferr: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 23;
pub const k_ra8_mipi_dsi_rxsr_prtoerr: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 24;
pub const k_ra8_mipi_dsi_rxsr_noreserr: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 25;
pub const k_ra8_mipi_dsi_rxsr_rsizeerr: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 26;
pub const k_ra8_mipi_dsi_rxsr_eccerrs: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 28;
pub const k_ra8_mipi_dsi_rxsr_rxake: ra8_mipi_dsi_rxsr_t = @as(u32, 1) << 30;
pub const k_ra8_mipi_dsi_rxsr_clear_all: ra8_mipi_dsi_rxsr_t = (@as(u32, 1) << 0) | (@as(u32, 1) << 1) | (@as(u32, 1) << 2) | (@as(u32, 1) << 8) | (@as(u32, 1) << 10) | (@as(u32, 1) << 13) | (@as(u32, 1) << 14) | (@as(u32, 1) << 15) | (@as(u32, 1) << 16) | (@as(u32, 1) << 17) | (@as(u32, 1) << 18) | (@as(u32, 1) << 20) | (@as(u32, 1) << 21) | (@as(u32, 1) << 22) | (@as(u32, 1) << 23) | (@as(u32, 1) << 24) | (@as(u32, 1) << 25) | (@as(u32, 1) << 26) | (@as(u32, 1) << 28) | (@as(u32, 1) << 30);

pub const ra8_mipi_dsi_rxrssr_t = u32;
pub const k_ra8_mipi_dsi_rxrssr_slt0vld: ra8_mipi_dsi_rxrssr_t = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_rxrssr_slt1vld: ra8_mipi_dsi_rxrssr_t = @as(u32, 1) << 1;
pub const k_ra8_mipi_dsi_rxrssr_slt2vld: ra8_mipi_dsi_rxrssr_t = @as(u32, 1) << 2;
pub const k_ra8_mipi_dsi_rxrssr_slt3vld: ra8_mipi_dsi_rxrssr_t = @as(u32, 1) << 3;

pub const ra8_mipi_dsi_rxrss_t = u32;
pub const k_ra8_mipi_dsi_rxrss_data0_mask: ra8_mipi_dsi_rxrss_t = 0x000000FF;
pub const k_ra8_mipi_dsi_rxrss_data1_mask: ra8_mipi_dsi_rxrss_t = 0x0000FF00;
pub const k_ra8_mipi_dsi_rxrss_dt_mask: ra8_mipi_dsi_rxrss_t = 0x003F0000;
pub const k_ra8_mipi_dsi_rxrss_vc_mask: ra8_mipi_dsi_rxrss_t = 0x00C00000;
pub const k_ra8_mipi_dsi_rxrss_fmt: ra8_mipi_dsi_rxrss_t = @as(u32, 1) << 24;
pub const k_ra8_mipi_dsi_rxrss_rxsuc: ra8_mipi_dsi_rxrss_t = @as(u32, 1) << 25;
pub const k_ra8_mipi_dsi_rxrss_rxferr: ra8_mipi_dsi_rxrss_t = @as(u32, 1) << 26;
pub const k_ra8_mipi_dsi_rxrss_rxfail: ra8_mipi_dsi_rxrss_t = @as(u32, 1) << 27;
pub const k_ra8_mipi_dsi_rxrss_rxpfail: ra8_mipi_dsi_rxrss_t = @as(u32, 1) << 28;
pub const k_ra8_mipi_dsi_rxrss_rxcerr: ra8_mipi_dsi_rxrss_t = @as(u32, 1) << 29;
pub const k_ra8_mipi_dsi_rxrss_rxake: ra8_mipi_dsi_rxrss_t = @as(u32, 1) << 30;
pub const k_ra8_mipi_dsi_rxrss_infoow: ra8_mipi_dsi_rxrss_t = @as(u32, 1) << 31;

pub const ra8_mipi_dsi_akep_t = u32;
pub const k_ra8_mipi_dsi_akep_erep_mask: ra8_mipi_dsi_akep_t = 0xFFFF;
pub const k_ra8_mipi_dsi_akep_vc_mask: ra8_mipi_dsi_akep_t = @as(u32, 0xF) << 16;

pub const ra8_mipi_dsi_ferrsr_t = u32;
pub const k_ra8_mipi_dsi_ferrsr_htxto: ra8_mipi_dsi_ferrsr_t = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_ferrsr_lrxhto: ra8_mipi_dsi_ferrsr_t = @as(u32, 1) << 1;
pub const k_ra8_mipi_dsi_ferrsr_tato: ra8_mipi_dsi_ferrsr_t = @as(u32, 1) << 2;
pub const k_ra8_mipi_dsi_ferrsr_escent: ra8_mipi_dsi_ferrsr_t = @as(u32, 1) << 16;
pub const k_ra8_mipi_dsi_ferrsr_syncesc: ra8_mipi_dsi_ferrsr_t = @as(u32, 1) << 17;
pub const k_ra8_mipi_dsi_ferrsr_ctrl: ra8_mipi_dsi_ferrsr_t = @as(u32, 1) << 18;
pub const k_ra8_mipi_dsi_ferrsr_clp0: ra8_mipi_dsi_ferrsr_t = @as(u32, 1) << 19;
pub const k_ra8_mipi_dsi_ferrsr_clp1: ra8_mipi_dsi_ferrsr_t = @as(u32, 1) << 20;
pub const k_ra8_mipi_dsi_ferrsr_clp0s: ra8_mipi_dsi_ferrsr_t = @as(u32, 1) << 27;
pub const k_ra8_mipi_dsi_ferrsr_clp1s: ra8_mipi_dsi_ferrsr_t = @as(u32, 1) << 28;
pub const k_ra8_mipi_dsi_ferrsr_clear_all: ra8_mipi_dsi_ferrsr_t = (@as(u32, 1) << 0) | (@as(u32, 1) << 1) | (@as(u32, 1) << 2) | (@as(u32, 1) << 16) | (@as(u32, 1) << 17) | (@as(u32, 1) << 18) | (@as(u32, 1) << 19) | (@as(u32, 1) << 20);

pub const ra8_mipi_dsi_plsr_t = u32;
pub const k_ra8_mipi_dsi_plsr_cluan: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_plsr_clstp: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 1;
pub const k_ra8_mipi_dsi_plsr_dl0rle: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 2;
pub const k_ra8_mipi_dsi_plsr_dl0rue: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 3;
pub const k_ra8_mipi_dsi_plsr_dl0uan: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 4;
pub const k_ra8_mipi_dsi_plsr_dl1uan: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 5;
pub const k_ra8_mipi_dsi_plsr_dl0stp: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_plsr_dl1stp: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 9;
pub const k_ra8_mipi_dsi_plsr_dl0rx2tx: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 12;
pub const k_ra8_mipi_dsi_plsr_dl0tx2rx: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 13;
pub const k_ra8_mipi_dsi_plsr_dl0dir: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 15;
pub const k_ra8_mipi_dsi_plsr_clulpent: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 24;
pub const k_ra8_mipi_dsi_plsr_clulpext: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 25;
pub const k_ra8_mipi_dsi_plsr_cllp2hs: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 26;
pub const k_ra8_mipi_dsi_plsr_clhs2lp: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 27;
pub const k_ra8_mipi_dsi_plsr_dlulpent: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 28;
pub const k_ra8_mipi_dsi_plsr_dlulpext: ra8_mipi_dsi_plsr_t = @as(u32, 1) << 29;
pub const k_ra8_mipi_dsi_plsr_clear_all: ra8_mipi_dsi_plsr_t = (@as(u32, 1) << 12) | (@as(u32, 1) << 13) | (@as(u32, 1) << 24) | (@as(u32, 1) << 25) | (@as(u32, 1) << 26) | (@as(u32, 1) << 27) | (@as(u32, 1) << 28) | (@as(u32, 1) << 29);

pub const ra8_mipi_dsi_vmset0_t = u32;
pub const k_ra8_mipi_dsi_vmset0_vstart: ra8_mipi_dsi_vmset0_t = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_vmset0_vstop: ra8_mipi_dsi_vmset0_t = @as(u32, 1) << 1;
pub const k_ra8_mipi_dsi_vmset0_hsanolp: ra8_mipi_dsi_vmset0_t = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_vmset0_hbpnolp: ra8_mipi_dsi_vmset0_t = @as(u32, 1) << 9;
pub const k_ra8_mipi_dsi_vmset0_hfpnolp: ra8_mipi_dsi_vmset0_t = @as(u32, 1) << 10;

pub const ra8_mipi_dsi_vmset1_t = u32;
pub const k_ra8_mipi_dsi_vmset1_dly_shift: ra8_mipi_dsi_vmset1_t = 2;
pub const k_ra8_mipi_dsi_vmset1_dly_mask: ra8_mipi_dsi_vmset1_t = 0x3FFC;

pub const ra8_mipi_dsi_vmsr_t = u32;
pub const k_ra8_mipi_dsi_vmsr_running: ra8_mipi_dsi_vmsr_t = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_vmsr_virdy: ra8_mipi_dsi_vmsr_t = @as(u32, 1) << 4;
pub const k_ra8_mipi_dsi_vmsr_stop: ra8_mipi_dsi_vmsr_t = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_vmsr_timerr: ra8_mipi_dsi_vmsr_t = @as(u32, 1) << 20;
pub const k_ra8_mipi_dsi_vmsr_vbufudf: ra8_mipi_dsi_vmsr_t = @as(u32, 1) << 22;
pub const k_ra8_mipi_dsi_vmsr_vbufovf: ra8_mipi_dsi_vmsr_t = @as(u32, 1) << 23;
pub const k_ra8_mipi_dsi_vmsr_clear_all: ra8_mipi_dsi_vmsr_t = (@as(u32, 1) << 0) | (@as(u32, 1) << 4) | (@as(u32, 1) << 8) | (@as(u32, 1) << 20) | (@as(u32, 1) << 22) | (@as(u32, 1) << 23);

pub const ra8_mipi_dsi_vmppsetr_t = u32;
pub const k_ra8_mipi_dsi_vmpp_txesync: ra8_mipi_dsi_vmppsetr_t = @as(u32, 1) << 15;
pub const k_ra8_mipi_dsi_vmpp_dt_shift: ra8_mipi_dsi_vmppsetr_t = 16;
pub const k_ra8_mipi_dsi_vmpp_dt_mask: ra8_mipi_dsi_vmppsetr_t = @as(u32, 0x3F) << 16;
pub const k_ra8_mipi_dsi_vmpp_vc_shift: ra8_mipi_dsi_vmppsetr_t = 22;
pub const k_ra8_mipi_dsi_vmpp_vc_mask: ra8_mipi_dsi_vmppsetr_t = @as(u32, 0x3) << 22;

pub const ra8_mipi_dsi_vmvssetr_t = u32;
pub const k_ra8_mipi_dsi_vmvs_vsa_mask: ra8_mipi_dsi_vmvssetr_t = 0x00000FFF;
pub const k_ra8_mipi_dsi_vmvs_vspol: ra8_mipi_dsi_vmvssetr_t = @as(u32, 1) << 15;
pub const k_ra8_mipi_dsi_vmvs_vact_shift: ra8_mipi_dsi_vmvssetr_t = 16;
pub const k_ra8_mipi_dsi_vmvs_vact_mask: ra8_mipi_dsi_vmvssetr_t = @as(u32, 0x7FFF) << 16;

pub const ra8_mipi_dsi_vmvpsetr_t = u32;
pub const k_ra8_mipi_dsi_vmvp_vbp_mask: ra8_mipi_dsi_vmvpsetr_t = 0x00001FFF;
pub const k_ra8_mipi_dsi_vmvp_vfp_shift: ra8_mipi_dsi_vmvpsetr_t = 16;
pub const k_ra8_mipi_dsi_vmvp_vfp_mask: ra8_mipi_dsi_vmvpsetr_t = @as(u32, 0x1FFF) << 16;

pub const ra8_mipi_dsi_vmhssetr_t = u32;
pub const k_ra8_mipi_dsi_vmhs_hsa_mask: ra8_mipi_dsi_vmhssetr_t = 0x00000FFF;
pub const k_ra8_mipi_dsi_vmhs_hspol: ra8_mipi_dsi_vmhssetr_t = @as(u32, 1) << 15;
pub const k_ra8_mipi_dsi_vmhs_hact_shift: ra8_mipi_dsi_vmhssetr_t = 16;
pub const k_ra8_mipi_dsi_vmhs_hact_mask: ra8_mipi_dsi_vmhssetr_t = @as(u32, 0x7FFF) << 16;

pub const ra8_mipi_dsi_vmhpsetr_t = u32;
pub const k_ra8_mipi_dsi_vmhp_hbp_mask: ra8_mipi_dsi_vmhpsetr_t = 0x00001FFF;
pub const k_ra8_mipi_dsi_vmhp_hfp_shift: ra8_mipi_dsi_vmhpsetr_t = 16;
pub const k_ra8_mipi_dsi_vmhp_hfp_mask: ra8_mipi_dsi_vmhpsetr_t = @as(u32, 0x1FFF) << 16;

pub const ra8_mipi_dsi_clstpt_t = u32;
pub const k_ra8_mipi_dsi_clstpt_clkstpt_shift: ra8_mipi_dsi_clstpt_t = 2;
pub const k_ra8_mipi_dsi_clstpt_clkstpt_mask: ra8_mipi_dsi_clstpt_t = 0xFFC;
pub const k_ra8_mipi_dsi_clstpt_clkbfht_shift: ra8_mipi_dsi_clstpt_t = 16;
pub const k_ra8_mipi_dsi_clstpt_clkbfht_mask: ra8_mipi_dsi_clstpt_t = @as(u32, 0xFF) << 16;
pub const k_ra8_mipi_dsi_clstpt_clkkpt_shift: ra8_mipi_dsi_clstpt_t = 24;
pub const k_ra8_mipi_dsi_clstpt_clkkpt_mask: ra8_mipi_dsi_clstpt_t = @as(u32, 0xFF) << 24;

pub const ra8_mipi_dsi_lptrnst_t = u32;
pub const k_ra8_mipi_dsi_lptrnst_golpbkt_mask: ra8_mipi_dsi_lptrnst_t = 0x3FF;

pub const ra8_mipi_dsi_presptolp_t = u32;
pub const k_ra8_mipi_dsi_presptolp_lpwto_mask: ra8_mipi_dsi_presptolp_t = 0xFFFF;
pub const k_ra8_mipi_dsi_presptolp_lprto_shift: ra8_mipi_dsi_presptolp_t = 16;
pub const k_ra8_mipi_dsi_presptolp_lprto_mask: ra8_mipi_dsi_presptolp_t = @as(u32, 0xFFFF) << 16;

pub const ra8_mipi_dsi_presptohs_t = u32;
pub const k_ra8_mipi_dsi_presptohs_hswto_mask: ra8_mipi_dsi_presptohs_t = 0xFFFF;
pub const k_ra8_mipi_dsi_presptohs_hsrto_shift: ra8_mipi_dsi_presptohs_t = 16;
pub const k_ra8_mipi_dsi_presptohs_hsrto_mask: ra8_mipi_dsi_presptohs_t = @as(u32, 0xFFFF) << 16;

pub const ra8_mipi_dsi_sqch_t = u32;
pub const k_ra8_mipi_dsi_sqch_start: ra8_mipi_dsi_sqch_t = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_sqch_chsel: ra8_mipi_dsi_sqch_t = @as(u32, 1) << 23;
pub const k_ra8_mipi_dsi_sqch_running: ra8_mipi_dsi_sqch_t = @as(u32, 1) << 2;
pub const k_ra8_mipi_dsi_sqch_aactfin: ra8_mipi_dsi_sqch_t = @as(u32, 1) << 4;
pub const k_ra8_mipi_dsi_sqch_adesfin: ra8_mipi_dsi_sqch_t = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_sqch_dabort: ra8_mipi_dsi_sqch_t = @as(u32, 1) << 16;
pub const k_ra8_mipi_dsi_sqch_sizeerr: ra8_mipi_dsi_sqch_t = @as(u32, 1) << 19;
pub const k_ra8_mipi_dsi_sqch_txiberr: ra8_mipi_dsi_sqch_t = @as(u32, 1) << 24;
pub const k_ra8_mipi_dsi_sqch_rxferr: ra8_mipi_dsi_sqch_t = @as(u32, 1) << 26;
pub const k_ra8_mipi_dsi_sqch_rxfail: ra8_mipi_dsi_sqch_t = @as(u32, 1) << 27;
pub const k_ra8_mipi_dsi_sqch_rxpfail: ra8_mipi_dsi_sqch_t = @as(u32, 1) << 28;
pub const k_ra8_mipi_dsi_sqch_rxcorerr: ra8_mipi_dsi_sqch_t = @as(u32, 1) << 29;
pub const k_ra8_mipi_dsi_sqch_rxake: ra8_mipi_dsi_sqch_t = @as(u32, 1) << 30;
pub const k_ra8_mipi_dsi_sqch_clear_all: ra8_mipi_dsi_sqch_t = (@as(u32, 1) << 4) | (@as(u32, 1) << 8) | (@as(u32, 1) << 16) | (@as(u32, 1) << 19) | (@as(u32, 1) << 24) | (@as(u32, 1) << 26) | (@as(u32, 1) << 27) | (@as(u32, 1) << 28) | (@as(u32, 1) << 29) | (@as(u32, 1) << 30);

pub const ra8_mipi_dsi_dsc0a_shift_t = u8;
pub const k_ra8_mipi_dsi_dsc0a_shift_data0: ra8_mipi_dsi_dsc0a_shift_t = 0;
pub const k_ra8_mipi_dsi_dsc0a_shift_data1: ra8_mipi_dsi_dsc0a_shift_t = 8;
pub const k_ra8_mipi_dsi_dsc0a_shift_dt: ra8_mipi_dsi_dsc0a_shift_t = 16;
pub const k_ra8_mipi_dsi_dsc0a_shift_vc: ra8_mipi_dsi_dsc0a_shift_t = 22;
pub const k_ra8_mipi_dsi_dsc0a_shift_fmt: ra8_mipi_dsi_dsc0a_shift_t = 24;
pub const k_ra8_mipi_dsi_dsc0a_shift_spd: ra8_mipi_dsi_dsc0a_shift_t = 25;
pub const k_ra8_mipi_dsi_dsc0a_shift_bta: ra8_mipi_dsi_dsc0a_shift_t = 26;
pub const k_ra8_mipi_dsi_dsc0a_shift_nxact: ra8_mipi_dsi_dsc0a_shift_t = 28;

pub const ra8_mipi_dsi_dsc0b_t = u32;
pub const k_ra8_mipi_dsi_dsc0b_dtsel_txppd: ra8_mipi_dsi_dsc0b_t = @as(u32, 0) << 24;
pub const k_ra8_mipi_dsi_dsc0b_dtsel_seqrm: ra8_mipi_dsi_dsc0b_t = @as(u32, 1) << 24;

pub const ra8_mipi_dsi_dsc0c_t = u32;
pub const k_ra8_mipi_dsi_dsc0c_finact: ra8_mipi_dsi_dsc0c_t = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_dsc0c_auxop: ra8_mipi_dsi_dsc0c_t = @as(u32, 1) << 22;
pub const k_ra8_mipi_dsi_dsc0c_actcode_shift: ra8_mipi_dsi_dsc0c_t = 24;
pub const k_ra8_mipi_dsi_dsc0c_actcode_mask: ra8_mipi_dsi_dsc0c_t = @as(u32, 0xFF) << 24;

pub const ra8_mipi_dsi_bta_t = u8;
pub const k_ra8_mipi_dsi_bta_none: ra8_mipi_dsi_bta_t = 0;
pub const k_ra8_mipi_dsi_bta_after: ra8_mipi_dsi_bta_t = 1;
pub const k_ra8_mipi_dsi_bta_read: ra8_mipi_dsi_bta_t = 2;
pub const k_ra8_mipi_dsi_bta_no_write: ra8_mipi_dsi_bta_t = 3;

pub const r_mipi_dsi_descriptor_t = extern struct {
    A: u32,
    B: u32,
    C: u32,
    D: u32,
};

pub const ra8_mipi_dsi_reserved_words_t = u8;
pub const k_ra8_mipi_dsi_rsv_words_isr_to_linksr: ra8_mipi_dsi_reserved_words_t = 3;
pub const k_ra8_mipi_dsi_rsv_words_linksr_to_txsetr: ra8_mipi_dsi_reserved_words_t = 59;
pub const k_ra8_mipi_dsi_rsv_words_dsisetr_to_txppd: ra8_mipi_dsi_reserved_words_t = 15;
pub const k_ra8_mipi_dsi_rsv_words_txppd_to_rxsr: ra8_mipi_dsi_reserved_words_t = 36;
pub const k_ra8_mipi_dsi_rsv_words_rxrss_to_rxppd: ra8_mipi_dsi_reserved_words_t = 28;
pub const k_ra8_mipi_dsi_rsv_words_rxppd_to_hstxto: ra8_mipi_dsi_reserved_words_t = 4;
pub const k_ra8_mipi_dsi_rsv_words_tato_to_ferrsr: ra8_mipi_dsi_reserved_words_t = 5;
pub const k_ra8_mipi_dsi_rsv_words_plier_to_vmset: ra8_mipi_dsi_reserved_words_t = 53;
pub const k_ra8_mipi_dsi_rsv_words_hsporch_to_sqch0: ra8_mipi_dsi_reserved_words_t = 98;
pub const k_ra8_mipi_dsi_rsv_words_sqch0_set0_to_sr: ra8_mipi_dsi_reserved_words_t = 3;
pub const k_ra8_mipi_dsi_rsv_words_sqch0_ier_to_ch1: ra8_mipi_dsi_reserved_words_t = 9;
pub const k_ra8_mipi_dsi_rsv_words_sqch1_ier_to_dsc: ra8_mipi_dsi_reserved_words_t = 89;

pub const ra8_mipi_dsi_offset_t = u16;
pub const k_ra8_mipi_dsi_offset_akeplatir: ra8_mipi_dsi_offset_t = 0x220;
pub const k_ra8_mipi_dsi_offset_vmppsetr: ra8_mipi_dsi_offset_t = 0x420;
pub const k_ra8_mipi_dsi_offset_sqch0dsc: ra8_mipi_dsi_offset_t = 0x780;
pub const k_ra8_mipi_dsi_offset_sqch1dsc: ra8_mipi_dsi_offset_t = 0x800;

pub const r_mipi_dsi_regs_t = extern struct {
    ISR: u32,
    _r0: [k_ra8_mipi_dsi_rsv_words_isr_to_linksr]u32,
    LINKSR: u32,
    _r1: [k_ra8_mipi_dsi_rsv_words_linksr_to_txsetr]u32,
    TXSETR: u32,
    HSCLKSETR: u32,
    ULPSSETR: u32,
    ULPSCR: u32,
    RSTCR: u32,
    RSTSR: u32,
    _r2: [2]u32,
    DSISETR: u32,
    _r3: [k_ra8_mipi_dsi_rsv_words_dsisetr_to_txppd]u32,
    TXPPD0R: u32,
    TXPPD1R: u32,
    TXPPD2R: u32,
    TXPPD3R: u32,
    _r4: [k_ra8_mipi_dsi_rsv_words_txppd_to_rxsr]u32,
    RXSR: u32,
    RXSCR: u32,
    RXIER: u32,
    _r5: u32,
    PRESPTOBTASETR: u32,
    PRESPTOLPSETR: u32,
    PRESPTOHSSETR: u32,
    _r6: u32,
    AKEPLATIR: u32,
    AKEPACMSR: u32,
    AKEPSCR: u32,
    _r7: u32,
    RXRSSR: u32,
    RXRSSCR: u32,
    RXRINFOOWSR: u32,
    RXRINFOOWSCR: u32,
    RXRSS0R: u32,
    RXRSS1R: u32,
    RXRSS2R: u32,
    RXRSS3R: u32,
    _r8: [k_ra8_mipi_dsi_rsv_words_rxrss_to_rxppd]u32,
    RXPPD0R: u32,
    RXPPD1R: u32,
    RXPPD2R: u32,
    RXPPD3R: u32,
    _r9: [k_ra8_mipi_dsi_rsv_words_rxppd_to_hstxto]u32,
    HSTXTOSETR: u32,
    LRXHTOSETR: u32,
    TATOSETR: u32,
    _r10: [k_ra8_mipi_dsi_rsv_words_tato_to_ferrsr]u32,
    FERRSR: u32,
    FERRSCR: u32,
    FERRIER: u32,
    _r11: [2]u32,
    CLSTPTSETR: u32,
    LPTRNSTSETR: u32,
    _r12: u32,
    PLSR: u32,
    PLSCR: u32,
    PLIER: u32,
    _r13: [k_ra8_mipi_dsi_rsv_words_plier_to_vmset]u32,
    VMSET0R: u32,
    VMSET1R: u32,
    _r14: [2]u32,
    VMSR: u32,
    VMSCR: u32,
    VMIER: u32,
    _r15: u32,
    VMPPSETR: u32,
    _r16: u32,
    VMVSSETR: u32,
    VMVPSETR: u32,
    VMHSSETR: u32,
    VMHPSETR: u32,
    _r17: [k_ra8_mipi_dsi_rsv_words_hsporch_to_sqch0]u32,
    SQCH0SET0R: u32,
    _r18: [k_ra8_mipi_dsi_rsv_words_sqch0_set0_to_sr]u32,
    SQCH0SR: u32,
    SQCH0SCR: u32,
    SQCH0IER: u32,
    _r19: [k_ra8_mipi_dsi_rsv_words_sqch0_ier_to_ch1]u32,
    SQCH1SET0R: u32,
    _r20: [k_ra8_mipi_dsi_rsv_words_sqch0_set0_to_sr]u32,
    SQCH1SR: u32,
    SQCH1SCR: u32,
    SQCH1IER: u32,
    _r21: [k_ra8_mipi_dsi_rsv_words_sqch1_ier_to_dsc]u32,
    SQCH0DSC: [8]r_mipi_dsi_descriptor_t,
    SQCH1DSC: [8]r_mipi_dsi_descriptor_t,
};

pub inline fn ra8_mipi_dsi() *volatile r_mipi_dsi_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_mipi_dsi_base_addr_s)));
}

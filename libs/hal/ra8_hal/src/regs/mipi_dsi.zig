//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `mipi_dsi` peripheral register definitions and MMIO accessors.

pub const Ra8MipiDsiAddr = usize;
pub const k_ra8_mipi_dsi_base_addr_s: Ra8MipiDsiAddr = 0x40346000;
pub const k_ra8_mipi_dsi_base_addr_ns: Ra8MipiDsiAddr = 0x50346000;

pub const Ra8MipiDsiSize = u16;
pub const k_ra8_mipi_dsi_window_bytes: Ra8MipiDsiSize = 0x880;
pub const k_ra8_mipi_dsi_max_lanes: Ra8MipiDsiSize = 2;
pub const k_ra8_mipi_dsi_payload_max: Ra8MipiDsiSize = 16;
pub const k_ra8_mipi_dsi_rx_slots: Ra8MipiDsiSize = 4;
pub const k_ra8_mipi_dsi_descriptors: Ra8MipiDsiSize = 8;
pub const k_ra8_mipi_dsi_max_lp_bytes: Ra8MipiDsiSize = 128;
pub const k_ra8_mipi_dsi_max_hs_bytes: Ra8MipiDsiSize = 1024;

pub const Ra8MipiDsiBusyLoop = u32;
pub const k_ra8_mipi_dsi_busy_loop_max: Ra8MipiDsiBusyLoop = 100000;

pub const Ra8MipiDsiRxrinfoowscr = u32;
pub const k_ra8_mipi_dsi_rxrinfoow_sl0: Ra8MipiDsiRxrinfoowscr = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_rxrinfoow_sl1: Ra8MipiDsiRxrinfoowscr = @as(u32, 1) << 1;
pub const k_ra8_mipi_dsi_rxrinfoow_sl2: Ra8MipiDsiRxrinfoowscr = @as(u32, 1) << 2;
pub const k_ra8_mipi_dsi_rxrinfoow_sl3: Ra8MipiDsiRxrinfoowscr = @as(u32, 1) << 3;

pub const Ra8MipiDsiIsrMask = u32;
pub const k_ra8_mipi_dsi_isr_sq0: Ra8MipiDsiIsrMask = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_isr_sq1: Ra8MipiDsiIsrMask = @as(u32, 1) << 4;
pub const k_ra8_mipi_dsi_isr_vm: Ra8MipiDsiIsrMask = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_isr_rcv: Ra8MipiDsiIsrMask = @as(u32, 1) << 12;
pub const k_ra8_mipi_dsi_isr_ferr: Ra8MipiDsiIsrMask = @as(u32, 1) << 16;
pub const k_ra8_mipi_dsi_isr_ppi: Ra8MipiDsiIsrMask = @as(u32, 1) << 20;

pub const Ra8MipiDsiLinksrMask = u32;
pub const k_ra8_mipi_dsi_link_sq0run: Ra8MipiDsiLinksrMask = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_link_sq1run: Ra8MipiDsiLinksrMask = @as(u32, 1) << 4;
pub const k_ra8_mipi_dsi_link_vrun: Ra8MipiDsiLinksrMask = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_link_hsbusy: Ra8MipiDsiLinksrMask = @as(u32, 1) << 12;
pub const k_ra8_mipi_dsi_link_lpbusy: Ra8MipiDsiLinksrMask = @as(u32, 1) << 13;

pub const Ra8MipiDsiTxset = u32;
pub const k_ra8_mipi_dsi_txset_lane1: Ra8MipiDsiTxset = @as(u32, 0) << 0;
pub const k_ra8_mipi_dsi_txset_lane2: Ra8MipiDsiTxset = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_txset_clen: Ra8MipiDsiTxset = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_txset_dlen: Ra8MipiDsiTxset = @as(u32, 1) << 9;

pub const Ra8MipiDsiHsclk = u32;
pub const k_ra8_mipi_dsi_hsclk_start: Ra8MipiDsiHsclk = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_hsclk_continuous: Ra8MipiDsiHsclk = @as(u32, 1) << 1;

pub const Ra8MipiDsiUlpscr = u32;
pub const k_ra8_mipi_dsi_ulpscr_clent: Ra8MipiDsiUlpscr = @as(u32, 1) << 24;
pub const k_ra8_mipi_dsi_ulpscr_clexit: Ra8MipiDsiUlpscr = @as(u32, 1) << 25;
pub const k_ra8_mipi_dsi_ulpscr_dlent: Ra8MipiDsiUlpscr = @as(u32, 1) << 28;
pub const k_ra8_mipi_dsi_ulpscr_dlexit: Ra8MipiDsiUlpscr = @as(u32, 1) << 29;

pub const Ra8MipiDsiRstcr = u32;
pub const k_ra8_mipi_dsi_rstcr_swrst: Ra8MipiDsiRstcr = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_rstcr_ftxstp: Ra8MipiDsiRstcr = @as(u32, 1) << 16;

pub const Ra8MipiDsiRstsr = u32;
pub const k_ra8_mipi_dsi_rstsr_rsths: Ra8MipiDsiRstsr = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_rstsr_rstlp: Ra8MipiDsiRstsr = @as(u32, 1) << 1;
pub const k_ra8_mipi_dsi_rstsr_rstapb: Ra8MipiDsiRstsr = @as(u32, 1) << 2;
pub const k_ra8_mipi_dsi_rstsr_rstaxi: Ra8MipiDsiRstsr = @as(u32, 1) << 3;
pub const k_ra8_mipi_dsi_rstsr_rstv: Ra8MipiDsiRstsr = @as(u32, 1) << 4;
pub const k_ra8_mipi_dsi_rstsr_dl0stp: Ra8MipiDsiRstsr = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_rstsr_dl1stp: Ra8MipiDsiRstsr = @as(u32, 1) << 9;
pub const k_ra8_mipi_dsi_rstsr_dl0dir: Ra8MipiDsiRstsr = @as(u32, 1) << 15;
pub const k_ra8_mipi_dsi_rstsr_all_reset: Ra8MipiDsiRstsr = (@as(u32, 1) << 0) | (@as(u32, 1) << 1) | (@as(u32, 1) << 2) | (@as(u32, 1) << 3) | (@as(u32, 1) << 4);

pub const Ra8MipiDsiDsisetr = u32;
pub const k_ra8_mipi_dsi_dsisetr_eccen: Ra8MipiDsiDsisetr = @as(u32, 1) << 16;
pub const k_ra8_mipi_dsi_dsisetr_vc0crcen: Ra8MipiDsiDsisetr = @as(u32, 1) << 20;
pub const k_ra8_mipi_dsi_dsisetr_vc1crcen: Ra8MipiDsiDsisetr = @as(u32, 1) << 21;
pub const k_ra8_mipi_dsi_dsisetr_vc2crcen: Ra8MipiDsiDsisetr = @as(u32, 1) << 22;
pub const k_ra8_mipi_dsi_dsisetr_vc3crcen: Ra8MipiDsiDsisetr = @as(u32, 1) << 23;
pub const k_ra8_mipi_dsi_dsisetr_scren: Ra8MipiDsiDsisetr = @as(u32, 1) << 29;
pub const k_ra8_mipi_dsi_dsisetr_extemd: Ra8MipiDsiDsisetr = @as(u32, 1) << 30;
pub const k_ra8_mipi_dsi_dsisetr_eotpen: Ra8MipiDsiDsisetr = @as(u32, 1) << 31;
pub const k_ra8_mipi_dsi_dsisetr_mrpsz_mask: Ra8MipiDsiDsisetr = 0xFFFF;
pub const k_ra8_mipi_dsi_dsisetr_vc_crc_mask: Ra8MipiDsiDsisetr = (@as(u32, 1) << 20) | (@as(u32, 1) << 21) | (@as(u32, 1) << 22) | (@as(u32, 1) << 23);

pub const Ra8MipiDsiRxsr = u32;
pub const k_ra8_mipi_dsi_rxsr_btarend: Ra8MipiDsiRxsr = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_rxsr_lrxhto: Ra8MipiDsiRxsr = @as(u32, 1) << 1;
pub const k_ra8_mipi_dsi_rxsr_tato: Ra8MipiDsiRxsr = @as(u32, 1) << 2;
pub const k_ra8_mipi_dsi_rxsr_rxresp: Ra8MipiDsiRxsr = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_rxsr_rxeotp: Ra8MipiDsiRxsr = @as(u32, 1) << 10;
pub const k_ra8_mipi_dsi_rxsr_rxte: Ra8MipiDsiRxsr = @as(u32, 1) << 13;
pub const k_ra8_mipi_dsi_rxsr_rxack: Ra8MipiDsiRxsr = @as(u32, 1) << 14;
pub const k_ra8_mipi_dsi_rxsr_extedet: Ra8MipiDsiRxsr = @as(u32, 1) << 15;
pub const k_ra8_mipi_dsi_rxsr_mlferr: Ra8MipiDsiRxsr = @as(u32, 1) << 16;
pub const k_ra8_mipi_dsi_rxsr_eccerrm: Ra8MipiDsiRxsr = @as(u32, 1) << 17;
pub const k_ra8_mipi_dsi_rxsr_unexerr: Ra8MipiDsiRxsr = @as(u32, 1) << 18;
pub const k_ra8_mipi_dsi_rxsr_wcerr: Ra8MipiDsiRxsr = @as(u32, 1) << 20;
pub const k_ra8_mipi_dsi_rxsr_crcerr: Ra8MipiDsiRxsr = @as(u32, 1) << 21;
pub const k_ra8_mipi_dsi_rxsr_iberr: Ra8MipiDsiRxsr = @as(u32, 1) << 22;
pub const k_ra8_mipi_dsi_rxsr_rxovferr: Ra8MipiDsiRxsr = @as(u32, 1) << 23;
pub const k_ra8_mipi_dsi_rxsr_prtoerr: Ra8MipiDsiRxsr = @as(u32, 1) << 24;
pub const k_ra8_mipi_dsi_rxsr_noreserr: Ra8MipiDsiRxsr = @as(u32, 1) << 25;
pub const k_ra8_mipi_dsi_rxsr_rsizeerr: Ra8MipiDsiRxsr = @as(u32, 1) << 26;
pub const k_ra8_mipi_dsi_rxsr_eccerrs: Ra8MipiDsiRxsr = @as(u32, 1) << 28;
pub const k_ra8_mipi_dsi_rxsr_rxake: Ra8MipiDsiRxsr = @as(u32, 1) << 30;
pub const k_ra8_mipi_dsi_rxsr_clear_all: Ra8MipiDsiRxsr = (@as(u32, 1) << 0) | (@as(u32, 1) << 1) | (@as(u32, 1) << 2) | (@as(u32, 1) << 8) | (@as(u32, 1) << 10) | (@as(u32, 1) << 13) | (@as(u32, 1) << 14) | (@as(u32, 1) << 15) | (@as(u32, 1) << 16) | (@as(u32, 1) << 17) | (@as(u32, 1) << 18) | (@as(u32, 1) << 20) | (@as(u32, 1) << 21) | (@as(u32, 1) << 22) | (@as(u32, 1) << 23) | (@as(u32, 1) << 24) | (@as(u32, 1) << 25) | (@as(u32, 1) << 26) | (@as(u32, 1) << 28) | (@as(u32, 1) << 30);

pub const Ra8MipiDsiRxrssr = u32;
pub const k_ra8_mipi_dsi_rxrssr_slt0vld: Ra8MipiDsiRxrssr = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_rxrssr_slt1vld: Ra8MipiDsiRxrssr = @as(u32, 1) << 1;
pub const k_ra8_mipi_dsi_rxrssr_slt2vld: Ra8MipiDsiRxrssr = @as(u32, 1) << 2;
pub const k_ra8_mipi_dsi_rxrssr_slt3vld: Ra8MipiDsiRxrssr = @as(u32, 1) << 3;

pub const Ra8MipiDsiRxrss = u32;
pub const k_ra8_mipi_dsi_rxrss_data0_mask: Ra8MipiDsiRxrss = 0x000000FF;
pub const k_ra8_mipi_dsi_rxrss_data1_mask: Ra8MipiDsiRxrss = 0x0000FF00;
pub const k_ra8_mipi_dsi_rxrss_dt_mask: Ra8MipiDsiRxrss = 0x003F0000;
pub const k_ra8_mipi_dsi_rxrss_vc_mask: Ra8MipiDsiRxrss = 0x00C00000;
pub const k_ra8_mipi_dsi_rxrss_fmt: Ra8MipiDsiRxrss = @as(u32, 1) << 24;
pub const k_ra8_mipi_dsi_rxrss_rxsuc: Ra8MipiDsiRxrss = @as(u32, 1) << 25;
pub const k_ra8_mipi_dsi_rxrss_rxferr: Ra8MipiDsiRxrss = @as(u32, 1) << 26;
pub const k_ra8_mipi_dsi_rxrss_rxfail: Ra8MipiDsiRxrss = @as(u32, 1) << 27;
pub const k_ra8_mipi_dsi_rxrss_rxpfail: Ra8MipiDsiRxrss = @as(u32, 1) << 28;
pub const k_ra8_mipi_dsi_rxrss_rxcerr: Ra8MipiDsiRxrss = @as(u32, 1) << 29;
pub const k_ra8_mipi_dsi_rxrss_rxake: Ra8MipiDsiRxrss = @as(u32, 1) << 30;
pub const k_ra8_mipi_dsi_rxrss_infoow: Ra8MipiDsiRxrss = @as(u32, 1) << 31;

pub const Ra8MipiDsiAkep = u32;
pub const k_ra8_mipi_dsi_akep_erep_mask: Ra8MipiDsiAkep = 0xFFFF;
pub const k_ra8_mipi_dsi_akep_vc_mask: Ra8MipiDsiAkep = @as(u32, 0xF) << 16;

pub const Ra8MipiDsiFerrsr = u32;
pub const k_ra8_mipi_dsi_ferrsr_htxto: Ra8MipiDsiFerrsr = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_ferrsr_lrxhto: Ra8MipiDsiFerrsr = @as(u32, 1) << 1;
pub const k_ra8_mipi_dsi_ferrsr_tato: Ra8MipiDsiFerrsr = @as(u32, 1) << 2;
pub const k_ra8_mipi_dsi_ferrsr_escent: Ra8MipiDsiFerrsr = @as(u32, 1) << 16;
pub const k_ra8_mipi_dsi_ferrsr_syncesc: Ra8MipiDsiFerrsr = @as(u32, 1) << 17;
pub const k_ra8_mipi_dsi_ferrsr_ctrl: Ra8MipiDsiFerrsr = @as(u32, 1) << 18;
pub const k_ra8_mipi_dsi_ferrsr_clp0: Ra8MipiDsiFerrsr = @as(u32, 1) << 19;
pub const k_ra8_mipi_dsi_ferrsr_clp1: Ra8MipiDsiFerrsr = @as(u32, 1) << 20;
pub const k_ra8_mipi_dsi_ferrsr_clp0s: Ra8MipiDsiFerrsr = @as(u32, 1) << 27;
pub const k_ra8_mipi_dsi_ferrsr_clp1s: Ra8MipiDsiFerrsr = @as(u32, 1) << 28;
pub const k_ra8_mipi_dsi_ferrsr_clear_all: Ra8MipiDsiFerrsr = (@as(u32, 1) << 0) | (@as(u32, 1) << 1) | (@as(u32, 1) << 2) | (@as(u32, 1) << 16) | (@as(u32, 1) << 17) | (@as(u32, 1) << 18) | (@as(u32, 1) << 19) | (@as(u32, 1) << 20);

pub const Ra8MipiDsiPlsr = u32;
pub const k_ra8_mipi_dsi_plsr_cluan: Ra8MipiDsiPlsr = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_plsr_clstp: Ra8MipiDsiPlsr = @as(u32, 1) << 1;
pub const k_ra8_mipi_dsi_plsr_dl0rle: Ra8MipiDsiPlsr = @as(u32, 1) << 2;
pub const k_ra8_mipi_dsi_plsr_dl0rue: Ra8MipiDsiPlsr = @as(u32, 1) << 3;
pub const k_ra8_mipi_dsi_plsr_dl0uan: Ra8MipiDsiPlsr = @as(u32, 1) << 4;
pub const k_ra8_mipi_dsi_plsr_dl1uan: Ra8MipiDsiPlsr = @as(u32, 1) << 5;
pub const k_ra8_mipi_dsi_plsr_dl0stp: Ra8MipiDsiPlsr = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_plsr_dl1stp: Ra8MipiDsiPlsr = @as(u32, 1) << 9;
pub const k_ra8_mipi_dsi_plsr_dl0rx2tx: Ra8MipiDsiPlsr = @as(u32, 1) << 12;
pub const k_ra8_mipi_dsi_plsr_dl0tx2rx: Ra8MipiDsiPlsr = @as(u32, 1) << 13;
pub const k_ra8_mipi_dsi_plsr_dl0dir: Ra8MipiDsiPlsr = @as(u32, 1) << 15;
pub const k_ra8_mipi_dsi_plsr_clulpent: Ra8MipiDsiPlsr = @as(u32, 1) << 24;
pub const k_ra8_mipi_dsi_plsr_clulpext: Ra8MipiDsiPlsr = @as(u32, 1) << 25;
pub const k_ra8_mipi_dsi_plsr_cllp2hs: Ra8MipiDsiPlsr = @as(u32, 1) << 26;
pub const k_ra8_mipi_dsi_plsr_clhs2lp: Ra8MipiDsiPlsr = @as(u32, 1) << 27;
pub const k_ra8_mipi_dsi_plsr_dlulpent: Ra8MipiDsiPlsr = @as(u32, 1) << 28;
pub const k_ra8_mipi_dsi_plsr_dlulpext: Ra8MipiDsiPlsr = @as(u32, 1) << 29;
pub const k_ra8_mipi_dsi_plsr_clear_all: Ra8MipiDsiPlsr = (@as(u32, 1) << 12) | (@as(u32, 1) << 13) | (@as(u32, 1) << 24) | (@as(u32, 1) << 25) | (@as(u32, 1) << 26) | (@as(u32, 1) << 27) | (@as(u32, 1) << 28) | (@as(u32, 1) << 29);

pub const Ra8MipiDsiVmset0 = u32;
pub const k_ra8_mipi_dsi_vmset0_vstart: Ra8MipiDsiVmset0 = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_vmset0_vstop: Ra8MipiDsiVmset0 = @as(u32, 1) << 1;
pub const k_ra8_mipi_dsi_vmset0_hsanolp: Ra8MipiDsiVmset0 = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_vmset0_hbpnolp: Ra8MipiDsiVmset0 = @as(u32, 1) << 9;
pub const k_ra8_mipi_dsi_vmset0_hfpnolp: Ra8MipiDsiVmset0 = @as(u32, 1) << 10;

pub const Ra8MipiDsiVmset1 = u32;
pub const k_ra8_mipi_dsi_vmset1_dly_shift: Ra8MipiDsiVmset1 = 2;
pub const k_ra8_mipi_dsi_vmset1_dly_mask: Ra8MipiDsiVmset1 = 0x3FFC;

pub const Ra8MipiDsiVmsr = u32;
pub const k_ra8_mipi_dsi_vmsr_running: Ra8MipiDsiVmsr = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_vmsr_virdy: Ra8MipiDsiVmsr = @as(u32, 1) << 4;
pub const k_ra8_mipi_dsi_vmsr_stop: Ra8MipiDsiVmsr = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_vmsr_timerr: Ra8MipiDsiVmsr = @as(u32, 1) << 20;
pub const k_ra8_mipi_dsi_vmsr_vbufudf: Ra8MipiDsiVmsr = @as(u32, 1) << 22;
pub const k_ra8_mipi_dsi_vmsr_vbufovf: Ra8MipiDsiVmsr = @as(u32, 1) << 23;
pub const k_ra8_mipi_dsi_vmsr_clear_all: Ra8MipiDsiVmsr = (@as(u32, 1) << 0) | (@as(u32, 1) << 4) | (@as(u32, 1) << 8) | (@as(u32, 1) << 20) | (@as(u32, 1) << 22) | (@as(u32, 1) << 23);

pub const Ra8MipiDsiVmppsetr = u32;
pub const k_ra8_mipi_dsi_vmpp_txesync: Ra8MipiDsiVmppsetr = @as(u32, 1) << 15;
pub const k_ra8_mipi_dsi_vmpp_dt_shift: Ra8MipiDsiVmppsetr = 16;
pub const k_ra8_mipi_dsi_vmpp_dt_mask: Ra8MipiDsiVmppsetr = @as(u32, 0x3F) << 16;
pub const k_ra8_mipi_dsi_vmpp_vc_shift: Ra8MipiDsiVmppsetr = 22;
pub const k_ra8_mipi_dsi_vmpp_vc_mask: Ra8MipiDsiVmppsetr = @as(u32, 0x3) << 22;

pub const Ra8MipiDsiVmvssetr = u32;
pub const k_ra8_mipi_dsi_vmvs_vsa_mask: Ra8MipiDsiVmvssetr = 0x00000FFF;
pub const k_ra8_mipi_dsi_vmvs_vspol: Ra8MipiDsiVmvssetr = @as(u32, 1) << 15;
pub const k_ra8_mipi_dsi_vmvs_vact_shift: Ra8MipiDsiVmvssetr = 16;
pub const k_ra8_mipi_dsi_vmvs_vact_mask: Ra8MipiDsiVmvssetr = @as(u32, 0x7FFF) << 16;

pub const Ra8MipiDsiVmvpsetr = u32;
pub const k_ra8_mipi_dsi_vmvp_vbp_mask: Ra8MipiDsiVmvpsetr = 0x00001FFF;
pub const k_ra8_mipi_dsi_vmvp_vfp_shift: Ra8MipiDsiVmvpsetr = 16;
pub const k_ra8_mipi_dsi_vmvp_vfp_mask: Ra8MipiDsiVmvpsetr = @as(u32, 0x1FFF) << 16;

pub const Ra8MipiDsiVmhssetr = u32;
pub const k_ra8_mipi_dsi_vmhs_hsa_mask: Ra8MipiDsiVmhssetr = 0x00000FFF;
pub const k_ra8_mipi_dsi_vmhs_hspol: Ra8MipiDsiVmhssetr = @as(u32, 1) << 15;
pub const k_ra8_mipi_dsi_vmhs_hact_shift: Ra8MipiDsiVmhssetr = 16;
pub const k_ra8_mipi_dsi_vmhs_hact_mask: Ra8MipiDsiVmhssetr = @as(u32, 0x7FFF) << 16;

pub const Ra8MipiDsiVmhpsetr = u32;
pub const k_ra8_mipi_dsi_vmhp_hbp_mask: Ra8MipiDsiVmhpsetr = 0x00001FFF;
pub const k_ra8_mipi_dsi_vmhp_hfp_shift: Ra8MipiDsiVmhpsetr = 16;
pub const k_ra8_mipi_dsi_vmhp_hfp_mask: Ra8MipiDsiVmhpsetr = @as(u32, 0x1FFF) << 16;

pub const Ra8MipiDsiClstpt = u32;
pub const k_ra8_mipi_dsi_clstpt_clkstpt_shift: Ra8MipiDsiClstpt = 2;
pub const k_ra8_mipi_dsi_clstpt_clkstpt_mask: Ra8MipiDsiClstpt = 0xFFC;
pub const k_ra8_mipi_dsi_clstpt_clkbfht_shift: Ra8MipiDsiClstpt = 16;
pub const k_ra8_mipi_dsi_clstpt_clkbfht_mask: Ra8MipiDsiClstpt = @as(u32, 0xFF) << 16;
pub const k_ra8_mipi_dsi_clstpt_clkkpt_shift: Ra8MipiDsiClstpt = 24;
pub const k_ra8_mipi_dsi_clstpt_clkkpt_mask: Ra8MipiDsiClstpt = @as(u32, 0xFF) << 24;

pub const Ra8MipiDsiLptrnst = u32;
pub const k_ra8_mipi_dsi_lptrnst_golpbkt_mask: Ra8MipiDsiLptrnst = 0x3FF;

pub const Ra8MipiDsiPresptolp = u32;
pub const k_ra8_mipi_dsi_presptolp_lpwto_mask: Ra8MipiDsiPresptolp = 0xFFFF;
pub const k_ra8_mipi_dsi_presptolp_lprto_shift: Ra8MipiDsiPresptolp = 16;
pub const k_ra8_mipi_dsi_presptolp_lprto_mask: Ra8MipiDsiPresptolp = @as(u32, 0xFFFF) << 16;

pub const Ra8MipiDsiPresptohs = u32;
pub const k_ra8_mipi_dsi_presptohs_hswto_mask: Ra8MipiDsiPresptohs = 0xFFFF;
pub const k_ra8_mipi_dsi_presptohs_hsrto_shift: Ra8MipiDsiPresptohs = 16;
pub const k_ra8_mipi_dsi_presptohs_hsrto_mask: Ra8MipiDsiPresptohs = @as(u32, 0xFFFF) << 16;

pub const Ra8MipiDsiSqch = u32;
pub const k_ra8_mipi_dsi_sqch_start: Ra8MipiDsiSqch = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_sqch_chsel: Ra8MipiDsiSqch = @as(u32, 1) << 23;
pub const k_ra8_mipi_dsi_sqch_running: Ra8MipiDsiSqch = @as(u32, 1) << 2;
pub const k_ra8_mipi_dsi_sqch_aactfin: Ra8MipiDsiSqch = @as(u32, 1) << 4;
pub const k_ra8_mipi_dsi_sqch_adesfin: Ra8MipiDsiSqch = @as(u32, 1) << 8;
pub const k_ra8_mipi_dsi_sqch_dabort: Ra8MipiDsiSqch = @as(u32, 1) << 16;
pub const k_ra8_mipi_dsi_sqch_sizeerr: Ra8MipiDsiSqch = @as(u32, 1) << 19;
pub const k_ra8_mipi_dsi_sqch_txiberr: Ra8MipiDsiSqch = @as(u32, 1) << 24;
pub const k_ra8_mipi_dsi_sqch_rxferr: Ra8MipiDsiSqch = @as(u32, 1) << 26;
pub const k_ra8_mipi_dsi_sqch_rxfail: Ra8MipiDsiSqch = @as(u32, 1) << 27;
pub const k_ra8_mipi_dsi_sqch_rxpfail: Ra8MipiDsiSqch = @as(u32, 1) << 28;
pub const k_ra8_mipi_dsi_sqch_rxcorerr: Ra8MipiDsiSqch = @as(u32, 1) << 29;
pub const k_ra8_mipi_dsi_sqch_rxake: Ra8MipiDsiSqch = @as(u32, 1) << 30;
pub const k_ra8_mipi_dsi_sqch_clear_all: Ra8MipiDsiSqch = (@as(u32, 1) << 4) | (@as(u32, 1) << 8) | (@as(u32, 1) << 16) | (@as(u32, 1) << 19) | (@as(u32, 1) << 24) | (@as(u32, 1) << 26) | (@as(u32, 1) << 27) | (@as(u32, 1) << 28) | (@as(u32, 1) << 29) | (@as(u32, 1) << 30);

pub const Ra8MipiDsiDsc0aShift = u8;
pub const k_ra8_mipi_dsi_dsc0a_shift_data0: Ra8MipiDsiDsc0aShift = 0;
pub const k_ra8_mipi_dsi_dsc0a_shift_data1: Ra8MipiDsiDsc0aShift = 8;
pub const k_ra8_mipi_dsi_dsc0a_shift_dt: Ra8MipiDsiDsc0aShift = 16;
pub const k_ra8_mipi_dsi_dsc0a_shift_vc: Ra8MipiDsiDsc0aShift = 22;
pub const k_ra8_mipi_dsi_dsc0a_shift_fmt: Ra8MipiDsiDsc0aShift = 24;
pub const k_ra8_mipi_dsi_dsc0a_shift_spd: Ra8MipiDsiDsc0aShift = 25;
pub const k_ra8_mipi_dsi_dsc0a_shift_bta: Ra8MipiDsiDsc0aShift = 26;
pub const k_ra8_mipi_dsi_dsc0a_shift_nxact: Ra8MipiDsiDsc0aShift = 28;

pub const Ra8MipiDsiDsc0b = u32;
pub const k_ra8_mipi_dsi_dsc0b_dtsel_txppd: Ra8MipiDsiDsc0b = @as(u32, 0) << 24;
pub const k_ra8_mipi_dsi_dsc0b_dtsel_seqrm: Ra8MipiDsiDsc0b = @as(u32, 1) << 24;

pub const Ra8MipiDsiDsc0c = u32;
pub const k_ra8_mipi_dsi_dsc0c_finact: Ra8MipiDsiDsc0c = @as(u32, 1) << 0;
pub const k_ra8_mipi_dsi_dsc0c_auxop: Ra8MipiDsiDsc0c = @as(u32, 1) << 22;
pub const k_ra8_mipi_dsi_dsc0c_actcode_shift: Ra8MipiDsiDsc0c = 24;
pub const k_ra8_mipi_dsi_dsc0c_actcode_mask: Ra8MipiDsiDsc0c = @as(u32, 0xFF) << 24;

pub const Ra8MipiDsiBta = u8;
pub const k_ra8_mipi_dsi_bta_none: Ra8MipiDsiBta = 0;
pub const k_ra8_mipi_dsi_bta_after: Ra8MipiDsiBta = 1;
pub const k_ra8_mipi_dsi_bta_read: Ra8MipiDsiBta = 2;
pub const k_ra8_mipi_dsi_bta_no_write: Ra8MipiDsiBta = 3;

pub const RMipiDsiDescriptor = extern struct {
    A: u32,
    B: u32,
    C: u32,
    D: u32,
};

pub const Ra8MipiDsiReservedWords = u8;
pub const k_ra8_mipi_dsi_rsv_words_isr_to_linksr: Ra8MipiDsiReservedWords = 3;
pub const k_ra8_mipi_dsi_rsv_words_linksr_to_txsetr: Ra8MipiDsiReservedWords = 59;
pub const k_ra8_mipi_dsi_rsv_words_dsisetr_to_txppd: Ra8MipiDsiReservedWords = 15;
pub const k_ra8_mipi_dsi_rsv_words_txppd_to_rxsr: Ra8MipiDsiReservedWords = 36;
pub const k_ra8_mipi_dsi_rsv_words_rxrss_to_rxppd: Ra8MipiDsiReservedWords = 28;
pub const k_ra8_mipi_dsi_rsv_words_rxppd_to_hstxto: Ra8MipiDsiReservedWords = 4;
pub const k_ra8_mipi_dsi_rsv_words_tato_to_ferrsr: Ra8MipiDsiReservedWords = 5;
pub const k_ra8_mipi_dsi_rsv_words_plier_to_vmset: Ra8MipiDsiReservedWords = 53;
pub const k_ra8_mipi_dsi_rsv_words_hsporch_to_sqch0: Ra8MipiDsiReservedWords = 98;
pub const k_ra8_mipi_dsi_rsv_words_sqch0_set0_to_sr: Ra8MipiDsiReservedWords = 3;
pub const k_ra8_mipi_dsi_rsv_words_sqch0_ier_to_ch1: Ra8MipiDsiReservedWords = 9;
pub const k_ra8_mipi_dsi_rsv_words_sqch1_ier_to_dsc: Ra8MipiDsiReservedWords = 89;

pub const Ra8MipiDsiOffset = u16;
pub const k_ra8_mipi_dsi_offset_akeplatir: Ra8MipiDsiOffset = 0x220;
pub const k_ra8_mipi_dsi_offset_vmppsetr: Ra8MipiDsiOffset = 0x420;
pub const k_ra8_mipi_dsi_offset_sqch0dsc: Ra8MipiDsiOffset = 0x780;
pub const k_ra8_mipi_dsi_offset_sqch1dsc: Ra8MipiDsiOffset = 0x800;

pub const RMipiDsiRegs = extern struct {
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
    SQCH0DSC: [8]RMipiDsiDescriptor,
    SQCH1DSC: [8]RMipiDsiDescriptor,
};

pub inline fn ra8_mipi_dsi() *volatile RMipiDsiRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_mipi_dsi_base_addr_s)));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_mipi_dsi_regs_t = RMipiDsiRegs;
pub const ra8_mipi_dsi_bta_t = Ra8MipiDsiBta;
